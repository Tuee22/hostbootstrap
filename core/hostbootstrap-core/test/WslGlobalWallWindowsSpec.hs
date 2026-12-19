{-# LANGUAGE OverloadedStrings #-}

{- | Native Windows coverage for the public WSL global-wall entry points.

The portable driver and its crash-resume matrix run through
"WslGlobalWallHostSpec" over the host's ownership row. These cases exercise the production
Win32 backend against a temporary @USERPROFILE@ so the native identity,
hard-link, rename, journal, and conditional-release operations run without
touching the operator's real @.wslconfig@.

The Windows row is a platform row, so this module compiles on every gate host
(§ JJ). On a host that cannot hold the row, each case stays and asserts the
total refusal the row declares, and the first case asserts that the row's own
declaration agrees with the gate host it is running on. The family is therefore
the same size everywhere, which is what "CoverageManifest" checks.
-}
module WslGlobalWallWindowsSpec (tests, preparedWallTests) where

import ConditionalCase (conditionalCase)
import Control.Exception (bracket)
import Control.Monad (forM_, join)
import qualified Data.ByteString as ByteString
import Data.IORef (newIORef, readIORef, writeIORef)
import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.Text as Text
import Expect (expectRightLabelled)
import qualified Fixture
import HostBootstrap.Cluster.Budget (
    ProviderKey (Wsl2ProviderKey),
    admitProviderBudget,
    effectiveBudgetValue,
    prepareProviderWallCall,
    providerWallEpoch,
    providerWallFence,
    withLiveProviderWall,
    withProviderBudgetCapability,
    withProviderWallReservation,
    withValidatedBudget,
 )
import HostBootstrap.Cluster.Cordon.Foundation (mkResourceBudget)
import HostBootstrap.Lifecycle.Prepared (preparedGateFence, preparedGateJournalVersion)
import HostBootstrap.Ownership.Object (ObjectIdentity)
import HostBootstrap.Ownership.Primitive (rowLinkNoReplace, rowObserveIdentity, withOwnershipRow)
import HostBootstrap.Ownership.Row (ownershipRowForHost)
import HostBootstrap.ProjectPlan
import HostBootstrap.Reconcile hiding (plannedResourceKey)
import HostBootstrap.Reconcile.ProviderStart.Internal (ProviderStartProjectionAuthority (ProviderStartProjectionAuthority))
import HostBootstrap.Step (StepFrame (StepFrame), StepObservation (StepChanged), deployVMStep, mkStepPlan)
import HostBootstrap.Wsl2.GlobalWall
import HostBootstrap.Wsl2.GlobalWall.ConfigBytes (mergeManagedWslConfig, mkManagedWslConfigSpec)
import HostBootstrap.Wsl2.GlobalWall.Host
import HostBootstrap.Wsl2.GlobalWall.Location (openHostWallLocation)
import HostBootstrap.Wsl2.GlobalWall.Windows
import PrepareFixture (bindFixtureGate, gateForValues)
import System.Directory (doesFileExist, removeFile)
import System.Environment (lookupEnv, setEnv, unsetEnv)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Info (os)
import Test.Tasty (TestName, TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

managedBody :: [ByteString.ByteString]
managedBody =
    [ "[general]"
    , "instanceIdleTimeout=21600000"
    , "[wsl2]"
    , "processors=4"
    , "memory=8GB"
    , "swap=8GB"
    , "vmIdleTimeout=21600000"
    ]

request :: IO CurrentUserWallRequest
request =
    case mkCurrentUserWallRequest "owner" "spec" "reservation" "receipt" managedBody of
        Left err -> assertFailure ("unexpected request error: " ++ show err)
        Right value -> pure value

withTemporaryProfile :: (FilePath -> IO result) -> IO result
withTemporaryProfile consume =
    withSystemTempDirectory "hostbootstrap-windows-wall" $ \profile ->
        bracket
            (lookupEnv "USERPROFILE")
            (restoreEnvironment "USERPROFILE")
            (\_ -> setEnv "USERPROFILE" profile >> consume profile)

restoreEnvironment :: String -> Maybe String -> IO ()
restoreEnvironment name Nothing = unsetEnv name
restoreEnvironment name (Just value) = setEnv name value

{- | One case that drives the Win32 row against the kernel.

On a native Windows gate host the body runs, so the case is evidence about the
real by-handle identity, hard link, rename, and conditional release. Elsewhere
the case stays and asserts the refusal the row declares.
-}
rowCase :: TestName -> (FilePath -> IO ()) -> TestTree
rowCase name body =
    conditionalCase
        ["WslGlobalWallWindowsSpec"]
        windowsGlobalWallSupported
        name
        (withTemporaryProfile body)
        (withTemporaryProfile (const expectRowRefusal))

{- | The disposition the Win32 row owes a caller on a host that is not Windows.

Both production entry points are asked, because a row that refused only one of
them would be a row that half exists.
-}
expectRowRefusal :: IO ()
expectRowRefusal = do
    wall <- request
    applied <- applyCurrentUserGlobalWall wall
    case applied of
        Left (HostWallUnsupported _) -> pure ()
        other ->
            assertFailure
                ("expected the Windows row to refuse this apply, got " ++ show other)
    restored <- restoreCurrentUserGlobalWall wall
    case restored of
        Left (HostWallUnsupported _) -> pure ()
        other ->
            assertFailure
                ("expected the Windows row to refuse this restore, got " ++ show other)

verifyWindowsRowDeclaration :: IO ()
verifyWindowsRowDeclaration = windowsGlobalWallSupported @?= (os == "mingw32")

tests :: TestTree
tests =
    testGroup
        "WslGlobalWallWindowsSpec"
        [ testCase "the row's own declaration agrees with the gate host" verifyWindowsRowDeclaration
        , rowCase "an absent origin is published and restored to absence" $
            \profile -> do
                wall <- request
                applied <- applyCurrentUserGlobalWall wall >>= expectRightLabelled "apply"
                persistedWallPhase (appliedWslConfigRecord applied) @?= WallApplied
                let target = profile </> ".wslconfig"
                published <- ByteString.readFile target
                spec <- expectRightLabelled "managed spec" (mkManagedWslConfigSpec managedBody)
                expected <- expectRightLabelled "exact merge" (mergeManagedWslConfig ByteString.empty spec)
                published @?= expected
                _ <- restoreCurrentUserGlobalWall wall >>= expectRightLabelled "restore"
                doesFileExist target >>= (@?= False)
                restoredAgain <- restoreCurrentUserGlobalWall wall
                restoredAgain @?= Left HostWallNoActiveRecord
        , rowCase "a present origin is restored byte-for-byte" $ \profile -> do
            let target = profile </> ".wslconfig"
                original = "# operator bytes\r\n[wsl2]\r\nkernel=C:\\\\custom\r\n"
            ByteString.writeFile target original
            originalIdentity <- observeIdentity target
            wall <- request
            _ <- applyCurrentUserGlobalWall wall >>= expectRightLabelled "apply"
            published <- ByteString.readFile target
            assertBool "apply changed the target bytes" (published /= original)
            _ <- restoreCurrentUserGlobalWall wall >>= expectRightLabelled "restore"
            ByteString.readFile target >>= (@?= original)
            restoredIdentity <- observeIdentity target
            restoredIdentity @?= originalIdentity
        , rowCase "a replacement is refused and preserved" $ \profile -> do
            let target = profile </> ".wslconfig"
                retained = profile </> "published-original"
            wall <- request
            _ <- applyCurrentUserGlobalWall wall >>= expectRightLabelled "apply"
            replacement <- ByteString.readFile target
            linked <- withOwnershipRow ownershipRowForHost (\primitives -> rowLinkNoReplace primitives target retained)
            _ <- expectRightLabelled "retain the original live identity" linked
            removeFile target
            ByteString.writeFile target replacement
            restored <- restoreCurrentUserGlobalWall wall
            case restored of
                Left (HostWallConflict (TargetReplaced _ _)) -> pure ()
                other ->
                    assertFailure
                        ("expected an identity conflict, got " ++ show other)
            ByteString.readFile target >>= (@?= replacement)
        , profileRefusalCase "an unset USERPROFILE refuses both entry points" Nothing
        , profileRefusalCase "an empty USERPROFILE refuses both entry points" (Just "")
        , profileRefusalCase "a relative USERPROFILE refuses both entry points" (Just "relative-profile")
        ]

profileRefusalCase :: TestName -> Maybe String -> TestTree
profileRefusalCase name profile =
    rowCase name $ \_ ->
        bracket
            (lookupEnv "USERPROFILE")
            (restoreEnvironment "USERPROFILE")
            (\_ -> restoreEnvironment "USERPROFILE" profile >> expectRowRefusal)

observeIdentity :: FilePath -> IO ObjectIdentity
observeIdentity target = do
    observed <- withOwnershipRow ownershipRowForHost (\primitives -> rowObserveIdentity primitives target)
    case observed of
        Right (Just identity) -> pure identity
        other -> assertFailure ("expected a native file identity, got " <> show other)

preparedWallTests :: TestTree
preparedWallTests = testGroup "WslPreparedGlobalWallSpec" [testCase "only the exact prepared provider wall can reach the file" preparedWallCase]

preparedWallCase :: IO ()
preparedWallCase =
    withSystemTempDirectory "hostbootstrap-prepared-wsl-wall" $ \directory -> do
        let target = directory </> ".wslconfig"
            original = "# operator bytes\r\n[wsl2]\r\nkernel=C:\\\\custom\r\n"
        ByteString.writeFile target original
        location <- openHostWallLocation HostWallJournalFailure target (directory </> "state") >>= expectRightLabelled "open wall"
        graph <- expectRightLabelled "make plan" (mkStepPlan [deployVMStep "provider" (StepFrame "host" "Host") (const (pure StepChanged))])
        Fixture.withFixtureProjectPlanConfig (\config -> config{Fixture.resources = Fixture.Resources 4 "8GiB" "40GiB"}) graph $ \plan _ -> do
            let node = NonEmpty.head (forward plan)
                key = plannedStepOperationKey node
                digest = stablePlanSnapshotDigest (renderSnapshot plan)
                prepareGate planDigest operation =
                    bindFixtureGate "ReservationOutcomeUnknown" "wsl-wall:provision"
                        <$> gateForValues planDigest operation "provider-wall" 27 4
            gate <- prepareGate digest (Text.pack (operationKeyText key))
            wrongPlan <- prepareGate "another plan" (Text.pack (operationKeyText key))
            wrongOperation <- prepareGate digest "another-provider"
            differentStorage <- expectRightLabelled "valid incompatible storage ceiling" (mkResourceBudget 4 (8 * 1024 ^ (3 :: Int)) (41 * 1024 ^ (3 :: Int)))
            capturedRequest <- newIORef Nothing
            let apply wall = do
                    writeIORef capturedRequest (Just wall)
                    applyGlobalWallWithStatus ownershipRowForHost location wall
                summarize live =
                    withLiveProviderWall
                        live
                        (\authority change -> (providerWallEpoch authority, providerWallFence authority, change, False))
                        (\authority _lease change -> (providerWallEpoch authority, providerWallFence authority, change, True))
                checkWall budget settle = do
                    forM_ [(budget, wrongPlan), (budget, wrongOperation), (differentStorage, gate)] $ \(wantedBudget, suppliedGate) -> do
                        settle wantedBudget suppliedGate >>= \outcome -> case outcome of
                            Left Conflict{} -> pure ()
                            other -> assertFailure ("expected a pre-effect refusal, got " ++ show other)
                        readIORef capturedRequest >>= (@?= Nothing)
                        ByteString.readFile target >>= (@?= original)
                    (epoch, fence, change, wslLease) <- settle budget gate >>= expectRightLabelled "settle the observed wall"
                    (fence, change, wslLease) @?= (preparedGateFence gate, Changed Created, True)
                    assertBool "the wall epoch belongs to its own record" (epoch > 0 && epoch /= fence)
                    settle budget gate >>= (@?= Right (epoch, fence, Unchanged, True))
                    wall <- readIORef capturedRequest >>= maybe (assertFailure "the wall was not applied") pure
                    observeGlobalWallEpoch ownershipRowForHost location wall >>= (@?= Right (Just epoch))
                    managed <- ByteString.readFile target
                    assertBool "the native file contains the admitted settings" (ByteString.isInfixOf "processors=4" managed)
                    let restore owner = restoreWslProviderWallAt ProviderStartProjectionAuthority owner budget gate location
                    restore "another provider" >>= \outcome -> case outcome of
                        Left (Failure detail) -> assertBool "the recovered lease names its original provider" ("ForeignWallOwner" `Text.isInfixOf` failureCause detail)
                        other -> assertFailure ("expected a foreign wall refusal, got " ++ show other)
                    ByteString.readFile target >>= (@?= managed)
                    restore "owned provider" >>= (@?= Right ())
                    observeGlobalWallEpoch ownershipRowForHost location wall >>= (@?= Right Nothing)
                    restore "owned provider" >>= (@?= Right ())
                    ByteString.readFile target >>= (@?= original)
            testProvider <- expectRightLabelled "exact resource" $ withPlannedResourceOfKind plan ProviderResourceKind key $ \provider -> do
                runPrepared <- expectRightLabelled "prepare provider" $
                    join $
                        withObservedProjectResource plan provider 19 (preparedGateJournalVersion gate) $ \handle -> do
                            descriptor <- plannedProjectOperation plan provider handle "wsl-wall:provision"
                            withPreparedZeroDependencyOperation descriptor gate $ \operation preconditions -> do
                                runReserved <- expectRightLabelled "admit exact wall" $ join $ withValidatedBudget plan $ \validated ->
                                    withProviderBudgetCapability plan provider Wsl2ProviderKey $ \capability ->
                                        join $ admitProviderBudget validated capability $ \spec effective ->
                                            join $ withProviderWallReservation plan provider spec gate $ \reservation -> do
                                                call <- prepareProviderWallCall "provider" spec reservation
                                                pure $ checkWall (effectiveBudgetValue effective) $ \wantedBudget suppliedGate ->
                                                    withWslProviderWallSettlement ProviderStartProjectionAuthority "owned provider" wantedBudget call suppliedGate operation preconditions apply summarize
                                runReserved
                runPrepared
            testProvider
