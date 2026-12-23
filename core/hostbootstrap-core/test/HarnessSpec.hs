{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE TypeApplications #-}

module HarnessSpec (
    tests,
    runHarnessAcquireProbe,
    runHarnessAbandonProbe,
    runHarnessBoundAbandonProbe,
    runHarnessIdentityProbe,
    runHarnessConfiglessRootReleaseProbe,
    runRecoveryInterruptionProbe,
    runRecoveryInterruptionSuccessor,
) where

import qualified CLISpec
import Control.Concurrent (forkIO, newEmptyMVar, putMVar, takeMVar, threadDelay)
import Control.Exception (AsyncException (ThreadKilled), Exception, IOException, SomeException, finally, fromException, throwIO, throwTo, toException, try)
import Control.Monad (foldM, forM_, when)
import qualified Crypto.Hash as Hash
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import Data.Char (toLower)
import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef, writeIORef)
import Data.List (isInfixOf, isPrefixOf, isSuffixOf, nub)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Maybe (isJust)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TextEncoding
import qualified Data.Text.IO as TIO
import Expect (expectRight)
import qualified FakeCluster
import qualified Fixture
import qualified HostBootstrap.Authority as Authority
import HostBootstrap.Config.Class (ProjectCfg (withHarnessProjectCodec))
import HostBootstrap.Config.Schema (withValidatedConfig)
import qualified HostBootstrap.Config.Vocab as V
import qualified HostBootstrap.Context as Context
import HostBootstrap.DocValidator (findRepoRoot)
import HostBootstrap.Handoff (frameWire)
import HostBootstrap.Harness
import HostBootstrap.Harness.Lifecycle.Internal (testingHarnessLifecycle, testingRestartingHarnessLifecycle)
import HostBootstrap.Harness.Ownership (
    DataParent (..),
    OwnedHarnessRoot,
    SiblingDirectory (..),
    acquireOwnedRunConfig,
    harnessAuthorityStoreDirectory,
    ownedHarnessConfigPath,
    protectedProjectRunOwnership,
    protectedProjectRunOwnershipWithRecovery,
    protectedRunOwnership,
    withOwnedHarnessRoot,
 )
import qualified HostBootstrap.Harness.Ownership.Internal as Close
import HostBootstrap.Lifecycle.Mode (
    ModeError (ModeStoreFailure),
    OpenRevisionKind (CompletedMigration, IncompleteMigration),
    RunId,
    VerifiedIncompleteRunLease,
    authorizeHarnessClose,
    bindRunLease,
    currentHarnessCloseRoot,
    destroySettledClosure,
    harnessActiveMode,
    harnessPreconditions,
    harnessRootAuthority,
    harnessRootHarnessAuthority,
    harnessRootModeLease,
    harnessRootRunId,
    harnessRootUnboundLease,
    leaseConflictMessage,
    persistCanonicalPlanSnapshot,
    recoverAbandonedHarnessRuns,
    recoveredRequestPredecessor,
    recoveredRunDestroyRoot,
    recoveredRunId,
    recoveredRunSnapshot,
    runIdText,
    runLocalRecoveredRootReleaseKernel,
    verifyPlanSnapshot,
    withHarnessLifecycleProfile,
    withHarnessRoot,
    withProductionRoot,
 )
import HostBootstrap.Lifecycle.Session (
    ProjectJournalState (ClosingProject),
    SessionError (SessionProjectClosing),
    beginClosingProject,
    openProjectJournal,
    preparedGateFence,
    preparedGateOperation,
    readProjectJournalState,
    verifyAllSessionsClosed,
 )
import HostBootstrap.Lift (localContext)
import HostBootstrap.ProjectPlan (planDraftsFromValidatedBuilder, renderSnapshot, stablePlanSnapshotDigest)
import HostBootstrap.ProjectPlan.Construct (withProjectPlan)
import HostBootstrap.ProjectPlan.Frame (withCurrentFrame)
import HostBootstrap.ProjectPlan.Snapshot (withPersistedPlanSnapshot)
import HostBootstrap.ProjectRoot (CanonicalProjectRoot, canonicalProjectRootPath, withCanonicalProjectRoot)
import HostBootstrap.Protected (
    Expectation (ExpectAbsent),
    ProtectedSession,
    ProtectedStore,
    compareAndSwapProtectedRecord,
    listProtectedRecords,
    mkRecordKey,
    mkRecordName,
    openProtectedStore,
    protectedRecordBytes,
    protectedStoreIdentity,
    protectedStoreIdentityText,
    protectedStoreRoot,
    readProtectedRecord,
    recordKeyText,
    recordTupleSeparator,
    withProtectedEntry,
 )
import HostBootstrap.Reconcile (CanonicalPlanSnapshot)
import HostBootstrap.Step (
    StepFrame (StepFrame),
    StepObservation (StepChanged, StepConflict, StepRefused, StepUnsupported),
    StepPlan,
    contextInitStep,
    deployKindStep,
    deployVMStep,
    descendsVia,
    mkStepPlan,
    observationDetail,
 )
import qualified HostBootstrap.Teardown as Teardown
import qualified RecursiveLifecycleSpec
import ResourceRecordSpec (recordFixtureDisposition, replaceFrame, withCanonicalReleasedResourceFixture, withCanonicalResourceFixture, withCanonicalResourceFixtureFor, writeRawOpenRevision)
import qualified SourceGuard
import System.Directory (
    copyFile,
    createDirectory,
    createDirectoryIfMissing,
    doesDirectoryExist,
    doesFileExist,
    getCurrentDirectory,
    listDirectory,
    removeFile,
    renameDirectory,
    renameFile,
 )
import System.Environment (getExecutablePath)
import System.Exit (ExitCode (ExitFailure, ExitSuccess), die, exitSuccess, exitWith)
import System.FilePath (takeDirectory, takeExtension, (</>))
import System.IO (readFile')
import System.IO.Error (ioeGetErrorString)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (ProcessHandle, getProcessExitCode, spawnProcess, terminateProcess, waitForProcess)
import qualified System.Process as Process
import System.Timeout (timeout)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase, (@?=))
import qualified TestLifecyclePlan as RecoveryPlan
import TestRootedSession (RecoveredResourceExecutor (RecoveredResourceExecutor), recoveredFrameTargetName, recoveredRequestRecordKey, recoveredRequestSuccessor)

tests :: TestTree
tests =
    testGroup
        "HarnessSpec"
        [ testGroup "per-case isolation + teardown" matrixCases
        , testCase "failed-Up defers acquired core cluster cleanup to the Harness reverse owner" CLISpec.harnessCoreFailedUpCase
        , testGroup "typed test matrix" typedMatrixCases
        , testGroup "test-suite selection" suiteCases
        , testGroup "test-data ownership" ownershipCases
        , testGroup "single execution representation" representationCases
        ]

matrixCases :: [TestTree]
matrixCases =
    [ testCase "teardown runs for every case, even when the body fails" $ do
        tornDown <- newIORef []
        let seams =
                Seams
                    { seamSetup = pure . T.unpack . caseIdText . caseId
                    , seamRun = \_ c ->
                        if caseId c == cid "boom" then ioError (userError "kaboom") else pure Pass
                    , seamTeardown = \env _ -> modifyIORef' tornDown (env :)
                    }
        report <- runMatrix seams [fixtureCase "ok", fixtureCase "boom"]
        td <- readIORef tornDown
        assertBool "both cases torn down" ("ok" `elem` td && "boom" `elem` td)
        lookup "ok" (reportResults report) @?= Just Pass
        -- A throwing case *body* is an engine-classified lifecycle break, not the
        -- project's own assertion verdict, so it is a distinct outcome.
        case lookup "boom" (reportResults report) of
            Just (LifecycleFailed msg) ->
                assertBool ("failure mentions the cause: " ++ msg) ("kaboom" `isInfixOf` msg)
            other -> assertFailure ("expected boom to be LifecycleFailed, got " ++ show other)
        allPassed report @?= False
    , testCase "a throwing setup fails that case without crashing the matrix" $ do
        let seams =
                Seams
                    { seamSetup = \c ->
                        if caseId c == cid "boom" then ioError (userError "setup-kaboom") else pure (caseId c)
                    , seamRun = \_ _ -> pure Pass
                    , seamTeardown = \_ _ -> pure ()
                    }
        report <- runMatrix seams [fixtureCase "boom", fixtureCase "ok"]
        case lookup "boom" (reportResults report) of
            Just (LifecycleFailed msg) ->
                assertBool ("setup failure surfaced: " ++ msg) ("setup-kaboom" `isInfixOf` msg)
            other -> assertFailure ("expected boom to be LifecycleFailed, got " ++ show other)
        lookup "ok" (reportResults report) @?= Just Pass
    , testCase "a throwing teardown is that case's own row and the matrix continues" $ do
        let seams =
                Seams
                    { seamSetup = pure . caseId
                    , seamRun = \_ _ -> pure Pass
                    , seamTeardown = \env _ -> when (env == cid "second") (ioError (userError "teardown-kaboom"))
                    }
        report <- runMatrix seams (map fixtureCase ["first", "second", "third"])
        map fst (reportResults report) @?= ["first", "second", "third"]
        lookup "first" (reportResults report) @?= Just Pass
        lookup "third" (reportResults report) @?= Just Pass
        case lookup "second" (reportResults report) of
            Just (TeardownFailed msg) -> assertBool msg ("teardown-kaboom" `isInfixOf` msg)
            other -> assertFailure ("expected TeardownFailed, got " ++ show other)
    ]

typedMatrixCases :: [TestTree]
typedMatrixCases =
    [ testCase "validated IDs reject empty, malformed, and reserved values" $ do
        mkCaseId "" @?= Left EmptyCaseId
        mkCaseId "all" @?= Left (ReservedCaseId "all")
        mkCaseId "has space" @?= Left (InvalidCaseId "has space")
        mkCaseId "-a" @?= Left (InvalidCaseId "-a")
        mkVariantId "" @?= Left EmptyVariantId
        mkVariantId "has space" @?= Left (InvalidVariantId "has space")
        mkVariantId ".v" @?= Left (InvalidVariantId ".v")
    , testCase "construction rejects every incomplete or ambiguous relation" $ do
        mkTestMatrix [] [draft "v0" ()] [] @?= Left EmptyCaseRegistry
        (mkTestMatrix [cid "a"] [] [] :: Either TestMatrixError (TestMatrix ())) @?= Left EmptyVariantRegistry
        mkTestMatrix [cid "a", cid "a"] [draft "v0" ()] [(cid "a", [vid "v0"])] @?= Left (DuplicateCaseIds [cid "a"])
        mkTestMatrix [cid "a"] [draft "v0" (), draft "v0" ()] [(cid "a", [vid "v0"])] @?= Left (DuplicateVariantIds [vid "v0"])
        mkTestMatrix [cid "a", cid "b"] [draft "v0" ()] [(cid "a", [vid "v0"])] @?= Left (MissingCaseRows [cid "b"])
        mkTestMatrix [cid "a"] [draft "v0" ()] [(cid "a", [vid "v0"]), (cid "a", [vid "v0"])] @?= Left (DuplicateCaseRows [cid "a"])
        mkTestMatrix [cid "a"] [draft "v0" ()] [(cid "a", [vid "v0"]), (cid "b", [vid "v0"])] @?= Left (UnknownCaseRows [cid "b"])
        mkTestMatrix [cid "a"] [draft "v0" ()] [(cid "a", [])] @?= Left (EmptyVariantRow (cid "a"))
        mkTestMatrix [cid "a"] [draft "v0" ()] [(cid "a", [vid "missing"])] @?= Left (UnknownVariantReferences [(cid "a", vid "missing")])
        mkTestMatrix [cid "a"] [draft "v0" ()] [(cid "a", [vid "v0", vid "v0"])] @?= Left (DuplicateVariantPairs [(cid "a", vid "v0")])
        mkTestMatrix [cid "a"] [draft "v0" (), draft "orphan" ()] [(cid "a", [vid "v0"])] @?= Left (OrphanVariants [vid "orphan"])
    , testCase "selection preserves sharing and distinct variants without duplication" $ do
        matrix <-
            either (assertFailure . show) pure $
                mkTestMatrix
                    [cid "a", cid "b"]
                    [draft "shared" ("shared-value" :: T.Text), draft "extra" "extra-value"]
                    [(cid "a", [vid "shared", vid "extra"]), (cid "b", [vid "shared"])]
        selected <- either (assertFailure . show) pure (selectTestMatrix (selector "all") matrix)
        map (variantDraftId . selectedVariantDraft) selected @?= [vid "shared", vid "extra"]
        map selectedVariantCaseIds selected @?= [cid "a" :| [cid "b"], cid "a" :| []]
        one <- either (assertFailure . show) pure (selectTestMatrix (selector "b") matrix)
        map (variantDraftId . selectedVariantDraft) one @?= [vid "shared"]
        map selectedVariantCaseIds one @?= [cid "b" :| []]
        selectTestMatrix (selector "missing") matrix @?= Left (UnknownSelectedCase (cid "missing"))
    ]

suiteCases :: [TestTree]
suiteCases =
    [ testCase "scoped assertions receive the actual Harness authority" $
        Fixture.withFixtureHarnessAuthority $ \_ authority -> do
            let expected = V.harnessRunName authority
                registered = [fixtureCase "a"]
                scoped = ScopedTestSuite (pure (Right ())) registered $ \actual configBytes ->
                    TestSuite
                        (pure (Right ()))
                        (\_ _ -> pure (V.harnessRunName actual, configBytes))
                        registered
                        (\observed _ -> pure (if observed == (expected, "fixture-config") then AssertionPass else AssertionFail "wrong Harness run or config"))
                        (pure ())
                runScoped =
                    ScopedConfigVariant
                        (vid "v0")
                        (cid "a" :| [])
                        (\_ use -> use authority "fixture-config" (testingHarnessLifecycle (pure ()) (pure ())))
            result <- runSuiteSelection absentProductionData passthroughOwnership scoped [runScoped]
            case result of
                Right (Report rows) -> lookup "[v0] a" rows @?= Just Pass
                Left err -> assertFailure err
    , testCase "scoped assertions cannot change their registered case set" $
        Fixture.withFixtureHarnessAuthority $ \_ authority -> do
            let scoped = ScopedTestSuite (pure (Right ())) [fixtureCase "a"] $ \_ _ ->
                    TestSuite (pure (Right ())) (\_ _ -> pure ()) [fixtureCase "b"] (\_ _ -> pure AssertionPass) (pure ())
                runScoped =
                    ScopedConfigVariant
                        (vid "v0")
                        (cid "a" :| [])
                        (\_ use -> use authority "fixture-config" (testingHarnessLifecycle (pure ()) (pure ())))
            result <- runSuiteSelection absentProductionData passthroughOwnership scoped [runScoped]
            case result of
                Right (Report rows) -> case lookup "[v0] a" rows of
                    Just (LifecycleFailed reason) -> assertBool reason ("scoped suite changed its case registry" `isInfixOf` reason)
                    other -> assertFailure ("expected scoped registry refusal, got " <> show other)
                Left err -> assertFailure err
    , testCase "scoped assertions refuse a lifecycle without Harness authority" $ do
        forwards <- newIORef (0 :: Int)
        let scoped = ScopedTestSuite (pure (Right ())) [fixtureCase "a"] $ \_ _ ->
                TestSuite (pure (Right ())) (\_ _ -> pure ()) [fixtureCase "a"] (\_ _ -> pure AssertionPass) (pure ())
            unscoped =
                ConfigVariant
                    (vid "v0")
                    (cid "a" :| [])
                    (\_ use -> use (testingHarnessLifecycle (modifyIORef' forwards (+ 1)) (pure ())))
        result <- runSuiteSelection absentProductionData passthroughOwnership scoped [unscoped]
        case result of
            Right (Report rows) -> case lookup "[v0] a" rows of
                Just (LifecycleFailed reason) -> assertBool reason ("requires a Harness config authority" `isInfixOf` reason)
                other -> assertFailure ("expected unscoped refusal, got " <> show other)
            Left err -> assertFailure err
        readIORef forwards >>= (@?= 0)
    , testCase "emptySuite `all` renders 0/0 passed" $ do
        -- The empty matrix selects no variant, and the run is driven from exactly that selection.
        selected <- either (assertFailure . show) pure (selectTestMatrix (selector "all") emptyTestMatrix)
        length selected @?= 0
        let variants =
                [ ConfigVariant
                    (variantDraftId (selectedVariantDraft chosen))
                    (selectedVariantCaseIds chosen)
                    (\_ _ -> assertFailure "an empty selection ran a variant")
                | chosen <- selected
                ]
        outcome <- runSuiteSelection absentProductionData passthroughOwnership emptySuite variants
        case outcome of
            Right report -> assertBool "report card shows 0/0" ("0/0 passed" `isInfixOf` reportCard report)
            Left err -> assertFailure ("expected Right, got Left " ++ err)
    , testCase "the report card names each outcome distinctly, not one FAIL for all" $ do
        -- § Y/§ Z: an operator scanning the card must be able to tell a broken
        -- assertion from a refusal from a lifecycle break from leaked state.
        let card =
                reportCard
                    ( Report
                        [ ("passing", Pass)
                        , ("asserted", Fail "the marker was absent")
                        , ("refused", Refused "a production cluster is running")
                        , ("conflicted", Conflicted "conflict: expected the run's VM, observed a foreign VM")
                        , ("skipped", Unsupported "unsupported: no kube toolchain in this frame")
                        , ("broken", LifecycleFailed "kind create cluster failed")
                        , ("teardown", TeardownFailed "the VM did not stop")
                        ]
                    )
        assertBool ("counts only the pass: " ++ card) ("1/7 passed" `isInfixOf` card)
        mapM_
            (\expected -> assertBool ("card contains " ++ expected ++ ":\n" ++ card) (expected `isInfixOf` card))
            [ "PASS     passing"
            , "FAIL     asserted — the marker was absent"
            , "REFUSED  refused — a production cluster is running"
            , "CONFLICT conflicted — conflict: expected the run's VM, observed a foreign VM"
            , "SKIPPED  skipped — unsupported: no kube toolchain in this frame"
            , "BROKEN   broken — kind create cluster failed"
            , "LEAKED?  teardown — the VM did not stop"
            ]
        -- Every non-passing outcome is counted as a failure, and no outcome is
        -- silently treated as success.
        map
            caseResultPassed
            [ Pass
            , Fail "x"
            , Refused "x"
            , Conflicted "x"
            , Unsupported "x"
            , LifecycleFailed "x"
            , TeardownFailed "x"
            ]
            @?= [True, False, False, False, False, False, False]
    , {- A node that did not reach its target state already says which of the
      three it was, so the row the report card renders is that node's own outcome
      rather than one undifferentiated BROKEN (the test-harness phase). -}
      testCase "a bring-up failure carries the node's own outcome into its row" $ do
        classifyLifecycleReason
            "project up: [host] deploy-vm — launch: conflict: expected ours, observed foreign; delete it"
            @?= Just
                ( Conflicted
                    "project up: [host] deploy-vm — launch: conflict: expected ours, observed foreign; delete it"
                )
        classifyLifecycleReason "project up: [host] deploy-kind — kind: unsupported: no kube toolchain"
            @?= Just
                (Unsupported "project up: [host] deploy-kind — kind: unsupported: no kube toolchain")
        classifyLifecycleReason "project up: [host] deploy-kind — kind: refused: state this run does not own"
            @?= Just
                (Refused "project up: [host] deploy-kind — kind: refused: state this run does not own")
        -- A cause naming none of them stays an ordinary lifecycle failure rather
        -- than being guessed into one of the three.
        classifyLifecycleReason "docker: command not found" @?= Nothing
        -- A marker counts only where the node row puts it: a conflict quoted later in the
        -- message does not turn a refusal into a conflict, and a quoted "unsupported:" in
        -- an ordinary failure does not turn it into a skip.
        classifyLifecycleReason
            "project up: [host] deploy-vm — launch: refused: existing volume conflict: owned by another project"
            @?= Just
                ( Refused
                    "project up: [host] deploy-vm — launch: refused: existing volume conflict: owned by another project"
                )
        classifyLifecycleReason "docker build failed: unsupported: --platform flag" @?= Nothing
    , testCase "the observation the interpreter renders is the one the card classifies" $
        -- One shared marker, so a row printed by the chain and a row classified
        -- by the harness cannot drift apart.
        mapM_
            ( \(observation, expected) ->
                classifyLifecycleReason (T.unpack (observationDetail observation)) @?= Just expected
            )
            [
                ( StepConflict "ours" "foreign" "delete it"
                , Conflicted "conflict: expected ours, observed foreign; delete it"
                )
            , (StepUnsupported "no backend", Unsupported "unsupported: no backend")
            , (StepRefused "not ours", Refused "refused: not ours")
            ]
    , testCase "one selected variant opens one lifecycle for all of its cases" $ do
        lifecycleEntries <- newIORef (0 :: Int)
        forwardCalls <- newIORef (0 :: Int)
        reverseCalls <- newIORef (0 :: Int)
        let selected =
                ConfigVariant
                    (vid "v0")
                    (nonEmptyCaseIds ["a", "b"])
                    ( \_ body -> do
                        modifyIORef' lifecycleEntries (+ 1)
                        body
                            ( testingHarnessLifecycle
                                (modifyIORef' forwardCalls (+ 1))
                                (modifyIORef' reverseCalls (+ 1))
                            )
                    )
        outcome <- runSuiteSelection absentProductionData passthroughOwnership twoCaseSuite [selected]
        case outcome of
            Right (Report rs) -> map fst rs @?= ["[v0] a", "[v0] b"]
            Left err -> assertFailure ("expected Right, got Left " ++ err)
        readIORef lifecycleEntries >>= (@?= 1)
        readIORef forwardCalls >>= (@?= 1)
        readIORef reverseCalls >>= (@?= 1)
    , testCase "a named case runs only that case" $ do
        outcome <- runSuiteSelection absentProductionData passthroughOwnership twoCaseSuite [variant ["b"] "v0"]
        case outcome of
            Right (Report rs) -> map fst rs @?= ["[v0] b"]
            Left err -> assertFailure ("expected Right, got Left " ++ err)
    , testCase "a restart-spanning case keeps one row across fresh same-run lifecycle generations" $ do
        events <- newIORef []
        let record event = modifyIORef' events (++ [event])
            spanning = Case (cid "durable") AssertAcrossRestart
            suite =
                TestSuite
                    (pure (Right ()))
                    (\phase _ -> pure phase)
                    [spanning]
                    (\phase _ -> record (show phase) >> pure AssertionPass)
                    (record "verified")
            selected =
                ConfigVariant
                    (vid "v0")
                    (cid "durable" :| [])
                    ( \_ body ->
                        body
                            ( testingRestartingHarnessLifecycle
                                (record "up-1")
                                (record "destroy-1+up-2")
                                (record "destroy-2")
                            )
                    )
        outcome <- runSuiteSelection absentProductionData passthroughOwnership suite [selected]
        case outcome of
            Right (Report rows) -> rows @?= [("[v0] durable", Pass)]
            Left err -> assertFailure ("expected Right, got Left " ++ err)
        readIORef events
            >>= (@?= ["up-1", "BeforeRestart", "destroy-1+up-2", "AfterRestart", "destroy-2", "verified"])
    , testCase "restart failures classify and a sibling failure leaves the restart unexercised" $ do
        let restartRows restartAction cases verdict = do
                events <- newIORef ([] :: [String])
                let suite =
                        TestSuite
                            (pure (Right ()))
                            (\phase _ -> pure phase)
                            cases
                            (\phase ident -> modifyIORef' events (++ [show phase]) >> verdict phase ident)
                            (pure ())
                    selected =
                        ConfigVariant
                            (vid "v0")
                            (case map caseId cases of (first : more) -> first :| more; [] -> cid "once" :| [])
                            (\_ body -> body (testingRestartingHarnessLifecycle (pure ()) restartAction (pure ())))
                outcome <- runSuiteSelection absentProductionData passthroughOwnership suite [selected]
                seen <- readIORef events
                pure (outcome, seen)
            once = Case (cid "once") AssertOnce
            spanning = Case (cid "durable") AssertAcrossRestart
            spanningB = Case (cid "durable-b") AssertAcrossRestart
        (boomed, _) <- restartRows (ioError (userError "restart-boom")) [once, spanning] (\_ _ -> pure AssertionPass)
        case boomed of
            Right (Report rows) ->
                rows
                    @?= [ ("[v0] once", Pass)
                        , ("[v0] durable", LifecycleFailed "same-run restart failed: user error (restart-boom)")
                        ]
            Left err -> assertFailure err
        (refused, _) <- restartRows (throwIO (SafetyRefusal "foreign")) [once, spanning] (\_ _ -> pure AssertionPass)
        case refused of
            Right (Report rows) -> lookup "[v0] durable" rows @?= Just (Refused "foreign")
            Left err -> assertFailure err
        (skipped, phases) <-
            restartRows (throwIO (userError "must not run")) [spanning, spanningB] $ \_ ident ->
                pure (if caseId ident == cid "durable" then AssertionFail "red" else AssertionPass)
        case skipped of
            Right (Report rows) -> do
                lookup "[v0] durable-b" rows
                    @?= Just (LifecycleFailed "restart not exercised: a sibling restart-spanning case failed before the restart")
                assertBool "the failing row is a Fail" (case lookup "[v0] durable" rows of Just (Fail _) -> True; _ -> False)
            Left err -> assertFailure err
        phases @?= ["BeforeRestart", "BeforeRestart"]
        try @IOException (runHarnessRestart (testingHarnessLifecycle (pure ()) (pure ()))) >>= \attempt ->
            case attempt of
                Left err -> assertBool (show err) ("no fresh same-run invocation" `isInfixOf` show err)
                Right () -> assertFailure "a one-shot lifecycle restarted"
    , testCase "two variants loop with full teardown + spin-up, aggregating labeled rows" $ do
        events <- newIORef []
        acquisitions <- newIORef (0 :: Int)
        let record e = modifyIORef' events (e :)
            ownership =
                HarnessRunOwnership $ \safety body -> do
                    either (throwIO . SafetyRefusal) pure =<< safety
                    modifyIORef' acquisitions (+ 1)
                    acquisition <- readIORef acquisitions
                    let runName = "run-" ++ show acquisition
                    record ("own:" ++ runName)
                    (fmap (\result -> Right (result, Nothing)) (body (T.pack runName)))
                        `finally` record ("release:" ++ runName)
            ownedVariant label =
                ConfigVariant
                    (vid label)
                    (cid "a" :| [])
                    ( \runName body -> do
                        record ("config:" ++ T.unpack label ++ ":" ++ T.unpack runName)
                        body
                            ( testingHarnessLifecycle
                                (record ("up:" ++ T.unpack label))
                                (record "down")
                            )
                            `finally` record ("config-release:" ++ T.unpack label ++ ":" ++ T.unpack runName)
                    )
            suite =
                TestSuite
                    (pure (Right ()))
                    (\_ -> pure)
                    [fixtureCase "a"]
                    (\ident _ -> record ("assert:" ++ T.unpack (variantIdText ident)) >> pure AssertionPass)
                    (record "verified")
        outcome <- runSuiteSelection absentProductionData ownership suite [ownedVariant "v0", ownedVariant "v1"]
        seen <- reverse <$> readIORef events
        case outcome of
            Right (Report rs) -> map fst rs @?= ["[v0] a", "[v1] a"]
            Left err -> assertFailure ("expected Right, got Left " ++ err)
        -- Each variant owns a fresh run for its whole config/up/assert/down
        -- lifetime, and releases it before the next variant may acquire.
        seen
            @?= [ "own:run-1"
                , "config:v0:run-1"
                , "up:v0"
                , "assert:v0"
                , "down"
                , "verified"
                , "config-release:v0:run-1"
                , "release:run-1"
                , "own:run-2"
                , "config:v1:run-2"
                , "up:v1"
                , "assert:v1"
                , "down"
                , "verified"
                , "config-release:v1:run-2"
                , "release:run-2"
                ]
    , testCase "a variant that writes production data trips the wire and blocks every later variant" $
        withSystemTempDirectory "hostbootstrap-tripwire" $ \root -> do
            let production = root </> ".data"
            createDirectory production
            entered <- newIORef ([] :: [String])
            let variantWith label upAction =
                    ConfigVariant
                        (vid label)
                        (cid "a" :| [])
                        ( \_ body -> do
                            modifyIORef' entered (<> [T.unpack label])
                            body (testingHarnessLifecycle upAction (pure ()))
                        )
                suite = TestSuite (pure (Right ())) (\_ -> pure) [fixtureCase "a"] (\_ _ -> pure AssertionPass) (pure ())
            outcome <-
                runSuiteSelection
                    production
                    passthroughOwnership
                    suite
                    [variantWith "v0" (writeFile (production </> "leak") "x"), variantWith "v1" (pure ())]
            case outcome of
                Right (Report rs) -> do
                    map fst rs @?= ["[v0] a", "[v0] production-state tripwire", "[v1] a"]
                    case lookup "[v0] production-state tripwire" rs of
                        Just (TeardownFailed reason) -> assertBool ("the row names the changed path: " ++ reason) ("leak" `isInfixOf` reason)
                        other -> assertFailure ("expected a TeardownFailed tripwire row, got " ++ show other)
                    lookup "[v1] a" rs @?= Just (Refused "a prior variant changed production state")
                Left err -> assertFailure ("expected a report, got Left " ++ err)
            readIORef entered >>= (@?= ["v0"])
    , testCase "a production cluster that starts during a variant trips the wire" $ do
        started <- newIORef False
        let probe = do
                running <- readIORef started
                pure (if running then Left "a production cluster is running" else Right ())
            startingVariant =
                ConfigVariant
                    (vid "v0")
                    (cid "a" :| [])
                    (\_ body -> body (testingHarnessLifecycle (writeIORef started True) (pure ())))
            suite = TestSuite probe (\_ -> pure) [fixtureCase "a"] (\_ _ -> pure AssertionPass) (pure ())
        outcome <- runSuiteSelection absentProductionData passthroughOwnership suite [startingVariant]
        case outcome of
            Right (Report rs) ->
                lookup "[v0] production-state tripwire" rs @?= Just (TeardownFailed "a production cluster started")
            Left err -> assertFailure ("expected a report, got Left " ++ err)
    , testCase "two variants that leave production state alone raise no tripwire row" $
        withSystemTempDirectory "hostbootstrap-tripwire-quiet" $ \root -> do
            let production = root </> ".data"
            createDirectory production
            writeFile (production </> "existing") "x"
            let quietVariant label =
                    ConfigVariant (vid label) (cid "a" :| []) (\_ body -> body (testingHarnessLifecycle (pure ()) (pure ())))
                suite = TestSuite (pure (Right ())) (\_ -> pure) [fixtureCase "a"] (\_ _ -> pure AssertionPass) (pure ())
            outcome <- runSuiteSelection production passthroughOwnership suite [quietVariant "v0", quietVariant "v1"]
            case outcome of
                Right (Report rs) -> do
                    map fst rs @?= ["[v0] a", "[v1] a"]
                    assertBool "no row names the tripwire" (not (any (isInfixOf "production-state tripwire" . fst) rs))
                Left err -> assertFailure ("expected a report, got Left " ++ err)
    , testCase "an aborted bracket's verdict blocks later variants"
        $ forM_
            [
                ( "aborted with a verdict" :: String
                , toException (HarnessRunAborted (toException (userError "x")) (Just (HarnessModeCloseFailed "seeded")))
                , "[v0] mode close"
                )
            , ("a plain exception", toException (userError "plain"), "[v0] mode close")
            ]
        $ \(_label, raised, closeRow) -> do
            entered <- newIORef ([] :: [String])
            let ownership =
                    HarnessRunOwnership $ \_safety body -> do
                        _ <- body ("run-1" :: T.Text)
                        throwIO raised
                ownedVariant label =
                    ConfigVariant
                        (vid label)
                        (cid "a" :| [])
                        ( \_ body -> do
                            modifyIORef' entered (<> [T.unpack label])
                            body (testingHarnessLifecycle (pure ()) (pure ()))
                        )
                suite =
                    TestSuite
                        (pure (Right ()))
                        (\_ -> pure)
                        [fixtureCase "a"]
                        (\_ _ -> pure AssertionPass)
                        (pure ())
            outcome <- runSuiteSelection absentProductionData ownership suite [ownedVariant "v0", ownedVariant "v1"]
            readIORef entered >>= (@?= ["v0"])
            case outcome of
                Right (Report rows) -> do
                    assertBool ("no close row: " ++ show (map fst rows)) (closeRow `elem` map fst rows)
                    case [r | ("[v1] a", r) <- rows] of
                        [Refused _] -> pure ()
                        other -> assertFailure ("v1 was not refused: " ++ show other)
                Left err -> assertFailure ("expected Right, got Left " ++ err)
    , testCase "a post-sweep safety refusal keeps completed rows and refuses the rest" $ do
        probes <- newIORef (0 :: Int)
        entered <- newIORef ([] :: [String])
        let ownership =
                HarnessRunOwnership $ \_safety body -> do
                    modifyIORef' probes (+ 1)
                    count <- readIORef probes
                    if count > 1
                        then throwIO (SafetyRefusal "production appeared")
                        else Right . (\result -> (result, Nothing)) <$> body ("run-1" :: T.Text)
            ownedVariant label =
                ConfigVariant
                    (vid label)
                    (cid "a" :| [])
                    ( \_ body -> do
                        modifyIORef' entered (<> [T.unpack label])
                        body (testingHarnessLifecycle (pure ()) (pure ()))
                    )
            suite =
                TestSuite
                    (pure (Right ()))
                    (\_ -> pure)
                    [fixtureCase "a"]
                    (\_ _ -> pure AssertionPass)
                    (pure ())
        outcome <- runSuiteSelection absentProductionData ownership suite (map ownedVariant ["v0", "v1", "v2"])
        readIORef entered >>= (@?= ["v0"])
        case outcome of
            Right (Report rows) -> do
                map fst rows @?= ["[v0] a", "[v1] a", "[v2] a"]
                case map snd rows of
                    [Pass, Refused first, Refused second] -> do
                        first @?= "test run refused: production appeared"
                        second @?= first
                    other -> assertFailure ("unexpected rows: " ++ show other)
            Left err -> assertFailure ("expected Right, got Left " ++ err)
    , testCase "an ownership refusal is isolated to its variant" $ do
        attempts <- newIORef (0 :: Int)
        events <- newIORef []
        let ownership =
                HarnessRunOwnership $ \safety body -> do
                    either (throwIO . SafetyRefusal) pure =<< safety
                    modifyIORef' attempts (+ 1)
                    attempt <- readIORef attempts
                    if attempt == 1
                        then pure (Left "project mode is held")
                        else fmap (\result -> Right (result, Nothing)) (body "second-run")
            suite =
                TestSuite
                    (pure (Right ()))
                    (\_ ident -> modifyIORef' events (variantIdText ident :) >> pure ident)
                    [fixtureCase "a"]
                    (\_ _ -> pure AssertionPass)
                    (pure ())
        outcome <- runSuiteSelection absentProductionData ownership suite [variant ["a"] "v0", variant ["a"] "v1"]
        case outcome of
            Right (Report rs) -> do
                lookup "[v0] a" rs @?= Just (Refused "ownership refused: project mode is held")
                lookup "[v1] a" rs @?= Just Pass
            Left err -> assertFailure ("expected Right, got Left " ++ err)
        reverse <$> readIORef events >>= (@?= ["v1"])
    , testCase "a failed bring-up still runs teardown and isolates the variant" $ do
        events <- newIORef []
        let record e = modifyIORef' events (e :)
            -- v0's bring-up throws; v1's succeeds. v0 must still tear down, fail its
            -- case, and NOT abort v1.
            selectedVariant label =
                ConfigVariant
                    (vid label)
                    (cid "a" :| [])
                    ( \_ body ->
                        body
                            ( testingHarnessLifecycle
                                ( if label == "v0"
                                    then record "up:v0-boom" >> ioError (userError "project up kaboom")
                                    else record ("up:" ++ T.unpack label)
                                )
                                (record "down")
                            )
                    )
            suite =
                TestSuite
                    (pure (Right ()))
                    (\_ -> pure)
                    [fixtureCase "a"]
                    (\label _ -> record ("assert:" ++ T.unpack (variantIdText label)) >> pure AssertionPass)
                    (pure ())
        outcome <- runSuiteSelection absentProductionData passthroughOwnership suite [selectedVariant "v0", selectedVariant "v1"]
        seen <- reverse <$> readIORef events
        case outcome of
            Right (Report rs) -> do
                -- v0's case Fails (bring-up), v1's case Passes — the loop was not aborted.
                lookup "[v0] a" rs
                    @?= Just (LifecycleFailed "bring-up failed: user error (project up kaboom)")
                lookup "[v1] a" rs @?= Just Pass
            Left err -> assertFailure ("expected Right, got Left " ++ err)
        -- v0 tore down despite its failed bring-up; v1 ran normally.
        seen @?= ["up:v0-boom", "down", "up:v1", "assert:v1", "down"]
    , testCase "a failed teardown fails that variant instead of hiding a leak" $ do
        downCount <- newIORef (0 :: Int)
        verifiedCount <- newIORef (0 :: Int)
        let tearDown = do
                modifyIORef' downCount (+ 1)
                count <- readIORef downCount
                when (count == 1) (ioError (userError "destroy left managed state"))
            suite =
                TestSuite
                    (pure (Right ()))
                    (\_ -> pure)
                    [fixtureCase "a"]
                    (\_ _ -> pure AssertionPass)
                    (modifyIORef' verifiedCount (+ 1))
            selectedVariant label =
                ConfigVariant
                    (vid label)
                    (cid "a" :| [])
                    (\_ body -> body (testingHarnessLifecycle (pure ()) tearDown))
        outcome <- runSuiteSelection absentProductionData passthroughOwnership suite [selectedVariant "v0", selectedVariant "v1"]
        case outcome of
            Right (Report rs) -> do
                -- The assertions themselves passed; the *teardown* is what broke,
                -- so the per-case row is preserved and the variant carries a
                -- distinct TeardownFailed row that makes the report red.
                lookup "[v0] a" rs @?= Just Pass
                case lookup "[v0] teardown" rs of
                    Just (TeardownFailed msg) ->
                        assertBool
                            "teardown cause is reported"
                            ("destroy left managed state" `isInfixOf` msg)
                    other -> assertFailure ("expected v0 TeardownFailed, got " ++ show other)
                lookup "[v1] a" rs @?= Just Pass
                lookup "[v1] teardown" rs @?= Nothing
                allPassed (Report rs) @?= False
            Left err -> assertFailure ("expected Right, got Left " ++ err)
        -- The assertion-only absence check runs after a successful common
        -- reverse, never as a fallback when that interpreter itself failed.
        readIORef verifiedCount >>= (@?= 1)
    , testCase "ownership finalizer failures retain the successful report and name the failed stage" $ do
        let checkFailure failure expectedRow expectedReason = do
                let ownership =
                        HarnessRunOwnership $ \safety body -> do
                            either (throwIO . SafetyRefusal) pure =<< safety
                            report <- body "owned-run"
                            pure (Right (report, Just failure))
                outcome <- runSuiteSelection absentProductionData ownership twoCaseSuite [variant ["a"] "v0"]
                case outcome of
                    Right report@(Report rs) -> do
                        lookup "[v0] a" rs @?= Just Pass
                        lookup expectedRow rs @?= Just (TeardownFailed expectedReason)
                        allPassed report @?= False
                    Left err -> assertFailure ("expected Right, got Left " ++ err)
        checkFailure
            (HarnessDataRootCleanupFailed "the generated directory was replaced")
            "[v0] data-root cleanup"
            "the generated directory was replaced"
        checkFailure
            (HarnessGeneratedConfigCleanupFailed "the generated config was edited")
            "[v0] generated-config cleanup"
            "the generated config was edited"
        checkFailure
            (HarnessModeCloseFailed "the lease close lost its compare-and-swap")
            "[v0] mode close"
            "the lease close lost its compare-and-swap"
    , testCase "an unresolved ownership finalizer blocks every later variant" $ do
        events <- newIORef []
        let record event = modifyIORef' events (event :)
            ownership =
                HarnessRunOwnership $ \safety body -> do
                    either (throwIO . SafetyRefusal) pure =<< safety
                    record "own"
                    report <- body ("owned-run" :: T.Text)
                    record "finalize"
                    pure
                        ( Right
                            ( report
                            , Just (HarnessModeCloseFailed "the mode is still held")
                            )
                        )
            recordingVariant label =
                ConfigVariant
                    (vid label)
                    (cid "a" :| [])
                    ( \_ body -> do
                        record ("config:" ++ T.unpack label)
                        body
                            ( testingHarnessLifecycle
                                (record ("up:" ++ T.unpack label))
                                (record "down")
                            )
                    )
            suite =
                TestSuite
                    (pure (Right ()))
                    (\_ -> pure)
                    [fixtureCase "a"]
                    (\ident _ -> record ("assert:" ++ T.unpack (variantIdText ident)) >> pure AssertionPass)
                    (pure ())
        outcome <-
            runSuiteSelection
                absentProductionData
                ownership
                suite
                [recordingVariant "v0", recordingVariant "v1"]
        seen <- reverse <$> readIORef events
        case outcome of
            Right (Report rs) -> do
                lookup "[v0] a" rs @?= Just Pass
                lookup "[v0] mode close" rs
                    @?= Just (TeardownFailed "the mode is still held")
                case lookup "[v1] a" rs of
                    Just (Refused reason) ->
                        assertBool
                            ("refusal names the unresolved close: " ++ reason)
                            ("mode close failed: the mode is still held" `isInfixOf` reason)
                    other -> assertFailure ("expected v1 to be refused, got " ++ show other)
            Left err -> assertFailure ("expected Right, got Left " ++ err)
        -- The first variant's body finishes before finalization. Once that
        -- finalizer reports unresolved ownership, v1's config and lifecycle are
        -- never entered.
        seen @?= ["own", "config:v0", "up:v0", "assert:v0", "down", "finalize"]
    , testCase "a safety refusal never tears down state the harness did not own" $ do
        teardownCalls <- newIORef (0 :: Int)
        configEntries <- newIORef (0 :: Int)
        configExits <- newIORef (0 :: Int)
        let suite =
                TestSuite
                    (pure (Right ()))
                    (\_ -> pure)
                    [fixtureCase "a"]
                    (\_ _ -> pure AssertionPass)
                    (pure ())
            withConfig _runName body = do
                modifyIORef' configEntries (+ 1)
                body
                    ( testingHarnessLifecycle
                        (throwIO (SafetyRefusal "pre-existing managed VM"))
                        (modifyIORef' teardownCalls (+ 1))
                    )
                    `finally` modifyIORef' configExits (+ 1)
        outcome <- runSuiteSelection absentProductionData passthroughOwnership suite [ConfigVariant (vid "v0") (cid "a" :| []) withConfig]
        case outcome of
            Right (Report rs) ->
                -- A refusal is its own outcome: it is not an assertion failure and
                -- not a lifecycle break, and it carries the bare reason.
                lookup "[v0] a" rs @?= Just (Refused "pre-existing managed VM")
            Left err -> assertFailure ("expected Right, got Left " ++ err)
        readIORef teardownCalls >>= (@?= 0)
        readIORef configEntries >>= (@?= 1)
        readIORef configExits >>= (@?= 1)
    , testCase "a refusal after acquisition still reverses the exact lifecycle" $ do
        teardownCalls <- newIORef (0 :: Int)
        let reason = "refused: a later node found foreign state after an earlier acquisition"
            suite =
                TestSuite
                    (pure (Right ()))
                    (\_ -> pure)
                    [fixtureCase "a"]
                    (\_ _ -> pure AssertionPass)
                    (pure ())
            acquiredThenRefused =
                ConfigVariant
                    (vid "v0")
                    (cid "a" :| [])
                    ( \_ body ->
                        body
                            ( testingHarnessLifecycle
                                (throwIO (LifecycleFailure reason))
                                (modifyIORef' teardownCalls (+ 1))
                            )
                    )
        outcome <- runSuiteSelection absentProductionData passthroughOwnership suite [acquiredThenRefused]
        case outcome of
            Right (Report rs) ->
                lookup "[v0] a" rs @?= Just (Refused reason)
            Left err -> assertFailure ("expected Right, got Left " ++ err)
        readIORef teardownCalls >>= (@?= 1)
    , testCase "an assertion's pass or fail verdict becomes exactly the Pass or Fail row" $ do
        let suite =
                TestSuite
                    (pure (Right ()))
                    (\_ _ -> pure ())
                    [fixtureCase "a", fixtureCase "b"]
                    ( \_ chosen ->
                        pure
                            ( if caseIdText (caseId chosen) == "a"
                                then AssertionPass
                                else AssertionFail "no"
                            )
                    )
                    (pure ())
            verdictVariant =
                ConfigVariant
                    (vid "v0")
                    (cid "a" :| [cid "b"])
                    (\_ body -> body (testingHarnessLifecycle (pure ()) (pure ())))
        outcome <- runSuiteSelection absentProductionData passthroughOwnership suite [verdictVariant]
        case outcome of
            Right (Report rows) -> do
                lookup "[v0] a" rows @?= Just Pass
                lookup "[v0] b" rows @?= Just (Fail "no")
            Left err -> assertFailure ("expected Right, got Left " ++ err)
    , testCase "a bring-up LifecycleFailure renders its cause, never a bare ExitFailure 1" $ do
        -- The peer of the SafetyRefusal case (development_plan_standards § CC): a
        -- lifecycle step that throws a structured 'LifecycleFailure' must reach the
        -- report card as its carried reason (via 'displayException'), never the
        -- message-less "ExitFailure 1" a bare `die` would collapse to.
        let cause = "durable alias collision: /var/tmp/hostbootstrap-demo-data"
            suite =
                TestSuite
                    (pure (Right ()))
                    (\_ -> pure)
                    [fixtureCase "a"]
                    (\_ _ -> pure AssertionPass)
                    (pure ())
            failingVariant =
                ConfigVariant
                    (vid "v0")
                    (cid "a" :| [])
                    ( \_ body ->
                        body
                            ( testingHarnessLifecycle
                                (throwIO (LifecycleFailure cause))
                                (pure ())
                            )
                    )
        outcome <- runSuiteSelection absentProductionData passthroughOwnership suite [failingVariant]
        case outcome of
            Right (Report rs) ->
                case lookup "[v0] a" rs of
                    Just (LifecycleFailed msg) -> do
                        msg @?= "bring-up failed: " ++ cause
                        assertBool ("no bare ExitFailure: " ++ msg) (not ("ExitFailure" `isInfixOf` msg))
                        assertBool ("no leaked marker: " ++ msg) (not (lifecycleFailureMarker `isInfixOf` msg))
                    other -> assertFailure ("expected a legible lifecycle failure, got " ++ show other)
            Left err -> assertFailure ("expected Right, got Left " ++ err)
    ]
  where
    -- A stack-driven suite (label-aware bring-up, passing assertions) — exercises
    -- `runSuiteSelection`'s case selection over the new TestSuite shape.
    twoCaseSuite =
        TestSuite
            (pure (Right ()))
            (\_ -> pure)
            [fixtureCase "a", fixtureCase "b"]
            (\_ _ -> pure AssertionPass)
            (pure ())
    variant :: [T.Text] -> T.Text -> ConfigVariant T.Text
    variant cases label =
        ConfigVariant
            (vid label)
            (nonEmptyCaseIds cases)
            (\_ body -> body (testingHarnessLifecycle (pure ()) (pure ())))

{- | The engine's ownership seam under test: the exclusive-run bracket is
supplied by the command layer, so these cases exercise selection, isolation, and
reporting without taking real project-wide ownership of the working directory.
'protectedRunOwnership' is exercised separately below.
-}
passthroughOwnership :: HarnessRunOwnership T.Text
passthroughOwnership =
    HarnessRunOwnership $ \safety body -> do
        either (throwIO . SafetyRefusal) pure =<< safety
        fmap (\result -> Right (result, Nothing)) (body "fixture-run")

withProtectedRunOwnership ::
    FilePath ->
    FilePath ->
    FilePath ->
    (HarnessRunOwnership T.Text -> IO result) ->
    IO result
withProtectedRunOwnership stateRoot siblingDirectory dataParent use =
    Fixture.withFixtureInstalledProject $ \project ->
        use (protectedRunOwnership project stateRoot siblingDirectory dataParent)

{- | The out-of-process half of the concurrency case: attempt one full harness
run reservation against the same state root and HOLD it while the body runs, so
competitors overlap the winner rather than queueing behind it.

Exit 0 when the run was acquired, 3 when it was refused. The refusal reason is
printed so the racing test can report which exclusion fired.
-}
runHarnessAcquireProbe :: FilePath -> FilePath -> IO ()
runHarnessAcquireProbe stateRoot reasonPath =
    withProtectedRunOwnership
        stateRoot
        (stateRoot </> "nonexistent-sibling-dir")
        (stateRoot </> ".test_data")
        $ \ownership -> do
            outcome <-
                runWithOwnedRun ownership $ \_ ->
                    -- Hold the reservation until every competitor has written its refusal
                    -- file, so each attempt provably overlapped it. A reservation only one
                    -- process can see at a time is not the property under test. The bound is
                    -- only a backstop against a competitor that never reports.
                    holdUntilRefusals (2400 :: Int)
            case outcome of
                Right ((), Nothing) -> exitSuccess
                Right ((), Just failure) -> do
                    writeFile reasonPath (show failure)
                    exitWith (ExitFailure 4)
                Left reason -> do
                    writeFile reasonPath reason
                    -- Exit 3 is reserved for the stated live-run exclusion; any other
                    -- refusal is a different failure and exits 5.
                    exitWith (ExitFailure (if "liveness lock is held" `isInfixOf` reason then 3 else 5))
  where
    directory = takeDirectory reasonPath
    holdUntilRefusals 0 = pure ()
    holdUntilRefusals remaining = do
        names <- listDirectory directory
        if length (filter ("refusal-" `isPrefixOf`) names) >= 3
            then pure ()
            else threadDelay 25000 >> holdUntilRefusals (remaining - 1)

{- | The abandonment half: take the whole typed run, install its generated
config, announce readiness, and then block forever so the parent can hard-kill
this process. A hard kill is the point — an in-process exception still runs
'generalBracket'\'s release, so it proves nothing about the sweep.
-}
runHarnessAbandonProbe :: FilePath -> FilePath -> IO ()
runHarnessAbandonProbe stateRoot readyPath = do
    prepared <-
        Fixture.withFixtureInstalledProject $ \project ->
            withCanonicalProjectRoot stateRoot stateRoot $ \canonicalRoot -> do
                let ownership =
                        protectedProjectRunOwnership
                            project
                            canonicalRoot
                            (SiblingDirectory stateRoot)
                            (DataParent (stateRoot </> ".test_data"))
                runWithOwnedRun ownership $ \owned -> do
                    installed <- acquireOwnedRunConfig owned "-- generated by the abandoned run\n"
                    case installed of
                        Left reason -> die reason
                        Right _ -> do
                            writeFile readyPath (ownedHarnessConfigPath owned)
                            threadDelay 600000000
    outcome <- either (die . show) pure prepared
    die ("the abandon probe was expected to be killed, not to finish: " ++ show outcome)

{- | The bound-abandonment half: take the whole typed run, persist and bind its plan snapshot, announce the
run's id, and block so the parent can hard-kill this process. Only a real kill leaves the bound lease the
sweep must resolve, because an in-process exception still runs the bracket's finalizers and closes it.
-}
runHarnessBoundAbandonProbe :: FilePath -> FilePath -> IO ()
runHarnessBoundAbandonProbe stateRoot readyPath = do
    prepared <-
        Fixture.withFixtureInstalledProject $ \project ->
            withCanonicalProjectRoot stateRoot stateRoot $ \canonicalRoot -> do
                let ownership = protectedProjectRunOwnership project canonicalRoot (SiblingDirectory stateRoot) (DataParent (stateRoot </> ".test_data"))
                runWithOwnedRun ownership $ \owned ->
                    withOwnedHarnessRoot owned $ \_store _project root _closeControl -> do
                        let unbound = harnessRootUnboundLease root
                        canonical <- canonicalHarnessSnapshot
                        persisted <- persistCanonicalPlanSnapshot unbound 1 canonical
                        either (die . show) pure persisted
                        verified <- verifyPlanSnapshot unbound $ \snapshot -> do
                            bound <- bindRunLease unbound snapshot (\_ -> pure ())
                            either (die . T.unpack . leaseConflictMessage) (const (pure (Right ()))) bound
                        either (die . show) pure verified
                        writeFile readyPath (T.unpack (runIdText (harnessRootRunId root)))
                        threadDelay 600000000
    outcome <- either (die . show) pure prepared
    die ("the bound-abandon probe was expected to be killed: " ++ show outcome)

{- | Use the invoked executable's real project identity for all three origin
families, then leave a bound, pre-effect run for exact successor recovery.
-}
runHarnessConfiglessRootReleaseProbe :: FilePath -> IO ()
runHarnessConfiglessRootReleaseProbe root =
    Fixture.withFixtureInstalledProject $ \project -> do
        let config = root </> T.unpack (Authority.installedProjectName project) <> ".dhall"
        anchored <- withCanonicalProjectRoot root root $ \canonicalRoot -> do
            let ownership =
                    protectedProjectRunOwnership
                        project
                        canonicalRoot
                        (SiblingDirectory root)
                        (DataParent (root </> ".test_data"))
            admitted <- runWithOwnedRun ownership (\_ -> doesFileExist config)
            admitted @?= Right (False, Nothing)
        either (assertFailure . show) pure anchored

runHarnessIdentityProbe :: FilePath -> FilePath -> IO ()
runHarnessIdentityProbe stateRoot readyPath = do
    prepared <-
        Fixture.withFixtureInstalledProject $ \project ->
            withCanonicalProjectRoot stateRoot stateRoot $ \canonicalRoot -> do
                let ownership = protectedProjectRunOwnership project canonicalRoot (SiblingDirectory stateRoot) (DataParent (stateRoot </> ".test_data"))
                runWithOwnedRun ownership $ \owned -> do
                    installed <- acquireOwnedRunConfig owned "-- generated for the project identity probe\n"
                    either die (const (pure ())) installed
                    withOwnedHarnessRoot owned $ \_store _project root _closeControl -> do
                        let unbound = harnessRootUnboundLease root
                        canonical <- canonicalHarnessSnapshot
                        persisted <- persistCanonicalPlanSnapshot unbound 1 canonical
                        either (die . show) pure persisted
                        verified <- verifyPlanSnapshot unbound $ \snapshot -> do
                            bound <- bindRunLease unbound snapshot (\_ -> pure ())
                            either (die . T.unpack . leaseConflictMessage) (const (pure (Right ()))) bound
                        either (die . show) pure verified
                    writeFile readyPath (ownedHarnessConfigPath owned)
                    threadDelay 600000000
    outcome <- either (die . show) pure prepared
    die ("the identity probe was expected to be killed: " ++ show outcome)

{- | Leave one real protected-store recovery boundary behind, publish readiness,
and wait to be hard-killed. The successor entry below opens the same store; no
production crash hook or in-process exception participates in this fixture.
-}
runRecoveryInterruptionProbe :: FilePath -> FilePath -> String -> IO ()
runRecoveryInterruptionProbe stateRoot readyPath boundary =
    recoveryInterruptionSetup stateRoot boundary $ do
        let pendingPath = readyPath ++ ".pending"
        writeFile pendingPath boundary
        renameFile pendingPath readyPath
        threadDelay 600000000

-- | Reopen and drive the exact state published by 'runRecoveryInterruptionProbe'.
runRecoveryInterruptionSuccessor :: FilePath -> FilePath -> String -> IO ()
runRecoveryInterruptionSuccessor stateRoot resultPath boundary =
    recoveryInterruptionOwnership stateRoot $ \ownership -> case boundary of
        _ | boundary `elem` ["owned-resource-settled", "owned-forest-partial"] -> do
            first <- runWithOwnedRun ownership (\_ -> pure ())
            second <- runWithOwnedRun ownership (\_ -> pure ())
            case (first, second) of
                (Right ((), Nothing), Right ((), Nothing)) -> writeFile resultPath "converged\n"
                other -> die ("owned-resource recovery did not converge: " ++ show other)
        "closing-persisted" -> do
            store <- either (die . show) pure =<< openProtectedStore (stateRoot </> "closing-store")
            observed <- withProtectedEntry store $ \session -> do
                state <- readProjectJournalState session "interruption-plan"
                reopened <- openProjectJournal session "interruption-plan"
                pure (Right (state, reopened))
            case observed of
                Right (Right (ClosingProject 7), Left (SessionProjectClosing "interruption-plan")) -> writeFile resultPath "converged\n"
                other -> die ("persisted Closing did not fence a successor permit: " ++ show other)
        _ -> die ("unknown recovery interruption boundary: " ++ boundary)

-- | A host that owns a VM frame, so the recovered forest releases the vm before the host.
twoFrameForestPlan :: StepPlan
twoFrameForestPlan =
    either (error . show) id $
        mkStepPlan
            [ descendsVia localContext (deployVMStep "provider" (StepFrame "host" "Host") (const (pure StepChanged)))
            , deployKindStep "cluster" (StepFrame "vm" "VM") (const (pure StepChanged))
            ]

recoveryInterruptionSetup :: FilePath -> String -> IO () -> IO ()
recoveryInterruptionSetup stateRoot boundary ready =
    Fixture.withFixtureInstalledProject $ \project -> do
        prepared <- withCanonicalProjectRoot stateRoot stateRoot $ \canonicalRoot -> do
            store <-
                either (die . show) pure
                    =<< openProtectedStore
                        ( canonicalProjectRootPath canonicalRoot
                            </> harnessAuthorityStoreDirectory
                            </> T.unpack (Authority.installedProjectName project)
                        )
            case boundary of
                "owned-resource-settled" ->
                    withCanonicalResourceFixture $ \snapshot records -> do
                        abandonBoundRunWithResources store project snapshot records
                        ready
                "owned-forest-partial" ->
                    withCanonicalResourceFixtureFor twoFrameForestPlan $ \snapshot records -> do
                        abandonBoundRunWithResources store project snapshot records
                        -- Child first: the vm release is recorded, then the host release announces readiness and is killed.
                        let eventsPath = stateRoot </> "recovery.events"
                            executor = fixtureRecoveredResourceExecutor $ \frame ->
                                if frame == "host"
                                    then ready >> pure (Right ())
                                    else appendFile eventsPath (T.unpack frame ++ "\n") >> pure (Right ())
                            ownership = protectedProjectRunOwnershipWithRecovery executor project canonicalRoot (SiblingDirectory stateRoot) (DataParent (stateRoot </> ".test_data"))
                        swept <- runWithOwnedRun ownership (\_ -> pure ())
                        die ("the forest probe was expected to be killed: " ++ show (either id (const "settled") swept))
                "harness-terminal-close" ->
                    interruptedHarnessClose project canonicalRoot stateRoot ready
                "closing-persisted" -> do
                    closingStore <- either (die . show) pure =<< openProtectedStore (stateRoot </> "closing-store")
                    persisted <- withProtectedEntry closingStore $ \session -> do
                        opened <- openProjectJournal session "interruption-plan"
                        case opened of
                            Left failure -> pure (Right (Left failure))
                            Right permit -> do
                                closing <- beginClosingProject session "interruption-plan" 7 permit
                                case closing of
                                    Left failure -> pure (Right (Left failure))
                                    Right _ -> ready >> pure (Right (Right ()))
                    either (die . show) (either (die . show) pure) persisted
                _ -> die ("unknown recovery interruption boundary: " ++ boundary)
        either (die . show) pure prepared

interruptedHarnessClose ::
    Authority.InstalledProjectIdentity projectId ->
    CanonicalProjectRoot rootScope rootId ->
    FilePath ->
    IO () ->
    IO ()
interruptedHarnessClose project canonicalRoot stateRoot ready = do
    let ownership = protectedProjectRunOwnership project canonicalRoot (SiblingDirectory stateRoot) (DataParent (stateRoot </> ".test_data"))
    outcome <- runWithOwnedRun ownership $ \owned -> do
        _ <- expectRight =<< acquireOwnedRunConfig owned "-- interrupted Harness terminal close\n"
        withOwnedHarnessRoot owned $ \store installed root _closeControl -> do
            scoped <- withCanonicalProjectRoot (ownedHarnessConfigPath owned) stateRoot $ \runRoot -> do
                let harness = harnessRootHarnessAuthority root
                    unbound = harnessRootUnboundLease root
                    value =
                        Fixture.defaultProjectConfig
                            (Authority.installedProjectName installed)
                            (T.pack (canonicalProjectRootPath runRoot))
                            Context.TestHarness
                graph <-
                    expectRight $
                        mkStepPlan
                            [contextInitStep "close fixture" (StepFrame "test-harness-0" "test-harness") (const (pure StepChanged))]
                opened <- withHarnessLifecycleProfile
                    (Authority.rootScopeAuthority (harnessRootAuthority root))
                    harness
                    (harnessRootRunId root)
                    (harnessActiveMode (harnessRootModeLease root))
                    unbound
                    $ \profile ->
                        withHarnessProjectCodec @Fixture.ProjectConfig (V.harnessConfigAuthority harness) $ \codec -> do
                            validated <- withValidatedConfig codec value $ \_ config -> do
                                drafts <- expectRight (planDraftsFromValidatedBuilder runRoot config (\_ _ -> Right graph))
                                action <- expectRight $ withProjectPlan profile runRoot config drafts $ \plan -> do
                                    persisted <- withPersistedPlanSnapshot (harnessRootAuthority root) unbound plan $ \_ _ _ bound _ -> do
                                        closing <- expectRight $ withCurrentFrame plan (Fixture.context value) $ \current _ _ -> do
                                            let projection = Teardown.teardownPlan plan current Authority.ProjectDestroy
                                            forest <- expectRight (Teardown.openTeardownForest projection)
                                            completed <-
                                                expectRight
                                                    =<< Teardown.driveTeardownForest
                                                        forest
                                                        (\_ -> pure Teardown.TeardownReleased)
                                                        (\_ _ -> pure Teardown.TeardownReleased)
                                                        (\_ _ -> pure (Left "unexpected child descent"))
                                                        (\_ _ -> pure ())
                                            subtree <- expectRight (Teardown.verifySubtreeSettled projection completed)
                                            settled <- expectRight (Teardown.verifyDestroySettled plan current subtree)
                                            expectRight
                                                =<< withProtectedEntry
                                                    store
                                                    ( \session -> do
                                                        let digest = stablePlanSnapshotDigest (renderSnapshot plan)
                                                        _ <- expectRight =<< openProjectJournal session digest
                                                        sessions <- expectRight =<< verifyAllSessionsClosed session digest
                                                        closure <- expectRight (destroySettledClosure bound sessions settled)
                                                        _ <-
                                                            expectRight
                                                                =<< authorizeHarnessClose
                                                                    session
                                                                    installed
                                                                    (currentHarnessCloseRoot root)
                                                                    (harnessRootModeLease root)
                                                                    bound
                                                                    sessions
                                                                    closure
                                                        ready
                                                        pure (Right ())
                                                    )
                                        closing
                                    expectRight persisted
                                action
                            expectRight validated
                expectRight opened >>= id
            expectRight scoped
    assertFailure ("interruption probe returned after authorizing close: " <> show outcome)

recoveryInterruptionOwnership ::
    FilePath ->
    (forall projectId. HarnessRunOwnership (OwnedHarnessRoot projectId) -> IO ()) ->
    IO ()
recoveryInterruptionOwnership stateRoot use =
    Fixture.withFixtureInstalledProject $ \project -> do
        prepared <- withCanonicalProjectRoot stateRoot stateRoot $ \canonicalRoot -> do
            let eventsPath = stateRoot </> "recovery.events"
                executor = fixtureRecoveredResourceExecutor $ \frame -> do
                    appendFile eventsPath (T.unpack frame ++ "\n")
                    pure (Right ())
            use
                ( protectedProjectRunOwnershipWithRecovery
                    executor
                    project
                    canonicalRoot
                    (SiblingDirectory stateRoot)
                    (DataParent (stateRoot </> ".test_data"))
                )
        either (die . show) pure prepared

{- | Run one case against a fresh temporary state root with the /typed/
production ownership bracket — the one the command path uses, so the sibling
config path is derived from installed project identity rather than supplied.
-}
withTypedOwnership ::
    ( forall projectId.
      T.Text ->
      FilePath ->
      HarnessRunOwnership (OwnedHarnessRoot projectId) ->
      IO ()
    ) ->
    IO ()
withTypedOwnership action =
    withSystemTempDirectory "hostbootstrap-typed-run" $ \root -> do
        prepared <-
            Fixture.withFixtureInstalledProject $ \project ->
                withCanonicalProjectRoot root root $ \canonicalRoot ->
                    action
                        (Authority.installedProjectName project)
                        root
                        ( protectedProjectRunOwnership
                            project
                            canonicalRoot
                            (SiblingDirectory root)
                            (DataParent (root </> ".test_data"))
                        )
        either (assertFailure . show) pure prepared

{- | Leave one __abandoned bound__ run in the store the production ownership
bracket will sweep, carrying the given recorded revision kind (and, optionally,
a recorded effect so the no-resources proof has something to refuse), then hand
that bracket to the body.

The run is abandoned the way a killed one is: its lease is bound to a persisted
snapshot and never closed. Everything here goes through the same public openers
production uses, so what the body exercises is the real sweep rather than a
stand-in for it.
-}
withAbandonedMigrationRecording ::
    OpenRevisionKind ->
    Bool ->
    (forall projectId. HarnessRunOwnership (OwnedHarnessRoot projectId) -> IO ()) ->
    IO ()
withAbandonedMigrationRecording kind recordEffect body =
    withSystemTempDirectory "hostbootstrap-abandoned-migration" $ \root -> do
        prepared <-
            Fixture.withFixtureInstalledProject $ \project ->
                withCanonicalProjectRoot root root $ \canonicalRoot -> do
                    -- The exact store the ownership bracket sweeps: derived
                    -- from the *canonical* root and namespaced by installed
                    -- project identity, as `protectedProjectRunOwnership`
                    -- derives it. Opening a differently-spelled path would
                    -- seed a store nothing under test ever reads.
                    store <-
                        either (assertFailure . show) pure
                            =<< openProtectedStore
                                ( canonicalProjectRootPath canonicalRoot
                                    </> harnessAuthorityStoreDirectory
                                    </> T.unpack (Authority.installedProjectName project)
                                )
                    abandonBoundRunWithMigration store project kind recordEffect
                    body
                        ( protectedProjectRunOwnership
                            project
                            canonicalRoot
                            (SiblingDirectory root)
                            (DataParent (root </> ".test_data"))
                        )
        either (assertFailure . show) pure prepared

withAbandonedResourceOwnership ::
    Bool ->
    Maybe String ->
    ( forall projectId.
      FilePath ->
      IORef [T.Text] ->
      HarnessRunOwnership (OwnedHarnessRoot projectId) ->
      HarnessRunOwnership (OwnedHarnessRoot projectId) ->
      IO ()
    ) ->
    IO ()
withAbandonedResourceOwnership released replacementConfig body =
    withSystemTempDirectory "hostbootstrap-abandoned-resource" $ \root -> do
        prepared <-
            Fixture.withFixtureInstalledProject $ \project ->
                withCanonicalProjectRoot root root $ \canonicalRoot -> do
                    store <-
                        either (assertFailure . show) pure
                            =<< openProtectedStore
                                ( canonicalProjectRootPath canonicalRoot
                                    </> harnessAuthorityStoreDirectory
                                    </> T.unpack (Authority.installedProjectName project)
                                )
                    let prepare snapshot records = do
                            abandonBoundRunWithResources store project snapshot records
                            let deletedConfig = root </> T.unpack (Authority.installedProjectName project) ++ ".dhall"
                            writeFile deletedConfig "this config was edited after the kill"
                            removeFile deletedConfig
                            mapM_ (writeFile deletedConfig) replacementConfig
                            observed <- newIORef []
                            let successfulExecutor = fixtureRecoveredResourceExecutor $ \frame -> do
                                    modifyIORef' observed (<> [frame])
                                    pure (Right ())
                                refusingExecutor = fixtureRecoveredResourceExecutor $ \frame -> do
                                    modifyIORef' observed (<> [frame])
                                    pure (Left "seeded recovered backend refusal")
                                ownership executor =
                                    protectedProjectRunOwnershipWithRecovery
                                        executor
                                        project
                                        canonicalRoot
                                        (SiblingDirectory root)
                                        (DataParent (root </> ".test_data"))
                            body deletedConfig observed (ownership refusingExecutor) (ownership successfulExecutor)
                    if released
                        then withCanonicalReleasedResourceFixture prepare
                        else withCanonicalResourceFixture prepare
        either (assertFailure . show) pure prepared

-- | One abandoned bound run holding an owned resource, with the store its sweep reads and an ownership bracket per executor.
withAbandonedResourceStore ::
    ( forall projectId.
      ProtectedStore ->
      (RecoveredResourceExecutor -> HarnessRunOwnership (OwnedHarnessRoot projectId)) ->
      IO ()
    ) ->
    IO ()
withAbandonedResourceStore = withAbandonedResourceStoreFrom withCanonicalResourceFixture

withAbandonedResourceStoreFrom ::
    ((CanonicalPlanSnapshot -> [(T.Text, ByteString)] -> IO ()) -> IO ()) ->
    ( forall projectId.
      ProtectedStore ->
      (RecoveredResourceExecutor -> HarnessRunOwnership (OwnedHarnessRoot projectId)) ->
      IO ()
    ) ->
    IO ()
withAbandonedResourceStoreFrom = withAbandonedResourceStoreFromJournal Nothing

withAbandonedResourceStoreFromJournal ::
    Maybe (T.Text, T.Text) ->
    ((CanonicalPlanSnapshot -> [(T.Text, ByteString)] -> IO ()) -> IO ()) ->
    ( forall projectId.
      ProtectedStore ->
      (RecoveredResourceExecutor -> HarnessRunOwnership (OwnedHarnessRoot projectId)) ->
      IO ()
    ) ->
    IO ()
withAbandonedResourceStoreFromJournal operation fixture body =
    withSystemTempDirectory "hostbootstrap-abandoned-resource-store" $ \root -> do
        prepared <-
            Fixture.withFixtureInstalledProject $ \project ->
                withCanonicalProjectRoot root root $ \canonicalRoot -> do
                    store <-
                        either (assertFailure . show) pure
                            =<< openProtectedStore
                                ( canonicalProjectRootPath canonicalRoot
                                    </> harnessAuthorityStoreDirectory
                                    </> T.unpack (Authority.installedProjectName project)
                                )
                    fixture $ \snapshot records -> do
                        abandonBoundRunWithJournal operation store project snapshot records
                        body store $ \executor ->
                            protectedProjectRunOwnershipWithRecovery
                                executor
                                project
                                canonicalRoot
                                (SiblingDirectory root)
                                (DataParent (root </> ".test_data"))
        either (assertFailure . show) pure prepared

-- Obtain ordinary canonical data while its genuine plan fixture is alive, then
-- finish that fixture before any caller's deliberate hard-kill waiting point.
canonicalHarnessSnapshot :: IO CanonicalPlanSnapshot
canonicalHarnessSnapshot = withCanonicalResourceFixture (\snapshot _records -> pure snapshot)

abandonBoundRunWithResources ::
    ProtectedStore ->
    Authority.InstalledProjectIdentity projectId ->
    CanonicalPlanSnapshot ->
    [(T.Text, ByteString)] ->
    IO ()
abandonBoundRunWithResources = abandonBoundRunWithJournal Nothing

abandonBoundRunWithJournal ::
    Maybe (T.Text, T.Text) ->
    ProtectedStore ->
    Authority.InstalledProjectIdentity projectId ->
    CanonicalPlanSnapshot ->
    [(T.Text, ByteString)] ->
    IO ()
abandonBoundRunWithJournal operation store project snapshot records = do
    swept <- recoverAbandonedHarnessRuns store project resolvesNothing resolvesNothing
    proof <- either (assertFailure . show) pure swept
    outcome <-
        withHarnessRoot
            store
            project
            Authority.ProjectUp
            (harnessPreconditions project "/nonexistent-hostbootstrap-dir" (pure False))
            proof
            ( \harnessRoot -> do
                let unbound = harnessRootUnboundLease harnessRoot
                persisted <- persistCanonicalPlanSnapshot unbound 1 snapshot
                case persisted of
                    Left failure -> pure (Left failure)
                    Right () -> do
                        bound <-
                            verifyPlanSnapshot unbound $ \verified -> do
                                result <- bindRunLease unbound verified (\_ -> pure ())
                                either
                                    (assertFailure . T.unpack . leaseConflictMessage)
                                    (const (pure (Right ())))
                                    result
                        case bound of
                            Left failure -> pure (Left failure)
                            Right () -> do
                                forM_ operation $ \(key, phase) ->
                                    recordFixtureDisposition
                                        store
                                        (Authority.rootAuthorityEpoch (harnessRootAuthority harnessRoot))
                                        (RecoveryPlan.canonicalPlanSnapshotDigest snapshot)
                                        key
                                        "fixture"
                                        "attempt-without-resource-record"
                                        phase
                                inModeEntry store $ \session -> do
                                    written <- mapM (writeCanonicalResource session) records
                                    pure (sequence_ written)
            )
    either (assertFailure . show) pure outcome
  where
    writeCanonicalResource session (rawKey, bytes) = do
        key <- either (assertFailure . show) pure (mkRecordKey rawKey)
        result <- compareAndSwapProtectedRecord session key ExpectAbsent bytes
        pure (either (Left . ModeStoreFailure) (const (Right ())) result)

{- | Take a harness run all the way to a bound lease and then walk away from it,
recording the migration side of the barrier it was on.
-}
abandonBoundRunWithMigration ::
    ProtectedStore ->
    Authority.InstalledProjectIdentity projectId ->
    OpenRevisionKind ->
    Bool ->
    IO ()
abandonBoundRunWithMigration store project kind recordEffect = do
    swept <- recoverAbandonedHarnessRuns store project resolvesNothing resolvesNothing
    proof <- either (assertFailure . show) pure swept
    outcome <-
        withHarnessRoot
            store
            project
            Authority.ProjectUp
            (harnessPreconditions project "/nonexistent-hostbootstrap-dir" (pure False))
            proof
            ( \harnessRoot -> do
                let run = harnessRootRunId harnessRoot
                    unbound = harnessRootUnboundLease harnessRoot
                canonical <- canonicalHarnessSnapshot
                persisted <- persistCanonicalPlanSnapshot unbound 1 canonical
                case persisted of
                    Left failure -> pure (Left failure)
                    Right () -> do
                        bound <-
                            verifyPlanSnapshot unbound $ \snapshot -> do
                                outcome <- bindRunLease unbound snapshot (\_ -> pure ())
                                either
                                    (assertFailure . T.unpack . leaseConflictMessage)
                                    (const (pure (Right ())))
                                    outcome
                        case bound of
                            Left failure -> pure (Left failure)
                            Right () -> inModeEntry store $ \session -> do
                                marked <- either (Left . ModeStoreFailure) Right <$> writeRawOpenRevision session project (runIdText run) kind
                                case marked of
                                    Left failure -> pure (Left failure)
                                    Right ()
                                        | recordEffect -> recordRunEffect session project run
                                        | otherwise -> pure (Right ())
            )
    either (assertFailure . show) pure outcome

{- | Write one effect-shaped record for a run, which is what
@verifyNoProjectResourcesAcquired@ refuses on.
-}
recordRunEffect ::
    ProtectedSession session ->
    Authority.InstalledProjectIdentity projectId ->
    RunId runId ->
    IO (Either ModeError ())
recordRunEffect session project run = do
    encodedProject <- either (assertFailure . show) pure (mkRecordName (Authority.installedProjectName project))
    encodedRun <- either (assertFailure . show) pure (mkRecordName (runIdText run))
    key <-
        either (assertFailure . show) pure $
            mkRecordKey
                ( "effect."
                    <> encodedProject
                    <> recordTupleSeparator
                    <> encodedRun
                    <> recordTupleSeparator
                    <> "seeded"
                )
    written <- compareAndSwapProtectedRecord session key ExpectAbsent "seeded effect"
    pure (either (Left . ModeStoreFailure) (const (Right ())) written)

-- | A sweep fold that resolves nothing, used only to obtain the empty-set proof.
resolvesNothing :: VerifiedIncompleteRunLease projectId -> IO (Either ModeError ())
resolvesNothing _ = pure (Right ())

inModeEntry ::
    ProtectedStore ->
    (forall session. ProtectedSession session -> IO (Either ModeError result)) ->
    IO (Either ModeError result)
inModeEntry store action = do
    outcome <- withProtectedEntry store (fmap Right . action)
    pure (either (Left . ModeStoreFailure) id outcome)

{- | Wait for a probe process to announce readiness. The probe writes the file
only after it holds both the run and its generated config, so the parent never
kills it before there is any state to abandon.

The wait ends on the probe's own outcome, readiness or exit, not on a short
clock: a loaded host can start the probe slowly. The two-minute bound is only
a backstop against a probe that neither announces nor exits.
-}
awaitFile :: ProcessHandle -> FilePath -> IO ()
awaitFile probe path = go (6000 :: Int)
  where
    go 0 = assertFailure ("the probe neither announced readiness nor exited at " ++ path)
    go remaining = do
        present <- doesFileExist path
        if present
            then do
                -- The probe writes the path in one call, but wait for a
                -- non-empty read so a zero-length observation cannot race it.
                contents <- readFile' path
                if null contents then retry remaining else pure ()
            else do
                exited <- getProcessExitCode probe
                case exited of
                    Just code -> assertFailure ("the probe exited with " ++ show code ++ " before announcing readiness at " ++ path)
                    Nothing -> retry remaining
    retry remaining = threadDelay 20000 >> go (remaining - 1)

ownershipCases :: [TestTree]
ownershipCases =
    [ testCase "self-created .test_data is removed; a found one is preserved" $ do
        selfCreatedTestDataRemoval False testDataRoot @?= [testDataRoot]
        selfCreatedTestDataRemoval True testDataRoot @?= []
    , testCase "real case and underscore project identities keep exact origin records and recovery" $
        withSystemTempDirectory "hostbootstrap-project-key-cases" $ \directory -> do
            self <- getExecutablePath
            identities <- mapM (harnessIdentityRecoveryCase self directory) ["Build", "build", "a_b", "aB"]
            length (nub (map T.toCaseFold identities)) @?= 4
    , testCase "a persisted Harness close reclaims both owned objects before the next run" $
        withTypedOwnership $ \projectName root ownership -> do
            self <- getExecutablePath
            let readyPath = root </> "closing-ready"
                parent = root </> ".test_data"
                configPath = root </> T.unpack projectName ++ ".dhall"
            child <-
                spawnProcess
                    self
                    ["--hostbootstrap-recovery-interruption-probe", root, readyPath, "harness-terminal-close"]
            run <-
                ( do
                    awaitFile child readyPath
                    generations <- listDirectory parent
                    case generations of
                        [generation] -> pure generation
                        _ -> assertFailure ("expected one abandoned data generation, got " <> show generations)
                )
                    `finally` (terminateProcess child >> waitForProcess child >> pure ())
            doesDirectoryExist (parent </> run) >>= (@?= True)
            doesFileExist configPath >>= (@?= True)
            next <- runWithOwnedRun ownership $ \owned ->
                withOwnedHarnessRoot owned $ \store project nextRoot _ -> do
                    assertBool "a fresh Harness run was admitted" (runIdText (harnessRootRunId nextRoot) /= T.pack run)
                    doesDirectoryExist (parent </> run) >>= (@?= False)
                    doesFileExist configPath >>= (@?= False)
                    encodedProject <- expectRight (mkRecordName (Authority.installedProjectName project))
                    encodedRun <- expectRight (mkRecordName (T.pack run))
                    key <- expectRight (mkRecordKey ("lease." <> encodedProject <> recordTupleSeparator <> encodedRun))
                    lease <- expectRight =<< withProtectedEntry store (\session -> readProtectedRecord session key)
                    case lease of
                        Just record ->
                            assertBool
                                "the abandoned lease is Closed"
                                ("closed\t" `ByteString.isPrefixOf` protectedRecordBytes record)
                        Nothing -> assertFailure "the abandoned lease disappeared"
            next @?= Right ((), Nothing)
    , testCase "an escaped root cannot acquire a generated config after its run closed" $
        withTypedOwnership $ \projectName root ownership -> do
            escaped <- runWithOwnedRun ownership (\owned -> pure owned)
            case escaped of
                Right (owned, Nothing) -> do
                    refused <- acquireOwnedRunConfig owned "-- must not install\n"
                    case refused of
                        Left reason -> assertBool reason ("no longer the open Harness run" `isInfixOf` reason)
                        Right _ -> assertFailure "a closed run's root installed a config"
                    doesFileExist (root </> T.unpack projectName ++ ".dhall") >>= (@?= False)
                    leftover <-
                        filter ("config." `isPrefixOf`)
                            <$> listDirectory (root </> ".hostbootstrap" </> "authority" </> T.unpack projectName </> "records")
                    leftover @?= []
                other -> assertFailure ("the run did not close cleanly: " ++ either id (const "cleanup failure") other)
    , testCase "a refused data-root acquisition closes its lease and releases the mode" $
        withSystemTempDirectory "hostbootstrap-refused-data-root" $ \root -> do
            prepared <-
                Fixture.withFixtureInstalledProject $ \project ->
                    withCanonicalProjectRoot root root $ \canonicalRoot -> do
                        -- A regular file where the data parent belongs makes the
                        -- run's own generation impossible to create.
                        writeFile (root </> ".test_data") "not a directory"
                        let ownership =
                                protectedProjectRunOwnership project canonicalRoot (SiblingDirectory root) (DataParent (root </> ".test_data"))
                        refused <- runWithOwnedRun ownership (\_ -> pure ())
                        case refused of
                            Left reason ->
                                assertBool
                                    ("the refusal does not name the data root: " <> reason)
                                    ("data" `isInfixOf` map toLower reason)
                            Right _ -> assertFailure "an impossible data root was admitted"
                        -- No harness run in between: the production opener must be
                        -- admitted rather than refused with ModeHeldByAnother.
                        store <-
                            either (assertFailure . show) pure
                                =<< openProtectedStore
                                    ( canonicalProjectRootPath canonicalRoot
                                        </> harnessAuthorityStoreDirectory
                                        </> T.unpack (Authority.installedProjectName project)
                                    )
                        admitted <- withProductionRoot store project Authority.ProjectUp (\_ -> pure (Right ()))
                        either (assertFailure . show) pure admitted
            either (assertFailure . show) pure prepared
    , testCase "typed ownership carries one exact project/root/store authority tuple" $
        withSystemTempDirectory "hostbootstrap-typed-ownership" $ \root -> do
            projectName <- Fixture.fixtureExecutableName
            rooted <-
                Fixture.withFixtureInstalledProject $ \project ->
                    withCanonicalProjectRoot root root $ \canonicalRoot -> do
                        let expectedStore =
                                root
                                    </> ".hostbootstrap"
                                    </> "authority"
                                    </> T.unpack projectName
                            ownership =
                                protectedProjectRunOwnership
                                    project
                                    canonicalRoot
                                    (SiblingDirectory root)
                                    (DataParent (root </> ".test_data"))
                        runWithOwnedRun ownership $ \owned ->
                            withOwnedHarnessRoot owned $ \store ownedProject harnessRoot _closeControl -> do
                                protectedStoreRoot store @?= expectedStore
                                Authority.installedProjectName ownedProject @?= projectName
                                V.harnessRunName (harnessRootHarnessAuthority harnessRoot)
                                    @?= runIdText (harnessRootRunId harnessRoot)
            outcome <- either (assertFailure . show) pure rooted
            outcome @?= Right ((), Nothing)
    , testCase "the text-only ownership wrapper keeps its explicit unqualified test store" $
        withSystemTempDirectory "hostbootstrap-text-ownership" $ \root -> do
            projectName <- Fixture.fixtureExecutableName
            withProtectedRunOwnership root root (root </> ".test_data") $ \ownership ->
                runWithOwnedRun ownership (\_ -> pure ()) >>= (@?= Right ((), Nothing))
            doesDirectoryExist (root </> ".hostbootstrap" </> "authority")
                >>= (@?= True)
            doesDirectoryExist
                ( root
                    </> ".hostbootstrap"
                    </> "authority"
                    </> T.unpack projectName
                )
                >>= (@?= False)
    , testCase "the owned durable root is a per-run generation under .test_data" $
        withSystemTempDirectory "hostbootstrap-test-data" $ \root -> do
            let parent = root </> ".test_data"
            withProtectedRunOwnership root root parent $ \ownership -> do
                -- Observed from inside the bracket: the generation only exists while
                -- the run holds it.
                observed <-
                    runWithOwnedRun ownership $ \runId -> do
                        generations <- listDirectory parent
                        kinds <-
                            mapM (\name -> doesDirectoryExist (parent </> name)) generations
                        pure (generations, kinds, runId)
                case observed of
                    Left err -> assertFailure ("the run was refused: " ++ err)
                    Right ((generations, kinds, runId), Nothing) -> do
                        -- The generation is named by the run's own typed id.
                        generations @?= [T.unpack runId]
                        -- Exactly one generation exists while the run holds it, and
                        -- it is named by the run's generative id, not by `.data` or
                        -- the shared parent (§ Z).
                        length generations @?= 1
                        kinds @?= [True]
                    Right (_, Just failure) ->
                        assertFailure ("the run cleanup failed: " ++ show failure)
    , {- Migration is Production-only, so a harness run recording either
      migration kind is foreign evidence: the successor run is refused with the
      wrong-recovery-scope error, with or without a recorded effect, rather than
      the sweep closing or resuming it. -}
      testGroup
        "a harness run recording a migration kind is refused"
        [ testCase label $
            withAbandonedMigrationRecording kind recordEffect $ \ownership -> do
                admitted <- runWithOwnedRun ownership (\_ -> pure ())
                case admitted of
                    Left reason ->
                        assertBool
                            ("the refusal names the wrong recovery scope: " ++ reason)
                            ("recovery cannot consume" `isInfixOf` reason)
                    Right result -> assertFailure ("a harness migration kind was admitted: " ++ show result)
        | (label, kind, recordEffect) <-
            [ ("an incomplete migration", IncompleteMigration "migration-1", False)
            , ("an incomplete migration that recorded an effect", IncompleteMigration "migration-1", True)
            , ("a completed migration", CompletedMigration "production.plan-0.plan-1", False)
            ]
        ]
    , testCase "an abandoned acquired resource is released and the settled run closes" $
        withAbandonedResourceOwnership False Nothing $ \_config observed _refusing ownership -> do
            admitted <- runWithOwnedRun ownership (\_ -> pure ())
            case admitted of
                Left reason -> assertFailure ("the recovered successor was refused: " ++ reason)
                Right ((), Nothing) -> pure ()
                Right ((), Just failure) -> assertFailure ("the recovered successor cleanup failed: " ++ show failure)
            readIORef observed >>= (@?= ["host"])
    , testCase "the local recovered root checkpoints the exact release and closes the abandoned lease" $
        withAbandonedResourceStore $ \store ownershipFor -> do
            selected <- newIORef Nothing
            let executor = RecoveredResourceExecutor $ \context _ (request :| _) acknowledge -> do
                    outcome <- runLocalRecoveredRootReleaseKernel store context request $ \gate frame before -> do
                        frame @?= "host"
                        preparedGateOperation gate @?= "core:deploy-kind"
                        before @?= recoveredRequestPredecessor request
                        pure (Right ())
                    case outcome of
                        Left failure -> pure (Left failure)
                        Right successor -> do
                            writeIORef selected (Just (recoveredRequestRecordKey request, successor))
                            acknowledge (recoveredRequestRecordKey request) successor
            before <- expectRight =<< withProtectedEntry store listProtectedRecords
            abandonedLease <- case filter (("lease." `T.isPrefixOf`) . recordKeyText) before of
                [key] -> pure key
                _ -> assertFailure "the fixture should begin with one abandoned lease"
            runWithOwnedRun (ownershipFor executor) (\_ -> pure ()) >>= (@?= Right ((), Nothing))
            present <- readIORef selected
            (rawKey, expected) <- maybe (assertFailure "the local root was never released") pure present
            key <- expectRight (mkRecordKey rawKey)
            expectRight
                =<< withProtectedEntry
                    store
                    ( \session -> do
                        released <- expectRight =<< readProtectedRecord session key
                        fmap protectedRecordBytes released @?= Just expected
                        closed <- expectRight =<< readProtectedRecord session abandonedLease
                        assertBool "the exact abandoned lease did not close" (maybe False (("closed\t" `ByteString.isPrefixOf`) . protectedRecordBytes) closed)
                        retained <- expectRight =<< listProtectedRecords session
                        case filter (("recovered-root-release." `T.isPrefixOf`) . recordKeyText) retained of
                            [checkpoint] -> do
                                captured <- expectRight =<< readProtectedRecord session checkpoint
                                assertBool
                                    "the exact successor is absent from the local checkpoint"
                                    (maybe False ((expected `ByteString.isInfixOf`) . protectedRecordBytes) captured)
                            _ -> assertFailure "the root release must retain exactly one checkpoint"
                        pure (Right ())
                    )
    , testCase "a local recovery checkpoint for another frame refuses before releasing the operation again" $
        withAbandonedResourceStore $ \store ownershipFor -> do
            pending <- newIORef Nothing
            let executor = RecoveredResourceExecutor $ \context _ (request :| _) _ -> do
                    outcome <- runLocalRecoveredRootReleaseKernel store context request $ \gate _ before -> do
                        let authority = recoveredRunDestroyRoot context
                            project = Authority.rootAuthorityProjectName authority
                            storeName = protectedStoreIdentityText (protectedStoreIdentity store)
                            plan = RecoveryPlan.canonicalPlanSnapshotDigest (recoveredRunSnapshot context)
                            generation = T.pack (show (Authority.brokerEpochWord (Authority.rootAuthorityEpoch authority)))
                            fence = T.pack (show (preparedGateFence gate))
                            header =
                                ByteString.concat $
                                    map
                                        (frameWire . TextEncoding.encodeUtf8)
                                        ["hostbootstrap/recovered-root-session/1", project, recoveredRunId context, storeName, plan, generation, preparedGateOperation gate, fence]
                            name = "recovered-root-release." <> T.pack (show (Hash.hash header :: Hash.Digest Hash.SHA256))
                            corrupted = header <> frameWire "another-frame" <> frameWire before <> frameWire (recoveredRequestSuccessor request)
                        writeIORef pending (Just (name, corrupted, recoveredRequestRecordKey request, before))
                        pure (Left "fixture interrupted the prepared root release")
                    pure (() <$ outcome)
            interrupted <- runWithOwnedRun (ownershipFor executor) (\_ -> assertFailure "an interrupted root release admitted a new run")
            case interrupted of
                Left reason -> assertBool reason ("fixture interrupted the prepared root release" `isInfixOf` reason)
                Right _ -> assertFailure "the interrupted root release unexpectedly succeeded"
            captured <- readIORef pending
            (name, bytes, resourceName, predecessor) <- maybe (assertFailure "the exact local gate was never issued") pure captured
            checkpoint <- expectRight (mkRecordKey name)
            resource <- expectRight (mkRecordKey resourceName)
            _ <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session checkpoint ExpectAbsent bytes)
            let refusesRepeat = RecoveredResourceExecutor $ \_ _ _ _ -> assertFailure "the foreign checkpoint allowed another native release"
            rejected <- runWithOwnedRun (ownershipFor refusesRepeat) (\_ -> assertFailure "a foreign checkpoint admitted a new run")
            case rejected of
                Left reason -> assertBool reason ("root release checkpoint names another frame" `isInfixOf` reason)
                Right _ -> assertFailure "the foreign checkpoint unexpectedly succeeded"
            expectRight
                =<< withProtectedEntry
                    store
                    ( \session -> do
                        observed <- expectRight =<< readProtectedRecord session resource
                        fmap protectedRecordBytes observed @?= Just predecessor
                        unchanged <- expectRight =<< readProtectedRecord session checkpoint
                        fmap protectedRecordBytes unchanged @?= Just bytes
                        pure (Right ())
                    )
    , testCase "the production ownership bracket checkpoints and closes a configless root release" $
        withSystemTempDirectory "hostbootstrap-production-root-recovery" $ \root ->
            Fixture.withFixtureInstalledProject $ \project ->
                withCanonicalResourceFixture $ \snapshot records -> do
                    let projectName = Authority.installedProjectName project
                        storeRoot = root </> harnessAuthorityStoreDirectory </> T.unpack projectName
                    store <- expectRight =<< openProtectedStore storeRoot
                    abandonBoundRunWithResources store project snapshot records
                    tools <- FakeCluster.prepareFixtureExecutables root
                    cluster <- FakeCluster.newClusterFixture root []
                    before <- expectRight =<< withProtectedEntry store listProtectedRecords
                    abandonedLease <- case filter (("lease." `T.isPrefixOf`) . recordKeyText) before of
                        [key] -> pure key
                        _ -> assertFailure "the abandoned fixture must have one lease"
                    executable <- getExecutablePath
                    environment <-
                        RecursiveLifecycleSpec.fixtureToolEnvironment
                            (takeDirectory tools)
                            [(FakeCluster.fakeClusterVariable, cluster)]
                    (status, output, diagnostic) <-
                        Process.readCreateProcessWithExitCode
                            (Process.proc executable ["--hostbootstrap-harness-configless-root-release", root]){Process.env = Just environment}
                            ""
                    assertEqual (output <> diagnostic) ExitSuccess status
                    let readBytes session key = fmap (fmap protectedRecordBytes) <$> readProtectedRecord session key
                    expectRight
                        =<< withProtectedEntry
                            store
                            ( \session -> do
                                closed <- expectRight =<< readBytes session abandonedLease
                                assertBool
                                    "the abandoned lease remains open"
                                    (maybe False ("closed\t" `ByteString.isPrefixOf`) closed)
                                forM_ records $ \(rawKey, previous) -> do
                                    key <- expectRight (mkRecordKey rawKey)
                                    settled <- expectRight =<< readBytes session key
                                    settled @?= Just (replaceFrame 10 "released" previous)
                                retained <- expectRight =<< listProtectedRecords session
                                case filter (("recovered-root-release." `T.isPrefixOf`) . recordKeyText) retained of
                                    [checkpoint] -> do
                                        captured <- expectRight =<< readBytes session checkpoint
                                        assertBool "the exact release is missing from the local checkpoint" $
                                            maybe False (\bytes -> all (\(_, previous) -> replaceFrame 10 "released" previous `ByteString.isInfixOf` bytes) records) captured
                                    _ -> assertFailure "the abandoned fixture must have one local release checkpoint"
                                pure (Right ())
                            )
    , testCase "an observed release for another frame cannot settle an abandoned resource" $
        withAbandonedResourceStore $ \store ownershipFor -> do
            selected <- newIORef Nothing
            let executor = RecoveredResourceExecutor $ \_ _ (request :| _) acknowledge -> do
                    writeIORef selected (Just (recoveredRequestRecordKey request))
                    acknowledge (recoveredRequestRecordKey request) (replaceFrame 3 "foreign" (recoveredRequestSuccessor request))
            failed <- runWithOwnedRun (ownershipFor executor) (\_ -> assertFailure "an unsettled run was replaced")
            case failed of
                Left reason -> assertBool reason ("did not observe the exact requested release" `isInfixOf` reason)
                Right _ -> assertFailure "a foreign release settled the protected resource"
            observed <- readIORef selected
            case observed of
                Nothing -> assertFailure "the executor did not see the abandoned resource"
                Just resource -> do
                    key <- expectRight (mkRecordKey resource)
                    retained <- expectRight =<< withProtectedEntry store (\session -> readProtectedRecord session key)
                    case retained of
                        Just record -> assertBool "the owned bytes remain" ("owned" `ByteString.isSuffixOf` protectedRecordBytes record)
                        Nothing -> assertFailure "the original resource record disappeared"
    , testCase "one recovered frame entry retains each settlement before asking for the next resource" $ do
        plan <-
            expectRight $
                mkStepPlan
                    [ deployVMStep "provider" (StepFrame "host" "Host") (const (pure StepChanged))
                    , deployKindStep "cluster" (StepFrame "host" "Host") (const (pure StepChanged))
                    ]
        withAbandonedResourceStoreFrom (withCanonicalResourceFixtureFor plan) $ \store ownershipFor -> do
            firstResource <- newIORef Nothing
            secondResource <- newIORef Nothing
            let partialExecutor = RecoveredResourceExecutor $ \_ target (first :| rest) acknowledge -> do
                    recoveredFrameTargetName target @?= "host"
                    case rest of
                        [second] -> do
                            writeIORef firstResource (Just (recoveredRequestRecordKey first))
                            writeIORef secondResource (Just (recoveredRequestRecordKey second))
                            acknowledge (recoveredRequestRecordKey first) (recoveredRequestSuccessor first)
                        _ -> assertFailure "the frame was entered without both requested resources"
            attempted <- runWithOwnedRun (ownershipFor partialExecutor) (\_ -> assertFailure "an incomplete frame admitted the successor")
            case attempted of
                Left reason -> assertBool reason ("completed with unsettled resources" `isInfixOf` reason)
                Right _ -> assertFailure "an incomplete frame settled the protected resources"
            let expectDisposition selected disposition = do
                    rawKey <- maybe (assertFailure "the requested address was not retained") pure =<< readIORef selected
                    key <- expectRight (mkRecordKey rawKey)
                    record <- expectRight =<< withProtectedEntry store (\session -> readProtectedRecord session key)
                    assertBool ("unexpected resource disposition at " <> T.unpack rawKey) $
                        maybe False (ByteString.isSuffixOf disposition . protectedRecordBytes) record
            expectDisposition firstResource "released"
            expectDisposition secondResource "owned"
            let retryExecutor = RecoveredResourceExecutor $ \_ target (pending :| rest) acknowledge -> do
                    recoveredFrameTargetName target @?= "host"
                    readIORef secondResource >>= (@?= Just (recoveredRequestRecordKey pending))
                    assertBool "only the outstanding owned member was retried" (null rest)
                    acknowledge (recoveredRequestRecordKey pending) (recoveredRequestSuccessor pending)
            runWithOwnedRun (ownershipFor retryExecutor) (\_ -> pure ()) >>= (@?= Right ((), Nothing))
            expectDisposition firstResource "released"
            expectDisposition secondResource "released"
    , testCase "abandoned Harness recovery requires records for possible journaled acquisitions" $ do
        plan <-
            expectRight $
                mkStepPlan
                    [ deployVMStep "provider" (StepFrame "host" "Host") (const (pure StepChanged))
                    , deployKindStep "cluster" (StepFrame "host" "Host") (const (pure StepChanged))
                    ]
        let prefix use = withCanonicalResourceFixtureFor plan $ \snapshot records -> do
                let provider = filter (ByteString.isInfixOf "core:deploy-vm" . snd) records
                length provider @?= 1
                use snapshot provider
        forM_ [Nothing, Just ("core:deploy-kind", "StepObservedTerminal")] $ \recorded ->
            withAbandonedResourceStoreFromJournal recorded prefix $ \_ ownershipFor -> do
                selected <- newIORef (0 :: Int)
                let executor = RecoveredResourceExecutor $ \_ target (request :| rest) acknowledge -> do
                        recoveredFrameTargetName target @?= "host"
                        assertBool "the unreadied cluster entered recovery" (null rest)
                        modifyIORef' selected (+ 1)
                        acknowledge (recoveredRequestRecordKey request) (recoveredRequestSuccessor request)
                runWithOwnedRun (ownershipFor executor) (\_ -> pure ()) >>= (@?= Right ((), Nothing))
                readIORef selected >>= (@?= 1)
        withAbandonedResourceStoreFromJournal (Just ("core:deploy-kind", "Committed")) prefix $ \_ ownershipFor -> do
            let executor = fixtureRecoveredResourceExecutor (\_ -> assertFailure "an incomplete acquired prefix entered recovery")
            attempted <- runWithOwnedRun (ownershipFor executor) (\_ -> assertFailure "an incomplete acquired prefix admitted the successor")
            case attempted of
                Left reason -> assertBool reason ("resource record set membership differs from the snapshot" `isInfixOf` reason)
                Right _ -> assertFailure "a journaled resource with no record was accepted"
    , testCase "a missing or corrupted project config yields the same abandoned resource release" $
        forM_ [Nothing, Just "this is deliberately no longer valid config"] $ \replacementConfig ->
            withAbandonedResourceOwnership False replacementConfig $ \config observed _refusing ownership -> do
                admitted <- runWithOwnedRun ownership (\_ -> pure ())
                readIORef observed >>= (@?= ["host"])
                case replacementConfig of
                    Nothing -> admitted @?= Right ((), Nothing)
                    Just contents -> do
                        case admitted of
                            Left refusal ->
                                assertBool "the recovered successor preserves the production config" $
                                    "a production config already exists" `isInfixOf` refusal
                            Right _ -> assertFailure "the successor overwrote the production config"
                        readFile' config >>= (@?= contents)
                        removeFile config
                        retried <- runWithOwnedRun ownership (\_ -> pure ())
                        retried @?= Right ((), Nothing)
                        readIORef observed >>= (@?= ["host"])
    , testCase "suite safety observes the world only after abandoned Harness recovery" $
        withAbandonedResourceOwnership False Nothing $ \_config observed _refusing ownership -> do
            let safety = do
                    released <- readIORef observed
                    pure $
                        if released == ["host"]
                            then Right ()
                            else Left "the abandoned Harness provider still appears to be Production"
                suite =
                    TestSuite
                        safety
                        (\_ -> pure)
                        [fixtureCase "a"]
                        (\_ _ -> pure AssertionPass)
                        (pure ())
                selected =
                    ConfigVariant
                        (vid "v0")
                        (cid "a" :| [])
                        (\_ body -> body (testingHarnessLifecycle (pure ()) (pure ())))
            outcome <- runSuiteSelection absentProductionData ownership suite [selected]
            case outcome of
                Right (Report [("[v0] a", Pass)]) -> pure ()
                other -> assertFailure ("post-recovery safety did not admit the successor: " ++ show other)
            readIORef observed >>= (@?= ["host"])
    , testCase "a failed recovered release retains ownership for an exact retry" $
        withAbandonedResourceOwnership False Nothing $ \_config observed refusing succeeding -> do
            first <- runWithOwnedRun refusing (\_ -> pure ())
            case first of
                Left reason -> assertBool ("the backend refusal was not retained: " ++ reason) ("seeded recovered backend refusal" `isInfixOf` reason)
                Right result -> assertFailure ("a failed recovered release admitted a successor: " ++ show result)
            second <- runWithOwnedRun succeeding (\_ -> pure ())
            case second of
                Right ((), Nothing) -> pure ()
                other -> assertFailure ("the exact recovered retry did not converge: " ++ show other)
            readIORef observed >>= (@?= ["host", "host"])
    , testCase "a close refused after the forest settles is reported instead of the ownership refusal" $
        withAbandonedResourceStore $ \store ownershipFor -> do
            -- The forest settles with a disposition that has no matching Closing project journal.
            let persistOtherEpoch = do
                    outcome <- withProtectedEntry store $ \session -> do
                        keys <- either (assertFailure . show) pure =<< listProtectedRecords session
                        case filter (T.isPrefixOf "lease." . recordKeyText) keys of
                            [only] -> do
                                key <-
                                    either
                                        (assertFailure . show)
                                        pure
                                        (mkRecordKey ("invocation." <> T.drop (T.length "lease.") (recordKeyText only)))
                                _ <-
                                    either (assertFailure . show) pure
                                        =<< compareAndSwapProtectedRecord session key ExpectAbsent "closing\t7"
                                pure (Right ())
                            other -> assertFailure ("expected exactly one lease, found " <> show (map recordKeyText other))
                    either (assertFailure . show) pure outcome
                executor = fixtureRecoveredResourceExecutor $ \_ -> Right () <$ persistOtherEpoch
            swept <- runWithOwnedRun (ownershipFor executor) (\_ -> pure ())
            case swept of
                Left reason -> do
                    assertBool
                        ("the sweep reported something other than the refused close: " ++ reason)
                        ("closing project journal expected ClosingProject 7 but observed OpenProject" `isInfixOf` reason)
                Right other -> assertFailure ("a close the store refused was admitted: " ++ show other)
    , testCase "a production cluster that appears after the first safety probe refuses inside the mode entry" $
        withTypedOwnership $ \projectName root ownership -> do
            probes <- newIORef (0 :: Int)
            bodyRan <- newIORef False
            let probe = do
                    count <- atomicModifyIORef' probes (\n -> (n + 1, n + 1))
                    pure (if count == 1 then Right () else Left "cluster appeared")
            outcome <- runWithOwnedRunAfterRecovery ownership probe (\_ -> writeIORef bodyRan True)
            outcome @?= Left "test run refused: a production cluster is already running; refusing to touch production state"
            readIORef probes >>= (@?= 2)
            readIORef bodyRan >>= (@?= False)
            doesFileExist (root </> T.unpack projectName ++ ".dhall") >>= (@?= False)
            parentExists <- doesDirectoryExist (root </> ".test_data")
            generations <- if parentExists then listDirectory (root </> ".test_data") else pure []
            generations @?= []
            -- the refused entry wrote no mode, config, data-root or lease record
            let records = root </> harnessAuthorityStoreDirectory </> T.unpack projectName </> "records"
            recordsExist <- doesDirectoryExist records
            names <- if recordsExist then listDirectory records else pure []
            filter (\name -> any (`isPrefixOf` name) ["mode.", "config.", "dataroot.", "lease."]) names @?= []
    , testCase "a post-sweep Production-state refusal runs after the sweep and leaves nothing behind" $
        withAbandonedResourceOwnership False Nothing $ \config observed _refusing ownership -> do
            raised <-
                try (runWithOwnedRunAfterRecovery ownership (pure (Left "production cluster seeded")) (\_ -> pure ())) ::
                    IO (Either SafetyRefusal (Either String ((), Maybe HarnessRunCleanupFailure)))
            case raised of
                Left refusal -> refusal @?= SafetyRefusal "production cluster seeded"
                Right other -> assertFailure ("the refusal was not raised: " ++ show other)
            readIORef observed >>= (@?= ["host"])
            let root = takeDirectory config
            doesFileExist config >>= (@?= False)
            parentExists <- doesDirectoryExist (root </> ".test_data")
            generations <- if parentExists then listDirectory (root </> ".test_data") else pure []
            generations @?= []
            runWithOwnedRun ownership (\_ -> pure ()) >>= (@?= Right ((), Nothing))
    , testCase "the safety precondition names a running production cluster" $ do
        testSafetyPreconditions (pure True)
            >>= (@?= Left "a production cluster is already running; refusing to touch production state")
        testSafetyPreconditions (pure False) >>= (@?= Right ())
    , testCase "an abandoned released tombstone closes without a backend call" $
        withAbandonedResourceOwnership True Nothing $ \_config observed _refusing ownership -> do
            admitted <- runWithOwnedRun ownership (\_ -> pure ())
            case admitted of
                Right ((), Nothing) -> pure ()
                other -> assertFailure ("the released recovered run did not close: " ++ show other)
            readIORef observed >>= (@?= [])
    , testCase "an owned run releases its generation and keeps the .test_data parent" $
        withSystemTempDirectory "hostbootstrap-test-data" $ \root -> do
            let parent = root </> ".test_data"
            withProtectedRunOwnership root root parent $ \ownership -> do
                outcome <-
                    try (runWithOwnedRun ownership (\_ -> throwIO (userError "seeded failure"))) ::
                        IO
                            ( Either
                                SomeException
                                (Either String ((), Maybe HarnessRunCleanupFailure))
                            )
                case outcome of
                    Left raised -> case fromException raised of
                        Just (HarnessRunAborted cause verdict) -> do
                            fmap ioeGetErrorString (fromException cause) @?= Just "seeded failure"
                            verdict @?= Nothing
                        Nothing -> assertFailure ("the body's exception was not wrapped: " ++ show raised)
                    Right other -> assertFailure ("the body's IOException did not propagate: " ++ show other)
                -- The generation is gone; the shared parent is scaffolding the run
                -- never owned, so it is neither bound to a receipt nor removed.
                doesDirectoryExist parent >>= (@?= True)
                listDirectory parent >>= (@?= [])
    , testCase "an asynchronous body cancellation still runs ownership finalizers" $
        withSystemTempDirectory "hostbootstrap-test-data" $ \root -> do
            let parent = root </> ".test_data"
            withProtectedRunOwnership root root parent $ \ownership -> do
                entered <- newEmptyMVar
                completed <- newEmptyMVar
                worker <-
                    forkIO $ do
                        outcome <-
                            try
                                ( runWithOwnedRun ownership $ \_ -> do
                                    putMVar entered ()
                                    threadDelay 60000000
                                ) ::
                                IO
                                    ( Either
                                        SomeException
                                        (Either String ((), Maybe HarnessRunCleanupFailure))
                                    )
                        putMVar completed outcome
                takeMVar entered
                throwTo worker ThreadKilled
                outcome <- takeMVar completed
                case outcome of
                    Left raised -> fromException raised @?= Just ThreadKilled
                    Right other -> assertFailure ("the asynchronous cancellation was not rethrown: " ++ show other)
                doesDirectoryExist parent >>= (@?= True)
                listDirectory parent >>= (@?= [])
                -- The mode and lease closed too, so a successor is admitted rather
                -- than finding unresolved ownership after the thread cancellation.
                successor <- runWithOwnedRun ownership (\_ -> pure ())
                successor @?= Right ((), Nothing)
    , testCase "an asynchronous cancellation keeps acquired resources and the data generation until recovered" $
        withSystemTempDirectory "hostbootstrap-retained-generation" $ \root -> do
            let parent = root </> ".test_data"
            Fixture.withFixtureInstalledProject $ \project -> do
                opened <- withCanonicalProjectRoot root root $ \canonical ->
                    withCanonicalResourceFixture $ \snapshot records -> do
                        (rawKey, original) <- case records of
                            [row] -> pure row
                            _ -> assertFailure "the fixture should declare one ownership record"
                        resourceKey <- expectRight (mkRecordKey rawKey)
                        let makeOwnership executor =
                                protectedProjectRunOwnershipWithRecovery
                                    executor
                                    project
                                    canonical
                                    (SiblingDirectory root)
                                    (DataParent parent)
                            authorityPath = root </> harnessAuthorityStoreDirectory </> T.unpack (Authority.installedProjectName project)
                        store <- expectRight =<< openProtectedStore authorityPath
                        entered <- newEmptyMVar
                        completed <- newEmptyMVar
                        worker <- forkIO $ do
                            result <- try @SomeException $
                                runWithOwnedRun (makeOwnership (fixtureRecoveredResourceExecutor (const (pure (Left "test requires a recovering successor"))))) $ \owned ->
                                    withOwnedHarnessRoot owned $ \_ _ live close -> do
                                        let unbound = harnessRootUnboundLease live
                                            generation = parent </> T.unpack (runIdText (harnessRootRunId live))
                                        expectRight =<< Close.beginOwnedHarnessBinding close
                                        expectRight =<< persistCanonicalPlanSnapshot unbound 1 snapshot
                                        expectRight
                                            =<< verifyPlanSnapshot
                                                unbound
                                                ( \verified -> do
                                                    expectRight
                                                        =<< bindRunLease
                                                            unbound
                                                            verified
                                                            ( \bound -> do
                                                                expectRight =<< Close.armOwnedHarnessBoundClose close (currentHarnessCloseRoot live) (harnessRootModeLease live) bound
                                                                pure (Right ())
                                                            )
                                                )
                                        _ <-
                                            expectRight
                                                =<< withProtectedEntry
                                                    store
                                                    ( \entry ->
                                                        compareAndSwapProtectedRecord entry resourceKey ExpectAbsent original
                                                    )
                                        writeFile (generation </> "checkpoint") "resume"
                                        putMVar entered generation
                                        threadDelay 60000000
                            putMVar completed result
                        generation <-
                            timeout 30000000 (takeMVar entered)
                                >>= maybe
                                    ( do
                                        throwTo worker ThreadKilled
                                        outcome <- takeMVar completed
                                        assertFailure ("the ownership fixture did not reach the cancellation boundary: " <> show outcome)
                                    )
                                    pure
                        throwTo worker ThreadKilled
                        outcome <- takeMVar completed
                        case outcome of
                            Left raised -> fromException raised @?= Just ThreadKilled
                            Right other -> assertFailure ("the cancellation was not rethrown: " <> show other)
                        readFile' (generation </> "checkpoint") >>= (@?= "resume")
                        observed <-
                            expectRight
                                =<< withProtectedEntry
                                    store
                                    ( \entry -> do
                                        keys <- expectRight =<< listProtectedRecords entry
                                        lease <- case filter (("lease." `T.isPrefixOf`) . recordKeyText) keys of
                                            [key] -> pure key
                                            _ -> assertFailure "the abandoned bound lease was not retained"
                                        row <- expectRight =<< readProtectedRecord entry lease
                                        assertBool
                                            "the abandoned lease was closed before recovery"
                                            (maybe False (("bound\t" `ByteString.isPrefixOf`) . protectedRecordBytes) row)
                                        readProtectedRecord entry resourceKey
                                    )
                        fmap protectedRecordBytes observed @?= Just original
                        let reverseOwned = fixtureRecoveredResourceExecutor $ \frame -> do
                                frame @?= "host"
                                readFile' (generation </> "checkpoint") >>= (@?= "resume")
                                pure (Right ())
                        runWithOwnedRun (makeOwnership reverseOwned) (const (pure ())) >>= (@?= Right ((), Nothing))
                        doesDirectoryExist generation >>= (@?= False)
                        final <- expectRight =<< withProtectedEntry store (\entry -> readProtectedRecord entry resourceKey)
                        assertBool
                            "the exact resource was not released by the successor"
                            (maybe False ((frameWire "released" `ByteString.isSuffixOf`) . protectedRecordBytes) final)
                expectRight opened
    , testCase "an asynchronous cancellation after the data root was replaced keeps the owned root and the unresolved lease" $
        withSystemTempDirectory "hostbootstrap-test-data" $ \root -> do
            let parent = root </> ".test_data"
            withProtectedRunOwnership root root parent $ \ownership -> do
                entered <- newEmptyMVar
                completed <- newEmptyMVar
                worker <-
                    forkIO $ do
                        outcome <-
                            try
                                ( runWithOwnedRun ownership $ \_ -> do
                                    generations <- listDirectory parent
                                    case generations of
                                        [generation] -> do
                                            let ownedPath = parent </> generation
                                            renameDirectory ownedPath (ownedPath <> "-original")
                                            createDirectory ownedPath
                                        _ -> assertFailure ("expected one owned generation, got " ++ show generations)
                                    putMVar entered ()
                                    threadDelay 60000000
                                ) ::
                                IO
                                    ( Either
                                        SomeException
                                        (Either String ((), Maybe HarnessRunCleanupFailure))
                                    )
                        putMVar completed outcome
                takeMVar entered
                throwTo worker ThreadKilled
                outcome <- takeMVar completed
                case outcome of
                    Left raised -> fromException raised @?= Just ThreadKilled
                    Right other -> assertFailure ("the asynchronous cancellation was not rethrown: " ++ show other)
                -- The release could not prove the root, so the original generation
                -- stays on disk and a successor is refused rather than admitted.
                remaining <- listDirectory parent
                assertBool
                    ("the owned generation and its original were retained: " ++ show remaining)
                    (any ("-original" `isSuffixOf`) remaining)
                entered' <- newIORef False
                successor <- runWithOwnedRun ownership $ \_ -> modifyIORef' entered' (const True)
                case successor of
                    Left reason ->
                        assertBool
                            ("the successor names unresolved ownership: " ++ reason)
                            ("still owns state" `isInfixOf` reason)
                    Right result ->
                        assertFailure ("a successor must not acquire the unresolved lease: " ++ show result)
                readIORef entered' >>= (@?= False)
    , testCase "the production bracket reports a replaced data root and keeps the lease unresolved" $
        withSystemTempDirectory "hostbootstrap-test-data" $ \root -> do
            let parent = root </> ".test_data"
            withProtectedRunOwnership root root parent $ \ownership -> do
                outcome <-
                    runWithOwnedRun ownership $ \_ -> do
                        generations <- listDirectory parent
                        case generations of
                            [generation] -> do
                                let ownedPath = parent </> generation
                                renameDirectory ownedPath (ownedPath <> "-original")
                                createDirectory ownedPath
                            _ -> assertFailure ("expected one owned generation, got " ++ show generations)
                case outcome of
                    Right ((), Just (HarnessDataRootCleanupFailed reason)) ->
                        assertBool
                            ("the identity conflict is reported: " ++ reason)
                            ("identity" `isInfixOf` reason)
                    other ->
                        assertFailure
                            ("expected a data-root cleanup failure, got " ++ show other)
                entered <- newIORef False
                successor <-
                    runWithOwnedRun ownership $ \_ -> do
                        modifyIORef' entered (const True)
                case successor of
                    Left reason ->
                        assertBool
                            ("the successor names unresolved ownership: " ++ reason)
                            ("still owns state" `isInfixOf` reason)
                    Right result ->
                        assertFailure
                            ("a successor must not acquire the unresolved lease: " ++ show result)
                readIORef entered >>= (@?= False)
    , testCase "a body exception keeps the finalizer's verdict on a replaced data root" $
        withSystemTempDirectory "hostbootstrap-test-data" $ \root -> do
            let parent = root </> ".test_data"
            withProtectedRunOwnership root root parent $ \ownership -> do
                outcome <-
                    try
                        ( runWithOwnedRun ownership $ \_ -> do
                            generations <- listDirectory parent
                            case generations of
                                [generation] -> do
                                    let ownedPath = parent </> generation
                                    renameDirectory ownedPath (ownedPath <> "-original")
                                    createDirectory ownedPath
                                _ -> assertFailure ("expected one owned generation, got " ++ show generations)
                            throwIO (userError "seeded failure")
                        ) ::
                        IO (Either SomeException (Either String ((), Maybe HarnessRunCleanupFailure)))
                case outcome of
                    Left raised -> case fromException raised of
                        Just (HarnessRunAborted cause (Just (HarnessDataRootCleanupFailed _))) ->
                            fmap ioeGetErrorString (fromException cause) @?= Just "seeded failure"
                        _ -> assertFailure ("the verdict was not kept: " ++ show raised)
                    Right other -> assertFailure ("the body's exception was swallowed: " ++ show other)
    , testCase "an in-process body exception releases everything before a successor starts" $
        withSystemTempDirectory "hostbootstrap-test-data" $ \root -> do
            let parent = root </> ".test_data"
            withProtectedRunOwnership root root parent $ \ownership -> do
                -- The first run's body throws. The bracket's finalizers still run, so
                -- its mode, lease, and generation are released before the exception
                -- reaches here; this exercises those finalizers, not the sweep.
                _ <-
                    try (runWithOwnedRun ownership (\_ -> throwIO (userError "killed"))) ::
                        IO
                            ( Either
                                SomeException
                                (Either String ((), Maybe HarnessRunCleanupFailure))
                            )
                listDirectory parent >>= (@?= [])
                second <- runWithOwnedRun ownership (\_ -> pure ("second run" :: String))
                second @?= Right ("second run", Nothing)
                listDirectory parent >>= (@?= [])
    , -- The live 2026-08-03 Apple Silicon reproduction: a run killed mid-variant
      -- left its own generated <project>.dhall behind, and the next run refused
      -- on that file *before* the sweep could resolve it. Both the config and
      -- the bound lease then had to be cleared by hand.
      testCase "an interrupted run's generated config is reclaimed, not left to refuse the next run" $
        withTypedOwnership $ \_projectName root ownership -> do
            let parent = root </> ".test_data"
                readyPath = root </> "abandon-ready"
            self <- getExecutablePath
            -- A real process, hard-killed while it holds the run and its
            -- generated config. An in-process exception would still run every
            -- finalizer and prove nothing about the sweep.
            probe <-
                spawnProcess
                    self
                    ["--hostbootstrap-harness-abandon-probe", root, readyPath]
            awaitFile probe readyPath
            configPath <- readFile' readyPath
            terminateProcess probe
            _ <- waitForProcess probe
            -- Exactly the reproduced state: the config the dead run generated is
            -- still on disk when the successor starts.
            doesFileExist configPath >>= (@?= True)
            second <- runWithOwnedRun ownership (\_ -> pure ("second run" :: String))
            second @?= Right ("second run", Nothing)
            -- The sweep unlinked exactly the dead run's file and its generation.
            doesFileExist configPath >>= (@?= False)
            listDirectory parent >>= (@?= [])
    , testCase "an operator's production config still refuses the run, and survives it" $
        withTypedOwnership $ \projectName root ownership -> do
            let configPath = root </> T.unpack projectName ++ ".dhall"
            writeFile configPath "-- an operator's production config\n"
            refused <- runWithOwnedRun ownership (\_ -> pure ())
            case refused of
                Left reason ->
                    assertBool
                        ("the refusal names the production config: " ++ reason)
                        ("already exists" `isInfixOf` reason)
                Right result ->
                    assertFailure ("a production config must refuse the run: " ++ show result)
            readFile' configPath >>= (@?= "-- an operator's production config\n")
            removeFile configPath
    , -- The second half of the same reproduction: with the config removed by
      -- hand the sweep did run, correctly classified the leftover as *bound*,
      -- and refused the whole matrix — but nothing could act on that refusal.
      testCase "an abandoned bound run that acquired nothing is closed by the next run's sweep" $
        withTypedOwnership $ \_projectName root ownership -> do
            let parent = root </> ".test_data"
                readyPath = root </> "bound-abandon-ready"
            self <- getExecutablePath
            -- A real process, hard-killed after it bound its lease. An in-process
            -- exception would still run the bracket's finalizers, close the lease, and
            -- prove nothing about the sweep.
            probe <-
                spawnProcess
                    self
                    ["--hostbootstrap-harness-bound-abandon-probe", root, readyPath]
            awaitFile probe readyPath
            runId <- readFile' readyPath
            terminateProcess probe
            _ <- waitForProcess probe
            -- The predecessor's state is still present when the successor starts.
            doesDirectoryExist (parent </> runId) >>= (@?= True)
            second <- runWithOwnedRun ownership (\_ -> pure ("second run" :: String))
            second @?= Right ("second run", Nothing)
            listDirectory parent >>= (@?= [])
    , -- Discovered while landing the 2026-08-04 config-ownership work: a run
      -- that reaches its release still holding the generated config leaves a
      -- `config.…` record no later sweep can reach, because the sweep
      -- enumerates incomplete *leases* and this run's lease closes on the way
      -- out. The file the record names survives too — and then refuses the next
      -- run, with nothing able to resolve it. A run therefore settles its own
      -- config record exactly as it settles its data root.
      testCase "a run that never releases its generated config settles both the file and the record" $
        withTypedOwnership $ \projectName root ownership -> do
            let configPath = root </> T.unpack projectName ++ ".dhall"
                records =
                    root
                        </> ".hostbootstrap"
                        </> "authority"
                        </> T.unpack projectName
                        </> "records"
            seen <- newIORef Nothing
            killed <-
                try
                    ( runWithOwnedRun ownership $ \owned -> do
                        installed <-
                            acquireOwnedRunConfig owned "-- generated, never released\n"
                        present <- doesFileExist (ownedHarnessConfigPath owned)
                        writeIORef seen (Just (either Just (const Nothing) installed, present, ownedHarnessConfigPath owned))
                        throwIO SeededKill
                    ) ::
                    IO (Either HarnessRunAborted (Either String ((), Maybe HarnessRunCleanupFailure)))
            case killed of
                Left (HarnessRunAborted cause verdict) -> do
                    assertBool "the cause is the seeded kill" (isJust (fromException cause :: Maybe SeededKill))
                    verdict @?= Nothing
                Right other -> assertFailure ("the seeded kill was not raised: " ++ show other)
            -- Only the seeded kill is caught above, so a failed acquisition or a missing
            -- file fails here instead of being swallowed with it.
            readIORef seen >>= \observed -> case observed of
                Just (Nothing, present, installedPath) -> do
                    present @?= True
                    installedPath @?= configPath
                Just (Just refusal, _, _) -> assertFailure ("acquisition was refused: " ++ refusal)
                Nothing -> assertFailure "the body never recorded its acquisition"
            -- Both halves settled: the file the run installed is gone, and its
            -- ownership record did not outlive the lease that indexes it.
            doesFileExist configPath >>= (@?= False)
            leftover <- filter ("config." `isPrefixOf`) <$> listDirectory records
            leftover @?= []
            -- The successor is therefore admitted, rather than refused by a
            -- config no recovery path can still reach.
            second <- runWithOwnedRun ownership (\_ -> pure ("second run" :: String))
            second @?= Right ("second run", Nothing)
    , testCase "racing harnesses converge on exactly one authoritative acquisition" $
        withSystemTempDirectory "hostbootstrap-race" $ \root -> do
            self <- getExecutablePath
            -- Four real processes, started together, each attempting the whole
            -- production reservation (sweep -> mode+lease -> data root) against
            -- one state root.
            let reasonFile n = root </> ("refusal-" ++ show n)
            handles <-
                mapM
                    ( \n ->
                        spawnProcess
                            self
                            ["--hostbootstrap-harness-acquire-probe", root, reasonFile n]
                    )
                    [1 :: Int .. 4]
            codes <- mapM waitForProcess handles
            let acquired = length [() | ExitSuccess <- codes]
                refused = length [() | ExitFailure 3 <- codes]
                other = [code | code <- codes, code /= ExitSuccess, code /= ExitFailure 3]
            assertBool ("no probe may fail unexpectedly: " ++ show other) (null other)
            acquired @?= 1
            refused @?= 3
            -- Every loser must be refused by a *stated* exclusion, never by a
            -- silent failure.
            reasons <-
                mapM
                    ( \n -> do
                        present <- doesFileExist (reasonFile n)
                        if present then readFile' (reasonFile n) else pure ""
                    )
                    [1 :: Int .. 4]
            length (filter (not . null) reasons) @?= 3
            -- Each loser's stated reason is the live-run exclusion, not any other refusal.
            mapM_
                (\reason -> assertBool ("a loser was refused for another reason: " ++ reason) ("liveness lock is held" `isInfixOf` reason))
                (filter (not . null) reasons)
            -- The winner released everything, so the parent is empty again.
            listDirectory (root </> ".test_data") >>= (@?= [])
    , testCase "consecutive runs own disjoint generations" $
        withSystemTempDirectory "hostbootstrap-test-data" $ \root -> do
            let parent = root </> ".test_data"
            withProtectedRunOwnership root root parent $ \ownership -> do
                let observe = runWithOwnedRun ownership (\_ -> listDirectory parent)
                first <- observe
                second <- observe
                case (first, second) of
                    (Right ([one], Nothing), Right ([two], Nothing)) ->
                        assertBool
                            "each run names its own generation"
                            (one /= two)
                    _ ->
                        assertFailure
                            ("each run must own exactly one generation: " ++ show (first, second))
    ]

harnessIdentityRecoveryCase :: FilePath -> FilePath -> T.Text -> IO T.Text
harnessIdentityRecoveryCase self directory projectName = do
    -- Separate directories admit both case spellings on a case-insensitive
    -- filesystem; each executable still verifies its actual invoked basename.
    encodedProject <- either (assertFailure . show) pure (mkRecordName projectName)
    let uniqueDirectory = directory </> T.unpack encodedProject
        uniqueBinary = uniqueDirectory </> "binary" </> T.unpack projectName <> takeExtension self
        uniqueRoot = uniqueDirectory </> "state"
        uniqueRecords = uniqueRoot </> harnessAuthorityStoreDirectory </> T.unpack projectName </> "records"
        uniqueReady attempt = uniqueRoot </> ("ready-" <> attempt)
    createDirectoryIfMissing True (uniqueDirectory </> "binary")
    createDirectoryIfMissing True uniqueRoot
    copyFile self uniqueBinary
    let inspect attempt = do
            child <- spawnProcess uniqueBinary ["--hostbootstrap-harness-identity-probe", uniqueRoot, uniqueReady attempt]
            ( do
                    awaitFile child (uniqueReady attempt)
                    generations <- listDirectory (uniqueRoot </> ".test_data")
                    run <- case generations of
                        [one] -> pure (T.pack one)
                        other -> assertFailure ("expected one live generation, got " <> show other)
                    encodedRun <- either (assertFailure . show) pure (mkRecordName run)
                    files <- listDirectory uniqueRecords
                    let suffix = T.unpack (encodedProject <> recordTupleSeparator <> encodedRun) <> ".rec"
                    filter ("config." `isPrefixOf`) files @?= ["config." <> suffix]
                    filter ("dataroot." `isPrefixOf`) files @?= ["dataroot." <> suffix]
                    assertBool "the exact project/run snapshot is separately retained" (("snapshot." <> suffix) `elem` files)
                    listDirectory (uniqueRoot </> harnessAuthorityStoreDirectory </> T.unpack projectName </> "liveness")
                        >>= (@?= [T.unpack encodedProject <> ".lock"])
                    pure run
                )
                `finally` (terminateProcess child >> waitForProcess child >> pure ())
    firstRun <- inspect "first"
    secondRun <- inspect "second"
    assertBool "the successor recovered the first exact identity and owns a new generation" (firstRun /= secondRun)
    pure encodedProject

representationCases :: [TestTree]
representationCases =
    [ testCase "a Case carries an id and a lifecycle only, with no per-case budget fields" $ do
        cwd <- getCurrentDirectory
        root <- findRepoRoot cwd >>= maybe (assertFailure ("could not locate repo root from " ++ cwd)) pure
        let packageRoot = root </> "core" </> "hostbootstrap-core"
        description <- SourceGuard.readPackageDescription
        harnessPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Harness"
        harness <- readFile' harnessPath
        mapM_
            (\name -> SourceGuard.countHaskellIdentifier name harness @?= 0)
            ["caseWeight", "caseIndivisible"]
    , testCase "the harness and Core.dhall contain no parallel execution selector" $ do
        cwd <- getCurrentDirectory
        root <- findRepoRoot cwd >>= maybe (assertFailure ("could not locate repo root from " ++ cwd)) pure
        let packageRoot = root </> "core" </> "hostbootstrap-core"
        description <- SourceGuard.readPackageDescription
        harnessPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Harness"
        harness <- TIO.readFile harnessPath
        core <- TIO.readFile (root </> "core" </> "hostbootstrap-core" </> "dhall" </> "Core.dhall")
        let selectorType = "Run" <> "Model"
        mapM_
            (\token -> assertBool "Harness.hs must not define a parallel execution selector" (not (token `T.isInfixOf` harness)))
            ["data " <> selectorType, "data " <> selectorType <> "Key", "select" <> selectorType, "data Topology"]
        assertBool "Core.dhall must not define a parallel execution union" (not (("let " <> selectorType) `T.isInfixOf` core))
    , testCase "typed drafts stay pure and dead/stringly matrix plumbing is absent" $ do
        cwd <- getCurrentDirectory
        root <- findRepoRoot cwd >>= maybe (assertFailure ("could not locate repo root from " ++ cwd)) pure
        let packageRoot = root </> "core" </> "hostbootstrap-core"
        description <- SourceGuard.readPackageDescription
        harnessPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Harness"
        harness <- TIO.readFile harnessPath
        commandPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Command"
        command <- TIO.readFile commandPath
        fixture <- TIO.readFile (root </> "core" </> "hostbootstrap-core" </> "test" </> "Fixture.hs")
        assertBool "VariantDraft is exactly stable identity plus a pure typed payload" ("data VariantDraft a = VariantDraft VariantId a" `T.isInfixOf` harness)
        assertBool "VariantDraft constructor remains opaque" (not ("VariantDraft (..)" `T.isInfixOf` harness))
        assertBool "the engine receives typed selections, not a raw String selector" (not ("[ConfigVariant] ->\n    String ->" `T.isInfixOf` harness))
        assertBool "the command boundary parses the typed selector" ("parseCaseSelector" `T.isInfixOf` command)
        let deadField = "test" <> "Suites"
        assertBool "generic fixture TestConfig has no dead suite list" (not (deadField `T.isInfixOf` fixture))
    , testCase "the repository TestSuite owns no lifecycle callback or self-invocation route" $ do
        cwd <- getCurrentDirectory
        root <- findRepoRoot cwd >>= maybe (assertFailure ("could not locate repo root from " ++ cwd)) pure
        let packageRoot = root </> "core" </> "hostbootstrap-core"
        description <- SourceGuard.readPackageDescription
        harnessPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Harness"
        commandPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Command"
        internalPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Harness.Lifecycle.Internal"
        ownershipPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Harness.Ownership"
        ownershipInternalPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Harness.Ownership.Internal"
        harness <- TIO.readFile harnessPath
        command <- TIO.readFile commandPath
        internal <- TIO.readFile internalPath
        ownership <- TIO.readFile ownershipPath
        ownershipInternal <- TIO.readFile ownershipInternalPath
        cabal <- TIO.readFile (packageRoot </> "hostbootstrap-core.cabal")
        publicModules <- either assertFailure pure (SourceGuard.effectiveMainExposedModules (T.unpack cabal))
        lifecycleComponent <-
            maybe
                (assertFailure "the harness lifecycle component is absent")
                pure
                (SourceGuard.namedStanza "library harness-lifecycle-internal" (T.unpack cabal))
        let ownershipExports = fst (T.breakOn ") where" ownership)
        assertBool "HarnessLifecycle stays abstract at the public facade" (not ("HarnessLifecycle (..)" `T.isInfixOf` harness))
        assertBool "the raw lifecycle constructor stays out of the facade" (not ("    harnessLifecycle," `T.isInfixOf` harness))
        assertBool "the raw lifecycle constructor exists only at the private-component boundary" ("data HarnessLifecycle = HarnessLifecycle" `T.isInfixOf` internal)
        assertBool "the constructor module is absent from the public library" ("HostBootstrap.Harness.Lifecycle.Internal" `notElem` publicModules)
        assertBool "the harness lifecycle component slice is non-empty" (not (null (SourceGuard.fieldValues "name" lifecycleComponent) && T.null (T.pack lifecycleComponent)))
        assertBool "the main library exposes at least one module, so the negative checks are not vacuous" (not (null publicModules))
        SourceGuard.fieldValues "visibility" lifecycleComponent @?= ["private"]
        assertBool "the close-control module is not exposed" ("HostBootstrap.Harness.Ownership.Internal" `notElem` publicModules)
        assertBool "the public ownership facade exposes no raw close action slot" (not ("stageOwnedHarnessClose" `T.isInfixOf` ownershipExports))
        mapM_
            ( \mutator ->
                assertBool
                    ("the close-control mutator escaped through public Ownership: " ++ T.unpack mutator)
                    (not (mutator `T.isInfixOf` ownershipExports))
            )
            [ "beginOwnedHarnessBinding"
            , "armOwnedHarnessBoundClose"
            , "rearmOwnedHarnessBoundClose"
            , "markOwnedHarnessClosePending"
            , "settleOwnedHarnessClose"
            , "consumeOwnedHarnessClose"
            ]
        assertBool "the private close control retains a fail-closed binding state" ("OwnedHarnessCloseBinding" `T.isInfixOf` ownershipInternal)
        assertBool "there is no public unit-test lifecycle module" (not ("HostBootstrap.Harness.Testing" `T.isInfixOf` cabal))
        assertBool "production command code cannot use the unit-test lifecycle alias" (not ("testingHarnessLifecycle" `T.isInfixOf` command))
        mapM_
            ( \forbidden ->
                assertBool
                    ("TestSuite still owns a top-level lifecycle shape: " ++ T.unpack forbidden)
                    (not (forbidden `T.isInfixOf` harness))
            )
            [ "variantWithConfig"
            , "LifecyclePlan"
            , "withLifecyclePlan"
            , "runSelfOrDie"
            , "[\"project\", \"up\"]"
            , "[\"project\", \"destroy\"]"
            ]
    , testCase "Harness command retains one exact plan and has no compatibility escape" $ do
        cwd <- getCurrentDirectory
        root <- findRepoRoot cwd >>= maybe (assertFailure ("could not locate repo root from " ++ cwd)) pure
        let packageRoot = root </> "core" </> "hostbootstrap-core"
        description <- SourceGuard.readPackageDescription
        commandPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Command"
        command <- TIO.readFile commandPath
        let start = "runTestRun selector = do"
            ending = "defaultInitArgs :: InitArgs"
            fromHarness = snd (T.breakOn start command)
            harnessSlice = fst (T.breakOn ending fromHarness)
            normalized = T.unwords (T.words harnessSlice)
            destroyKernel = snd (T.breakOn "runExactHarnessDestroyProjection ::" command)
            kernelNormalized = T.unwords (T.words destroyKernel)
            require fragment =
                assertBool
                    ("Harness command lost its exact-plan route: " ++ T.unpack fragment)
                    (fragment `T.isInfixOf` normalized)
            requireKernel fragment =
                assertBool
                    ("Harness destroy kernel lost its authenticated route: " ++ T.unpack fragment)
                    (fragment `T.isInfixOf` kernelNormalized)
            forbid fragment =
                assertBool
                    ("Harness command still contains compatibility shape " ++ T.unpack fragment)
                    (not (fragment `T.isInfixOf` harnessSlice))
            appearsBefore earlier later source =
                case T.breakOn earlier source of
                    (_, rest)
                        | T.null rest -> False
                        | otherwise -> later `T.isInfixOf` T.drop (T.length earlier) rest
        assertBool
            "could not isolate the Harness command route"
            (not (T.null fromHarness) && ending `T.isInfixOf` fromHarness)
        mapM_
            require
            [ "admitRun selector declarations matrix"
            , "ScopedConfigVariant"
            , "withHarnessFinalizedProjectSpec"
            , "withHarnessLifecycleProfile"
            , "withProjectPlan profile runRoot validated drafts"
            , "withCurrentFrame plan"
            , "LifecycleContext.withValidatedLifecycleContext runRoot store plan"
            , "beginOwnedHarnessBinding closeControl"
            , "withPersistedPlanSnapshot rootAuthority unbound plan"
            , "armOwnedHarnessBoundClose closeControl (currentHarnessCloseRoot root) (harnessRootModeLease root) lease"
            , "acquireOwnedRunConfig"
            , "runExactProjectUp"
            , "withExactHarnessDestroyGeneration"
            , "settleOwnedHarnessClose closeControl"
            , "withFreshHarnessInvocationFrom"
            , "rearmOwnedHarnessBoundClose closeControl freshCloseRoot freshMode freshLease"
            , "withRestartedBoundPlanSnapshot freshRoot freshLease verified freshPlan"
            , "useLifecycle authority (renderScopedProjectConfigBytes harnessCodec (validatedConfigValue validated)) (restartingHarnessLifecycle forwardAction restartAction finalReverseAction)"
            , "`finally` removeGeneratedConfig"
            ]
        mapM_
            requireKernel
            [ "withFreshHarnessDestroyInvocation"
            , "runExactHarnessDestroyProjection"
            , "withBoundProjectDestroyLifecycleEntry"
            , "runRootProjectReverseLifecycleEntry"
            , "destroySettledClosure"
            , "authorizeHarnessClose"
            , "markOwnedHarnessClosePending closeControl"
            ]
        T.count "withProjectPlan profile runRoot validated drafts" normalized @?= 1
        assertBool
            "test selection must precede exact plan construction"
            (appearsBefore "admitRun selector declarations matrix" "withProjectPlan profile runRoot validated drafts" normalized)
        assertBool
            "the generated config must exist before exact lifecycle interpretation"
            (appearsBefore "acquireOwnedRunConfig" "useLifecycle authority (renderScopedProjectConfigBytes harnessCodec (validatedConfigValue validated)) (restartingHarnessLifecycle forwardAction restartAction finalReverseAction)" normalized)
        assertBool
            "the fail-closed binding sentinel must precede durable plan binding"
            (appearsBefore "beginOwnedHarnessBinding closeControl" "withPersistedPlanSnapshot rootAuthority unbound plan" normalized)
        assertBool
            "root lifecycle context admission must precede durable plan binding"
            ( appearsBefore
                "LifecycleContext.withValidatedLifecycleContext runRoot store plan"
                "withPersistedPlanSnapshot rootAuthority unbound plan"
                normalized
            )
        assertBool
            "the exact bound fallback must be armed before generated-config work"
            ( appearsBefore
                "armOwnedHarnessBoundClose closeControl (currentHarnessCloseRoot root) (harnessRootModeLease root) lease"
                "acquireOwnedRunConfig"
                normalized
            )
        assertBool
            "the authenticated exact destroy must settle before terminal close authorization"
            (appearsBefore "runExactHarnessDestroyProjection" "authorizeHarnessClose" kernelNormalized)
        assertBool
            "settled-destroy closure evidence must precede terminal close authorization"
            (appearsBefore "destroySettledClosure" "authorizeHarnessClose" kernelNormalized)
        assertBool
            "persisted close authorization must precede the private pending state"
            (appearsBefore "authorizeHarnessClose" "markOwnedHarnessClosePending closeControl" kernelNormalized)
        mapM_
            forbid
            [ "variantWithConfig"
            , "projectPlanStepPlan"
            , "LifecyclePlan"
            , "withLifecyclePlan"
            , "withProfiledLifecyclePlan"
            , "persistPlanSnapshot"
            , "verifyPlanSnapshot"
            , "bindRunLease"
            , "runSelfOrDie"
            , "withProductionLifecycleProfile"
            , "HostBootstrap.Chain.Compatibility"
            , "stageOwnedHarnessClose"
            , "finalizeHarnessClose"
            , "runExactDestroyProjection"
            ]
    ]

cid :: T.Text -> CaseId
cid value = either (error . show) id (mkCaseId value)

vid :: T.Text -> VariantId
vid value = either (error . show) id (mkVariantId value)

draft :: T.Text -> a -> VariantDraft a
draft ident = variantDraft (vid ident)

selector :: T.Text -> CaseSelector
selector value = either (error . show) id (parseCaseSelector value)

fixtureCase :: T.Text -> Case
fixtureCase ident = Case (cid ident) AssertOnce

nonEmptyCaseIds :: [T.Text] -> NonEmpty CaseId
nonEmptyCaseIds (first : rest) = cid first :| map cid rest
nonEmptyCaseIds [] = error "test ConfigVariant needs at least one case"

-- | The one exception the generated-config case raises and catches, so no other failure is swallowed with it.
data SeededKill = SeededKill
    deriving (Show)

instance Exception SeededKill

-- | A production @.data@ path that does not exist, so the tripwire watches nothing for the cases that do not exercise it.
absentProductionData :: FilePath
absentProductionData = "/nonexistent-hostbootstrap-production-data"

fixtureRecoveredResourceExecutor :: (T.Text -> IO (Either T.Text ())) -> RecoveredResourceExecutor
fixtureRecoveredResourceExecutor run = RecoveredResourceExecutor $ \_ target requests acknowledge ->
    let report (Left failure) _ = pure (Left failure)
        report (Right ()) request = do
            outcome <- run (recoveredFrameTargetName target)
            case outcome of
                Left failure -> pure (Left failure)
                Right () -> acknowledge (recoveredRequestRecordKey request) (recoveredRequestSuccessor request)
     in foldM report (Right ()) requests
