{-# LANGUAGE CPP #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeApplications #-}

{- | The protected store, root/command authority, and the project-wide
lifecycle mode and run leases.

These cases run against a real filesystem and a real kernel lock: the exclusive
entry is proved by contending with an out-of-process @flock@, not by modelling
one. Every mode, lease, and invocation decision is a compare-and-swap over a
durable record, so the crash cases here are the ones an interrupted run
actually leaves behind.
-}
module AuthoritySpec (tests, runEntryProbe, runLivenessProbe, runLivenessHoldProbe, runLivenessInheritanceProbe, runModeProfileProbe, runCommandReservationProbe) where

import Control.Concurrent (forkFinally, forkIO, killThread, newEmptyMVar, putMVar, takeMVar, threadDelay)
import Control.Exception (AssertionFailed (AssertionFailed), IOException, SomeException, bracket_, displayException, finally, mask, throwIO, toException, try)
import Control.Monad (forM_, replicateM, when)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Builder as Builder
import qualified Data.ByteString.Char8 as ByteStringChar8
import qualified Data.ByteString.Lazy as LazyByteString
import Data.Char (toLower)
import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef, writeIORef)
import Data.List (isInfixOf, nub, sort)
import Data.List.NonEmpty (NonEmpty)
import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import qualified Data.Text.IO as TextIO
import Data.Word (Word64)
import Expect (expectRight)
import qualified Fixture
import qualified HandoffSpec as HandoffFixture
import HostBootstrap.Authority
import qualified HostBootstrap.Authority.FailedUp.Internal as FailedUp
import HostBootstrap.Authority.Kernel (
    CommandFrameName (..),
    CommandPlanDigest (..),
    CommandProjectName (..),
    CommandStoreIdentity (..),
    rootAuthorityStoreIdentity,
    validateAllocatedBrokerEpochKernel,
    validateReverseTargetEpochs,
    validateReverseTargetPlanEpoch,
 )
import qualified HostBootstrap.Authority.ProjectPlan as ProjectAuthority
import HostBootstrap.Lifecycle.ReverseRootIntent (ReverseRootIntent (..), decodeReverseRootIntent, encodeReverseRootIntent)
import qualified HostBootstrap.Authority.Testing as AuthorityFixture
import HostBootstrap.Config.Class (ProjectCfg (withProductionProjectCodec, withHarnessProjectCodec), ProjectCodec)
import HostBootstrap.Config.Schema (ValidatedConfig, VerifiedConfigWire, validatedConfigDigest, validatedConfigValue, withValidatedConfig)
import HostBootstrap.Config.Vocab (Production, harnessConfigAuthority)
import qualified HostBootstrap.Config.Vocab as V
import qualified HostBootstrap.Context as Context
import qualified HostBootstrap.Handoff as Handoff
import qualified HostBootstrap.Handoff.Rooted as RootedWire
import qualified HostBootstrap.Harness.Ownership.Internal as Close
import HostBootstrap.DocValidator (findRepoRoot)
import HostBootstrap.Digest (frameWire, sha256Hex)
import qualified HostBootstrap.Lifecycle.Context as LifecycleContext
import HostBootstrap.Lifecycle.Mode
import HostBootstrap.Lifecycle.Session (
    IntentOrigin (NoHistory),
    ProjectJournalState (ClosedProject, ClosingProject),
    SessionError (SessionAcquisitionBindingMismatch, SessionFenceSuperseded, SessionProjectClosing, SessionStaleCursorVersion, SessionStillOpen),
    VerifiedAllSessionsClosed,
    admissionPlanDigest,
    beginClosingProject,
    establishInitialFence,
    fenceEpochWord,
    foldRehydratedResourceSet,
    manifestSessionId,
    manifestSessionIsOpen,
    manifestSessions,
    openOperationSession,
    openProjectJournal,
    operationSessionId,
    readProjectJournalState,
    recordClosedProject,
    registerOperationIntent,
    sessionErrorMessage,
    verifyAllSessionsClosed,
    verifySessionManifest,
    withPreparedGate,
    withRehydratedResourceSet,
 )
import qualified HostBootstrap.Lifecycle.Session.Testing as TransactionFixture
import HostBootstrap.Lift (localContext)
import HostBootstrap.ProjectPlan (
    PlanDraft,
    PlanError (PlanDraftConfigurationMismatch),
    PlannedResourceKind (ClusterResourceKind),
    ProjectPlan,
    forward,
    planDraftsFromValidatedBuilder,
    plannedResourceFrame,
    plannedResourceKey,
    plannedStepOperationKey,
    renderSnapshot,
    stablePlanSnapshotDigest,
    stablePlanSnapshotRoot,
    withPlannedResourceOfKind,
 )
import HostBootstrap.ProjectPlan.Construct (withProjectPlan)
import HostBootstrap.ProjectPlan.Frame (projectFrameId, withCurrentFrame)
import HostBootstrap.ProjectPlan.Snapshot (BoundPlanSnapshot, SnapshotError (SnapshotVerificationError), withPersistedPlanSnapshot, withRestartedBoundPlanSnapshot)
import HostBootstrap.ProjectRoot (canonicalProjectRootPath, withCanonicalProjectRoot)
import HostBootstrap.Protected
import HostBootstrap.Reconcile (
    CanonicalPlanSnapshot,
    canonicalPlanSnapshotBytes,
    canonicalPlanSnapshotConfigDigest,
    canonicalPlanSnapshotDigest,
    canonicalPlanSnapshotRoot,
    canonicalPlanSnapshotSpecDigest,
    renderResourceRecordBundle,
    resourceRecordKey,
 )
import qualified HostBootstrap.Teardown as Teardown
import qualified TestRootedSession
import HostBootstrap.Teardown.Preparation (PreparationFacts (..), classifyPreparedRecord, validatePreparation)
import HostBootstrap.Step (
    StepFrame (..),
    StepObservation (StepChanged),
    StepPlan,
    contextInitStep,
    deployKindStep,
    deployVMStep,
    descendsVia,
    ensureStep,
    implementedAt,
    mkStepImplementationRevision,
    mkStepPlan,
    operationKeyText,
 )
import TestRootedSession (RecoveredForestDriveKernel (RecoveredForestDriveKernel))
import qualified TestLifecyclePlan
import ResourceRecordSpec (recordFixtureRecoveredResourceReleased, replaceFrame, withCanonicalResourceFixtureFor, writeRawOpenRevision)
import qualified HostBootstrap.Lifecycle.Session as SessionKernel
import qualified SessionSpec as TransactionFixture
import qualified TeardownSpec as TeardownFixture
import SealedExportInventory (pinnedExportLists)
import qualified SourceGuard
import System.Directory (
    copyFile,
    createDirectoryIfMissing,
    doesDirectoryExist,
    doesFileExist,
    getCurrentDirectory,
    listDirectory,
    removeDirectory,
    removeFile,
    renameDirectory,
    renameFile,
 )
import System.Environment (getExecutablePath)
import System.Exit (ExitCode (ExitFailure, ExitSuccess), exitSuccess, exitWith)
import System.FilePath (takeDirectory, takeExtension, (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.IO (hFlush, hGetLine, hPutStrLn, stderr, stdout)
import System.Process (CreateProcess (std_err, std_out), StdStream (CreatePipe), cleanupProcess, createProcess, getProcessExitCode, proc, readProcessWithExitCode, spawnProcess, terminateProcess, waitForProcess)
import GHC.IO.Exception (IOErrorType (UnsupportedOperation))
import GHC.IO.Handle.Lock (FileLockingNotSupported (FileLockingNotSupported))
import System.IO.Error (doesNotExistErrorType, ioeGetErrorString, mkIOError, permissionErrorType)
#ifndef mingw32_HOST_OS
import System.Posix.Files (setFileMode)
import System.Posix.User (getEffectiveUserID)
#endif
import System.Timeout (timeout)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))
import Text.Read (readMaybe)
import Unsafe.Coerce (unsafeCoerce)

{- | The out-of-process half of the exclusive-entry case: open the same store
and attempt its entry without blocking. Exit 0 when the entry was acquired, 3
when another holder has it, 4 when the store could not be opened at all.
-}
runEntryProbe :: FilePath -> IO ()
runEntryProbe storeRoot = do
    opened <- openProtectedStore storeRoot
    case opened of
        Left _ -> exitWith (ExitFailure 4)
        Right store -> do
            outcome <- tryProtectedEntry store (\_ -> pure (Right ()))
            case outcome of
                Right (Just ()) -> exitSuccess
                Right Nothing -> exitWith (ExitFailure 3)
                Left _ -> exitWith (ExitFailure 4)

-- | Exit 0 for an acquired liveness extent, 3 for contention, and 4 for a refusal.
runLivenessProbe :: FilePath -> String -> IO ()
runLivenessProbe storeRoot name = do
    opened <- openProtectedStore storeRoot
    case opened of
        Left _ -> exitWith (ExitFailure 4)
        Right store -> do
            outcome <- withRunLiveness store (Text.pack name) (pure ())
            case outcome of
                Right (Just ()) -> exitSuccess
                Right Nothing -> exitWith (ExitFailure 3)
                Left _ -> exitWith (ExitFailure 4)

-- | Hold the run liveness lock until the parent closes this process's standard
-- input, announcing on standard output once the lock is held, so a test can
-- contend with a peer process on every host.
runLivenessHoldProbe :: FilePath -> String -> IO ()
runLivenessHoldProbe storeRoot name = do
    opened <- openProtectedStore storeRoot
    case opened of
        Left _ -> exitWith (ExitFailure 4)
        Right store -> do
            outcome <-
                withRunLiveness store (Text.pack name) $ do
                    putStrLn "held" >> hFlush stdout
                    contents <- getContents
                    length contents `seq` pure ()
            case outcome of
                Right (Just ()) -> exitSuccess
                Right Nothing -> exitWith (ExitFailure 3)
                Left _ -> exitWith (ExitFailure 4)

-- | Remain alive after the parent leaves its liveness extent.
runLivenessInheritanceProbe :: IO ()
runLivenessInheritanceProbe = threadDelay 10000000

-- | Rebuild the recorded reservation after announcing readiness. The parent
-- holds the store entry until both process and thread contenders are ready.
runCommandReservationProbe :: FilePath -> String -> String -> String -> IO ()
runCommandReservationProbe storeRoot rawEpoch planDigest frameKey =
    case readMaybe rawEpoch :: Maybe Integer of
        Just word | word > 0 && word <= toInteger (maxBound :: Word64) -> do
            opened <- openProtectedStore storeRoot
            case opened of
                Left failure -> failed (show failure)
                Right store -> do
                    putStrLn "ready"
                    hFlush stdout
                    attempted <- try @SomeException $
                        rebuildAndReserveCommand store (fromInteger word) ProjectUp Execute (Text.pack planDigest) (Text.pack frameKey)
                    case attempted of
                        Right (Right _) -> exitSuccess
                        Right (Left AuthorityInvocationConsumed{}) -> exitWith (ExitFailure 3)
                        Right (Left failure) -> failed (show failure)
                        Left failure -> failed (displayException failure)
        _ -> failed "the command-reservation probe requires a positive broker epoch"
  where
    failed reason = hPutStrLn stderr reason >> exitWith (ExitFailure 4)

{- | The out-of-process half of the **cross-profile** exclusion: open the same
project's store in a separate process and attempt the named lifecycle profile.

The composite root brackets take the mode inside one exclusive entry and then
release the entry, so by the time a holder's body runs, the only thing a
competitor can contend on is the durable mode record. That is what makes this a
cross-*profile* probe rather than a second exclusive-entry probe: the competitor
reaches the mode compare-and-swap and is refused there, by name.

Its only report is its own outcome — exit 0 when it took the profile, 3 when the
mode refused it (with the held/wanted pair written to @reasonPath@), 4 otherwise.
It never reports what the holder is doing, so no read-only lease observer is
introduced (§ EE).
-}
runModeProfileProbe :: FilePath -> String -> FilePath -> IO ()
runModeProfileProbe storeRoot profile reasonPath = do
    opened <- openProtectedStore storeRoot
    case opened of
        Left _ -> exitWith (ExitFailure 4)
        Right store ->
            Fixture.withFixtureInstalledProject $ \project ->
                report =<< attempt store project
  where
    attempt store project = case profile of
        "production" ->
            withProductionRoot store project ProjectUp (\_ -> pure (Right ()))
        "oversized-snapshot" -> withProtectedEntry' store $ \session -> do
            inspected <- inspectPlanSnapshot session project (Text.replicate 48 "A")
            pure $ case inspected of
                Left (ModeStoreFailure (ProtectedInvalid _)) -> Right ()
                Left failure -> Left failure
                Right _ -> Left (ModeInvalidIdentity "an oversized snapshot address was admitted")
        "harness" -> do
            swept <- recoverAbandonedHarnessRuns store project neverResolves neverResolves
            case swept of
                Left failure -> pure (Left failure)
                Right proof ->
                    withHarnessRoot
                        store
                        project
                        ProjectUp
                        (satisfiedPreconditions project)
                        proof
                        (\_ -> pure (Right ()))
        _ -> pure (Left (ModeInvalidIdentity (Text.pack ("unknown profile " <> profile))))

    report (Right ()) = exitSuccess
    report (Left failure@(ModeHeldByAnother held wanted)) = do
        writeFile reasonPath (Text.unpack held <> "\t" <> Text.unpack wanted)
        failure `seq` exitWith (ExitFailure 3)
    report (Left failure) = do
        writeFile reasonPath (Text.unpack (modeErrorMessage failure))
        exitWith (ExitFailure 4)

-- | The runtime shape of a settled forest, so a test can present one with no frames.
data EmptyForestFixture = EmptyForestFixture Text.Text [Text.Text] Int Int

tests :: TestTree
tests =
    testGroup
        "AuthoritySpec"
        [ testGroup "the protected store" storeCases
        , testCase "reverse target epoch projections agree before admission" $ do
            validateReverseTargetEpochs 7 7 7 @?= Right 7
            validateReverseTargetEpochs 7 8 7 @?= Left "lifecycle entry: target root and mode broker epochs differ"
            validateReverseTargetEpochs 7 7 8 @?= Left "lifecycle entry: target root and recovered-profile broker epochs differ"
            validateReverseTargetEpochs 7 8 9 @?= Left "lifecycle entry: target root and mode broker epochs differ"
            validateReverseTargetPlanEpoch 7 7 @?= Right ()
            validateReverseTargetPlanEpoch 7 8 @?= Left "lifecycle entry: target plan broker epoch differs"
        , testGroup "root and command authority" authorityCases
        , testGroup "failed-up-root-authority" failedUpRootAuthorityCases
        , testGroup "the one-use reservation kernel" commandReservationCases
        , testGroup "live broker allocation" allocatedBrokerEpochCases
        , testGroup "project mode and run leases" modeCases
        , testGroup "invocation and terminal close" closeCases
        , testGroup "abandoned-run recovery" recoveryCases
        , testGroup "plan migration" migrationCases
        , testGroup "library source discovery" librarySourceDiscoveryCases
        , testGroup "authority error construction witnesses" authorityErrorConstructionCases
        , testGroup "transitive library imports" libraryImportClosureCases
        , testGroup "sealed public export surfaces" sealedExportSurfaceCases
        ]

failedUpRootAuthorityCases :: [TestTree]
failedUpRootAuthorityCases =
    [ failedUpRootCase "duplicate reached" ["project:root", "project:root"] [] "host-orchestrator-0" "exact" "failed"
        (Left "failed-Up unwind authority: the reached-operation set contains a duplicate")
    , failedUpRootCase "unreached unresolved" ["project:root"] ["project:other"] "host-orchestrator-0" "exact" "failed"
        (Left "failed-Up unwind authority: an unresolved operation was not reached by the failed Up")
    , failedUpRootCase "duplicate unresolved" ["project:root"] ["project:root", "project:root"] "host-orchestrator-0" "exact" "failed"
        (Left "failed-Up unwind authority: the unresolved-operation set contains a duplicate")
    , failedUpRootCase "foreign binding" ["project:root"] [] "host-orchestrator-0" "foreign" "failed"
        (Left "failed-Up unwind authority: the failed report names another admitted binding")
    , failedUpRootCase "outside reached" ["project:other"] [] "host-orchestrator-0" "exact" "failed"
        (Left "failed-Up unwind authority: the failed report reaches an operation outside the frozen prefix")
    , failedUpRootCase "non-failed report" ["project:root"] [] "host-orchestrator-0" "exact" "refused"
        (Left "failed-Up unwind authority: the report is not a failed forward report")
    , failedUpRootCase "empty binding" ["project:root"] [] "host-orchestrator-0" "empty" "failed"
        (Left "failed-Up unwind authority: the admitted binding is empty")
    , failedUpRootCase "foreign root frame" ["project:root"] [] "not-a-frame" "exact" "failed"
        (Left "failed-Up unwind authority: the failed root frame is not the catalog root")
    , failedUpRootCase "failed descent row is not an operation" ["project:root"] ["project:root"] "host-orchestrator-0" "exact" "descent"
        (Right ["project:root"])
    ]

failedUpRootCase :: String -> [Text] -> [Text] -> Text -> String -> String -> Either Text [Text] -> TestTree
failedUpRootCase label reached unresolved frame bindingMode reportMode expected = testCase label $
    TeardownFixture.withNestedRootedCatalog $ \_ _ root catalog ->
        HandoffFixture.withForwardLifecycleFixture 117 $ \binding _ -> do
            let expectedBinding = case bindingMode of
                    "empty" -> ByteString.empty
                    "foreign" -> "another-binding"
                    _ -> binding
                rows = if reportMode == "descent"
                    then [("project:root", "succeeded", "none"), ("descent/child", "failed", "child failed")]
                    else [("project:root", "failed", "operation failed")]
            report <- expectRight $ if reportMode == "refused"
                then Handoff.renderForwardRefusedLifecycleReport binding "refused"
                else Handoff.renderForwardFailedLifecycleReportWithObservations binding rows "failed"
            FailedUp.withRootFailedUpUnwindAuthorityKernel root catalog report expectedBinding frame reached unresolved
                (\authority -> FailedUp.withFailedUpCleanupOperationsKernel authority id)
                @?= expected

sealedExportSurfaceCases :: [TestTree]
sealedExportSurfaceCases =
    [ testCase "every exposed sealed importer and local sealed surface has one exact export pin" $
        SourceGuard.withPackageSourceIn [] $ \packageRoot _ -> do
            packageDescription <- readFile (packageRoot </> "hostbootstrap-core.cabal")
            sources <- SourceGuard.readLibrarySources packageRoot packageDescription
            exposed <- either assertFailure pure (SourceGuard.effectiveMainExposedModules packageDescription)
            sort exposed @?= sort (map fst pinnedExportLists <>
                [ "HostBootstrap.Dhall.Hoist"
                , "HostBootstrap.Lifecycle.Closure"
                , "HostBootstrap.ProjectRoot"
                , "HostBootstrap.ProjectScope"
                , "HostBootstrap.Wsl2.GlobalWall.ConfigBytes"
                ])
            let inventory = [(name, SourceGuard.repoRelativePath packageRoot path, source) | (name, path, source) <- sources]
            checkSealedExportInventory
                ["HostBootstrap.Protected", "HostBootstrap.Ensure.GuestBootstrap", "HostBootstrap.Lift.Context", "HostBootstrap.RegistryPlan", "HostBootstrap.Registry.Deployment", "HostBootstrap.DockerDaemon"]
                packageDescription inventory pinnedExportLists
                @?= Right ()
    , testCase "every named library unit is explicitly private" $
        SourceGuard.readPackageDescription >>= (\packageDescription -> checkPrivateLibraries packageDescription @?= Right ())
    , testCase "a main-library hidden importer is discovered" $
        check [] description [public ["import HostBootstrap.Hidden"]] pin @?= Right ()
    , testCase "qualified package imports from a private unit are discovered" $
        check [] description [public ["import qualified \"private-unit\" HostBootstrap.Private as Private"]] pin @?= Right ()
    , testCase "an exposed facade with no sealed import needs no pin" $
        check [] description [public ["import Data.Text"]] [] @?= Right ()
    , testCase "comments and strings cannot manufacture a sealed importer" $
        check [] description [public ["-- import HostBootstrap.Hidden", "quoted = \"import HostBootstrap.Private\""]] [] @?= Right ()
    , testCase "a newly exposed sealed importer cannot escape the inventory" $
        check [] (description <> "  exposed-modules: HostBootstrap.New\n")
            [public ["import HostBootstrap.Hidden"], node "HostBootstrap.New" "src/new.hs" "extra" ["import HostBootstrap.Hidden"]] pin
            @?= Left "sealed export inventory modules differ; missing: [\"HostBootstrap.New\"]; stale: []"
    , testCase "a missing pin refuses with the missing module" $
        check [] description [public ["import HostBootstrap.Hidden"]] []
            @?= Left "sealed export inventory modules differ; missing: [\"HostBootstrap.Public\"]; stale: []"
    , testCase "a duplicate pin is refused before map lookup could hide it" $
        check [] description [public ["import HostBootstrap.Hidden"]] (pin <> pin)
            @?= Left "duplicate sealed export inventory modules: [\"HostBootstrap.Public\"]"
    , testCase "a stale pin is refused" $
        check [] description [public []] pin
            @?= Left "sealed export inventory modules differ; missing: []; stale: [\"HostBootstrap.Public\"]"
    , testCase "an added export changes the exact pinned token list" $
        check [] description [node "HostBootstrap.Public" "src/public.hs" "Opaque, safeValue, minted" ["import HostBootstrap.Hidden"]] pin
            @?= Left "sealed export list changed: HostBootstrap.Public (src/public.hs)"
    , testCase "constructor exports and export order remain part of the pin" $ do
        check [] description [node "HostBootstrap.Public" "src/public.hs" "Opaque (..), safeValue" ["import HostBootstrap.Hidden"]] pin
            @?= Left "sealed export list changed: HostBootstrap.Public (src/public.hs)"
        check [] description [node "HostBootstrap.Public" "src/public.hs" "safeValue, Opaque" ["import HostBootstrap.Hidden"]] pin
            @?= Left "sealed export list changed: HostBootstrap.Public (src/public.hs)"
    , testCase "an implicit export list refuses instead of pinning everything" $
        check [] description [("HostBootstrap.Public", "src/public.hs", "module HostBootstrap.Public where\nimport HostBootstrap.Hidden\n")] pin
            @?= Left "sealed facade has no explicit export list: HostBootstrap.Public (src/public.hs)"
    , testCase "missing and ambiguous exposed source homes refuse" $ do
        check [] description [] pin @?= Left "exposed module source missing: HostBootstrap.Public"
        check [] description [public [], node "HostBootstrap.Public" "internal/public.hs" "Opaque, safeValue" []] pin
            @?= Left "exposed module source ambiguous: HostBootstrap.Public"
    , testCase "a local sealed surface is pinned through the explicit supplement" $
        check ["HostBootstrap.Public"] description [public []] pin @?= Right ()
    , testCase "a reexported sealed facade keeps its reviewed export pin" $
        check [] reexportDescription [public ["import HostBootstrap.Hidden"]] pin @?= Right ()
    , testCase "a changed reexported facade refuses its reviewed export pin" $
        check [] reexportDescription [node "HostBootstrap.Public" "internal/public.hs" "Opaque, safeValue, minted" ["import HostBootstrap.Hidden"]] pin
            @?= Left "sealed export list changed: HostBootstrap.Public (internal/public.hs)"
    , testCase "a missing common module stanza refuses public enumeration" $
        SourceGuard.effectiveMainExposedModules "library\n  import: missing\n"
            @?= Left "common stanza for module fields is absent: missing"
    , testCase "implementation ownership and Main visibility follow distinct component fields" $ do
        let implementationDescription = unlines
                [ "library"
                , "  hs-source-dirs: src"
                , "  other-modules: HostBootstrap.Local"
                , "  reexported-modules: HostBootstrap.Public"
                , "library handoff-implementation-internal"
                , "  visibility: private"
                , "  hs-source-dirs: internal/handoff-implementation"
                , "  exposed-modules: HostBootstrap.Public, HostBootstrap.Hidden"
                , "  other-modules: HostBootstrap.Deep"
                , "library unrelated-data"
                , "  exposed-modules: HostBootstrap.Data"
                ]
            owner = "library handoff-implementation-internal"
        SourceGuard.mainImplementationOwners implementationDescription @?= Right
            [ ("HostBootstrap.Local", "library")
            , ("HostBootstrap.Public", owner)
            , ("HostBootstrap.Hidden", owner)
            , ("HostBootstrap.Deep", owner)
            ]
        SourceGuard.mainImplementationModuleNames implementationDescription
            @?= Right ["HostBootstrap.Local", "HostBootstrap.Public", "HostBootstrap.Hidden", "HostBootstrap.Deep"]
        SourceGuard.mainImplementationHiddenModules implementationDescription
            @?= Right ["HostBootstrap.Local", "HostBootstrap.Hidden", "HostBootstrap.Deep"]
        SourceGuard.mainImplementationOwners (implementationDescription <> "library duplicate\n  other-modules: HostBootstrap.Hidden\n")
            @?= SourceGuard.mainImplementationOwners implementationDescription
        SourceGuard.mainImplementationOwners ("library\n  import: missing\n")
            @?= Left "common stanza for module fields is absent: missing"
    , testCase "a cyclic common module stanza refuses public enumeration" $
        SourceGuard.effectiveMainExposedModules "common first\n  import: second\ncommon second\n  import: first\nlibrary\n  import: first\n"
            @?= Left "cyclic common stanza in module fields: first"
    , testCase "common BuildInfo modules do not become public library modules" $
        SourceGuard.effectiveMainExposedModules "common shared\n  other-modules: HostBootstrap.Hidden\nlibrary\n  import: shared\n  exposed-modules: HostBootstrap.Public\n"
            @?= Right ["HostBootstrap.Public"]
    , testCase "library public fields cannot be inherited from common BuildInfo" $
        forM_ ["exposed-modules", "reexported-modules"] $ \field ->
            SourceGuard.effectiveMainExposedModules ("common shared\n  " <> field <> ": HostBootstrap.Public\nlibrary\n  import: shared\n")
                @?= Left ("library module field " <> field <> " appears in common stanza: shared")
    , testCase "public enumeration refuses qualified or aliased Cabal reexports" $
        forM_
            [ ( "hostbootstrap-core:HostBootstrap.Public"
              , "unsupported module syntax in reexported-modules: [\"hostbootstrap-core:HostBootstrap.Public\"]"
              )
            , ( "HostBootstrap.Public as HostBootstrap.Alias"
              , "unsupported module syntax in reexported-modules: [\"HostBootstrap.Public\",\"as\",\"HostBootstrap.Alias\"]"
              )
            ] $ \(reexport, expected) ->
                SourceGuard.effectiveMainExposedModules ("library\n  reexported-modules: " <> reexport <> "\n") @?= Left expected
    , testCase "a supplemental surface must still be exposed" $
        check ["HostBootstrap.Absent"] description [public []] []
            @?= Left "supplemental sealed surface is not exposed: HostBootstrap.Absent"
    , testCase "private visibility accepts case-neutral field spelling" $
        checkPrivateLibraries description @?= Right ()
    , testCase "a new public unit cannot hide behind the fixture compiler's visibility" $
        checkPrivateLibraries (description <> "library new-unit\n  visibility: public\n")
            @?= Left "named library is not explicitly private: library new-unit"
    , testCase "a missing private declaration is refused" $
        checkPrivateLibraries (description <> "library missing-visibility\n  hs-source-dirs: internal/missing\n")
            @?= Left "named library is not explicitly private: library missing-visibility"
    ]
  where
    check = checkSealedExportInventory
    pin = [("HostBootstrap.Public", "Opaque, safeValue")]
    public = node "HostBootstrap.Public" "src/public.hs" "Opaque, safeValue"
    node name path exports imports = (name, path, unlines (("module " <> name <> " (" <> exports <> ") where") : imports))
    description = unlines
        [ "library private-unit"
        , "  ViSiBiLiTy: private"
        , "  exposed-modules: HostBootstrap.Private"
        , "  other-modules: HostBootstrap.Private.Hidden"
        , "library"
        , "  exposed-modules: HostBootstrap.Public"
        , "  other-modules: HostBootstrap.Hidden"
        ]
    reexportDescription = unlines
        [ "library implementation"
        , "  visibility: private"
        , "  exposed-modules: HostBootstrap.Public"
        , "library"
        , "  other-modules: HostBootstrap.Hidden"
        , "  reexported-modules: HostBootstrap.Public"
        ]

-- | Match the complete dynamic facade set before inspecting any export list.
-- Expected text contains only reviewed exports, never a digest of whole files.
checkSealedExportInventory ::
    [String] -> String -> [(String, FilePath, String)] -> [(String, String)] -> Either String ()
checkSealedExportInventory supplemental description sources pins = do
    mainLibrary <- maybe (Left "the main library stanza is absent") Right (SourceGuard.mainLibraryStanza description)
    exposed <- SourceGuard.effectiveMainExposedModules description
    let privateModules = concat
            [ SourceGuard.fieldModules field body
            | (_, body) <- namedLibraryBodies description
            , field <- ["exposed-modules", "other-modules"]
            ]
        hidden = SourceGuard.fieldModules "other-modules" mainLibrary <> privateModules
        names = map fst pins
        duplicates = sort [name | name <- nub names, length (filter (== name) names) > 1]
    if null duplicates then Right () else Left ("duplicate sealed export inventory modules: " <> show duplicates)
    mapM_ (\name -> if name `elem` exposed then Right () else Left ("supplemental sealed surface is not exposed: " <> name)) supplemental
    publicSources <- traverse sourceFor exposed
    let required = sort . nub $ supplemental <>
            [ name
            | (name, _, source) <- publicSources
            , any (`elem` hidden) (SourceGuard.haskellImports source)
            ]
        missing = filter (`notElem` names) required
        stale = sort (filter (`notElem` required) names)
    if null missing && null stale
        then mapM_ check [entry | entry@(name, _, _) <- publicSources, name `elem` required]
        else Left ("sealed export inventory modules differ; missing: " <> show missing <> "; stale: " <> show stale)
  where
    sourceFor name = case [entry | entry@(observed, _, _) <- sources, observed == name] of
        [entry] -> Right entry
        [] -> Left ("exposed module source missing: " <> name)
        _ -> Left ("exposed module source ambiguous: " <> name)
    check (name, path, source) = do
        expected <- maybe (Left ("sealed export pin missing: " <> name)) Right (lookup name pins)
        observed <- maybe (Left ("sealed facade has no explicit export list: " <> name <> " (" <> path <> ")")) Right
            (SourceGuard.moduleExportTokens name source)
        if observed == SourceGuard.haskellTokens expected
            then Right ()
            else Left ("sealed export list changed: " <> name <> " (" <> path <> ")")

namedLibraryBodies :: String -> [(String, String)]
namedLibraryBodies description =
    [ (header, SourceGuard.componentBody component)
    | component <- SourceGuard.componentStanzas description
    , let header = SourceGuard.componentHeader component
    , "library" : _name : _ <- [map (map toLower) (words header)]
    ]

checkPrivateLibraries :: String -> Either String ()
checkPrivateLibraries description =
    mapM_ check (namedLibraryBodies description)
  where
    check (name, body)
        | SourceGuard.fieldValues "visibility" body == ["private"] = Right ()
        | otherwise = Left ("named library is not explicitly private: " <> name)

libraryImportClosureCases :: [TestTree]
libraryImportClosureCases =
    [ testCase "a direct configuration import is in the closure" $
        run [rootNode ["import HostBootstrap.Config.Vocab"], node "HostBootstrap.Config.Vocab" "src/HostBootstrap/Config/Vocab.hs" []]
            @?= Right [("HostBootstrap.Config.Vocab", "src/HostBootstrap/Config/Vocab.hs")]
    , testCase "a qualified reconcile import is in the closure" $
        run [rootNode ["import qualified HostBootstrap.Reconcile as Reconcile"], node "HostBootstrap.Reconcile" "src/HostBootstrap/Reconcile.hs" []]
            @?= Right [("HostBootstrap.Reconcile", "src/HostBootstrap/Reconcile.hs")]
    , testCase "transitive dependencies resolve through private library roots" $
        run
            [ rootNode ["import HostBootstrap.Ownership.Private"]
            , node "HostBootstrap.Ownership.Private" "internal/ownership/Private.hs" ["import HostBootstrap.Effect.Private"]
            , node "HostBootstrap.Effect.Private" "internal/effect/Private.hs" ["import qualified HostBootstrap.Config.Vocab as Config"]
            , node "HostBootstrap.Config.Vocab" "src/HostBootstrap/Config/Vocab.hs" []
            ] @?= Right
                [ ("HostBootstrap.Config.Vocab", "src/HostBootstrap/Config/Vocab.hs")
                , ("HostBootstrap.Effect.Private", "internal/effect/Private.hs")
                , ("HostBootstrap.Ownership.Private", "internal/ownership/Private.hs")
                ]
    , testCase "a cycle back to the root does not discard a later leaf" $
        run
            [ rootNode ["import HostBootstrap.PrivateA"]
            , node "HostBootstrap.PrivateA" "internal/a.hs" ["import HostBootstrap.PrivateB"]
            , node "HostBootstrap.PrivateB" "internal/b.hs" ["import HostBootstrap.Root", "import HostBootstrap.ZLeaf"]
            , node "HostBootstrap.ZLeaf" "src/leaf.hs" []
            ] @?= Right [("HostBootstrap.PrivateA", "internal/a.hs"), ("HostBootstrap.PrivateB", "internal/b.hs"), ("HostBootstrap.ZLeaf", "src/leaf.hs")]
    , testCase "a diamond visits each dependency once in sorted order" $
        run
            [ rootNode ["import HostBootstrap.Right", "import HostBootstrap.Left"]
            , node "HostBootstrap.Left" "src/left.hs" ["import HostBootstrap.Shared"]
            , node "HostBootstrap.Right" "src/right.hs" ["import HostBootstrap.Shared"]
            , node "HostBootstrap.Shared" "internal/shared.hs" []
            ] @?= Right [("HostBootstrap.Left", "src/left.hs"), ("HostBootstrap.Right", "src/right.hs"), ("HostBootstrap.Shared", "internal/shared.hs")]
    , testCase "an unresolved dependency names its private importer and path" $
        run [rootNode ["import HostBootstrap.Private"], node "HostBootstrap.Private" "internal/private.hs" ["import HostBootstrap.Missing"]]
            @?= Left "HostBootstrap module missing: HostBootstrap.Missing imported by HostBootstrap.Private (internal/private.hs)"
    , testCase "an ambiguous dependency names its importer and candidate paths" $
        run [rootNode ["import HostBootstrap.Duplicate"], node "HostBootstrap.Duplicate" "src/duplicate.hs" [], node "HostBootstrap.Duplicate" "internal/duplicate.hs" []]
            @?= Left ("HostBootstrap module ambiguous: HostBootstrap.Duplicate imported by " <> root <> " (" <> rootPath <> "); candidates: " <> show (["internal/duplicate.hs", "src/duplicate.hs"] :: [FilePath]))
    , testCase "an unresolved root refuses" $
        run [] @?= Left ("HostBootstrap module missing: " <> root <> " (root)")
    , testCase "an ambiguous root refuses" $
        run [rootNode [], node root "src/root.hs" []]
            @?= Left ("HostBootstrap module ambiguous: " <> root <> " (root); candidates: " <> show [rootPath, "src/root.hs"])
    , testCase "external namespaces and quoted or commented imports are ignored" $
        run [rootNode ["import Data.Text", "import System.Directory", "import HostBootstrapper.Library", "-- import HostBootstrap.Missing", "quoted = \"import HostBootstrap.Missing\""]]
            @?= Right []
    ]
  where
    root = "HostBootstrap.Root"
    rootPath = "internal/authority/HostBootstrap/Root.hs"
    node name path imports = (name, path, unlines (("module " <> name <> " where") : imports))
    rootNode = node root rootPath
    run inventory = SourceGuard.transitiveHostBootstrapImports inventory root

authorityErrorConstructionCases :: [TestTree]
authorityErrorConstructionCases =
    [ testCase "every declared AuthorityError has a production construction witness" $
        SourceGuard.withPackageSourceIn [] $ \packageRoot _ -> do
            description <- readFile (packageRoot </> "hostbootstrap-core.cabal")
            sources <- SourceGuard.readLibrarySources packageRoot description
            check [(name, source) | (name, _, source) <- sources] @?= Right []
    , testCase "named RHS construction may live in another library module" $
        check [("Declaration", declaration), ("Producer", "produce = pure (Left (Unused reason))\n")] @?= Right []
    , testCase "case RHS construction is recognized" $
        check (fixture ["produce input = case input of", "  Nothing -> pure (Left (Unused reason))"]) @?= Right []
    , testCase "balanced argument groups and literal delimiters are recognized" $ do
        check (fixture ["produce = pure (Left (Unused (Text.pack reason)))"]) @?= Right []
        check (fixture ["produce = pure (Left (Unused \")\"))"]) @?= Right []
    , testCase "the complete closed verb parser is a construction witness" $
        check [("Parser", parserDeclaration <> parser)] @?= Right []
    , testCase "a changed verb parser has no implicit bare-Left exception" $
        check [("Parser", parserDeclaration <> parser <> "  extra -> Left (AuthorityUnknownVerb extra)\n")]
            @?= Right ["AuthorityUnknownVerb"]
    , testCase "every constructor argument is required" $ do
        let two body = [("Fixture", "data AuthorityError = Two Text Text\n" <> body)]
        check (two "produce = pure (Left (Two first))\n") @?= Right ["Two"]
        check (two "produce = pure (Left (Two first second))\n") @?= Right []
    , testCase "a missing declaration refuses" $
        check [("Fixture", "produce = pure (Left (Unused reason))\n")] @?= Left "AuthorityError declaration missing"
    , testCase "ambiguous declarations refuse" $
        check [("First", declaration), ("Second", declaration)] @?= Left "AuthorityError declaration ambiguous"
    , testCase "an unsupported constructor shape refuses" $
        check [("Fixture", "data AuthorityError = Unused (Maybe Text)\n")]
            @?= Left "AuthorityError must be a simple prefix-constructor sum"
    ]
        <> [ testCase label $ check (fixture body) @?= Right ["Unused"]
           | (label, body) <-
                [ ("a declaration alone is not construction", [])
                , ("the renderer is excluded even when it constructs", ["authorityErrorMessage failure = pure (Left (Unused reason))"])
                , ("a function pattern is not construction", ["observe (Unused reason) = reason"])
                , ("a case pattern is not construction", ["observe value = case value of", "  Unused reason -> reason"])
                , ("a lambda pattern is not construction", ["observe = \\(Unused reason) -> reason"])
                , ("a view pattern is not construction", ["observe (id -> Left (Unused reason)) = reason"])
                , ("a bare Left pattern is not construction", ["observe (Left (Unused reason)) = reason"])
                , ("a shadowed pure function binder is not construction", ["pure (Left (Unused reason)) = reason", "pure _ = \"fallback\""])
                , ("an import alone is not construction", ["import Foreign (Unused)"])
                , ("comments cannot manufacture expression anchors", ["-- produce = pure (Left (Unused reason))", "{- nested {- comment -}", "produce = pure (Left (Unused reason))", "-}"])
                , ("a string is not construction", ["quoted = \"= pure (Left (Unused reason))\""])
                , ("a type signature is not construction", ["observe :: a -> pure (Left (Unused reason))"])
                , ("a type synonym is not construction", ["type Mention pure reason = pure (Left (Unused reason))"])
                , ("an unapplied constructor is not construction", ["produce = pure (Left (Unused))"])
                , ("an unbalanced construction is not evidence", ["produce = pure (Left (Unused reason)"])
                , ("mismatched nested delimiters are not evidence", ["produce = pure (Left (Unused [reason)))"])
                , ("an unrecognized expression style fails closed", ["produce = pure $ Left (Unused reason)"])
                ]
           ]
  where
    check = SourceGuard.unproducedAuthorityErrorConstructors
    declaration = "data AuthorityError = Unused Text\n"
    fixture body = [("Fixture", declaration <> unlines body)]
    parserDeclaration = "data AuthorityError = AuthorityUnknownVerb Text\n"
    parser = unlines
        [ "parseProjectVerb raw = case raw of"
        , "  \"up\" -> Right (SomeProjectVerb ProjectUp)"
        , "  \"down\" -> Right (SomeProjectVerb ProjectDown)"
        , "  \"destroy\" -> Right (SomeProjectVerb ProjectDestroy)"
        , "  _ -> Left (AuthorityUnknownVerb raw)"
        ]

librarySourceDiscoveryCases :: [TestTree]
librarySourceDiscoveryCases =
    [ testCase "module lookup follows a private library home and deduplicates shared roots" $
        withSystemTempDirectory "hostbootstrap-library-source-home" $ \packageRoot -> do
            let description = unlines
                    [ "common shared"
                    , "  hs-source-dirs: src"
                    , "library"
                    , "  import: shared"
                    , "  hs-source-dirs: src/."
                    , "library earlier-private"
                    , "  hs-source-dirs: src"
                    , "library authority-private"
                    , "  hs-source-dirs: internal/authority"
                    , "executable helper"
                    , "  hs-source-dirs: app"
                    , "test-suite checks"
                    , "  hs-source-dirs: test"
                    ]
            public <- writeFixtureModule packageRoot "src" "HostBootstrap.Public"
            kernel <- writeFixtureModule packageRoot ("internal" </> "authority") "HostBootstrap.Authority.Kernel"
            _ <- writeFixtureModule packageRoot "app" "Ignored.Application"
            _ <- writeFixtureModule packageRoot "test" "Ignored.Test"
            SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Authority.Kernel" >>= (@?= kernel)
            SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Public" >>= (@?= public)
            sources <- SourceGuard.readLibrarySources packageRoot description
            [(name, path) | (name, path, _) <- sources]
                @?= [("HostBootstrap.Authority.Kernel", kernel), ("HostBootstrap.Public", public)]
    , testCase "module lookup refuses a missing home" $
        withSystemTempDirectory "hostbootstrap-library-source-missing" $ \packageRoot -> do
            _ <- writeFixtureModule packageRoot "src" "HostBootstrap.Present"
            assertSourceDiscoveryFailure "library module source missing: HostBootstrap.Missing" $
                SourceGuard.libraryModulePath packageRoot "library\n  hs-source-dirs: src\n" "HostBootstrap.Missing"
    , testCase "module lookup and inventory refuse two physical homes for one identity" $
        withSystemTempDirectory "hostbootstrap-library-source-ambiguous" $ \packageRoot -> do
            let description = "library\n  hs-source-dirs: src\nlibrary private\n  hs-source-dirs: internal/authority\n"
            _ <- writeFixtureModule packageRoot "src" "HostBootstrap.Duplicate"
            _ <- writeFixtureModule packageRoot ("internal" </> "authority") "HostBootstrap.Duplicate"
            assertSourceDiscoveryFailure "library module source ambiguous: HostBootstrap.Duplicate" $
                SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Duplicate"
            assertSourceDiscoveryFailure "library module source ambiguous:" $
                SourceGuard.readLibrarySources packageRoot description
    , testCase "module lookup refuses a file declaring another module" $
        withSystemTempDirectory "hostbootstrap-library-source-declaration" $ \packageRoot -> do
            path <- writeFixtureModule packageRoot "src" "HostBootstrap.Expected"
            writeFile path "module HostBootstrap.Foreign where\n"
            assertSourceDiscoveryFailure "library source does not declare HostBootstrap.Expected:" $
                SourceGuard.libraryModulePath packageRoot "library\n  hs-source-dirs: src\n" "HostBootstrap.Expected"
    , testCase "implementation lookup refuses a registration backed only by another owner's root" $
        withSystemTempDirectory "hostbootstrap-library-wrong-owner" $ \packageRoot -> do
            let description = "library\n  hs-source-dirs: src\n  exposed-modules: HostBootstrap.Public\nlibrary unrelated\n  hs-source-dirs: internal/unrelated\n  exposed-modules: HostBootstrap.Public\n"
            _ <- writeFixtureModule packageRoot "src" "HostBootstrap.Other"
            path <- writeFixtureModule packageRoot ("internal" </> "unrelated") "HostBootstrap.Public"
            assertSourceDiscoveryFailure
                ("implementation module source is outside its owner's roots: HostBootstrap.Public (library): " <> path) $
                SourceGuard.mainImplementationSources packageRoot description
    , testCase "implementation lookup follows inherited roots and other modules" $
        withSystemTempDirectory "hostbootstrap-library-common-owner" $ \packageRoot -> do
            let description = "common shared\n  hs-source-dirs: internal/shared\n  other-modules: HostBootstrap.Hidden\nlibrary\n  import: shared\n"
            path <- writeFixtureModule packageRoot ("internal" </> "shared") "HostBootstrap.Hidden"
            sources <- SourceGuard.mainImplementationSources packageRoot description
            [(name, actual) | (name, actual, _) <- sources] @?= [("HostBootstrap.Hidden", path)]
    , testCase "implementation lookup includes only Main and the exact handoff owner" $
        withSystemTempDirectory "hostbootstrap-library-implementation-owners" $ \packageRoot -> do
            let description = "library\n  hs-source-dirs: src\n  exposed-modules: HostBootstrap.Public\nlibrary handoff-implementation-internal\n  visibility: private\n  hs-source-dirs: internal/handoff-implementation\n  other-modules: HostBootstrap.Private\nlibrary unrelated-data\n  visibility: private\n  hs-source-dirs: internal/data\n  exposed-modules: HostBootstrap.Data\n"
            public <- writeFixtureModule packageRoot "src" "HostBootstrap.Public"
            private <- writeFixtureModule packageRoot ("internal" </> "handoff-implementation") "HostBootstrap.Private"
            _ <- writeFixtureModule packageRoot ("internal" </> "data") "HostBootstrap.Data"
            sources <- SourceGuard.mainImplementationSources packageRoot description
            sort [(name, path) | (name, path, _) <- sources]
                @?= [("HostBootstrap.Private", private), ("HostBootstrap.Public", public)]
    , testCase "implementation lookup refuses one physical module registered to both owners" $
        withSystemTempDirectory "hostbootstrap-library-duplicate-owner" $ \packageRoot -> do
            let description = "library\n  hs-source-dirs: src\n  exposed-modules: HostBootstrap.Shared\nlibrary handoff-implementation-internal\n  visibility: private\n  hs-source-dirs: src\n  other-modules: HostBootstrap.Shared\n"
            _ <- writeFixtureModule packageRoot "src" "HostBootstrap.Shared"
            assertSourceDiscoveryFailure "implementation modules have multiple owners: [\"HostBootstrap.Shared\"]" $
                SourceGuard.mainImplementationSources packageRoot description
    ]
  where
    writeFixtureModule :: FilePath -> FilePath -> String -> IO FilePath
    writeFixtureModule packageRoot sourceDir name = do
        let path = packageRoot </> sourceDir </> foldr (</>) "" (splitName name) <> ".hs"
        createDirectoryIfMissing True (takeDirectory path)
        writeFile path ("module " <> name <> " where\n")
        pure path
    splitName name = case break (== '.') name of
        (segment, '.' : remaining) -> segment : splitName remaining
        (segment, []) -> [segment]
        _ -> []

assertSourceDiscoveryFailure :: String -> IO result -> IO ()
assertSourceDiscoveryFailure expected action = do
    observed <- try (action >> pure ())
    case observed of
        Left (failure :: SomeException) ->
            assertBool ("unexpected source discovery failure: " <> displayException failure)
                (expected `isInfixOf` displayException failure)
        Right () -> assertFailure ("source discovery unexpectedly accepted " <> expected)

-- The protected store ----------------------------------------------------------

storeCases :: [TestTree]
storeCases =
    [ testCase "existing-only protected entry refuses missing or replaced state without creating it" $
        withSystemTempDirectory "hostbootstrap-existing-store" $ \workspace -> do
            let root = workspace </> "store"
                absent = workspace </> "absent"
                identityPath = root </> "store.identity"
                lockPath = root </> "store.lock"
                oldLockPath = root </> "store.lock.previous"
            missingRoot <- openExistingProtectedStore absent
            case missingRoot of
                Left _ -> pure ()
                Right _ -> assertFailure "an absent store was opened"
            doesDirectoryExist absent >>= (@?= False)
            ordinary <- expectRight =<< openProtectedStore root
            existing <- expectRight =<< openExistingProtectedStore root
            protectedStoreIdentity existing @?= protectedStoreIdentity ordinary
            openedWhileHeld <- withProtectedEntry ordinary $ \_ -> do
                opened <- openExistingProtectedStore root
                pure (Right (case opened of Left _ -> False; Right _ -> True))
            openedWhileHeld @?= Right True
            self <- getExecutablePath
            held <- withProtectedEntry existing $ \_ -> Right <$> probeEntry self root
            held @?= Right Contended
            tryProtectedEntry existing (\_ -> pure (Right ())) >>= (@?= Right (Just ()))
            invoked <- newIORef False
            removeDirectory (root </> "records")
            missingRecords <- withProtectedEntry existing (\_ -> writeIORef invoked True >> pure (Right ()))
            case missingRecords of
                Left _ -> pure ()
                Right _ -> assertFailure "an absent records directory was accepted"
            doesDirectoryExist (root </> "records") >>= (@?= False)
            createDirectoryIfMissing False (root </> "records")
            originalIdentity <- ByteString.readFile identityPath
            replacement <- expectRight =<< openProtectedStore (workspace </> "replacement")
            copyFile (protectedStoreRoot replacement </> "store.identity") identityPath
            stale <- withProtectedEntry existing (\_ -> writeIORef invoked True >> pure (Right ()))
            case stale of
                Left _ -> pure ()
                Right _ -> assertFailure "a replaced store identity was accepted"
            staleTry <- tryProtectedEntry existing (\_ -> writeIORef invoked True >> pure (Right ()))
            case staleTry of
                Left _ -> pure ()
                Right _ -> assertFailure "a replaced store identity was accepted by the nonblocking entry"
            readIORef invoked >>= (@?= False)
            ByteString.writeFile identityPath originalIdentity
            renameFile lockPath oldLockPath
            writeFile lockPath ""
            replacedLock <- withProtectedEntry existing (\_ -> writeIORef invoked True >> pure (Right ()))
            case replacedLock of
                Left _ -> pure ()
                Right _ -> assertFailure "a replaced lock was accepted"
            replacedTry <- tryProtectedEntry existing (\_ -> writeIORef invoked True >> pure (Right ()))
            case replacedTry of
                Left _ -> pure ()
                Right _ -> assertFailure "a replaced lock was accepted by the nonblocking entry"
            readIORef invoked >>= (@?= False)
            removeFile lockPath
            missingLock <- withProtectedEntry existing (\_ -> writeIORef invoked True >> pure (Right ()))
            case missingLock of
                Left _ -> pure ()
                Right _ -> assertFailure "an absent lock was accepted"
            missingTry <- tryProtectedEntry existing (\_ -> writeIORef invoked True >> pure (Right ()))
            case missingTry of
                Left _ -> pure ()
                Right _ -> assertFailure "an absent lock was accepted by the nonblocking entry"
            readIORef invoked >>= (@?= False)
            doesFileExist lockPath >>= (@?= False)
            removeFile identityPath
            missingIdentity <- openExistingProtectedStore root
            case missingIdentity of
                Left _ -> pure ()
                Right _ -> assertFailure "an absent identity was accepted"
            doesFileExist identityPath >>= (@?= False)
            doesFileExist lockPath >>= (@?= False)
    , testCase "existing-only protected entry supports long absolute paths" $
        withSystemTempDirectory "hostbootstrap-existing-long" $ \workspace -> do
            let root = workspace </> replicate 210 'x'
            assertBool "the lock path does not cross the Windows path bound" (length (root </> "store.lock") > 260)
            _ <- expectRight =<< openProtectedStore root
            existing <- expectRight =<< openExistingProtectedStore root
            withProtectedEntry existing (\_ -> pure (Right ())) >>= (@?= Right ())
    , testCase "existing-only protected lock is not inherited by a launched child" $
        withSystemTempDirectory "hostbootstrap-existing-inheritance" $ \root -> do
            ordinary <- expectRight =<< openProtectedStore root
            existing <- expectRight =<< openExistingProtectedStore root
            self <- getExecutablePath
            launched <- withProtectedEntry existing $ \_ -> Right <$> spawnProcess self ["--hostbootstrap-liveness-inheritance-probe"]
            case launched of
                Left failure -> assertFailure (show failure)
                Right child -> do
                    reacquired <- tryProtectedEntry ordinary (\_ -> Right <$> getProcessExitCode child)
                        `finally` do
                            terminateProcess child
                            _ <- waitForProcess child
                            pure ()
                    reacquired @?= Right (Just Nothing)
    , testCase "run liveness is close-on-exec and cannot be retained by a provider child" $
        withSystemTempDirectory "hostbootstrap-liveness-inheritance" $ \root -> do
            store <- either (assertFailure . show) pure =<< openProtectedStore root
            self <- getExecutablePath
            launched <-
                withRunLiveness store "inheritance-probe" $
                    spawnProcess self ["--hostbootstrap-liveness-inheritance-probe"]
            case launched of
                Right (Just probe) -> do
                    reacquired <-
                        withRunLiveness store "inheritance-probe" (getProcessExitCode probe >>= (@?= Nothing))
                            `finally` do
                                terminateProcess probe
                                _ <- waitForProcess probe
                                pure ()
                    reacquired @?= Right (Just ())
                Left failure -> assertFailure ("the first liveness owner failed: " ++ show failure)
                Right Nothing -> assertFailure "the first liveness owner was unexpectedly refused"
    , testCase "a liveness holder refuses an independently opened in-process peer" $
        withSystemTempDirectory "hostbootstrap-liveness-handles" $ \root -> do
            store <- expectRight =<< openProtectedStore root
            peer <- expectRight =<< openProtectedStore (root </> ".")
            held <- withRunLiveness store "peer-probe" (withRunLiveness peer "peer-probe" (pure ()))
            held @?= Right (Just (Right Nothing))
    , testCase "a live liveness holder refuses an out-of-process peer" $
        withSystemTempDirectory "hostbootstrap-liveness-peer" $ \root -> do
            store <- expectRight =<< openProtectedStore root
            self <- getExecutablePath
            let probe = do
                    (status, output, diagnostic) <-
                        readProcessWithExitCode self ["--hostbootstrap-liveness-probe", root, "peer-probe"] ""
                    output @?= ""
                    diagnostic @?= ""
                    pure status
            held <- withRunLiveness store "peer-probe" probe
            held @?= Right (Just (ExitFailure 3))
            probe >>= (@?= ExitSuccess)
    , testCase "a liveness name that could escape the store is refused" $
        withSystemTempDirectory "hostbootstrap-liveness-invalid" $ \workspace -> do
            let root = workspace </> "store"
                names = ["../escape", "a/b", "a\\b", "C:x", Text.pack (workspace </> "outside"), ""]
                snapshot = (,) <$> (sort <$> listDirectory workspace) <*> (sort <$> listDirectory root)
            store <- expectRight =<< openProtectedStore root
            before <- snapshot
            forM_ names $ \name -> do
                invoked <- newIORef False
                outcome <- withRunLiveness store name (writeIORef invoked True)
                case outcome of
                    Left (ProtectedInvalid _) -> pure ()
                    other -> assertFailure ("expected an invalid liveness name " <> show name <> ", got " <> show other)
                readIORef invoked >>= (@?= False)
                snapshot >>= (@?= before)
                doesDirectoryExist (root </> "liveness") >>= (@?= False)
    , testCase "an interrupted liveness extent releases its lock" $
        withSystemTempDirectory "hostbootstrap-liveness-interrupted" $ \root -> do
            store <- expectRight =<< openProtectedStore root
            interrupted <- timeout 100000 (withRunLiveness store "interrupted" (threadDelay 10000000))
            interrupted @?= Nothing
            withRunLiveness store "interrupted" (pure ()) >>= (@?= Right (Just ()))
            forM_ [0 .. 199] $ \micros -> do
                _ <- timeout micros (withRunLiveness store "interrupted" (pure ()))
                withRunLiveness store "interrupted" (pure ()) >>= (@?= Right (Just ()))
    , testCase "liveness body exceptions propagate unchanged and release the lock" $
        withSystemTempDirectory "hostbootstrap-liveness-exception" $ \root -> do
            store <- expectRight =<< openProtectedStore root
            let failure = userError "the liveness body failed"
            outcome <- try (withRunLiveness store "body-failure" (throwIO failure)) :: IO (Either IOException (Either ProtectedError (Maybe ())))
            outcome @?= Left failure
            withRunLiveness store "body-failure" (pure ()) >>= (@?= Right (Just ()))
    , testCase "a record round-trips through one exclusive entry" $
        withStore $ \store -> do
            key <- expectKey "alpha"
            written <-
                withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session key ExpectAbsent "first"
            recordVersionWord <$> written @?= Right 1
            observed <-
                withProtectedEntry store $ \session ->
                    readProtectedRecord session key
            fmap (fmap protectedRecordBytes) observed @?= Right (Just "first")
            assertNoRecordTemporaries store
    , testCase "a write against a stale version is refused and changes nothing" $
        withStore $ \store -> do
            key <- expectKey "beta"
            first <-
                withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session key ExpectAbsent "one"
            stale <- either (assertFailure . show) pure first
            _ <-
                withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session key (ExpectVersion stale) "two"
            racing <-
                withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session key (ExpectVersion stale) "three"
            case racing of
                Right version ->
                    assertFailure ("expected a version mismatch, wrote " <> show version)
                Left failure -> case failure of
                    ProtectedVersionMismatch{} -> pure ()
                    other -> assertFailure ("expected a version mismatch, got " <> show other)
            observed <-
                withProtectedEntry store $ \session ->
                    readProtectedRecord session key
            fmap (fmap protectedRecordBytes) observed @?= Right (Just "two")
            assertNoRecordTemporaries store
    , testCase "a create-if-absent write refuses an already published record" $
        withStore $ \store -> do
            key <- expectKey "gamma"
            _ <-
                withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session key ExpectAbsent "one"
            again <-
                withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session key ExpectAbsent "two"
            assertBool "the second create is refused" (isLeft again)
            assertNoRecordTemporaries store
    , testCase "a losing create contender can reread exact bytes but cannot replace a collision" $
        withStore $ \store -> do
            key <- expectKey "prepared-lower-boundary"
            first <-
                withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session key ExpectAbsent "canonical-prepared-row"
            version <- either (assertFailure . show) pure first
            identical <-
                withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session key ExpectAbsent "canonical-prepared-row"
            assertBool "the identical create contender still loses the CAS" (isLeft identical)
            exact <-
                withProtectedEntry store $ \session ->
                    readProtectedRecord session key
            case exact of
                Right (Just record) -> do
                    protectedRecordVersion record @?= version
                    protectedRecordBytes record @?= "canonical-prepared-row"
                other -> assertFailure ("expected exact durable readback, got " <> show other)
            collision <-
                withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session key ExpectAbsent "conflicting-row"
            assertBool "the conflicting create contender is refused" (isLeft collision)
            unchanged <-
                withProtectedEntry store $ \session ->
                    readProtectedRecord session key
            fmap (fmap protectedRecordBytes) unchanged
                @?= Right (Just "canonical-prepared-row")
            assertNoRecordTemporaries store
    , testCase "a conditional delete removes only the observed version" $
        withStore $ \store -> do
            key <- expectKey "delta"
            first <-
                withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session key ExpectAbsent "one"
            stale <- either (assertFailure . show) pure first
            second <-
                withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session key (ExpectVersion stale) "two"
            current <- either (assertFailure . show) pure second
            refused <-
                withProtectedEntry store $ \session ->
                    compareAndDeleteProtectedRecord session key (ExpectVersion stale)
            refused @?= Left (ProtectedVersionMismatch (recordKeyText key) (Just stale) (Just current))
            observed <-
                withProtectedEntry store $ \session ->
                    readProtectedRecord session key
            fmap (fmap protectedRecordBytes) observed @?= Right (Just "two")
            removed <-
                withProtectedEntry store $ \session ->
                    compareAndDeleteProtectedRecord session key (ExpectVersion current)
            removed @?= Right ()
            absent <- withProtectedEntry store (\session -> readProtectedRecord session key)
            absent @?= Right Nothing
            missingVersion <-
                withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session key (ExpectVersion current) "must not be created"
            missingVersion @?= Left (ProtectedVersionMismatch (recordKeyText key) (Just current) Nothing)
            stillAbsent <- withProtectedEntry store (\session -> readProtectedRecord session key)
            stillAbsent @?= Right Nothing
            assertNoRecordTemporaries store
    , testCase "the store identity survives reopening and names one store" $
        withStore $ \store -> do
            let identityPath = protectedStoreRoot store </> "store.identity"
            original <- ByteString.readFile identityPath
            original
                @?= "hbps2 "
                    <> TextEncoding.encodeUtf8 (protectedStoreIdentityText (protectedStoreIdentity store))
                    <> "\n"
            reopened <- openProtectedStore (protectedStoreRoot store)
            case reopened of
                Left failure -> assertFailure (show failure)
                Right again ->
                    protectedStoreIdentity again @?= protectedStoreIdentity store
            ByteString.readFile identityPath >>= (@?= original)
    , testCase "an out-of-process holder is excluded while the entry is held" $
        withStore $ \store -> do
            self <- getExecutablePath
            contended <-
                withProtectedEntry store $ \_ ->
                    Right <$> probeEntry self (protectedStoreRoot store)
            contended @?= Right Contended
            free <- probeEntry self (protectedStoreRoot store)
            free @?= Acquired
    , testCase "a malformed record is reported, never silently ignored" $
        withStore $ \store -> do
            key <- expectKey "torn"
            _ <-
                withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session key ExpectAbsent "one"
            writeFile (protectedStoreRoot store </> "records" </> "torn.rec") "garbage"
            observed <-
                withProtectedEntry store $ \session ->
                    readProtectedRecord session key
            case observed of
                Left (ProtectedMalformedRecord _ _) -> pure ()
                other -> assertFailure ("expected a malformed-record error, got " <> show other)
    , testCase "a key that could escape the store is rejected" $ do
        assertBool "a traversal key is rejected" (isLeft (mkRecordKey "../escape"))
        assertBool "an empty key is rejected" (isLeft (mkRecordKey ""))
        assertBool "a dotfile key is rejected" (isLeft (mkRecordKey ".hidden"))
        forM_ ["a/b", "x/../../escape", "a\\b", "C:x"] $ \key ->
            case mkRecordKey key of
                Left (ProtectedInvalid reason) ->
                    assertBool ("key alphabet refusal is missing: " <> show reason) ("may contain only" `Text.isInfixOf` reason)
                other -> assertFailure ("expected an alphabet refusal for " <> show key <> ", got " <> show other)
    ]
        <> protectedRecordNameCases
        <> protectedMalformedHeaderCases
        <> protectedEntryThreadCases
        <> protectedSessionExtentCases
        <> protectedUnsupportedCases
        <> protectedIdentityCases
        <> protectedDurabilityCases

-- Root and command authority ------------------------------------------------------

data RootGateCheck
    = RootGateIdentity Bool
    | RootGateNestedContext
    | RootGateCursorFrame
    | RootGateCursorPhase
    | RootGateLeaseVersion
    | RootGateVerbDrift
    | RootGatePlanDrift
    | RootGateOnce
    | RootGateConcurrent

alignRootGateCursorFrame ::
    LifecycleCursor scope planId sourceFrame brokerGeneration verb phase ->
    LifecycleCursor scope planId targetFrame brokerGeneration verb phase
alignRootGateCursorFrame = unsafeCoerce

{- | One complete, genuine root-gate acquisition in its own isolated root: the
Production root authority, persisted verified and bound snapshots, digest
binding, bound run lease, plan, acquisition journal, Execute cursor and root
lifecycle context. Two of these run side by side so a case can coerce exactly
one term from the second into the first.
-}
withRootGateEvidence ::
    InstalledProjectIdentity projectId ->
    FilePath ->
    Text.Text ->
    ( forall brokerGeneration specDigest planDigest planId configId frame.
      ProtectedStore ->
      RootInvocationAuthority (Production projectId) brokerGeneration VerbUp ->
      VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
      TestLifecyclePlan.BoundPlanSnapshot (Production projectId) specDigest planDigest planId ->
      TestLifecyclePlan.PlanDigestBinding (Production projectId) specDigest planDigest planId ->
      BoundRunLease (Production projectId) specDigest planDigest brokerGeneration ->
      ProjectPlan (Production projectId) specDigest planId configId Fixture.ProjectConfig ->
      AcquisitionJournal (Production projectId) planId brokerGeneration ->
      LifecycleCursor (Production projectId) planId frame brokerGeneration VerbUp ExecutePhase ->
      LifecycleContext.ValidatedLifecycleContext (Production projectId) specDigest planId configId frame ->
      IO ()
    ) ->
    IO ()
withRootGateEvidence rootProject directory label use = do
    rooted <- withCanonicalProjectRoot (directory </> "fixture.dhall") directory $ \canonicalRoot -> do
        let rootPath = canonicalProjectRootPath canonicalRoot
            baseValue = Fixture.defaultProjectConfig (installedProjectName rootProject) (Text.pack rootPath) Context.HostOrchestrator
            rootContext = Fixture.context baseValue
            rootStep = contextInitStep (Text.unpack label) (StepFrame (Text.unpack (Context.currentFrame rootContext)) "Host orchestrator") (const (pure StepChanged))
        gateSteps <- expectRight (mkStepPlan [rootStep])
        store <- expectRight =<< openProtectedStore (rootPath </> ".hostbootstrap" </> "authority" </> Text.unpack (installedProjectName rootProject))
        opened <- withProductionRoot store rootProject ProjectUp $ \production -> do
            let rootAuthority = productionRootAuthority production
                unbound = productionRootUnboundLease production
            profileAction <- expectRight =<< withProductionLifecycleProfile
                (rootScopeAuthority rootAuthority)
                (productionActiveMode (productionRootModeLease production))
                unbound
                ( \profile -> withProductionProjectCodec @Fixture.ProjectConfig $ \codec -> do
                    validated <- withValidatedConfig codec baseValue $ \_ config -> do
                        drafts <- expectRight (planDraftsFromValidatedBuilder canonicalRoot config (\_ _ -> Right gateSteps))
                        planAction <- expectRight $ withProjectPlan profile canonicalRoot config drafts $ \plan -> do
                            persisted <- withPersistedPlanSnapshot rootAuthority unbound plan $ \verified bound binding lease _ -> do
                                contextual <- LifecycleContext.withValidatedLifecycleContext canonicalRoot store plan rootContext $ \lifecycleContext -> do
                                    frameAction <- expectRight $ withCurrentFrame plan rootContext $ \_ frame _ ->
                                        withAcquisitionJournal rootAuthority lease bound binding plan $ \journal -> do
                                            cursored <- withLifecycleCursor journal frame ProjectUp Prepare $ \prepareCursor -> do
                                                executed <- withExecuteLifecycleCursor prepareCursor $ \cursor ->
                                                    use store rootAuthority verified bound binding lease plan journal (alignRootGateCursorFrame cursor) lifecycleContext
                                                expectRight executed
                                            expectRight cursored
                                    expectRight =<< frameAction
                                expectRight contextual
                            expectRight persisted
                        planAction
                    expectRight validated
                )
            profileAction
            pure (Right ())
        expectRight opened
    expectRight rooted

-- | Which retained term the second acquisition supplies.
data ForeignEvidence
    = ForeignVerified
    | ForeignBound
    | ForeignBinding
    | ForeignLease
    | ForeignJournal
    deriving (Show)

{- | Feed the first acquisition's evidence with exactly one term coerced from a
second, genuine acquisition in another root, and require the exact
retained-evidence refusal with no write.
-}
rootGateForeignEvidenceCase :: ForeignEvidence -> Text.Text -> TestTree
rootGateForeignEvidenceCase supplied subject =
    testCase ("the root gate refuses a foreign " <> show supplied <> " as retained-evidence drift without writes") $
        Fixture.withFixtureInstalledProject $ \project ->
            withSystemTempDirectory "hostbootstrap-root-gate-a" $ \first ->
                withSystemTempDirectory "hostbootstrap-root-gate-b" $ \second ->
                    withRootGateEvidence project first "root identity" $ \store root verified bound binding lease plan journal cursor lifecycleContext ->
                        withRootGateEvidence project second "foreign root identity" $ \_ _ otherVerified otherBound otherBinding otherLease _ otherJournal _ _ -> do
                            before <- protectedStoreImage store
                            let pick ownTerm foreignTerm which = if which then unsafeCoerce foreignTerm else ownTerm
                                is term = case (supplied, term) of
                                    (ForeignVerified, ForeignVerified) -> True
                                    (ForeignBound, ForeignBound) -> True
                                    (ForeignBinding, ForeignBinding) -> True
                                    (ForeignLease, ForeignLease) -> True
                                    (ForeignJournal, ForeignJournal) -> True
                                    _ -> False
                            refused <-
                                ProjectAuthority.authorizeRootProject
                                    root
                                    ProjectUp
                                    (pick verified otherVerified (is ForeignVerified))
                                    (pick bound otherBound (is ForeignBound))
                                    (pick binding otherBinding (is ForeignBinding))
                                    (pick lease otherLease (is ForeignLease))
                                    plan
                                    (pick journal otherJournal (is ForeignJournal))
                                    cursor
                                    lifecycleContext
                                    project
                            (() <$ refused) @?= Left (AuthorityEvidenceMismatch subject)
                            protectedStoreImage store >>= (@?= before)
                            assertReservationCount store 0

rootGateIdentityCase :: Bool -> TestTree
rootGateIdentityCase foreignRoot = rootGateCheckCase label (RootGateIdentity foreignRoot)
  where
    label = if foreignRoot
        then "the root gate refuses a foreign root against the independently verified executable identity without writes"
        else "the root gate reserves with the matching independently verified executable identity"

rootGateCheckCase :: String -> RootGateCheck -> TestTree
rootGateCheckCase label check = testCase label $
    Fixture.withFixtureInstalledProject $ \verifiedProject -> do
        let exercise :: InstalledProjectIdentity projectId -> IO ()
            exercise rootProject = withSystemTempDirectory "hostbootstrap-root-identity" $ \directory -> do
                rooted <- withCanonicalProjectRoot (directory </> "fixture.dhall") directory $ \canonicalRoot -> do
                    let rootPath = canonicalProjectRootPath canonicalRoot
                        baseValue = Fixture.defaultProjectConfig (installedProjectName rootProject) (Text.pack rootPath) Context.HostOrchestrator
                        rootContext = Fixture.context baseValue
                        nestedContext = Context.deriveTestHarnessContext rootContext (Context.sourceRoot rootContext)
                        suppliedContext = case check of
                            RootGateNestedContext -> nestedContext
                            _ -> rootContext
                        supplied = baseValue{Fixture.context = suppliedContext}
                        rootStep = contextInitStep "root identity" (StepFrame (Text.unpack (Context.currentFrame rootContext)) "Host orchestrator") (const (pure StepChanged))
                        nestedSteps =
                            [ descendsVia localContext rootStep
                            , ensureStep "harness" "root gate child" (StepFrame (Text.unpack (Context.currentFrame nestedContext)) "Harness") (const (pure StepChanged))
                            ]
                        steps = case check of
                            RootGateNestedContext -> nestedSteps
                            RootGateCursorFrame -> nestedSteps
                            _ -> [rootStep]
                    gateSteps <- expectRight (mkStepPlan steps)
                    store <- expectRight =<< openProtectedStore (rootPath </> ".hostbootstrap" </> "authority" </> Text.unpack (installedProjectName rootProject))
                    opened <- withProductionRoot store rootProject ProjectUp $ \production -> do
                        let rootAuthority = productionRootAuthority production
                            unbound = productionRootUnboundLease production
                        profileAction <- expectRight =<< withProductionLifecycleProfile
                            (rootScopeAuthority rootAuthority)
                            (productionActiveMode (productionRootModeLease production))
                            unbound
                            ( \profile -> withProductionProjectCodec @Fixture.ProjectConfig $ \codec -> do
                                validated <- withValidatedConfig codec supplied $ \_ config -> do
                                    drafts <- expectRight (planDraftsFromValidatedBuilder canonicalRoot config (\_ _ -> Right gateSteps))
                                    planAction <- expectRight $ withProjectPlan profile canonicalRoot config drafts $ \plan -> do
                                        persisted <- withPersistedPlanSnapshot rootAuthority unbound plan $ \verified bound binding lease _ -> do
                                            contextual <- LifecycleContext.withValidatedLifecycleContext canonicalRoot store plan suppliedContext $ \lifecycleContext -> do
                                                frameAction <- expectRight $ withCurrentFrame plan suppliedContext $ \_ frame _ ->
                                                    withAcquisitionJournal rootAuthority lease bound binding plan $ \journal -> do
                                                        cursored <- withLifecycleCursor journal frame ProjectUp Prepare $ \prepareCursor -> do
                                                            executed <- withExecuteLifecycleCursor prepareCursor $ \cursor -> do
                                                                -- Both openers refer to the same real plan/frame. Only the
                                                                -- fresh phantom from the second public opener is aligned.
                                                                let authorize = ProjectAuthority.authorizeRootProject rootAuthority ProjectUp verified bound binding lease plan journal (alignRootGateCursorFrame cursor) lifecycleContext verifiedProject
                                                                    assertRefused expected action = do
                                                                        before <- protectedStoreImage store
                                                                        refused <- action
                                                                        (() <$ refused) @?= Left expected
                                                                        protectedStoreImage store >>= (@?= before)
                                                                        assertReservationCount store 0
                                                                case check of
                                                                    RootGateIdentity foreignRoot -> do
                                                                        before <- protectedStoreImage store
                                                                        admitted <- authorize
                                                                        if foreignRoot then do
                                                                            (() <$ admitted) @?= Left (AuthorityStoreNotOurs (installedProjectName verifiedProject) (installedProjectName rootProject))
                                                                            protectedStoreImage store >>= (@?= before)
                                                                        else do
                                                                            _ <- expectRight admitted
                                                                            after <- protectedStoreImage store
                                                                            length (reservationRows after) @?= length (reservationRows before) + 1
                                                                    RootGateNestedContext ->
                                                                        assertRefused
                                                                            ( AuthorityEvidenceMismatch
                                                                                ( Text.pack
                                                                                    ( LifecycleContext.lifecycleContextErrorMessage
                                                                                        (LifecycleContext.LifecycleContextRootFrameRequired (Context.currentFrame nestedContext))
                                                                                    )
                                                                                )
                                                                            )
                                                                            authorize
                                                                    RootGateCursorFrame -> do
                                                                        let childValue = baseValue{Fixture.context = nestedContext}
                                                                        alternate <- withValidatedConfig codec childValue $ \_ childConfig -> do
                                                                            childDrafts <- expectRight (planDraftsFromValidatedBuilder canonicalRoot childConfig (\_ _ -> Right gateSteps))
                                                                            childPlanAction <- expectRight $ withProjectPlan profile canonicalRoot childConfig childDrafts $ \childPlan -> do
                                                                                childFrameAction <- expectRight $ withCurrentFrame childPlan nestedContext $ \_ childFrame _ -> do
                                                                                    projectFrameId childFrame @?= Context.currentFrame nestedContext
                                                                                    assertBool "the admitted cursor frame actually differs" (projectFrameId childFrame /= lifecycleCursorFrame cursor)
                                                                                    -- This genuine second plan supplies only an adversarial
                                                                                    -- frame. Its indices are deliberately substituted into
                                                                                    -- the original journal, preserving that journal's origin.
                                                                                    childOpened <- withLifecycleCursor journal (unsafeCoerce childFrame) ProjectUp Prepare $ \childPrepare -> do
                                                                                        childExecuted <- withExecuteLifecycleCursor childPrepare $ \childCursor ->
                                                                                            assertRefused
                                                                                                (AuthorityEvidenceMismatch "cursor frame does not match")
                                                                                                (ProjectAuthority.authorizeRootProject rootAuthority ProjectUp verified bound binding lease plan journal (alignRootGateCursorFrame childCursor) lifecycleContext verifiedProject)
                                                                                        expectRight childExecuted
                                                                                    expectRight childOpened
                                                                                childFrameAction
                                                                            childPlanAction
                                                                        expectRight alternate
                                                                    RootGateCursorPhase -> do
                                                                        advanced <- withTeardownLifecycleCursor cursor $ \teardownCursor ->
                                                                            assertRefused
                                                                                ( AuthorityMalformedBinding
                                                                                    ( Text.pack
                                                                                        ( sessionErrorMessage
                                                                                            (SessionStaleCursorVersion (lifecycleCursorRecordVersion cursor) (lifecycleCursorRecordVersion teardownCursor))
                                                                                        )
                                                                                    )
                                                                                )
                                                                                authorize
                                                                        expectRight advanced
                                                                    RootGateLeaseVersion -> do
                                                                        encodedProject <- expectRight (mkRecordName (installedProjectName rootProject))
                                                                        encodedRun <- expectRight (mkRecordName (boundRunLeaseRunText lease))
                                                                        leaseKey <- expectKey ("lease." <> encodedProject <> recordTupleSeparator <> encodedRun)
                                                                        retained <- profileFixtureRecord store leaseKey
                                                                        liveVersion <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session leaseKey (ExpectVersion (protectedRecordVersion retained)) (protectedRecordBytes retained))
                                                                        assertRefused
                                                                            ( AuthorityMalformedBinding
                                                                                ( Text.pack
                                                                                    ( sessionErrorMessage
                                                                                        ( SessionAcquisitionBindingMismatch
                                                                                            "live lease record version"
                                                                                            (Text.pack (show (recordVersionWord (protectedRecordVersion retained))))
                                                                                            (Text.pack (show (recordVersionWord liveVersion)))
                                                                                        )
                                                                                    )
                                                                                )
                                                                            )
                                                                            authorize
                                                                    RootGateVerbDrift ->
                                                                        -- A Destroy verb presented against the Up root and cursor.
                                                                        assertRefused
                                                                            (AuthorityEvidenceMismatch "root project verb does not match")
                                                                            (ProjectAuthority.authorizeRootProject rootAuthority (unsafeCoerce ProjectDestroy) verified bound binding lease plan journal (alignRootGateCursorFrame cursor) lifecycleContext verifiedProject)
                                                                    RootGatePlanDrift -> do
                                                                        -- A genuine second plan over the same config, differing
                                                                        -- only in one step label, presented with the first
                                                                        -- plan's retained snapshot, lease, journal and cursor.
                                                                        driftSteps <- expectRight (mkStepPlan [contextInitStep "drifted root identity" (StepFrame (Text.unpack (Context.currentFrame rootContext)) "Host orchestrator") (const (pure StepChanged))])
                                                                        driftDrafts <- expectRight (planDraftsFromValidatedBuilder canonicalRoot config (\_ _ -> Right driftSteps))
                                                                        driftAction <- expectRight $ withProjectPlan profile canonicalRoot config driftDrafts $ \driftPlan ->
                                                                            assertRefused
                                                                                (AuthorityEvidenceMismatch "verified plan digest does not match")
                                                                                (ProjectAuthority.authorizeRootProject rootAuthority ProjectUp verified bound binding lease (unsafeCoerce driftPlan) journal (alignRootGateCursorFrame cursor) lifecycleContext verifiedProject)
                                                                        driftAction
                                                                    RootGateOnce -> do
                                                                        first <- expectRight =<< authorize
                                                                        let invocation = invocationIdText (commandAuthorityInvocation first)
                                                                        before <- protectedStoreImage store
                                                                        stableInvocation <- case reservationRows before of
                                                                            [(key, version, _)] -> do
                                                                                let stable = "command-" <> Text.drop (Text.length "invocation.") key
                                                                                invocation @?= stable <> "#" <> Text.pack (show version)
                                                                                version @?= 1
                                                                                pure stable
                                                                            other -> assertFailure ("expected one first public root-gate invocation, got " <> show other)
                                                                        second <- authorize
                                                                        (() <$ second) @?= Left (AuthorityInvocationConsumed stableInvocation)
                                                                        protectedStoreImage store >>= (@?= before)
                                                                        assertReservationCount store 1
                                                                    RootGateConcurrent ->
                                                                        assertConcurrentRootGate store (fmap (fmap (invocationIdText . commandAuthorityInvocation)) authorize)
                                                            expectRight executed
                                                        expectRight cursored
                                                expectRight =<< frameAction
                                            expectRight contextual
                                        expectRight persisted
                                    planAction
                                expectRight validated
                            )
                        profileAction
                        pure (Right ())
                    expectRight opened
                expectRight rooted
        case check of
            RootGateIdentity True -> do
                let otherName = if installedProjectName verifiedProject == "other-project" then "foreign-project" else "other-project"
                exerciseForeign <- expectRight (AuthorityFixture.withInstalledProjectKernel otherName exercise)
                exerciseForeign
            _ -> exercise verifiedProject

assertConcurrentRootGate :: ProtectedStore -> IO (Either AuthorityError Text) -> IO ()
assertConcurrentRootGate store authorize = mask $ \restore -> do
    ready <- newEmptyMVar
    start <- newEmptyMVar
    results <- replicateM 2 newEmptyMVar
    workers <- newIORef []
    before <- protectedStoreImage store
    length (reservationRows before) @?= 0
    let cleanup = readIORef workers >>= mapM_ killThread
        withoutReservations = filter (\(key, _, _) -> not ("invocation." `Text.isPrefixOf` key))
    (do
        forM_ results $ \result -> do
            worker <- forkFinally
                (restore (putMVar ready () >> takeMVar start >> authorize))
                (putMVar result)
            atomicModifyIORef' workers (\threads -> (worker : threads, ()))
        _ <- restore (awaitReservation "both public root-gate contenders" (replicateM 2 (takeMVar ready)))
        forM_ results (\_ -> putMVar start ())
        restore $ do
            outcomes <- awaitReservation "public root-gate outcomes" (traverse takeMVar results)
            completed <- traverse (either (assertFailure . displayException) pure) outcomes
            case [invocation | Right invocation <- completed] of
                [winner] -> do
                    after <- protectedStoreImage store
                    case reservationRows after of
                        [(key, version, _)] -> do
                            let stable = "command-" <> Text.drop (Text.length "invocation.") key
                            winner @?= stable <> "#" <> Text.pack (show version)
                            version @?= 1
                            case [failure | Left failure <- completed] of
                                [AuthorityInvocationConsumed invocation] -> invocation @?= stable
                                [AuthorityReservationConflict invocation] -> invocation @?= stable
                                other -> assertFailure ("unexpected concurrent root-gate refusal: " <> show other)
                        other -> assertFailure ("expected one public root-gate invocation, got " <> show other)
                    withoutReservations after @?= withoutReservations before
                winners -> assertFailure ("expected exactly one public root-gate winner, got " <> show winners)
      ) `finally` cleanup

exactProjectUpAuthorityCases :: [TestTree]
exactProjectUpAuthorityCases =
    [ rootGateIdentityCase False
    , rootGateIdentityCase True
    , rootGateCheckCase "the root gate refuses a genuinely nested lifecycle context without writes" RootGateNestedContext
    , rootGateCheckCase "the root gate refuses another cursor frame from the same acquisition without writes" RootGateCursorFrame
    , rootGateCheckCase "the root gate refuses an Execute cursor superseded by Teardown without writes" RootGateCursorPhase
    , rootGateCheckCase "the root gate refuses same-byte live lease version drift without writes" RootGateLeaseVersion
    , rootGateCheckCase "the root gate refuses another project verb as retained-evidence drift without writes" RootGateVerbDrift
    , rootGateCheckCase "the root gate refuses another plan's digest as retained-evidence drift without writes" RootGatePlanDrift
    , rootGateForeignEvidenceCase ForeignVerified "verified configuration digest does not match"
    , rootGateForeignEvidenceCase ForeignBound "bound canonical plan bytes do not match"
    , rootGateForeignEvidenceCase ForeignBinding "plan digest binding does not match"
    , rootGateForeignEvidenceCase ForeignLease "bound lease plan digest does not match"
    , rootGateForeignEvidenceCase ForeignJournal "acquisition journal snapshot digest does not match"
    , rootGateCheckCase "the root gate consumes one exact invocation only once" RootGateOnce
    , rootGateCheckCase "concurrent public root gates reserve exactly one invocation" RootGateConcurrent
    , testCase "the generic root gate consumes one exact root lifecycle context for every closed verb" $ do
        cwd <- getCurrentDirectory
        repoRoot <-
            findRepoRoot cwd
                >>= maybe (assertFailure "could not locate repository root") pure
        source <-
            TextIO.readFile
                ( repoRoot
                    </> "core"
                    </> "hostbootstrap-core"
                    </> "src"
                    </> "HostBootstrap"
                    </> "Authority"
                    </> "ProjectPlan.hs"
                )
        let normalized = Text.unwords (Text.words source)
            require fragment =
                assertBool
                    ("the generic root gate lost " ++ Text.unpack fragment)
                    (fragment `Text.isInfixOf` normalized)
        mapM_
            require
            [ "authorizeRootProject :: RootInvocationAuthority scope brokerGeneration verb -> ProjectVerb verb ->"
            , "LifecycleCursor scope planId frame brokerGeneration verb phase -> ValidatedLifecycleContext scope specDigest planId configId frame -> InstalledProjectIdentity projectId ->"
            , "reserveCurrentLifecycleCommandKernel project journal cursor"
            , "rootProject = installedProjectName project"
            , "rootProject /= rootAuthorityProjectName root"
            , "AuthorityStoreNotOurs rootProject (rootAuthorityProjectName root)"
            , "withValidatedRootLifecycleContext lifecycleContext"
            , "expectedVerb = projectVerbName verb"
            -- Whole comparison lines, observed operands included.
            , "requireText \"root project verb\" expectedVerb (projectVerbName (rootAuthorityVerb root))"
            , "requireText \"cursor project verb\" expectedVerb (projectVerbName (lifecycleCursorVerb cursor))"
            , "requireText \"journal project verb\" expectedVerb (acquisitionJournalRootVerb journal)"
            , "requireText \"verified plan digest\" canonicalPlanDigest (planSnapshotPlanDigest verified)"
            , "requireText \"cursor frame\" frameId (lifecycleCursorFrame cursor)"
            , "requireText \"validated context current frame\" frameId (Context.currentFrame context)"
            -- Retained-evidence refusals have their own constructor; a malformed
            -- durable binding record is a different failure.
            , "malformed subject = Left (AuthorityEvidenceMismatch subject)"
            , "(AuthorityEvidenceMismatch (Text.pack (lifecycleContextErrorMessage failure)))"
            , "requireText subject expected observed = requireCondition (subject <> \" does not match\") (expected == observed)"
            ]
        assertBool
            "the root gate reports retained-evidence drift as a malformed binding"
            (not ("AuthorityMalformedBinding" `Text.isInfixOf` source))
        assertBool
            "the former Up-only root gate must be absent"
            (not ("authorizeProjectUp" `Text.isInfixOf` source))
    , testCase "command reservation coordinates retain distinct private types" $
        SourceGuard.withPackageSourceIn [] $ \packageRoot _ -> do
            -- DEVELOPMENT_PLAN/rationale.md#command-reservations-retain-distinct-coordinate-types
            description <- SourceGuard.readPackageDescription
            sources <- SourceGuard.readLibrarySources packageRoot description
            let kernelModule = "HostBootstrap.Authority.Kernel"
                coordinates = ["CommandPlanDigest", "CommandFrameName", "CommandProjectName", "CommandStoreIdentity"]
                requiredSource name = maybe (assertFailure ("module source missing: " <> name)) pure $
                    lookup name [(moduleName, source) | (moduleName, _, source) <- sources]
            kernel <- requiredSource kernelModule
            kernelExports <- maybe (assertFailure "the authority kernel has no explicit exports") pure $
                SourceGuard.moduleExportTokens kernelModule kernel
            forM_ coordinates $ \name -> do
                SourceGuard.countHaskellTokenSequence ["newtype", name, "=", name, "Text"] kernel @?= 1
                assertBool ("the private kernel does not export " <> name <> "'s constructor") $
                    [name, "(", "..", ")"] `isInfixOf` kernelExports
            forM_
                [ "commandReservationKernel :: RootInvocationAuthority scope brokerGeneration verb -> CommandPlanDigest -> LifecyclePhase phase -> CommandFrameName -> CommandReservation scope planId frame brokerGeneration verb phase"
                , "commandAuthorityOriginMatchesKernel :: CommandAuthority scope planId frame brokerGeneration verb phase -> CommandProjectName -> CommandStoreIdentity -> Word64 -> Bool"
                , "reservationIdentity :: CommandProjectName -> CommandStoreIdentity -> CommandPlanDigest -> CommandFrameName -> BrokerEpoch brokerGeneration -> ProjectVerb verb -> LifecyclePhase phase -> ByteString"
                , "data CommandReservation scope planId frame brokerGeneration verb phase = CommandReservation CommandProjectName CommandStoreIdentity CommandPlanDigest CommandFrameName (BrokerEpoch brokerGeneration) (ProjectVerb verb) (LifecyclePhase phase) Bool"
                ] $ \declaration ->
                    SourceGuard.countHaskellTokenSequence (SourceGuard.haskellTokens declaration) kernel @?= 1
            facades <- either assertFailure pure (SourceGuard.effectiveMainExposedModules description)
            assertBool "the main library has no public facades" (not (null facades))
            forM_ facades $ \moduleName -> do
                source <- requiredSource moduleName
                exports <- maybe (assertFailure ("public facade has no explicit exports: " <> moduleName)) pure $
                    SourceGuard.moduleExportTokens moduleName source
                assertBool (moduleName <> " reexports the private coordinate kernel") $
                    not (SourceGuard.haskellTokens ("module " <> kernelModule) `isInfixOf` exports)
                forM_ coordinates $ \name ->
                    assertBool (moduleName <> " exposes " <> name) (name `notElem` exports)
    , testCase "reverse-root reservation replay is closed, root-only, and version-stable" $ do
        source <- SourceGuard.withPackageSourceIn [] $ \packageRoot _ -> do
            description <- readFile (packageRoot </> "hostbootstrap-core.cabal")
            SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Authority.Kernel" >>= TextIO.readFile
        let normalized = Text.unwords (Text.words source)
            require fragment =
                assertBool
                    ("the reverse-root reservation gate lost " ++ Text.unpack fragment)
                    (fragment `Text.isInfixOf` normalized)
            commandAuthoritySection =
                fst
                    ( Text.breakOn
                        "instance Show (CommandAuthority"
                        (snd (Text.breakOn "data CommandAuthority" normalized))
                    )
            reservationIdentitySection =
                fst
                    ( Text.breakOn
                        "brokerCounterKey ::"
                        (snd (Text.breakOn "reservationIdentity ::" normalized))
                    )
            replayPolicy =
                Text.unpack . fst . Text.breakOn "reservationIdentity ::" . snd $
                    Text.breakOn "reverseRootReplayEligible ::" source
        mapM_
            require
            [ "data CommandReservation scope planId frame brokerGeneration verb phase = CommandReservation CommandProjectName CommandStoreIdentity CommandPlanDigest CommandFrameName (BrokerEpoch brokerGeneration) (ProjectVerb verb) (LifecyclePhase phase) Bool"
            , "phase (reverseRootReplayEligible (rootAuthorityVerb root) phase)"
            , "Right (Just record) | protectedRecordBytes record == identity , replayEligible -> deliver (protectedRecordVersion record)"
            , "| protectedRecordBytes record == identity -> pure (Left (AuthorityInvocationConsumed invocation))"
            , "Right version -> do readback <- readProtectedRecord session recordKey"
            , "protectedRecordVersion record == version , protectedRecordBytes record == identity -> deliver (protectedRecordVersion record)"
            , "Right _ -> pure (Left (AuthorityReservationConflict invocation))"
            , "invocation = \"command-\" <> sha256Hex identity"
            , "Text.pack (show (recordVersionWord version))"
            , "invocationKey identity"
            ]
        SourceGuard.haskellTokens replayPolicy @?= SourceGuard.haskellTokens
            (unlines
                [ "reverseRootReplayEligible :: ProjectVerb verb -> LifecyclePhase phase -> Bool"
                , "reverseRootReplayEligible ProjectUp Prepare = False"
                , "reverseRootReplayEligible ProjectUp Execute = False"
                , "reverseRootReplayEligible ProjectUp Teardown = False"
                , "reverseRootReplayEligible ProjectDown Prepare = False"
                , "reverseRootReplayEligible ProjectDown Execute = False"
                , "reverseRootReplayEligible ProjectDown Teardown = True"
                , "reverseRootReplayEligible ProjectDestroy Prepare = False"
                , "reverseRootReplayEligible ProjectDestroy Execute = False"
                , "reverseRootReplayEligible ProjectDestroy Teardown = True"
                ])
        assertBool
            "replay policy leaked into CommandAuthority rather than its private reservation"
            (not ("Bool" `Text.isInfixOf` commandAuthoritySection))
        Text.count "field (" reservationIdentitySection @?= 7
        mapM_
            ( \fragment ->
                assertBool
                    ("canonical reservation identity gained " ++ Text.unpack fragment)
                    (not (fragment `Text.isInfixOf` reservationIdentitySection))
            )
            ["replayEligible", "decode", "caller", "wire"]
    ]

foreignOsPrincipalCase :: Bool -> TestTree
foreignOsPrincipalCase existing =
    testCase label $
        withStore $ \storeA ->
            withStore $ \storeB -> do
                assertBool "the fixture stores share an identity" (protectedStoreIdentity storeA /= protectedStoreIdentity storeB)
                principalA <- expectRight =<< withAuthorityEntry storeA verifyOsPrincipal
                admitted <- Fixture.withFixtureInstalledProject $ \project ->
                    withProductionRoot storeB project ProjectUp $ \productionRoot -> do
                        principalB <- expectRight =<< withAuthorityEntry storeB verifyOsPrincipal
                        callbacks <- newIORef (0 :: Int)
                        let epoch = rootAuthorityEpoch (productionRootAuthority productionRoot)
                            use _ = do
                                atomicModifyIORef' callbacks (\count -> (count + 1, ()))
                                pure (Right ())
                            enter principal =
                                withAuthorityEntry storeB $ \session ->
                                    if existing
                                        then
                                            AuthorityFixture.withExistingVerifiedRootInvocationKernel
                                                AuthorityFixture.ProductionRootScope
                                                session
                                                project
                                                principal
                                                epoch
                                                ProjectUp
                                                use
                                        else
                                            AuthorityFixture.withVerifiedRootInvocationKernel
                                                AuthorityFixture.ProductionRootScope
                                                session
                                                project
                                                principal
                                                epoch
                                                ProjectUp
                                                use
                        before <- protectedStoreImage storeB
                        matching <- enter principalB
                        matching @?= Right ()
                        readIORef callbacks >>= (@?= 1)
                        protectedStoreImage storeB >>= (@?= before)
                        writeIORef callbacks 0
                        refused <- enter principalA
                        refused
                            @?= Left
                                (AuthorityOperatorRefused "the operator authorization was issued for a different protected store")
                        readIORef callbacks >>= (@?= 0)
                        protectedStoreImage storeB >>= (@?= before)
                        pure (Right ())
                admitted @?= Right ()
  where
    label
        | existing = "existing root admission refuses an OS principal issued by another store"
        | otherwise = "fresh root admission refuses an OS principal issued by another store"

foreignStoreEpochCase :: Bool -> TestTree
foreignStoreEpochCase existing =
    testCase label $
        withStore $ \storeA ->
            withStore $ \storeB -> do
                assertBool "the fixture stores share an identity" (protectedStoreIdentity storeA /= protectedStoreIdentity storeB)
                admitted <- Fixture.withFixtureInstalledProject $ \project ->
                    withProductionRoot storeA project ProjectUp $ \rootA ->
                        withProductionRoot storeB project ProjectUp $ \rootB -> do
                            assertForeignEpochRefused
                                existing
                                storeB
                                project
                                (rootAuthorityEpoch (productionRootAuthority rootB))
                                (rootAuthorityEpoch (productionRootAuthority rootA))
                            pure (Right ())
                admitted @?= Right ()
  where
    label
        | existing = "existing root admission refuses an epoch allocated in another store"
        | otherwise = "fresh root admission refuses an epoch allocated in another store"

foreignProjectEpochCase :: Bool -> TestTree
foreignProjectEpochCase existing =
    testCase label $
        withStore $ \storeB -> do
            admitted <- Fixture.withFixtureInstalledProject $ \project -> do
                let otherName = if installedProjectName project == "other-project" then "foreign-project" else "other-project"
                exercise <- expectRight $
                    AuthorityFixture.withInstalledProjectKernel otherName $ \otherProject ->
                        withFreshFixtureEpoch storeB otherProject $ \foreignEpoch ->
                            withProductionRoot storeB project ProjectUp $ \rootB -> do
                                assertForeignEpochRefused
                                    existing
                                    storeB
                                    project
                                    (rootAuthorityEpoch (productionRootAuthority rootB))
                                    foreignEpoch
                                pure (Right ())
                exercise
            admitted @?= Right ()
  where
    label
        | existing = "existing root admission refuses an epoch allocated for another project in the same store"
        | otherwise = "fresh root admission refuses an epoch allocated for another project in the same store"

-- | Release the allocation entry before the fixture callback re-enters its store.
withFreshFixtureEpoch ::
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    (forall brokerGeneration. BrokerEpoch brokerGeneration -> IO result) ->
    IO result
withFreshFixtureEpoch store project use = do
    action <- expectRight =<<
        withAuthorityEntry store (\session ->
            AuthorityFixture.withFreshBrokerEpochKernel session project $ \epoch ->
                pure (Right (use epoch)))
    action

assertForeignEpochRefused ::
    Bool ->
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    BrokerEpoch matchingGeneration ->
    BrokerEpoch foreignGeneration ->
    IO ()
assertForeignEpochRefused existing store project matchingEpoch foreignEpoch = do
    brokerEpochWord foreignEpoch @?= brokerEpochWord matchingEpoch
    principal <- expectRight =<< withAuthorityEntry store verifyOsPrincipal
    callbacks <- newIORef (0 :: Int)
    let use _ = do
            atomicModifyIORef' callbacks (\count -> (count + 1, ()))
            pure (Right ())
        enter :: BrokerEpoch brokerGeneration -> IO (Either AuthorityError ())
        enter epoch =
            withAuthorityEntry store $ \session ->
                if existing
                    then
                        AuthorityFixture.withExistingVerifiedRootInvocationKernel
                            AuthorityFixture.ProductionRootScope
                            session
                            project
                            principal
                            epoch
                            ProjectUp
                            use
                    else
                        AuthorityFixture.withVerifiedRootInvocationKernel
                            AuthorityFixture.ProductionRootScope
                            session
                            project
                            principal
                            epoch
                            ProjectUp
                            use
    before <- protectedStoreImage store
    matching <- enter matchingEpoch
    matching @?= Right ()
    readIORef callbacks >>= (@?= 1)
    protectedStoreImage store >>= (@?= before)
    writeIORef callbacks 0
    refused <- enter foreignEpoch
    refused
        @?= Left
            ( AuthorityEpochOriginMismatch
                (installedProjectName project)
                (protectedStoreIdentityText (protectedStoreIdentity store))
            )
    readIORef callbacks >>= (@?= 0)
    protectedStoreImage store >>= (@?= before)

allocatedBrokerEpochCases :: [TestTree]
allocatedBrokerEpochCases =
    [ testCase "the current allocated broker validates without writing" $
        withStore $ \store -> Fixture.withFixtureInstalledProject $ \project ->
            withFreshFixtureEpoch store project $ \epoch -> do
                brokerEpochWord epoch @?= 1
                before <- protectedStoreImage store
                [(version, bytes) | (key, version, bytes) <- before, "broker." `Text.isPrefixOf` key] @?= [(1, "1")]
                withAuthorityEntry store (\session -> validateAllocatedBrokerEpochKernel session epoch) >>= (@?= Right ())
                protectedStoreImage store >>= (@?= before)
    , testCase "a real allocation rotation refuses the retained broker without writing" $
        withStore $ \store -> Fixture.withFixtureInstalledProject $ \project ->
            withFreshFixtureEpoch store project $ \held ->
                withFreshFixtureEpoch store project $ \current -> do
                    brokerEpochWord held @?= 1
                    brokerEpochWord current @?= 2
                    before <- protectedStoreImage store
                    [(version, bytes) | (key, version, bytes) <- before, "broker." `Text.isPrefixOf` key] @?= [(2, "2")]
                    withAuthorityEntry store (\session -> validateAllocatedBrokerEpochKernel session current) >>= (@?= Right ())
                    protectedStoreImage store >>= (@?= before)
                    refused <- withAuthorityEntry store (\session -> validateAllocatedBrokerEpochKernel session held)
                    refused @?= Left (AuthorityInvalidIdentity "the recorded broker generation does not match the allocated counter")
                    protectedStoreImage store >>= (@?= before)
    , testCase "a missing broker allocation refuses without recreating its counter" $
        withStore $ \store -> Fixture.withFixtureInstalledProject $ \project ->
            withFreshFixtureEpoch store project $ \held -> do
                allocated <- protectedStoreImage store
                keyText <- case [key | (key, _, _) <- allocated, "broker." `Text.isPrefixOf` key] of
                    [key] -> pure key
                    other -> assertFailure ("expected one allocated broker row, got " <> show other)
                key <- expectKey keyText
                observed <- expectRight =<< withProtectedEntry store (\session -> readProtectedRecord session key)
                original <- maybe (assertFailure "the allocated broker row disappeared") pure observed
                protectedRecordBytes original @?= "1"
                _ <- expectRight =<< withProtectedEntry store (\session -> compareAndDeleteProtectedRecord session key (ExpectVersion (protectedRecordVersion original)))
                withProtectedEntry store (\session -> readProtectedRecord session key) >>= (@?= Right Nothing)
                before <- protectedStoreImage store
                refused <- withAuthorityEntry store (\session -> validateAllocatedBrokerEpochKernel session held)
                refused @?= Left (AuthorityInvalidIdentity "the recorded broker generation has no allocation counter")
                protectedStoreImage store >>= (@?= before)
    , testCase "a corrupt broker allocation refuses without repairing its counter" $
        withStore $ \store -> Fixture.withFixtureInstalledProject $ \project ->
            withFreshFixtureEpoch store project $ \held -> do
                allocated <- protectedStoreImage store
                keyText <- case [key | (key, _, _) <- allocated, "broker." `Text.isPrefixOf` key] of
                    [key] -> pure key
                    other -> assertFailure ("expected one allocated broker row, got " <> show other)
                key <- expectKey keyText
                observed <- expectRight =<< withProtectedEntry store (\session -> readProtectedRecord session key)
                original <- maybe (assertFailure "the allocated broker row disappeared") pure observed
                protectedRecordBytes original @?= "1"
                changed <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion original)) "not-a-counter")
                assertBool "the counter corruption did not advance its physical version" (changed > protectedRecordVersion original)
                before <- protectedStoreImage store
                [(version, bytes) | (row, version, bytes) <- before, row == keyText] @?= [(recordVersionWord changed, "not-a-counter")]
                refused <- withAuthorityEntry store (\session -> validateAllocatedBrokerEpochKernel session held)
                refused @?= Left (AuthorityInvalidIdentity "the broker generation counter is malformed")
                protectedStoreImage store >>= (@?= before)
    , testCase "a foreign store refuses an epoch even when its live allocation matches" $
        withStore $ \firstStore -> withStore $ \secondStore -> Fixture.withFixtureInstalledProject $ \project ->
            withFreshFixtureEpoch firstStore project $ \firstEpoch ->
                withFreshFixtureEpoch secondStore project $ \secondEpoch -> do
                    brokerEpochWord firstEpoch @?= 1
                    brokerEpochWord secondEpoch @?= 1
                    let firstIdentity = protectedStoreIdentityText (protectedStoreIdentity firstStore)
                        secondIdentity = protectedStoreIdentityText (protectedStoreIdentity secondStore)
                        counterRows = filter (\(key, _, _) -> "broker." `Text.isPrefixOf` key)
                    assertBool "the broker fixture stores share an identity" (firstIdentity /= secondIdentity)
                    firstBefore <- protectedStoreImage firstStore
                    secondBefore <- protectedStoreImage secondStore
                    counterRows firstBefore @?= counterRows secondBefore
                    length (counterRows firstBefore) @?= 1
                    withAuthorityEntry firstStore (\session -> validateAllocatedBrokerEpochKernel session firstEpoch) >>= (@?= Right ())
                    withAuthorityEntry secondStore (\session -> validateAllocatedBrokerEpochKernel session secondEpoch) >>= (@?= Right ())
                    refused <- withAuthorityEntry secondStore (\session -> validateAllocatedBrokerEpochKernel session firstEpoch)
                    refused @?= Left (AuthorityWrongStore firstIdentity secondIdentity)
                    protectedStoreImage firstStore >>= (@?= firstBefore)
                    protectedStoreImage secondStore >>= (@?= secondBefore)
    , testCase "live broker validation has one private read-only owner" $
        SourceGuard.withPackageSourceIn [] $ \packageRoot _ -> do
            -- DEVELOPMENT_PLAN/rationale.md#broker-allocation-remains-owned-by-its-kernel
            description <- SourceGuard.readPackageDescription
            sources <- SourceGuard.readLibrarySources packageRoot description
            let validator = "validateAllocatedBrokerEpochKernel"
                kernelModule = "HostBootstrap.Authority.Kernel"
                requiredSource name = maybe (assertFailure ("module source missing: " <> name)) pure $
                    lookup name [(moduleName, source) | (moduleName, _, source) <- sources]
            kernel <- requiredSource kernelModule
            SourceGuard.countHaskellTokenSequence
                (SourceGuard.haskellTokens "validateAllocatedBrokerEpochKernel :: ProtectedSession session -> BrokerEpoch brokerGeneration -> IO (Either AuthorityError ())")
                kernel @?= 1
            owners <- mapM
                ( \(name, _, source) ->
                    if SourceGuard.countHaskellIdentifier validator source == 0
                        then pure []
                        else do
                            definitions <- either assertFailure pure (SourceGuard.haskellDefinitionNames source)
                            pure [name | validator `elem` definitions]
                ) sources
            concat owners @?= [kernelModule]
            kernelExports <- maybe (assertFailure "the authority kernel has no explicit exports") pure $
                SourceGuard.moduleExportTokens kernelModule kernel
            filter (== validator) kernelExports @?= [validator]
            forM_ ["readBrokerCounterRecord", "checkRecordedBrokerEpoch", "brokerCounterKey", "decodeCounter"] $ \name ->
                assertBool ("the private counter protocol exports " <> name) (name `notElem` kernelExports)
            forM_ ["HostBootstrap.Authority", "HostBootstrap.Authority.Testing"] $ \moduleName -> do
                source <- requiredSource moduleName
                exports <- maybe (assertFailure (moduleName <> " has no explicit exports")) pure $
                    SourceGuard.moduleExportTokens moduleName source
                assertBool (moduleName <> " exposes the private validator") (validator `notElem` exports)
                assertBool (moduleName <> " reexports the private kernel") $
                    not (SourceGuard.haskellTokens ("module " <> kernelModule) `isInfixOf` exports)
            forM_
                [ ("withFreshBrokerEpochKernel", "readBrokerCounterRecord")
                , ("withFreshBrokerEpochKernel", "nextCounter")
                , ("withReifiedAllocatedBrokerEpochKernel", "checkRecordedBrokerEpoch")
                , (validator, "checkRecordedBrokerEpoch")
                , ("checkRecordedBrokerEpoch", "readBrokerCounterRecord")
                , ("checkRecordedBrokerEpoch", "decodeCounter")
                , ("readBrokerCounterRecord", "brokerCounterKey")
                , ("readBrokerCounterRecord", "readProtectedRecord")
                , ("nextCounter", "decodeCounter")
                ] $ \(caller, shared) -> do
                    body <- concat <$> either assertFailure pure (SourceGuard.haskellDefinitionClauseTokens caller kernel)
                    length (filter (== shared) body) @?= 1
            readOnlyBodies <- mapM
                (\name -> concat <$> either assertFailure pure (SourceGuard.haskellDefinitionClauseTokens name kernel))
                [validator, "checkRecordedBrokerEpoch", "readBrokerCounterRecord", "brokerCounterKey", "decodeCounter"]
            forM_
                [ "compareAndSwapProtectedRecord", "compareAndDeleteProtectedRecord"
                , "withFreshBrokerEpochKernel", "withReifiedAllocatedBrokerEpochKernel"
                , "withVerifiedRootInvocationKernel", "withExistingVerifiedRootInvocationKernel"
                ] $ \producer ->
                    assertBool ("live broker validation invokes " <> producer) (producer `notElem` concat readOnlyBodies)
    ]

type ReservationEvidence = (Text, RecordKey, ByteString.ByteString)

-- | Allocate and bind once, then return only the word that a new session must
-- reify. No protected session or competing allocation crosses this boundary.
initializeReservationStore :: ProtectedStore -> IO Word64
initializeReservationStore store =
    Fixture.withFixtureInstalledProject $ \project ->
        expectRight =<< withAuthorityEntry store (\session -> do
            principal <- expectRight =<< verifyOsPrincipal session
            AuthorityFixture.withFreshBrokerEpochKernel session project $ \epoch ->
                AuthorityFixture.withVerifiedRootInvocationKernel
                    AuthorityFixture.ProductionRootScope session project principal epoch ProjectUp
                    (\_ -> pure (Right (brokerEpochWord epoch))))

withRecordedReservationRoot ::
    ProtectedStore -> Word64 -> ProjectVerb verb ->
    ( forall session projectId brokerGeneration.
      ProtectedSession session -> InstalledProjectIdentity projectId -> BrokerEpoch brokerGeneration ->
      RootInvocationAuthority (Production projectId) brokerGeneration verb -> IO (Either AuthorityError result)
    ) ->
    IO (Either AuthorityError result)
withRecordedReservationRoot store recorded verb use =
    Fixture.withFixtureInstalledProject $ \project ->
        withAuthorityEntry store $ \session -> do
            principal <- verifyOsPrincipal session
            case principal of
                Left failure -> pure (Left failure)
                Right verified ->
                    AuthorityFixture.withReifiedAllocatedBrokerEpochKernel session project recorded $ \epoch ->
                        AuthorityFixture.withExistingVerifiedRootInvocationKernel
                            AuthorityFixture.ProductionRootScope session project verified epoch verb
                            (use session project epoch)

rebuildAndReserveCommand ::
    ProtectedStore -> Word64 -> ProjectVerb verb -> LifecyclePhase phase -> Text -> Text ->
    IO (Either AuthorityError ReservationEvidence)
rebuildAndReserveCommand = rebuildAndReserveCommandWith (pure ())

rebuildAndReserveCommandWith ::
    IO () -> ProtectedStore -> Word64 -> ProjectVerb verb -> LifecyclePhase phase -> Text -> Text ->
    IO (Either AuthorityError ReservationEvidence)
rebuildAndReserveCommandWith delivered store recorded verb phase planDigest frameKey =
    withRecordedReservationRoot store recorded verb $ \session project epoch root -> do
        let identity = AuthorityFixture.reservationIdentity
                (CommandProjectName (installedProjectName project)) (CommandStoreIdentity (protectedStoreIdentityText (protectedStoreIdentity store)))
                (CommandPlanDigest planDigest) (CommandFrameName frameKey) epoch verb phase
        case AuthorityFixture.invocationKey identity of
            Left failure -> pure (Left failure)
            Right key ->
                AuthorityFixture.reserveCommandInvocationKernel session project
                    (AuthorityFixture.commandReservationKernel root (CommandPlanDigest planDigest) phase (CommandFrameName frameKey))
                    (\authority -> delivered >> pure (Right (invocationIdText (commandAuthorityInvocation authority), key, identity)))

reservationInvocationBase :: ReservationEvidence -> Text
reservationInvocationBase (_, key, _) = "command-" <> Text.drop (Text.length "invocation.") (recordKeyText key)

reservationRows :: [(Text, Word64, ByteString.ByteString)] -> [(Text, Word64, ByteString.ByteString)]
reservationRows = filter (Text.isPrefixOf "invocation." . (\(key, _, _) -> key))

assertReservationCount :: ProtectedStore -> Int -> IO ()
assertReservationCount store count = length . reservationRows <$> protectedStoreImage store >>= (@?= count)

commandReservationCases :: [TestTree]
commandReservationCases =
    [ testCase "two ready threads reserve one identical invocation exactly once" reservationThreadRaceCase
    , testCase "a ready process and thread reserve one identical invocation exactly once" reservationProcessRaceCase
    , reservationDistinctMemberCase "plan digest" $ \store epoch -> rebuildAndReserveCommand store epoch ProjectUp Execute "plan-d2" "frame-f"
    , reservationDistinctMemberCase "frame" $ \store epoch -> rebuildAndReserveCommand store epoch ProjectUp Execute "plan-d" "frame-f2"
    , reservationDistinctMemberCase "phase" $ \store epoch -> rebuildAndReserveCommand store epoch ProjectUp Prepare "plan-d" "frame-f"
    , reservationDistinctMemberCase "verb" $ \store epoch -> rebuildAndReserveCommand store epoch ProjectDown Execute "plan-d" "frame-f"
    , reservationDistinctMemberCase "epoch" $ \store _ -> do
        next <- initializeReservationStore store
        rebuildAndReserveCommand store next ProjectUp Execute "plan-d" "frame-f"
    , testCase "another store changes the reservation identity at the same allocated epoch" $
        withStore $ \firstStore -> withStore $ \secondStore -> do
            firstEpoch <- initializeReservationStore firstStore
            secondEpoch <- initializeReservationStore secondStore
            secondEpoch @?= firstEpoch
            first <- expectRight =<< rebuildAndReserveCommand firstStore firstEpoch ProjectUp Execute "plan-d" "frame-f"
            second <- expectRight =<< rebuildAndReserveCommand secondStore secondEpoch ProjectUp Execute "plan-d" "frame-f"
            assertDistinctReservation first second
            assertReservationCount firstStore 1
            assertReservationCount secondStore 1
    , testCase "the project member changes canonical reservation bytes and key independently" $
        withStore $ \store -> do
            recorded <- initializeReservationStore store
            recorded @?= 1
            checked <- withRecordedReservationRoot store recorded ProjectUp $ \_session project epoch _root -> do
                let projectName = installedProjectName project
                    otherProject = if projectName == "other-project" then "foreign-project" else "other-project"
                    identity name = AuthorityFixture.reservationIdentity (CommandProjectName name)
                        (CommandStoreIdentity (protectedStoreIdentityText (protectedStoreIdentity store))) (CommandPlanDigest "plan-d") (CommandFrameName "frame-f") epoch ProjectUp Execute
                    first = identity projectName
                    second = identity otherProject
                assertBool "different projects shared canonical bytes" (first /= second)
                firstKey <- expectRight (AuthorityFixture.invocationKey first)
                secondKey <- expectRight (AuthorityFixture.invocationKey second)
                assertBool "different projects shared an invocation key" (firstKey /= secondKey)
                let golden = AuthorityFixture.reservationIdentity (CommandProjectName "project-a") (CommandStoreIdentity "store-a") (CommandPlanDigest "plan-d") (CommandFrameName "frame-f") epoch ProjectUp Execute
                golden @?= "9:project-a7:store-a6:plan-d7:frame-f1:12:up7:execute"
                goldenKey <- expectRight (AuthorityFixture.invocationKey golden)
                recordKeyText goldenKey @?= "invocation.34e252c355cbd9eee9ac0cc9410de50f4311857b17ae4ffe1e24ac01eb62c050"
                pure (Right ())
            checked @?= Right ()
            assertReservationCount store 0
    , testCase "a foreign installed project refuses before reservation or callback" reservationProjectMismatchCase
    , testCase "a reservation refuses a different session store before callback" reservationWrongStoreCase
    , reservationConflictCase "up Execute" ProjectUp Execute
    , reservationConflictCase "down Teardown" ProjectDown Teardown
    , reservationConflictCase "destroy Teardown" ProjectDestroy Teardown
    , reservationReplayCase "up Execute is consumed" ProjectUp Execute False
    , reservationReplayCase "down Teardown replays its exact version" ProjectDown Teardown True
    , reservationReplayCase "destroy Teardown replays its exact version" ProjectDestroy Teardown True
    ]

reservationDistinctMemberCase :: String -> (ProtectedStore -> Word64 -> IO (Either AuthorityError ReservationEvidence)) -> TestTree
reservationDistinctMemberCase member changed = testCase ("changing only " <> member <> " names a second invocation") $
    withStore $ \store -> do
        recorded <- initializeReservationStore store
        first <- expectRight =<< rebuildAndReserveCommand store recorded ProjectUp Execute "plan-d" "frame-f"
        second <- expectRight =<< changed store recorded
        assertDistinctReservation first second
        assertReservationCount store 2

assertDistinctReservation :: ReservationEvidence -> ReservationEvidence -> IO ()
assertDistinctReservation (firstInvocation, firstKey, firstBytes) (secondInvocation, secondKey, secondBytes) = do
    assertBool "the changed member shared an invocation" (firstInvocation /= secondInvocation)
    assertBool "the changed member shared a record key" (firstKey /= secondKey)
    assertBool "the changed member shared canonical bytes" (firstBytes /= secondBytes)

reservationProjectMismatchCase :: IO ()
reservationProjectMismatchCase = withStore $ \store -> do
    recorded <- initializeReservationStore store
    projectName <- Fixture.fixtureExecutableName
    let otherName = if projectName == "other-project" then "foreign-project" else "other-project"
    before <- protectedStoreImage store
    callbacks <- newIORef (0 :: Int)
    refused <- withRecordedReservationRoot store recorded ProjectUp $ \session project _epoch root -> do
        reserve <- expectRight $ AuthorityFixture.withInstalledProjectKernel otherName $ \otherProject ->
            AuthorityFixture.reserveCommandInvocationKernel session otherProject
                (AuthorityFixture.commandReservationKernel root (CommandPlanDigest "plan-d") Execute (CommandFrameName "frame-f"))
                (\_ -> atomicModifyIORef' callbacks (\count -> (count + 1, ())) >> pure (Right ()))
        outcome <- reserve
        outcome @?= Left (AuthorityStoreNotOurs otherName (installedProjectName project))
        pure outcome
    refused @?= Left (AuthorityStoreNotOurs otherName projectName)
    readIORef callbacks >>= (@?= 0)
    protectedStoreImage store >>= (@?= before)

reservationWrongStoreCase :: IO ()
reservationWrongStoreCase = withStore $ \storeA -> withStore $ \storeB -> do
    recorded <- initializeReservationStore storeA
    beforeA <- protectedStoreImage storeA
    beforeB <- protectedStoreImage storeB
    callbacks <- newIORef (0 :: Int)
    refused <- withRecordedReservationRoot storeA recorded ProjectUp $ \_session project _epoch root ->
        withAuthorityEntry storeB $ \sessionB ->
            AuthorityFixture.reserveCommandInvocationKernel sessionB project
                (AuthorityFixture.commandReservationKernel root (CommandPlanDigest "plan-d") Execute (CommandFrameName "frame-f"))
                (\_ -> atomicModifyIORef' callbacks (\count -> (count + 1, ())) >> pure (Right ()))
    refused @?= Left (AuthorityWrongStore (protectedStoreIdentityText (protectedStoreIdentity storeA)) (protectedStoreIdentityText (protectedStoreIdentity storeB)))
    readIORef callbacks >>= (@?= 0)
    protectedStoreImage storeA >>= (@?= beforeA)
    protectedStoreImage storeB >>= (@?= beforeB)

reservationConflictCase :: String -> ProjectVerb verb -> LifecyclePhase phase -> TestTree
reservationConflictCase label verb phase = testCase (label <> " refuses changed bytes at its own invocation key") $
    withStore $ \store -> do
        recorded <- initializeReservationStore store
        first@(_, key, _) <- expectRight =<< rebuildAndReserveCommand store recorded verb phase "plan-d" "frame-f"
        rewritten <- withProtectedEntry store $ \session -> do
            present <- expectRight =<< readProtectedRecord session key
            record <- maybe (assertFailure "the reserved invocation disappeared") pure present
            compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion record)) "different canonical identity"
        _ <- expectRight rewritten
        before <- protectedStoreImage store
        callbacks <- newIORef (0 :: Int)
        refused <- rebuildAndReserveCommandWith
            (atomicModifyIORef' callbacks (\count -> (count + 1, ())))
            store recorded verb phase "plan-d" "frame-f"
        refused @?= Left (AuthorityReservationConflict (reservationInvocationBase first))
        readIORef callbacks >>= (@?= 0)
        protectedStoreImage store >>= (@?= before)

reservationReplayCase :: String -> ProjectVerb verb -> LifecyclePhase phase -> Bool -> TestTree
reservationReplayCase label verb phase replay = testCase label $
    withStore $ \store -> do
        recorded <- initializeReservationStore store
        first <- expectRight =<< rebuildAndReserveCommand store recorded verb phase "plan-d" "frame-f"
        before <- protectedStoreImage store
        callbacks <- newIORef (0 :: Int)
        second <- rebuildAndReserveCommandWith
            (atomicModifyIORef' callbacks (\count -> (count + 1, ())))
            store recorded verb phase "plan-d" "frame-f"
        second @?= if replay then Right first else Left (AuthorityInvocationConsumed (reservationInvocationBase first))
        readIORef callbacks >>= (@?= if replay then 1 else 0)
        protectedStoreImage store >>= (@?= before)

awaitReservation :: String -> IO result -> IO result
awaitReservation label action = timeout 30000000 action >>= maybe (assertFailure (label <> " timed out")) pure

reservationThreadRaceCase :: IO ()
reservationThreadRaceCase = withStore $ \store -> mask $ \restore -> do
    recorded <- initializeReservationStore store
    ready <- newEmptyMVar
    results <- replicateM 2 newEmptyMVar
    workers <- newIORef []
    let cleanup = readIORef workers >>= mapM_ killThread
    (do
        entered <- withAuthorityEntry store $ \_session -> do
            forM_ results $ \result -> do
                worker <- forkFinally
                    (restore (putMVar ready () >> rebuildAndReserveCommand store recorded ProjectUp Execute "plan-d" "frame-f"))
                    (putMVar result)
                atomicModifyIORef' workers (\threads -> (worker : threads, ()))
            _ <- restore (awaitReservation "both thread contenders" (replicateM 2 (takeMVar ready)))
            pure (Right ())
        expectRight entered
        restore $ do
            outcomes <- awaitReservation "thread reservation outcomes" (traverse takeMVar results)
            completed <- traverse (either (assertFailure . displayException) pure) outcomes
            case [winner | Right winner <- completed] of
                [winner] -> [failure | Left failure <- completed] @?= [AuthorityInvocationConsumed (reservationInvocationBase winner)]
                winners -> assertFailure ("expected exactly one thread winner, got " <> show winners)
            assertReservationCount store 1
      ) `finally` cleanup

reservationProcessRaceCase :: IO ()
reservationProcessRaceCase = withStore $ \store -> mask $ \restore -> do
    recorded <- initializeReservationStore store
    executable <- getExecutablePath
    parentReady <- newEmptyMVar
    parentResult <- newEmptyMVar
    workers <- newIORef []
    childRef <- newIORef Nothing
    let cleanup =
            (readIORef workers >>= mapM_ killThread)
                `finally` (readIORef childRef >>= maybe (pure ()) cleanupProcess)
    (do
        entered <- withAuthorityEntry store $ \_session -> do
            child@(_, output, _, _) <- createProcess
                (proc executable ["--hostbootstrap-command-reservation-probe", protectedStoreRoot store, show recorded, "plan-d", "frame-f"])
                    {std_out = CreatePipe, std_err = CreatePipe}
            writeIORef childRef (Just child)
            worker <- forkFinally
                (restore (putMVar parentReady () >> rebuildAndReserveCommand store recorded ProjectUp Execute "plan-d" "frame-f"))
                (putMVar parentResult)
            atomicModifyIORef' workers (\threads -> (worker : threads, ()))
            restore $ do
                handle <- maybe (assertFailure "the probe has no stdout pipe") pure output
                awaitReservation "the child readiness handshake" (hGetLine handle) >>= (@?= "ready")
                awaitReservation "the parent contender readiness" (takeMVar parentReady)
            pure (Right ())
        expectRight entered
        (_, output, errors, process) <- readIORef childRef >>= maybe (assertFailure "the reservation probe was not created") pure
        restore $ do
            parent <- awaitReservation "the parent reservation" (takeMVar parentResult)
                >>= either (assertFailure . displayException) pure
            code <- awaitReservation "the reservation probe exit" (waitForProcess process)
            remaining <- maybe (assertFailure "the probe lost stdout") ByteString.hGetContents output
            diagnostic <- maybe (assertFailure "the probe has no stderr pipe") ByteString.hGetContents errors
            assertBool ("unexpected reservation probe exit " <> show code <> ": " <> ByteStringChar8.unpack diagnostic)
                (code == ExitSuccess || code == ExitFailure 3)
            remaining @?= ByteString.empty
            diagnostic @?= ByteString.empty
            case parent of
                Right _ -> code @?= ExitFailure 3
                Left (AuthorityInvocationConsumed invocation) -> do
                    code @?= ExitSuccess
                    rows <- reservationRows <$> protectedStoreImage store
                    case rows of
                        [(key, _, _)] -> invocation @?= "command-" <> Text.drop (Text.length "invocation.") key
                        other -> assertFailure ("the winning child left an unexpected inventory: " <> show other)
                Left failure -> assertFailure ("the parent failed outside the one-use refusal: " <> show failure)
            assertReservationCount store 1
      ) `finally` cleanup

authorityFixtureTokens :: [String]
authorityFixtureTokens =
    [ "RootScopeWitness", "(", "ProductionRootScope", ")", ","
    , "commandReservationKernel", ","
    , "invocationKey", ","
    , "reservationIdentity", ","
    , "reserveCommandInvocationKernel", ","
    , "rootScopeEpochWord", ","
    , "rootScopeProjectName", ","
    , "rootScopeStoreIdentity", ","
    , "withExistingVerifiedRootInvocationKernel", ","
    , "withFreshBrokerEpochKernel", ","
    , "withInstalledProjectKernel", ","
    , "withReifiedAllocatedBrokerEpochKernel", ","
    , "withVerifiedRootInvocationKernel", ","
    ]

authorityCases :: [TestTree]
authorityCases =
    exactProjectUpAuthorityCases
        <> [ foreignOsPrincipalCase False
           , foreignOsPrincipalCase True
           , foreignStoreEpochCase False
           , foreignStoreEpochCase True
           , foreignProjectEpochCase False
           , foreignProjectEpochCase True
           , testCase "installed identity matches the normalized invoked executable" $ do
                executable <- getExecutablePath
                let invoked = normalizeExecutableIdentity executable
                outcome <-
                    withInstalledProjectIdentity
                        invoked
                        (pure . installedProjectName)
                outcome @?= Right invoked
           , testCase "installed identity refuses an empty name before executable matching" $ do
                outcome <- withInstalledProjectIdentity "" (pure . installedProjectName)
                outcome @?= Left (AuthorityInvalidIdentity "the installed project name must not be empty")
           , testCase "installed identity refuses a 65-character name before executable matching" $ do
                outcome <- withInstalledProjectIdentity (Text.replicate 65 "a") (pure . installedProjectName)
                outcome @?= Left (AuthorityInvalidIdentity "the installed project name must be at most 64 characters")
           , testCase "a 64-character installed identity reaches executable matching" $ do
                invoked <- normalizeExecutableIdentity <$> getExecutablePath
                let declared = Text.replicate 64 (if "a" `Text.isPrefixOf` invoked then "b" else "a")
                outcome <- withInstalledProjectIdentity declared (pure . installedProjectName)
                outcome @?= Left
                    (AuthorityInvalidIdentity
                        ("the declared project name " <> declared <> " does not match the invoked executable " <> invoked))
           , testCase "installed identity normalizes the Windows executable suffix" $ do
                normalizeExecutableIdentity "/installed/authority-project.ExE"
                    @?= "authority-project"
           , testCase "installed identity refuses a different declared project" $ do
                executable <- getExecutablePath
                let invoked = normalizeExecutableIdentity executable
                outcome <-
                    withInstalledProjectIdentity
                        "declared-project"
                        (pure . installedProjectName)
                case outcome of
                    Left (AuthorityInvalidIdentity reason) ->
                        assertBool "the refusal names both identities" $
                            "declared-project" `Text.isInfixOf` reason
                                && invoked `Text.isInfixOf` reason
                    other -> assertFailure ("expected an executable-identity refusal, got " <> show other)
           , testCase "installed identity refuses a non-stable project name" $ do
                outcome <-
                    withInstalledProjectIdentity
                        "not.a.stable.name"
                        (pure . installedProjectName)
                case outcome of
                    Left (AuthorityInvalidIdentity reason) ->
                        assertBool "the stable-name grammar made the decision" $
                            "may contain only alphanumerics, '-', and '_'" `Text.isInfixOf` reason
                                && "not.a.stable.name" `Text.isInfixOf` reason
                    other -> assertFailure ("expected an invalid stable name, got " <> show other)
           , testCase "installed identity refuses non-ASCII record names" $ do
                outcome <-
                    withInstalledProjectIdentity
                        "authority-λ"
                        (pure . installedProjectName)
                case outcome of
                    Left (AuthorityInvalidIdentity reason) ->
                        assertBool "the ASCII stable-name grammar made the decision" $
                            "may contain only alphanumerics, '-', and '_'" `Text.isInfixOf` reason
                                && "authority-λ" `Text.isInfixOf` reason
                    other -> assertFailure ("expected a non-ASCII identity refusal, got " <> show other)
           , testCase "OS-principal evidence names the exact protected store" $
                withStore $ \store -> do
                    outcome <- withAuthorityEntry store verifyOsPrincipal
                    case outcome of
                        Left failure -> assertFailure (show failure)
                        Right principal ->
                            assertBool "the evidence retained this store identity" $
                                protectedStoreIdentityText (protectedStoreIdentity store)
                                    `Text.isInfixOf` Text.pack (show principal)
           , testCase "OS-principal verification refuses an unavailable records directory" $
                withStore $ \store -> do
                    outcome <-
                        withAuthorityEntry store $ \session -> do
                            let recordsRoot = sessionStoreRoot session </> "records"
                                unavailableRoot = recordsRoot <> ".operator-refusal"
                            bracket_
                                (renameDirectory recordsRoot unavailableRoot)
                                (renameDirectory unavailableRoot recordsRoot)
                                (verifyOsPrincipal session)
                    case outcome of
                        Left (AuthorityOperatorRefused _) -> pure ()
                        other -> assertFailure ("expected an OS-principal refusal, got " <> show other)
           , testCase "broker generations advance monotonically" $
                withStore $ \store ->
                    Fixture.withFixtureInstalledProject $ \project -> do
                        first <-
                            withProductionRoot store project ProjectUp $ \root ->
                                pure (Right (brokerEpochWord (rootAuthorityEpoch (productionRootAuthority root))))
                        second <-
                            withProductionRoot store project ProjectUp $ \root ->
                                pure (Right (brokerEpochWord (rootAuthorityEpoch (productionRootAuthority root))))
                        first @?= Right 1
                        second @?= Right 2
           , testCase "a malformed broker counter refuses instead of reusing a generation" $
                withStore $ \store ->
                    Fixture.withFixtureInstalledProject $ \project -> do
                        key <-
                            expectKey
                                ("broker." <> installedProjectName project <> ".generation")
                        seeded <-
                            withProtectedEntry store $ \session ->
                                compareAndSwapProtectedRecord session key ExpectAbsent "not-a-counter"
                        assertBool "the malformed counter was seeded" (isRight seeded)
                        outcome <-
                            withProductionRoot store project ProjectUp (\_ -> pure (Right ()))
                        case outcome of
                            Left (ModeAuthorityFailure (AuthorityInvalidIdentity reason)) ->
                                assertBool "the refusal names the malformed counter" ("malformed" `Text.isInfixOf` reason)
                            other -> assertFailure ("expected a malformed-counter refusal, got " <> show other)
           , testCase "an exhausted broker counter refuses instead of wrapping" $
                withStore $ \store ->
                    Fixture.withFixtureInstalledProject $ \project -> do
                        key <-
                            expectKey
                                ("broker." <> installedProjectName project <> ".generation")
                        seeded <-
                            withProtectedEntry store $ \session ->
                                compareAndSwapProtectedRecord
                                    session
                                    key
                                    ExpectAbsent
                                    (ByteStringChar8.pack (show (maxBound :: Word64)))
                        assertBool "the exhausted broker counter was seeded" (isRight seeded)
                        outcome <-
                            withProductionRoot store project ProjectUp (\_ -> pure (Right ()))
                        case outcome of
                            Left (ModeAuthorityFailure (AuthorityInvalidIdentity reason)) ->
                                assertBool "the refusal names exhaustion" ("exhausted" `Text.isInfixOf` reason)
                            other -> assertFailure ("expected an exhausted-counter refusal, got " <> show other)
           , testCase "broker counters are separated by store" $
                withStore $ \firstStore ->
                    withStore $ \secondStore ->
                        Fixture.withFixtureInstalledProject $ \project -> do
                            first <-
                                withProductionRoot firstStore project ProjectUp $ \root ->
                                    pure
                                        ( Right
                                            (brokerEpochWord (rootAuthorityEpoch (productionRootAuthority root)))
                                        )
                            second <-
                                withProductionRoot secondStore project ProjectUp $ \root ->
                                    pure
                                        ( Right
                                            (brokerEpochWord (rootAuthorityEpoch (productionRootAuthority root)))
                                        )
                            first @?= Right 1
                            second @?= Right 1
           , testCase "the root gate retains the installed project name" $
                withStore $ \store ->
                    withRoot store ProjectUp $ \project _session root -> do
                        projectVerbName (rootAuthorityVerb root) @?= "up"
                        rootAuthorityProjectName root @?= installedProjectName project
                        pure (Right ())
           , testCase "root scope projection retains the project, store, and second broker epoch" $
                withStore $ \store ->
                    Fixture.withFixtureInstalledProject $ \project -> do
                        let expectedProject = installedProjectName project
                            expectedStore = protectedStoreIdentityText (protectedStoreIdentity store)
                        assertBool "the fixture project and store identities coincide" (expectedProject /= expectedStore)
                        first <-
                            withProductionRoot store project ProjectUp $ \productionRoot ->
                                pure (Right (brokerEpochWord (rootAuthorityEpoch (productionRootAuthority productionRoot))))
                        first @?= Right 1
                        second <-
                            withProductionRoot store project ProjectUp $ \productionRoot -> do
                                let root = productionRootAuthority productionRoot
                                    scope = rootScopeAuthority root
                                    expectedEpoch = brokerEpochWord (rootAuthorityEpoch root)
                                expectedEpoch @?= 2
                                AuthorityFixture.rootScopeProjectName scope @?= expectedProject
                                AuthorityFixture.rootScopeStoreIdentity scope @?= expectedStore
                                AuthorityFixture.rootScopeEpochWord scope @?= expectedEpoch
                                pure (Right ())
                        second @?= Right ()
           , testCase "a conflicting stored prepared row refuses without changing its bytes" $
                withStore $ \store -> do
                    key <- expectKey "reverse-descent.fixture"
                    seeded <- withProtectedEntry store $ \session ->
                        compareAndSwapProtectedRecord session key ExpectAbsent "foreign-prepared"
                    assertBool "the conflicting prepared row was seeded" (isRight seeded)
                    outcome <- withProtectedEntry store $ \session -> do
                        before <- expectRight =<< readProtectedRecord session key
                        record <- maybe (assertFailure "the prepared row disappeared") pure before
                        let version = recordVersionWord (protectedRecordVersion record)
                            bytes = protectedRecordBytes record
                        classifyPreparedRecord "expected-prepared" version bytes Nothing
                            @?= Left "a conflicting prepared record exists"
                        after <- expectRight =<< readProtectedRecord session key
                        retained <- maybe (assertFailure "the prepared row disappeared") pure after
                        (recordVersionWord (protectedRecordVersion retained), protectedRecordBytes retained)
                            @?= (version, bytes)
                        bytes @?= "foreign-prepared"
                        pure (Right ())
                    outcome @?= Right ()
           , testCase "command authority matches only the protected store that issued its epoch" $
                withStore $ \storeA ->
                    withStore $ \storeB -> do
                        assertBool "the fixture stores share an identity" (protectedStoreIdentity storeA /= protectedStoreIdentity storeB)
                        sentinel <- expectKey "preparation-sentinel"
                        seeded <- withProtectedEntry storeB $ \session ->
                            compareAndSwapProtectedRecord session sentinel ExpectAbsent "unchanged"
                        assertBool "the target store contains a sentinel" (isRight seeded)
                        let targetImage = expectRight =<< withProtectedEntry storeB (\session -> do
                                keys <- expectRight =<< listProtectedRecords session
                                rows <- mapM (\key -> do
                                    observed <- expectRight =<< readProtectedRecord session key
                                    record <- maybe (assertFailure "a protected record disappeared") pure observed
                                    pure (recordKeyText key, recordVersionWord (protectedRecordVersion record), protectedRecordBytes record)) keys
                                pure (Right rows))
                        before <- targetImage
                        outcome <- Fixture.withFixtureInstalledProject $ \project ->
                            withAuthorityEntry storeA $ \session -> do
                                principal <- expectRight =<< verifyOsPrincipal session
                                AuthorityFixture.withFreshBrokerEpochKernel session project $ \epoch ->
                                    AuthorityFixture.withVerifiedRootInvocationKernel
                                        AuthorityFixture.ProductionRootScope
                                        session
                                        project
                                        principal
                                        epoch
                                        ProjectUp
                                        $ \root ->
                                            AuthorityFixture.reserveCommandInvocationKernel
                                                session
                                                project
                                                (AuthorityFixture.commandReservationKernel root (CommandPlanDigest "plan-d") Execute (CommandFrameName "frame-f"))
                                                $ \authority -> do
                                                    commandAuthorityMatchesStore authority storeA @?= True
                                                    commandAuthorityMatchesStore authority storeB @?= False
                                                    validatePreparation
                                                        ( TeardownFixture.validPreparation
                                                            { preparationCommandMatchesStore = commandAuthorityMatchesStore authority storeB
                                                            }
                                                        )
                                                        @?= Left "the command belongs to a different store"
                                                    targetImage >>= (@?= before)
                                                    pure (Right ())
                        outcome @?= Right ()
           , testCase "authority representations have one private home and a narrow test-only seam" $
                SourceGuard.withPackageSourceIn [] $ \packageRoot _ -> do
                    description <- readFile (packageRoot </> "hostbootstrap-core.cabal")
                    let requiredStanza name = maybe (assertFailure ("missing stanza: " <> name)) pure
                            (SourceGuard.namedStanza name description)
                        modules = ["HostBootstrap.Authority.Kernel", "HostBootstrap.Authority.Testing", "HostBootstrap.ProjectScope"]
                    private <- requiredStanza "library authority-internal"
                    SourceGuard.fieldValues "visibility" private @?= ["private"]
                    SourceGuard.fieldValues "hs-source-dirs" private @?= ["internal/authority"]
                    sort (SourceGuard.fieldModules "exposed-modules" private) @?= modules
                    SourceGuard.fieldModules "other-modules" private @?= []
                    mainLibrary <- requiredStanza "library"
                    coreTests <- requiredStanza "test-suite hostbootstrap-core-test"
                    forM_ [mainLibrary, coreTests] $ \component ->
                        assertBool "the authority consumers depend on the same private unit"
                            ("hostbootstrap-core:authority-internal" `elem` SourceGuard.fieldValues "build-depends" component)
                    forM_ ["exposed-modules", "other-modules"] $ \field ->
                        assertBool ("authority type definitions are duplicated in main-library " <> field)
                            (all (`notElem` SourceGuard.fieldModules field mainLibrary) modules)
                    filter (`elem` modules) (SourceGuard.fieldModules "reexported-modules" mainLibrary)
                        @?= ["HostBootstrap.ProjectScope"]
                    forM_
                        [ ("HostBootstrap.Authority.Kernel", "internal/authority/HostBootstrap/Authority/Kernel.hs")
                        , ("HostBootstrap.Authority.Testing", "internal/authority/HostBootstrap/Authority/Testing.hs")
                        , ("HostBootstrap.ProjectScope", "internal/authority/HostBootstrap/ProjectScope.hs")
                        ] $ \(name, expectedPath) -> do
                            path <- SourceGuard.libraryModulePath packageRoot description name
                            SourceGuard.repoRelativePath packageRoot path @?= expectedPath
                    seamPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Authority.Testing"
                    seam <- readFile seamPath
                    SourceGuard.moduleExportTokens "HostBootstrap.Authority.Testing" seam
                        @?= Just authorityFixtureTokens
                    SourceGuard.moduleImportTokens "HostBootstrap.Authority.Kernel" seam
                        @?= Just authorityFixtureTokens
           , testCase "only the verified facade calls the installed-identity kernel outside its exact private fixture reexport" $
                SourceGuard.withPackageSourceIn [] $ \packageRoot _ -> do
                    description <- readFile (packageRoot </> "hostbootstrap-core.cabal")
                    sources <- SourceGuard.readLibrarySources packageRoot description
                    let sites =
                            [ (name, SourceGuard.repoRelativePath packageRoot path, count)
                            | (name, path, source) <- sources
                            , let count = SourceGuard.countHaskellIdentifier "withInstalledProjectKernel" source
                            , count > 0
                            ]
                        requiredSource name = maybe (assertFailure ("module source missing: " <> name)) pure
                            (lookup name [(moduleName, source) | (moduleName, _, source) <- sources])
                    sort sites @?=
                        [ ("HostBootstrap.Authority", "internal/handoff-implementation/HostBootstrap/Authority.hs", 2)
                        , ("HostBootstrap.Authority.Kernel", "internal/authority/HostBootstrap/Authority/Kernel.hs", 3)
                        , ("HostBootstrap.Authority.Testing", "internal/authority/HostBootstrap/Authority/Testing.hs", 2)
                        ]
                    kernel <- requiredSource "HostBootstrap.Authority.Kernel"
                    SourceGuard.countHaskellTokenSequence ["withInstalledProjectKernel", "::"] kernel @?= 1
                    SourceGuard.countHaskellTokenSequence ["withInstalledProjectKernel", "raw", "use"] kernel @?= 1
                    facade <- requiredSource "HostBootstrap.Authority"
                    SourceGuard.countHaskellTokenSequence ["case", "withInstalledProjectKernel", "declared"] facade @?= 1
                    seam <- requiredSource "HostBootstrap.Authority.Testing"
                    SourceGuard.moduleExportTokens "HostBootstrap.Authority.Testing" seam
                        @?= Just authorityFixtureTokens
                    SourceGuard.moduleImportTokens "HostBootstrap.Authority.Kernel" seam
                        @?= Just authorityFixtureTokens
                    sessionSource <- requiredSource "HostBootstrap.Lifecycle.Session"
                    let bridge = Text.unpack . fst . Text.breakOn "\ncursorBinding ::" . snd $
                            Text.breakOn "reserveCurrentLifecycleCommandKernel ::" (Text.pack sessionSource)
                    mapM_
                        (\name -> SourceGuard.countHaskellIdentifier name bridge @?= 1)
                        [ "withProtectedEntry", "validateJournalCursorSource"
                        , "requireExactCursorSource", "requireExactCurrentLifecycleCursor"
                        ]
                    SourceGuard.countHaskellIdentifier "validateLive" bridge @?= 2
                    SourceGuard.countHaskellTokenSequence
                        ["reserveCurrentLifecycleCommandKernel", "::", "forall", "projectId", "scope", "planId", "frame", "brokerGeneration", "verb", "phase", ".", "InstalledProjectIdentity", "projectId", "->"]
                        bridge @?= 1
                    SourceGuard.countHaskellTokenSequence
                        ["reserveCommandInvocationKernel", "session", "project", "reservation"] bridge @?= 1
           , testCase "only allocated-generation recovery sites call the broker-epoch reifier" $
                SourceGuard.withPackageSourceIn [] $ \packageRoot _ -> do
                    description <- readFile (packageRoot </> "hostbootstrap-core.cabal")
                    sources <- SourceGuard.readLibrarySources packageRoot description
                    let reifier = "withReifiedAllocatedBrokerEpochKernel"
                        sites =
                            [ (name, SourceGuard.repoRelativePath packageRoot path, count)
                            | (name, path, source) <- sources
                            , let count = SourceGuard.countHaskellIdentifier reifier source
                            , count > 0
                            ]
                        requiredSource name = maybe (assertFailure ("module source missing: " <> name)) pure
                            (lookup name [(moduleName, source) | (moduleName, _, source) <- sources])
                        occursOnce source fragment =
                            SourceGuard.countHaskellTokenSequence (SourceGuard.haskellTokens fragment) source @?= 1
                    sort sites @?=
                        [ ("HostBootstrap.Authority.Kernel", "internal/authority/HostBootstrap/Authority/Kernel.hs", 3)
                        , ("HostBootstrap.Authority.Testing", "internal/authority/HostBootstrap/Authority/Testing.hs", 2)
                        , ("HostBootstrap.Lifecycle.Mode", "internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs", 3)
                        ]
                    kernel <- requiredSource "HostBootstrap.Authority.Kernel"
                    exports <- maybe (assertFailure "the authority kernel has no explicit export list") pure
                        (SourceGuard.moduleExportTokens "HostBootstrap.Authority.Kernel" kernel)
                    filter (== reifier) exports @?= [reifier]
                    occursOnce kernel "withReifiedAllocatedBrokerEpochKernel ::"
                    occursOnce kernel "withReifiedAllocatedBrokerEpochKernel session project recorded use"
                    mode <- requiredSource "HostBootstrap.Lifecycle.Mode"
                    imported <- maybe (assertFailure "Mode has no exact authority-kernel import list") pure
                        (SourceGuard.moduleImportTokens "HostBootstrap.Authority.Kernel" mode)
                    filter (== reifier) imported @?= [reifier]
                    occursOnce mode "withReifiedAllocatedBrokerEpochKernel session project target $ \\epoch -> pure (Right (converge verified canonical epoch hasOpen))"
                    occursOnce mode "withRecordedEpoch session project recorded use = do outcome <- withReifiedAllocatedBrokerEpochKernel session project recorded (fmap Right . use)"
                    seam <- requiredSource "HostBootstrap.Authority.Testing"
                    SourceGuard.countHaskellIdentifier reifier seam @?= 2
                    SourceGuard.moduleExportTokens "HostBootstrap.Authority.Testing" seam @?= Just authorityFixtureTokens
                    SourceGuard.moduleImportTokens "HostBootstrap.Authority.Kernel" seam @?= Just authorityFixtureTokens
           , testCase "the authority kernel has a closed package-internal importer set" $ do
                cwd <- getCurrentDirectory
                root <- findRepoRoot cwd >>= maybe (assertFailure "could not locate the repository root") pure
                let packageRoot = root </> "core" </> "hostbootstrap-core"
                    expected =
                        [ ("HostBootstrap.Authority", "internal/handoff-implementation/HostBootstrap/Authority.hs")
                        , ("HostBootstrap.Authority.ProjectPlan", "src/HostBootstrap/Authority/ProjectPlan.hs")
                        , ("HostBootstrap.Authority.Testing", "internal/authority/HostBootstrap/Authority/Testing.hs")
                        , ("HostBootstrap.Chain.EntryPolicy", "internal/chain-entry/HostBootstrap/Chain/EntryPolicy.hs")
                        , ("HostBootstrap.Command.LifecycleEntry", "src/HostBootstrap/Command/LifecycleEntry.hs")
                        , ("HostBootstrap.Handoff", "internal/handoff-implementation/HostBootstrap/Handoff.hs")
                        , ("HostBootstrap.Handoff.Internal", "internal/handoff-implementation/HostBootstrap/Handoff/Internal.hs")
                        , ("HostBootstrap.Handoff.Runtime", "internal/handoff-implementation/HostBootstrap/Handoff/Runtime.hs")
                        , ("HostBootstrap.Lifecycle.Mode", "internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs")
                        , ("HostBootstrap.Lifecycle.Recovery", "internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs")
                        , ("HostBootstrap.Lifecycle.ReverseRootIntent", "internal/reverse-root-intent/HostBootstrap/Lifecycle/ReverseRootIntent.hs")
                        , ("HostBootstrap.Lifecycle.Rooted", "internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted.hs")
                        , ("HostBootstrap.Lifecycle.Rooted.Node", "internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted/Node.hs")
                        , ("HostBootstrap.Lifecycle.RootedPlan", "internal/handoff-implementation/HostBootstrap/Lifecycle/RootedPlan.hs")
                        , ("HostBootstrap.Lifecycle.RootedPlan.Internal", "internal/handoff-implementation/HostBootstrap/Lifecycle/RootedPlan/Internal.hs")
                        , ("HostBootstrap.Lifecycle.Session", "internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs")
                        , ("HostBootstrap.ProjectPlan.Snapshot", "src/HostBootstrap/ProjectPlan/Snapshot.hs")
                        , ("HostBootstrap.Teardown.Internal", "internal/handoff-implementation/HostBootstrap/Teardown/Internal.hs")
                        ]
                description <- readFile (packageRoot </> "hostbootstrap-core.cabal")
                kernelPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Authority.Kernel"
                sources <- SourceGuard.readLibrarySources packageRoot description
                let importers =
                        [ (name, SourceGuard.repoRelativePath packageRoot path)
                        | (name, path, source) <- sources
                        , "HostBootstrap.Authority.Kernel" `elem` SourceGuard.haskellImports source
                        ]
                    childReservationCallers =
                        [ (name, SourceGuard.repoRelativePath packageRoot path)
                        | (name, path, source) <- sources
                        , SourceGuard.countHaskellIdentifier "childCommandReservationKernel" source > 0
                        ]
                sort importers @?= expected
                sort childReservationCallers @?= []
                closureKernel <- readFile kernelPath
                closurePath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Lifecycle.Closure"
                SourceGuard.repoRelativePath packageRoot closurePath @?= "internal/handoff-implementation/HostBootstrap/Lifecycle/Closure.hs"
                closure <- readFile closurePath
                mapM_
                    ( \name -> do
                        SourceGuard.countHaskellIdentifier name ("value = " <> name) @?= 1
                        SourceGuard.countHaskellIdentifier name (closureKernel <> closure) @?= 0
                    )
                    ["ProductionCloseRoot", "destroyCloseRoot", "preEffectCloseRoot", "productionCloseRootVerb"]
                facadePath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Authority"
                SourceGuard.repoRelativePath packageRoot facadePath @?= "internal/handoff-implementation/HostBootstrap/Authority.hs"
                facade <- TextIO.readFile facadePath
                authorityFacadeExports facade
                    @?= Right
                        [ "VerbUp"
                        , "VerbDown"
                        , "VerbDestroy"
                        , "ProjectVerb (..)"
                        , "projectVerbName"
                        , "SomeProjectVerb (..)"
                        , "parseProjectVerb"
                        , "PreparePhase"
                        , "ExecutePhase"
                        , "TeardownPhase"
                        , "LifecyclePhase (..)"
                        , "lifecyclePhaseName"
                        , "InstalledProjectIdentity"
                        , "withInstalledProjectIdentity"
                        , "normalizeExecutableIdentity"
                        , "installedProjectName"
                        , "VerifiedOsPrincipal"
                        , "verifyOsPrincipal"
                        , "BrokerEpoch"
                        , "brokerEpochWord"
                        , "RootInvocationAuthority"
                        , "RootScopeAuthority"
                        , "rootScopeAuthority"
                        , "rootAuthorityVerb"
                        , "rootAuthorityEpoch"
                        , "rootAuthorityProjectName"
                        , "CommandAuthority"
                        , "commandAuthorityVerb"
                        , "commandAuthorityPhase"
                        , "commandAuthorityFrame"
                        , "commandAuthorityEpoch"
                        , "commandAuthorityInvocation"
                        , "commandAuthorityMatchesStore"
                        , "InvocationId"
                        , "invocationIdText"
                        , "AuthorityError (..)"
                        , "authorityErrorMessage"
                        ]
                assertBool "the configuration compatibility module is absent" $
                    "HostBootstrap.Config.InstalledProject" `notElem` [name | (name, _, _) <- sources]
                cabal <- TextIO.readFile (root </> "core" </> "hostbootstrap-core" </> "hostbootstrap-core.cabal")
                assertBool "the configuration compatibility module is not exposed" $
                    not ("HostBootstrap.Config.InstalledProject" `Text.isInfixOf` cabal)
                kernel <- TextIO.readFile kernelPath
                assertBool "the kernel has no caller-fixed installed-identity escape" $
                    not ("installedProjectForKernel" `Text.isInfixOf` kernel)
                dependencies <- either assertFailure pure $
                    SourceGuard.transitiveHostBootstrapImports
                        [(name, SourceGuard.repoRelativePath packageRoot path, body) | (name, path, body) <- sources]
                        "HostBootstrap.Authority.Kernel"
                filter (\(name, _) -> Text.isPrefixOf "HostBootstrap.Config" (Text.pack name)) dependencies @?= []
                filter (\(name, _) -> Text.isPrefixOf "HostBootstrap.Reconcile" (Text.pack name)) dependencies @?= []
                projectPlanAuthorityPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Authority.ProjectPlan"
                SourceGuard.repoRelativePath packageRoot projectPlanAuthorityPath @?= "src/HostBootstrap/Authority/ProjectPlan.hs"
                projectPlanAuthority <- TextIO.readFile projectPlanAuthorityPath
                assertBool "the caller-selected lifecycle-plan authority gate is absent" $
                    not ("authorizeProjectCommand" `Text.isInfixOf` projectPlanAuthority)
                assertBool "the Production compatibility authority gate is absent" $
                    not ("authorizeProductionProjectCommand" `Text.isInfixOf` projectPlanAuthority)
           , testCase "a store already bound to another project refuses this one" $
                withStore $ \store -> do
                    key <- expectKey "authority.binding"
                    seeded <-
                        withProtectedEntry store $ \session ->
                            compareAndSwapProtectedRecord
                                session
                                key
                                ExpectAbsent
                                (TextEncoding.encodeUtf8 "other-project")
                    assertBool "the foreign project binding was seeded" (isRight seeded)
                    Fixture.withFixtureInstalledProject $ \project -> do
                        outcome <- withProductionRoot store project ProjectUp (\_ -> pure (Right ()))
                        case outcome of
                            Left (ModeAuthorityFailure (AuthorityStoreNotOurs expected observed)) -> do
                                expected @?= installedProjectName project
                                observed @?= "other-project"
                            other -> assertFailure ("expected a store-binding refusal, got " <> show other)
           , testCase "a malformed authority binding refuses root admission" $
                withStore $ \store -> do
                    key <- expectKey "authority.binding"
                    seeded <-
                        withProtectedEntry store $ \session ->
                            compareAndSwapProtectedRecord
                                session
                                key
                                ExpectAbsent
                                (ByteString.pack [0xff])
                    assertBool "the malformed authority binding was seeded" (isRight seeded)
                    outcome <-
                        Fixture.withFixtureInstalledProject $ \project ->
                            withProductionRoot store project ProjectUp (\_ -> pure (Right ()))
                    case outcome of
                        Left (ModeAuthorityFailure AuthorityMalformedBinding{}) -> pure ()
                        other -> assertFailure ("expected a malformed-binding refusal, got " <> show other)
           , testCase "the verb vocabulary is closed" $ do
                case parseProjectVerb "up" of
                    Right (SomeProjectVerb verb) -> projectVerbName verb @?= "up"
                    other -> assertFailure ("expected the up verb, got " <> show other)
                case parseProjectVerb "down" of
                    Right (SomeProjectVerb verb) -> projectVerbName verb @?= "down"
                    other -> assertFailure ("expected the down verb, got " <> show other)
                case parseProjectVerb "destroy" of
                    Right (SomeProjectVerb verb) -> projectVerbName verb @?= "destroy"
                    other -> assertFailure ("expected the destroy verb, got " <> show other)
                case parseProjectVerb "deploy" of
                    Left (AuthorityUnknownVerb raw) -> raw @?= "deploy"
                    other -> assertFailure ("expected an unknown verb, got " <> show other)
           , testCase "pre-effect closure rechecks acquisition after authorization" $
                withStore $ \store ->
                    Fixture.withFixtureInstalledProject $ \project -> do
                        outcome <- withProductionRoot store project ProjectUp $ \root -> do
                            authorization <- authorizeProductionPreEffect root >>= either (assertFailure . show) pure
                            withProtectedEntry' store $ \session -> do
                                key <- either (assertFailure . show) pure (mkRecordKey ("acquisition." <> installedProjectName project <> recordTupleSeparator <> "production" <> recordTupleSeparator <> "late"))
                                _ <- compareAndSwapProtectedRecord session key ExpectAbsent "acquisition began"
                                result <- releaseProductionMode session project authorization
                                case result of
                                    Left (ModeEffectsRecorded _) -> pure ()
                                    other -> assertFailure ("expected late acquisition refusal, got " <> show other)
                                modeKey <- either (assertFailure . show) pure (mkRecordKey ("mode." <> installedProjectName project))
                                mode <- readProtectedRecord session modeKey
                                case mode of
                                    Right (Just _) -> pure ()
                                    other -> assertFailure ("Production must remain held, got " <> show other)
                                pure (Right ())
                        outcome @?= Right ()
           ]

-- Project mode and run leases ---------------------------------------------------------

encodedInstalledIdentityCase :: TestTree
encodedInstalledIdentityCase = testCase "actual case and underscore executable identities retain exact broker and mode records" $
    withSystemTempDirectory "hostbootstrap-encoded-project" $ \directory -> do
        executable <- getExecutablePath
        names <- traverse
            ( \(ordinal, identity) -> do
                let parent = directory </> show ordinal
                    copied = parent </> Text.unpack identity <> takeExtension executable
                    storeRoot = parent </> "authority"
                    reason = parent </> "reason"
                createDirectoryIfMissing True parent
                copyFile executable copied
                mapM_
                    ( \_ -> do
                        (code, output, errors) <- readProcessWithExitCode copied ["--hostbootstrap-mode-profile-probe", storeRoot, "production", reason] ""
                        code @?= ExitSuccess
                        output @?= ""
                        errors @?= ""
                    )
                    [1 :: Int, 2]
                store <- expectRight =<< openProtectedStore storeRoot
                encoded <- expectRight (mkRecordName identity)
                image <- protectedStoreImage store
                if Text.length identity == 64 then do
                    (code, output, errors) <- readProcessWithExitCode copied ["--hostbootstrap-mode-profile-probe", storeRoot, "oversized-snapshot", reason] ""
                    (code, output, errors) @?= (ExitSuccess, "", "")
                    protectedStoreImage store >>= (@?= image)
                else pure ()
                let broker = "broker." <> encoded <> ".generation"
                    mode = "mode." <> encoded
                    lease = "lease." <> encoded <> recordTupleSeparator <> "production"
                    profile = "profile." <> encoded <> recordTupleSeparator <> "production"
                -- Each root admission initializes the available profile slot for
                -- the exact epoch and lease version, even before profile consumption.
                map (\(key, _, _) -> key) image @?= sort ["authority.binding", broker, mode, lease, profile]
                lookup "authority.binding" [(key, bytes) | (key, _, bytes) <- image] @?= Just (TextEncoding.encodeUtf8 identity)
                lookup broker [(key, bytes) | (key, _, bytes) <- image] @?= Just "2"
                lookup mode [(key, bytes) | (key, _, bytes) <- image] @?= Just "production\t2"
                lookup profile [(key, bytes) | (key, _, bytes) <- image] @?= Just "available\t2\t2"
                pure encoded
            )
            (zip [0 :: Int ..] ["Build_A", "build_a", "BuildA", "builda", Text.replicate 64 "A"])
        Map.size (Map.fromList [(Text.toLower name, ()) | name <- names]) @?= length names

asciiRunRecoveryCase :: TestTree
asciiRunRecoveryCase = testCase "durable ASCII runs recover their exact decoded case" $
    withStore $ \store -> Fixture.withFixtureInstalledProject $ \project -> do
        encodedProject <- expectRight (mkRecordName (installedProjectName project))
        encodedRun <- expectRight (mkRecordName "Run-A")
        leaseKey <- expectKey ("lease." <> encodedProject <> recordTupleSeparator <> encodedRun)
        modeKey <- expectKey ("mode." <> encodedProject)
        _ <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session leaseKey ExpectAbsent "unbound\t1")
        _ <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session modeKey ExpectAbsent "harness\t1\tRun-A")
        seen <- newIORef []
        recovered <- recoverAbandonedHarnessRuns store project
            (\lease -> writeIORef seen [incompleteRunLeaseRunText lease] >> pure (Right ()))
            neverResolves
        closedAbandonedHarnessRunsCount <$> recovered @?= Right 1
        readIORef seen >>= (@?= ["Run-A"])
        observed <- expectRight =<< readModeRecord store leaseKey
        fmap protectedRecordBytes observed @?= Just "closed\t1"
        readModeRecord store modeKey >>= (@?= Right Nothing)

noncanonicalRunRecoveryCase :: TestTree
noncanonicalRunRecoveryCase = testCase "even a closed lease refuses a noncanonical encoded run suffix" $
    withStore $ \store -> Fixture.withFixtureInstalledProject $ \project -> do
        encoded <- expectRight (mkRecordName (installedProjectName project))
        key <- expectKey ("lease." <> encoded <> recordTupleSeparator <> "_")
        _ <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session key ExpectAbsent "closed\t1")
        before <- protectedStoreImage store
        recovered <- recoverAbandonedHarnessRuns store project neverResolves neverResolves
        case recovered of
            Left failure -> failure @?= ModeMalformedRecord (recordKeyText key)
            Right _ -> assertFailure "a noncanonical closed run was silently ignored"
        protectedStoreImage store >>= (@?= before)

malformedUnicodeRunCase :: TestTree
malformedUnicodeRunCase = testCase "a durable non-ASCII run refuses before key construction and body entry" $
    withStore $ \store -> Fixture.withFixtureInstalledProject $ \project -> do
        encodedProject <- expectRight (mkRecordName (installedProjectName project))
        key <- expectKey ("mode." <> encodedProject)
        _ <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session key ExpectAbsent (ByteStringChar8.pack "harness\t1\t\233"))
        before <- readModeRecord store key
        entered <- newIORef False
        refused <- withProductionRoot store project ProjectUp (\_ -> writeIORef entered True >> pure (Right ()))
        refused @?= Left (ModeMalformedRecord (recordKeyText key))
        readIORef entered >>= (@?= False)
        readModeRecord store key >>= (@?= before)
        beforeImage <- protectedStoreImage store
        inspected <- withProtectedEntry' store (\session -> inspectPlanSnapshot session project "é")
        case inspected of
            Left (ModeInvalidIdentity _) -> pure ()
            other -> assertFailure ("expected typed non-ASCII run refusal, got " <> show other)
        protectedStoreImage store >>= (@?= beforeImage)

malformedModeRecordCase :: String -> ByteString.ByteString -> TestTree
malformedModeRecordCase name payload = testCase name $
    withStore $ \store -> Fixture.withFixtureInstalledProject $ \project -> do
        -- Obtain genuine sweep evidence before introducing the malformed mode.
        swept <- expectRight =<< recoverAbandonedHarnessRuns store project neverResolves neverResolves
        encodedProject <- expectRight (mkRecordName (installedProjectName project))
        key <- expectKey ("mode." <> encodedProject)
        _ <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session key ExpectAbsent payload)
        observed <- expectRight =<< readModeRecord store key
        before <- maybe (assertFailure "the malformed mode fixture was not recorded") pure observed
        protectedRecordBytes before @?= payload
        callbacks <- newIORef (0 :: Int)
        let enter _ = do
                atomicModifyIORef' callbacks (\count -> (count + 1, ()))
                pure (Right ())
            assertRefused result = do
                result @?= Left (ModeMalformedRecord (recordKeyText key))
                readIORef callbacks >>= (@?= 0)
                afterObserved <- expectRight =<< readModeRecord store key
                after <- maybe (assertFailure "the refused root removed the malformed mode") pure afterObserved
                protectedRecordBytes after @?= protectedRecordBytes before
                protectedRecordVersion after @?= protectedRecordVersion before
        production <- withProductionRoot store project ProjectUp enter
        assertRefused production
        harness <- withHarnessRoot store project ProjectUp (satisfiedPreconditions project) swept enter
        assertRefused harness

productionClusterRefusesHarnessCase :: TestTree
productionClusterRefusesHarnessCase = testCase "a running production cluster refuses the harness mode inside the entry" $
    withStore $ \store -> Fixture.withFixtureInstalledProject $ \project -> do
        swept <- expectRight =<< recoverAbandonedHarnessRuns store project neverResolves neverResolves
        before <- protectedStoreImage store
        entered <- newIORef False
        -- The probe is re-run inside the same entry that would take the mode.
        refused <-
            withHarnessRoot
                store
                project
                ProjectUp
                (harnessPreconditions project "/nonexistent-hostbootstrap-dir" (pure True))
                swept
                (\_ -> writeIORef entered True >> pure (Right ()))
        refused @?= Left (ModeHarnessRefused ProductionClusterRunning)
        readIORef entered >>= (@?= False)
        protectedStoreImage store >>= (@?= before)

nonAsciiRunIngressCase :: TestTree
nonAsciiRunIngressCase = testCase "snapshot inspection refuses a non-ASCII run at ingress" $
    withStore $ \store -> Fixture.withFixtureInstalledProject $ \project -> do
        before <- protectedStoreImage store
        inspected <- withProtectedEntry' store (\session -> inspectPlanSnapshot session project "ő-run")
        case inspected of
            Left failure -> failure @?= ModeInvalidIdentity "a run id may contain only ASCII alphanumerics and '-': ő-run"
            Right observed -> assertFailure ("a non-ASCII run reached snapshot inspection: " <> show observed)
        protectedStoreImage store >>= (@?= before)

nonAsciiCloseKeyIngressCase :: TestTree
nonAsciiCloseKeyIngressCase = testCase "invocation close keys refuse a non-ASCII character at ingress" $ do
    mkInvocationCloseKey "ő-close"
        @?= Left (ModeInvalidIdentity "an invocation close key may contain only alphanumerics, '-' and '.': ő-close")
    invocationCloseKeyText <$> mkInvocationCloseKey "A1-close.key" @?= Right "A1-close.key"

noncanonicalModeNumberCases :: TestTree
noncanonicalModeNumberCases =
    testGroup "noncanonical mode numbers refuse both public roots"
        [ malformedModeRecordCase label ("production\t" <> raw)
        | (label, raw) <-
            [ ("a negative epoch", "-1")
            , ("an explicit positive sign", "+1")
            , ("an epoch exceeding Word64", "18446744073709551617")
            , ("an epoch exceeding twenty digits", "100000000000000000000")
            , ("a parenthesized epoch", "(1)")
            , ("a hexadecimal epoch", "0x1")
            , ("an epoch with a leading zero", "01")
            , ("leading epoch whitespace", " 1")
            , ("trailing epoch whitespace", "1 ")
            , ("a trailing epoch newline", "1\n")
            ]
        ]

canonicalModeNumberCase :: TestTree
canonicalModeNumberCase = testCase "canonical mode epochs include zero and the maximum Word64" $
    forM_ ["0", "18446744073709551615"] $ \raw ->
        withStore $ \store -> Fixture.withFixtureInstalledProject $ \project -> do
            encodedProject <- expectRight (mkRecordName (installedProjectName project))
            key <- expectKey ("mode." <> encodedProject)
            _ <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session key ExpectAbsent ("production\t" <> raw))
            callbacks <- newIORef (0 :: Int)
            admitted <- withProductionRoot store project ProjectUp $ \_ -> do
                atomicModifyIORef' callbacks (\count -> (count + 1, ()))
                pure (Right ())
            admitted @?= Right ()
            readIORef callbacks >>= (@?= 1)

malformedUnboundLeaseNumberCase :: TestTree
malformedUnboundLeaseNumberCase = testCase "an unbound Production lease refuses a negative epoch without changing its record" $
    withStore $ \store -> Fixture.withFixtureInstalledProject $ \project -> do
        encodedProject <- expectRight (mkRecordName (installedProjectName project))
        key <- expectKey ("lease." <> encodedProject <> recordTupleSeparator <> "production")
        _ <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session key ExpectAbsent "unbound\t-1")
        observed <- expectRight =<< readModeRecord store key
        before <- maybe (assertFailure "the malformed lease fixture was not recorded") pure observed
        protectedRecordBytes before @?= "unbound\t-1"
        callbacks <- newIORef (0 :: Int)
        refused <- withProductionRoot store project ProjectUp $ \_ -> do
            atomicModifyIORef' callbacks (\count -> (count + 1, ()))
            pure (Right ())
        refused @?= Left (ModeMalformedRecord (recordKeyText key))
        readIORef callbacks >>= (@?= 0)
        afterObserved <- expectRight =<< readModeRecord store key
        after <- maybe (assertFailure "the refused root removed the malformed lease") pure afterObserved
        protectedRecordBytes after @?= protectedRecordBytes before
        protectedRecordVersion after @?= protectedRecordVersion before

durableFieldCodecCase :: TestTree
durableFieldCodecCase = testCase "durable field codecs preserve exact UTF-8 without Char8 conversion or trimming" $
    -- See DEVELOPMENT_PLAN/rationale.md#durable-record-fields-preserve-exact-utf-8.
    -- Writer evidence names its actual UTF-8 primitive, not an unexercised
    -- public Unicode writer. Decoder behavior also has public recovery cases.
    SourceGuard.withPackageSourceIn [] $ \packageRoot _ -> do
        description <- readFile (packageRoot </> "hostbootstrap-core.cabal")
        path <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Lifecycle.Mode"
        bytes <- ByteString.readFile path
        source <- either (assertFailure . show) (pure . Text.unpack) (TextEncoding.decodeUtf8' bytes)
        encoder <- expectRight (SourceGuard.haskellDefinitionTokens "encodeFields" source)
        decoder <- expectRight (SourceGuard.haskellDefinitionTokens "decodeFields" source)
        exact <- expectRight (SourceGuard.haskellDefinitionTokens "exactFields" source)
        assertBool "the durable field writer uses UTF-8" (SourceGuard.haskellTokens "TextEncoding.encodeUtf8" `isInfixOf` encoder)
        assertBool "the durable field reader decodes UTF-8 strictly" (any (SourceGuard.haskellTokens "TextEncoding.decodeUtf8'" `isInfixOf`) [decoder, exact])
        forM_
            [ "ByteStringChar8.pack", "ByteStringChar8.unpack"
            , "Data.ByteString.Char8.pack", "Data.ByteString.Char8.unpack"
            , "Text.strip", "Data.Text.strip"
            ]
            ( \forbidden ->
                assertBool
                    ("the private durable field codecs contain " <> forbidden)
                    (all (\definition -> not (SourceGuard.haskellTokens forbidden `isInfixOf` definition)) [encoder, decoder, exact])
            )

legacySnapshotRecordCase :: String -> ByteString.ByteString -> TestTree
legacySnapshotRecordCase label payload = testCase label $
    withStore $ \store -> Fixture.withFixtureInstalledProject $ \project -> do
        outcome <- withProductionRoot store project ProjectUp $ \root -> do
            let unbound = productionRootUnboundLease root
                run = unboundRunLeaseRunText unbound
            encodedProject <- expectRight (mkRecordName (installedProjectName project))
            encodedRun <- expectRight (mkRecordName run)
            key <- expectKey ("snapshot." <> encodedProject <> recordTupleSeparator <> encodedRun)
            _ <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session key ExpectAbsent payload)
            observed <- expectRight =<< readModeRecord store key
            record <- maybe (assertFailure "the legacy snapshot fixture was not recorded") pure observed
            protectedRecordBytes record @?= payload
            before <- protectedStoreImage store
            inspected <- withProtectedEntry' store (\session -> inspectPlanSnapshot session project run)
            inspected @?= Left (ModeMalformedRecord (recordKeyText key))
            protectedStoreImage store >>= (@?= before)
            callbacks <- newIORef (0 :: Int)
            verified <- verifyPlanSnapshot unbound $ \_ -> do
                atomicModifyIORef' callbacks (\count -> (count + 1, ()))
                pure (Right ())
            verified @?= Left (ModeMalformedRecord (recordKeyText key))
            readIORef callbacks >>= (@?= 0)
            protectedStoreImage store >>= (@?= before)
            pure (Right ())
        outcome @?= Right ()

absentCanonicalMaterialCase :: TestTree
absentCanonicalMaterialCase = testCase "a framed snapshot without canonical material remains generically readable" $
    withStore $ \store -> Fixture.withFixtureInstalledProject $ \project -> do
        outcome <- withProductionRoot store project ProjectUp $ \root -> do
            let unbound = productionRootUnboundLease root
                run = unboundRunLeaseRunText unbound
                field bytes = Builder.word64BE (fromIntegral (ByteString.length bytes)) <> Builder.byteString bytes
                payload = LazyByteString.toStrict . Builder.toLazyByteString $
                    Builder.byteString "HOSTBOOTSTRAP-SNAPSHOT"
                        <> Builder.word64BE 1
                        <> Builder.word64BE 1
                        <> field "compat-spec"
                        <> field "compat-plan"
                        <> Builder.word8 0
            encodedProject <- expectRight (mkRecordName (installedProjectName project))
            encodedRun <- expectRight (mkRecordName run)
            key <- expectKey ("snapshot." <> encodedProject <> recordTupleSeparator <> encodedRun)
            _ <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session key ExpectAbsent payload)
            observed <- expectRight =<< readModeRecord store key
            record <- maybe (assertFailure "the tag-zero snapshot fixture was not recorded") pure observed
            protectedRecordBytes record @?= payload
            before <- protectedStoreImage store
            inspected <- expectRight =<< withProtectedEntry' store (\session -> inspectPlanSnapshot session project run)
            planSnapshotViewRevision inspected @?= 1
            planSnapshotViewSpecDigest inspected @?= "compat-spec"
            planSnapshotViewPlanDigest inspected @?= "compat-plan"
            planSnapshotViewConfigDigest inspected @?= Nothing
            planSnapshotViewCanonicalBytes inspected @?= Nothing
            protectedStoreImage store >>= (@?= before)
            callbacks <- newIORef (0 :: Int)
            verified <- verifyPlanSnapshot unbound $ \snapshot -> do
                atomicModifyIORef' callbacks (\count -> (count + 1, ()))
                pure (Right (planSnapshotRevision snapshot, planSnapshotSpecDigest snapshot, planSnapshotPlanDigest snapshot, planSnapshotConfigDigest snapshot, planSnapshotCanonicalBytes snapshot))
            verified @?= Right (1, "compat-spec", "compat-plan", Nothing, Nothing)
            readIORef callbacks >>= (@?= 1)
            readModeRecord store key >>= (@?= Right (Just record))
            protectedStoreImage store >>= (@?= before)
            pure (Right ())
        outcome @?= Right ()

snapshotTextBoundPayload :: Int -> ByteString.ByteString
snapshotTextBoundPayload specBytes =
    LazyByteString.toStrict . Builder.toLazyByteString $
        Builder.byteString "HOSTBOOTSTRAP-SNAPSHOT"
            <> Builder.word64BE 1
            <> Builder.word64BE 1
            <> field (ByteString.replicate specBytes 0x73)
            <> field "p"
            <> Builder.word8 0
  where
    field bytes = Builder.word64BE (fromIntegral (ByteString.length bytes)) <> Builder.byteString bytes

snapshotTextAtBoundCase :: TestTree
snapshotTextAtBoundCase = testCase "a canonical snapshot text frame at the 1048576-byte bound is readable" $
    withStore $ \store -> Fixture.withFixtureInstalledProject $ \project -> do
        outcome <- withProductionRoot store project ProjectUp $ \root -> do
            let unbound = productionRootUnboundLease root
                run = unboundRunLeaseRunText unbound
                payload = snapshotTextBoundPayload 1048576
            encodedProject <- expectRight (mkRecordName (installedProjectName project))
            encodedRun <- expectRight (mkRecordName run)
            key <- expectKey ("snapshot." <> encodedProject <> recordTupleSeparator <> encodedRun)
            _ <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session key ExpectAbsent payload)
            observed <- expectRight =<< readModeRecord store key
            record <- maybe (assertFailure "the text-bound snapshot fixture was not recorded") pure observed
            protectedRecordBytes record @?= payload
            before <- protectedStoreImage store
            callbacks <- newIORef (0 :: Int)
            verified <- verifyPlanSnapshot unbound $ \snapshot -> do
                atomicModifyIORef' callbacks (\count -> (count + 1, ()))
                let spec = planSnapshotSpecDigest snapshot
                pure
                    ( Right
                        ( planSnapshotRevision snapshot
                        , Text.length spec
                        , Text.all (== 's') spec
                        , planSnapshotPlanDigest snapshot
                        , planSnapshotConfigDigest snapshot
                        , planSnapshotCanonicalBytes snapshot
                        )
                    )
            verified @?= Right (1, 1048576, True, "p", Nothing, Nothing)
            readIORef callbacks >>= (@?= 1)
            readModeRecord store key >>= (@?= Right (Just record))
            protectedStoreImage store >>= (@?= before)
            pure (Right ())
        outcome @?= Right ()

canonicalSnapshotBoundaryCase :: TestTree
canonicalSnapshotBoundaryCase = testCase "the library has one canonical snapshot writer and no alternate snapshot decoder" $
    -- See DEVELOPMENT_PLAN/rationale.md#snapshot-writers-consume-canonical-plans.
    -- A removed definition is held across every library unit, rather than by
    -- importing a name that no longer exists as a constructor-boundary fixture.
    SourceGuard.withPackageSourceIn [] $ \packageRoot _ -> do
        description <- readFile (packageRoot </> "hostbootstrap-core.cabal")
        sources <- SourceGuard.readLibrarySources packageRoot description
        forM_ sources $ \(name, _, source) -> do
            definitions <- expectRight (SourceGuard.haskellDefinitionNames source)
            -- Implicit exports expose only declarations, already checked here.
            let exports = maybe [] id (SourceGuard.moduleExportTokens name source)
            forM_ ["persistPlanSnapshot", "decodeLegacySnapshotRecord"] $ \removed -> do
                assertBool (name <> " defines " <> removed) (removed `notElem` definitions)
                assertBool (name <> " exports " <> removed) (removed `notElem` exports)

productionLeaseStateRefusalCase :: String -> ProjectVerb verb -> ByteString.ByteString -> Text -> TestTree
productionLeaseStateRefusalCase label verb payload state = testCase label $
    withStore $ \store -> Fixture.withFixtureInstalledProject $ \project -> do
        -- These valid wire inputs exercise classification, not the execution of
        -- a migration or a closing transition.
        encodedProject <- expectRight (mkRecordName (installedProjectName project))
        key <- expectKey ("lease." <> encodedProject <> recordTupleSeparator <> "production")
        _ <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session key ExpectAbsent payload)
        before <- protectedStoreImage store
        entries <- newIORef (0 :: Int)
        refused <- withProductionRoot store project verb $ \_ -> do
            atomicModifyIORef' entries (\count -> (count + 1, ()))
            pure (Right ())
        refused @?= Left (ModeLeaseNotBindable "production" state)
        readIORef entries >>= (@?= 0)
        protectedStoreImage store >>= (@?= before)

closeProductionPreEffect :: ProtectedStore -> InstalledProjectIdentity projectId -> IO Word64
closeProductionPreEffect store project = do
    closed <- withProductionRoot store project ProjectUp $ \root -> do
        authorization <- expectRight =<< authorizeProductionPreEffect root
        released <- withProtectedEntry' store (\session -> releaseProductionMode session project authorization)
        released @?= Right ()
        pure (Right (brokerEpochWord (projectModeLeaseEpoch (productionRootModeLease root))))
    expectRight closed

closedProductionUpCase :: TestTree
closedProductionUpCase = testCase "a genuinely closed Production run can rearm through Up" $
    withStore $ \store -> Fixture.withFixtureInstalledProject $ \project -> do
        oldEpoch <- closeProductionPreEffect store project
        encodedProject <- expectRight (mkRecordName (installedProjectName project))
        leaseKey <- expectKey ("lease." <> encodedProject <> recordTupleSeparator <> "production")
        modeKey <- expectKey ("mode." <> encodedProject)
        profileKey <- expectKey ("profile." <> encodedProject <> recordTupleSeparator <> "production")
        beforeObserved <- expectRight =<< readModeRecord store leaseKey
        before <- maybe (assertFailure "the closed Production lease is missing") pure beforeObserved
        protectedRecordBytes before @?= "closed\t" <> ByteStringChar8.pack (show oldEpoch)
        readModeRecord store modeKey >>= (@?= Right Nothing)
        entries <- newIORef (0 :: Int)
        rearmed <- withProductionRoot store project ProjectUp $ \root -> do
            atomicModifyIORef' entries (\count -> (count + 1, ()))
            projectModeLeaseName (productionRootModeLease root) @?= "production"
            unboundRunLeaseRunText (productionRootUnboundLease root) @?= "production"
            pure (Right (brokerEpochWord (projectModeLeaseEpoch (productionRootModeLease root))))
        newEpoch <- expectRight rearmed
        readIORef entries >>= (@?= 1)
        assertBool "rearming did not allocate a fresh epoch" (newEpoch > oldEpoch)
        afterObserved <- expectRight =<< readModeRecord store leaseKey
        after <- maybe (assertFailure "the rearmed Production lease is missing") pure afterObserved
        protectedRecordBytes after @?= "unbound\t" <> ByteStringChar8.pack (show newEpoch)
        modeObserved <- expectRight =<< readModeRecord store modeKey
        mode <- maybe (assertFailure "the rearmed Production mode is missing") pure modeObserved
        protectedRecordBytes mode @?= "production\t" <> ByteStringChar8.pack (show newEpoch)
        profileObserved <- expectRight =<< readModeRecord store profileKey
        profile <- maybe (assertFailure "the rearmed Production profile is missing") pure profileObserved
        protectedRecordBytes profile
            @?= "available\t" <> ByteStringChar8.pack (show newEpoch)
                <> "\t" <> ByteStringChar8.pack (show (recordVersionWord (protectedRecordVersion after)))

harnessBeforeClosedProductionCase :: TestTree
harnessBeforeClosedProductionCase = testCase "a live Harness takes priority over the older closed Production lease" $
    withStore $ \store -> Fixture.withFixtureInstalledProject $ \project -> do
        oldEpoch <- closeProductionPreEffect store project
        encodedProject <- expectRight (mkRecordName (installedProjectName project))
        key <- expectKey ("lease." <> encodedProject <> recordTupleSeparator <> "production")
        outcome <- withFreshHarnessRoot store project $ \root -> do
            observed <- expectRight =<< readModeRecord store key
            record <- maybe (assertFailure "the older closed Production lease is missing") pure observed
            protectedRecordBytes record @?= "closed\t" <> ByteStringChar8.pack (show oldEpoch)
            entries <- newIORef (0 :: Int)
            let assertModePriority :: forall verb. ProjectVerb verb -> IO ()
                assertModePriority verb = do
                    before <- protectedStoreImage store
                    refused <- withProductionRoot store project verb $ \_ -> do
                        atomicModifyIORef' entries (\count -> (count + 1, ()))
                        pure (Right ())
                    refused @?= Left (ModeHeldByAnother ("harness:" <> runIdText (harnessRootRunId root)) "production")
                    readIORef entries >>= (@?= 0)
                    protectedStoreImage store >>= (@?= before)
            assertModePriority ProjectDown
            assertModePriority ProjectDestroy
            pure (Right ())
        outcome @?= Right ()

data ProfileLeaseMutation = BindProfileLease | CloseProfileLease | ReversionProfileLease

profileLeaseRefusalCases :: [TestTree]
profileLeaseRefusalCases = concat
    [ [ productionCase label mutation diagnostic, harnessCase label mutation diagnostic ]
    | (label, mutation, diagnostic) <-
        [ ("a genuinely bound lease", BindProfileLease, "the lifecycle profile lease is bound, not unbound")
        , ("a closed lease", CloseProfileLease, "the lifecycle profile lease is closed, not unbound")
        , ("a re-versioned unbound lease", ReversionProfileLease, "the lifecycle profile lease record version does not match the unbound lease")
        ]
    ]
  where
    productionCase label mutation diagnostic = testCase ("a Production profile refuses " <> label <> " without consuming its slot") $
        withCanonicalSnapshotStore $ \canonical _planDigest store -> Fixture.withFixtureInstalledProject $ \project -> do
            outcome <- withProductionRoot store project ProjectUp $ \root -> do
                let mode = productionRootModeLease root
                    unbound = productionRootUnboundLease root
                assertProfileLeaseRefusal canonical store (installedProjectName project) (brokerEpochWord (projectModeLeaseEpoch mode)) unbound mutation diagnostic $
                    \action -> withProductionLifecycleProfile (rootScopeAuthority (productionRootAuthority root)) (productionActiveMode mode) unbound (const action)
                pure (Right ())
            outcome @?= Right ()
    harnessCase label mutation diagnostic = testCase ("a Harness profile refuses " <> label <> " without consuming its slot") $
        withCanonicalSnapshotStore $ \canonical _planDigest store -> Fixture.withFixtureInstalledProject $ \project -> do
            outcome <- withFreshHarnessRoot store project $ \root -> do
                let mode = harnessRootModeLease root
                    unbound = harnessRootUnboundLease root
                assertProfileLeaseRefusal canonical store (installedProjectName project) (brokerEpochWord (projectModeLeaseEpoch mode)) unbound mutation diagnostic $
                    \action -> withHarnessLifecycleProfile (rootScopeAuthority (harnessRootAuthority root)) (harnessRootHarnessAuthority root) (harnessRootRunId root) (harnessActiveMode mode) unbound (const action)
                pure (Right ())
            outcome @?= Right ()

assertProfileLeaseRefusal ::
    CanonicalPlanSnapshot ->
    ProtectedStore -> Text -> Word64 -> UnboundRunLease scope brokerGeneration ->
    ProfileLeaseMutation -> Text ->
    (IO () -> IO (Either AuthorityError (IO ()))) -> IO ()
assertProfileLeaseRefusal canonical store project epoch unbound mutation diagnostic open = do
    let planDigest = canonicalPlanSnapshotDigest canonical
    encodedProject <- expectRight (mkRecordName project)
    encodedRun <- expectRight (mkRecordName (unboundRunLeaseRunText unbound))
    leaseKey <- expectKey ("lease." <> encodedProject <> recordTupleSeparator <> encodedRun)
    slotKey <- expectKey ("profile." <> encodedProject <> recordTupleSeparator <> encodedRun)
    lease <- profileFixtureRecord store leaseKey
    slot <- profileFixtureRecord store slotKey
    let fields = TextEncoding.encodeUtf8 . Text.intercalate "\t"
        epochText = Text.pack (show epoch)
        leaseVersion = protectedRecordVersion lease
        available = fields ["available", epochText, Text.pack (show (recordVersionWord leaseVersion))]
    protectedRecordBytes lease @?= fields ["unbound", epochText]
    protectedRecordBytes slot @?= available
    case mutation of
        BindProfileLease -> do
            _ <- expectRight =<< persistCanonicalPlanSnapshot unbound 1 canonical
            bound <- verifyPlanSnapshot unbound $ \snapshot -> do
                _ <- expectRight =<< bindRunLease unbound snapshot (\_ -> pure ())
                pure (Right ())
            bound @?= Right ()
        CloseProfileLease -> do
            _ <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session leaseKey (ExpectVersion leaseVersion) (fields ["closed", epochText]))
            pure ()
        ReversionProfileLease -> do
            _ <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session leaseKey (ExpectVersion leaseVersion) (protectedRecordBytes lease))
            pure ()
    changed <- profileFixtureRecord store leaseKey
    assertBool "the lease mutation did not advance its record version" (recordVersionWord (protectedRecordVersion changed) > recordVersionWord leaseVersion)
    protectedRecordBytes changed @?= case mutation of
        BindProfileLease -> fields ["bound", epochText, canonicalPlanSnapshotSpecDigest canonical, planDigest]
        CloseProfileLease -> fields ["closed", epochText]
        ReversionProfileLease -> protectedRecordBytes lease
    profileFixtureRecord store slotKey >>= (@?= slot)
    before <- protectedStoreImage store
    entries <- newIORef (0 :: Int)
    opened <- open (atomicModifyIORef' entries (\count -> (count + 1, ())))
    -- A public profile callback is pure and may return IO. Execute any Right
    -- action so a mistaken admission cannot pass a zero-callback assertion.
    executed <- traverse id opened
    executed @?= Left (AuthorityMalformedBinding diagnostic)
    readIORef entries >>= (@?= 0)
    after <- profileFixtureRecord store slotKey
    protectedRecordBytes after @?= available
    protectedRecordVersion after @?= protectedRecordVersion slot
    protectedStoreImage store >>= (@?= before)

profileFixtureRecord :: ProtectedStore -> RecordKey -> IO ProtectedRecord
profileFixtureRecord store key = do
    observed <- expectRight =<< readModeRecord store key
    maybe (assertFailure ("missing profile fixture record: " <> Text.unpack (recordKeyText key))) pure observed

pendingDestroyProfileCase :: TestTree
pendingDestroyProfileCase = testCase "a recognized Pending Destroy intent refuses a profile and every ordinary root while its matching Terminal permits one" $
    withCanonicalSnapshotStore $ \canonical planDigest store -> Fixture.withFixtureInstalledProject $ \project -> do
        swept <- expectRight =<< recoverAbandonedHarnessRuns store project neverResolves neverResolves
        outcome <- withProductionRoot store project ProjectUp $ \root -> do
            let mode = productionRootModeLease root
                unbound = productionRootUnboundLease root
                epoch = brokerEpochWord (projectModeLeaseEpoch mode)
                text = TextEncoding.encodeUtf8
                word :: Word64 -> ByteString.ByteString
                word = text . Text.pack . show
                fields = text . Text.intercalate "\t"
                open consume = withProductionLifecycleProfile (rootScopeAuthority (productionRootAuthority root)) (productionActiveMode mode) unbound consume
            encodedProject <- expectRight (mkRecordName (installedProjectName project))
            modeKey <- expectKey ("mode." <> encodedProject)
            leaseKey <- expectKey ("lease." <> encodedProject <> recordTupleSeparator <> "production")
            slotKey <- expectKey ("profile." <> encodedProject <> recordTupleSeparator <> "production")
            intentKey <- expectKey ("reverse-root." <> encodedProject <> ".production")
            acquisitionKey <- expectKey "fixture.profile-acquisition"
            cursorKey <- expectKey "fixture.profile-cursor"
            -- These two ordinary records supply live key/version/byte inputs.
            -- They are not acquisition/cursor authority or a reverse lifecycle.
            _ <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session acquisitionKey ExpectAbsent "ordinary acquisition fixture")
            _ <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session cursorKey ExpectAbsent "ordinary cursor fixture")
            acquisition <- profileFixtureRecord store acquisitionKey
            cursor <- profileFixtureRecord store cursorKey
            modeRecord <- profileFixtureRecord store modeKey
            lease <- profileFixtureRecord store leaseKey
            slot <- profileFixtureRecord store slotKey
            let leaseVersion = recordVersionWord (protectedRecordVersion lease)
                available = fields ["available", Text.pack (show epoch), Text.pack (show leaseVersion)]
                common =
                    [ text (installedProjectName project)
                    , text (protectedStoreIdentityText (protectedStoreIdentity store))
                    , "production"
                    , word 1
                    , text (canonicalPlanSnapshotSpecDigest canonical)
                    , text (canonicalPlanSnapshotConfigDigest canonical)
                    , text planDigest
                    , canonicalPlanSnapshotBytes canonical
                    , word epoch
                    , text (recordKeyText acquisitionKey)
                    , word (recordVersionWord (protectedRecordVersion acquisition))
                    , protectedRecordBytes acquisition
                    , text (recordKeyText cursorKey)
                    , word (recordVersionWord (protectedRecordVersion cursor))
                    , protectedRecordBytes cursor
                    , "host"
                    , word 0
                    , word (recordVersionWord (protectedRecordVersion modeRecord))
                    , protectedRecordBytes modeRecord
                    , word leaseVersion
                    , protectedRecordBytes lease
                    ]
                target = epoch + 1
                pendingFields = ["pending", "destroy"] <> common
                terminalFields = ["terminal", "destroy"] <> common <>
                    [ word target
                    , word (recordVersionWord (protectedRecordVersion modeRecord) + 1)
                    , fields ["production", Text.pack (show target)]
                    , word (leaseVersion + 1)
                    , fields ["bound", Text.pack (show target), canonicalPlanSnapshotSpecDigest canonical, planDigest]
                    ]
            unboundRunLeaseRunText unbound @?= "production"
            protectedRecordBytes slot @?= available
            length pendingFields @?= 23
            length terminalFields @?= 28
            pendingVersion <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session intentKey ExpectAbsent (profileIntentFrame pendingFields))
            beforePending <- protectedStoreImage store
            entries <- newIORef (0 :: Int)
            pending <- open (const (atomicModifyIORef' entries (\count -> (count + 1, ()))))
            executed <- traverse id pending
            let reason = "ordinary lifecycle admission is unavailable: " <> modeErrorMessage ModeReverseRootInProgress
            executed @?= Left (AuthorityMalformedBinding reason)
            assertBool "the refusal lost the reverse-root cause" ("a durable reverse-root intent owns ordinary lifecycle admission" `Text.isInfixOf` reason)
            readIORef entries >>= (@?= 0)
            profileFixtureRecord store slotKey >>= (@?= slot)
            protectedStoreImage store >>= (@?= beforePending)
            let intentName = recordKeyText intentKey
                swapIntent version bytes =
                    expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session intentKey (ExpectVersion version) bytes)
                assertOrdinaryRootsRefuse expected = do
                    entered <- newIORef (0 :: Int)
                    let enter _ = atomicModifyIORef' entered (\count -> (count + 1, ())) >> pure (Right ())
                    before <- protectedStoreImage store
                    production <- withProductionRoot store project ProjectUp enter
                    production @?= Left expected
                    harness <- withHarnessRoot store project ProjectUp (satisfiedPreconditions project) swept enter
                    harness @?= Left expected
                    readIORef entered >>= (@?= 0)
                    protectedStoreImage store >>= (@?= before)
            -- The recognized Pending row is exclusive: neither ordinary root
            -- runs its body and no record changes.
            assertOrdinaryRootsRefuse ModeReverseRootInProgress
            -- Bytes that are not the canonical encoding are malformed, not
            -- in progress: one trailing byte, and a field count over the bound.
            trailingVersion <- swapIntent pendingVersion (profileIntentFrame pendingFields <> "x")
            assertOrdinaryRootsRefuse (ModeMalformedRecord intentName)
            overBoundVersion <- swapIntent trailingVersion (profileIntentFrame (pendingFields <> replicate 10 "extra"))
            assertOrdinaryRootsRefuse (ModeMalformedRecord intentName)
            restoredVersion <- swapIntent overBoundVersion (profileIntentFrame pendingFields)
            assertOrdinaryRootsRefuse ModeReverseRootInProgress
            -- The same common fields must be recognized as Terminal. Without
            -- this control, malformed bytes could satisfy the Pending refusal.
            _ <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session intentKey (ExpectVersion restoredVersion) (profileIntentFrame terminalFields))
            beforeTerminal <- protectedStoreImage store
            terminal <- open $ \profile -> do
                lifecycleProfileName profile @?= "production"
                lifecycleProfileEpoch profile @?= epoch
                atomicModifyIORef' entries (\count -> (count + 1, ()))
            completed <- traverse id terminal
            completed @?= Right ()
            readIORef entries >>= (@?= 1)
            consumed <- profileFixtureRecord store slotKey
            protectedRecordBytes consumed @?= fields ["consumed", Text.pack (show epoch), Text.pack (show leaseVersion)]
            assertBool "the profile slot was not consumed by CAS" (recordVersionWord (protectedRecordVersion consumed) > recordVersionWord (protectedRecordVersion slot))
            afterTerminal <- protectedStoreImage store
            let withoutSlot = filter (\(key, _, _) -> key /= recordKeyText slotKey)
            withoutSlot afterTerminal @?= withoutSlot beforeTerminal
            pure (Right ())
        outcome @?= Right ()

profileIntentFrame :: [ByteString.ByteString] -> ByteString.ByteString
profileIntentFrame values = LazyByteString.toStrict . Builder.toLazyByteString $
    Builder.byteString "HOSTBOOTSTRAP-REVERSE-ROOT"
        <> Builder.word64BE 1
        <> Builder.word64BE (fromIntegral (length values))
        <> foldMap (\bytes -> Builder.word64BE (fromIntegral (ByteString.length bytes)) <> Builder.byteString bytes) values

-- The reverse-root intent codec is pure: its value-level promises need no store.
reverseRootIntentCodecCase :: TestTree
reverseRootIntentCodecCase = testCase "the reverse-root intent codec round-trips only its exact canonical bytes" $ do
    acquisitionKey <- expectKey "acquisition.codec-fixture"
    cursorKey <- expectKey "cursor.codec-fixture"
    let values =
            ( "project" :: Text
            , "store" :: Text
            , "production" :: Text
            , 1 :: Word64
            , "spec" :: Text
            , "config" :: Text
            , "plan" :: Text
            , "canonical" :: ByteString.ByteString
            , 3 :: Word64
            , acquisitionKey
            , 1 :: Word64
            , "acquisition" :: ByteString.ByteString
            , cursorKey
            , 1 :: Word64
            , "cursor" :: ByteString.ByteString
            , "host" :: Text
            , 0 :: Word64
            , 1 :: Word64
            , "mode" :: ByteString.ByteString
            , 1 :: Word64
            , "lease" :: ByteString.ByteString
            )
        pendingDown = encodeReverseRootIntent (ReverseRootDownPending values :: ReverseRootIntent () () VerbDown)
        downs =
            [ pendingDown
            , encodeReverseRootIntent (ReverseRootDownCommitted values 4 2 "mode" 2 "lease" :: ReverseRootIntent () () VerbDown)
            , encodeReverseRootIntent (ReverseRootDownTerminal values 4 2 "mode" 2 "lease" :: ReverseRootIntent () () VerbDown)
            ]
        destroys =
            [ encodeReverseRootIntent (ReverseRootDestroyPending values :: ReverseRootIntent () () VerbDestroy)
            , encodeReverseRootIntent (ReverseRootDestroyCommitted values 4 2 "mode" 2 "lease" :: ReverseRootIntent () () VerbDestroy)
            , encodeReverseRootIntent (ReverseRootDestroyTerminal values 4 2 "mode" 2 "lease" :: ReverseRootIntent () () VerbDestroy)
            ]
        roundTripsDown bytes = fmap encodeReverseRootIntent (decodeReverseRootIntent ProjectDown bytes :: Maybe (ReverseRootIntent () () VerbDown)) == Just bytes
        roundTripsDestroy bytes = fmap encodeReverseRootIntent (decodeReverseRootIntent ProjectDestroy bytes :: Maybe (ReverseRootIntent () () VerbDestroy)) == Just bytes
        refusesDown bytes = null (decodeReverseRootIntent ProjectDown bytes :: Maybe (ReverseRootIntent () () VerbDown))
        refusesDestroy bytes = null (decodeReverseRootIntent ProjectDestroy bytes :: Maybe (ReverseRootIntent () () VerbDestroy))
        refusesUp bytes = null (decodeReverseRootIntent ProjectUp bytes :: Maybe (ReverseRootIntent () () VerbUp))
    assertBool "a canonical Down Pending, Committed, and Terminal value round-trips" (all roundTripsDown downs)
    assertBool "a canonical Destroy Pending, Committed, and Terminal value round-trips" (all roundTripsDestroy destroys)
    assertBool "a Down row is not a Destroy row" (all refusesDestroy downs)
    assertBool "a Destroy row is not a Down row" (all refusesDown destroys)
    assertBool "no row decodes as Up" (all refusesUp (downs <> destroys))
    assertBool "one trailing byte refuses" (all (refusesDown . (<> "x")) downs && all (refusesDestroy . (<> "x")) destroys)
    assertBool "a truncated row refuses" (all (refusesDown . ByteString.init) downs)
    let frameOf fieldCount = profileIntentFrame (["pending", "down"] <> replicate (fieldCount - 2) "x")
    assertBool "a field count one above the codec's bound refuses" (refusesDown (frameOf 33))
    assertBool "a well-framed row that is not the canonical Pending shape refuses" (refusesDown (frameOf 23))
    assertBool "a future wire version refuses" $
        refusesDown (ByteString.take 26 pendingDown <> LazyByteString.toStrict (Builder.toLazyByteString (Builder.word64BE 2)) <> ByteString.drop 34 pendingDown)

modeCases :: [TestTree]
modeCases =
    [ reverseRootIntentCodecCase
    , encodedInstalledIdentityCase
    , asciiRunRecoveryCase
    , malformedUnicodeRunCase
    , malformedModeRecordCase
        "a malformed mode payload refuses both public roots without changing its record"
        "not-a-mode"
    , malformedModeRecordCase
        "a 49-character harness run refuses both public roots without changing its record"
        ("harness\t1\t" <> ByteStringChar8.replicate 49 'A')
    , productionClusterRefusesHarnessCase
    , nonAsciiRunIngressCase
    , nonAsciiCloseKeyIngressCase
    , noncanonicalModeNumberCases
    , canonicalModeNumberCase
    , malformedUnboundLeaseNumberCase
    , durableFieldCodecCase
    , legacySnapshotRecordCase
        "inspection and verification refuse an ordinary tab-separated snapshot"
        "1\tspec-1\tplan-1"
    , legacySnapshotRecordCase
        "inspection and verification refuse an overflowing tab-separated snapshot revision"
        "18446744073709551617\tspec-1\tplan-1"
    , absentCanonicalMaterialCase
    , canonicalSnapshotBoundaryCase
    , productionLeaseStateRefusalCase
        "a closed Production lease refuses Down without changing any record"
        ProjectDown "closed\t1" "closed"
    , productionLeaseStateRefusalCase
        "a closed Production lease refuses Destroy without changing any record"
        ProjectDestroy "closed\t1" "closed"
    , productionLeaseStateRefusalCase
        "a frozen Production lease refuses fresh Up without changing any record"
        ProjectUp "frozen\t1\tmigration-key\tset-digest\told-spec\told-plan\tnew-spec\tnew-plan" "frozen"
    , productionLeaseStateRefusalCase
        "a migrated Production lease refuses fresh Up without changing any record"
        ProjectUp "migrated\t1\tmigration-key\tset-digest\told-spec\told-plan\tnew-spec\tnew-plan" "migrated-bound"
    , closedProductionUpCase
    , harnessBeforeClosedProductionCase
    , testGroup "lifecycle profiles require their exact live unbound lease" profileLeaseRefusalCases
    , pendingDestroyProfileCase
    , noncanonicalRunRecoveryCase
    , productionCloseRecoveryCase 0 True
    , productionCloseRecoveryCase 0 False
    , productionCloseRecoveryCase 1 True
    , productionCloseRecoveryCase 1 False
    , productionCloseRecoveryCase 2 True
    , productionCloseRecoveryCase 2 False
    , productionCloseRecoveryCase 3 True
    , productionCloseRecoveryCase 3 False
    , productionReopenRecoveryCase 0
    , productionReopenRecoveryCase 1
    , testCase "pre-effect Production closure refuses another protected store" $
        withStore $ \firstStore -> withStore $ \secondStore ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <- withProductionRoot firstStore project ProjectUp $ \root -> do
                    authorization <- authorizeProductionPreEffect root >>= either (assertFailure . show) pure
                    withProtectedEntry' secondStore $ \session -> do
                        before <- listProtectedRecords session
                        result <- releaseProductionMode session project authorization
                        case result of
                            Left (ModeEvidenceMismatch _ _ _) -> pure ()
                            other -> assertFailure ("expected store substitution refusal, got " <> show other)
                        after <- listProtectedRecords session
                        after @?= before
                        pure (Right ())
                outcome @?= Right ()
    , testCase "the Production bracket closes a true pre-effect exception" $
        withStore $ \store -> Fixture.withFixtureInstalledProject $ \project -> do
            outcome <- try (withProductionRoot store project ProjectUp (\_ -> throwIO (userError "pre-effect fixture"))) :: IO (Either IOException (Either ModeError ()))
            case outcome of
                Left failure -> ioeGetErrorString failure @?= "pre-effect fixture"
                Right other -> assertFailure ("expected the original exception, got " <> show other)
            checked <- withProtectedEntry' store $ \session -> do
                key <- either (assertFailure . show) pure (mkRecordKey ("mode." <> installedProjectName project))
                readProtectedRecord session key >>= (@?= Right Nothing)
                pure (Right ())
            checked @?= Right ()
    , testCase "a failed pre-effect release reaches the caller beside the failure that caused it" $
        withStore $ \store -> Fixture.withFixtureInstalledProject $ \project -> do
            outcome <- withProductionRoot store project ProjectUp $ \_ -> do
                -- Losing the mode record makes the bracket's own pre-effect release refuse.
                modeKey <- either (assertFailure . show) pure (mkRecordKey ("mode." <> installedProjectName project))
                _ <- withProtectedEntry' store $ \session -> do
                    held <- expectRight =<< readProtectedRecord session modeKey
                    record <- maybe (assertFailure "the mode record was not held") pure held
                    _ <- expectRight =<< compareAndDeleteProtectedRecord session modeKey (ExpectVersion (protectedRecordVersion record))
                    pure (Right ())
                pure (Left (ModeMalformedRecord "callback failure") :: Either ModeError ())
            case outcome of
                Left (ModeEvidenceMismatch subject expected _) -> do
                    subject @?= "Production pre-effect release after a failed invocation"
                    expected @?= Text.pack (show (ModeMalformedRecord "callback failure"))
                other -> assertFailure ("expected the release failure beside the original, got " <> show other)
    , testCase "production takes the mode and retains it across a second entry" $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                encodedProject <- expectRight (mkRecordName (installedProjectName project))
                key <- expectKey ("mode." <> encodedProject)
                let assertProductionRecord epoch = do
                        observed <- expectRight =<< readModeRecord store key
                        record <- maybe (assertFailure "Production mode was released after root entry") pure observed
                        protectedRecordBytes record @?= "production\t" <> ByteStringChar8.pack (show epoch)
                first <-
                    withProductionRoot store project ProjectUp $ \root -> do
                        let lease = productionRootModeLease root
                        pure (Right (projectModeLeaseName lease, brokerEpochWord (projectModeLeaseEpoch lease)))
                (firstName, firstEpoch) <- expectRight first
                firstName @?= "production"
                assertProductionRecord firstEpoch
                again <-
                    withProductionRoot store project ProjectDown $ \root -> do
                        let lease = productionRootModeLease root
                        pure (Right (projectModeLeaseName lease, brokerEpochWord (projectModeLeaseEpoch lease)))
                (secondName, secondEpoch) <- expectRight again
                secondName @?= "production"
                assertProductionRecord secondEpoch
    , testCase "a mismatched mode cannot reach the harness planner or snapshot write" $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                production <-
                    withProductionRoot store project ProjectUp $ \_ -> pure (Right ())
                production @?= Right ()
                swept <- recoverAbandonedHarnessRuns store project neverResolves neverResolves
                case swept of
                    Left failure -> assertFailure (show failure)
                    Right proof -> do
                        outcome <-
                            withHarnessRoot
                                store
                                project
                                ProjectUp
                                (satisfiedPreconditions project)
                                proof
                                ( \_ ->
                                    assertFailure "the mismatched mode reached the harness planner" ::
                                        IO (Either ModeError ())
                                )
                        case outcome of
                            Left (ModeHeldByAnother held requested) -> do
                                held @?= "production"
                                assertBool
                                    "the requested mode is the harness run"
                                    ("harness:" `isPrefix` requested)
                            other ->
                                assertFailure ("expected a mode conflict, got " <> show other)
                        snapshots <-
                            withProtectedEntry' store $ \session -> do
                                records <- listProtectedRecords session
                                pure $ case records of
                                    Left failure -> Left (ModeStoreFailure failure)
                                    Right keys ->
                                        Right
                                            ( filter
                                                ( ( ( "snapshot."
                                                        <> installedProjectName project
                                                        <> recordTupleSeparator
                                                    )
                                                        `Text.isPrefixOf`
                                                  )
                                                    . recordKeyText
                                                )
                                                keys
                                            )
                        snapshots @?= Right []
    , testCase "the harness bracket refuses when a production config exists" $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project ->
                withSystemTempDirectory "hostbootstrap-sibling" $ \siblingDirectory -> do
                    writeFile
                        ( siblingDirectory
                            </> Text.unpack (installedProjectName project) <> ".dhall"
                        )
                        "{=}"
                    swept <- recoverAbandonedHarnessRuns store project neverResolves neverResolves
                    proof <- either (assertFailure . show) pure swept
                    outcome <-
                        withHarnessRoot
                            store
                            project
                            ProjectUp
                            (harnessPreconditions project siblingDirectory (pure False))
                            proof
                            (\_ -> pure (Right ()))
                    case outcome of
                        Left (ModeHarnessRefused (ProductionConfigPresent _)) -> pure ()
                        other -> assertFailure ("expected a safety refusal, got " <> show other)
    , testCase "a lease cannot be bound without a persisted plan snapshot" $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <-
                    withProductionRoot store project ProjectUp $ \root ->
                        let unbound = productionRootUnboundLease root
                         in do
                                observed <- verifyPlanSnapshot unbound (\_ -> pure (Right ()))
                                case observed of
                                    Left (ModeSnapshotMissing named) -> do
                                        named @?= unboundRunLeaseRunText unbound
                                        pure (Right ())
                                    other ->
                                        assertFailure
                                            ("expected a missing snapshot, got " <> show other)
                outcome @?= Right ()
    , testCase "a fresh binding proves no recovery is owed" $
        withCanonicalSnapshotStore $ \canonical planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <-
                    withProductionRoot store project ProjectUp $ \root ->
                        withBoundSnapshot canonical root $ \snapshot -> do
                            observedDigest <-
                                expectRight
                                    =<< bindRunLease
                                        (productionRootUnboundLease root)
                                        snapshot
                                        ( \bound -> do
                                            _ <- expectRight (withProjectUpMigrationProfile (productionRootAuthority root) (productionRootModeLease root) bound snapshot)
                                            pure (boundRunLeasePlanDigest bound)
                                        )
                            pure (Right observedDigest)
                outcome @?= Right planDigest
    , testCase "a second Production root preserves an existing bound lease and snapshot" $
        withCanonicalSnapshotStore $ \canonical _planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                let runName = "production"
                leaseKey <-
                    expectKey
                        ( "lease."
                            <> installedProjectName project
                            <> recordTupleSeparator
                            <> runName
                        )
                snapshotKey <-
                    expectKey
                        ( "snapshot."
                            <> installedProjectName project
                            <> recordTupleSeparator
                            <> runName
                        )
                bound <-
                    withProductionRoot store project ProjectUp $ \root ->
                        withBoundSnapshot canonical root $ \snapshot -> do
                            _ <-
                                expectRight
                                    =<< bindRunLease
                                        (productionRootUnboundLease root)
                                        snapshot
                                        (\_ -> pure ())
                            pure (Right ())
                bound @?= Right ()
                beforeLeaseObserved <- expectRight =<< readModeRecord store leaseKey
                beforeLease <-
                    maybe (assertFailure "the bound Production lease disappeared") pure beforeLeaseObserved
                beforeSnapshotObserved <- expectRight =<< readModeRecord store snapshotKey
                beforeSnapshot <-
                    maybe (assertFailure "the Production snapshot disappeared") pure beforeSnapshotObserved
                entries <- newIORef (0 :: Int)
                beforeImage <- protectedStoreImage store
                refused <-
                    withProductionRoot store project ProjectUp $ \_ -> do
                        atomicModifyIORef' entries (\count -> (count + 1, ()))
                        pure (Right ())
                afterImage <- protectedStoreImage store
                case refused of
                    Left (ModeLeaseNotBindable run state) -> do
                        run @?= runName
                        state @?= "bound"
                    other ->
                        assertFailure
                            ("expected a bound-lease root refusal, got " <> show other)
                readIORef entries >>= (@?= 0)
                afterLeaseObserved <- expectRight =<< readModeRecord store leaseKey
                afterLease <-
                    maybe (assertFailure "the refused root removed the bound lease") pure afterLeaseObserved
                protectedRecordVersion afterLease @?= protectedRecordVersion beforeLease
                protectedRecordBytes afterLease @?= protectedRecordBytes beforeLease
                afterSnapshotObserved <- expectRight =<< readModeRecord store snapshotKey
                afterSnapshot <-
                    maybe (assertFailure "the refused root removed the snapshot") pure afterSnapshotObserved
                protectedRecordVersion afterSnapshot @?= protectedRecordVersion beforeSnapshot
                protectedRecordBytes afterSnapshot @?= protectedRecordBytes beforeSnapshot
                afterImage @?= beforeImage
    , testCase "a Production root preserves and refuses a malformed lease record" $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                leaseKey <-
                    expectKey
                        ( "lease."
                            <> installedProjectName project
                            <> recordTupleSeparator <> "production"
                        )
                _ <-
                    expectRight
                        =<< withProtectedEntry'
                            store
                            ( \session -> do
                                written <-
                                    compareAndSwapProtectedRecord
                                        session
                                        leaseKey
                                        ExpectAbsent
                                        "not-a-lease"
                                pure
                                    ( either
                                        (Left . ModeStoreFailure)
                                        (const (Right ()))
                                        written
                                    )
                            )
                beforeObserved <- expectRight =<< readModeRecord store leaseKey
                before <-
                    maybe (assertFailure "the malformed Production lease disappeared") pure beforeObserved
                entries <- newIORef (0 :: Int)
                beforeImage <- protectedStoreImage store
                refused <-
                    withProductionRoot store project ProjectUp $ \_ -> do
                        atomicModifyIORef' entries (\count -> (count + 1, ()))
                        pure (Right ())
                afterImage <- protectedStoreImage store
                case refused of
                    Left (ModeMalformedRecord key) -> key @?= recordKeyText leaseKey
                    other ->
                        assertFailure
                            ("expected a malformed-lease root refusal, got " <> show other)
                readIORef entries >>= (@?= 0)
                afterObserved <- expectRight =<< readModeRecord store leaseKey
                after <-
                    maybe (assertFailure "the refused root removed the malformed lease") pure afterObserved
                protectedRecordVersion after @?= protectedRecordVersion before
                protectedRecordBytes after @?= protectedRecordBytes before
                afterImage @?= beforeImage
    , testCase "rebinding an already-bound lease is not a fresh transition" $
        withCanonicalSnapshotStore $ \canonical _planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <-
                    withProductionRoot store project ProjectUp $ \root ->
                        withBoundSnapshot canonical root $ \snapshot -> do
                            let unbound = productionRootUnboundLease root
                            first <- bindRunLease unbound snapshot (\_ -> pure ())
                            _ <- expectRight first
                            second <- bindRunLease unbound snapshot (\_ -> pure ())
                            case second of
                                Left conflict -> do
                                    leaseConflictMessage conflict @?= modeErrorMessage (ModeLeaseNotBindable "production" "bound")
                                    pure (Right ())
                                Right () -> assertFailure "the second binding must not be fresh"
                outcome @?= Right ()
    , testCase "a plan snapshot is byte-identically idempotent and immutable" $
        withCanonicalSnapshotStore $ \canonical planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <-
                    withProductionRoot store project ProjectUp $ \root ->
                        do
                            let unbound = productionRootUnboundLease root
                                runName = unboundRunLeaseRunText unbound
                            key <-
                                expectKey
                                    ( "snapshot."
                                        <> installedProjectName project
                                        <> recordTupleSeparator
                                        <> runName
                                    )
                            _ <- expectRight =<< persistCanonicalPlanSnapshot unbound 1 canonical
                            firstObserved <- expectRight =<< readModeRecord store key
                            first <-
                                maybe
                                    (assertFailure "the first snapshot write was absent")
                                    pure
                                    firstObserved
                            -- Repeating the exact bytes is success without a
                            -- replacement write or record-version advance.
                            _ <- expectRight =<< persistCanonicalPlanSnapshot unbound 1 canonical
                            identicalObserved <- expectRight =<< readModeRecord store key
                            identical <-
                                maybe
                                    (assertFailure "the idempotent snapshot disappeared")
                                    pure
                                    identicalObserved
                            protectedRecordVersion identical @?= protectedRecordVersion first
                            protectedRecordBytes identical @?= protectedRecordBytes first
                            -- A differing revision is rejected at
                            -- persistence, before lease binding can reinterpret
                            -- the same run as a replacement plan.
                            substituted <-
                                persistCanonicalPlanSnapshot unbound 2 canonical
                            case substituted of
                                Left (ModeSnapshotMismatch expected observed) -> do
                                    let description revision =
                                            "revision " <> revision
                                                <> ", spec " <> canonicalPlanSnapshotSpecDigest canonical
                                                <> ", plan " <> planDigest
                                                <> ", config " <> canonicalPlanSnapshotConfigDigest canonical
                                    expected @?= description "2"
                                    observed @?= description "1"
                                other ->
                                    assertFailure
                                        ("expected immutable snapshot refusal, got " <> show other)
                            unchangedObserved <- expectRight =<< readModeRecord store key
                            unchanged <-
                                maybe
                                    (assertFailure "the refused snapshot disappeared")
                                    pure
                                    unchangedObserved
                            protectedRecordVersion unchanged @?= protectedRecordVersion first
                            protectedRecordBytes unchanged @?= protectedRecordBytes first
                            verified <-
                                verifyPlanSnapshot unbound $ \snapshot ->
                                    pure
                                        ( Right
                                            ( planSnapshotRevision snapshot
                                            , planSnapshotSpecDigest snapshot
                                            , planSnapshotPlanDigest snapshot
                                            )
                                        )
                            verified @?= Right (1, canonicalPlanSnapshotSpecDigest canonical, planDigest)
                            pure (Right ())
                outcome @?= Right ()
    , testCase "a canonical snapshot persists exact bytes and refuses config/topology substitution" $
        Fixture.withFixtureCanonicalSnapshotVariants
            testStepPlan
            alternateTestStepPlan
            (\value -> value{Fixture.dockerfile = "docker/alternative.Dockerfile"}) $ \firstSnapshot topologyReplacement configReplacement ->
                withStore $ \store ->
                    Fixture.withFixtureInstalledProject $ \project -> do
                        canonicalPlanSnapshotRoot topologyReplacement @?= canonicalPlanSnapshotRoot firstSnapshot
                        canonicalPlanSnapshotRoot configReplacement @?= canonicalPlanSnapshotRoot firstSnapshot
                        canonicalPlanSnapshotSpecDigest topologyReplacement @?= canonicalPlanSnapshotSpecDigest firstSnapshot
                        canonicalPlanSnapshotSpecDigest configReplacement @?= canonicalPlanSnapshotSpecDigest firstSnapshot
                        canonicalPlanSnapshotConfigDigest topologyReplacement @?= canonicalPlanSnapshotConfigDigest firstSnapshot
                        assertBool "the alternate validated config has a distinct digest"
                            (canonicalPlanSnapshotConfigDigest configReplacement /= canonicalPlanSnapshotConfigDigest firstSnapshot)
                        forM_ [topologyReplacement, configReplacement] $ \replacement -> do
                            assertBool "the alternative canonical bytes differ"
                                (canonicalPlanSnapshotBytes replacement /= canonicalPlanSnapshotBytes firstSnapshot)
                            assertBool "the alternative plan digest differs"
                                (canonicalPlanSnapshotDigest replacement /= canonicalPlanSnapshotDigest firstSnapshot)
                        outcome <-
                            withProductionRoot store project ProjectUp $ \root ->
                                do
                                    let unbound = productionRootUnboundLease root
                                        runName = unboundRunLeaseRunText unbound
                                    key <-
                                        expectKey
                                            ( "snapshot."
                                                <> installedProjectName project
                                                <> recordTupleSeparator
                                                <> runName
                                            )
                                    _ <-
                                        expectRight
                                            =<< persistCanonicalPlanSnapshot
                                                unbound
                                                1
                                                firstSnapshot
                                    firstObserved <- expectRight =<< readModeRecord store key
                                    firstRecord <-
                                        maybe
                                            (assertFailure "the canonical snapshot write was absent")
                                            pure
                                            firstObserved
                                    inspected <- expectRight =<< withProtectedEntry' store (\session -> inspectPlanSnapshot session project runName)
                                    planSnapshotViewRevision inspected @?= 1
                                    planSnapshotViewSpecDigest inspected @?= canonicalPlanSnapshotSpecDigest firstSnapshot
                                    planSnapshotViewPlanDigest inspected @?= canonicalPlanSnapshotDigest firstSnapshot
                                    planSnapshotViewConfigDigest inspected @?= Just (canonicalPlanSnapshotConfigDigest firstSnapshot)
                                    planSnapshotViewCanonicalBytes inspected @?= Just (canonicalPlanSnapshotBytes firstSnapshot)
                                    readModeRecord store key >>= (@?= Right (Just firstRecord))
                                    _ <-
                                        expectRight
                                            =<< persistCanonicalPlanSnapshot
                                                unbound
                                                1
                                                firstSnapshot
                                    identicalObserved <- expectRight =<< readModeRecord store key
                                    identicalRecord <-
                                        maybe
                                            (assertFailure "the idempotent canonical snapshot disappeared")
                                            pure
                                            identicalObserved
                                    protectedRecordVersion identicalRecord @?= protectedRecordVersion firstRecord
                                    protectedRecordBytes identicalRecord @?= protectedRecordBytes firstRecord
                                    substituted <-
                                        persistCanonicalPlanSnapshot
                                            unbound
                                            1
                                            configReplacement
                                    case substituted of
                                        Left (ModeSnapshotMismatch _ _) -> pure ()
                                        other ->
                                            assertFailure
                                                ("expected canonical substitution refusal, got " <> show other)
                                    topologySubstituted <-
                                        persistCanonicalPlanSnapshot
                                            unbound
                                            1
                                            topologyReplacement
                                    case topologySubstituted of
                                        Left (ModeSnapshotMismatch _ _) -> pure ()
                                        other ->
                                            assertFailure
                                                ("expected topology substitution refusal, got " <> show other)
                                    verified <-
                                        verifyPlanSnapshot unbound $ \snapshot ->
                                            pure
                                                ( Right
                                                    ( planSnapshotSpecDigest snapshot
                                                    , planSnapshotPlanDigest snapshot
                                                    , planSnapshotConfigDigest snapshot
                                                    , planSnapshotCanonicalBytes snapshot
                                                    )
                                                )
                                    verified
                                        @?= Right
                                            ( canonicalPlanSnapshotSpecDigest firstSnapshot
                                            , canonicalPlanSnapshotDigest firstSnapshot
                                            , Just (canonicalPlanSnapshotConfigDigest firstSnapshot)
                                            , Just (canonicalPlanSnapshotBytes firstSnapshot)
                                            )
                                    unchangedObserved <- expectRight =<< readModeRecord store key
                                    unchangedRecord <-
                                        maybe
                                            (assertFailure "the refused canonical snapshot disappeared")
                                            pure
                                            unchangedObserved
                                    protectedRecordVersion unchangedRecord @?= protectedRecordVersion firstRecord
                                    protectedRecordBytes unchangedRecord @?= protectedRecordBytes firstRecord
                                    pure (Right ())
                        outcome @?= Right ()
    , legacySnapshotRecordCase
        "a canonical frame length over the text bound is refused"
        ( LazyByteString.toStrict . Builder.toLazyByteString $
            Builder.byteString "HOSTBOOTSTRAP-SNAPSHOT"
                <> Builder.word64BE 1
                <> Builder.word64BE 1
                <> Builder.word64BE maxBound
        )
    , legacySnapshotRecordCase
        "a complete canonical snapshot text frame over the 1048576-byte bound is refused"
        (snapshotTextBoundPayload 1048577)
    , snapshotTextAtBoundCase
    , testCase "a Production profile consumes its exact protected slot once" $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <-
                    withProductionRoot store project ProjectUp $ \root -> do
                        let modeLease = productionRootModeLease root
                            active = productionActiveMode modeLease
                            expectedEpoch = brokerEpochWord (projectModeLeaseEpoch modeLease)
                            expectedProject = installedProjectName project
                            expectedStore =
                                protectedStoreIdentityText (protectedStoreIdentity store)
                            expectedInvocation =
                                "lifecycle-profile:"
                                    <> installedProjectName project
                                    <> ":production"
                            open =
                                withProductionLifecycleProfile
                                    (rootScopeAuthority (productionRootAuthority root))
                                    active
                                    (productionRootUnboundLease root)
                        projectModeLeaseName modeLease @?= "production"
                        brokerEpochWord (activeProjectModeEpoch active) @?= expectedEpoch
                        first <-
                            expectRight
                                =<< open
                                    ( \profile ->
                                        ( lifecycleProfileName profile
                                        , lifecycleProfileEpoch profile
                                        , lifecycleProfileProjectName profile
                                        , lifecycleProfileStoreIdentity profile
                                        )
                                    )
                        first @?= ("production", expectedEpoch, expectedProject, expectedStore)
                        second <- open (const ())
                        case second of
                            Left (AuthorityInvocationConsumed invocation) ->
                                invocation @?= expectedInvocation
                            other ->
                                assertFailure
                                    ("expected the Production profile slot to be consumed, got " <> show other)
                        pure (Right ())
                outcome @?= Right ()
    , testCase "a second Production profile opener with the same evidence is refused" $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcomes <- newEmptyMVar
                outcome <-
                    withProductionRoot store project ProjectUp $ \root -> do
                        let modeLease = productionRootModeLease root
                            active = productionActiveMode modeLease
                            expectedEpoch = brokerEpochWord (projectModeLeaseEpoch modeLease)
                            open =
                                withProductionLifecycleProfile
                                    (rootScopeAuthority (productionRootAuthority root))
                                    active
                                    (productionRootUnboundLease root)
                            worker = do
                                opened <-
                                    open (\profile -> (lifecycleProfileName profile, lifecycleProfileEpoch profile))
                                putMVar outcomes opened
                        _ <- forkIO worker
                        _ <- forkIO worker
                        results <- replicateM 2 (takeMVar outcomes)
                        [value | Right value <- results] @?= [("production", expectedEpoch)]
                        case [failure | Left failure <- results] of
                            [AuthorityInvocationConsumed _] -> pure ()
                            failures ->
                                assertFailure
                                    ("expected one consumed Production opener, got " <> show failures)
                        pure (Right ())
                outcome @?= Right ()
    , testCase "a Harness profile consumes its exact run slot once" $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <-
                    withFreshHarnessRoot store project $ \root -> do
                        let authority = harnessRootHarnessAuthority root
                            run = harnessRootRunId root
                            modeLease = harnessRootModeLease root
                            active = harnessActiveMode modeLease
                            expectedName = "harness:" <> runIdText run
                            expectedEpoch = brokerEpochWord (projectModeLeaseEpoch modeLease)
                            expectedProject = installedProjectName project
                            expectedStore =
                                protectedStoreIdentityText (protectedStoreIdentity store)
                            expectedInvocation =
                                "lifecycle-profile:"
                                    <> installedProjectName project
                                    <> ":"
                                    <> runIdText run
                            open =
                                withHarnessLifecycleProfile
                                    (rootScopeAuthority (harnessRootAuthority root))
                                    authority
                                    run
                                    active
                                    (harnessRootUnboundLease root)
                        projectModeLeaseName modeLease @?= expectedName
                        brokerEpochWord (activeProjectModeEpoch active) @?= expectedEpoch
                        first <-
                            expectRight
                                =<< open
                                    ( \profile ->
                                        ( lifecycleProfileName profile
                                        , lifecycleProfileEpoch profile
                                        , lifecycleProfileProjectName profile
                                        , lifecycleProfileStoreIdentity profile
                                        )
                                    )
                        first @?= (expectedName, expectedEpoch, expectedProject, expectedStore)
                        second <- open (const ())
                        case second of
                            Left (AuthorityInvocationConsumed invocation) ->
                                invocation @?= expectedInvocation
                            other ->
                                assertFailure
                                    ("expected the Harness profile slot to be consumed, got " <> show other)
                        pure (Right ())
                outcome @?= Right ()
    , testCase "a second Harness profile opener with the same evidence is refused" $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcomes <- newEmptyMVar
                outcome <-
                    withFreshHarnessRoot store project $ \root -> do
                        let authority = harnessRootHarnessAuthority root
                            run = harnessRootRunId root
                            modeLease = harnessRootModeLease root
                            active = harnessActiveMode modeLease
                            expectedName = "harness:" <> runIdText run
                            expectedEpoch = brokerEpochWord (projectModeLeaseEpoch modeLease)
                            open =
                                withHarnessLifecycleProfile
                                    (rootScopeAuthority (harnessRootAuthority root))
                                    authority
                                    run
                                    active
                                    (harnessRootUnboundLease root)
                            worker = do
                                opened <-
                                    open (\profile -> (lifecycleProfileName profile, lifecycleProfileEpoch profile))
                                putMVar outcomes opened
                        _ <- forkIO worker
                        _ <- forkIO worker
                        results <- replicateM 2 (takeMVar outcomes)
                        [value | Right value <- results] @?= [(expectedName, expectedEpoch)]
                        case [failure | Left failure <- results] of
                            [AuthorityInvocationConsumed _] -> pure ()
                            failures ->
                                assertFailure
                                    ("expected one consumed Harness opener, got " <> show failures)
                        pure (Right ())
                outcome @?= Right ()
    , testCase "the normal unbound no-resource proof refuses same-run acquisition ownership" $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <-
                    withFreshHarnessRoot store project $ \root -> do
                        let run = runIdText (harnessRootRunId root)
                        acquisitionKey <-
                            writeAcquisitionShapedRecord
                                store
                                project
                                run
                                "normal-unbound"
                                "malformed-normal-acquisition"
                        refused <-
                            verifyNoProjectResourcesAcquired
                                (harnessRootUnboundLease root)
                        case refused of
                            Left (ModeEffectsRecorded recorded) ->
                                recorded @?= recordKeyText acquisitionKey
                            other ->
                                assertFailure
                                    ("expected the normal unbound proof to refuse, got " <> show other)
                        persisted <-
                            withProtectedEntry store $ \session ->
                                readProtectedRecord session acquisitionKey
                        fmap (fmap protectedRecordBytes) persisted
                            @?= Right (Just "malformed-normal-acquisition")
                        pure (Right ())
                outcome @?= Right ()
    , testCase "a journal-only bound run remains classified pre-resource" $
        withCanonicalSnapshotStore $ \canonical _planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <-
                    withFreshHarnessRoot store project $ \root -> do
                        let run = runIdText (harnessRootRunId root)
                            unbound = harnessRootUnboundLease root
                        _ <- expectRight =<< persistCanonicalPlanSnapshot unbound 1 canonical
                        verifyPlanSnapshot unbound $ \snapshot -> do
                            bound <- expectRight =<< bindRunLease unbound snapshot pure
                            acquisitionKey <-
                                writeAcquisitionShapedRecord
                                    store
                                    project
                                    run
                                    "41"
                                    "journal-with-no-resource-effect"
                            preResource <- verifyBoundRunHasNoProjectResourcesAcquired bound
                            _ <- either (assertFailure . show) pure preResource
                            persisted <-
                                withProtectedEntry store $ \session ->
                                    readProtectedRecord session acquisitionKey
                            fmap (fmap protectedRecordBytes) persisted
                                @?= Right (Just "journal-with-no-resource-effect")
                            pure (Right ())
                outcome @?= Right ()
    , testCase "retained Production closure cannot release a successor epoch" $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <- withProductionRoot store project ProjectUp $ \first -> do
                    old <- authorizeProductionPreEffect first >>= either (assertFailure . show) pure
                    withProductionRoot store project ProjectUp $ \second -> do
                        fresh <- authorizeProductionPreEffect second >>= either (assertFailure . show) pure
                        withProtectedEntry' store $ \session -> do
                            stale <- releaseProductionMode session project old
                            case stale of
                                Left (ModeEpochMismatch _ _) -> pure ()
                                other -> assertFailure ("expected stale epoch refusal, got " <> show other)
                            releaseProductionMode session project fresh
                outcome @?= Right ()
    , testCase "a settled Production destroy refuses a foreign plan's proof and a malformed reverse-root intent" $
        withSystemTempDirectory "hostbootstrap-production-destroy-closure" $ \directory ->
            withStore $ \store -> Fixture.withFixtureInstalledProject $ \project -> do
                outcome <- withProductionRoot store project ProjectUp $ \production -> do
                    rooted <- withCanonicalProjectRoot (directory </> "fixture.dhall") directory $ \canonicalRoot -> do
                        let rootAuthority = productionRootAuthority production
                            unbound = productionRootUnboundLease production
                            -- The snapshot is persisted under the Up root; only the verb phantom differs for the destroy proof.
                            destroyAuthority = unsafeCoerce rootAuthority
                            value = Fixture.defaultProjectConfig (installedProjectName project)
                                (Text.pack (canonicalProjectRootPath canonicalRoot)) Context.HostOrchestrator
                            exactContext = Fixture.context value
                            stepPlan = either (error . show) id $ mkStepPlan
                                [contextInitStep "destroy" (StepFrame (Text.unpack (Context.currentFrame exactContext)) "Host orchestrator") (const (pure StepChanged))]
                        opened <- withProductionLifecycleProfile
                            (rootScopeAuthority rootAuthority) (productionActiveMode (productionRootModeLease production)) unbound $ \profile ->
                                withProductionProjectCodec @Fixture.ProjectConfig $ \codec -> do
                                    validated <- withValidatedConfig codec value $ \_ config -> do
                                        drafts <- expectRight (planDraftsFromValidatedBuilder canonicalRoot config (\_ _ -> Right stepPlan))
                                        action <- expectRight $ withProjectPlan profile canonicalRoot config drafts $ \plan -> do
                                            let digest = stablePlanSnapshotDigest (renderSnapshot plan)
                                            admitted <- withPersistedPlanSnapshot rootAuthority unbound plan $ \_ _ _ bound _ -> do
                                                currentAction <- expectRight $ withCurrentFrame plan exactContext $ \current _ _ -> do
                                                    let projection = Teardown.teardownPlan plan current ProjectDestroy
                                                    forest <- either (assertFailure . Teardown.teardownErrorMessage) pure (Teardown.openTeardownForest projection)
                                                    completed <- Teardown.driveTeardownForest forest
                                                        (\_ -> pure Teardown.TeardownReleased)
                                                        (\_ _ -> pure Teardown.TeardownReleased)
                                                        (\_ _ -> pure (Left "unexpected child descent"))
                                                        (\_ _ -> pure ()) >>= either (assertFailure . show) pure
                                                    subtree <- either (assertFailure . Teardown.teardownErrorMessage) pure (Teardown.verifySubtreeSettled projection completed)
                                                    settled <- either (assertFailure . Teardown.teardownErrorMessage) pure (Teardown.verifyDestroySettled plan current subtree)
                                                    sessions <- expectRight =<< (expectRight =<< withProtectedEntry' store (\session -> Right <$> verifyAllSessionsClosedHere digest session))
                                                    otherSessions <- expectRight =<< (expectRight =<< withProtectedEntry' store (\session -> Right <$> verifyAllSessionsClosedHere "other-plan" session))
                                                    -- A closed-session proof taken for another plan cannot authorize this closure.
                                                    case authorizeProductionDestroy destroyAuthority bound otherSessions settled of
                                                        Left refusal -> refusal @?= ModeSnapshotMismatch digest "other-plan"
                                                        Right _ -> assertFailure "a proof for another plan authorized the Production destroy closure"
                                                    authorization <- expectRight (authorizeProductionDestroy destroyAuthority bound sessions settled)
                                                    -- The retained intent is undecodable, so the release names its key rather than reporting progress.
                                                    encodedProject <- expectRight (mkRecordName (installedProjectName project))
                                                    intentKey <- expectKey ("reverse-root." <> encodedProject <> ".production")
                                                    released <- expectRight =<< withProtectedEntry' store (\session -> do
                                                        _ <- expectRight =<< compareAndSwapProtectedRecord session intentKey ExpectAbsent (ByteString.pack [0xff])
                                                        Right <$> releaseProductionMode session project authorization)
                                                    released @?= Left (ModeMalformedRecord (recordKeyText intentKey))
                                                currentAction
                                            expectRight admitted
                                        action
                                    either (assertFailure . show) pure validated
                        expectRight opened >>= id
                    either (assertFailure . show) pure rooted
                    pure (Right ())
                outcome @?= Right ()
    , testCase "production mode is released, so a harness run may then start" $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                destroyed <-
                    withProductionRoot store project ProjectDestroy $ \root -> do
                        evidence <- authorizeProductionPreEffect root
                        preEffect <- either (assertFailure . show) pure evidence
                        withProtectedEntry' store $ \session -> do
                            released <- releaseProductionMode session project preEffect
                            released @?= Right ()
                            pure (Right ())
                destroyed @?= Right ()
                -- The mode record is gone before the harness sweep runs, so the exclusion is released.
                encodedProject <- expectRight (mkRecordName (installedProjectName project))
                modeKey <- expectKey ("mode." <> encodedProject)
                remaining <- expectRight =<< withProtectedEntry' store (\session -> Right <$> readProtectedRecord session modeKey)
                fmap protectedRecordBytes (either (const Nothing) id remaining) @?= Nothing
                swept <- recoverAbandonedHarnessRuns store project neverResolves neverResolves
                proof <- either (assertFailure . show) pure swept
                outcome <-
                    withHarnessRoot
                        store
                        project
                        ProjectUp
                        (satisfiedPreconditions project)
                        proof
                        (\root -> pure (Right (projectModeLeaseName (harnessRootModeLease root))))
                case outcome of
                    Right held | "harness:" `Text.isPrefixOf` held -> pure ()
                    other -> assertFailure ("expected harness mode, got " <> show other)
    ]

-- A fresh Production Up reopens a closed journal through one coordinator transaction. Recovery
-- converges the interrupted reopen to the uninterrupted bytes and leaves the coordinator idle.
productionReopenRecoveryCase :: Int -> TestTree
productionReopenRecoveryCase prefix =
    testCase ("Production journal reopen recovers after " <> show prefix <> " materialized targets") $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <- withProductionRoot store project ProjectUp $ \root -> do
                    authorization <- authorizeProductionPreEffect root >>= either (assertFailure . show) pure
                    closed <- withProtectedEntry' store $ \session -> releaseProductionMode session project authorization
                    closed @?= Right ()
                    let preEffectPlan =
                            "production-pre-effect/" <> installedProjectName project <> "/"
                                <> Text.pack (show (brokerEpochWord (rootAuthorityEpoch (productionRootAuthority root))))
                    (restored, planDigest, verify) <- TransactionFixture.withInterruptedProductionTransaction prefix store $ do
                        reopened <- withProtectedEntry store $ \session ->
                            Right <$> SessionKernel.reopenClosedProductionJournalKernel TestLifecyclePlan.acquisitionJournalAdmissionKernel session preEffectPlan
                        reopened @?= Right (Right ())
                    planDigest @?= preEffectPlan
                    -- Any ordinary admission recovers the interrupted reopen before exposing authority.
                    recovered <- withProtectedEntry restored $ \session -> Right <$> SessionKernel.readProjectJournalState session planDigest
                    recovered @?= Right (Right SessionKernel.OpenProject)
                    verify
                    retried <- withProtectedEntry restored $ \session ->
                        Right <$> SessionKernel.reopenClosedProductionJournalKernel TestLifecyclePlan.acquisitionJournalAdmissionKernel session planDigest
                    retried @?= Right (Right ())
                    verify
                    pure (Right ())
                outcome @?= Right ()

-- Every prefix includes the point after mode deletion but before coordinator
-- commit. Recovery through both Session and ordinary Mode admission converges
-- on the same versions, and a second read performs no additional close.
productionCloseRecoveryCase :: Int -> Bool -> TestTree
productionCloseRecoveryCase prefix throughMode =
    testCase ("Production closure recovers after " <> show prefix <> " materialized targets through " <> (if throughMode then "Mode admission" else "Session entry")) $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <- withProductionRoot store project ProjectUp $ \root -> do
                    authorization <- authorizeProductionPreEffect root >>= either (assertFailure . show) pure
                    (restored, planDigest, verify) <- TransactionFixture.withInterruptedProductionTransaction prefix store $ do
                        result <- withProtectedEntry' store $ \session -> releaseProductionMode session project authorization
                        result @?= Right ()
                    if throughMode
                        then do
                            swept <- recoverAbandonedHarnessRuns restored project neverResolves neverResolves
                            _ <- either (assertFailure . show) pure swept
                            pure ()
                        else do
                            state <- withProtectedEntry restored $ \session -> Right <$> readProjectJournalState session planDigest
                            state @?= Right (Right ClosedProject)
                    verify
                    retried <- withProtectedEntry' restored $ \session -> releaseProductionMode session project authorization
                    retried @?= Right ()
                    verify
                    state <- withProtectedEntry restored $ \session -> Right <$> readProjectJournalState session planDigest
                    state @?= Right (Right ClosedProject)
                    verify
                    pure (Right ())
                outcome @?= Right ()

-- Abandoned-run recovery ------------------------------------------------------------------

recoveryCases :: [TestTree]
recoveryCases =
    [ testCase "an abandoned unbound lease is swept and its mode released" $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                -- Simulate a killed harness run: the bracket recorded its mode
                -- and unbound lease and then died without closing either.
                abandoned <- abandonHarnessRun store project
                (_, heldMode) <- projectRunRecordKeys project abandoned
                swept <- recoverAbandonedHarnessRuns store project neverResolves neverResolves
                case swept of
                    Left failure -> assertFailure (show failure)
                    Right proof -> do
                        closedAbandonedHarnessRunsCount proof @?= 1
                        readModeRecord store heldMode >>= (@?= Right Nothing)
                        admitted <- withHarnessRoot store project ProjectUp (satisfiedPreconditions project) proof
                            (\root -> pure (Right (runIdText (harnessRootRunId root))))
                        successor <- expectRight admitted
                        assertBool "the admitted root must be a distinct run" (successor /= abandoned)
    , testCase "a vacant callback cannot sweep an unresolved bound harness lease" $
        withCanonicalSnapshotStore $ \canonical _planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                _ <- abandonBoundHarnessRun canonical store project
                swept <- recoverAbandonedHarnessRuns store project neverResolves neverResolves
                case swept of
                    Left (ModeRecoveryRequired _) -> pure ()
                    other -> assertFailure ("expected required recovery, got " <> show other)
    , testCase "a Harness mode stranded behind a closed lease is released by the next sweep" $
        abandonedModeRepair True
    , testCase "a Harness mode stranded before its lease is recorded is released by the next sweep" $
        abandonedModeRepair False
    , testCase "malformed harness leases refuse both the sweep and the root without mutation" $
        forM_ [("bad-lease", "not-a-lease"), (Text.replicate 49 "a", "unbound\t1")] $ \(run, payload) ->
            withStore $ \store ->
                Fixture.withFixtureInstalledProject $ \project -> do
                    stale <- sweep store project
                    _ <- abandonHarnessRun store project
                    (key, _) <- projectRunRecordKeys project run
                    _ <- expectRight =<< withProtectedEntry store
                        (\session -> compareAndSwapProtectedRecord session key ExpectAbsent payload)
                    before <- protectedStoreImage store
                    recovered <- recoverAbandonedHarnessRuns store project neverResolves neverResolves
                    (() <$ recovered) @?= Left (ModeMalformedRecord (recordKeyText key))
                    entered <- newIORef False
                    admitted <- withHarnessRoot store project ProjectUp (satisfiedPreconditions project) stale $ \_ ->
                        writeIORef entered True >> pure (Right ())
                    admitted @?= Left (ModeMalformedRecord (recordKeyText key))
                    readIORef entered >>= (@?= False)
                    protectedStoreImage store >>= (@?= before)
    , testCase "a stale sweep proof cannot admit a root after a bound lease is abandoned" $
        withCanonicalSnapshotStore $ \canonical _planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                stale <- sweep store project
                (run, _) <- abandonBoundHarnessRun canonical store project
                (_, heldMode) <- projectRunRecordKeys project run
                modeRecord <- profileFixtureRecord store heldMode
                _ <- expectRight =<< withProtectedEntry store
                    (\session -> compareAndDeleteProtectedRecord session heldMode (ExpectVersion (protectedRecordVersion modeRecord)))
                before <- protectedStoreImage store
                entered <- newIORef False
                admitted <- withHarnessRoot store project ProjectUp (satisfiedPreconditions project) stale $ \_ ->
                    writeIORef entered True >> pure (Right ())
                admitted @?= Left (ModeRecoveryRequired run)
                readIORef entered >>= (@?= False)
                protectedStoreImage store >>= (@?= before)
    , testCase "a Production acknowledgment cannot reopen or resume a Harness close" $
        withCanonicalSnapshotStore $ \canonical planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                (run, _) <- abandonBoundHarnessRun canonical store project
                encodedProject <- expectRight (mkRecordName (installedProjectName project))
                encodedRun <- expectRight (mkRecordName run)
                key <- expectKey ("invocation." <> encodedProject <> recordTupleSeparator <> encodedRun)
                let scopeRefusal = ModeWrongRecoveryScope "harness" "production terminal acknowledgment wrong-scope"
                swept <- recoverAbandonedHarnessRuns store project neverResolves $ \lease -> do
                    incompleteRunLeaseRunText lease @?= run
                    incompleteRunLeaseKind lease @?= IncompleteBound (canonicalPlanSnapshotSpecDigest canonical) planDigest
                    withAbandonedHarnessRun store project lease $ \reopened -> do
                        _ <- expectRight =<< withProtectedEntry store
                            (\session -> compareAndSwapProtectedRecord session key ExpectAbsent "ack\twrong-scope")
                        before <- protectedStoreImage store
                        resumed <- withProtectedEntry' store $ \session ->
                            resumeHarnessClose session project (abandonedHarnessCloseRoot reopened)
                                (abandonedHarnessModeLease reopened) (abandonedHarnessBoundLease reopened) 9
                        (() <$ resumed) @?= Left (ModeClosureMismatch "harness closing epoch 9" "production acknowledgment wrong-scope")
                        refused <- withAbandonedHarnessRun store project lease $ \_ ->
                            assertFailure "cross-scope recovery entered its callback"
                        refused @?= Left scopeRefusal
                        protectedStoreImage store >>= (@?= before)
                        pure refused
                (() <$ swept) @?= Left scopeRefusal
    , testCase "a bound run without its mode refuses before allocating a new broker" $
        withCanonicalSnapshotStore $ \canonical _planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                (run, _) <- abandonBoundHarnessRun canonical store project
                (_, heldMode) <- projectRunRecordKeys project run
                modeRecord <- profileFixtureRecord store heldMode
                _ <- expectRight =<< withProtectedEntry store
                    (\session -> compareAndDeleteProtectedRecord session heldMode (ExpectVersion (protectedRecordVersion modeRecord)))
                before <- protectedStoreImage store
                swept <- recoverAbandonedHarnessRuns store project neverResolves $ \lease ->
                    withAbandonedHarnessRun store project lease $ \_ ->
                        assertFailure "a torn mode/lease pair reached the recovery callback"
                (() <$ swept) @?= Left (ModeHeldByAnother "none" ("harness:" <> run))
                protectedStoreImage store >>= (@?= before)
    , testCase "a bound abandoned lease is resolved through the caller's fold" $
        withCanonicalSnapshotStore $ \canonical _planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                _ <- abandonBoundHarnessRun canonical store project
                swept <-
                    recoverAbandonedHarnessRuns store project neverResolves $ \lease ->
                        withAbandonedHarnessRun store project lease (resolveNothingAcquired store project)
                case swept of
                    Left failure -> assertFailure (show failure)
                    Right proof -> closedAbandonedHarnessRunsCount proof @?= 1
    , testGroup "the abandoned run recovers its recorded child catalog" $
        map (\variant -> testCase variant (abandonedCatalogReplayCase variant))
            [ "settles an interrupted child release"
            , "settles a legacy child release with its independently retained successor"
            , "refuses a legacy unscoped checkpoint before the resource successor"
            , "refuses a catalog from another store"
            , "refuses a catalog missing a child edge"
            , "retains a child without a checkpoint"
            ]
    , testCase "catalog resource recovery retains the child journal's own durable resource address" catalogResourceAddressCase
    , -- The reopening the sweep's bound callback needs. Before it existed the
      -- bound branch classified the run and closed it through a bare 'RunId', so
      -- nothing said who was allowed to resolve it and no authority was minted
      -- for the branches that cannot be resolved yet.
      testCase "reopening an abandoned bound run yields destroy-only authority on a fresh generation" $
        withCanonicalSnapshotStore $ \canonical planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                (run, abandonedEpoch) <- abandonBoundHarnessRun canonical store project
                calls <- newIORef (0 :: Int)
                swept <-
                    recoverAbandonedHarnessRuns store project neverResolves $ \lease -> do
                        incompleteRunLeaseRunText lease @?= run
                        incompleteRunLeaseKind lease @?= IncompleteBound (canonicalPlanSnapshotSpecDigest canonical) planDigest
                        withAbandonedHarnessRun store project lease $ \reopened -> do
                            modifyIORef' calls (+ 1)
                            runIdText (abandonedHarnessRunId reopened) @?= run
                            -- The exact old snapshot, read back durably rather
                            -- than reconstructed from the current config.
                            let snapshot = abandonedHarnessSnapshot reopened
                            planSnapshotRunText snapshot @?= run
                            planSnapshotSpecDigest snapshot @?= canonicalPlanSnapshotSpecDigest canonical
                            planSnapshotPlanDigest snapshot @?= planDigest
                            -- The already-bound lease, not a rebinding: same run,
                            -- same digests.
                            let bound = abandonedHarnessBoundLease reopened
                            boundRunLeaseRunText bound @?= run
                            boundRunLeaseSpecDigest bound @?= canonicalPlanSnapshotSpecDigest canonical
                            boundRunLeasePlanDigest bound @?= planDigest
                            -- Recovery may release and never acquire.
                            projectVerbName
                                (rootAuthorityVerb (abandonedHarnessDestroyRoot reopened))
                                @?= "destroy"
                            -- Its close authority says it is recovery's, not the
                            -- live run's.
                            let closeRoot = abandonedHarnessCloseRoot reopened
                            harnessCloseRootOrigin closeRoot @?= RecoveredHarnessClose
                            runIdText (harnessCloseRootRun closeRoot) @?= run
                            -- The mode is still the abandoned run's own, and every
                            -- yielded value sits on a strictly fresher broker
                            -- generation, so the dead run's permits are fenced out
                            -- rather than resumed.
                            let modeLease = abandonedHarnessModeLease reopened
                                reopenedEpoch = brokerEpochWord (projectModeLeaseEpoch modeLease)
                            projectModeLeaseName modeLease @?= "harness:" <> run
                            assertBool
                                ( "generation "
                                    <> show reopenedEpoch
                                    <> " must be fresher than the abandoned "
                                    <> show abandonedEpoch
                                )
                                (reopenedEpoch > abandonedEpoch)
                            pure (Right ())
                -- Reopening resolves nothing on its own, so the sweep still
                -- refuses: the recheck is what makes a no-op callback fail.
                readIORef calls >>= (@?= 1)
                case swept of
                    Left (ModeRecoveryRequired named) ->
                        assertBool
                            ("the refusal names the run: " <> Text.unpack named)
                            (run `Text.isInfixOf` named)
                    other -> assertFailure ("expected required recovery, got " <> show other)
    , testCase "an unbound lease cannot be reopened; only the sweep may close it" $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                run <- abandonHarnessRun store project
                calls <- newIORef (0 :: Int)
                swept <-
                    recoverAbandonedHarnessRuns
                        store
                        project
                        ( \lease -> do
                            modifyIORef' calls (+ 1)
                            incompleteRunLeaseRunText lease @?= run
                            incompleteRunLeaseKind lease @?= IncompleteUnbound
                            refused <-
                                withAbandonedHarnessRun store project lease (\_ -> assertFailure "unbound run reopened" :: IO (Either ModeError ()))
                            case refused of
                                -- No snapshot exists, so there is nothing to
                                -- reopen: 'verifyUnboundLeaseHasNoEffects' is the
                                -- only route for this kind.
                                Left (ModeLeaseNotBindable _ state) -> do
                                    state @?= "unbound"
                                    pure (Right ())
                                other ->
                                    assertFailure
                                        ("expected an unbound refusal, got " <> show other)
                        )
                        neverResolves
                readIORef calls >>= (@?= 1)
                proof <- either (assertFailure . show) pure swept
                closedAbandonedHarnessRunsCount proof @?= 1
    , testCase "a harness lease holding frozen bytes refuses the sweep naming its key and changes nothing" $
        withCanonicalSnapshotStore $ \canonical _planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                _ <- abandonBoundHarnessRun canonical store project
                leaseKey <- withProtectedEntry' store $ \session -> do
                    keys <- expectRight =<< listProtectedRecords session
                    case filter (Text.isPrefixOf "lease." . recordKeyText) keys of
                        [only] -> do
                            record <- maybe (assertFailure "the lease record disappeared") pure =<< expectRight =<< readProtectedRecord session only
                            _ <-
                                expectRight
                                    =<< compareAndSwapProtectedRecord
                                        session
                                        only
                                        (ExpectVersion (protectedRecordVersion record))
                                        "frozen\t1\tkey\tset\told-spec\told-plan\tnew-spec\tnew-plan"
                            pure (Right only)
                        other -> assertFailure ("expected exactly one harness lease, found " <> show (map recordKeyText other))
                key <- expectRight leaseKey
                before <- protectedStoreImage store
                swept <- recoverAbandonedHarnessRuns store project neverResolves neverResolves
                (() <$ swept) @?= Left (ModeMalformedRecord (recordKeyText key))
                after <- protectedStoreImage store
                after @?= before
    , testCase "a frozen Production lease beside an empty harness key space sweeps to zero" $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <-
                    withProductionRoot store project ProjectUp $ \_root ->
                        withProtectedEntry' store $ \session -> do
                            keys <- expectRight =<< listProtectedRecords session
                            case filter (Text.isPrefixOf "lease." . recordKeyText) keys of
                                [only] -> do
                                    record <- maybe (assertFailure "the lease record disappeared") pure =<< expectRight =<< readProtectedRecord session only
                                    _ <-
                                        expectRight
                                            =<< compareAndSwapProtectedRecord
                                                session
                                                only
                                                (ExpectVersion (protectedRecordVersion record))
                                                "frozen\t1\tkey\tset\told-spec\told-plan\tnew-spec\tnew-plan"
                                    pure (Right ())
                                other -> assertFailure ("expected exactly one Production lease, found " <> show (map recordKeyText other))
                expectRight outcome
                swept <- recoverAbandonedHarnessRuns store project neverResolves neverResolves
                proof <- either (assertFailure . show) pure swept
                closedAbandonedHarnessRunsCount proof @?= 0
    , testCase "a bound harness run whose lease digests differ from its snapshot refuses even when a completed migration is recorded" $
        withCanonicalSnapshotStore $ \canonical _planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                _ <-
                    abandonBoundHarnessRunWith canonical store project $ \run ->
                        withProtectedEntry' store $ \session -> do
                            marked <- writeRawOpenRevision session project (runIdText run) (CompletedMigration "production.plan-0.plan-1")
                            _ <- expectRight marked
                            keys <- expectRight =<< listProtectedRecords session
                            case filter (Text.isPrefixOf "lease." . recordKeyText) keys of
                                [only] -> do
                                    record <- maybe (assertFailure "the lease record disappeared") pure =<< expectRight =<< readProtectedRecord session only
                                    let fields = ByteStringChar8.split '\t' (protectedRecordBytes record)
                                        differing = ByteStringChar8.intercalate "\t" (init fields <> ["different-plan-digest"])
                                    _ <-
                                        expectRight
                                            =<< compareAndSwapProtectedRecord
                                                session
                                                only
                                                (ExpectVersion (protectedRecordVersion record))
                                                differing
                                    pure (Right ())
                                other -> assertFailure ("expected exactly one harness lease, found " <> show (map recordKeyText other))
                observed <- newIORef Nothing
                _ <-
                    recoverAbandonedHarnessRuns store project neverResolves $ \lease -> do
                        reopened <- withAbandonedHarnessRun store project lease (\_ -> pure (Right ()))
                        writeIORef observed (Just reopened)
                        pure (Right ())
                readIORef observed >>= \result -> case result of
                    Just (Left (ModeSnapshotMismatch _ _)) -> pure ()
                    other -> assertFailure ("expected a snapshot mismatch refusal, got " <> show other)
    , -- The exhaustive first branch: a run that persisted its Closing epoch is a
      -- close to resume, never normal revision recovery, and reopening must say
      -- so with the exact epoch rather than leave the caller to guess.
      testCase "a persisted closing epoch is reopened as the closing branch" $
        withCanonicalSnapshotStore $ \canonical planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                (run, _) <-
                    abandonBoundHarnessRunWith canonical store project $ \run ->
                        withProtectedEntry' store $ \session -> do
                            permit <- expectRight =<< openProjectJournal session planDigest
                            _ <- expectRight =<< beginClosingProject session planDigest 9 permit
                            retainLegacyHarnessClosingFixture session project run 9
                calls <- newIORef (0 :: Int)
                swept <-
                    recoverAbandonedHarnessRuns store project neverResolves $ \lease ->
                        withAbandonedHarnessRun store project lease $ \reopened -> do
                            modifyIORef' calls (+ 1)
                            incompleteRunLeaseRunText lease @?= run
                            case abandonedHarnessRecovery reopened of
                                HarnessPersistedClosing epoch -> do
                                    epoch @?= 9
                                    pure (Right ())
                                other ->
                                    assertFailure
                                        ("expected the closing branch, got " <> show other)
                -- The callback resolved nothing, so the sweep's recheck still
                -- refuses and names the run.
                readIORef calls >>= (@?= 1)
                case swept of
                    Left (ModeRecoveryRequired named) ->
                        assertBool
                            ("the refusal names the run: " <> Text.unpack named)
                            (run `Text.isInfixOf` named)
                    other -> assertFailure ("expected required recovery, got " <> show other)
    , {- The close was already authorized after settled destroy:
      'authorizeHarnessClose' persists the epoch before terminal finalization so
      the remaining gap is resumable. Recovery therefore finishes that close
      rather than reopening the run — and it can only finish the exact close the
      dead run persisted. -}
      testCase "a persisted closing epoch is resumed, and only at its own epoch" $
        withCanonicalSnapshotStore $ \canonical planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                (run, _) <-
                    abandonBoundHarnessRunWith canonical store project $ \run ->
                        withProtectedEntry' store $ \session -> do
                            permit <- expectRight =<< openProjectJournal session planDigest
                            _ <- expectRight =<< beginClosingProject session planDigest 9 permit
                            retainLegacyHarnessClosingFixture session project run 9
                swept <-
                    recoverAbandonedHarnessRuns store project neverResolves $ \lease ->
                        withAbandonedHarnessRun store project lease $ \reopened ->
                            case abandonedHarnessRecovery reopened of
                                HarnessPersistedClosing epoch -> do
                                    epoch @?= 9
                                    let resume presented =
                                            withProtectedEntry' store $ \session ->
                                                resumeHarnessClose
                                                    session
                                                    project
                                                    (abandonedHarnessCloseRoot reopened)
                                                    (abandonedHarnessModeLease reopened)
                                                    (abandonedHarnessBoundLease reopened)
                                                    presented
                                    -- an epoch this run never persisted resumes nothing
                                    forM_ [epoch - 1, epoch + 1] $ \presented -> do
                                        wrong <- resume presented
                                        (() <$ wrong) @?= Left (ModeEpochMismatch 9 presented)
                                    authorization <- expectRight =<< resume epoch
                                    runIdText (harnessCloseRun authorization) @?= run
                                    harnessCloseEpoch authorization @?= epoch
                                    harnessCloseOrigin authorization @?= RecoveredHarnessClose
                                    finalized <-
                                        withProtectedEntry' store $ \session ->
                                            finalizeHarnessClose session project authorization
                                    closed <- expectRight finalized
                                    runIdText (closedHarnessProjectRun closed) @?= run
                                    pure (Right ())
                                other ->
                                    assertFailure
                                        ("expected the closing branch, got " <> show other)
                -- The resumed close settled the run, so the sweep's recheck sees
                -- an empty set and the next run may start.
                proof <- either (assertFailure . show) pure swept
                closedAbandonedHarnessRunsCount proof @?= 1
    , testCase "a run with no persisted close has nothing to resume" $
        withCanonicalSnapshotStore $ \canonical _planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                (run, _) <- abandonBoundHarnessRun canonical store project
                calls <- newIORef (0 :: Int)
                swept <-
                    recoverAbandonedHarnessRuns store project neverResolves $ \lease ->
                        withAbandonedHarnessRun store project lease $ \reopened -> do
                            modifyIORef' calls (+ 1)
                            incompleteRunLeaseRunText lease @?= run
                            refused <-
                                withProtectedEntry' store $ \session ->
                                    resumeHarnessClose
                                        session
                                        project
                                        (abandonedHarnessCloseRoot reopened)
                                        (abandonedHarnessModeLease reopened)
                                        (abandonedHarnessBoundLease reopened)
                                        9
                            case refused of
                                Left (ModeRecoveryRequired _) -> pure (Right ())
                                other ->
                                    assertFailure
                                        ("expected no close to resume, got " <> show (() <$ other))
                readIORef calls >>= (@?= 1)
                case swept of
                    Left (ModeRecoveryRequired _) -> pure ()
                    other -> assertFailure ("expected required recovery, got " <> show other)
    , -- The sweep observed the lease at an earlier store version, so reopening
      -- rechecks it. A lease another resolver already closed is not a run this
      -- opener may reopen.
      testCase "a lease resolved since the sweep observed it cannot be reopened again" $
        withCanonicalSnapshotStore $ \canonical _planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                _ <- abandonBoundHarnessRun canonical store project
                swept <-
                    recoverAbandonedHarnessRuns store project neverResolves $ \lease -> do
                        first <-
                            withAbandonedHarnessRun
                                store
                                project
                                lease
                                (resolveNothingAcquired store project)
                        _ <- expectRight first
                        again <-
                            withAbandonedHarnessRun store project lease (\_ -> pure (Right ()))
                        case again of
                            Left (ModeLeaseNotBindable _ state) -> do
                                state @?= "closed"
                                pure (Right ())
                            other ->
                                assertFailure
                                    ("expected a closed-lease refusal, got " <> show other)
                proof <- either (assertFailure . show) pure swept
                closedAbandonedHarnessRunsCount proof @?= 1
    , testCase "an unbound lease with a recorded effect refuses the no-effect proof" $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                run <- abandonHarnessRun store project
                effectKey <-
                    expectKey
                        ( "effect."
                            <> installedProjectName project
                            <> recordTupleSeparator
                            <> run
                            <> recordTupleSeparator <> "vm"
                        )
                _ <-
                    withProtectedEntry store $ \session ->
                        compareAndSwapProtectedRecord session effectKey ExpectAbsent "created"
                swept <- recoverAbandonedHarnessRuns store project neverResolves neverResolves
                case swept of
                    Left (ModeEffectsRecorded _) -> pure ()
                    other ->
                        assertFailure ("expected a recorded-effect refusal, got " <> show other)
    , testCase "a same-run acquisition row refuses unbound cleanup and remains durable" $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                run <- abandonHarnessRun store project
                acquisitionKey <-
                    expectKey
                        ( "acquisition."
                            <> installedProjectName project
                            <> recordTupleSeparator
                            <> run
                            <> recordTupleSeparator <> "not-an-epoch"
                        )
                written <-
                    withProtectedEntry store $ \session ->
                        compareAndSwapProtectedRecord
                            session
                            acquisitionKey
                            ExpectAbsent
                            "malformed-acquisition-payload"
                _ <- either (assertFailure . show) pure written
                before <- protectedStoreImage store
                swept <- recoverAbandonedHarnessRuns store project neverResolves neverResolves
                case swept of
                    Left (ModeEffectsRecorded recorded) ->
                        recorded @?= recordKeyText acquisitionKey
                    other ->
                        assertFailure
                            ("expected an acquisition-record refusal, got " <> show other)
                after <- protectedStoreImage store
                after @?= before
                persisted <-
                    withProtectedEntry store $ \session ->
                        readProtectedRecord session acquisitionKey
                fmap (fmap protectedRecordBytes) persisted
                    @?= Right (Just "malformed-acquisition-payload")
    , testCase "another run's acquisition row does not block unbound cleanup" $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                run <- abandonHarnessRun store project
                otherRunKey <-
                    expectKey
                        ( "acquisition."
                            <> installedProjectName project
                            <> recordTupleSeparator
                            <> run
                            <> "-other" <> recordTupleSeparator <> "17"
                        )
                written <-
                    withProtectedEntry store $ \session ->
                        compareAndSwapProtectedRecord
                            session
                            otherRunKey
                            ExpectAbsent
                            "unrelated-acquisition"
                _ <- either (assertFailure . show) pure written
                swept <- recoverAbandonedHarnessRuns store project neverResolves neverResolves
                proof <- either (assertFailure . show) pure swept
                closedAbandonedHarnessRunsCount proof @?= 1
                persisted <-
                    withProtectedEntry store $ \session ->
                        readProtectedRecord session otherRunKey
                fmap (fmap protectedRecordBytes) persisted
                    @?= Right (Just "unrelated-acquisition")
    , -- The cross-profile half of the four-process reservation race. Production
      -- has no generative run id and no liveness lock, so its unbound lease is
      -- shaped exactly like an abandoned harness run's. The sweep must not read
      -- it as one: closing a live invocation's lease is the same defect the
      -- harness race exposed, across profiles instead of within one, and here it
      -- would also discard the evidence Production's own bound recovery needs.
      testCase "a live production invocation is never swept, and refuses the harness by mode" $
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <-
                    withProductionRoot store project ProjectUp $ \_root -> do
                        swept <-
                            recoverAbandonedHarnessRuns store project neverResolves neverResolves
                        proof <- either (assertFailure . show) pure swept
                        -- Nothing was abandoned: the only incomplete lease is the
                        -- live Production invocation's, which is not this sweep's
                        -- to resolve.
                        closedAbandonedHarnessRunsCount proof @?= 0
                        refused <-
                            withHarnessRoot
                                store
                                project
                                ProjectUp
                                (satisfiedPreconditions project)
                                proof
                                (\_ -> pure (Right ()))
                        case refused of
                            -- § Z: a harness run against live Production is a
                            -- stated exclusion, not an overlap and not a sweep.
                            Left (ModeHeldByAnother held wanted) -> do
                                held @?= "production"
                                assertBool
                                    ("the harness names itself: " <> Text.unpack wanted)
                                    ("harness:" `Text.isPrefixOf` wanted)
                            other ->
                                assertFailure
                                    ("expected the production mode to refuse, got " <> show other)
                        pure (Right ())
                outcome @?= Right ()
    , -- The control for the two cross-profile races below. Without it, "the
      -- competitor exited 3" proves nothing: a probe that can never take a
      -- profile refuses an empty store just as convincingly as a held one.
      testCase "the competitor process takes either profile when no mode is held" $ do
        executable <- getExecutablePath
        withStore $ \store ->
            probeProfile executable (protectedStoreRoot store) "harness"
                >>= (@?= ProfileAcquired)
        withStore $ \store ->
            probeProfile executable (protectedStoreRoot store) "production"
                >>= (@?= ProfileAcquired)
    , -- The out-of-process half of the cross-profile exclusion. The in-process
      -- case above proves the decision; this one proves it holds against a real
      -- competitor, because the root brackets release the exclusive entry once
      -- the mode transaction commits. What the competitor contends on is
      -- therefore the durable mode record, not the entry.
      testCase "a competitor harness process is refused by live Production, across processes" $ do
        executable <- getExecutablePath
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <-
                    withProductionRoot store project ProjectUp $ \_root -> do
                        probed <- probeProfile executable (protectedStoreRoot store) "harness"
                        case probed of
                            ProfileRefusedBy held -> held @?= "production"
                            other ->
                                assertFailure
                                    ("expected the competitor to be refused by production, got " <> show other)
                        pure (Right ())
                outcome @?= Right ()
    , testCase "a competitor production process is refused by a live harness run, across processes" $ do
        executable <- getExecutablePath
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                swept <- recoverAbandonedHarnessRuns store project neverResolves neverResolves
                proof <- either (assertFailure . show) pure swept
                outcome <-
                    withHarnessRoot store project ProjectUp (satisfiedPreconditions project) proof $ \root -> do
                        probed <- probeProfile executable (protectedStoreRoot store) "production"
                        case probed of
                            -- The refusal names the exact run holding the mode,
                            -- so the competitor cannot have been refused by some
                            -- other obstacle that also exits 3.
                            ProfileRefusedBy held ->
                                held @?= "harness:" <> runIdText (harnessRootRunId root)
                            other ->
                                assertFailure
                                    ("expected the competitor to be refused by the harness run, got " <> show other)
                        pure (Right ())
                outcome @?= Right ()
    ]

-- Invocation and terminal close -------------------------------------------------------------

closeCases :: [TestTree]
closeCases =
    [ testCase "Harness restart refuses pre-effect closure without changing the store" $
        withCanonicalSnapshotStore $ \canonical _ store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <- withFreshHarnessRoot store project $ \root -> do
                    let unbound = harnessRootUnboundLease root
                    _ <- expectRight =<< persistCanonicalPlanSnapshot unbound 1 canonical
                    verifyPlanSnapshot unbound $ \snapshot -> do
                        bound <- expectRight =<< bindRunLease unbound snapshot pure
                        preEffect <- expectRight =<< verifyBoundRunHasNoProjectResourcesAcquired bound
                        before <- protectedStoreImage store
                        refused <- withFreshHarnessInvocationFrom store project
                            (currentHarnessCloseRoot root) (harnessRootModeLease root) bound preEffect
                            (\_ _ _ _ _ -> assertFailure "pre-effect closure entered restart" >> pure ())
                        case refused of
                            Left (ModeClosureMismatch _ _) -> pure ()
                            other -> assertFailure ("expected closure mismatch, got " <> show other)
                        protectedStoreImage store >>= (@?= before)
                        pure (Right ())
                outcome @?= Right ()
    , testCase "Harness short close refuses settled recovered-forest evidence without mutation" $
        withSystemTempDirectory "hostbootstrap-recovered-short-close" $ \directory ->
            withStore $ \store -> Fixture.withFixtureInstalledProject $ \project -> do
                outcome <- withFreshHarnessRoot store project $ \root -> do
                    rooted <- withCanonicalProjectRoot (directory </> "fixture.dhall") directory $ \canonicalRoot -> do
                        let authority = harnessRootHarnessAuthority root
                            unbound = harnessRootUnboundLease root
                            value = Fixture.defaultProjectConfig (installedProjectName project)
                                (Text.pack (canonicalProjectRootPath canonicalRoot)) Context.TestHarness
                            stepPlan = either (error . show) id $ mkStepPlan
                                [deployKindStep "cluster" (StepFrame "test-harness-0" "test-harness") (const (pure StepChanged))]
                        opened <- withHarnessLifecycleProfile
                            (rootScopeAuthority (harnessRootAuthority root)) authority (harnessRootRunId root)
                            (harnessActiveMode (harnessRootModeLease root)) unbound $ \profile ->
                                withHarnessProjectCodec @Fixture.ProjectConfig (harnessConfigAuthority authority) $ \codec -> do
                                    validated <- withValidatedConfig codec value $ \_ config -> do
                                        drafts <- expectRight (planDraftsFromValidatedBuilder canonicalRoot config (\_ _ -> Right stepPlan))
                                        action <- expectRight $ withProjectPlan profile canonicalRoot config drafts $ \plan -> do
                                            let digest = stablePlanSnapshotDigest (renderSnapshot plan)
                                            admitted <- withPersistedPlanSnapshot (harnessRootAuthority root) unbound plan $ \snapshot boundSnapshot _ bound _ -> do
                                                preEffect <- expectRight =<< verifyBoundRunHasNoProjectResourcesAcquired bound
                                                writeMigrationResourceRecords store plan
                                                evidence <- expectRight =<< withProtectedEntry' store (\session -> do
                                                    sessions <- expectRight =<< verifyAllSessionsClosedHere digest session
                                                    prepared <- expectRight =<< withVerifiedResourceRecordSet session snapshot boundSnapshot (\records ->
                                                        withRehydratedResourceSet session (projectModeLeaseEpoch (harnessRootModeLease root)) records (\resources -> do
                                                            recovered <- expectRight =<< driveRecoveredForest RecoveredForestDriveKernel snapshot resources
                                                                (\_ _ _ _ _ -> pure (Right ()))
                                                            otherSessions <- expectRight =<< verifyAllSessionsClosedHere "other-plan" session
                                                            case recoveredDestroySettledClosure bound otherSessions recovered of
                                                                Left refusal -> refusal @?= ModeSnapshotMismatch digest "other-plan"
                                                                Right _ -> assertFailure "a proof for another plan produced recovered settled-destroy closure"
                                                            -- A forest that settled no frame proves nothing: the closure refuses it.
                                                            let emptyForest = unsafeCoerce (EmptyForestFixture digest [] 0 0) `asTypeOf` recovered
                                                            case recoveredDestroySettledClosure bound sessions emptyForest of
                                                                Left refusal -> refusal @?= ModeClosureMismatch "non-empty recovered destroy forest" "empty forest"
                                                                Right _ -> assertFailure "an empty recovered forest produced settled-destroy closure"
                                                            expectRight (recoveredDestroySettledClosure bound sessions recovered)))
                                                    recoveredAction <- expectRight =<< prepared
                                                    Right <$> recoveredAction)
                                                before <- protectedStoreImage store
                                                refused <- expectRight =<< withProtectedEntry' store (\session ->
                                                    Right <$> closeHarnessRun session project (currentHarnessCloseRoot root) (harnessRootModeLease root) evidence)
                                                refused @?= Left (ModeClosureMismatch "pre-effect refusal" "settled destroy")
                                                protectedStoreImage store >>= (@?= before)
                                                authorization <- expectRight =<< withProtectedEntry' store (\session -> do
                                                    _ <- expectRight =<< openProjectJournal session digest
                                                    sessions <- expectRight =<< verifyAllSessionsClosedHere digest session
                                                    let authorize = authorizeHarnessClose session project (currentHarnessCloseRoot root)
                                                            (harnessRootModeLease root) bound sessions evidence
                                                    authorized <- expectRight =<< authorize
                                                    let epoch = harnessCloseEpoch authorized
                                                    readProjectJournalState session digest >>= (@?= Right (ClosingProject epoch))
                                                    after <- protectedStoreImageIn session
                                                    repeated <- expectRight =<< authorize
                                                    harnessCloseEpoch repeated @?= epoch
                                                    protectedStoreImageIn session >>= (@?= after)
                                                    pure (Right authorized))
                                                let closeRoot = currentHarnessCloseRoot root
                                                    mode = harnessRootModeLease root
                                                    dispatch control calls = Close.consumeOwnedHarnessClose control id
                                                        (writeIORef calls ["unbound"] >> pure (Right ()))
                                                        (\_ _ _ -> writeIORef calls ["bound"] >> pure (Right ()))
                                                        (\_ -> writeIORef calls ["settled"] >> pure (Right ()))
                                                    makeControl target = do
                                                        control <- Close.newOwnedHarnessCloseControl
                                                        whenState (target `elem` ["binding", "bound", "closing-pending", "settled"]) $
                                                            Close.beginOwnedHarnessBinding control
                                                        whenState (target `elem` ["bound", "closing-pending", "settled"]) $
                                                            Close.armOwnedHarnessBoundClose control closeRoot mode bound
                                                        whenState (target `elem` ["closing-pending", "settled"]) $
                                                            Close.markOwnedHarnessClosePending control authorization
                                                        whenState (target == "settled") $
                                                            Close.settleOwnedHarnessClose control evidence
                                                        if target == "consumed"
                                                            then do
                                                                calls <- newIORef ([] :: [String])
                                                                expectRight =<< dispatch control calls
                                                            else pure ()
                                                        pure control
                                                    whenState condition effect =
                                                        if condition then expectRight =<< effect else pure ()
                                                    states = ["unbound", "binding", "bound", "closing-pending", "settled", "consumed"]
                                                    transitions =
                                                        [ ("begin plan binding", ["unbound"], \control -> Close.beginOwnedHarnessBinding control)
                                                        , ("arm the bound pre-effect fallback", ["binding"], \control -> Close.armOwnedHarnessBoundClose control closeRoot mode bound)
                                                        , ("rearm the bound pre-effect fallback", ["bound"], \control -> Close.rearmOwnedHarnessBoundClose control closeRoot mode bound)
                                                        , ("record pending terminal close", ["bound"], \control -> Close.markOwnedHarnessClosePending control authorization)
                                                        , ("settle terminal close", ["closing-pending"], \control -> Close.settleOwnedHarnessClose control evidence)
                                                        ]
                                                forM_ states $ \state -> do
                                                    forM_ transitions $ \(attempt, allowed, transition) -> do
                                                        control <- makeControl state
                                                        result <- transition control
                                                        if state `elem` allowed
                                                            then result @?= Right ()
                                                            else result @?= Left ("cannot " <> attempt <> " while the Harness terminal close control is " <> state)
                                                    control <- makeControl state
                                                    Close.settleOwnedHarnessClose control preEffect
                                                        >>= (@?= Left "the Harness terminal close requires settled-destroy evidence")
                                                    dispatchControl <- makeControl state
                                                    calls <- newIORef ([] :: [String])
                                                    dispatched <- dispatch dispatchControl calls
                                                    case state of
                                                        "unbound" -> do
                                                            dispatched @?= Right ()
                                                            readIORef calls >>= (@?= ["unbound"])
                                                        "bound" -> do
                                                            dispatched @?= Right ()
                                                            readIORef calls >>= (@?= ["bound"])
                                                        "settled" -> do
                                                            dispatched @?= Right ()
                                                            readIORef calls >>= (@?= ["settled"])
                                                        "binding" -> do
                                                            dispatched @?= Left "the Harness plan binding did not yield its exact bound close fallback"
                                                            readIORef calls >>= (@?= [])
                                                        "closing-pending" -> do
                                                            dispatched @?= Left "the Harness terminal close is persisted but its settled-destroy handoff did not complete; recovery is required"
                                                            readIORef calls >>= (@?= [])
                                                        _ -> do
                                                            dispatched @?= Left "the Harness terminal close control was already consumed"
                                                            readIORef calls >>= (@?= [])
                                                    previousCalls <- readIORef calls
                                                    dispatch dispatchControl calls
                                                        >>= (@?= Left "the Harness terminal close control was already consumed")
                                                    readIORef calls >>= (@?= previousCalls)
                                            expectRight admitted
                                        action
                                    either (assertFailure . show) pure validated
                        expectRight opened >>= id
                    either (assertFailure . show) pure rooted
                    pure (Right ())
                outcome @?= Right ()
    , testCase "Harness restart rejects settled closure from the preceding generation" $
        withSystemTempDirectory "hostbootstrap-restart-stale-closure" $ \directory ->
            withStore $ \store -> Fixture.withFixtureInstalledProject $ \project -> do
                outcome <- withFreshHarnessRoot store project $ \root -> do
                    rooted <- withCanonicalProjectRoot (directory </> "fixture.dhall") directory $ \canonicalRoot -> do
                        let authority = harnessRootHarnessAuthority root
                            unbound = harnessRootUnboundLease root
                            value = Fixture.defaultProjectConfig (installedProjectName project)
                                (Text.pack (canonicalProjectRootPath canonicalRoot)) Context.TestHarness
                            stepPlan = either (error . show) id $ mkStepPlan
                                [contextInitStep "restart" (StepFrame "test-harness-0" "test-harness") (const (pure StepChanged))]
                        opened <- withHarnessLifecycleProfile
                            (rootScopeAuthority (harnessRootAuthority root)) authority (harnessRootRunId root)
                            (harnessActiveMode (harnessRootModeLease root)) unbound $ \profile ->
                                withHarnessProjectCodec @Fixture.ProjectConfig (harnessConfigAuthority authority) $ \codec -> do
                                    validated <- withValidatedConfig codec value $ \_ config -> do
                                        drafts <- expectRight (planDraftsFromValidatedBuilder canonicalRoot config (\_ _ -> Right stepPlan))
                                        action <- expectRight $ withProjectPlan profile canonicalRoot config drafts $ \plan -> do
                                            let digest = stablePlanSnapshotDigest (renderSnapshot plan)
                                            admitted <- withPersistedPlanSnapshot (harnessRootAuthority root) unbound plan $ \snapshot _ _ bound _ -> do
                                                currentAction <- expectRight $ withCurrentFrame plan (Fixture.context value) $ \current _ _ -> do
                                                    let projection = Teardown.teardownPlan plan current ProjectDestroy
                                                    forest <- either (assertFailure . Teardown.teardownErrorMessage) pure (Teardown.openTeardownForest projection)
                                                    completed <- Teardown.driveTeardownForest forest
                                                        (\_ -> pure Teardown.TeardownReleased)
                                                        (\_ _ -> pure Teardown.TeardownReleased)
                                                        (\_ _ -> pure (Left "unexpected child descent"))
                                                        (\_ _ -> pure ()) >>= either (assertFailure . show) pure
                                                    subtree <- either (assertFailure . Teardown.teardownErrorMessage) pure (Teardown.verifySubtreeSettled projection completed)
                                                    settled <- either (assertFailure . Teardown.teardownErrorMessage) pure (Teardown.verifyDestroySettled plan current subtree)
                                                    sessions <- expectRight =<< (expectRight =<< withProtectedEntry' store (\session -> Right <$> verifyAllSessionsClosedHere digest session))
                                                    closure <- expectRight (destroySettledClosure bound sessions settled)
                                                    -- A closed-session proof taken for another plan cannot close this one.
                                                    otherSessions <- expectRight =<< (expectRight =<< withProtectedEntry' store (\session -> Right <$> verifyAllSessionsClosedHere "other-plan" session))
                                                    case destroySettledClosure bound otherSessions settled of
                                                        Left refusal -> refusal @?= ModeSnapshotMismatch digest "other-plan"
                                                        Right _ -> assertFailure "a proof for another plan produced settled-destroy closure"
                                                    encodedProject <- expectRight (mkRecordName (installedProjectName project))
                                                    modeKey <- expectKey ("mode." <> encodedProject)
                                                    (originalMode, changedVersion) <- expectRight =<< withProtectedEntry' store (\session -> do
                                                        observed <- expectRight =<< readProtectedRecord session modeKey
                                                        record <- maybe (assertFailure "missing live Harness mode") pure observed
                                                        changed <- expectRight =<< compareAndSwapProtectedRecord session modeKey
                                                            (ExpectVersion (protectedRecordVersion record))
                                                            ("production\t" <> ByteStringChar8.pack (show (brokerEpochWord (projectModeLeaseEpoch (harnessRootModeLease root)))))
                                                        pure (Right (protectedRecordBytes record, changed)))
                                                    modeBefore <- protectedStoreImage store
                                                    let expectedMode = "harness:" <> runIdText (harnessRootRunId root)
                                                    wrongUp <- withFreshHarnessInvocationFrom store project
                                                        (currentHarnessCloseRoot root) (harnessRootModeLease root) bound closure
                                                        (\_ _ _ _ _ -> assertFailure "foreign mode admitted Up restart" >> pure ())
                                                    wrongUp @?= Left (ModeHeldByAnother "production" expectedMode)
                                                    wrongDestroy <- withFreshHarnessDestroyInvocation store project (harnessRootAuthority root)
                                                        (currentHarnessCloseRoot root) (harnessRootModeLease root) bound
                                                        (\_ _ _ _ _ -> assertFailure "foreign mode admitted Destroy restart" >> pure ())
                                                    wrongDestroy @?= Left (ModeHeldByAnother "production" expectedMode)
                                                    protectedStoreImage store >>= (@?= modeBefore)
                                                    restoredVersion <- expectRight =<< withProtectedEntry' store (\session -> do
                                                        restored <- expectRight =<< compareAndSwapProtectedRecord session modeKey (ExpectVersion changedVersion) originalMode
                                                        pure (Right restored))
                                                    let sourceEpoch = brokerEpochWord (projectModeLeaseEpoch (harnessRootModeLease root))
                                                        wrongEpoch = sourceEpoch + 1
                                                        mismatchedMode = "harness\t" <> ByteStringChar8.pack (show wrongEpoch)
                                                            <> "\t" <> TextEncoding.encodeUtf8 (runIdText (harnessRootRunId root))
                                                    mismatchedVersion <- expectRight =<< withProtectedEntry' store (\session -> do
                                                        changed <- expectRight =<< compareAndSwapProtectedRecord session modeKey (ExpectVersion restoredVersion) mismatchedMode
                                                        pure (Right changed))
                                                    epochBefore <- protectedStoreImage store
                                                    wrongEpochUp <- withFreshHarnessInvocationFrom store project
                                                        (currentHarnessCloseRoot root) (harnessRootModeLease root) bound closure
                                                        (\_ _ _ _ _ -> assertFailure "wrong epoch admitted Up restart" >> pure ())
                                                    wrongEpochUp @?= Left (ModeEpochMismatch sourceEpoch wrongEpoch)
                                                    wrongEpochDestroy <- withFreshHarnessDestroyInvocation store project (harnessRootAuthority root)
                                                        (currentHarnessCloseRoot root) (harnessRootModeLease root) bound
                                                        (\_ _ _ _ _ -> assertFailure "wrong epoch admitted Destroy restart" >> pure ())
                                                    wrongEpochDestroy @?= Left (ModeEpochMismatch sourceEpoch wrongEpoch)
                                                    protectedStoreImage store >>= (@?= epochBefore)
                                                    _ <- expectRight =<< withProtectedEntry' store (\session -> do
                                                        restored <- expectRight =<< compareAndSwapProtectedRecord session modeKey (ExpectVersion mismatchedVersion) originalMode
                                                        pure (Right restored))
#ifndef mingw32_HOST_OS
                                                    uid <- getEffectiveUserID
                                                    if uid == 0 then pure () else do
                                                        operatorBefore <- protectedStoreImage store
                                                        let records = protectedStoreRoot store </> "records"
                                                        denied <- bracket_ (setFileMode records 0o500) (setFileMode records 0o700) $
                                                            withFreshHarnessInvocationFrom store project
                                                                (currentHarnessCloseRoot root) (harnessRootModeLease root) bound closure
                                                                (\_ _ _ _ _ -> assertFailure "unwritable operator admitted Up restart" >> pure ())
                                                        case denied of
                                                            Left (ModeAuthorityFailure (AuthorityOperatorRefused _)) -> pure ()
                                                            other -> assertFailure ("expected Up operator refusal, got " <> show other)
                                                        protectedStoreImage store >>= (@?= operatorBefore)
#endif
                                                    rotated <- withFreshHarnessInvocationFrom store project
                                                        (currentHarnessCloseRoot root) (harnessRootModeLease root) bound closure $
                                                        \freshRoot freshMode freshBound freshProfile freshClose -> do
                                                            before <- protectedStoreImage store
                                                            stalePlan <- withRestartedBoundPlanSnapshot freshRoot freshBound snapshot plan (\_ _ -> pure ())
                                                            case stalePlan of
                                                                Left (SnapshotVerificationError (ModeEvidenceMismatch "plan epoch" _ _)) -> pure ()
                                                                other -> assertFailure ("expected old-plan epoch refusal, got " <> show other)
                                                            protectedStoreImage store >>= (@?= before)
                                                            staleRoot <- withRestartedBoundPlanSnapshot
                                                                (unsafeCoerce (harnessRootAuthority root)) freshBound snapshot plan (\_ _ -> pure ())
                                                            case staleRoot of
                                                                Left (SnapshotVerificationError (ModeEvidenceMismatch "root epoch" _ _)) -> pure ()
                                                                other -> assertFailure ("expected old-root epoch refusal, got " <> show other)
                                                            staleLease <- withRestartedBoundPlanSnapshot
                                                                freshRoot (unsafeCoerce bound) snapshot plan (\_ _ -> pure ())
                                                            case staleLease of
                                                                Left (SnapshotVerificationError (ModeEvidenceMismatch "root epoch" _ _)) -> pure ()
                                                                other -> assertFailure ("expected old-lease epoch refusal, got " <> show other)
                                                            protectedStoreImage store >>= (@?= before)
                                                            let differentSteps = either (error . show) id $ mkStepPlan
                                                                    [ contextInitStep "restart" (StepFrame "test-harness-0" "test-harness") (const (pure StepChanged))
                                                                    , ensureStep "other" "other" (StepFrame "test-harness-0" "test-harness") (const (pure StepChanged))
                                                                    ]
                                                            differentDrafts <- expectRight (planDraftsFromValidatedBuilder canonicalRoot config (\_ _ -> Right differentSteps))
                                                            differentAction <- expectRight $ withProjectPlan freshProfile canonicalRoot config differentDrafts $ \differentPlan -> do
                                                                different <- withRestartedBoundPlanSnapshot freshRoot freshBound snapshot differentPlan (\_ _ -> pure ())
                                                                case different of
                                                                    Left (SnapshotVerificationError (ModeEvidenceMismatch "snapshot plan" _ _)) -> pure ()
                                                                    other -> assertFailure ("expected changed-plan refusal, got " <> show other)
                                                            differentAction
                                                            let exactProfile = lifecycleProfileName freshProfile
                                                                exactEpoch = lifecycleProfileEpoch freshProfile
                                                                exactProject = rootAuthorityProjectName freshRoot
                                                                exactStore = rootAuthorityStoreIdentity freshRoot
                                                            forM_ [("plan project", exactProject <> "-foreign", exactStore),
                                                                   ("plan store", exactProject, exactStore <> "-foreign")] $
                                                                \(subject, driftedProject, driftedStore) -> do
                                                                    driftAction <- expectRight $ TestLifecyclePlan.withProjectPlanKernel
                                                                        exactProfile exactEpoch driftedProject driftedStore canonicalRoot config drafts $ \driftedPlan -> do
                                                                            drifted <- withRestartedBoundPlanSnapshot freshRoot freshBound snapshot driftedPlan (\_ _ -> pure ())
                                                                            case drifted of
                                                                                Left (SnapshotVerificationError (ModeEvidenceMismatch actual _ _)) -> actual @?= subject
                                                                                other -> assertFailure ("expected plan origin refusal, got " <> show other)
                                                                    driftAction
                                                            withStore $ \foreignStore -> do
                                                                foreignOutcome <- withFreshHarnessRoot foreignStore project $ \foreignRoot -> do
                                                                    foreignResult <- withRestartedBoundPlanSnapshot
                                                                        (unsafeCoerce (harnessRootAuthority foreignRoot)) freshBound snapshot plan (\_ _ -> pure ())
                                                                    case foreignResult of
                                                                        Left (SnapshotVerificationError (ModeEvidenceMismatch "root store" _ _)) -> pure ()
                                                                        other -> assertFailure ("expected foreign-store refusal, got " <> show other)
                                                                    let foreignAuthority = harnessRootHarnessAuthority foreignRoot
                                                                        foreignUnbound = harnessRootUnboundLease foreignRoot
                                                                    profileResult <- withHarnessLifecycleProfile
                                                                        (rootScopeAuthority (harnessRootAuthority foreignRoot)) foreignAuthority
                                                                        (harnessRootRunId foreignRoot) (harnessActiveMode (harnessRootModeLease foreignRoot))
                                                                        foreignUnbound $ \foreignProfile -> do
                                                                            wrongProfileAction <- expectRight $
                                                                                withProjectPlan (unsafeCoerce foreignProfile) canonicalRoot config drafts $ \wrongProfilePlan -> do
                                                                                    wrongProfile <- withRestartedBoundPlanSnapshot freshRoot freshBound snapshot wrongProfilePlan (\_ _ -> pure ())
                                                                                    case wrongProfile of
                                                                                        Left (SnapshotVerificationError (ModeEvidenceMismatch "plan profile" _ _)) -> pure ()
                                                                                        other -> assertFailure ("expected foreign-profile refusal, got " <> show other)
                                                                            wrongProfileAction
                                                                    expectRight profileResult >>= id
                                                                    _ <- expectRight =<< persistCanonicalPlanSnapshot foreignUnbound 1 (Fixture.canonicalSnapshotFromProjectPlan plan)
                                                                    foreignBoundResult <- verifyPlanSnapshot foreignUnbound $ \foreignSnapshot -> do
                                                                        foreignBound <- expectRight =<< bindRunLease foreignUnbound foreignSnapshot pure
                                                                        wrongBound <- withRestartedBoundPlanSnapshot freshRoot (unsafeCoerce foreignBound) snapshot plan (\_ _ -> pure ())
                                                                        case wrongBound of
                                                                            Left (SnapshotVerificationError (ModeEvidenceMismatch "root store" _ _)) -> pure ()
                                                                            other -> assertFailure ("expected foreign-lease refusal, got " <> show other)
                                                                        pure (Right ())
                                                                    expectRight foreignBoundResult
                                                                    pure (Right ())
                                                                foreignOutcome @?= Right ()
                                                            withStore $ \otherProjectStore -> do
                                                                otherAction <- expectRight $ AuthorityFixture.withInstalledProjectKernel "different-project" $ \otherProject ->
                                                                    withFreshHarnessRoot otherProjectStore otherProject $ \otherRoot -> do
                                                                        wrongProjectRoot <- withRestartedBoundPlanSnapshot
                                                                            (unsafeCoerce (harnessRootAuthority otherRoot)) freshBound snapshot plan (\_ _ -> pure ())
                                                                        case wrongProjectRoot of
                                                                            Left (SnapshotVerificationError (ModeEvidenceMismatch "root project" _ _)) -> pure ()
                                                                            other -> assertFailure ("expected foreign-project root refusal, got " <> show other)
                                                                        let otherUnbound = harnessRootUnboundLease otherRoot
                                                                        _ <- expectRight =<< persistCanonicalPlanSnapshot otherUnbound 1 (Fixture.canonicalSnapshotFromProjectPlan plan)
                                                                        otherBoundResult <- verifyPlanSnapshot otherUnbound $ \otherSnapshot -> do
                                                                            otherBound <- expectRight =<< bindRunLease otherUnbound otherSnapshot pure
                                                                            wrongProjectLease <- withRestartedBoundPlanSnapshot freshRoot (unsafeCoerce otherBound) snapshot plan (\_ _ -> pure ())
                                                                            case wrongProjectLease of
                                                                                Left (SnapshotVerificationError (ModeEvidenceMismatch "root project" _ _)) -> pure ()
                                                                                other -> assertFailure ("expected foreign-project lease refusal, got " <> show other)
                                                                            pure (Right ())
                                                                        expectRight otherBoundResult
                                                                        pure (Right ())
                                                                otherAction >>= (@?= Right ())
                                                            protectedStoreImage store >>= (@?= before)
                                                            refused <- withFreshHarnessInvocationFrom store project freshClose freshMode freshBound closure
                                                                (\_ _ _ _ _ -> assertFailure "stale closure advanced the lease" >> pure ())
                                                            case refused of
                                                                Left (ModeClosureMismatch _ _) -> pure ()
                                                                other -> assertFailure ("expected stale closure refusal, got " <> show other)
                                                            protectedStoreImage store >>= (@?= before)
                                                            staleClose <- expectRight =<< withProtectedEntry' store (\session -> do
                                                                closed <- expectRight =<< verifyAllSessionsClosedHere digest session
                                                                Right <$> authorizeHarnessClose session project freshClose freshMode freshBound closed closure)
                                                            case staleClose of
                                                                Left (ModeClosureMismatch _ _) -> pure ()
                                                                other -> assertFailure ("expected stale terminal-close refusal, got " <> show other)
                                                            protectedStoreImage store >>= (@?= before)
                                                            encodedRun <- expectRight (mkRecordName (runIdText (harnessRootRunId root)))
                                                            slotKey <- expectKey ("profile." <> encodedProject <> recordTupleSeparator <> encodedRun)
                                                            leaseKey <- expectKey ("lease." <> encodedProject <> recordTupleSeparator <> encodedRun)
                                                            destroyRotation <- withFreshHarnessDestroyInvocation store project freshRoot freshClose freshMode freshBound $
                                                                \destroyRoot _ _ destroyProfile _ -> do
                                                                    lease <- profileFixtureRecord store leaseKey
                                                                    slot <- profileFixtureRecord store slotKey
                                                                    let epoch = brokerEpochWord (rootAuthorityEpoch destroyRoot)
                                                                        expectedSlot = TextEncoding.encodeUtf8 $ Text.intercalate "\t"
                                                                            ["available", Text.pack (show epoch), Text.pack (show (recordVersionWord (protectedRecordVersion lease)))]
                                                                    protectedRecordBytes slot @?= expectedSlot
                                                                    lifecycleProfileEpoch destroyProfile @?= epoch
                                                                    lifecycleProfileName destroyProfile @?= expectedMode
                                                            expectRight destroyRotation
                                                    expectRight rotated
                                                currentAction
                                            expectRight admitted
                                        action
                                    either (assertFailure . show) pure validated
                        expectRight opened >>= id
                    either (assertFailure . show) pure rooted
                    pure (Right ())
                outcome @?= Right ()
    , testCase "Harness destroy restart refuses an unwritable operator without advancing state" $
#ifdef mingw32_HOST_OS
        putStrLn "SKIP POSIX operator-denial fixture: Windows uses ACLs"
#else
        do
            uid <- getEffectiveUserID
            if uid == 0
                then putStrLn "SKIP POSIX operator-denial fixture: root bypasses mode checks"
                else withCanonicalSnapshotStore $ \canonical _ store ->
                    Fixture.withFixtureInstalledProject $ \project -> do
                        outcome <- withFreshHarnessRoot store project $ \root -> do
                            let unbound = harnessRootUnboundLease root
                            _ <- expectRight =<< persistCanonicalPlanSnapshot unbound 1 canonical
                            verifyPlanSnapshot unbound $ \snapshot -> do
                                bound <- expectRight =<< bindRunLease unbound snapshot pure
                                before <- protectedStoreImage store
                                let records = protectedStoreRoot store </> "records"
                                refused <- bracket_ (setFileMode records 0o500) (setFileMode records 0o700) $
                                    withFreshHarnessDestroyInvocation store project (harnessRootAuthority root)
                                        (currentHarnessCloseRoot root) (harnessRootModeLease root) bound
                                        (\_ _ _ _ _ -> assertFailure "unwritable operator entered restart" >> pure ())
                                case refused of
                                    Left (ModeAuthorityFailure (AuthorityOperatorRefused _)) -> pure ()
                                    other -> assertFailure ("expected operator refusal, got " <> show other)
                                protectedStoreImage store >>= (@?= before)
                                pure (Right ())
                        outcome @?= Right ()
#endif
    , testCase "Harness short-close refuses a session opened after its no-effect proof" $
        withCanonicalSnapshotStore $ \canonical planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <- withFreshHarnessRoot store project $ \root -> do
                    let unbound = harnessRootUnboundLease root
                    _ <- expectRight =<< persistCanonicalPlanSnapshot unbound 1 canonical
                    verifyPlanSnapshot unbound $ \snapshot -> do
                        bound <- expectRight =<< bindRunLease unbound snapshot pure
                        preEffect <- expectRight =<< verifyBoundRunHasNoProjectResourcesAcquired bound
                        _ <- withProtectedEntry' store $ \session -> do
                            permit <- expectRight =<< openProjectJournal session planDigest
                            _ <-
                                expectRight
                                    =<< openOperationSession
                                        session
                                        (projectModeLeaseEpoch (harnessRootModeLease root))
                                        planDigest
                                        "late-session"
                                        permit
                            pure (Right ())
                        before <- protectedStoreImage store
                        refused <- withProtectedEntry' store $ \session ->
                            closeHarnessRun
                                session
                                project
                                (currentHarnessCloseRoot root)
                                (harnessRootModeLease root)
                                preEffect
                        case refused of
                            Left (ModeSessionFailure (SessionStillOpen _)) -> pure ()
                            other -> assertFailure ("expected an open-session refusal, got " <> show other)
                        after <- protectedStoreImage store
                        after @?= before
                        pure (Right ())
                outcome @?= Right ()
    , testGroup
        "Harness short-close refuses a record added after its no-effect proof"
        [ testCase label $
            withCanonicalSnapshotStore $ \canonical planDigest store ->
                Fixture.withFixtureInstalledProject $ \project -> do
                    outcome <- withFreshHarnessRoot store project $ \root -> do
                        let unbound = harnessRootUnboundLease root
                        _ <- expectRight =<< persistCanonicalPlanSnapshot unbound 1 canonical
                        verifyPlanSnapshot unbound $ \snapshot -> do
                            bound <- expectRight =<< bindRunLease unbound snapshot pure
                            preEffect <- expectRight =<< verifyBoundRunHasNoProjectResourcesAcquired bound
                            rawKey <- expectRight (keyText planDigest (installedProjectName project) (runIdText (harnessRootRunId root)))
                            effectKey <- expectKey rawKey
                            _ <-
                                expectRight
                                    =<< withProtectedEntry
                                        store
                                        (\session -> compareAndSwapProtectedRecord session effectKey ExpectAbsent "created")
                            before <- protectedStoreImage store
                            refused <- withProtectedEntry' store $ \session ->
                                closeHarnessRun
                                    session
                                    project
                                    (currentHarnessCloseRoot root)
                                    (harnessRootModeLease root)
                                    preEffect
                            refused @?= Left (ModeEffectsRecorded (recordKeyText effectKey))
                            after <- protectedStoreImage store
                            after @?= before
                            pure (Right ())
                    outcome @?= Right ()
        | (label, keyText) <-
            [ ("legacy effect", \_planDigest project run -> Right ("effect." <> project <> recordTupleSeparator <> run <> recordTupleSeparator <> "vm"))
            , ("canonical resource", \planDigest _ _ -> resourceRecordKey planDigest "late-frame" "late-resource")
            ]
        ]
    , testCase "Harness short-close refuses while a reverse-root intent row exists, without changing the store" $
        withCanonicalSnapshotStore $ \canonical _planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <- withFreshHarnessRoot store project $ \root -> do
                    let unbound = harnessRootUnboundLease root
                    _ <- expectRight =<< persistCanonicalPlanSnapshot unbound 1 canonical
                    verifyPlanSnapshot unbound $ \snapshot -> do
                        bound <- expectRight =<< bindRunLease unbound snapshot pure
                        preEffect <- expectRight =<< verifyBoundRunHasNoProjectResourcesAcquired bound
                        encodedProject <- expectRight (mkRecordName (installedProjectName project))
                        intentKey <- expectKey ("reverse-root." <> encodedProject <> ".production")
                        -- Any non-Terminal row owns the ordinary funnels; unreadable bytes are the
                        -- cheapest such row and name the key that refused them.
                        _ <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session intentKey ExpectAbsent "not-an-intent")
                        before <- protectedStoreImage store
                        refused <- withProtectedEntry' store $ \session ->
                            closeHarnessRun
                                session
                                project
                                (currentHarnessCloseRoot root)
                                (harnessRootModeLease root)
                                preEffect
                        refused @?= Left (ModeMalformedRecord (recordKeyText intentKey))
                        protectedStoreImage store >>= (@?= before)
                        pure (Right ())
                outcome @?= Right ()
    , testCase "the session-completeness proof refuses while any session is open" $
        withCanonicalSnapshotStore $ \_canonical planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <-
                    withProductionRoot store project ProjectUp $ \root ->
                        withProtectedEntry' store $ \session -> do
                            permit <- expectRight =<< openProjectJournal session planDigest
                            _ <-
                                expectRight
                                    =<< openOperationSession
                                        session
                                        (projectModeLeaseEpoch (productionRootModeLease root))
                                        planDigest
                                        "s1"
                                        permit
                            -- A session that registered NO operations is still a
                            -- member of the set: it is exactly what a kill right
                            -- after open leaves behind.
                            still <-
                                verifyAllSessionsClosedHere planDigest session ::
                                    IO (Either SessionError (VerifiedAllSessionsClosed () ()))
                            case still of
                                Left (SessionStillOpen _) -> pure (Right ())
                                other ->
                                    assertFailure
                                        ("expected a still-open refusal, got " <> show other)
                outcome @?= Right ()
    , testCase "a closing project admits no new session, and only its own epoch resumes" $
        withCanonicalSnapshotStore $ \_canonical planDigest store -> do
            outcome <- withProtectedEntry store $ \session -> do
                permit <- expectRight =<< openProjectJournal session planDigest
                _closing <- expectRight =<< beginClosingProject session planDigest 7 permit
                state <- expectRight =<< readProjectJournalState session planDigest
                state @?= ClosingProject 7
                -- Retaining the pre-close Open permit is harmless: it can only
                -- resume the exact persisted closing epoch and the result is a
                -- type-distinct Closing permit.
                before <- expectRight =<< protectedStoreImageIn session
                resumed <- beginClosingProject session planDigest 7 permit
                assertBool "the same closing epoch resumes idempotently" (not (isLeft resumed))
                protectedStoreImageIn session >>= (@?= Right before)
                forM_ [5, 9] $ \epoch -> do
                    refused <- beginClosingProject session planDigest epoch permit
                    case refused of
                        Left (SessionProjectClosing _) -> pure ()
                        other -> assertFailure ("a different closing epoch must refuse, got " <> show other)
                protectedStoreImageIn session >>= (@?= Right before)
                reopened <- openProjectJournal session planDigest
                case reopened of
                    Left (SessionProjectClosing _) -> pure (Right ())
                    other ->
                        assertFailure
                            ("a closing project must refuse a new session, got " <> show other)
            outcome @?= Right ()
    , testCase "only the matching closing epoch can become closed" $
        withCanonicalSnapshotStore $ \_canonical planDigest store -> do
            outcome <- withProtectedEntry store $ \session -> do
                permit <- expectRight =<< openProjectJournal session planDigest
                closing <- expectRight =<< beginClosingProject session planDigest 7 permit
                forM_ [5, 8] $ \epoch -> do
                    wrong <- recordClosedProject session planDigest epoch closing
                    case wrong of
                        Left (SessionProjectClosing _) -> pure ()
                        other -> assertFailure ("a different closing epoch must refuse, got " <> show other)
                closed <- expectRight =<< recordClosedProject session planDigest 7 closing
                state <- expectRight =<< readProjectJournalState session planDigest
                state @?= ClosedProject
                closed `seq` pure (Right ())
            outcome @?= Right ()
    , testCase "an uncertain lease-close write reports the exact close key and a retry converges" $
#ifdef mingw32_HOST_OS
        putStrLn "SKIP POSIX store-write denial fixture: Windows uses ACLs"
#else
        do
            uid <- getEffectiveUserID
            if uid == 0
                then putStrLn "SKIP POSIX store-write denial fixture: root bypasses mode checks"
                else withCanonicalSnapshotStore $ \canonical planDigest store ->
                    Fixture.withFixtureInstalledProject $ \project -> do
                        outcome <-
                            withProductionRoot store project ProjectUp $ \root ->
                                withBoundSnapshot canonical root $ \snapshot -> do
                                    bound <-
                                        expectRight
                                            =<< bindRunLease
                                                (productionRootUnboundLease root)
                                                snapshot
                                                pure
                                    withProtectedEntry' store $ \session -> do
                                        sessions <-
                                            expectRight =<< verifyAllSessionsClosedHere planDigest session
                                        key <- expectCloseKey "close-up-unknown"
                                        completed <-
                                            expectRight
                                                (completeProductionInvocation bound sessions)
                                        -- The acknowledgment is durable before the closing write.
                                        expectRight =<< recordProductionInvocationAcknowledgment session project bound key
                                        let records = protectedStoreRoot store </> "records"
                                            close =
                                                closeCompletedProductionInvocation
                                                    session
                                                    project
                                                    (productionRootModeLease root)
                                                    completed
                                                    key
                                        uncertain <- bracket_ (setFileMode records 0o500) (setFileMode records 0o700) close
                                        case uncertain of
                                            Right (ProductionInvocationCloseUnknown unknownKey) -> show unknownKey @?= show key
                                            other -> assertFailure ("expected an uncertain close, got " <> show other)
                                        retried <- close
                                        case retried of
                                            Right (ProductionInvocationCloseCommitted done) ->
                                                productionInvocationClosedRun done @?= boundRunLeaseRunText bound
                                            other -> assertFailure ("expected the retry to converge, got " <> show other)
                                        pure (Right ())
                        outcome @?= Right ()
#endif
    , testCase "closing a production invocation retains production mode" $
        withCanonicalSnapshotStore $ \canonical planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                closed <-
                    withProductionRoot store project ProjectUp $ \root ->
                        withBoundSnapshot canonical root $ \snapshot -> do
                            bound <-
                                expectRight
                                    =<< bindRunLease
                                        (productionRootUnboundLease root)
                                        snapshot
                                        pure
                            withProtectedEntry' store $ \session -> do
                                sessions <-
                                    expectRight =<< verifyAllSessionsClosedHere planDigest session
                                key <- expectCloseKey "close-up-1"
                                completed <-
                                    expectRight
                                        (completeProductionInvocation bound sessions)
                                outcome <-
                                    closeCompletedProductionInvocation
                                        session
                                        project
                                        (productionRootModeLease root)
                                        completed
                                        key
                                case outcome of
                                    Right (ProductionInvocationCloseCommitted done) -> do
                                        productionInvocationClosedRun done
                                            @?= boundRunLeaseRunText bound
                                        pure (Right ())
                                    other ->
                                        assertFailure
                                            ("expected a committed close, got " <> show other)
                closed @?= Right ()
                -- The invocation ended; the PROJECT did not. Production still
                -- holds the mode, which is what makes `down` keep the exclusion,
                -- so a harness run is still refused.
                swept <- recoverAbandonedHarnessRuns store project neverResolves neverResolves
                proof <- either (assertFailure . show) pure swept
                refused <-
                    withHarnessRoot
                        store
                        project
                        ProjectUp
                        (satisfiedPreconditions project)
                        proof
                        (\_ -> pure (Right ()))
                case refused of
                    Left (ModeHeldByAnother held _) -> held @?= "production"
                    other ->
                        assertFailure
                            ("a harness run must still be refused, got " <> show other)
    , testCase "a terminal invocation disposition is write-once and an identical rewrite is idempotent" $
        withCanonicalSnapshotStore $ \canonical planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <-
                    withProductionRoot store project ProjectUp $ \root ->
                        withBoundSnapshot canonical root $ \snapshot -> do
                            bound <-
                                expectRight
                                    =<< bindRunLease
                                        (productionRootUnboundLease root)
                                        snapshot
                                        pure
                            withProtectedEntry' store $ \session -> do
                                sessions <-
                                    expectRight =<< verifyAllSessionsClosedHere planDigest session
                                completed <-
                                    expectRight
                                        (completeProductionInvocation bound sessions)
                                productionInvocationCompletedRun completed @?= boundRunLeaseRunText bound
                                firstKey <- expectCloseKey "close-up-first"
                                otherKey <- expectCloseKey "close-up-other"
                                let close = closeCompletedProductionInvocation session project (productionRootModeLease root) completed
                                first <- close firstKey
                                case first of
                                    Right (ProductionInvocationCloseCommitted _) -> pure ()
                                    other -> assertFailure ("expected a committed close, got " <> show other)
                                before <- expectRight =<< protectedStoreImageIn session
                                different <- close otherKey
                                case different of
                                    Left (ModeEvidenceMismatch _ _ _) -> pure ()
                                    other -> assertFailure ("a different terminal acknowledgment must refuse, got " <> show other)
                                protectedStoreImageIn session >>= (@?= Right before)
                                again <- close firstKey
                                case again of
                                    Right (ProductionInvocationCloseCommitted _) -> pure (Right ())
                                    other -> assertFailure ("an identical rewrite must be idempotent, got " <> show other)
                outcome @?= Right ()
    , testCase "a Production mode released before the completed-invocation close refuses and leaves the lease untouched" $
        withCanonicalSnapshotStore $ \canonical planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <-
                    withProductionRoot store project ProjectUp $ \root ->
                        withBoundSnapshot canonical root $ \snapshot -> do
                            bound <-
                                expectRight
                                    =<< bindRunLease
                                        (productionRootUnboundLease root)
                                        snapshot
                                        pure
                            withProtectedEntry' store $ \session -> do
                                sessions <-
                                    expectRight =<< verifyAllSessionsClosedHere planDigest session
                                key <- expectCloseKey "close-up-mode"
                                completed <-
                                    expectRight
                                        (completeProductionInvocation bound sessions)
                                keys <- expectRight =<< listProtectedRecords session
                                modeKey <- case filter (Text.isPrefixOf "mode." . recordKeyText) keys of
                                    [only] -> pure only
                                    other -> assertFailure ("expected exactly one mode record, found " <> show (map recordKeyText other))
                                record <-
                                    maybe (assertFailure "the mode record disappeared") pure
                                        =<< expectRight =<< readProtectedRecord session modeKey
                                _ <- expectRight =<< compareAndDeleteProtectedRecord session modeKey (ExpectVersion (protectedRecordVersion record))
                                leaseBefore <- filter (Text.isPrefixOf "lease." . recordKeyText) <$> (expectRight =<< listProtectedRecords session)
                                leaseImage <- mapM (\k -> expectRight =<< readProtectedRecord session k) leaseBefore
                                closed <-
                                    closeCompletedProductionInvocation
                                        session
                                        project
                                        (productionRootModeLease root)
                                        completed
                                        key
                                case closed of
                                    Left (ModeHeldByAnother held requested) -> (held, requested) @?= ("none", "production")
                                    other -> assertFailure ("expected a held-by-another refusal, got " <> show other)
                                leaseAfter <- mapM (\k -> expectRight =<< readProtectedRecord session k) leaseBefore
                                map (fmap protectedRecordBytes) leaseAfter @?= map (fmap protectedRecordBytes) leaseImage
                                pure (Right ())
                outcome @?= Right ()
    , testCase "a Production mode re-epoched by a later invocation refuses an earlier completion proof" $
        withCanonicalSnapshotStore $ \canonical planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <-
                    withProductionRoot store project ProjectUp $ \root ->
                        withBoundSnapshot canonical root $ \snapshot -> do
                            bound <-
                                expectRight
                                    =<< bindRunLease
                                        (productionRootUnboundLease root)
                                        snapshot
                                        pure
                            withProtectedEntry' store $ \session -> do
                                sessions <-
                                    expectRight =<< verifyAllSessionsClosedHere planDigest session
                                key <- expectCloseKey "close-up-mode"
                                completed <-
                                    expectRight
                                        (completeProductionInvocation bound sessions)
                                keys <- expectRight =<< listProtectedRecords session
                                modeKey <- case filter (Text.isPrefixOf "mode." . recordKeyText) keys of
                                    [only] -> pure only
                                    other -> assertFailure ("expected exactly one mode record, found " <> show (map recordKeyText other))
                                record <-
                                    maybe (assertFailure "the mode record disappeared") pure
                                        =<< expectRight =<< readProtectedRecord session modeKey
                                _ <-
                                    expectRight
                                        =<< compareAndSwapProtectedRecord
                                            session
                                            modeKey
                                            (ExpectVersion (protectedRecordVersion record))
                                            "production\t9999"
                                leaseBefore <- filter (Text.isPrefixOf "lease." . recordKeyText) <$> (expectRight =<< listProtectedRecords session)
                                leaseImage <- mapM (\k -> expectRight =<< readProtectedRecord session k) leaseBefore
                                closed <-
                                    closeCompletedProductionInvocation
                                        session
                                        project
                                        (productionRootModeLease root)
                                        completed
                                        key
                                case closed of
                                    Left (ModeEpochMismatch _ stored) -> stored @?= 9999
                                    other -> assertFailure ("expected an epoch mismatch, got " <> show other)
                                leaseAfter <- mapM (\k -> expectRight =<< readProtectedRecord session k) leaseBefore
                                map (fmap protectedRecordBytes) leaseAfter @?= map (fmap protectedRecordBytes) leaseImage
                                pure (Right ())
                outcome @?= Right ()
    , testCase "a completion proof taken for another plan refuses without a store mutation" $
        withCanonicalSnapshotStore $ \canonical planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <-
                    withProductionRoot store project ProjectUp $ \root ->
                        withBoundSnapshot canonical root $ \snapshot -> do
                            bound <-
                                expectRight
                                    =<< bindRunLease
                                        (productionRootUnboundLease root)
                                        snapshot
                                        pure
                            withProtectedEntry' store $ \session -> do
                                otherPlan <- expectRight =<< verifyAllSessionsClosedHere "other-plan" session
                                before <- protectedStoreImageIn session
                                case completeProductionInvocation bound otherPlan of
                                    Left refusal -> refusal @?= ModeSnapshotMismatch planDigest "other-plan"
                                    Right _ -> assertFailure "a proof for another plan completed the invocation"
                                protectedStoreImageIn session >>= (@?= before)
                                pure (Right ())
                outcome @?= Right ()
    , testCase "a completed invocation whose lease record was rewritten refuses definitively" $
        withCanonicalSnapshotStore $ \canonical planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                outcome <-
                    withProductionRoot store project ProjectUp $ \root ->
                        withBoundSnapshot canonical root $ \snapshot -> do
                            bound <-
                                expectRight
                                    =<< bindRunLease
                                        (productionRootUnboundLease root)
                                        snapshot
                                        pure
                            withProtectedEntry' store $ \session -> do
                                sessions <-
                                    expectRight =<< verifyAllSessionsClosedHere planDigest session
                                key <- expectCloseKey "close-up-rewritten"
                                completed <-
                                    expectRight
                                        (completeProductionInvocation bound sessions)
                                keys <- expectRight =<< listProtectedRecords session
                                leaseKey <- case filter (Text.isPrefixOf "lease." . recordKeyText) keys of
                                    [only] -> pure only
                                    other -> assertFailure ("expected exactly one lease record, found " <> show (map recordKeyText other))
                                record <-
                                    maybe (assertFailure "the lease record disappeared") pure
                                        =<< expectRight =<< readProtectedRecord session leaseKey
                                _ <-
                                    expectRight
                                        =<< compareAndSwapProtectedRecord
                                            session
                                            leaseKey
                                            (ExpectVersion (protectedRecordVersion record))
                                            "rewritten"
                                closed <-
                                    closeCompletedProductionInvocation
                                        session
                                        project
                                        (productionRootModeLease root)
                                        completed
                                        key
                                case closed of
                                    Left (ModeEvidenceMismatch _ _ _) -> pure (Right ())
                                    other ->
                                        assertFailure
                                            ("expected a definite refusal, got " <> show other)
                outcome @?= Right ()
    , testCase "a harness close authorization presented a proof for another plan refuses without a store mutation" $
        withCanonicalSnapshotStore $ \canonical planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                proof <- sweep store project
                outcome <-
                    withHarnessRoot store project ProjectUp (satisfiedPreconditions project) proof $
                        \root -> do
                            let unbound = harnessRootUnboundLease root
                            _ <- expectRight =<< persistCanonicalPlanSnapshot unbound 1 canonical
                            verifyPlanSnapshot unbound $ \snapshot -> do
                                bound <- expectRight =<< bindRunLease unbound snapshot pure
                                preEffect <- expectRight =<< verifyBoundRunHasNoProjectResourcesAcquired bound
                                withProtectedEntry' store $ \session -> do
                                    otherPlan <- expectRight =<< verifyAllSessionsClosedHere "other-plan" session
                                    before <- protectedStoreImageIn session
                                    refused <-
                                        authorizeHarnessClose
                                            session
                                            project
                                            (currentHarnessCloseRoot root)
                                            (harnessRootModeLease root)
                                            bound
                                            otherPlan
                                            preEffect
                                    case refused of
                                        Left refusal -> refusal @?= ModeSnapshotMismatch planDigest "other-plan"
                                        Right _ -> assertFailure "a proof for another plan authorized the close"
                                    protectedStoreImageIn session >>= (@?= before)
                                    expectRight
                                        =<< closeHarnessRun
                                            session
                                            project
                                            (currentHarnessCloseRoot root)
                                            (harnessRootModeLease root)
                                            preEffect
                                    pure (Right ())
                outcome @?= Right ()
    , testCase "a pre-effect proof cannot authorize settled close, and its short close frees the project for the next run" $
        withCanonicalSnapshotStore $ \canonical planDigest store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                proof <- sweep store project
                outcome <-
                    withHarnessRoot store project ProjectUp (satisfiedPreconditions project) proof $
                        \root -> do
                            let run = harnessRootRunId root
                                unbound = harnessRootUnboundLease root
                            _ <-
                                expectRight
                                    =<< persistCanonicalPlanSnapshot unbound 1 canonical
                            verifyPlanSnapshot unbound $ \snapshot -> do
                                bound <- expectRight =<< bindRunLease unbound snapshot pure
                                preEffect <-
                                    expectRight
                                        =<< verifyBoundRunHasNoProjectResourcesAcquired bound
                                withProtectedEntry' store $ \session -> do
                                    sessions <-
                                        expectRight =<< verifyAllSessionsClosedHere planDigest session
                                    imageBefore <- expectRight =<< protectedStoreImageIn session
                                    refused <-
                                        authorizeHarnessClose
                                            session
                                            project
                                            (currentHarnessCloseRoot root)
                                            (harnessRootModeLease root)
                                            bound
                                            sessions
                                            preEffect
                                    imageAfter <- expectRight =<< protectedStoreImageIn session
                                    imageAfter @?= imageBefore
                                    case refused of
                                        Left (ModeClosureMismatch expected observed) -> do
                                            expected @?= "settled destroy"
                                            observed @?= "pre-effect refusal"
                                        other ->
                                            assertFailure
                                                ("expected settled-close evidence refusal, got " <> show other)
                                    expectRight
                                        =<< closeHarnessRun
                                            session
                                            project
                                            (currentHarnessCloseRoot root)
                                            (harnessRootModeLease root)
                                            preEffect
                                    pure (Right (runIdText run))
                firstRun <- expectRight outcome
                -- Mode was released only after the lease closed, so a fresh run
                -- can now take it.
                swept <- recoverAbandonedHarnessRuns store project neverResolves neverResolves
                next <- either (assertFailure . show) pure swept
                again <-
                    withHarnessRoot
                        store
                        project
                        ProjectUp
                        (satisfiedPreconditions project)
                        next
                        (\root -> pure (Right (runIdText (harnessRootRunId root))))
                secondRun <- expectRight again
                assertBool
                    "successive Harness acquisitions have distinct run identities"
                    (firstRun /= secondRun)
    ]

{- | The completeness proof at the case's admitted plan digest, with its phantom indices
pinned so each use site does not need an annotation.
-}
verifyAllSessionsClosedHere ::
    Text ->
    ProtectedSession session ->
    IO (Either SessionError (VerifiedAllSessionsClosed scope planId))
verifyAllSessionsClosedHere planDigest session = verifyAllSessionsClosed session planDigest

-- Fixtures -------------------------------------------------------------------------------------

withStore :: (ProtectedStore -> IO ()) -> IO ()
withStore use =
    withSystemTempDirectory "hostbootstrap-authority" $ \directory -> do
        opened <- openProtectedStore (directory </> "authority")
        case opened of
            Left failure -> assertFailure (show failure)
            Right store -> use store

withRoot ::
    ProtectedStore ->
    ProjectVerb verb ->
    ( forall projectId session brokerGeneration.
      InstalledProjectIdentity projectId ->
      ProtectedSession session ->
      RootInvocationAuthority (Production projectId) brokerGeneration verb ->
      IO (Either AuthorityError ())
    ) ->
    IO ()
withRoot store verb use = do
    outcome <- Fixture.withFixtureInstalledProject $ \project ->
        withProductionRoot store project verb $ \root -> do
            admitted <-
                withAuthorityEntry store $ \session ->
                    use project session (productionRootAuthority root)
            pure (either (Left . ModeAuthorityFailure) Right admitted)
    case outcome of
        Left failure -> assertFailure (show failure)
        Right () -> pure ()

{- | The authority-error flavoured protected bracket. 'withProtectedEntry'
reports store failures, so a case that works in authority errors wraps them.
-}
withAuthorityEntry ::
    ProtectedStore ->
    (forall session. ProtectedSession session -> IO (Either AuthorityError result)) ->
    IO (Either AuthorityError result)
withAuthorityEntry store action = do
    outcome <- withProtectedEntry store (fmap Right . action)
    pure (either (Left . AuthorityStoreFailure) id outcome)

{- | The mode-error flavoured protected bracket, so a mode case can run several
record operations under one exclusive entry.
-}
withProtectedEntry' ::
    ProtectedStore ->
    (forall session. ProtectedSession session -> IO (Either ModeError result)) ->
    IO (Either ModeError result)
withProtectedEntry' store action = do
    outcome <- withProtectedEntry store (fmap Right . action)
    pure (either (Left . ModeStoreFailure) id outcome)

{- | Retain one genuinely admitted snapshot for the entire case. Its fixture
profile is separate from the subject store, whose profile slot may be the
refusal under test.
-}
withCanonicalSnapshotStore ::
    (CanonicalPlanSnapshot -> Text -> ProtectedStore -> IO ()) ->
    IO ()
withCanonicalSnapshotStore use =
    Fixture.withFixtureProjectPlan testStepPlan $ \plan -> do
        let canonical = Fixture.canonicalSnapshotFromProjectPlan plan
            planDigest = canonicalPlanSnapshotDigest canonical
        withStore (use canonical planDigest)

testStepPlan :: StepPlan
testStepPlan =
    either
        (error . show)
        id
        ( mkStepPlan
            [ descendsVia localContext (deployVMStep "vm" (StepFrame "host" "Host") (const (pure StepChanged)))
            , contextInitStep "context" (StepFrame "vm" "VM") (const (pure StepChanged))
            ]
        )

alternateTestStepPlan :: StepPlan
alternateTestStepPlan =
    either
        (error . show)
        id
        (mkStepPlan [contextInitStep "context" (StepFrame "host" "Host") (const (pure StepChanged))])

satisfiedPreconditions :: InstalledProjectIdentity projectId -> HarnessPreconditions
satisfiedPreconditions project =
    harnessPreconditions project "/nonexistent-hostbootstrap-dir" (pure False)

{- | A fold callback that resolves nothing, so the sweep must refuse rather than
report a vacuous success.
-}
neverResolves :: VerifiedIncompleteRunLease projectId -> IO (Either ModeError ())
neverResolves _ = pure (Right ())

{- | Resolve a reopened run the one way this sprint can prove is safe: its own
records show it acquired nothing, so its lease and mode close under the
reopening's own 'RecoveredHarnessClose' authority.
-}
resolveNothingAcquired ::
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    AbandonedHarnessRun projectId oldRunId specDigest planDigest planId brokerGeneration ->
    IO (Either ModeError ())
resolveNothingAcquired store project reopened = do
    proved <-
        verifyBoundRunHasNoProjectResourcesAcquired
            (abandonedHarnessBoundLease reopened)
    case proved of
        Left failure -> pure (Left failure)
        Right evidence ->
            withProtectedEntry' store $ \session ->
                closeHarnessRun
                    session
                    project
                    (abandonedHarnessCloseRoot reopened)
                    (abandonedHarnessModeLease reopened)
                    evidence

{- | Open a harness run and abandon it: the mode and unbound lease are recorded
and never closed, exactly as a hard kill leaves them.
-}
abandonHarnessRun :: ProtectedStore -> InstalledProjectIdentity projectId -> IO Text
abandonHarnessRun store project = do
    proof <- sweep store project
    outcome <-
        withHarnessRoot
            store
            project
            ProjectUp
            (satisfiedPreconditions project)
            proof
            (\root -> pure (Right (runIdText (harnessRootRunId root))))
    either (assertFailure . show) pure outcome

abandonedModeRepair :: Bool -> IO ()
abandonedModeRepair retainClosedLease =
    withStore $ \store ->
        Fixture.withFixtureInstalledProject $ \project -> do
            run <- abandonHarnessRun store project
            (leaseKey, heldMode) <- projectRunRecordKeys project run
            lease <- profileFixtureRecord store leaseKey
            let expectation = ExpectVersion (protectedRecordVersion lease)
            if retainClosedLease
                then do
                    epoch <- maybe (assertFailure "expected the real unbound lease") pure
                        (ByteString.stripPrefix "unbound\t" (protectedRecordBytes lease))
                    _ <- expectRight =<< withProtectedEntry store
                        (\session -> compareAndSwapProtectedRecord session leaseKey expectation ("closed\t" <> epoch))
                    pure ()
                else expectRight =<< withProtectedEntry store
                    (\session -> compareAndDeleteProtectedRecord session leaseKey expectation)
            _ <- profileFixtureRecord store heldMode
            retained <- readModeRecord store leaseKey
            let unexpected _ = assertFailure "a split close invoked an abandoned-resource callback"
            lockName <- expectRight (mkRecordName (installedProjectName project))
            acquired <- withRunLiveness store lockName $ do
                proof <- expectRight =<< recoverAbandonedHarnessRuns store project unexpected unexpected
                closedAbandonedHarnessRunsCount proof @?= 0
                readModeRecord store heldMode >>= (@?= Right Nothing)
                readModeRecord store leaseKey >>= (@?= retained)
                admitted <- withHarnessRoot store project ProjectUp (satisfiedPreconditions project) proof
                    (\root -> pure (Right (runIdText (harnessRootRunId root))))
                successor <- expectRight admitted
                assertBool "the admitted root must be a distinct run" (successor /= run)
            acquired @?= Right (Just ())

projectRunRecordKeys :: InstalledProjectIdentity projectId -> Text -> IO (RecordKey, RecordKey)
projectRunRecordKeys project run = do
    encodedProject <- expectRight (mkRecordName (installedProjectName project))
    encodedRun <- expectRight (mkRecordName run)
    lease <- expectKey ("lease." <> encodedProject <> recordTupleSeparator <> encodedRun)
    mode <- expectKey ("mode." <> encodedProject)
    pure (lease, mode)

-- | Seed one acquisition-shaped row without relying on its payload codec.
writeAcquisitionShapedRecord ::
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    Text ->
    Text ->
    ByteString.ByteString ->
    IO RecordKey
writeAcquisitionShapedRecord store project run suffix payload = do
    key <-
        expectKey
            ( "acquisition."
                <> installedProjectName project
                <> recordTupleSeparator
                <> run
                <> recordTupleSeparator
                <> suffix
            )
    written <-
        withProtectedEntry store $ \session ->
            compareAndSwapProtectedRecord session key ExpectAbsent payload
    _ <- either (assertFailure . show) pure written
    pure key

{- | Exact key/version/payload image used to prove a refused sweep changed
neither the offending row nor its mode and lease ownership records.
-}
protectedStoreImage :: ProtectedStore -> IO [(Text, Word64, ByteString.ByteString)]
protectedStoreImage store =
    expectRight =<< withProtectedEntry store protectedStoreImageIn

protectedStoreImageIn :: ProtectedSession session -> IO (Either ProtectedError [(Text, Word64, ByteString.ByteString)])
protectedStoreImageIn session = do
    listed <- listProtectedRecords session
    case listed of
        Left failure -> pure (Left failure)
        Right keys -> do
            records <- traverse (readProtectedRecord session) keys
            pure $ do
                present <- sequence records
                Right
                    [ ( recordKeyText key
                      , recordVersionWord (protectedRecordVersion record)
                      , protectedRecordBytes record
                      )
                    | (key, Just record) <- zip keys present
                    ]

-- | The empty-sweep proof a fresh store always yields.
sweep ::
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    IO (ClosedAbandonedHarnessRuns projectId)
sweep store project = do
    swept <- recoverAbandonedHarnessRuns store project neverResolves neverResolves
    either (assertFailure . show) pure swept

{- | The same, but bound to a plan snapshot before the kill. It also hands back
the broker generation the abandoned run held, so a reopening can be shown to run
on a strictly fresher one.
-}
abandonBoundHarnessRun ::
    CanonicalPlanSnapshot ->
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    IO (Text, Word64)
abandonBoundHarnessRun canonical store project =
    abandonBoundHarnessRunWith canonical store project (\_ -> pure (Right ()))

-- Read-only compatibility cases present legacy wire bytes without an open
-- journal. The production authorizer can no longer write this old shape.
retainLegacyHarnessClosingFixture ::
    ProtectedSession session -> InstalledProjectIdentity projectId -> RunId runId -> Word64 ->
    IO (Either ModeError ())
retainLegacyHarnessClosingFixture session project run epoch = do
    encodedProject <- expectRight (mkRecordName (installedProjectName project))
    encodedRun <- expectRight (mkRecordName (runIdText run))
    key <- expectKey ("invocation." <> encodedProject <> recordTupleSeparator <> encodedRun)
    _ <- expectRight =<< compareAndSwapProtectedRecord session key ExpectAbsent
        (TextEncoding.encodeUtf8 ("closing\t" <> Text.pack (show epoch)))
    pure (Right ())

abandonBoundHarnessRunWith ::
    CanonicalPlanSnapshot ->
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    (forall runId. RunId runId -> IO (Either ModeError ())) ->
    IO (Text, Word64)
abandonBoundHarnessRunWith canonical store project afterBinding = do
    abandonBoundHarnessRootWith canonical store project (afterBinding . harnessRootRunId)

abandonBoundHarnessRootWith ::
    CanonicalPlanSnapshot -> ProtectedStore -> InstalledProjectIdentity projectId ->
    (forall runId brokerGeneration. HarnessRoot projectId runId brokerGeneration VerbUp -> IO (Either ModeError ())) ->
    IO (Text, Word64)
abandonBoundHarnessRootWith canonical store project afterBinding = do
    proof <- sweep store project
    outcome <-
        withHarnessRoot
            store
            project
            ProjectUp
            (satisfiedPreconditions project)
            proof
            ( \root -> do
                let run = harnessRootRunId root
                    unbound = harnessRootUnboundLease root
                persisted <- persistCanonicalPlanSnapshot unbound 1 canonical
                case persisted of
                    Left failure -> pure (Left failure)
                    Right () ->
                        verifyPlanSnapshot unbound $ \snapshot -> do
                            bound <-
                                bindRunLease
                                    unbound
                                    snapshot
                                    ( \_ ->
                                        pure
                                            ( runIdText run
                                            , brokerEpochWord
                                                (projectModeLeaseEpoch (harnessRootModeLease root))
                                            )
                                    )
                            result <- expectRight bound
                            continued <- afterBinding root
                            pure (fmap (const result) continued)
            )
    either (assertFailure . show) pure outcome

abandonedCatalogReplayCase :: String -> IO ()
abandonedCatalogReplayCase variant =
    withCanonicalSnapshotStore $ \canonical lineage store ->
        Fixture.withFixtureInstalledProject $ \project -> do
            let journalPlan = "fixture:child-plan"
                frame = "vm"
                resource = "resource"
                word = LazyByteString.toStrict . Builder.toLazyByteString . Builder.word64BE
                text = frameWire . TextEncoding.encodeUtf8
                framedWord = frameWire . word
                member disposition = ByteString.concat $
                    map text ["hostbootstrap/resource-record-bundle", "1", journalPlan, frame, resource, "7", resource, "3", "running", "fixture", disposition]
                predecessor = member "owned"
                successor = member "released"
                storeName = protectedStoreIdentityText (protectedStoreIdentity store)
            resourceKey <- expectRight (resourceRecordKey journalPlan frame resource) >>= expectKey
            report <- expectRight (Teardown.renderTeardownObservations [(resource, Teardown.TeardownReleased)])
            observation <- expectRight (RootedWire.renderRootedReverseObservationKernel (RootedWire.RootedReverseObservation resource report [RootedWire.RootedReverseResource frame resource predecessor successor]))
            (run, originalGeneration) <- abandonBoundHarnessRootWith canonical store project $ \root -> do
                let epoch = rootAuthorityEpoch (harnessRootAuthority root)
                    generation = brokerEpochWord epoch
                    projectName = installedProjectName project
                    profile = "harness:" <> runIdText (harnessRootRunId root)
                    catalog = "catalog/" <> projectName <> "/" <> profile <> "/" <> Text.pack (show generation)
                    claim = if variant == "refuses a catalog from another store" then "another-store" else storeName
                    missingEdge = variant == "refuses a catalog missing a child edge"
                    wire = ByteString.concat
                        ( [ text "hostbootstrap/rooted-plan-catalog", word 1, text projectName, text profile, word generation
                          , text claim, text (canonicalPlanSnapshotSpecDigest canonical), text lineage, text "host"
                          ] <> if missingEdge
                              then [word 0]
                              else [word 1, text "host", text frame, text journalPlan, text journalPlan, text (Text.replicate 64 "f"), text (Text.replicate 64 "f"), word 0]
                        )
                    token = Handoff.childConfigDigest (ByteString.concat [text "hostbootstrap/rooted-frame-session-token", framedWord 2, text "direct", text lineage, text catalog, text frame, text "destroy", framedWord 1, text frame])
                    opening = ByteString.concat [text "hostbootstrap/rooted-frame-session", framedWord 1, text "opened", text lineage, text catalog, text frame, text "destroy", text token, text "open", framedWord 1, framedWord 1, text frame]
                    nonce = ByteString.replicate 32 42
                    attached = ByteString.concat [text "hostbootstrap/rooted-frame-session", framedWord 1, text "attached", frameWire opening, text lineage, text catalog, framedWord 1, text frame, frameWire nonce, text (Text.replicate 64 "e")]
                    scoped = token <> "-" <> Handoff.childConfigDigest nonce
                    checkpointToken = if "legacy" `Text.isInfixOf` Text.pack variant then token else scoped
                catalogKey <- expectRight (mkRecordName catalog) >>= expectKey
                frameKey <- expectRight (SessionKernel.rootedDirectFrameSessionKeyKernel lineage catalog frame)
                checkpoint <- expectRight (SessionKernel.rootedSettlementKeyKernel lineage catalog frame checkpointToken resource 3)
                withProtectedEntry' store $ \session -> do
                    permit <- expectRight =<< openProjectJournal session journalPlan
                    fence <- expectRight =<< establishInitialFence session permit 1
                    (oldSession, opened) <- expectRight =<< openOperationSession session epoch journalPlan (token <> "-f1") permit
                    intent <- expectRight =<< registerOperationIntent session oldSession resource NoHistory opened
                    expectRight =<< withPreparedGate session oldSession epoch fence resource "EffectOutcomeUnknown" intent (\_ _ -> pure (Right ()))
                    _ <- expectRight =<< compareAndSwapProtectedRecord session catalogKey ExpectAbsent wire
                    openingVersion <- expectRight =<< compareAndSwapProtectedRecord session frameKey ExpectAbsent opening
                    _ <- expectRight =<< compareAndSwapProtectedRecord session frameKey (ExpectVersion openingVersion) attached
                    owned <- expectRight =<< compareAndSwapProtectedRecord session resourceKey ExpectAbsent predecessor
                    when (variant == "settles a legacy child release with its independently retained successor") $ do
                        _ <- expectRight =<< compareAndSwapProtectedRecord session resourceKey (ExpectVersion owned) successor
                        pure ()
                    when (variant /= "retains a child without a checkpoint") $ do
                        let row = TestRootedSession.rootedSettlementHeaderKernel lineage catalog frame checkpointToken resource 3 <> frameWire observation
                        _ <- expectRight =<< compareAndSwapProtectedRecord session checkpoint ExpectAbsent row
                        pure ()
                    pure (Right ())
            before <- protectedStoreImage store
            callbacks <- newIORef (0 :: Int)
            recovered <- recoverAbandonedHarnessRuns store project neverResolves $ \lease ->
                withAbandonedHarnessRun store project lease $ \reopened -> do
                    modifyIORef' callbacks (+ 1)
                    let generation = brokerEpochWord (abandonedHarnessBroker reopened)
                        prefix = "catalog/" <> installedProjectName project <> "/harness:" <> run <> "/"
                        key epoch = expectRight (mkRecordName (prefix <> Text.pack (show epoch))) >>= expectKey
                        header epoch = ByteString.concat
                            [ text "hostbootstrap/rooted-plan-catalog", word 1, text (installedProjectName project)
                            , text ("harness:" <> run), word epoch
                            ]
                    originalKey <- key originalGeneration
                    reboundKey <- key generation
                    withProtectedEntry' store $ \session -> do
                        Just original <- expectRight =<< readProtectedRecord session originalKey
                        Just rebound <- expectRight =<< readProtectedRecord session reboundKey
                        (recordVersionWord (protectedRecordVersion original), recordVersionWord (protectedRecordVersion rebound)) @?= (1, 1)
                        assertBool "the reopened catalog advanced the original epoch" (generation > originalGeneration)
                        ByteString.stripPrefix (header generation) (protectedRecordBytes rebound)
                            @?= ByteString.stripPrefix (header originalGeneration) (protectedRecordBytes original)
                        pure (Right ())
            let settled =
                    variant `elem`
                        ["settles an interrupted child release", "settles a legacy child release with its independently retained successor"]
            case (variant, (() <$ recovered)) of
                (_, Left (ModeRecoveryRequired retained)) | settled -> retained @?= run
                ("refuses a legacy unscoped checkpoint before the resource successor", Left (ModeSessionFailure (SessionKernel.SessionRecordCorrupt reason))) -> do
                    reason @?= "the legacy rooted checkpoint has no independently verified resource successor"
                    protectedStoreImage store >>= (@?= before)
                ("refuses a catalog from another store", Left (ModeMalformedRecord reason)) ->
                    assertBool (Text.unpack reason) ("the recorded manifest names another root" `Text.isInfixOf` reason)
                ("refuses a catalog missing a child edge", Left (ModeMalformedRecord reason)) ->
                    reason @?= "the recorded child catalog differs from the root snapshot topology"
                ("retains a child without a checkpoint", Left (ModeSessionFailure (SessionKernel.SessionUnclassifiedPhase key phase))) ->
                    (key, phase) @?= (resource, "EffectOutcomeUnknown")
                other -> assertFailure ("unexpected abandoned child recovery: " <> show other)
            readIORef callbacks >>= (@?= if settled then 1 else 0)
            checked <- expectRight =<< withProtectedEntry store (\session -> do
                manifest <- expectRight =<< verifySessionManifest session journalPlan
                [child] <- pure (manifestSessions manifest)
                manifestSessionIsOpen child @?= not settled
                phase <- expectRight =<< SessionKernel.readManifestOperationPhase session journalPlan (manifestSessionId child) resource
                phase @?= Just (if settled then "Released" else "EffectOutcomeUnknown")
                observed <- expectRight =<< readProtectedRecord session resourceKey
                fmap protectedRecordBytes observed @?= Just (if settled then successor else predecessor)
                pure (Right ()))
            pure checked

catalogResourceAddressCase :: IO ()
catalogResourceAddressCase =
    withCanonicalResourceFixtureFor steps $ \canonical members ->
        withStore $ \store ->
            Fixture.withFixtureInstalledProject $ \project -> do
                let childPlan = "fixture:child-plan"
                    lineage = canonicalPlanSnapshotDigest canonical
                    cluster = "core:deploy-kind"
                    word = LazyByteString.toStrict . Builder.toLazyByteString . Builder.word64BE
                    text = frameWire . TextEncoding.encodeUtf8
                [provider, (rootChildAddress, rootChildBytes)] <- pure members
                childAddress <- expectRight (resourceRecordKey childPlan "vm" cluster)
                childKey <- expectKey childAddress
                rootChildKey <- expectKey rootChildAddress
                providerKey <- expectKey (fst provider)
                let childBytes = replaceFrame 2 (TextEncoding.encodeUtf8 childPlan) rootChildBytes
                _ <- abandonBoundHarnessRootWith canonical store project $ \root -> do
                    let generation = brokerEpochWord (rootAuthorityEpoch (harnessRootAuthority root))
                        projectName = installedProjectName project
                        profile = "harness:" <> runIdText (harnessRootRunId root)
                        catalog = "catalog/" <> projectName <> "/" <> profile <> "/" <> Text.pack (show generation)
                        wire = ByteString.concat
                            [ text "hostbootstrap/rooted-plan-catalog", word 1, text projectName, text profile, word generation
                            , text (protectedStoreIdentityText (protectedStoreIdentity store)), text (canonicalPlanSnapshotSpecDigest canonical)
                            , text lineage, text "host", word 1, text "host", text "vm", text childPlan, text childPlan
                            , text (Text.replicate 64 "f"), text (Text.replicate 64 "f"), word 0
                            ]
                    catalogKey <- expectRight (mkRecordName catalog) >>= expectKey
                    withProtectedEntry' store $ \session -> do
                        _ <- expectRight =<< compareAndSwapProtectedRecord session catalogKey ExpectAbsent wire
                        _ <- expectRight =<< compareAndSwapProtectedRecord session childKey ExpectAbsent childBytes
                        pure (Right ())
                swept <- recoverAbandonedHarnessRuns store project neverResolves $ \lease ->
                    withAbandonedHarnessRun store project lease $ \reopened -> do
                        refused <- verifyAbandonedHarnessRunHasNoResourcesAcquired reopened
                        (() <$ refused) @?= Left (ModeEffectsRecorded childAddress)
                        _ <- expectRight =<< withProtectedEntry store
                            (\session -> compareAndSwapProtectedRecord session providerKey ExpectAbsent (snd provider))
                        expectRight =<< withRehydratedAbandonedHarnessResourceSet store reopened (\set -> do
                            let (_, callbacks) = foldRehydratedResourceSet set []
                                    (\acc handle receipt -> recordFixtureRecoveredResourceReleased store (abandonedHarnessBroker reopened) handle receipt : acc)
                                    (\acc _released -> acc)
                            length callbacks @?= 2
                            mapM_ (\release -> expectRight =<< release) callbacks
                            pure (Right ()))
                        releasedChild <- profileFixtureRecord store childKey
                        predecessor <- expectRight =<< withProtectedEntry store (\session ->
                            compareAndSwapProtectedRecord session childKey (ExpectVersion (protectedRecordVersion releasedChild)) childBytes)
                        duplicate <- expectRight =<< withProtectedEntry store
                            (\session -> compareAndSwapProtectedRecord session rootChildKey ExpectAbsent rootChildBytes)
                        refusedDuplicate <- withRehydratedAbandonedHarnessResourceSet store reopened $ \_ ->
                            assertFailure "a root copy granted a second child resource"
                        case refusedDuplicate of
                            Left (ModeMalformedRecord reason) ->
                                assertBool "a record under the wrong plan address refuses" ("belongs to another plan" `Text.isInfixOf` reason)
                            Left failure -> assertFailure ("unexpected duplicate-resource refusal: " <> show failure)
                            Right () -> assertFailure "the duplicate resource was admitted"
                        retainedDuplicate <- profileFixtureRecord store rootChildKey
                        protectedRecordBytes retainedDuplicate @?= rootChildBytes
                        retainedChild <- profileFixtureRecord store childKey
                        protectedRecordBytes retainedChild @?= childBytes
                        protectedRecordVersion retainedChild @?= predecessor
                        _ <- expectRight =<< withProtectedEntry store
                            (\session -> compareAndDeleteProtectedRecord session rootChildKey (ExpectVersion duplicate))
                        withRehydratedAbandonedHarnessResourceSet store reopened $ \set -> do
                            let (_, (owned, released)) = foldRehydratedResourceSet set (0 :: Int, 0 :: Int)
                                    (\(count, tombstones) _handle _receipt -> (count + 1, tombstones))
                                    (\(count, tombstones) _released -> (count, tombstones + 1))
                            (owned, released) @?= (0, 2)
                            pure (Right ())
                case swept of
                    Left ModeRecoveryRequired{} -> pure ()
                    other -> assertFailure ("the test left a bound lease deliberately: " <> show other)
                child <- profileFixtureRecord store childKey
                protectedRecordBytes child @?= replaceFrame 10 "released" childBytes
                parent <- profileFixtureRecord store providerKey
                protectedRecordBytes parent @?= replaceFrame 10 "released" (snd provider)
                observed <- expectRight =<< withProtectedEntry store (\session -> readProtectedRecord session rootChildKey)
                fmap protectedRecordBytes observed @?= Nothing
  where
    steps = either (error . show) id $ mkStepPlan
        [ descendsVia localContext (deployVMStep "provider" (StepFrame "host" "Host") (const (pure StepChanged)))
        , deployKindStep "cluster" (StepFrame "vm" "VM") (const (pure StepChanged))
        ]

-- Helpers ---------------------------------------------------------------------------------------

{- | Persist a run's plan snapshot and hand back the verified value, which is
the only thing 'bindRunLease' accepts.
-}

-- ---------------------------------------------------------------------------
-- Plan migration

{- | The revision-carry algebra: the profile, the candidate, the freeze, the
activation compare-and-swap, and the configless post-CAS recovery.

The cases are ordered the way the protocol is, and each one names the state a
crash at that point would leave — because the whole reason the protocol has this
many durable steps is that every gap between two of them has to be recoverable.
-}
migrationCases :: [TestTree]
migrationCases =
    [ testCase "the migration profile refuses a mismatched broker epoch" $
        withFreshMigrationSource $ \project root snapshot bound ->
            withStore $ \otherStore -> do
                _ <- expectRight =<< withProductionRoot otherStore project ProjectUp (\_ -> pure (Right ()))
                outcome <- withProductionRoot otherStore project ProjectUp $ \otherRoot -> do
                    let otherMode = productionRootModeLease otherRoot
                        expected = brokerEpochWord (projectModeLeaseEpoch otherMode)
                        observed = brokerEpochWord (rootAuthorityEpoch (productionRootAuthority root))
                    assertBool "fixture must use distinct broker epochs" (expected /= observed)
                    (() <$ withProjectUpMigrationProfile (productionRootAuthority root) (unsafeCoerce otherMode) bound snapshot)
                        @?= Left (ModeEpochMismatch expected observed)
                    pure (Right ())
                outcome @?= Right ()
    , testCase "the migration profile refuses a snapshot for a different run" $
        withFreshMigrationSource $ \project root _snapshot bound ->
            withCanonicalSnapshotStore $ \canonical _ _ ->
                withStore $ \otherStore -> do
                    outcome <- withFreshHarnessRoot otherStore project $ \harness -> do
                        let unbound = harnessRootUnboundLease harness
                        _ <- expectRight =<< persistCanonicalPlanSnapshot unbound 1 canonical
                        verifyPlanSnapshot unbound $ \other -> do
                            let run = runIdText (harnessRootRunId harness)
                            planSnapshotRunText other @?= run
                            (() <$ withProjectUpMigrationProfile (productionRootAuthority root) (productionRootModeLease root) bound (unsafeCoerce other))
                                @?= Left (ModeSnapshotMismatch "production" run)
                            pure (Right ())
                    outcome @?= Right ()
    , testCase "the migration profile refuses a snapshot with another specification digest" $
        withFreshMigrationSource $ \project root snapshot bound ->
            withAlternateMigrationSpecSnapshot project $ \other -> do
                let expected = planSnapshotSpecDigest snapshot
                    observed = planSnapshotSpecDigest other
                planSnapshotRunText other @?= "production"
                assertBool "fixture must use a distinct specification" (expected /= observed)
                (() <$ withProjectUpMigrationProfile (productionRootAuthority root) (productionRootModeLease root) bound (unsafeCoerce other))
                    @?= Left (ModeSnapshotMismatch expected observed)
    , testCase "the migration profile refuses a snapshot with another plan digest" $
        withFreshMigrationSource $ \_ root snapshot bound ->
            Fixture.withFixtureProjectPlanRoot migrationCandidateStepPlan $ \_store _project otherRoot plan -> do
                outcome <- withBoundSnapshot (Fixture.canonicalSnapshotFromProjectPlan plan) otherRoot $ \other -> do
                    let expected = planSnapshotPlanDigest snapshot
                        observed = planSnapshotPlanDigest other
                    planSnapshotSpecDigest other @?= planSnapshotSpecDigest snapshot
                    assertBool "fixture must use a distinct plan" (expected /= observed)
                    (() <$ withProjectUpMigrationProfile (productionRootAuthority root) (productionRootModeLease root) bound (unsafeCoerce other))
                        @?= Left (ModeSnapshotMismatch expected observed)
                    pure (Right ())
                outcome @?= Right ()
    , testCase "a migration onto the exact same canonical plan is refused before freeze" $
        Fixture.withFixtureProjectPlanRoot alternateTestStepPlan $ \store project root oldPlan -> do
            let oldSnapshot = renderSnapshot oldPlan
                oldRoot = stablePlanSnapshotRoot oldSnapshot
                oldDigest = stablePlanSnapshotDigest oldSnapshot
            opened <-
                withPersistedPlanSnapshot
                    (productionRootAuthority root)
                    (productionRootUnboundLease root)
                    oldPlan
                    ( \verified _boundPlan _binding bound _recovery ->
                        case withProjectUpMigrationProfile (productionRootAuthority root) (productionRootModeLease root) bound verified of
                            Left failure -> pure (Left failure)
                            Right profile -> withProtectedEntry' store $ \session -> do
                                    rooted <- withCanonicalProjectRoot (oldRoot </> "fixture.dhall") oldRoot $ \candidateRoot ->
                                        withProductionProjectCodec @Fixture.ProjectConfig $ \codec -> do
                                            canonicalProjectRootPath candidateRoot @?= oldRoot
                                            let value = Fixture.defaultProjectConfig (installedProjectName project) (Text.pack (canonicalProjectRootPath candidateRoot)) Context.HostOrchestrator
                                            validated <- withValidatedConfig codec value $ \wire config -> do
                                                validatedConfigDigest config @?= canonicalPlanSnapshotConfigDigest (Fixture.canonicalSnapshotFromProjectPlan oldPlan)
                                                drafts <-
                                                    either (fail . show) pure $
                                                        planDraftsFromValidatedBuilder candidateRoot config (\_ _ -> Right alternateTestStepPlan)
                                                result <- withProspectiveMigrationPlan session project profile bound codec wire config drafts $ \_plan _digest _candidate -> pure (Right ())
                                                result @?= Left (ModeSnapshotMismatch oldDigest oldDigest)
                                                prospectiveMigrationKeys session >>= (@?= [])
                                                pure (Right ())
                                            either (fail . show) pure validated
                                    either (fail . show) pure rooted
                    )
            either (assertFailure . show) (either (assertFailure . show) pure) opened
    , testCase "the candidate digest is derived from exact plan bytes" $
        withMigrationProfile $ \project _ bound profile session codec wire config drafts ->
            withProspectiveMigrationPlan session project profile bound codec wire config drafts $ \plan _binding candidate -> do
                prospectiveSnapshotPlanDigest candidate @?= stablePlanSnapshotDigest (renderSnapshot plan)
                prospectiveSnapshotConfigDigest candidate @?= validatedConfigDigest config
                assertBool "candidate bytes were not retained" (not (ByteString.null (prospectiveSnapshotCanonicalBytes candidate)))
                pure (Right ())
    , testCase "a candidate is persisted, read back, and authorizes nothing" $
        withMigrationProfile $ \project _ bound profile session codec wire config drafts -> do
            projectName <- expectRight (mkRecordName (installedProjectName project))
            leaseKey <- expectKey ("lease." <> projectName <> recordTupleSeparator <> "production")
            leaseBefore <- expectRight =<< readProtectedRecord session leaseKey
            prospectiveMigrationKeys session >>= (@?= [])
            expectedBytes <- expectRight =<< withProspectiveMigrationPlan session project profile bound codec wire config drafts (\_plan _binding candidate -> do
                assertBool "candidate spec digest is empty" (not (Text.null (prospectiveSnapshotSpecDigest candidate)))
                -- The stable key names the run and both revisions, so a retry
                -- converges on it rather than proposing a second migration.
                stableMigrationKeyText (prospectiveSnapshotKey candidate)
                    @?= "production." <> migrationProfileOldPlanDigest profile <> "." <> prospectiveSnapshotPlanDigest candidate
                let field bytes = Builder.word64BE (fromIntegral (ByteString.length bytes)) <> Builder.byteString bytes
                    textField = field . TextEncoding.encodeUtf8
                pure $ Right $ LazyByteString.toStrict $ Builder.toLazyByteString $
                    Builder.byteString "hostbootstrap/prospective-plan\NUL"
                        <> Builder.word64BE 1
                        <> textField (prospectiveSnapshotSpecDigest candidate)
                        <> textField (prospectiveSnapshotPlanDigest candidate)
                        <> textField (prospectiveSnapshotConfigDigest candidate)
                        <> field (prospectiveSnapshotCanonicalBytes candidate))
            leaseAfter <- expectRight =<< readProtectedRecord session leaseKey
            leaseAfter @?= leaseBefore
            let oldLease = TextEncoding.encodeUtf8 $ Text.intercalate "\t"
                    [ "bound"
                    , Text.pack (show (migrationProfileEpoch profile))
                    , migrationProfileOldSpecDigest profile
                    , migrationProfileOldPlanDigest profile
                    ]
            fmap protectedRecordBytes leaseAfter @?= Just oldLease
            readRecordedRevisionKind session project bound >>= (@?= NormalRevision)
            keys <- prospectiveMigrationKeys session
            case keys of
                [storedKey] -> do
                    stored <- expectRight =<< readProtectedRecord session storedKey
                    fmap protectedRecordBytes stored @?= Just expectedBytes
                _ -> assertFailure "expected exactly one persisted prospective snapshot"
            pure (Right ())
    , testCase "a conflicting candidate read-back refuses before freeze" $
        withMigrationProfile $ \project _ bound profile session codec wire config drafts -> do
            first <- withProspectiveMigrationPlan session project profile bound codec wire config drafts $ \_plan _binding _candidate -> pure (Right ())
            _ <- expectRight first
            keys <- expectRight =<< listProtectedRecords session
            key <- case filter (Text.isPrefixOf "prospective." . recordKeyText) keys of
                [found] -> pure found
                _ -> assertFailure "the prospective candidate key was not unique"
            observed <- expectRight =<< readProtectedRecord session key
            record <- maybe (assertFailure "the prospective record disappeared") pure observed
            _ <- expectRight =<< compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion record)) "conflicting-candidate"
            retried <- withProspectiveMigrationPlan session project profile bound codec wire config drafts $ \_plan _binding _candidate -> pure (Right ())
            case retried of
                Left (ModeSnapshotMismatch _ _) -> pure ()
                other -> assertFailure ("expected conflicting candidate refusal, got " <> show other)
            readRecordedRevisionKind session project bound >>= (@?= NormalRevision)
            pure (Right ())
    , testCase "a config and draft digest mismatch refuses before persistence" $
        withMigrationProfile $ \project _ bound profile session codec _wire config drafts -> do
            let changed = (validatedConfigValue config){Fixture.dockerfile = "changed.Dockerfile"}
            attempted <- withValidatedConfig codec changed $ \changedWire changedConfig -> do
                let expected = PlanDraftConfigurationMismatch (validatedConfigDigest changedConfig) (validatedConfigDigest config)
                outcome <- withProspectiveMigrationPlan session project profile bound codec changedWire changedConfig drafts $ \_plan _binding _candidate -> pure (Right ())
                outcome @?= Left (ModeInvalidIdentity (Text.pack (show expected)))
            either (assertFailure . show) pure attempted
            prospectiveMigrationKeys session >>= (@?= [])
            readRecordedRevisionKind session project bound >>= (@?= NormalRevision)
            pure (Right ())
    , testCase "a frozen migration is reopened from durable state alone" $
        withMigrationProfileStoreResources
            ( \store _ project (_, _, _) bound profile session codec wire config drafts ->
                withProspectiveMigrationPlan session project profile bound codec wire config drafts $ \_plan _binding candidate -> do
                    original <- expectRight =<< withPlanMigration session project profile candidate
                    before <- expectRight =<< protectedStoreImageIn session
                    reopened <-
                        withDurableFrozenMigration store session project (boundRunLeaseIdentity bound) $ \frozen reopenedEpoch ->
                            pure
                                ( Right
                                    ( brokerEpochWord reopenedEpoch
                                    , stableMigrationKeyText (frozenMigrationKey frozen)
                                    , frozenMigrationRecordSetDigest frozen
                                    , frozenMigrationRun frozen
                                    )
                                )
                    reopenedValues <- expectRight reopened
                    reopenedValues
                        @?= ( migrationProfileEpoch profile
                            , stableMigrationKeyText (frozenMigrationKey original)
                            , frozenMigrationRecordSetDigest original
                            , frozenMigrationRun original
                            )
                    (expectRight =<< protectedStoreImageIn session) >>= (@?= before)
                    pure (Right ())
            )
            pure
    , testCase "a durably reopened frozen migration cancels on down and restores the old-bound lease" $
        withMigrationProfileStoreResources
            ( \store _ project (_, _, _) bound profile session codec wire config drafts ->
                withProspectiveMigrationPlan session project profile bound codec wire config drafts $ \_plan _binding candidate -> do
                    _discarded <- expectRight =<< withPlanMigration session project profile candidate
                    withDurableFrozenMigration store session project (boundRunLeaseIdentity bound) $ \frozen reopenedEpoch -> do
                        restored <- expectRight =<< cancelIncompletePlanMigrationForTeardown ProjectDown reopenedEpoch session project frozen
                        boundRunLeasePlanDigest restored @?= migrationProfileOldPlanDigest profile
                        readRecordedRevisionKind session project restored >>= (@?= NormalRevision)
                        pure (Right ())
            )
            pure
    , testCase "a frozen lease whose revision kind is normal refuses with the incomplete-migration scope" $
        withMigrationProfileStoreResources
            ( \store _ project (_, _, _) bound profile session codec wire config drafts ->
                withProspectiveMigrationPlan session project profile bound codec wire config drafts $ \_plan _binding candidate -> do
                    _discarded <- expectRight =<< withPlanMigration session project profile candidate
                    keys <- expectRight =<< listProtectedRecords session
                    revisionKey <- case filter (Text.isPrefixOf "migration." . recordKeyText) keys of
                        [only] -> pure only
                        other -> assertFailure ("expected one revision record, found " <> show (map recordKeyText other))
                    record <- maybe (assertFailure "the revision record disappeared") pure =<< expectRight =<< readProtectedRecord session revisionKey
                    _ <- expectRight =<< compareAndDeleteProtectedRecord session revisionKey (ExpectVersion (protectedRecordVersion record))
                    before <- expectRight =<< protectedStoreImageIn session
                    refused <-
                        withDurableFrozenMigration store session project (boundRunLeaseIdentity bound) $ \_ _ ->
                            pure (Right ())
                    refused @?= Left (ModeWrongRecoveryScope "incomplete-migration" "normal revision")
                    (expectRight =<< protectedStoreImageIn session) >>= (@?= before)
                    pure (Right ())
            )
            pure
    , testCase "a bound lease is not a durable frozen migration" $
        withMigrationProfileStoreResources
            ( \store _ project (_, _, _) bound _profile session _codec _wire _config _drafts -> do
                before <- expectRight =<< protectedStoreImageIn session
                refused <-
                    withDurableFrozenMigration store session project (boundRunLeaseIdentity bound) $ \_ _ ->
                        pure (Right ())
                refused @?= Left (ModeLeaseNotBindable "production" "bound")
                (expectRight =<< protectedStoreImageIn session) >>= (@?= before)
                pure (Right ())
            )
            pure
    , testCase "freezing stops the old revision from being bindable" $
        withMigrationProfileThen
            (\project (root, snapshot, _) bound profile session codec wire config drafts ->
                withProspectiveMigrationPlan session project profile bound codec wire config drafts $ \_plan _binding candidate -> do
                    frozen <- expectRight =<< withPlanMigration session project profile candidate
                    let stableKey = "production." <> migrationProfileOldPlanDigest profile <> "." <> prospectiveSnapshotPlanDigest candidate
                    stableMigrationKeyText (frozenMigrationKey frozen) @?= stableKey
                    frozenMigrationRun frozen @?= migrationProfileRun profile
                    assertBool "the frozen exact-set digest is not SHA-256" (Text.length (frozenMigrationRecordSetDigest frozen) == 64)
                    (lease, _) <- completedMigrationRecords session project
                    protectedRecordBytes lease @?= (TextEncoding.encodeUtf8 $ Text.intercalate "\t"
                        [ "frozen", Text.pack (show (migrationProfileEpoch profile)), stableKey, frozenMigrationRecordSetDigest frozen
                        , migrationProfileOldSpecDigest profile, migrationProfileOldPlanDigest profile
                        , prospectiveSnapshotSpecDigest candidate, prospectiveSnapshotPlanDigest candidate
                        ])
                    beforeRetry <- expectRight =<< protectedStoreImageIn session
                    retried <- expectRight =<< withPlanMigration session project profile candidate
                    frozenMigrationRecordSetDigest retried @?= frozenMigrationRecordSetDigest frozen
                    (expectRight =<< protectedStoreImageIn session) >>= (@?= beforeRetry)
                    rebuilt <- withRecoveredMigrationPlanSnapshot session project frozen codec wire config drafts $ \plan _binding -> do
                        stablePlanSnapshotDigest (renderSnapshot plan) @?= prospectiveSnapshotPlanDigest candidate
                        pure (Right ())
                    _ <- expectRight rebuilt
                    readRecordedRevisionKind session project bound >>= (@?= IncompleteMigration stableKey)
                    pure $ Right $ do
                        refused <- bindRunLease (productionRootUnboundLease root) snapshot $ \_ ->
                            assertFailure "the frozen lease was bound as an ordinary revision"
                        case refused of
                            Left conflict -> leaseConflictMessage conflict @?= modeErrorMessage (ModeLeaseNotBindable "production" "frozen")
                            Right () -> assertFailure "a frozen lease admitted binding")
            id
    , testCase "a second candidate cannot change the frozen key or settle an old-lease session" $
        withMigrationProfile $ \project (root, _, _) bound profile session codec wire config drafts ->
            withProspectiveMigrationPlan session project profile bound codec wire config drafts $ \firstPlan _ first -> do
                let directory = stablePlanSnapshotRoot (renderSnapshot firstPlan)
                rooted <- withCanonicalProjectRoot (directory </> "candidate.dhall") directory $ \candidateRoot -> do
                    secondDrafts <- expectRight $
                        planDraftsFromValidatedBuilder candidateRoot config (\_ _ -> Right (migrationClusterPlanAt 3))
                    withProspectiveMigrationPlan session project profile bound codec wire config secondDrafts $ \_ _ second -> do
                        frozen <- expectRight =<< withPlanMigration session project profile first
                        let firstKey = stableMigrationKeyText (frozenMigrationKey frozen)
                            secondKey = stableMigrationKeyText (prospectiveSnapshotKey second)
                            oldPlan = migrationProfileOldPlanDigest profile
                        assertBool "the candidate keys must differ" (firstKey /= secondKey)
                        -- Seed a late session below lease admission to prove the refusal
                        -- occurs before the old revision is settled.
                        permit <- expectRight =<< openProjectJournal session oldPlan
                        (lateSession, _) <- expectRight =<< openOperationSession session (rootAuthorityEpoch (productionRootAuthority root))
                            oldPlan "late-freeze-fixture" permit
                        before <- expectRight =<< protectedStoreImageIn session
                        refused <- withPlanMigration session project profile second
                        (() <$ refused) @?= Left (ModeSnapshotMismatch secondKey firstKey)
                        readRecordedRevisionKind session project bound >>= (@?= IncompleteMigration firstKey)
                        (expectRight =<< protectedStoreImageIn session) >>= (@?= before)
                        retried <- withPlanMigration session project profile first
                        (() <$ retried) @?= Left (ModeSessionFailure (SessionStillOpen (operationSessionId lateSession)))
                        (expectRight =<< protectedStoreImageIn session) >>= (@?= before)
                        pure (Right ())
                either (assertFailure . show) pure rooted
    , testCase "a candidate from another Production profile refuses before writing" $
        withMigrationProfile $ \project _ _ profile session _ _ _ _ -> do
            withMigrationProfile $ \otherProject _ otherBound otherProfile otherSession otherCodec otherWire otherConfig otherDrafts ->
                withProspectiveMigrationPlan otherSession otherProject otherProfile otherBound otherCodec otherWire otherConfig otherDrafts $
                    \_ _ candidate -> do
                        installedProjectName otherProject @?= installedProjectName project
                        let supplied = stableMigrationKeyText (prospectiveSnapshotKey candidate)
                            expected = "production." <> migrationProfileOldPlanDigest profile <> "." <> prospectiveSnapshotPlanDigest candidate
                        assertBool "the fixture must have distinct source snapshots" (supplied /= expected)
                        before <- expectRight =<< protectedStoreImageIn session
                        refused <- withPlanMigration session project profile (unsafeCoerce candidate)
                        (() <$ refused) @?= Left (ModeSnapshotMismatch expected supplied)
                        (expectRight =<< protectedStoreImageIn session) >>= (@?= before)
                        pure (Right ())
            pure (Right ())
    , testCase "a changed epoch refuses before settling a bound or previously frozen lease" $
        withMigrationProfile $ \project _ bound profile session codec wire config drafts ->
            withProspectiveMigrationPlan session project profile bound codec wire config drafts $ \_ _ candidate -> do
                (leaseKey, _) <- projectRunRecordKeys project "production"
                let epoch = migrationProfileEpoch profile
                    otherEpoch = epoch + 1
                    readLease = do
                        stored <- expectRight =<< readProtectedRecord session leaseKey
                        maybe (assertFailure "expected the migration lease") pure stored
                    overwriteLease bytes = do
                        current <- readLease
                        _ <- expectRight =<< compareAndSwapProtectedRecord session leaseKey (ExpectVersion (protectedRecordVersion current)) bytes
                        pure ()
                    assertWrongEpoch = do
                        current <- readLease
                        case ByteStringChar8.split '\t' (protectedRecordBytes current) of
                            state : _ : fields ->
                                overwriteLease (ByteStringChar8.intercalate "\t" (state : ByteStringChar8.pack (show otherEpoch) : fields))
                            _ -> assertFailure "expected a versioned migration lease"
                        before <- expectRight =<< protectedStoreImageIn session
                        refused <- withPlanMigration session project profile candidate
                        (() <$ refused) @?= Left (ModeEpochMismatch epoch otherEpoch)
                        (expectRight =<< protectedStoreImageIn session) >>= (@?= before)
                        overwriteLease (protectedRecordBytes current)
                assertWrongEpoch
                readRecordedRevisionKind session project bound >>= (@?= NormalRevision)
                frozen <- expectRight =<< withPlanMigration session project profile candidate
                assertWrongEpoch
                readRecordedRevisionKind session project bound
                    >>= (@?= IncompleteMigration (stableMigrationKeyText (frozenMigrationKey frozen)))
                pure (Right ())
    , testCase "the activation compare-and-swap switches the lineage and records it" $
        withMigrationProfile $ \project (root, _snapshot, _) oldBound profile session codec wire config drafts -> do
            let epoch = rootAuthorityEpoch (productionRootAuthority root)
            withProspectiveMigrationPlan session project profile oldBound codec wire config drafts $ \_plan _binding candidate -> do
                frozen <- expectRight =<< withPlanMigration session project profile candidate
                (bound, barrier) <-
                    expectRight =<< commitMigrationActivation session project frozen epoch
                boundRunLeasePlanDigest bound @?= prospectiveSnapshotPlanDigest candidate
                migrationBarrierOldPlanDigest barrier @?= migrationProfileOldPlanDigest profile
                migrationBarrierKey barrier @?= prospectiveSnapshotKey candidate
                migrationBarrierNewPlanDigest barrier @?= prospectiveSnapshotPlanDigest candidate
                migrationBarrierRecordSetDigest barrier @?= frozenMigrationRecordSetDigest frozen
                kind <- readRecordedRevisionKind session project bound
                kind @?= CompletedMigration ("production." <> migrationProfileOldPlanDigest profile <> "." <> prospectiveSnapshotPlanDigest candidate)
                pure (Right ())
    , testCase "down cancellation restores only the old-bound lineage and converges" $
        withMigrationProfile $ \project (root, sourceSnapshot, _) oldBound profile session codec wire config drafts -> do
            let epoch = rootAuthorityEpoch (productionRootAuthority root)
            withProspectiveMigrationPlan session project profile oldBound codec wire config drafts $ \_plan _binding candidate -> do
                frozen <- expectRight =<< withPlanMigration session project profile candidate
                restored <- expectRight =<< cancelIncompletePlanMigrationForTeardown ProjectDown epoch session project frozen
                boundRunLeasePlanDigest restored @?= migrationProfileOldPlanDigest profile
                (() <$ withProjectUpMigrationProfile (productionRootAuthority root) (productionRootModeLease root) restored sourceSnapshot)
                    @?= Left (ModeSnapshotMismatch "fresh lease binding" "recovered or migrated lease binding")
                beforeRetry <- expectRight =<< protectedStoreImageIn session
                retried <- expectRight =<< cancelIncompletePlanMigrationForTeardown ProjectDestroy epoch session project frozen
                boundRunLeasePlanDigest retried @?= migrationProfileOldPlanDigest profile
                readRecordedRevisionKind session project restored >>= (@?= NormalRevision)
                (expectRight =<< protectedStoreImageIn session) >>= (@?= beforeRetry)
                pure (Right ())
    , testCase "frozen reconstruction and commit refuse changed candidate bytes and resource membership" $
        withMigrationProfileResources
            (\changedResource project (root, _, _) bound profile session codec wire config drafts ->
                withProspectiveMigrationPlan session project profile bound codec wire config drafts $ \candidatePlan _ candidate -> do
                    originalKeys <- prospectiveMigrationKeys session
                    candidateKey <- case originalKeys of
                        [single] -> pure single
                        _ -> assertFailure "expected the first prospective record"
                    let directory = stablePlanSnapshotRoot (renderSnapshot candidatePlan)
                        changed = (validatedConfigValue config){Fixture.dockerfile = "different-frozen-candidate.Dockerfile"}
                    rooted <- withCanonicalProjectRoot (directory </> "candidate.dhall") directory $ \candidateRoot -> do
                        validated <- withValidatedConfig codec changed $ \otherWire otherConfig -> do
                            otherDrafts <- expectRight $
                                planDraftsFromValidatedBuilder candidateRoot otherConfig (\_ _ -> Right migrationCandidateStepPlan)
                            (alternateDigest, alternate) <- expectRight =<< withProspectiveMigrationPlan session project profile bound codec otherWire otherConfig otherDrafts
                                (\_ _ alternative -> do
                                    assertBool "the second config must produce a different prospective plan"
                                        (prospectiveSnapshotPlanDigest alternative /= prospectiveSnapshotPlanDigest candidate)
                                    keys <- prospectiveMigrationKeys session
                                    alternateKey <- case filter (/= candidateKey) keys of
                                        [single] -> pure single
                                        _ -> assertFailure "expected a separately persisted prospective record"
                                    stored <- readMigrationFixtureRecord session alternateKey
                                    pure (Right
                                        ( prospectiveSnapshotSpecDigest alternative <> "/" <> prospectiveSnapshotPlanDigest alternative
                                        , protectedRecordBytes stored
                                        )))
                            frozen <- expectRight =<< withPlanMigration session project profile candidate
                            let resume = withRecoveredMigrationPlanSnapshot session project frozen codec wire config drafts $
                                    \_ _ -> assertFailure "changed state reached frozen reconstruction"
                                originalConfig = prospectiveSnapshotConfigDigest candidate
                                commit = commitMigrationActivation session project frozen (rootAuthorityEpoch (productionRootAuthority root))
                            assertMigrationRefusal session (ModeSnapshotMismatch originalConfig (validatedConfigDigest otherConfig)) $
                                withRecoveredMigrationPlanSnapshot session project frozen codec otherWire otherConfig otherDrafts $
                                    \_ _ -> assertFailure "changed config reached frozen reconstruction"
                            withMigrationFixtureRecord session candidateKey "invalid prospective bytes" $
                                assertMigrationRefusal session (ModeMalformedRecord (recordKeyText candidateKey)) resume
                            withMigrationFixtureRecord session candidateKey alternate $ do
                                assertMigrationRefusal session
                                    (ModeSnapshotMismatch "recovered migration candidate" "changed prospective snapshot") resume
                                assertMigrationRefusal session
                                    (ModeSnapshotMismatch
                                        (prospectiveSnapshotSpecDigest candidate <> "/" <> prospectiveSnapshotPlanDigest candidate)
                                        alternateDigest) commit
                            (resourceKey, resourceBytes) <- changedResource
                            let originalSet = frozenMigrationRecordSetDigest frozen
                                changedSet = sha256Hex $ ByteString.concat
                                    [ frameWire "hostbootstrap/resource-record-set"
                                    , frameWire (TextEncoding.encodeUtf8 (migrationProfileOldPlanDigest profile))
                                    , frameWire resourceBytes
                                    ]
                            assertBool "changing the resource generation must change the set digest" (changedSet /= originalSet)
                            withMigrationFixtureRecord session resourceKey resourceBytes $ do
                                assertMigrationRefusal session (ModeSnapshotMismatch originalSet changedSet) resume
                                assertMigrationRefusal session (ModeSnapshotMismatch originalSet changedSet) commit
                            pure (Right ())
                        either (assertFailure . show) pure validated
                    either (assertFailure . show) pure rooted)
            pure
    , testCase "frozen resume and cancellation enforce the same revision kind and exact lease" $
        withMigrationProfile $ \project (root, _, _) bound profile session codec wire config drafts ->
            withProspectiveMigrationPlan session project profile bound codec wire config drafts $ \_ _ candidate -> do
                frozen <- expectRight =<< withPlanMigration session project profile candidate
                let epoch = rootAuthorityEpoch (productionRootAuthority root)
                    key = stableMigrationKeyText (frozenMigrationKey frozen)
                    otherKey = key <> ".different"
                    resume = withRecoveredMigrationPlanSnapshot session project frozen codec wire config drafts $
                        \_ _ -> assertFailure "invalid frozen revision entered reconstruction"
                    cancel = cancelIncompletePlanMigrationForTeardown ProjectDown epoch session project frozen
                    refuseBoth expected = do
                        assertMigrationRefusal session expected resume
                        assertMigrationRefusal session expected cancel
                    encoded = TextEncoding.encodeUtf8 . Text.intercalate "\t"
                (leaseKey, revisionKey) <- migrationFixtureKeys project
                withMigrationFixtureRecord session revisionKey "normal" $
                    refuseBoth (ModeWrongRecoveryScope "incomplete-migration" "normal revision")
                withMigrationFixtureRecord session revisionKey (encoded ["completed", key]) $
                    refuseBoth (ModeWrongRecoveryScope "incomplete-migration" ("completed migration " <> key))
                withMigrationFixtureRecord session revisionKey (encoded ["incomplete", otherKey]) $
                    refuseBoth (ModeSnapshotMismatch key otherKey)
                let wrongLease = encoded
                        [ "bound", Text.pack (show (brokerEpochWord epoch))
                        , migrationProfileOldSpecDigest profile, prospectiveSnapshotPlanDigest candidate
                        ]
                withMigrationFixtureRecord session leaseKey wrongLease $
                    refuseBoth (ModeSnapshotMismatch "frozen migration lease" "different durable lease")
                assertMigrationRefusal session (ModeWrongRecoveryScope "down-or-destroy" "up") $
                    cancelIncompletePlanMigrationForTeardown ProjectUp epoch session project frozen
                withStore $ \otherStore -> do
                    before <- expectRight =<< protectedStoreImageIn session
                    _ <- expectRight =<< withProtectedEntry otherStore (\otherSession -> do
                        assertMigrationRefusal otherSession (ModeSnapshotMismatch "frozen migration store" "different protected store") $
                            cancelIncompletePlanMigrationForTeardown ProjectDestroy epoch otherSession project frozen
                        pure (Right ()))
                    (expectRight =<< protectedStoreImageIn session) >>= (@?= before)
                pure (Right ())
    , testCase "production admission redoes a migration interrupted after the lease target" $
        withMigrationProfile $ \project (root, _, _) oldBound profile session codec wire config drafts ->
            withProspectiveMigrationPlan session project profile oldBound codec wire config drafts $ \_ _ candidate -> do
                frozen <- expectRight =<< withPlanMigration session project profile candidate
                let epoch = rootAuthorityEpoch (productionRootAuthority root)
                    key = stableMigrationKeyText (frozenMigrationKey frozen)
                    oldPlan = migrationProfileOldPlanDigest profile
                    completed = TextEncoding.encodeUtf8 ("completed\t" <> key)
                (leaseKey, revisionKey) <- migrationFixtureKeys project
                lease <- readMigrationFixtureRecord session leaseKey
                revision <- readMigrationFixtureRecord session revisionKey
                migratedLease <- case ByteString.stripPrefix "frozen\t" (protectedRecordBytes lease) of
                    Just fields -> pure ("migrated\t" <> fields)
                    Nothing -> assertFailure "expected the frozen side before the interrupted transaction"
                coordinatorKey <- expectRight (TransactionFixture.coordinatorKey oldPlan)
                coordinator <- readMigrationFixtureRecord session coordinatorKey
                sequenceNumber <- case TransactionFixture.decodeCoordinator (protectedRecordBytes coordinator) of
                    Right (TransactionFixture.CoordinatorIdle previous) -> pure (previous + 1)
                    other -> assertFailure ("expected an idle migration coordinator, got " <> show other)
                let descriptor = TransactionFixture.TransactionDescriptor sequenceNumber oldPlan
                        TransactionFixture.TxnCommitProductionMigration
                        [ TransactionFixture.productionLeaseTransactionTarget leaseKey lease migratedLease
                        , TransactionFixture.productionMigrationRevisionTransactionTarget revisionKey revision completed
                        ]
                _ <- expectRight =<< compareAndSwapProtectedRecord session coordinatorKey
                    (ExpectVersion (protectedRecordVersion coordinator))
                    (TransactionFixture.encodeCoordinator (TransactionFixture.CoordinatorApplying descriptor))
                migratedVersion <- expectRight =<< compareAndSwapProtectedRecord session leaseKey
                    (ExpectVersion (protectedRecordVersion lease)) migratedLease
                protectedRecordBytes <$> readMigrationFixtureRecord session revisionKey
                    >>= (@?= protectedRecordBytes revision)
                resumed <- withRecoveredMigrationPlanSnapshot session project frozen codec wire config drafts $ \_ _ ->
                    assertFailure "the incomplete reader observed an intermediate migration"
                (() <$ resumed) @?= Left (ModeWrongRecoveryScope "incomplete-migration" ("completed migration " <> key))
                protectedRecordBytes <$> readMigrationFixtureRecord session revisionKey >>= (@?= completed)
                migrated <- readMigrationFixtureRecord session leaseKey
                protectedRecordVersion migrated @?= migratedVersion
                protectedRecordBytes migrated @?= migratedLease
                idle <- readMigrationFixtureRecord session coordinatorKey
                TransactionFixture.decodeCoordinator (protectedRecordBytes idle)
                    @?= Right (TransactionFixture.CoordinatorIdle sequenceNumber)
                assertMigrationRefusal session (ModeWrongRecoveryScope "incomplete-migration" ("completed migration " <> key)) $
                    cancelIncompletePlanMigrationForTeardown ProjectDown epoch session project frozen
                (newBound, barrier) <- expectRight =<< commitMigrationActivation session project frozen epoch
                withCompletedMigrationRecovery session project newBound $ \_ recovered _ _ _ -> do
                    migrationBarrierKey recovered @?= migrationBarrierKey barrier
                    migrationBarrierRecordSetDigest recovered @?= migrationBarrierRecordSetDigest barrier
                    migrationBarrierNewPlanDigest recovered @?= migrationBarrierNewPlanDigest barrier
                    pure (Right ())
    , testCase "activation retry repairs the incomplete revision left by a legacy lease-only commit" $
        withMigrationProfile $ \project (root, _, _) oldBound profile session codec wire config drafts ->
            withProspectiveMigrationPlan session project profile oldBound codec wire config drafts $ \_ _ candidate -> do
                let epoch = rootAuthorityEpoch (productionRootAuthority root)
                frozen <- expectRight =<< withPlanMigration session project profile candidate
                (leaseKey, revisionKey) <- migrationFixtureKeys project
                incomplete <- readMigrationFixtureRecord session revisionKey
                (_, first) <- expectRight =<< commitMigrationActivation session project frozen epoch
                migrated <- readMigrationFixtureRecord session leaseKey
                completed <- readMigrationFixtureRecord session revisionKey
                _ <- expectRight =<< compareAndSwapProtectedRecord session revisionKey
                    (ExpectVersion (protectedRecordVersion completed)) (protectedRecordBytes incomplete)
                (newBound, second) <- expectRight =<< commitMigrationActivation session project frozen epoch
                migrationBarrierKey first @?= migrationBarrierKey second
                migrationBarrierRecordSetDigest first @?= migrationBarrierRecordSetDigest second
                readMigrationFixtureRecord session leaseKey >>= (@?= migrated)
                readRecordedRevisionKind session project newBound
                    >>= (@?= CompletedMigration (stableMigrationKeyText (migrationBarrierKey second)))
                before <- expectRight =<< protectedStoreImageIn session
                _ <- expectRight =<< commitMigrationActivation session project frozen epoch
                (expectRight =<< protectedStoreImageIn session) >>= (@?= before)
                pure (Right ())
    , testCase "completed recovery rejects the old-bound lease and a different durable epoch" $
        withMigrationProfile $ \project (root, _, _) oldBound profile session codec wire config drafts ->
            withProspectiveMigrationPlan session project profile oldBound codec wire config drafts $ \_ _ candidate -> do
                let epoch = rootAuthorityEpoch (productionRootAuthority root)
                    word = brokerEpochWord epoch
                    tuple spec plan = spec <> "/" <> plan
                frozen <- expectRight =<< withPlanMigration session project profile candidate
                (newBound, _) <- expectRight =<< commitMigrationActivation session project frozen epoch
                assertMigrationRefusal session
                    (ModeSnapshotMismatch
                        (tuple (prospectiveSnapshotSpecDigest candidate) (prospectiveSnapshotPlanDigest candidate))
                        (tuple (boundRunLeaseSpecDigest oldBound) (boundRunLeasePlanDigest oldBound))) $
                    withCompletedMigrationRecovery session project oldBound $ \_ _ _ _ _ ->
                        assertFailure "the completed reader admitted the old-bound lease"
                (leaseKey, _) <- migrationFixtureKeys project
                migrated <- readMigrationFixtureRecord session leaseKey
                changed <- case ByteStringChar8.split '\t' (protectedRecordBytes migrated) of
                    state : _ : fields ->
                        pure (ByteStringChar8.intercalate "\t" (state : ByteStringChar8.pack (show (word + 1)) : fields))
                    _ -> assertFailure "expected a migrated lease with an epoch"
                withMigrationFixtureRecord session leaseKey changed $
                    assertMigrationRefusal session (ModeSnapshotMismatch (Text.pack (show (word + 1))) (Text.pack (show word))) $
                        withCompletedMigrationRecovery session project newBound $ \_ _ _ _ _ ->
                            assertFailure "the completed reader admitted a different epoch"
                pure (Right ())
    , testCase "activating the plan admits the new revision's broker" $
        withMigrationProfile $ \project (root, _snapshot, _) oldBound profile session codec wire config drafts -> do
            let epoch = rootAuthorityEpoch (productionRootAuthority root)
            withProspectiveMigrationPlan session project profile oldBound codec wire config drafts $ \candidatePlan candidateBinding candidate -> do
                frozen <- expectRight =<< withPlanMigration session project profile candidate
                (bound, barrier) <-
                    expectRight =<< commitMigrationActivation session project frozen epoch
                admission <- expectRight =<< withFrozenMigrationResourceSet session frozen epoch (activateMigratedPlan session barrier bound epoch candidatePlan candidateBinding)
                admissionPlanDigest admission @?= prospectiveSnapshotPlanDigest candidate
                pure (Right ())
    , testCase "both activation routes refuse the wrong set before settling an old session" $
        withMigrationProfileResources
            (\changedResource project (root, oldSnapshot, oldBoundPlan) oldBound profile session codec wire config drafts ->
                withProspectiveMigrationPlan session project profile oldBound codec wire config drafts $
                    \candidatePlan candidateBinding candidate -> do
                        let epoch = rootAuthorityEpoch (productionRootAuthority root)
                            oldPlan = migrationProfileOldPlanDigest profile
                        frozen <- expectRight =<< withPlanMigration session project profile candidate
                        (bound, barrier) <- expectRight =<< commitMigrationActivation session project frozen epoch
                        permit <- expectRight =<< openProjectJournal session oldPlan
                        _ <- expectRight =<< openOperationSession session epoch oldPlan "late-activation-fixture" permit
                        (resourceKey, changedBytes) <- changedResource
                        withMigrationFixtureRecord session resourceKey changedBytes $ do
                            deferred <- expectRight =<< withVerifiedResourceRecordSet session oldSnapshot oldBoundPlan (\verified ->
                                withRehydratedResourceSet session epoch verified $ \resources -> do
                                    let (changedDigest, ()) =
                                            foldRehydratedResourceSet resources () (\() _ _ -> ()) (\() _ -> ())
                                        barrierDigest = migrationBarrierRecordSetDigest barrier
                                        expected = ModeSnapshotMismatch barrierDigest changedDigest
                                    assertBool "the replacement must produce a different exact set" (changedDigest /= barrierDigest)
                                    assertMigrationRefusal session expected $
                                        activateMigratedPlanConfigless session barrier bound epoch resources
                                    assertMigrationRefusal session expected $
                                        activateMigratedPlan session barrier bound epoch candidatePlan candidateBinding resources)
                            checked <- expectRight =<< deferred
                            checked
                        pure (Right ()))
            pure
    , testCase "migration activation closes old sessions and supersedes their prepared permits" $
        withMigrationProfile $ \project (root, _, _) oldBound profile session codec wire config drafts ->
            withProspectiveMigrationPlan session project profile oldBound codec wire config drafts $
                \candidatePlan candidateBinding candidate -> do
                    let epoch = rootAuthorityEpoch (productionRootAuthority root)
                        oldPlan = migrationProfileOldPlanDigest profile
                        operation = "old-activation-fixture"
                    permit <- expectRight =<< openProjectJournal session oldPlan
                    (oldSession, opened) <- expectRight =<< openOperationSession session epoch oldPlan "old-activation-session" permit
                    fence <- expectRight =<< establishInitialFence session opened 1
                    retained <- expectRight =<< registerOperationIntent session oldSession operation NoHistory opened
                    frozen <- expectRight =<< withPlanMigration session project profile candidate
                    (bound, barrier) <- expectRight =<< commitMigrationActivation session project frozen epoch
                    admission <- expectRight =<< withFrozenMigrationResourceSet session frozen epoch
                        (activateMigratedPlan session barrier bound epoch candidatePlan candidateBinding)
                    admissionPlanDigest admission @?= prospectiveSnapshotPlanDigest candidate
                    manifest <- expectRight =<< verifySessionManifest session oldPlan
                    [manifestSessionIsOpen entry | entry <- manifestSessions manifest, manifestSessionId entry == operationSessionId oldSession]
                        @?= [False]
                    before <- expectRight =<< protectedStoreImageIn session
                    refused <- withPreparedGate session oldSession epoch fence operation "EffectOutcomeUnknown" retained $
                        \_ _ -> assertFailure "an old-revision permit reached preparation"
                    case refused of
                        Left (SessionFenceSuperseded expected live) -> do
                            expected @?= fenceEpochWord fence
                            assertBool "activation must supersede the retained fence" (live > expected)
                        other -> assertFailure ("expected superseded-fence refusal, got " <> show (fmap (const ()) other))
                    (expectRight =<< protectedStoreImageIn session) >>= (@?= before)
                    pure (Right ())
    , testCase "completed-migration recovery loads the candidate from the durable key" $
        withMigrationProfile $ \project (root, _snapshot, _) oldBound profile session codec wire config drafts -> do
            let epoch = rootAuthorityEpoch (productionRootAuthority root)
            withProspectiveMigrationPlan session project profile oldBound codec wire config drafts $ \_plan _binding candidate -> do
                frozen <- expectRight =<< withPlanMigration session project profile candidate
                (bound, _) <-
                    expectRight =<< commitMigrationActivation session project frozen epoch
                recovered <-
                    withCompletedMigrationRecovery session project bound $ \recoveryProfile barrier recoveredSnapshot oldSnapshot recoveredSet -> do
                        -- Both digests came from the stable key and the lease
                        -- record; no config was consulted.
                        migrationBarrierOldPlanDigest barrier @?= migrationProfileOldPlanDigest profile
                        migrationBarrierNewPlanDigest barrier @?= prospectiveSnapshotPlanDigest candidate
                        planSnapshotPlanDigest recoveredSnapshot @?= prospectiveSnapshotPlanDigest candidate
                        (() <$ withProjectUpMigrationProfile (productionRootAuthority root) (productionRootModeLease root) bound recoveredSnapshot)
                            @?= Left (ModeSnapshotMismatch "fresh lease binding" "recovered or migrated lease binding")
                        case withMigratedRecoveredProjectFrames recoveredSnapshot oldSnapshot recoveredSet (\_ count -> count + (1 :: Int)) 0 of
                            Left failure -> assertFailure (show failure)
                            Right count -> count @?= 1
                        rebuilt <- withCompletedMigrationPlan session project recoveryProfile bound codec wire config drafts $ \rebuiltBarrier rebuiltPlan rebuiltBinding -> do
                            migrationBarrierNewPlanDigest rebuiltBarrier @?= prospectiveSnapshotPlanDigest candidate
                            stablePlanSnapshotDigest (renderSnapshot rebuiltPlan) @?= prospectiveSnapshotPlanDigest candidate
                            fmap (fmap (const ())) (activateMigratedPlan session rebuiltBarrier bound epoch rebuiltPlan rebuiltBinding recoveredSet)
                        pure rebuilt
                recovered @?= Right ()
                pure (Right ())
    , testCase "completed-plan reconstruction refuses changed inputs and missing candidate state" $
        withMigrationProfile $ \project (root, _snapshot, _) oldBound profile session codec wire config drafts -> do
            let epoch = rootAuthorityEpoch (productionRootAuthority root)
            withProspectiveMigrationPlan session project profile oldBound codec wire config drafts $ \candidatePlan _binding candidate -> do
                frozen <- expectRight =<< withPlanMigration session project profile candidate
                (bound, _) <- expectRight =<< commitMigrationActivation session project frozen epoch
                withCompletedMigrationRecovery session project bound $ \recoveryProfile _barrier _recoveredSnapshot _oldSnapshot _recoveredSet -> do
                    retained <- completedMigrationRecords session project
                    let checkRetained = completedMigrationRecords session project >>= (@?= retained)
                        candidateDirectory = stablePlanSnapshotRoot (renderSnapshot candidatePlan)
                        changed = (validatedConfigValue config){Fixture.dockerfile = "changed-after-commit.Dockerfile"}
                    rooted <- withCanonicalProjectRoot (candidateDirectory </> "candidate.dhall") candidateDirectory $ \candidateRoot -> do
                        changedAttempt <- withValidatedConfig codec changed $ \changedWire changedConfig -> do
                            changedDrafts <- expectRight $
                                planDraftsFromValidatedBuilder candidateRoot changedConfig (\_ _ -> Right migrationCandidateStepPlan)
                            outcome <- withCompletedMigrationPlan session project recoveryProfile bound codec changedWire changedConfig changedDrafts $
                                \_ _ _ -> pure (Right ())
                            outcome @?= Left (ModeSnapshotMismatch (prospectiveSnapshotConfigDigest candidate) (validatedConfigDigest changedConfig))
                            checkRetained
                        either (assertFailure . show) pure changedAttempt
                        let verifyDraftRefusal stepPlan = do
                                changedDrafts <- expectRight $
                                    planDraftsFromValidatedBuilder candidateRoot config (\_ _ -> Right stepPlan)
                                outcome <- withCompletedMigrationPlan session project recoveryProfile bound codec wire config changedDrafts $
                                    \_ _ _ -> pure (Right ())
                                case outcome of
                                    Left (ModeInvalidIdentity reason) ->
                                        assertBool (Text.unpack reason)
                                            ("PlanHandoffEvidenceMismatch \"plan digest\"" `Text.isPrefixOf` reason)
                                    other -> assertFailure ("changed draft reconstructed completed plan: " <> show other)
                                checkRetained
                        verifyDraftRefusal testStepPlan
                        verifyDraftRefusal (migrationClusterPlanAt 3)
                    either (assertFailure . show) pure rooted
                    keys <- prospectiveMigrationKeys session
                    candidateKey <- case keys of
                        [found] -> pure found
                        _ -> assertFailure "the completed candidate key was not unique"
                    let readCandidate = do
                            observed <- expectRight =<< readProtectedRecord session candidateKey
                            maybe (assertFailure "the completed candidate disappeared") pure observed
                        overwriteCandidate bytes = do
                            prior <- readCandidate
                            _ <- expectRight =<< compareAndSwapProtectedRecord session candidateKey (ExpectVersion (protectedRecordVersion prior)) bytes
                            pure ()
                        assertMalformedCandidate = do
                            outcome <- withCompletedMigrationPlan session project recoveryProfile bound codec wire config drafts $
                                \_ _ _ -> pure (Right ())
                            outcome @?= Left (ModeMalformedRecord (recordKeyText candidateKey))
                            checkRetained
                    candidateRecord <- readCandidate
                    let (magic, versionAndFields) = ByteString.splitAt (ByteString.length "hostbootstrap/prospective-plan\NUL") (protectedRecordBytes candidateRecord)
                        unknownVersion = LazyByteString.toStrict (Builder.toLazyByteString (Builder.word64BE 2))
                    overwriteCandidate (magic <> unknownVersion <> ByteString.drop 8 versionAndFields)
                    assertMalformedCandidate
                    overwriteCandidate "malformed candidate bytes"
                    assertMalformedCandidate
                    malformedRecord <- readCandidate
                    _ <- expectRight =<< compareAndDeleteProtectedRecord session candidateKey (ExpectVersion (protectedRecordVersion malformedRecord))
                    missing <- withCompletedMigrationPlan session project recoveryProfile bound codec wire config drafts $ \_ _ _ -> pure (Right ())
                    missing @?= Left (ModeSnapshotMissing (stableMigrationKeyText (prospectiveSnapshotKey candidate)))
                    checkRetained
                    pure (Right ())
    , testCase "completed-plan reconstruction refuses a profile for a different stable migration key" $
        withMigrationProfile $ \project (root, _, _) oldBound profile session codec wire config drafts ->
            withProspectiveMigrationPlan session project profile oldBound codec wire config drafts $ \_ _ candidate -> do
                frozen <- expectRight =<< withPlanMigration session project profile candidate
                (bound, _) <- expectRight =<< commitMigrationActivation session project frozen (rootAuthorityEpoch (productionRootAuthority root))
                retained <- completedMigrationRecords session project
                withMigrationProfile $ \otherProject (otherRoot, _, _) otherOld otherProfile otherSession otherCodec otherWire otherConfig otherDrafts ->
                    withProspectiveMigrationPlan otherSession otherProject otherProfile otherOld otherCodec otherWire otherConfig otherDrafts $ \_ _ otherCandidate -> do
                        otherFrozen <- expectRight =<< withPlanMigration otherSession otherProject otherProfile otherCandidate
                        (otherBound, _) <- expectRight =<< commitMigrationActivation otherSession otherProject otherFrozen (rootAuthorityEpoch (productionRootAuthority otherRoot))
                        withCompletedMigrationRecovery otherSession otherProject otherBound $ \otherRecovery otherBarrier _ _ _ -> do
                            let suppliedKey = stableMigrationKeyText (migrationBarrierKey otherBarrier)
                                committedKey = stableMigrationKeyText (prospectiveSnapshotKey candidate)
                            assertBool "fixture must publish distinct completed migration keys" (suppliedKey /= committedKey)
                            outcome <- withCompletedMigrationPlan session project (unsafeCoerce otherRecovery) bound codec wire config drafts $
                                \_ _ _ -> pure (Right ())
                            outcome @?= Left (ModeSnapshotMismatch suppliedKey committedKey)
                            completedMigrationRecords session project >>= (@?= retained)
                            pure (Right ())
                pure (Right ())
    , testCase "a run with no completed migration has nothing to recover" $
        withMigrationProfile $ \project _ bound _profile session _codec _wire _config _drafts -> do
            outcome <-
                withCompletedMigrationRecovery
                    session
                    project
                    bound
                    (\_ _ _ _ _ -> pure (Right ()))
            case outcome of
                Left (ModeWrongRecoveryScope expected observed) -> do
                    expected @?= "completed-migration"
                    observed @?= "normal revision"
                    pure (Right ())
                other -> assertFailure ("expected a wrong-scope refusal, got " <> show other)
    ]

withFreshMigrationSource ::
    ( forall projectId brokerGeneration specDigest planDigest.
      InstalledProjectIdentity projectId ->
      ProductionRoot projectId brokerGeneration VerbUp ->
      VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
      BoundRunLease (Production projectId) specDigest planDigest brokerGeneration ->
      IO ()
    ) ->
    IO ()
withFreshMigrationSource use =
    withCanonicalSnapshotStore $ \canonical _ store ->
        Fixture.withFixtureInstalledProject $ \project -> do
            outcome <- withProductionRoot store project ProjectUp $ \root ->
                withBoundSnapshot canonical root $ \snapshot -> do
                    bound <- expectRight =<< bindRunLease (productionRootUnboundLease root) snapshot pure
                    use project root snapshot bound
                    pure (Right ())
            outcome @?= Right ()

withAlternateMigrationSpecSnapshot ::
    InstalledProjectIdentity projectId ->
    (forall specDigest planDigest. VerifiedPlanSnapshot (Production projectId) specDigest planDigest -> IO ()) ->
    IO ()
withAlternateMigrationSpecSnapshot project consume =
    withStore $ \store -> do
        outcome <- withProductionRoot store project ProjectUp $ \root -> do
            let authority = productionRootAuthority root
                unbound = productionRootUnboundLease root
                directory = protectedStoreRoot store
            rooted <- withCanonicalProjectRoot (directory </> "alternate.dhall") directory $ \canonicalRoot -> do
                opened <- withProductionLifecycleProfile (rootScopeAuthority authority)
                    (productionActiveMode (productionRootModeLease root)) unbound $ \profile ->
                        withProductionProjectCodec @Fixture.SecretProjectConfig $ \codec -> do
                            let base = Fixture.defaultProjectConfig (installedProjectName project)
                                    (Text.pack (canonicalProjectRootPath canonicalRoot)) Context.HostOrchestrator
                                value = Fixture.SecretProjectConfig (Fixture.context base)
                                    (V.productionSecretRef (V.ProductionPrompt "migration test"))
                            validated <- withValidatedConfig codec value $ \_ config -> do
                                drafts <- expectRight (planDraftsFromValidatedBuilder canonicalRoot config (\_ _ -> Right migrationOldStepPlan))
                                action <- expectRight $ withProjectPlan profile canonicalRoot config drafts $ \plan ->
                                    withPersistedPlanSnapshot authority unbound plan (\snapshot _ _ _ _ -> consume snapshot) >>= expectRight
                                action
                            expectRight validated
                expectRight opened >>= id
            expectRight rooted
            pure (Right ())
        outcome @?= Right ()

type MigrationProfileFixture result =
    forall projectId brokerGeneration oldSpecDigest oldPlanDigest oldPlanId session newSpecDigest configDigest configId.
      InstalledProjectIdentity projectId ->
      ( ProductionRoot projectId brokerGeneration VerbUp
      , VerifiedPlanSnapshot (Production projectId) oldSpecDigest oldPlanDigest
      , BoundPlanSnapshot (Production projectId) oldSpecDigest oldPlanDigest oldPlanId
      ) ->
      BoundRunLease
        (Production projectId)
        oldSpecDigest
        oldPlanDigest
        brokerGeneration ->
      ProjectUpMigrationProfile
        projectId
        oldSpecDigest
        oldPlanDigest
        brokerGeneration ->
      ProtectedSession session ->
      ProjectCodec (Production projectId) newSpecDigest Fixture.ProjectConfig ->
      VerifiedConfigWire (Production projectId) configDigest configId ->
      ValidatedConfig (Production projectId) newSpecDigest configId (Fixture.ProjectConfig (Production projectId)) ->
      NonEmpty (PlanDraft (Production projectId) newSpecDigest (Fixture.ProjectConfig (Production projectId))) ->
      IO (Either ModeError result)

withMigrationProfile :: MigrationProfileFixture () -> IO ()
withMigrationProfile use = withMigrationProfileThen use pure

withMigrationProfileThen :: MigrationProfileFixture intermediate -> (intermediate -> IO result) -> IO result
withMigrationProfileThen use = withMigrationProfileResources (\_ -> use)

withMigrationProfileResources ::
    (IO (RecordKey, ByteString.ByteString) -> MigrationProfileFixture intermediate) ->
    (intermediate -> IO result) ->
    IO result
withMigrationProfileResources use = withMigrationProfileStoreResources (const use)

withMigrationProfileStoreResources ::
    (ProtectedStore -> IO (RecordKey, ByteString.ByteString) -> MigrationProfileFixture intermediate) ->
    (intermediate -> IO result) ->
    IO result
withMigrationProfileStoreResources use finish =
    Fixture.withFixtureProjectPlanRoot migrationOldStepPlan $ \store project root oldPlan -> do
        outcome <-
            withPersistedPlanSnapshot
                (productionRootAuthority root)
                (productionRootUnboundLease root)
                oldPlan
                ( \snapshot oldBoundPlan _binding bound _recovery -> do
                    writeMigrationResourceRecords store oldPlan
                    case withProjectUpMigrationProfile (productionRootAuthority root) (productionRootModeLease root) bound snapshot of
                        Left failure -> pure (Left failure)
                        Right profile ->
                            withProtectedEntry' store $ \session ->
                                withSystemTempDirectory "hostbootstrap-migration-candidate" $ \directory -> do
                                    migrationProfileRun profile @?= "production"
                                    migrationProfileOldSpecDigest profile @?= planSnapshotSpecDigest snapshot
                                    migrationProfileEpoch profile @?= brokerEpochWord (rootAuthorityEpoch (productionRootAuthority root))
                                    rooted <- withCanonicalProjectRoot (directory </> "candidate.dhall") "." $ \candidateRoot ->
                                        withProductionProjectCodec @Fixture.ProjectConfig $ \codec -> do
                                            let value = Fixture.defaultProjectConfig (installedProjectName project) (Text.pack (canonicalProjectRootPath candidateRoot)) Context.HostOrchestrator
                                            validated <- withValidatedConfig codec value $ \wire config -> do
                                                drafts <-
                                                    either (fail . show) pure $
                                                        planDraftsFromValidatedBuilder candidateRoot config (\_ _ -> Right migrationCandidateStepPlan)
                                                use store (migrationResourceRecord oldPlan 2)
                                                    project (root, snapshot, oldBoundPlan) bound profile session codec wire config drafts
                                            either fail pure validated
                                    either (fail . show) pure rooted
                )
        intermediate <- either (assertFailure . show) (either (assertFailure . show) pure) outcome
        finish intermediate

migrationOldStepPlan :: StepPlan
migrationOldStepPlan =
    either (error . show) id $
        mkStepPlan [deployKindStep "cluster" (StepFrame "host" "Host") (const (pure StepChanged))]

migrationCandidateStepPlan :: StepPlan
migrationCandidateStepPlan = migrationClusterPlanAt 2

migrationClusterPlanAt :: Word64 -> StepPlan
migrationClusterPlanAt revision =
    either (error . show) id $
        mkStepPlan
            [ implementedAt
                (either error id (mkStepImplementationRevision revision))
                (deployKindStep "cluster" (StepFrame "host" "Host") (const (pure StepChanged)))
            ]

writeMigrationResourceRecords ::
    ProtectedStore ->
    ProjectPlan scope specDigest planId configId cfg ->
    IO ()
writeMigrationResourceRecords store plan = do
    (key, bytes) <- migrationResourceRecord plan 1
    written <- withProtectedEntry store $ \session ->
        compareAndSwapProtectedRecord session key ExpectAbsent bytes
    either (assertFailure . show) (const (pure ())) written

migrationResourceRecord ::
    ProjectPlan scope specDigest planId configId cfg ->
    Word64 ->
    IO (RecordKey, ByteString.ByteString)
migrationResourceRecord plan generation = case NonEmpty.toList (forward plan) of
    [node] ->
        either (assertFailure . show) id $
            withPlannedResourceOfKind plan ClusterResourceKind (plannedStepOperationKey node) $ \planned -> do
                let operation = Text.pack (operationKeyText (plannedStepOperationKey node))
                bytes <-
                    either (assertFailure . show) pure $
                        renderResourceRecordBundle plan planned generation operation 1 "running" "adapter-v1" True
                rawKey <-
                    either (assertFailure . show) pure $
                        resourceRecordKey (stablePlanSnapshotDigest (renderSnapshot plan)) (plannedResourceFrame planned) (plannedResourceKey planned)
                key <- either (assertFailure . show) pure (mkRecordKey rawKey)
                pure (key, bytes)
    _ -> assertFailure "the migration old-plan fixture is not a singleton"

-- | The recorded migration side of the barrier, read back off the durable record.
readRecordedRevisionKind ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    BoundRunLease
        (Production projectId)
        specDigest
        planDigest
        brokerGeneration ->
    IO OpenRevisionKind
readRecordedRevisionKind session project bound = do
    observed <- readRecordedOpenRevisionKind session project bound
    expectRight observed

prospectiveMigrationKeys :: ProtectedSession session -> IO [RecordKey]
prospectiveMigrationKeys session =
    filter (Text.isPrefixOf "prospective." . recordKeyText) <$> (expectRight =<< listProtectedRecords session)

completedMigrationRecords ::
    ProtectedSession session -> InstalledProjectIdentity projectId -> IO (ProtectedRecord, ProtectedRecord)
completedMigrationRecords session project = do
    (leaseKey, modeKey) <- projectRunRecordKeys project "production"
    (,) <$> readRequired leaseKey <*> readRequired modeKey
  where
    readRequired key = do
        observed <- expectRight =<< readProtectedRecord session key
        maybe (assertFailure ("missing committed migration record " <> Text.unpack (recordKeyText key))) pure observed

readMigrationFixtureRecord :: ProtectedSession session -> RecordKey -> IO ProtectedRecord
readMigrationFixtureRecord session key = do
    observed <- expectRight =<< readProtectedRecord session key
    maybe (assertFailure ("missing migration fixture record " <> Text.unpack (recordKeyText key))) pure observed

migrationFixtureKeys :: InstalledProjectIdentity projectId -> IO (RecordKey, RecordKey)
migrationFixtureKeys project = do
    (leaseKey, _) <- projectRunRecordKeys project "production"
    encodedProject <- expectRight (mkRecordName (installedProjectName project))
    revisionKey <- expectKey ("migration." <> encodedProject <> recordTupleSeparator <> "production")
    pure (leaseKey, revisionKey)

withMigrationFixtureRecord ::
    ProtectedSession session -> RecordKey -> ByteString.ByteString -> IO result -> IO result
withMigrationFixtureRecord session key replacement use = do
    original <- readMigrationFixtureRecord session key
    version <- expectRight =<< compareAndSwapProtectedRecord session key
        (ExpectVersion (protectedRecordVersion original)) replacement
    result <- use
    _ <- expectRight =<< compareAndSwapProtectedRecord session key
        (ExpectVersion version) (protectedRecordBytes original)
    pure result

assertMigrationRefusal :: ProtectedSession session -> ModeError -> IO (Either ModeError result) -> IO ()
assertMigrationRefusal session expected attempt = do
    before <- expectRight =<< protectedStoreImageIn session
    observed <- attempt
    (() <$ observed) @?= Left expected
    (expectRight =<< protectedStoreImageIn session) >>= (@?= before)

withBoundSnapshot ::
    CanonicalPlanSnapshot ->
    ProductionRoot projectId brokerGeneration verb ->
    ( forall specDigest planDigest.
      VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withBoundSnapshot canonical root use = do
    let unbound = productionRootUnboundLease root
    persisted <- persistCanonicalPlanSnapshot unbound 1 canonical
    case persisted of
        Left failure -> pure (Left failure)
        Right () -> verifyPlanSnapshot unbound use

withFreshHarnessRoot ::
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    ( forall runId brokerGeneration.
      HarnessRoot projectId runId brokerGeneration VerbUp ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withFreshHarnessRoot store project use = do
    swept <- recoverAbandonedHarnessRuns store project neverResolves neverResolves
    case swept of
        Left failure -> pure (Left failure)
        Right proof ->
            withHarnessRoot
                store
                project
                ProjectUp
                (satisfiedPreconditions project)
                proof
                use

readModeRecord ::
    ProtectedStore ->
    RecordKey ->
    IO (Either ModeError (Maybe ProtectedRecord))
readModeRecord store key =
    withProtectedEntry' store $ \session -> do
        observed <- readProtectedRecord session key
        pure (either (Left . ModeStoreFailure) Right observed)

expectCloseKey :: Text -> IO InvocationCloseKey
expectCloseKey raw = case mkInvocationCloseKey raw of
    Left failure -> assertFailure (show failure)
    Right key -> pure key

expectKey :: Text -> IO RecordKey
expectKey raw = case mkRecordKey raw of
    Left failure -> assertFailure (show failure)
    Right key -> pure key

authorityFacadeExports :: Text -> Either Text [Text]
authorityFacadeExports source = do
    afterMarker <-
        maybe
            (Left "the Authority module header is absent")
            (Right . Text.drop (Text.length marker))
            (nonEmptySuffix marker source)
    let (body, closing) = Text.breakOn "\n) where" afterMarker
    if Text.null closing
        then Left "the Authority export list terminator is absent"
        else
            Right
                [ Text.dropWhileEnd (== ',') (Text.strip line)
                | line <- Text.lines body
                , not (Text.null (Text.strip line))
                ]
  where
    marker = "module HostBootstrap.Authority ("
    nonEmptySuffix needle haystack =
        let suffix = snd (Text.breakOn needle haystack)
         in if Text.null suffix then Nothing else Just suffix

isLeft :: Either failure success -> Bool
isLeft (Left _) = True
isLeft _ = False

isRight :: Either failure success -> Bool
isRight (Right _) = True
isRight _ = False

isPrefix :: Text -> Text -> Bool
isPrefix = Text.isPrefixOf

-- | What a separate process observed when it attempted the same entry.
data EntryProbe = Acquired | Contended | ProbeFailed String
    deriving (Eq, Show)

{- | Attempt the store's exclusive entry from a *different process*, using the
production primitive rather than a lookalike: the test executable re-invokes
itself with the probe argument 'Spec.hs' dispatches.
-}
probeEntry :: FilePath -> FilePath -> IO EntryProbe
probeEntry executable storeRoot = do
    (code, out, err) <-
        readProcessWithExitCode executable ["--hostbootstrap-protected-entry-probe", storeRoot] ""
    pure $ case code of
        ExitSuccess -> Acquired
        ExitFailure 3 -> Contended
        ExitFailure other -> ProbeFailed (show other <> " " <> out <> " " <> err)

{- | What a separate process observed when it attempted a lifecycle profile
against this project's store. 'ProfileRefusedBy' carries the mode name the
competitor was refused by — its own observation, not the holder's state.
-}
data ProfileProbe
    = ProfileAcquired
    | ProfileRefusedBy Text
    | ProfileProbeFailed String
    deriving (Eq, Show)

-- | Attempt a lifecycle profile from a *different process*.
probeProfile :: FilePath -> FilePath -> String -> IO ProfileProbe
probeProfile executable storeRoot profile =
    withSystemTempDirectory "hostbootstrap-profile-probe" $ \directory -> do
        let reasonPath = directory </> "reason"
        (code, out, err) <-
            readProcessWithExitCode
                executable
                ["--hostbootstrap-mode-profile-probe", storeRoot, profile, reasonPath]
                ""
        case code of
            ExitSuccess -> pure ProfileAcquired
            ExitFailure 3 -> do
                reason <- readFile reasonPath
                pure $ case Text.splitOn "\t" (Text.pack reason) of
                    (held : _) -> ProfileRefusedBy held
                    [] -> ProfileProbeFailed reason
            ExitFailure other -> do
                reason <- readReasonIfPresent reasonPath
                pure (ProfileProbeFailed (show other <> " " <> reason <> " " <> out <> " " <> err))

readReasonIfPresent :: FilePath -> IO String
readReasonIfPresent path = do
    present <- doesFileExist path
    if present then readFile path else pure ""

protectedRecordNameCases :: [TestTree]
protectedRecordNameCases =
    [ testCase "record names refuse every ambiguous segment" $
        forM_ ["", "a//b", "/a", "a/", "a.b", "a.b:c", ":b", "a:", "a:.b", "a:b.", "a:b./c", "a:b..c", "a:b:c", "a b", "é", "namespace:٣"] $ \identity ->
            case mkRecordName identity of
                Left (ProtectedInvalid _) -> pure ()
                other -> assertFailure ("expected an ambiguous-name refusal for " <> show identity <> ", got " <> show other)
    , testCase "record keys are ASCII, case-free and filesystem-distinct" $ do
        forM_ ["Alpha", "é", "٣", "nul", "CON", "com1.rec", "lpt9.extra", "a.", Text.replicate 201 "a"] $ \raw ->
            case mkRecordKey raw of
                Left (ProtectedInvalid _) -> pure ()
                other -> assertFailure ("expected a filesystem-key refusal for " <> show raw <> ", got " <> show other)
        forM_ ["alpha-1_b.c", "com10", "prefix.nul", Text.replicate 200 "a"] $ \raw ->
            fmap recordKeyText (mkRecordKey raw) @?= Right raw
    , testCase "record names are injective and invertible" $ do
        let admitted =
                [ (identity, encoded)
                | identity <- recordNameEnumerationInputs "ab.:A_"
                , Right encoded <- [mkRecordName identity]
                ]
            collisions =
                Map.filter ((> 1) . length)
                    (Map.fromListWith (<>) [(Text.toLower encoded, [identity]) | (identity, encoded) <- admitted])
        assertBool "the enumeration admitted no identities" (not (null admitted))
        forM_ admitted $ \(identity, encoded) -> do
            recordNameIdentity encoded @?= identity
            assertBool "an encoded identity contains the tuple separator" (not (recordTupleSeparator `Text.isInfixOf` encoded))
        collisions @?= Map.empty
    , testCase "scalar identity fields refuse path injection and share the canonical segment codec" $ do
        assertBool "the namespaced path is a valid whole identity" (isRight (mkRecordName "cluster:a/b"))
        case mkRecordSegment "cluster:a/b" of
            Left (ProtectedInvalid _) -> pure ()
            other -> assertFailure ("the scalar field admitted a path: " <> show other)
        mkRecordSegment "Cluster:Build_A.v2" @?= mkRecordName "Cluster:Build_A.v2"
    , testCase "case-variant record names stay distinct" $ do
        let encodings =
                [ ("project:Build", "project._build")
                , ("project:build", "project.build")
                , ("a_b", "a__b")
                , ("aB", "a_b")
                , ("Project:Build_A/Core:Run", "_project._build___a.._core._run")
                ]
        forM_ encodings $ \(identity, encoded) -> do
            mkRecordName identity @?= Right encoded
            recordNameIdentity encoded @?= identity
        upper <- expectRight (mkRecordName "project:Build")
        lower <- expectRight (mkRecordName "project:build")
        underscore <- expectRight (mkRecordName "a_b")
        escaped <- expectRight (mkRecordName "aB")
        assertBool "case folding merged the project identities" (Text.toLower upper /= Text.toLower lower)
        assertBool "the underscore collided with an uppercase escape" (Text.toLower underscore /= Text.toLower escaped)
    , testCase "case-variant identities keep separate durable records" $
        withStore $ \store -> do
            let identities =
                    [ ("project:Build", "uppercase operation")
                    , ("project:build", "lowercase operation")
                    , ("a_b", "literal underscore")
                    , ("aB", "escaped uppercase")
                    ]
            forM_ identities $ \(identity, bytes) -> do
                key <- expectRight (mkRecordName identity >>= mkRecordKey)
                written <- withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session key ExpectAbsent bytes
                recordVersionWord <$> written @?= Right 1
            forM_ identities $ \(identity, bytes) -> do
                key <- expectRight (mkRecordName identity >>= mkRecordKey)
                observed <- withProtectedEntry store $ \session -> readProtectedRecord session key
                fmap (fmap protectedRecordBytes) observed @?= Right (Just bytes)
            listed <- withProtectedEntry store listProtectedRecords
            length <$> listed @?= Right (length identities)
    ]

-- A source guard holds ordering and cleanup scope. Host power loss and a
-- mid-write disk failure cannot be reproduced through the store's public API.
protectedDurabilityCases :: [TestTree]
protectedDurabilityCases =
    [ testCase "a maximum-length record key publishes and replaces beyond MAX_PATH" $
        withSystemTempDirectory "hostbootstrap-long-record" $ \temporary -> do
            let root = temporary </> ("store-" <> replicate 80 'x')
                rawKey = Text.replicate 200 "a"
                destination = root </> "records" </> (Text.unpack rawKey <> ".rec")
            assertBool "the fixture does not cross the Windows path bound" (length destination > 260)
            store <- expectRight =<< openProtectedStore root
            key <- expectKey rawKey
            first <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session key ExpectAbsent "first complete record")
            second <- expectRight =<< withProtectedEntry store (\session -> compareAndSwapProtectedRecord session key (ExpectVersion first) "replacement complete record")
            recordVersionWord second @?= 2
            observed <- withProtectedEntry store (\session -> readProtectedRecord session key)
            fmap (fmap protectedRecordBytes) observed @?= Right (Just "replacement complete record")
            reopened <- expectRight =<< openProtectedStore root
            protectedStoreIdentity reopened @?= protectedStoreIdentity store
            assertNoRecordTemporaries store
    , testCase "publishBytes syncs before it renames and cleans up every failure" $ do
        source <-
            SourceGuard.withPackageSourceIn [] $ \packageRoot _ -> do
                description <- SourceGuard.readPackageDescription
                path <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Protected"
                SourceGuard.repoRelativePath packageRoot path @?= "internal/ownership/HostBootstrap/Protected.hs"
                readFile path
        publication <- SourceGuard.withPackageSourceIn [] $ \packageRoot _ -> do
            description <- SourceGuard.readPackageDescription
            path <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Protected.Publication"
            SourceGuard.repoRelativePath packageRoot path @?= "internal/ownership/HostBootstrap/Protected/Publication.hs"
            readFile path
        assertBool "the store must import the canonical publication primitives"
            (SourceGuard.importsModule "HostBootstrap.Protected.Publication" source)
        let publisher =
                [ "publishBytes :: FilePath -> ByteString -> IO ()"
                , "publishBytes destination bytes = do"
                , "stamp <- getMonotonicTimeNSec"
                , "let temporary = destination <.> (\"tmp-\" <> showHex64 stamp)"
                , "( do"
                , "withFile temporary IO.WriteMode $ \\handle -> do"
                , "ByteString.hPut handle bytes"
                , "hFlush handle"
                , "syncPublishedFile temporary"
                , "renamePublishedFile temporary destination"
                , "syncPublishedParent destination"
                , ") `onException` Safe.catchIO (removeFile temporary) (const (pure ()))"
                , "data ProtectedError"
                ]
            platformSync =
                [ "syncPublishedFile :: FilePath -> IO ()"
                , "#if defined(mingw32_HOST_OS)"
                , "syncPublishedFile path = do"
                , "nativePath <- windowsPublishedPath path"
                , "bracket (createFile nativePath gENERIC_WRITE fILE_SHARE_READ Nothing oPEN_EXISTING fILE_ATTRIBUTE_NORMAL Nothing) closeHandle flushFileBuffers"
                , "#else"
                , "syncPublishedFile path ="
                , "bracket (openFd path ReadWrite defaultFileFlags{cloexec = True}) closeFd syncPublishedDescriptor"
                , "#endif"
                , "renamePublishedFile :: FilePath -> FilePath -> IO ()"
                , "#if defined(mingw32_HOST_OS)"
                , "renamePublishedFile source destination = do"
                , "nativeSource <- windowsPublishedPath source"
                , "nativeDestination <- windowsPublishedPath destination"
                , "moveFileEx nativeSource (Just nativeDestination) (mOVEFILE_REPLACE_EXISTING .|. moveFileWriteThrough)"
                , "windowsPublishedPath :: FilePath -> IO FilePath"
                , "windowsPublishedPath path"
                , "| isPrefixOf \"\\\\\\\\?\\\\\" path || isPrefixOf \"\\\\\\\\.\\\\\" path = pure path"
                , "| otherwise = do"
                , "absolute <- getFullPathName path"
                , "pure $"
                , "if isPrefixOf \"\\\\\\\\\" absolute"
                , "then \"\\\\\\\\?\\\\UNC\\\\\" <> drop 2 absolute"
                , "else \"\\\\\\\\?\\\\\" <> absolute"
                , "foreign import capi unsafe \"windows.h value MOVEFILE_WRITE_THROUGH\""
                , "moveFileWriteThrough :: MoveFileFlag"
                , "#else"
                , "renamePublishedFile = renameFile"
                , "#endif"
                , "syncPublishedParent :: FilePath -> IO ()"
                , "#if defined(mingw32_HOST_OS)"
                , "syncPublishedParent _destination = pure ()"
                , "#else"
                , "syncPublishedParent destination = do"
                , "bracket (openFd (takeDirectory destination) ReadOnly defaultFileFlags{cloexec = True}) closeFd fileSynchronise"
                , "#if defined(darwin_HOST_OS)"
                , "syncPublishedFile destination"
                , "#endif"
                , "#endif"
                , "#if !defined(mingw32_HOST_OS)"
                , "syncPublishedDescriptor :: Fd -> IO ()"
                , "#if defined(darwin_HOST_OS)"
                , "syncPublishedDescriptor (Fd descriptor) ="
                , "throwErrnoIfMinus1_ \"fcntl(F_FULLFSYNC)\" (c_fcntlFullSync descriptor fullFsyncCommand)"
                , "foreign import capi safe \"fcntl.h fcntl\""
                , "c_fcntlFullSync :: CInt -> CInt -> IO CInt"
                , "foreign import capi unsafe \"fcntl.h value F_FULLFSYNC\""
                , "fullFsyncCommand :: CInt"
                , "#else"
                , "syncPublishedDescriptor = fileSynchronise"
                , "#endif"
                , "#endif"
                ]
        -- Both declaration boundaries are included: a write before the handler,
        -- an early close/sync return, or a swallowed sync failure changes the
        -- complete action, rather than merely leaving ordered names elsewhere.
        SourceGuard.countHaskellTokenSequence (SourceGuard.haskellTokens (unlines publisher)) source @?= 1
        SourceGuard.countHaskellTokenSequence (SourceGuard.haskellTokens (unlines platformSync)) publication @?= 1
    ]

assertNoRecordTemporaries :: ProtectedStore -> IO ()
assertNoRecordTemporaries store = do
    entries <- listDirectory (protectedStoreRoot store </> "records")
    filter (Text.isInfixOf ".rec.tmp-" . Text.pack) entries @?= []

protectedIdentityCases :: [TestTree]
protectedIdentityCases =
    [ testCase "incompatible store identities refuse without changing any file" $
        forM_ identityFixtures $ \(envelope, reason) ->
            withSystemTempDirectory "hostbootstrap-store-identity-refusal" $ \root -> do
                createDirectoryIfMissing True (root </> "records")
                let files =
                        [ ("store.lock", "existing lock bytes")
                        , ("sentinel", "unrelated file bytes")
                        , ("records" </> "_b.rec", "hbps1 1\nliteral underscore record\n")
                        , ("records" </> "b.rec", "hbps1 3\nother record\n")
                        ]
                            <> maybe [] (\bytes -> [("store.identity", bytes)]) envelope
                    snapshot = do
                        rootEntries <- sort <$> listDirectory root
                        recordEntries <- sort <$> listDirectory (root </> "records")
                        contents <- traverse (\(path, _) -> (,) path <$> ByteString.readFile (root </> path)) files
                        pure (rootEntries, recordEntries, contents)
                forM_ files $ \(path, bytes) -> ByteString.writeFile (root </> path) bytes
                before <- snapshot
                opened <- openProtectedStore root
                case opened of
                    Left failure -> failure @?= ProtectedInvalid reason
                    Right _ -> assertFailure ("an incompatible identity envelope was admitted: " <> show envelope)
                snapshot >>= (@?= before)
    , testCase "an empty identity is refused even without records" $
        withSystemTempDirectory "hostbootstrap-empty-store-identity" $ \root -> do
            createDirectoryIfMissing True (root </> "records")
            ByteString.writeFile (root </> "store.identity") ""
            opened <- openProtectedStore root
            case opened of
                Left failure -> failure @?= ProtectedInvalid incompatibleReason
                Right _ -> assertFailure "an empty identity was replaced with a fresh store"
            ByteString.readFile (root </> "store.identity") >>= (@?= "")
            sort <$> listDirectory root >>= (@?= ["records", "store.identity"])
    , testCase "a current identity envelope preserves its opaque nonce" $
        forM_ ["replacement-store-origin", "nonce-λ"] $ \nonce ->
            withSystemTempDirectory "hostbootstrap-current-store-identity" $ \root -> do
                let envelope = TextEncoding.encodeUtf8 ("hbps2 " <> nonce <> "\n")
                ByteString.writeFile (root </> "store.identity") envelope
                store <- expectRight =<< openProtectedStore root
                protectedStoreIdentityText (protectedStoreIdentity store) @?= nonce
                reopened <- expectRight =<< openProtectedStore root
                protectedStoreIdentity reopened @?= protectedStoreIdentity store
                ByteString.readFile (root </> "store.identity") >>= (@?= envelope)
    ]
  where
    incompatibleReason = "the protected store identity envelope is incompatible with record-name encoding hbps2"
    identityFixtures :: [(Maybe ByteString.ByteString, Text)]
    identityFixtures =
        [ (Just "hbps-old-nonce\n", incompatibleReason)
        , (Just "hbps9 nonce\n", incompatibleReason)
        , (Just "", incompatibleReason)
        , (Just "hbps2 \n", incompatibleReason)
        , (Just "hbps2 nonce", incompatibleReason)
        , (Just "hbps2 nonce\nextra\n", incompatibleReason)
        , (Just "hbps2 two nonces\n", incompatibleReason)
        , (Just (ByteString.pack [255]), incompatibleReason)
        , (Nothing, "the protected store identity envelope is missing from a populated store")
        ]

recordNameEnumerationInputs :: [Char] -> [Text]
recordNameEnumerationInputs alphabet =
    [ Text.intercalate "/" path
    | pathLength <- [1, 2]
    , path <- replicateM pathLength segments
    ]
  where
    segments = [Text.pack segment | width <- [1, 2, 3], segment <- replicateM width alphabet]

protectedMalformedHeaderCases :: [TestTree]
protectedMalformedHeaderCases =
    [ testCase "every malformed record header is refused" $
        withStore $ \store -> do
            key <- expectKey "malformed-header"
            forM_
                [ ("garbage", "the record has no header terminator")
                , ("xxxx 1\nbody", "unknown record magic")
                , ("hbps1 0\nbody", "the record version is not a positive integer")
                , ("hbps1 -3\nbody", "the record version is not a positive integer")
                , ("hbps1 18446744073709551616\nbody", "the record version is not a positive integer")
                , ("hbps1 x\nbody", "the record version is not a positive integer")
                , ("hbps1\nbody", "the record header is not <magic> <version>")
                , ("hbps1 1 2\nbody", "the record header is not <magic> <version>")
                ]
                $ \(bytes, reason) -> do
                    ByteString.writeFile (protectedStoreRoot store </> "records" </> "malformed-header.rec") bytes
                    observed <- withProtectedEntry store (\session -> readProtectedRecord session key)
                    observed @?= Left (ProtectedMalformedRecord (recordKeyText key) reason)
    , testCase "full-width record versions are readable and the maximum cannot wrap" $
        withStore $ \store -> do
            key <- expectKey "full-width-version"
            let path = protectedStoreRoot store </> "records" </> "full-width-version.rec"
                raw version = "hbps1 " <> version <> "\nbody"
            ByteString.writeFile path (raw "9223372036854775808")
            aboveSigned <- withProtectedEntry store (\session -> readProtectedRecord session key)
            case aboveSigned of
                Right (Just record) -> recordVersionWord (protectedRecordVersion record) @?= 9223372036854775808
                other -> assertFailure ("expected the full-width version, observed " <> show other)
            ByteString.writeFile path (raw "18446744073709551615")
            result <- withProtectedEntry store $ \session -> do
                observed <- readProtectedRecord session key
                case observed of
                    Right (Just record) -> do
                        let version = protectedRecordVersion record
                        if recordVersionWord version /= maxBound
                            then pure (Left (ProtectedInvalid "incorrect maximum record version"))
                            else compareAndSwapProtectedRecord session key (ExpectVersion version) "replacement"
                    Left failure -> pure (Left failure)
                    Right Nothing -> pure (Left (ProtectedInvalid "maximum-version record disappeared"))
            result @?= Left (ProtectedInvalid "protected record version is exhausted")
            ByteString.readFile path >>= (@?= raw "18446744073709551615")
    ]

protectedEntryThreadCases :: [TestTree]
protectedEntryThreadCases =
    [ testCase "the protected entry refuses re-entry from its holder" $
        withStore $ \store -> do
            result <- timeout 1000000 $
                withProtectedEntry store $ \_ -> do
                    nested <- withProtectedEntry store (\_ -> pure (Right ()))
                    assertReentryRefusal nested
                    attempted <- tryProtectedEntry store (\_ -> pure (Right ()))
                    assertReentryRefusal attempted
                    pure (Right ())
            result @?= Just (Right ())
    , testCase "independent handles share one in-process protected entry" $
        withStore $ \store -> do
            peer <- expectRight =<< openProtectedStore (protectedStoreRoot store </> ".")
            otherResult <- newEmptyMVar
            held <- withProtectedEntry store $ \_ -> do
                nested <- tryProtectedEntry peer (\_ -> pure (Right ()))
                assertReentryRefusal nested
                _ <- forkIO (tryProtectedEntry peer (\_ -> pure (Right ())) >>= putMVar otherResult)
                observed <- timeout 2000000 (takeMVar otherResult)
                observed @?= Just (Right Nothing)
                pure (Right ())
            held @?= Right ()
            available <- tryProtectedEntry peer (\_ -> pure (Right ()))
            available @?= Right (Just ())
    , testCase "different protected stores retain independent entries" $
        withStore $ \first ->
            withStore $ \second -> do
                held <- withProtectedEntry first $ \_ -> do
                    entered <- tryProtectedEntry second (\_ -> pure (Right ()))
                    entered @?= Right (Just ())
                    pure (Right ())
                held @?= Right ()
    , testCase "an in-process peer thread sees the held entry as contention" $
        withStore $ \store -> do
            entered <- newEmptyMVar
            release <- newEmptyMVar
            completed <- newEmptyMVar
            _ <- forkIO $ do
                held <- withProtectedEntry store $ \_ -> do
                    putMVar entered ()
                    takeMVar release
                    pure (Right ())
                putMVar completed held
            let releasePeer = do
                    putMVar release ()
                    finished <- timeout 2000000 (takeMVar completed)
                    finished @?= Just (Right ())
            ( do
                started <- timeout 2000000 (takeMVar entered)
                started @?= Just ()
                contended <- timeout 1000000 (tryProtectedEntry store (\_ -> pure (Right ())))
                contended @?= Just (Right Nothing)
                ) `finally` releasePeer
            available <- timeout 1000000 (tryProtectedEntry store (\_ -> pure (Right ())))
            available @?= Just (Right (Just ()))
    ]

assertReentryRefusal :: Either ProtectedError result -> IO ()
assertReentryRefusal result = case result of
    Left (ProtectedInvalid reason) ->
        assertBool ("expected a re-entry refusal, got " <> show reason) ("not re-entrant" `Text.isInfixOf` reason)
    Left other -> assertFailure ("expected ProtectedInvalid, got " <> show other)
    Right _ -> assertFailure "the holder entered its own store again"

protectedSessionExtentCases :: [TestTree]
protectedSessionExtentCases =
    [ testCase "escaped protected IO actions are refused after entry exit" $
        withSessionExtentStore $ \store key version -> do
            captured <- withProtectedEntry store (\session -> pure (Right (protectedSessionActions session key version)))
            actions <- either (assertFailure . show) pure captured
            assertSessionActionsRefused "no longer live" actions
            assertSessionRecordUnchanged store key
    , testCase "a successful nonblocking entry revokes its escaped IO actions" $
        withSessionExtentStore $ \store key version -> do
            captured <- tryProtectedEntry store (\session -> pure (Right (protectedSessionActions session key version)))
            case captured of
                Right (Just actions) -> assertSessionActionsRefused "no longer live" actions
                Right Nothing -> assertFailure "the unheld store was unexpectedly contended"
                Left failure -> assertFailure (show failure)
            assertSessionRecordUnchanged store key
    , testCase "a later entry cannot revive escaped protected IO actions" $
        withSessionExtentStore $ \store key version -> do
            captured <- withProtectedEntry store (\session -> pure (Right (protectedSessionActions session key version)))
            actions <- either (assertFailure . show) pure captured
            later <- withProtectedEntry store $ \_ -> do
                assertSessionActionsRefused "no longer live" actions
                pure (Right ())
            later @?= Right ()
            assertSessionRecordUnchanged store key
    , testCase "a failed entry revokes captured protected IO actions before unlocking" $
        withSessionExtentStore $ \store key version -> do
            retained <- newIORef Nothing
            outcome <- withProtectedEntry store $ \session -> do
                writeIORef retained (Just (protectedSessionActions session key version))
                ioError (userError "session-body-failed")
            case outcome of
                Left (ProtectedIOFailure _ reason) ->
                    assertBool ("body failure was rewritten: " <> show reason) ("session-body-failed" `Text.isInfixOf` reason)
                Left other -> assertFailure ("expected the entry's IO failure, got " <> show other)
                Right () -> assertFailure "the failing entry returned successfully"
            assertRetainedSessionRefused retained
            assertSessionRecordUnchanged store key
    , testCase "an interrupted entry revokes captured protected IO actions before unlocking" $
        withSessionExtentStore $ \store key version -> do
            retained <- newIORef Nothing
            outcome <- timeout 100000 $
                withProtectedEntry store $ \session -> do
                    writeIORef retained (Just (protectedSessionActions session key version))
                    threadDelay 10000000
                    pure (Right ())
            outcome @?= Nothing
            assertRetainedSessionRefused retained
            assertSessionRecordUnchanged store key
    , testCase "a live protected session refuses record operations from a foreign thread" $
        withSessionExtentStore $ \store key version -> do
            held <- withProtectedEntry store $ \session -> do
                finished <- newEmptyMVar
                _ <- forkIO $ do
                    observed <- mapM (\(label, action) -> (,) label <$> action) (protectedSessionActions session key version)
                    putMVar finished observed
                peer <- timeout 2000000 (takeMVar finished)
                case peer of
                    Nothing -> assertFailure "the peer's record operations blocked inside the live entry"
                    Just outcomes -> forM_ outcomes (uncurry (assertSessionRefusal "another thread"))
                original <- readProtectedRecord session key
                fmap (fmap protectedRecordBytes) original @?= Right (Just "original")
                pure (Right ())
            held @?= Right ()
            assertSessionRecordUnchanged store key
    ]

type CapturedProtectedActions = [(String, IO (Either ProtectedError ()))]

withSessionExtentStore :: (ProtectedStore -> RecordKey -> RecordVersion -> IO ()) -> IO ()
withSessionExtentStore use = withStore $ \store -> do
    key <- expectKey "session-extent"
    written <- withProtectedEntry store $ \session ->
        compareAndSwapProtectedRecord session key ExpectAbsent "original"
    version <- either (assertFailure . show) pure written
    use store key version

protectedSessionActions :: ProtectedSession session -> RecordKey -> RecordVersion -> CapturedProtectedActions
protectedSessionActions session key version =
    [ ("read", discardProtectedValue (readProtectedRecord session key))
    , ("list", discardProtectedValue (listProtectedRecords session))
    , ("write", discardProtectedValue (compareAndSwapProtectedRecord session key (ExpectVersion version) "escaped write"))
    , ("delete", compareAndDeleteProtectedRecord session key (ExpectVersion version))
    , ("writable probe", verifyProtectedStoreWritable session)
    ]

discardProtectedValue :: IO (Either ProtectedError value) -> IO (Either ProtectedError ())
discardProtectedValue = fmap (fmap (const ()))

assertSessionActionsRefused :: Text -> CapturedProtectedActions -> IO ()
assertSessionActionsRefused reason actions =
    forM_ actions $ \(label, action) -> action >>= assertSessionRefusal reason label

assertSessionRefusal :: Text -> String -> Either ProtectedError () -> IO ()
assertSessionRefusal expected label observed = case observed of
    Left (ProtectedInvalid reason) ->
        assertBool (label <> " returned a different session refusal: " <> show reason) (expected `Text.isInfixOf` reason)
    other -> assertFailure (label <> " did not refuse the session: " <> show other)

assertRetainedSessionRefused :: IORef (Maybe CapturedProtectedActions) -> IO ()
assertRetainedSessionRefused retained = do
    actions <- readIORef retained
    case actions of
        Nothing -> assertFailure "the entry did not capture its ordinary IO actions"
        Just captured -> assertSessionActionsRefused "no longer live" captured

assertSessionRecordUnchanged :: ProtectedStore -> RecordKey -> IO ()
assertSessionRecordUnchanged store key = do
    observed <- withProtectedEntry store (\session -> readProtectedRecord session key)
    fmap (fmap protectedRecordBytes) observed @?= Right (Just "original")

protectedUnsupportedCases :: [TestTree]
protectedUnsupportedCases =
    [ testCase "unsupported locking is a protected unsupported clause" $ do
        let fault = classifyProtectedException "take the lock" (toException FileLockingNotSupported)
        fault @?= ProtectedUnsupported "take the lock" "FileLockingNotSupported"
        protectedErrorMessage fault @?= "cannot take the lock: FileLockingNotSupported"
    , testCase "unsupported IO operations and permissions are protected unsupported clauses" $
        forM_ [UnsupportedOperation, permissionErrorType] $ \kind -> do
            let failure = mkIOError kind "store operation" Nothing Nothing
            case classifyProtectedException "write the origin" (toException failure) of
                ProtectedUnsupported operation reason -> do
                    operation @?= "write the origin"
                    assertBool "the OS diagnostic is retained" (not (Text.null reason))
                other -> assertFailure ("expected an unsupported store clause, got " <> show other)
    , testCase "missing-path IO errors remain protected probe failures" $ do
        let failure = mkIOError doesNotExistErrorType "missing path" Nothing Nothing
        classifyProtectedException "read the origin" (toException failure)
            @?= ProtectedIOFailure "read the origin" (Text.pack (displayException failure))
    , testCase "unsupported locking entry failures release the actual store entry" $
        withStore $ \store -> do
            before <- protectedStoreImage store
            result <- withProtectedEntry store (\_ -> throwIO FileLockingNotSupported :: IO (Either ProtectedError ()))
            result @?= Left (ProtectedUnsupported "enter the protected store" "FileLockingNotSupported")
            reacquired <- timeout 2000000 (tryProtectedEntry store (\_ -> pure (Right ())))
            reacquired @?= Just (Right (Just ()))
            protectedStoreImage store >>= (@?= before)
    , testCase "unrelated exceptions escape with the actual store entry released" $
        withStore $ \store -> do
            before <- protectedStoreImage store
            result <- try (withProtectedEntry store (\_ -> throwIO (AssertionFailed "unrelated-store-exception")))
                :: IO (Either AssertionFailed (Either ProtectedError ()))
            case result of
                Left failure -> displayException failure @?= "unrelated-store-exception"
                Right _ -> assertFailure "an unrelated exception was flattened into the store error sum"
            reacquired <- timeout 2000000 (tryProtectedEntry store (\_ -> pure (Right ())))
            reacquired @?= Just (Right (Just ()))
            protectedStoreImage store >>= (@?= before)
    , testCase "an unwritable protected store parent is unsupported" $
#ifdef mingw32_HOST_OS
        putStrLn "SKIP mode-0555 protected-store denial: POSIX permission fixture is unavailable on Windows"
#else
        do
            uid <- getEffectiveUserID
            if uid == 0
                then putStrLn "SKIP mode-0555 protected-store denial: root bypasses mode-based access checks"
                else withSystemTempDirectory "hostbootstrap-store-denial" $ \root -> do
                    let parent = root </> "restricted"
                        target = parent </> "store"
                    createDirectoryIfMissing True parent
                    bracket_ (setFileMode parent 0o555) (setFileMode parent 0o700) $ do
                        result <- openProtectedStore target
                        case result of
                            Left (ProtectedUnsupported operation reason) -> do
                                operation @?= "open the protected store"
                                assertBool "the permission diagnostic is retained" (not (Text.null reason))
                            Left failure -> assertFailure ("expected an unsupported origin-store clause, got " <> show failure)
                            Right _ -> assertFailure "an unwritable parent admitted a new store"
                        doesDirectoryExist target >>= (@?= False)
                        listDirectory parent >>= (@?= [])
#endif
    ]
