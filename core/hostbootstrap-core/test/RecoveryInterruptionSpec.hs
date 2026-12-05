module RecoveryInterruptionSpec (tests) where

import Control.Concurrent (threadDelay)
import Control.Exception (bracket, finally)
import Control.Monad (unless)
import qualified Data.Text as Text
import qualified RecursiveLifecycleSpec
import System.Directory (doesFileExist)
import System.Environment (getExecutablePath)
import System.Exit (ExitCode (ExitSuccess))
import System.FilePath (takeFileName, (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (ProcessHandle, getProcessExitCode, spawnProcess, terminateProcess, waitForProcess)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
    testGroup
        "recovery-interruption"
        [ boundaryCase "owned-resource-settled" "converged\n" (Just ["host"])
        , boundaryCase "owned-forest-partial" "converged\n" (Just ["vm", "host"])
        , boundaryCase "migration-frozen" "refused-exactly\n" (Just [])
        , boundaryCase "migration-committed" "refused-exactly\n" (Just [])
        , boundaryCase "closing-persisted" "converged\n" (Just [])
        , destroySettlementCase
        , adoptedReverseRestartCase
        , unknownReverseRestartCase
        ]

destroySettlementCase :: TestTree
destroySettlementCase =
    testCase "destroy-settled survives a real process death with terminal lease and mode" $
        RecursiveLifecycleSpec.withLocalGuestFrame ["recovery-interruption"] $
            RecursiveLifecycleSpec.withFixtureEnvironment False $ \root _ -> do
                RecursiveLifecycleSpec.runPublicProcess root False "up" >>= (@?= ExitSuccess)
                let readyPath = root </> "destroy-ready"
                bracket
                    (RecursiveLifecycleSpec.spawnDestroyInterruptionProbe root readyPath)
                    terminateAndReap
                    ( \probe -> do
                        awaitFile destroyBudget probe readyPath
                        readFile readyPath >>= (@?= "destroy-settled")
                    )
                RecursiveLifecycleSpec.runPublicProcess root False "up" >>= (@?= ExitSuccess)
                RecursiveLifecycleSpec.runPublicProcess root False "destroy" >>= (@?= ExitSuccess)

adoptedReverseRestartCase :: TestTree
adoptedReverseRestartCase =
    testCase "reverse restart after Adopted replays without a second effect" $
        RecursiveLifecycleSpec.withLocalGuestFrame ["recovery-interruption"] $
            RecursiveLifecycleSpec.withFixtureEnvironment False $ \root _ -> do
                RecursiveLifecycleSpec.runPublicProcess root False "up" >>= (@?= ExitSuccess)
                let readyPath = root </> "adopted-ready"
                bracket
                    (RecursiveLifecycleSpec.spawnAdoptedInterruptionProbe root readyPath)
                    terminateAndReap
                    ( \probe -> do
                        awaitFile defaultBudget probe readyPath
                        readFile readyPath >>= (@?= "container-adopted")
                        executable <- (root </>) . takeFileName <$> getExecutablePath
                        before <- RecursiveLifecycleSpec.fixtureAuthorityImage root executable
                        contender <- RecursiveLifecycleSpec.runPublicProcess root False "destroy"
                        assertBool "a live reverse invocation must exclude recovery" (contender /= ExitSuccess)
                        RecursiveLifecycleSpec.fixtureAuthorityImage root executable >>= (@?= before)
                    )
                restarted <- RecursiveLifecycleSpec.runPublicProcess root False "destroy"
                unless (restarted == ExitSuccess) $ do
                    executable <- (root </>) . takeFileName <$> getExecutablePath
                    image <- RecursiveLifecycleSpec.fixtureAuthorityImage root executable
                    let sessions = filter (Text.isPrefixOf (Text.pack "session.") . fst) image
                    prior <- readFile (readyPath <> ".sessions")
                    assertFailure ("restart failed " <> show restarted <> "; sessions at interruption: " <> prior <> "; sessions after restart: " <> show sessions)
                attempts <- lines <$> readFile (root </> "reverse-attempts")
                length (filter (== "container") attempts) @?= 1

unknownReverseRestartCase :: TestTree
unknownReverseRestartCase =
    testCase "reverse restart refuses an unknown child effect without repeating it" $
        RecursiveLifecycleSpec.withLocalGuestFrame ["recovery-interruption"] $
            RecursiveLifecycleSpec.withFixtureEnvironment False $ \root _ -> do
                RecursiveLifecycleSpec.runPublicProcess root False "up" >>= (@?= ExitSuccess)
                interrupted <- RecursiveLifecycleSpec.runCrashReverseProcess root
                assertBool "the interrupted effect must fail" (interrupted /= ExitSuccess)
                before <- lines <$> readFile (root </> "reverse-attempts")
                length (filter (== "container") before) @?= 1
                restarted <- RecursiveLifecycleSpec.runPublicProcess root False "destroy"
                assertBool "an unknown effect must refuse recovery" (restarted /= ExitSuccess)
                after <- lines <$> readFile (root </> "reverse-attempts")
                length (filter (== "container") after) @?= 1

boundaryCase :: String -> String -> Maybe [String] -> TestTree
boundaryCase boundary expectedResult expectedEvents =
    testCase (boundary ++ " survives a real process death and converges") $
        withSystemTempDirectory ("hostbootstrap-recovery-interruption-" ++ boundary) $ \root -> do
            self <- getExecutablePath
            let readyPath = root </> "ready"
                resultPath = root </> "result"
                eventsPath = root </> "recovery.events"
            bracket
                (spawnProcess self ["--hostbootstrap-recovery-interruption-probe", root, readyPath, boundary])
                terminateAndReap
                ( \probe -> do
                    awaitFile defaultBudget probe readyPath
                    readFile readyPath >>= (@?= boundary)
                )
            successor <-
                spawnProcess
                    self
                    ["--hostbootstrap-recovery-interruption-successor", root, resultPath, boundary]
            waitForProcess successor >>= (@?= ExitSuccess)
            doesFileExist resultPath >>= (@?= True)
            result <- readFile resultPath
            result @?= expectedResult
            case expectedEvents of
                Nothing -> pure ()
                Just expected -> do
                    -- A successor that never ran the executor leaves no events file.
                    recorded <- doesFileExist eventsPath
                    events <- if recorded then lines <$> readFile eventsPath else pure []
                    events @?= expected

terminateAndReap :: ProcessHandle -> IO ()
terminateAndReap producer =
    terminateProcess producer `finally` (waitForProcess producer >> pure ())

{- | Wait for a subprocess sentinel. A probe that runs a real lifecycle verb needs tens of seconds on
a loaded or virtualized host, so the bound is a minute rather than the seconds a quiet host needs.
-}
awaitFile :: Int -> ProcessHandle -> FilePath -> IO ()
awaitFile budget probe path = go budget
  where
    go 0 = assertFailure ("the probe neither announced readiness nor exited at " ++ path)
    go remaining = do
        present <- doesFileExist path
        if present
            then do
                -- Wait for a non-empty read so a zero-length observation cannot race the publisher.
                contents <- readFile path
                if null contents then retry remaining else pure ()
            else do
                exited <- getProcessExitCode probe
                case exited of
                    Just code -> assertFailure ("the probe exited with " ++ show code ++ " before announcing readiness at " ++ path)
                    Nothing -> retry remaining
    retry remaining = threadDelay 25000 >> go (remaining - 1)

-- | Polls of 25 ms: a probe that runs a real lifecycle verb needs tens of seconds on a loaded host.
defaultBudget, destroyBudget :: Int
defaultBudget = 2400
destroyBudget = 6000
