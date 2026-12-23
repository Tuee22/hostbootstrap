{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeApplications #-}
{-# LANGUAGE TypeFamilies #-}

module CLISpec (harnessCoreFailedUpCase, productionUpMigrationCase, productionUpSameRevisionCase, productionUpMigrationRestartCase, productionMigrationReversePreparationCases, productionMigrationReverseCommandCases, runProductionMigrationProbe, readOnlyRecordsSupported, runIdentityMismatchProbe, runSchemaFixture, tests) where

import ActivationSpec (withBrokerFor)
import ConditionalCase (conditionalCase)
import Control.Exception (ErrorCall (ErrorCall), IOException, bracket, finally, throwIO, try)
import Control.Monad (forM_, when)
import qualified Crypto.Hash as Hash
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Builder as Builder
import qualified Data.ByteString.Char8 as ByteStringChar8
import qualified Data.ByteString.Lazy as LazyByteString
import Data.IORef (IORef, modifyIORef', newIORef, readIORef, writeIORef)
import Data.List (isInfixOf, isPrefixOf, sort)
import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.Text as T
import qualified Data.Text.Encoding as TextEncoding
import qualified Data.Text.IO as TIO
import Data.Word (Word64)
import qualified Dhall
import Expect (expectRight)
import qualified Fixture
import GHC.IO.Handle (hDuplicate, hDuplicateTo)
import HostBootstrap.Activation (ActivationManifestInput (..), activationManifest, activationSecretDigestFromBytes, activationVerificationKeyBytes)
import HostBootstrap.Authority (
    AuthorityError (AuthorityInvalidIdentity),
    InstalledProjectIdentity,
    authorityErrorMessage,
    installedProjectName,
    normalizeExecutableIdentity,
    withInstalledProjectIdentity,
 )
import qualified HostBootstrap.Authority as Authority
import HostBootstrap.CLI (
    ProjectSpec,
    ProjectSpecBuilder,
    ProjectSpecError (..),
    addArtifacts,
    addAssemblyInputs,
    addForwardChildPlan,
    addServices,
    addSteps,
    finalizeProjectSpec,
    projectActionExtension,
    projectArtifactNames,
    projectServiceVariantNames,
    projectSpec,
    projectStepPlan,
 )
import qualified HostBootstrap.CLI as CLI
import HostBootstrap.Cluster.Lifecycle (durableDataPath)
import HostBootstrap.Command (coreCommandNames)
import HostBootstrap.Command.Selection (
    RunPlan,
    RunRefusal (..),
    RunVerdict (..),
    admitRun,
    mkRunRequest,
    planVariants,
    renderRunPlan,
    renderRunRefusal,
    renderRunVerdict,
    runVerdict,
    verdictFails,
 )
import HostBootstrap.Config.Class (AssemblyRequest (..), ConfigAssembly, ExistingOutputPolicy (OverwriteExistingOutput), FullSelection, FullSelectionError (..), GateId, ProjectCfg (cfgContext, withHarnessProjectCodec, withProductionProjectCodec), configInput, failConfigAssembly, mkFullSelection, mkGateId, projectCodecSpecDigest, pureConfigAssembly)
import HostBootstrap.Config.Fields (inspectLocalContext, localCurrentFrame, renderValidatedServiceRequest)
import qualified HostBootstrap.Config.Schema as Schema
import qualified HostBootstrap.Config.Vocab as V
import HostBootstrap.Context (ContextKind (HostOrchestrator))
import qualified HostBootstrap.Context as Context
import HostBootstrap.Dhall.Gen (ConfigArtifact, artifactName, artifactOf, autoCodecWitness, coreArtifacts, requireCodecWitness)
import HostBootstrap.DocValidator (findRepoRoot)
import qualified HostBootstrap.Handoff.Rooted as RootedWire
import HostBootstrap.Harness (
    AssertionPhase (AfterRestart, BeforeRestart),
    AssertionVerdict (AssertionFail, AssertionPass),
    Case (Case),
    CaseId,
    CaseLifecycle (AssertAcrossRestart, AssertOnce),
    CaseResult (Fail, Pass),
    IdentifierError (InvalidCaseId, ReservedCaseId),
    Report (Report),
    SafetyRefusal (SafetyRefusal),
    TestMatrix,
    TestMatrixError (EmptyCaseRegistry),
    TestSuite (TestSuite),
    VariantId,
    allCasesSelector,
    caseIdText,
    mkCaseId,
    mkTestMatrix,
    mkVariantId,
    parseCaseSelector,
    selectedVariantCaseIds,
    selectedVariantDraft,
    variantDraft,
    variantDraftId,
    variantIdText,
 )
import HostBootstrap.Lifecycle.Execution (stepExecutionFrame, stepExecutionPlanDigest)
import HostBootstrap.Lifecycle.Mode (
    ProductionRoot,
    boundRunLeasePlanDigest,
    inspectPlanSnapshot,
    modeErrorMessage,
    planSnapshotPlanDigest,
    planSnapshotViewPlanDigest,
    planSnapshotViewRevision,
    planSnapshotViewSpecDigest,
    productionActiveMode,
    productionRootAuthority,
    productionRootModeLease,
    productionRootUnboundLease,
    settleEmptyProductionMigrationReverseKernel,
    withAcquisitionJournal,
    withExecuteLifecycleCursor,
    withLifecycleCursor,
    withPreparedProductionMigrationReverse,
    withProductionLifecycleProfile,
    withProductionRoot,
 )
import HostBootstrap.Lift.Context (ConfigDelivery (..), ContainerLift (..), ContainerPlacement (..), IncusVM (IncusVM), LimaVM (LimaVM), Wsl2VM (Wsl2VM), emptyVMStack, inContainer, inLimaVM, inVM, inWsl2VM, vmContext)
import HostBootstrap.ProjectPlan (
    PlanError (InvalidProjectPlan),
    ProjectPlan,
    renderSnapshot,
    stablePlanSnapshotBytes,
    stablePlanSnapshotConfigDigest,
    stablePlanSnapshotDigest,
    stablePlanSnapshotRoot,
    stablePlanSnapshotSpecDigest,
 )
import HostBootstrap.ProjectPlan.Construct (
    FinalizedProjectSpec,
    finalizedProjectCodec,
    projectPlanDrafts,
    withFinalizedProjectSpec,
    withProjectPlan,
 )
import HostBootstrap.ProjectPlan.Frame (withCurrentFrame)
import HostBootstrap.ProjectPlan.Snapshot (withPersistedPlanSnapshot)
import HostBootstrap.ProjectRoot (
    CanonicalProjectRoot,
    canonicalProjectRootPath,
    withCanonicalProjectRoot,
 )
import HostBootstrap.Protected (
    Expectation (ExpectAbsent, ExpectVersion),
    ProtectedRecord (protectedRecordBytes, protectedRecordVersion),
    ProtectedSession,
    ProtectedStore,
    RecordKey,
    compareAndDeleteProtectedRecord,
    compareAndSwapProtectedRecord,
    listProtectedRecords,
    mkRecordKey,
    mkRecordName,
    openProtectedStore,
    protectedErrorMessage,
    protectedStoreRoot,
    readProtectedRecord,
    recordKeyText,
    recordNameIdentity,
    recordTupleSeparator,
    recordVersionWord,
    tryProtectedEntry,
    withProtectedEntry,
    withRunLiveness,
 )
import HostBootstrap.Reconcile (resourceRecordKey)
import HostBootstrap.RoleLifecycle (
    DeclaredEffects (NoEffects, WithEffect),
    EffectName (NetworkListenName),
    RoleAcquireOutcome (Acquired),
    RolePrereqOutcome (PrereqSatisfied),
    RoleProbeOutcome (ProbeReadyNow),
    RoleReleaseOutcome (Released),
    mkRoleResourceRequest,
    rolePlanDraft,
    rolePlanDraftDigest,
 )
import HostBootstrap.Service (
    ServiceRegistry,
    ServiceRegistryError (..),
    ServiceResourceBackend (..),
    emptyServiceRegistry,
    installServiceActivationRevision,
    serviceActivationRevisionPath,
    serviceId,
    serviceProgramDefinition,
    serviceRegistry,
    serviceRoleSchemaFamilies,
    withFinalizedServiceRegistry,
    withSelectedServiceProgram,
 )
import HostBootstrap.Service.Program (
    ServiceBackend (..),
    ServicePayloads (..),
    lookupAcquiredResource,
    serve,
    withReadyServiceHandles,
 )
import HostBootstrap.Step (DelayedEffectGuarantee (NoDelayedEffect), ProjectStepId, RecoveryObservation (RecoveryEffectPresent), ReversePolicy (PreserveOnReverse, ProjectManagedReverse), Step, StepAction, StepFrame (..), StepObservation (..), StepPlanError (DuplicateStepIdentities, EmptyStepPlan), TeardownAction (DeleteFrame, ReleaseResource, StopFrame), TeardownOutcome (TeardownFailed, TeardownForeignRetained, TeardownRefused, TeardownReleased), declaresChartWorkloadResource, deployChartStep, deployKindStep, deployVMStep, descendsVia, mkRecoveryObserver, observesRecoveryWith, projectStep, projectStepId, reversedBy, stepLabel, stepPlanSteps)
import PrivateFile (writePrivateFile)
import SourceGuard (repoRelativePath)
import qualified SourceGuard
import System.Directory (Permissions (writable), canonicalizePath, createDirectoryIfMissing, doesDirectoryExist, doesFileExist, doesPathExist, findExecutable, getCurrentDirectory, getFileSize, getPermissions, listDirectory, removeFile, removePathForcibly, setPermissions, withCurrentDirectory)
import System.Environment (getEnvironment, getExecutablePath, lookupEnv, setEnv, unsetEnv, withArgs)
import qualified System.Environment.Blank as BlankEnvironment
import System.Exit (ExitCode (ExitFailure, ExitSuccess), die, exitWith)
import System.FilePath (takeDirectory, (</>))
import System.IO (SeekMode (AbsoluteSeek), hClose, hFlush, hGetLine, hSeek, openBinaryTempFile, readFile', stderr, stdout)
import System.IO.Error (isPermissionError)
import System.IO.Temp (withSystemTempDirectory, withSystemTempFile)
import System.IO.Unsafe (unsafePerformIO)
import System.Info (os)
import System.Process (CreateProcess (env, std_in, std_out), StdStream (CreatePipe), createProcess, proc, readCreateProcessWithExitCode, readProcessWithExitCode, waitForProcess)
import qualified System.Process as Process
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))
import qualified TestLifecyclePlan

{- | The fixture-backed project spec the CLI tests drive (generic over the
core-internal 'Fixture.ProjectConfig' + 'Fixture.TestConfig'). The init builders
are the fixture's, so @project init@ / @test init@ / @test run@ exercise the
real generic command machinery against a concrete config.
-}
builderWith ::
    TestSuite ->
    IO () ->
    [ConfigArtifact] ->
    ProjectSpecBuilder Fixture.ProjectConfig Fixture.TestConfig
builderWith = builderWithHarnessContext "/workspace/demo" "cli"

{- | A CLI fixture whose restricted Harness assembler retains the exact
canonical root selected by the surrounding runtime test.
-}
builderWithHarnessContext ::
    FilePath ->
    T.Text ->
    TestSuite ->
    IO () ->
    [ConfigArtifact] ->
    ProjectSpecBuilder Fixture.ProjectConfig Fixture.TestConfig
builderWithHarnessContext root projectName suite check arts =
    addForwardChildPlan Fixture.refusingForwardChildPlan $
        builderWithoutForwardChildPlan root projectName suite check arts

builderWithoutForwardChildPlan ::
    FilePath ->
    T.Text ->
    TestSuite ->
    IO () ->
    [ConfigArtifact] ->
    ProjectSpecBuilder Fixture.ProjectConfig Fixture.TestConfig
builderWithoutForwardChildPlan root projectName suite check arts =
    projectSpec
        suite
        Fixture.fixtureCommonQuality
        (projectActionExtension check)
        arts
        Fixture.testConfigCodec
        fixtureTestInit
        (fixtureAssembleAt root projectName)

{- | A CLI fixture whose forward-child projector really projects one VM
descent, so the recursive catalog admits a descent entry instead of refusing at
the first declared edge.
-}
builderWithProjectingChild ::
    IORef Int ->
    FilePath ->
    [Step] ->
    TestSuite ->
    IO () ->
    [ConfigArtifact] ->
    ProjectSpecBuilder Fixture.ProjectConfig Fixture.TestConfig
builderWithProjectingChild calls descriptor steps suite check arts =
    addForwardChildPlan
        ( \cfg parent child route -> unsafePerformIO $ do
            modifyIORef' calls (+ 1)
            pure (Fixture.projectingForwardChildPlan descriptor steps cfg parent child route)
        )
        $ builderWithoutForwardChildPlan "/workspace/demo" "cli" suite check arts

specWith ::
    TestSuite ->
    IO () ->
    [ConfigArtifact] ->
    ProjectSpec Fixture.ProjectConfig Fixture.TestConfig
specWith suite check arts =
    finalized (addSteps sampleChain (builderWith suite check arts))

specWithHarnessContext ::
    FilePath ->
    T.Text ->
    TestSuite ->
    IO () ->
    [ConfigArtifact] ->
    ProjectSpec Fixture.ProjectConfig Fixture.TestConfig
specWithHarnessContext root projectName suite check arts =
    finalized
        (addSteps sampleChain (builderWithHarnessContext root projectName suite check arts))

finalized ::
    ProjectSpecBuilder Fixture.ProjectConfig Fixture.TestConfig ->
    ProjectSpec Fixture.ProjectConfig Fixture.TestConfig
finalized = either (error . show) id . finalizeProjectSpec

fixtureTestInit :: a -> Fixture.TestConfig
fixtureTestInit _ = Fixture.defaultTestConfig (Fixture.Resources 4 "8GiB" "20GiB")

fixtureAssembleAt ::
    FilePath ->
    T.Text ->
    forall projectId scope.
    AssemblyRequest projectId Fixture.TestConfig T.Text scope ->
    ConfigAssembly scope (Fixture.ProjectConfig scope)
fixtureAssembleAt root projectName request =
    case request of
        ProductionAssembly args ->
            Fixture.projectInit "cli" args
        HarnessAssembly _ _ _ _ ->
            pureConfigAssembly
                (Fixture.defaultProjectConfig projectName (T.pack root) HostOrchestrator)

runHostBootstrapCLI ::
    ProjectSpec Fixture.ProjectConfig Fixture.TestConfig ->
    IO ()
runHostBootstrapCLI spec = do
    projectName <- executableProjectName
    CLI.runHostBootstrapCLI (T.unpack projectName) spec

executableProjectName :: IO T.Text
executableProjectName = normalizeExecutableIdentity <$> getExecutablePath

tests :: TestTree
tests =
    testGroup
        "CLISpec"
        [ recoveryObservationInterpreterCase
        , testCase "project specs reject an empty test suite before dispatch" $
            case finalizeProjectSpec
                (addSteps sampleChain (builderWith emptySuiteFixture (pure ()) [])) of
                Left EmptyProjectTestSuite -> pure ()
                other -> assertFailure ("expected EmptyProjectTestSuite, got " ++ either show (const "Right ProjectSpec") other)
        , testCase "project specs reject duplicate test case ids exactly" $ do
            let duplicateId = fixtureCaseId "duplicate"
                suite =
                    TestSuite
                        (pure (Right ()))
                        (\_ _ -> pure ())
                        [Case duplicateId AssertOnce, Case duplicateId AssertOnce]
                        (\_ _ -> pure AssertionPass)
                        (pure ())
            (() <$ finalizeProjectSpec (addSteps sampleChain (builderWith suite (pure ()) [])))
                @?= Left (DuplicateProjectCaseIds ["duplicate"])
        , testCase "project artifacts cannot shadow a genuine core artifact" $
            case coreArtifacts of
                coreArtifact : _ -> do
                    let builder =
                            addArtifacts [coreArtifact] $
                                addSteps sampleChain $
                                    builderWith passingSuite (pure ()) []
                    (() <$ finalizeProjectSpec builder)
                        @?= Left (CoreArtifactShadowing [T.unpack (artifactName coreArtifact)])
                [] -> assertFailure "the core artifact registry must supply the shadowing subject"
        , testCase "project specs reject duplicate project artifact names exactly" $ do
            let budgetCodec = requireCodecWitness "CLISpec.DuplicateBudget" (autoCodecWitness @V.Budget)
                firstArtifact = artifactOf "duplicate-project-artifact" budgetCodec (V.Budget 1 2 3)
                secondArtifact = artifactOf "duplicate-project-artifact" budgetCodec (V.Budget 2 3 4)
                builder =
                    addArtifacts [secondArtifact] $
                        addArtifacts [firstArtifact] $
                            addSteps sampleChain $
                                builderWith passingSuite (pure ()) []
            (() <$ finalizeProjectSpec builder)
                @?= Left (DuplicateProjectArtifacts ["duplicate-project-artifact"])
        , testCase "real project specs reject a missing forward-child projector" $
            case finalizeProjectSpec
                ( addSteps sampleChain $
                    builderWithoutForwardChildPlan
                        "/workspace/demo"
                        "cli"
                        passingSuite
                        (pure ())
                        []
                ) of
                Left MissingForwardChildPlan -> pure ()
                other -> assertFailure ("expected MissingForwardChildPlan, got " ++ either show (const "Right ProjectSpec") other)
        , testCase "one forward-child projector completes real project finalization" $
            case finalizeProjectSpec
                (addSteps sampleChain (builderWith passingSuite (pure ()) [])) of
                Right _ -> pure ()
                Left failure -> assertFailure ("expected one projector to finalize, got " ++ show failure)
        , testCase "duplicate forward-child projectors refuse instead of replacing" $
            case finalizeProjectSpec
                ( addSteps sampleChain $
                    addForwardChildPlan
                        Fixture.refusingForwardChildPlan
                        (builderWith passingSuite (pure ()) [])
                ) of
                Left DuplicateForwardChildPlan -> pure ()
                other -> assertFailure ("expected DuplicateForwardChildPlan, got " ++ either show (const "Right ProjectSpec") other)
        , testCase "runtime executable identity must match the declared project" $ do
            actualProject <- executableProjectName
            executable <- getExecutablePath
            (exitCode, _output, diagnostic) <-
                readProcessWithExitCode executable ["--hostbootstrap-cli-identity-mismatch-probe"] ""
            exitCode @?= ExitFailure 1
            let rendered = T.pack diagnostic
                declared = actualProject <> "-declared-mismatch"
            assertBool
                "the CLI reports the executable identity mismatch"
                ("does not match the invoked executable" `T.isInfixOf` rendered)
            assertBool
                "the refusal names the declared project"
                (("declared project name " <> declared) `T.isInfixOf` rendered)
            assertBool
                "the refusal names the actual invoked executable"
                (("invoked executable " <> actualProject) `T.isInfixOf` rendered)
        , testCase "runtime executable identity accepts the actual declared project" $ do
            actualProject <- executableProjectName
            result <-
                try
                    ( withArgs ["context", "path"] $
                        CLI.runHostBootstrapCLI
                            (T.unpack actualProject)
                            (specWith passingSuite (pure ()) [])
                    ) ::
                    IO (Either ExitCode ())
            result @?= Right ()
        , testCase "core command surface has five user-facing verbs and no ensure command" $ do
            let expected = ["context", "project", "test", "service", "check-code"]
                listed output =
                    concatMap (map T.unpack . take 1 . T.words)
                        . filter (\line -> "  " `T.isPrefixOf` line && not (" " `T.isPrefixOf` T.drop 2 line))
                        . takeWhile (not . T.null . T.strip)
                        . drop 1
                        . dropWhile (not . ("Available commands:" `T.isInfixOf`))
                        $ T.lines output
            consumer <- schemaFixtureOutput "top-level-help"
            bare <- schemaFixtureOutput "bare-top-level-help"
            listed consumer @?= expected
            listed bare @?= expected
            coreCommandNames @?= expected
        , testCase "project specs reject duplicate service variants across additive fragments" $ do
            let web = fixtureServiceRegistry Nothing [("web", pure ())]
                builder =
                    addServices web $
                        addServices web $
                            addSteps sampleChain $
                                builderWith passingSuite (pure ()) []
            case finalizeProjectSpec builder of
                Left (InvalidServiceRegistry (DuplicateServiceIds _)) -> pure ()
                other -> assertFailure ("expected duplicate service rejection, got " ++ either show (const "Right ProjectSpec") other)
        , testCase "service registries compose additively across layers" $ do
            let layered =
                    finalized $
                        addServices
                            (fixtureServiceRegistry Nothing [("accelerator", pure ())])
                            ( addServices
                                (fixtureServiceRegistry Nothing [("web", pure ())])
                                ( addSteps sampleChain $
                                    builderWith passingSuite (pure ()) []
                                )
                            )
            projectServiceVariantNames layered @?= ["web", "accelerator"]
        , testCase "an empty registry has one structured schema family, its own scope's" $ do
            let schemas =
                    withProductionProjectCodec @Fixture.ProjectConfig @Fixture.FixtureProject $ \baseCodec ->
                        withFinalizedServiceRegistry
                            baseCodec
                            emptyServiceRegistry
                            (\_ registry -> serviceRoleSchemaFamilies registry)
            schemas @?= "service schema family Production:\n  services = []\n  schemas = []\n"
        , -- There is no lifecycle slot left beside the plan: a spec with no steps
          -- is the only remaining structural gap, and the reverse effect lives on
          -- the step that acquires the resource.
          testCase "a spec with no step contribution cannot be finalized" $
            case finalizeProjectSpec (builderWith passingSuite (pure ()) []) of
                Left MissingStepPlan -> pure ()
                other -> assertFailure ("expected MissingStepPlan, got " ++ either show (const "Right ProjectSpec") other)
        , testCase "a config-dependent fragment that yields no step refuses concrete projection" $ do
            let fragment :: FixtureFragment
                fragment root cfg
                    | Fixture.cpu (Fixture.resources cfg) == 4 = []
                    | otherwise = sampleChain root cfg
            spec <- expectRight (finalizeProjectSpec (addSteps fragment (builderWith passingSuite (pure ()) [])))
            withProductionProjectCodec @Fixture.ProjectConfig @Fixture.FixtureProject $ \baseCodec ->
                withFinalizedProjectSpec
                    baseCodec
                    emptyServiceRegistry
                    (projectStepPlan spec)
                    Fixture.refusingForwardChildPlan
                    ( \finalizedSpec ->
                        withSystemTempDirectory "hostbootstrap-cli-empty-fragment" $ \directory -> do
                            let value = Fixture.defaultProjectConfig "cli-empty-fragment" (T.pack directory) HostOrchestrator
                            Fixture.cpu (Fixture.resources value) @?= 4
                            rooted <-
                                withCanonicalProjectRoot (directory </> "fixture.dhall") directory $ \root -> do
                                    validated <-
                                        Schema.withValidatedConfig
                                            (finalizedProjectCodec finalizedSpec)
                                            value
                                            ( \_wire config ->
                                                (() <$ projectPlanDrafts finalizedSpec root config)
                                                    @?= Left (InvalidProjectPlan EmptyStepPlan)
                                            )
                                    either assertFailure pure validated
                                    nonempty <-
                                        expectRight $
                                            projectStepPlan spec root value{Fixture.resources = Fixture.Resources 5 "8GiB" "20GiB"}
                                    map stepLabel (NonEmpty.toList (stepPlanSteps nonempty)) @?= ["launch the VM"]
                            either (assertFailure . show) pure rooted
                    )
        , testCase "independent step fragments append in exact declaration order" $ do
            let first :: FixtureFragment
                first _ _ =
                    [projectStep (fixtureProjectStepId "first-fragment") ProjectManagedReverse "first" (StepFrame "host-orchestrator-0" "host") (const (pure StepChanged))]
                second :: FixtureFragment
                second _ _ =
                    [projectStep (fixtureProjectStepId "second-fragment") ProjectManagedReverse "second" (StepFrame "host-orchestrator-0" "host") (const (pure StepChanged))]
                spec =
                    finalized $
                        addSteps second $
                            addSteps first $
                                builderWith passingSuite (pure ()) []
                cfg = Fixture.defaultProjectConfig "cli-fragments" "." HostOrchestrator
            plan <-
                Fixture.withFixtureProjectRoot $ \root ->
                    either (assertFailure . show) pure (projectStepPlan spec root cfg)
            map stepLabel (NonEmpty.toList (stepPlanSteps plan)) @?= ["first", "second"]
        , testCase "the finalized step planner accepts the exact Harness config scope" $ do
            let spec = finalized (addSteps sampleChain (builderWith passingSuite (pure ()) []))
                harnessCfg :: Fixture.ProjectConfig (V.Harness Fixture.FixtureProject HarnessPlanRun)
                harnessCfg = Fixture.defaultProjectConfig "cli-harness-plan" "." HostOrchestrator
            plan <- withSystemTempDirectory "hostbootstrap-cli-harness-plan" $ \directory -> do
                rooted <-
                    withCanonicalProjectRoot
                        (directory </> "fixture.dhall")
                        "."
                        ( \root ->
                            either
                                (assertFailure . show)
                                pure
                                (projectStepPlan spec root harnessCfg)
                        )
                either (assertFailure . show) pure rooted
            map stepLabel (NonEmpty.toList (stepPlanSteps plan)) @?= ["launch the VM"]
        , testCase "artifact fragments compose associatively without erasure" $ do
            let budgetCodec = requireCodecWitness "CLISpec.Budget" (autoCodecWitness @V.Budget)
                firstArtifact = artifactOf "fragmentA" budgetCodec (V.Budget 1 2 3)
                secondArtifact = artifactOf "fragmentB" budgetCodec (V.Budget 2 3 4)
                finish builder =
                    finalized $
                        addSteps sampleChain $
                            builder
                separately =
                    finish $
                        addArtifacts [secondArtifact] $
                            addArtifacts [firstArtifact] $
                                builderWith passingSuite (pure ()) []
                together =
                    finish $
                        addArtifacts [firstArtifact, secondArtifact] $
                            builderWith passingSuite (pure ()) []
            projectArtifactNames separately @?= ["fragmentA", "fragmentB"]
            projectArtifactNames separately @?= projectArtifactNames together
        , testCase "duplicate assembly inputs return a structured construction error" $ do
            let input = configInput "settings.dhall"
                builder =
                    addAssemblyInputs [input] $
                        addAssemblyInputs [input] $
                            addSteps sampleChain $
                                builderWith passingSuite (pure ()) []
            case finalizeProjectSpec builder of
                Left (DuplicateAssemblyInputs ["settings.dhall"]) -> pure ()
                other -> assertFailure ("expected duplicate assembly-input rejection, got " ++ either show (const "validated") other)
        , testCase "duplicate identities across additive fragments fail before interpretation" $ do
            let duplicate :: FixtureFragment
                duplicate _ _ =
                    [projectStep (fixtureProjectStepId "shared") ProjectManagedReverse "duplicate" (StepFrame "host-orchestrator-0" "host") (const (pure StepChanged))]
                spec =
                    finalized $
                        addSteps duplicate $
                            addSteps duplicate $
                                addArtifacts [] (builderWith passingSuite (pure ()) [])
                cfg = Fixture.defaultProjectConfig "cli-duplicates" "." HostOrchestrator
            outcome <- Fixture.withFixtureProjectRoot (\root -> pure (projectStepPlan spec root cfg))
            case outcome of
                Left (DuplicateStepIdentities _) -> pure ()
                other -> assertFailure ("expected duplicate step rejection, got " ++ either show (const "validated") other)
        , testGroup
            "check-code-route"
            [ testCase "check-code runs the project extension after the common check passes" $ do
                ran <- newIORef (0 :: Int)
                (result, diagnostic) <-
                    Fixture.withCheckCodeProject HostOrchestrator ["src"] $ \_ ->
                        checkCodeOutcome (specWith passingSuite (modifyIORef' ran (+ 1)) [])
                result @?= Right ()
                diagnostic @?= ""
                readIORef ran >>= (@?= 1)
            , testCase "a failing common rule fails check-code although the extension passes" $ do
                ran <- newIORef False
                (result, diagnostic) <-
                    withDecoyWorkingDirectory $
                        Fixture.withCheckCodeProject HostOrchestrator [] $ \_ ->
                            checkCodeOutcome (specWith passingSuite (writeIORef ran True) [])
                result @?= Left (ExitFailure 2)
                T.unpack diagnostic @?= "check-code: the common quality check found no directory for the required source root \"src\"\n"
                readIORef ran >>= (@?= False)
            , testCase "valid common checks reach a failing extension" $ do
                ran <- newIORef False
                (result, diagnostic) <-
                    Fixture.withCheckCodeProject HostOrchestrator ["src"] $ \_ ->
                        checkCodeOutcome (specWith passingSuite (writeIORef ran True >> exitWith (ExitFailure 9)) [])
                result @?= Left (ExitFailure 3)
                T.unpack diagnostic @?= "check-code: the project extension exited with status 9\n"
                readIORef ran >>= (@?= True)
                -- An extension that ends through die is classified as exiting with status 1, so it is the extension status 3.
                (dying, dyingDiagnostic) <-
                    Fixture.withCheckCodeProject HostOrchestrator ["src"] $ \_ ->
                        checkCodeOutcome (specWith passingSuite (die "seeded check failure") [])
                dying @?= Left (ExitFailure 3)
                T.unpack dyingDiagnostic @?= "seeded check failure\ncheck-code: the project extension exited with status 1\n"
            , testCase "a violated common result is final and the extension never runs" $ do
                ran <- newIORef False
                (result, diagnostic) <-
                    withDecoyWorkingDirectory $
                        Fixture.withCheckCodeProject HostOrchestrator [] $ \_ ->
                            checkCodeOutcome (specWith passingSuite (writeIORef ran True >> exitWith (ExitFailure 9)) [])
                result @?= Left (ExitFailure 2)
                readIORef ran >>= (@?= False)
                assertBool
                    ("the extension status must not be reported after a common violation, saw " ++ T.unpack diagnostic)
                    (not ("exited with status" `T.isInfixOf` diagnostic))
            , testCase "the bare binary keeps its no-project scope" $
                withSystemTempDirectory "hostbootstrap-bare-check-code" $ \directory ->
                    withCurrentDirectory directory $
                        withPreservedInitSiblings $ \projectName _ -> do
                            (initialized, _) <-
                                captureCLIExitStderr $
                                    withArgs ["project", "init", "--force"] $
                                        CLI.runBareHostBootstrapCLI (T.unpack projectName)
                            initialized @?= Right ()
                            (result, output) <-
                                captureCLIExitStdout $
                                    withArgs ["check-code"] $
                                        CLI.runBareHostBootstrapCLI (T.unpack projectName)
                            result @?= Right ()
                            -- In-process stdout can also carry the test runner's progress line, before or after the message, so the capture holds the message once and no other check-code line.
                            let message = "check-code: bare core binary has no project checks\n"
                            T.count message output @?= 1
                            T.count "check-code:" output @?= 1
            , testCase "check-code dispatches only through the route interpreter" $ do
                cwd <- getCurrentDirectory
                repoRoot <- findRepoRoot cwd >>= maybe (assertFailure ("could not locate repo root from " ++ cwd)) pure
                let packageRoot = repoRoot </> "core" </> "hostbootstrap-core"
                description <- SourceGuard.readPackageDescription
                commandPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Command"
                codeCheckPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.CLI.CodeCheck"
                command <- TIO.readFile commandPath
                codeCheck <- TIO.readFile codeCheckPath
                let occurrences expected = SourceGuard.countHaskellTokenSequence (SourceGuard.haskellTokens expected) . T.unpack
                    identifiers name = SourceGuard.countHaskellIdentifier name . T.unpack
                -- The command layer hands the route the root its admission produced, in both branches, and nothing else.
                occurrences "runCheckRoute route signedRoot" command @?= 1
                occurrences "runCheckRoute route (canonicalProjectRootPath root)" command @?= 1
                occurrences "buildSourceRootFromFilePath signedRoot" command @?= 1
                identifiers "runCheckRoute" command @?= 3
                -- The command layer never runs an extension or composes a verdict itself, and the bare action is gone.
                mapM_
                    (\name -> identifiers name command @?= 0)
                    ["checkCode", "runCheckExtension", "checkVerdictAt", "combineChecks", "observeCommonQuality", "enforceCheckVerdict"]
                -- The interpreter reaches the extension only through the one composition site, which checks first.
                occurrences "runCheckRoute (ProjectChecks quality extension) root = checkVerdictAt quality extension root >>= enforceCheckVerdict" codeCheck @?= 1
                occurrences "checkVerdictAt quality extension root = combineChecks (observeCommonQuality quality root) (runCheckExtension extension)" codeCheck @?= 1
                identifiers "runCheckExtension" codeCheck @?= 4
            , testCase "check-code in an image-build container refuses before any check without the build secrets" $ do
                let secrets = ["/run/secrets/hostbootstrap-build-verification", "/run/secrets/hostbootstrap-build-channel", "/run/secrets/hostbootstrap-build-coordinator"]
                present <- traverse doesFileExist secrets
                assertBool ("the build secrets must be absent for this case, found " ++ show [path | (path, True) <- zip secrets present]) (not (or present))
                ran <- newIORef False
                (result, diagnostic) <-
                    Fixture.withCheckCodeProject Context.ImageBuildContainer [] $ \_ ->
                        checkCodeOutcome (specWith passingSuite (writeIORef ran True) [])
                result @?= Left (ExitFailure 1)
                assertBool ("the refusal names the build authority, saw " ++ T.unpack diagnostic) ("build authority:" `T.isInfixOf` diagnostic)
                assertBool ("no check ran, saw " ++ T.unpack diagnostic) (not ("check-code:" `T.isInfixOf` diagnostic))
                readIORef ran >>= (@?= False)
            ]
        , testCase "test run fails fast without a test.dhall" $ withIsolatedHarnessState $ do
            projectName <- executableProjectName
            cfgPath <- Schema.siblingProjectConfigPath projectName
            testPath <- Schema.siblingTestConfigPath projectName
            stateRoot <- getCurrentDirectory
            -- No sibling project config and no test config: the documented first state.
            forM_ [cfgPath, testPath] $ \stale -> doesFileExist stale >>= \present -> when present (removeFile stale)
            let storeRoot = stateRoot </> ".hostbootstrap" </> "authority" </> T.unpack projectName
            before <- snapshotTree storeRoot
            (result, diagnostic) <-
                captureCLIExitStderr
                    (withArgs Fixture.fixtureFullRunArgs (runHostBootstrapCLI (specWithHarnessContext stateRoot projectName passingSuite (pure ()) [])))
            result @?= Left (ExitFailure 1)
            assertBool
                ("the refusal names the missing test config, saw " ++ T.unpack diagnostic)
                (T.pack ("test run: missing " ++ testPath) `T.isInfixOf` diagnostic && T.pack "test init` first" `T.isInfixOf` diagnostic)
            snapshotTree storeRoot >>= (@?= before)
        , testCase "test init writes a test config without a pre-existing project config" $ do
            projectName <- executableProjectName
            cfgPath <- Schema.siblingProjectConfigPath projectName
            testPath <- Schema.siblingTestConfigPath projectName
            doesFileExist cfgPath >>= \present -> when present (removeFile cfgPath)
            doesFileExist cfgPath >>= (@?= False)
            ( do
                    result <-
                        try (withArgs ["test", "init"] (runHostBootstrapCLI (specWith passingSuite (pure ()) []))) ::
                            IO (Either ExitCode ())
                    result @?= Right ()
                    -- test init writes only the test config; it neither reads nor creates the sibling.
                    doesFileExist testPath >>= (@?= True)
                    doesFileExist cfgPath >>= (@?= False)
                )
                `finally` removeFile testPath
        , testCase "test init refuses an existing test config unless replacement is requested" $ do
            projectName <- executableProjectName
            testPath <- Schema.siblingTestConfigPath projectName
            let spec = specWith passingSuite (pure ()) []
                initWith args =
                    try (withArgs ("test" : "init" : args) (runHostBootstrapCLI spec)) ::
                        IO (Either ExitCode ())
                refusedInit = do
                    (result, diagnostic) <- captureCLIExitStderr (withArgs ["test", "init"] (runHostBootstrapCLI spec))
                    result @?= Left (ExitFailure 1)
                    assertBool
                        ("the refusal names the file and the flag, saw " ++ T.unpack diagnostic)
                        (T.pack (testPath ++ " already exists; pass --replace to overwrite it") `T.isInfixOf` diagnostic)
            ( do
                    first <- initWith []
                    first @?= Right ()
                    original <- TIO.readFile testPath
                    -- A second plain `init` must not silently replace what the
                    -- operator may have edited.
                    refusedInit
                    TIO.writeFile testPath (original <> "-- operator edit\n")
                    edited <- TIO.readFile testPath
                    refusedInit
                    TIO.readFile testPath >>= (@?= edited)
                    -- Explicit replacement is the only route that overwrites.
                    replaced <- initWith ["--replace"]
                    replaced @?= Right ()
                    TIO.readFile testPath >>= (@?= original)
                )
                `finally` removeFile testPath
        , testCase "test config writer resolves only the installed project's sibling" $ do
            projectName <- executableProjectName
            expected <- Schema.siblingTestConfigPath projectName
            executable <- getExecutablePath
            written <-
                withInstalledProjectIdentity projectName $ \project ->
                    Schema.testConfigWriteFor project Fixture.testConfigCodec (Fixture.defaultTestConfig (Fixture.Resources 4 "8GiB" "20GiB"))
            request <- either (assertFailure . show) pure written
            Schema.testConfigWritePath request @?= expected
            takeDirectory (Schema.testConfigWritePath request) @?= takeDirectory executable
            rejected <- withInstalledProjectIdentity "../escape" (\_ -> pure ())
            case rejected of
                Left (AuthorityInvalidIdentity _) -> pure ()
                other -> assertFailure ("an escaping name was not refused: " ++ show other)
        , testCase "test config replace leaves the prior file intact when rendering fails" $ do
            projectName <- executableProjectName
            testPath <- Schema.siblingTestConfigPath projectName
            let spec = specWith passingSuite (pure ()) []
                aborted = (Fixture.defaultTestConfig (Fixture.Resources 4 "8GiB" "20GiB")){Fixture.testResources = error "render aborted"}
            ( do
                    initialized <- try (withArgs ["test", "init"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                    initialized @?= Right ()
                    original <- ByteString.readFile testPath
                    written <-
                        withInstalledProjectIdentity projectName $ \project ->
                            Schema.testConfigWriteFor project Fixture.testConfigCodec aborted
                    request <- either (assertFailure . show) pure written
                    thrown <- try (Schema.installTestConfig Schema.ReplaceExistingTestConfig request)
                    case thrown of
                        Left (ErrorCall message) -> message @?= "render aborted"
                        Right outcome -> assertFailure ("a failing render was published: " ++ show outcome)
                    ByteString.readFile testPath >>= (@?= original)
                    siblings <- listDirectory (takeDirectory testPath)
                    filter (".hostbootstrap-config.tmp" `isPrefixOf`) siblings @?= []
                )
                `finally` removeFile testPath
        , testCase "test config refuse creates nothing when rendering fails" $ do
            projectName <- executableProjectName
            testPath <- Schema.siblingTestConfigPath projectName
            doesFileExist testPath >>= \present -> when present (removeFile testPath)
            let aborted = (Fixture.defaultTestConfig (Fixture.Resources 4 "8GiB" "20GiB")){Fixture.testResources = error "render aborted"}
            written <-
                withInstalledProjectIdentity projectName $ \project ->
                    Schema.testConfigWriteFor project Fixture.testConfigCodec aborted
            request <- either (assertFailure . show) pure written
            thrown <- try (Schema.installTestConfig Schema.RefuseExistingTestConfig request)
            case thrown of
                Left (ErrorCall message) -> message @?= "render aborted"
                Right outcome -> assertFailure ("a failing render was published: " ++ show outcome)
            doesPathExist testPath >>= (@?= False)
            siblings <- listDirectory (takeDirectory testPath)
            filter (".hostbootstrap-config.tmp" `isPrefixOf`) siblings @?= []
        , testCase "test init then test run exits non-zero when a case fails (config is generated then removed)" $ withIsolatedHarnessState $ do
            projectName <- executableProjectName
            cfgPath <- Schema.siblingProjectConfigPath projectName
            testPath <- Schema.siblingTestConfigPath projectName
            stateRoot <- getCurrentDirectory
            presentWhileOpened <- newIORef ([] :: [Bool])
            assertions <- newIORef (0 :: Int)
            let observingSuite =
                    TestSuite
                        (pure (Right ()))
                        (\_ _ -> doesFileExist cfgPath >>= \present -> modifyIORef' presentWhileOpened (<> [present]))
                        [Case (fixtureCaseId "fails") AssertOnce]
                        (\_ _ -> modifyIORef' assertions (+ 1) >> pure (AssertionFail "the case asserts a failure"))
                        (pure ())
                spec =
                    specWithHarnessContext
                        stateRoot
                        projectName
                        observingSuite
                        (pure ())
                        []
            ( do
                    initialized <- try (withArgs ["test", "init"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                    initialized @?= Right ()
                    result <-
                        try (withArgs Fixture.fixtureFullRunArgs (runHostBootstrapCLI spec)) ::
                            IO (Either ExitCode ())
                    result @?= Left (ExitFailure 1)
                    -- The generated config is present each time an assertion environment
                    -- opens (one per planned variant: default and alternate), the failing
                    -- assertion ran once per variant, and the config is gone afterwards.
                    readIORef presentWhileOpened >>= (@?= [True, True])
                    readIORef assertions >>= (@?= 2)
                    doesFileExist cfgPath >>= (@?= False)
                    -- No sidecar of any shape survives: ownership is the
                    -- protected record the run settles, not a lock directory
                    -- beside the config (the test-harness-and-run-ownership phase).
                    doesPathExist (cfgPath ++ ".hostbootstrap-test-owner") >>= (@?= False)
                )
                `finally` removeFile testPath
        , testCase "test run interprets one exact Harness plan through forward and reverse" $ withIsolatedHarnessState $ do
            projectName <- executableProjectName
            cfgPath <- Schema.siblingProjectConfigPath projectName
            testPath <- Schema.siblingTestConfigPath projectName
            stateRoot <- getCurrentDirectory
            let storeRoot =
                    stateRoot
                        </> ".hostbootstrap"
                        </> "authority"
                        </> T.unpack projectName
            observed <- newIORef []
            events <- newIORef ([] :: [String])
            forwardPlanDigests <- newIORef []
            postReverseConfigPresence <- newIORef []
            let frame = StepFrame "host-orchestrator-0" "metal"
                exactHarnessChain :: FixtureFragment
                exactHarnessChain _ _ =
                    [ reversedBy
                        ( \_ _ -> do
                            modifyIORef' events (++ ["reverse"])
                            pure TeardownReleased
                        )
                        ( projectStep
                            (fixtureProjectStepId "exact-harness-probe")
                            ProjectManagedReverse
                            "record exact Harness interpretation"
                            frame
                            ( \execution -> do
                                modifyIORef' events (++ ["forward"])
                                modifyIORef' forwardPlanDigests (++ [stepExecutionPlanDigest execution])
                                pure StepChanged
                            )
                        )
                    ]
                suite =
                    TestSuite
                        (pure (Right ()))
                        ( \_ _ -> do
                            generatedConfigPresent <- doesFileExist cfgPath
                            records <- observeBoundHarnessPlan storeRoot projectName
                            modifyIORef' observed (++ [(generatedConfigPresent, records)])
                            pure ()
                        )
                        [Case (fixtureCaseId "ok") AssertOnce]
                        (\_ _ -> pure AssertionPass)
                        ( do
                            generatedConfigPresent <- doesFileExist cfgPath
                            modifyIORef' postReverseConfigPresence (++ [generatedConfigPresent])
                        )
                spec =
                    finalized $
                        addSteps
                            exactHarnessChain
                            (builderWithHarnessContext stateRoot projectName suite (pure ()) [])
            ( do
                    initialized <-
                        try (withArgs ["test", "init"] (runHostBootstrapCLI spec)) ::
                            IO (Either ExitCode ())
                    initialized @?= Right ()
                    ran <-
                        try (withArgs Fixture.fixtureFullRunArgs (runHostBootstrapCLI spec)) ::
                            IO (Either ExitCode ())
                    ran @?= Right ()
                    observations <- readIORef observed
                    length observations @?= 2
                    exact <-
                        mapM
                            ( \case
                                (True, Right result) -> pure result
                                other ->
                                    assertFailure
                                        ("the live body did not observe a generated config plus exact Harness records: " ++ show other)
                            )
                            observations
                    mapM_
                        ( \(runName, specDigest, planDigest, image) -> do
                            assertBool
                                "the bound lease uses the acquired generative run"
                                ("run-" `T.isPrefixOf` runName)
                            assertBool "the snapshot carries a spec digest" (not (T.null specDigest))
                            assertBool
                                "the exact plan digest is derived from the spec and step plan"
                                (specDigest `T.isPrefixOf` planDigest)
                            let acquisition =
                                    recordsWithPrefix
                                        ("acquisition." <> fixtureRecordName projectName <> recordTupleSeparator <> fixtureRecordName runName <> recordTupleSeparator)
                                        image
                                invocation =
                                    recordsWithPrefix "invocation." image
                                cursors =
                                    filter
                                        (recordImageContains runName)
                                        (recordsWithPrefix "cursor." image)
                            length acquisition @?= 1
                            length cursors @?= 1
                            assertBool
                                "the acquisition journal retains the exact Harness run"
                                (all (recordImageContains runName) acquisition)
                            assertBool
                                "the lifecycle cursor retains its exact run through the acquisition source"
                                (all (recordImageContains runName) cursors)
                            brokerEpoch <-
                                case acquisition of
                                    [record] ->
                                        case drop 10 (recordImageFields record) of
                                            epoch : _ -> pure epoch
                                            _ -> assertFailure "the acquisition journal omitted its broker epoch"
                                    _ -> assertFailure "the exact acquisition journal was not unique"
                            let framed value =
                                    T.pack
                                        ( show
                                            ( ByteString.length
                                                (TextEncoding.encodeUtf8 value)
                                            )
                                        )
                                        <> ":"
                                        <> value
                                exactInvocations =
                                    filter
                                        ( \record ->
                                            recordImageContains (framed planDigest) record
                                                && recordImageContains (framed brokerEpoch) record
                                                && recordImageContains (framed "host-orchestrator-0") record
                                        )
                                        invocation
                            length exactInvocations @?= 1
                            assertBool
                                "the command invocation retains the exact Harness plan"
                                (all (recordImageContains (framed planDigest)) exactInvocations)
                            assertBool
                                "the command invocation retains the installed project authority"
                                (all (recordImageContains (framed projectName)) exactInvocations)
                        )
                        exact
                    digests <- readIORef forwardPlanDigests
                    digests @?= map (\(_, _, planDigest, _) -> planDigest) exact
                    readIORef events >>= (@?= ["forward", "reverse", "forward", "reverse"])
                    readIORef postReverseConfigPresence >>= (@?= [True, True])
                    doesFileExist cfgPath >>= (@?= False)
                )
                `finally` removeFile testPath
        , testCase "a variant's own failure reaches the card instead of a bare ExitFailure" $ do
            executable <- getExecutablePath
            testPath <- Schema.siblingTestConfigPath =<< executableProjectName
            ( do
                    (exitCode, output, _) <-
                        readProcessWithExitCode executable ["--hostbootstrap-schema-fixture", "assembly-failure"] ""
                    exitCode @?= ExitFailure 1
                    assertBool ("the card lacks the cause: " ++ output) ("variant failed:" `isInfixOf` output && "seeded assembly refusal" `isInfixOf` output)
                    assertBool ("the card shows a bare exit code: " ++ output) (not ("ExitFailure 1" `isInfixOf` output))
                )
                `finally` (doesFileExist testPath >>= \present -> when present (removeFile testPath))
        , testCase "a generated-config release conflict is cleanup, not a broken variant" $ withIsolatedHarnessState $ do
            projectName <- executableProjectName
            cfgPath <- Schema.siblingProjectConfigPath projectName
            testPath <- Schema.siblingTestConfigPath projectName
            stateRoot <- getCurrentDirectory
            entered <- newIORef (0 :: Int)
            let frame = StepFrame "host-orchestrator-0" "metal"
                chain :: FixtureFragment
                chain _ _ =
                    [ reversedBy
                        (\_ _ -> pure TeardownReleased)
                        ( projectStep
                            (fixtureProjectStepId "conflict-probe")
                            ProjectManagedReverse
                            "record the conflict probe"
                            frame
                            (\_ -> modifyIORef' entered (+ 1) >> pure StepChanged)
                        )
                    ]
                suite =
                    TestSuite
                        (pure (Right ()))
                        (\_ _ -> pure ())
                        [Case (fixtureCaseId "ok") AssertOnce]
                        -- The first variant's assertion edits the generated config,
                        -- so releasing it conflicts with the recorded digest.
                        (\_ _ -> appendFile cfgPath "-- edited by the assertion\n" >> pure AssertionPass)
                        (pure ())
                spec =
                    finalized $
                        addSteps chain (builderWithHarnessContext stateRoot projectName suite (pure ()) [])
            ( do
                    initialized <- try (withArgs ["test", "init"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                    initialized @?= Right ()
                    (result, outputText) <- captureCLIExitOutput (withArgs Fixture.fixtureFullRunArgs (runHostBootstrapCLI spec))
                    let output = T.unpack outputText
                    result @?= Left (ExitFailure 1)
                    assertBool ("the first variant's assertion row is kept: " ++ output) ("OK" `isInfixOf` output || "ok" `isInfixOf` output)
                    assertBool ("the cleanup is not reported as a LEAKED? row: " ++ output) ("generated-config cleanup" `isInfixOf` output)
                    assertBool ("the second variant is refused: " ++ output) ("prior variant ownership cleanup is unresolved" `isInfixOf` output)
                    readIORef entered >>= (@?= 1)
                )
                `finally` (removeFile testPath >> removePathForcibly cfgPath)
        , testCase "a Harness assertion that writes production data fails the command with a tripwire row" $ withIsolatedHarnessState $ do
            projectName <- executableProjectName
            testPath <- Schema.siblingTestConfigPath projectName
            stateRoot <- getCurrentDirectory
            let production = durableDataPath stateRoot
                suite =
                    TestSuite
                        (pure (Right ()))
                        (\_ _ -> pure ())
                        [Case (fixtureCaseId "ok") AssertOnce]
                        (\_ _ -> writeFile (production </> "leak") "x" >> pure AssertionPass)
                        (pure ())
                spec = specWithHarnessContext stateRoot projectName suite (pure ()) []
            createDirectoryIfMissing True production
            ( do
                    initialized <- try (withArgs ["test", "init"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                    initialized @?= Right ()
                    (result, outputText) <- captureCLIExitOutput (withArgs Fixture.fixtureFullRunArgs (runHostBootstrapCLI spec))
                    let output = T.unpack outputText
                    result @?= Left (ExitFailure 1)
                    assertBool ("the card lacks the tripwire row: " ++ output) ("production-state tripwire" `isInfixOf` output)
                    assertBool ("the row does not name the changed path: " ++ output) ("leak" `isInfixOf` output)
                )
                `finally` (doesFileExist testPath >>= \present -> when present (removeFile testPath) >> removePathForcibly production)
        , testCase "a restart-spanning Harness case rotates and rebinds the same run before its second assertion" $ withIsolatedHarnessState $ do
            projectName <- executableProjectName
            cfgPath <- Schema.siblingProjectConfigPath projectName
            testPath <- Schema.siblingTestConfigPath projectName
            stateRoot <- getCurrentDirectory
            let storeRoot = stateRoot </> ".hostbootstrap" </> "authority" </> T.unpack projectName
            forwardCalls <- newIORef (0 :: Int)
            forwardDigests <- newIORef []
            observedGenerations <- newIORef []
            reverseCalls <- newIORef (0 :: Int)
            openedPhases <- newIORef []
            assertedPhases <- newIORef []
            let frame = StepFrame "host-orchestrator-0" "metal"
                restartChain :: FixtureFragment
                restartChain _ _ =
                    [ reversedBy
                        (\_ _ -> modifyIORef' reverseCalls (+ 1) >> pure TeardownReleased)
                        ( projectStep
                            (fixtureProjectStepId "same-run-restart-probe")
                            ProjectManagedReverse
                            "record both same-run Harness invocations"
                            frame
                            ( \execution -> do
                                modifyIORef' forwardCalls (+ 1)
                                modifyIORef' forwardDigests (++ [stepExecutionPlanDigest execution])
                                pure StepChanged
                            )
                        )
                    ]
                suite =
                    TestSuite
                        (pure (Right ()))
                        ( \phase _ -> do
                            modifyIORef' openedPhases (++ [phase])
                            (runName, _, digest, image) <- observeBoundHarnessPlan storeRoot projectName >>= either assertFailure pure
                            epoch <- case [ value
                                          | record <- recordsWithPrefix "lease." image
                                          , ["bound", value, _, _] <- [recordImageFields record]
                                          ] of
                                [value] -> case reads (T.unpack value) of
                                    [(number, "")] -> pure (number :: Integer)
                                    _ -> assertFailure "bound Harness epoch is malformed"
                                _ -> assertFailure "the bound Harness lease is not unique"
                            modifyIORef' observedGenerations (++ [(phase, runName, digest, epoch)])
                            pure phase
                        )
                        [Case (fixtureCaseId "survives-restart") AssertAcrossRestart]
                        (\phase _ -> modifyIORef' assertedPhases (++ [phase]) >> pure AssertionPass)
                        (pure ())
                spec =
                    finalized $
                        addSteps
                            restartChain
                            (builderWithHarnessContext stateRoot projectName suite (pure ()) [])
            ( do
                    initialized <-
                        try (withArgs ["test", "init"] (runHostBootstrapCLI spec)) ::
                            IO (Either ExitCode ())
                    initialized @?= Right ()
                    ran <-
                        try (withArgs Fixture.fixtureFullRunArgs (runHostBootstrapCLI spec)) ::
                            IO (Either ExitCode ())
                    ran @?= Right ()
                    readIORef forwardCalls >>= (@?= 4)
                    readIORef reverseCalls >>= (@?= 4)
                    readIORef openedPhases
                        >>= (@?= [BeforeRestart, AfterRestart, BeforeRestart, AfterRestart])
                    readIORef assertedPhases
                        >>= (@?= [BeforeRestart, AfterRestart, BeforeRestart, AfterRestart])
                    generations <- readIORef observedGenerations
                    case generations of
                        [ (BeforeRestart, run1, plan1, epoch1)
                            , (AfterRestart, run2, plan2, epoch2)
                            , (BeforeRestart, run3, plan3, epoch3)
                            , (AfterRestart, run4, plan4, epoch4)
                            ] -> do
                                run1 @?= run2
                                run3 @?= run4
                                assertBool "variants retain distinct run identities" (run1 /= run3)
                                plan1 @?= plan2
                                plan3 @?= plan4
                                assertBool "each restart advances its broker epoch" (epoch2 > epoch1 && epoch4 > epoch3)
                                readIORef forwardDigests >>= (@?= [plan1, plan2, plan3, plan4])
                        _ -> assertFailure ("unexpected Harness generation observations: " <> show generations)
                    doesFileExist cfgPath >>= (@?= False)
                )
                `finally` removeFile testPath
        , testCase "a true pre-effect Harness refusal skips reverse and admits the successor variant" $ withIsolatedHarnessState $ do
            projectName <- executableProjectName
            cfgPath <- Schema.siblingProjectConfigPath projectName
            testPath <- Schema.siblingTestConfigPath projectName
            stateRoot <- getCurrentDirectory
            forwardCalls <- newIORef (0 :: Int)
            reverseCalls <- newIORef (0 :: Int)
            let refusalChain :: FixtureFragment
                refusalChain _ _ =
                    [ reversedBy
                        (\_ _ -> modifyIORef' reverseCalls (+ 1) >> pure TeardownReleased)
                        ( projectStep
                            (fixtureProjectStepId "harness-pre-effect-refusal")
                            ProjectManagedReverse
                            "refuse before acquisition"
                            (StepFrame "host-orchestrator-0" "metal")
                            ( \_ -> do
                                modifyIORef' forwardCalls (+ 1)
                                throwIO (SafetyRefusal "pre-existing operator state")
                            )
                        )
                    ]
                spec =
                    finalized
                        ( addSteps
                            refusalChain
                            ( builderWithHarnessContext
                                stateRoot
                                projectName
                                passingSuite
                                (pure ())
                                []
                            )
                        )
            ( do
                    initialized <-
                        try (withArgs ["test", "init"] (runHostBootstrapCLI spec)) ::
                            IO (Either ExitCode ())
                    initialized @?= Right ()
                    ran <-
                        try (withArgs Fixture.fixtureFullRunArgs (runHostBootstrapCLI spec)) ::
                            IO (Either ExitCode ())
                    ran @?= Left (ExitFailure 1)
                    -- Both fixture variants reaching the forward action proves
                    -- the first BoundFallback close released its exact Harness
                    -- mode before the successor variant was admitted.
                    readIORef forwardCalls >>= (@?= 2)
                    readIORef reverseCalls >>= (@?= 0)
                    doesFileExist cfgPath >>= (@?= False)
                )
                `finally` removeFile testPath
        , testCase "a pre-effect bring-up failure whose reverse stays unsettled closes its rotated generation" $ withIsolatedHarnessState $ do
            projectName <- executableProjectName
            cfgPath <- Schema.siblingProjectConfigPath projectName
            testPath <- Schema.siblingTestConfigPath projectName
            stateRoot <- getCurrentDirectory
            forwardCalls <- newIORef (0 :: Int)
            reverseCalls <- newIORef (0 :: Int)
            let unreachableChain :: FixtureFragment
                unreachableChain _ _ =
                    [ reversedBy
                        (\_ _ -> modifyIORef' reverseCalls (+ 1) >> pure (TeardownFailed "the frame was never created"))
                        ( projectStep
                            (fixtureProjectStepId "harness-failed-before-acquisition")
                            ProjectManagedReverse
                            "fail before acquisition"
                            (StepFrame "host-orchestrator-0" "metal")
                            ( \_ -> do
                                modifyIORef' forwardCalls (+ 1)
                                die "resource budget exceeds host capacity"
                            )
                        )
                    ]
                spec =
                    finalized
                        ( addSteps
                            unreachableChain
                            (builderWithHarnessContext stateRoot projectName passingSuite (pure ()) [])
                        )
            ( do
                    initialized <-
                        try (withArgs ["test", "init"] (runHostBootstrapCLI spec)) ::
                            IO (Either ExitCode ())
                    initialized @?= Right ()
                    (ran, outputText) <- captureCLIExitOutput (withArgs Fixture.fixtureFullRunArgs (runHostBootstrapCLI spec))
                    ran @?= Left (ExitFailure 1)
                    let output = T.unpack outputText
                    readIORef forwardCalls >>= (@?= 2)
                    readIORef reverseCalls >>= (@?= 2)
                    assertBool
                        ("the close presented a superseded broker generation: " ++ output)
                        (not ("does not match the recorded generation" `isInfixOf` output))
                    assertBool ("the mode was not closed: " ++ output) (not ("mode close" `isInfixOf` output))
                    doesFileExist cfgPath >>= (@?= False)
                )
                `finally` removeFile testPath
        , testCase "a late Harness refusal reverses each acquired variant exactly once" $ withIsolatedHarnessState $ do
            projectName <- executableProjectName
            cfgPath <- Schema.siblingProjectConfigPath projectName
            testPath <- Schema.siblingTestConfigPath projectName
            stateRoot <- getCurrentDirectory
            let storeRoot =
                    stateRoot
                        </> ".hostbootstrap"
                        </> "authority"
                        </> T.unpack projectName
            acquired <- newIORef (0 :: Int)
            refused <- newIORef (0 :: Int)
            reversed <- newIORef (0 :: Int)
            postReverseChecks <- newIORef (0 :: Int)
            effectRecords <- newIORef []
            let recordAcquisition = do
                    observed <- observeBoundHarnessPlan storeRoot projectName
                    (runName, _, _, _) <- either assertFailure pure observed
                    key <-
                        either (assertFailure . show) pure $
                            mkRecordKey
                                ( "effect."
                                    <> fixtureRecordName projectName
                                    <> recordTupleSeparator
                                    <> fixtureRecordName runName
                                    <> recordTupleSeparator
                                    <> "late-refusal"
                                )
                    store <-
                        openProtectedStore storeRoot
                            >>= either (assertFailure . T.unpack . protectedErrorMessage) pure
                    version <-
                        withProtectedEntry
                            store
                            (\session -> compareAndSwapProtectedRecord session key ExpectAbsent "acquired")
                            >>= either (assertFailure . T.unpack . protectedErrorMessage) pure
                    modifyIORef' effectRecords (++ [(key, version)])
                    modifyIORef' acquired (+ 1)
                    pure StepChanged
                releaseAcquisition _ _ = do
                    records <- readIORef effectRecords
                    (key, version) <- case records of
                        [] -> assertFailure "reverse ran without the acquired effect record"
                        current : rest -> writeIORef effectRecords rest >> pure current
                    store <-
                        openProtectedStore storeRoot
                            >>= either (assertFailure . T.unpack . protectedErrorMessage) pure
                    deleted <-
                        withProtectedEntry store $ \session ->
                            compareAndDeleteProtectedRecord session key (ExpectVersion version)
                    either (assertFailure . T.unpack . protectedErrorMessage) pure deleted
                    modifyIORef' reversed (+ 1)
                    pure TeardownReleased
                lateRefusalChain :: FixtureFragment
                lateRefusalChain _ _ =
                    [ reversedBy
                        releaseAcquisition
                        ( projectStep
                            (fixtureProjectStepId "harness-acquired-before-refusal")
                            ProjectManagedReverse
                            "acquire before a later refusal"
                            (StepFrame "host-orchestrator-0" "metal")
                            (const recordAcquisition)
                        )
                    , projectStep
                        (fixtureProjectStepId "harness-late-refusal")
                        ProjectManagedReverse
                        "refuse after acquisition"
                        (StepFrame "host-orchestrator-0" "metal")
                        ( \_ -> do
                            modifyIORef' refused (+ 1)
                            pure (StepRefused "late acquired refusal")
                        )
                    ]
                suite =
                    TestSuite
                        (pure (Right ()))
                        (\_ _ -> pure ())
                        [Case (fixtureCaseId "ok") AssertOnce]
                        (\_ _ -> pure AssertionPass)
                        (modifyIORef' postReverseChecks (+ 1))
                spec =
                    finalized
                        ( addSteps
                            lateRefusalChain
                            (builderWithHarnessContext stateRoot projectName suite (pure ()) [])
                        )
            ( do
                    initialized <-
                        try (withArgs ["test", "init"] (runHostBootstrapCLI spec)) ::
                            IO (Either ExitCode ())
                    initialized @?= Right ()
                    ran <-
                        try (withArgs Fixture.fixtureFullRunArgs (runHostBootstrapCLI spec)) ::
                            IO (Either ExitCode ())
                    ran @?= Left (ExitFailure 1)
                    readIORef acquired >>= (@?= 2)
                    readIORef refused >>= (@?= 2)
                    readIORef reversed >>= (@?= 2)
                    -- The post-reverse hook is reached only when exact reverse,
                    -- operation-session settlement, and the terminal-close
                    -- authorization/settlement handoff all succeed; the owned
                    -- root performs final lease/mode close immediately after
                    -- this callback returns. A merely invoked reverse callback
                    -- is not enough.
                    readIORef postReverseChecks >>= (@?= 2)
                    readIORef effectRecords >>= (@?= [])
                    doesFileExist cfgPath >>= (@?= False)
                )
                `finally` removeFile testPath
        , testCase "test run refuses to overwrite an existing sibling project config" $ withIsolatedHarnessState $ do
            projectName <- executableProjectName
            cfgPath <- Schema.siblingProjectConfigPath projectName
            testPath <- Schema.siblingTestConfigPath projectName
            stateRoot <- getCurrentDirectory
            opened <- newIORef False
            let suite =
                    TestSuite
                        (pure (Right ()))
                        (\_ _ -> writeIORef opened True)
                        [Case (fixtureCaseId "ok") AssertOnce]
                        (\_ _ -> pure AssertionPass)
                        (pure ())
                -- A run that would otherwise succeed, so the refusal is the existing config.
                spec = specWithHarnessContext stateRoot projectName suite (pure ()) []
            ( do
                    initialized <- try (withArgs ["test", "init"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                    initialized @?= Right ()
                    Schema.writeProjectConfigFile
                        Fixture.projectConfigCodec
                        cfgPath
                        (Fixture.defaultProjectConfig projectName "/workspace/demo" HostOrchestrator)
                    before <- ByteString.readFile cfgPath
                    (result, diagnostic) <- captureCLIExitOutput (withArgs Fixture.fixtureFullRunArgs (runHostBootstrapCLI spec))
                    result @?= Left (ExitFailure 1)
                    assertBool
                        ("the refusal names the existing config, saw " ++ T.unpack diagnostic)
                        (T.pack ("a production config already exists at " ++ cfgPath ++ "; refusing to overwrite it") `T.isInfixOf` diagnostic)
                    ByteString.readFile cfgPath >>= (@?= before)
                    readIORef opened >>= (@?= False)
                )
                `finally` (removeFile testPath >> removeFile cfgPath)
        , testCase "context inspect and context show render the sibling composition and write nothing" $ withIsolatedHarnessState $ do
            projectName <- executableProjectName
            cfgPath <- Schema.siblingProjectConfigPath projectName
            stateRoot <- getCurrentDirectory
            let cfg = Fixture.defaultProjectConfig projectName "." HostOrchestrator
                spec = specWith passingSuite (pure ()) []
                expected = Context.renderComposition (Fixture.context cfg)
                -- The executable's own directory holds the binary, so its tree is compared by file size.
                siblingDirectory = takeDirectory cfgPath
                siblings = do
                    names <- sort <$> listDirectory siblingDirectory
                    traverse
                        ( \name -> do
                            isFile <- doesFileExist (siblingDirectory </> name)
                            size <- if isFile then getFileSize (siblingDirectory </> name) else pure (-1)
                            pure (name, size)
                        )
                        names
            ( do
                    Schema.writeProjectConfigFile Fixture.projectConfigCodec cfgPath cfg
                    siblingsBefore <- siblings
                    stateBefore <- snapshotTree (stateRoot </> ".hostbootstrap")
                    (inspected, inspectedOut) <- captureCLIExitStdout (withArgs ["context", "inspect"] (runHostBootstrapCLI spec))
                    (shown, shownOut) <- captureCLIExitStdout (withArgs ["context", "show", cfgPath] (runHostBootstrapCLI spec))
                    inspected @?= Right ()
                    shown @?= Right ()
                    -- In-process stdout also carries the test runner's progress line, so the
                    -- command's output is the exact rendering ending the capture, printed once.
                    forM_ [("context inspect", inspectedOut), ("context show", shownOut)] $ \(label, output) -> do
                        assertBool (label ++ " ends with the exact composition, saw " ++ T.unpack output) (T.pack expected `T.isSuffixOf` output)
                        T.count (T.pack expected) output @?= 1
                    siblings >>= (@?= siblingsBefore)
                    snapshotTree (stateRoot </> ".hostbootstrap") >>= (@?= stateBefore)
                )
                `finally` removeFile cfgPath
        , testCase "context refuses a service role wire before decoding it" $ withIsolatedHarnessState $ do
            projectName <- executableProjectName
            cfgPath <- Schema.siblingProjectConfigPath projectName
            stateRoot <- getCurrentDirectory
            let spec = specWith passingSuite (pure ()) []
                refusal = "holds a service role wire; context renders a full project config"
                expectRefusal arguments = do
                    before <- snapshotTree (stateRoot </> ".hostbootstrap")
                    (result, diagnostic) <- captureCLIExitStderr (withArgs arguments (runHostBootstrapCLI spec))
                    result @?= Left (ExitFailure 1)
                    assertBool ("the refusal names the role wire, saw " ++ T.unpack diagnostic) (refusal `T.isInfixOf` diagnostic)
                    assertBool ("no decoder ran, saw " ++ T.unpack diagnostic) (not ("failed to decode" `T.isInfixOf` diagnostic))
                    snapshotTree (stateRoot </> ".hostbootstrap") >>= (@?= before)
            withSystemTempDirectory "hostbootstrap-context-role-wire" $ \directory -> do
                let shown = directory </> "role.dhall"
                TIO.writeFile shown serviceRoleWireFixture
                expectRefusal ["context", "show", shown]
            ( do
                    TIO.writeFile cfgPath serviceRoleWireFixture
                    expectRefusal ["context", "inspect"]
                )
                `finally` removeFile cfgPath
        , testCase "context show renders a Harness-written fixture config and asserts no scope" $ withIsolatedHarnessState $ do
            stateRoot <- getCurrentDirectory
            Fixture.withFixtureHarnessAuthority $ \project authority ->
                withSystemTempDirectory "hostbootstrap-context-harness" $ \directory -> do
                    let file = directory </> "harness.dhall"
                        cfg = Fixture.defaultProjectConfig (installedProjectName project) "." HostOrchestrator
                    published <-
                        withHarnessProjectCodec @Fixture.ProjectConfig
                            (V.harnessConfigAuthority authority)
                            (\codec -> Schema.publishScopedProjectConfigFile OverwriteExistingOutput codec file cfg)
                    published @?= Schema.ConfigPublished
                    before <- snapshotTree (stateRoot </> ".hostbootstrap")
                    (result, output) <- captureCLIExitStdout (withArgs ["context", "show", file] (runHostBootstrapCLI (specWith passingSuite (pure ()) [])))
                    result @?= Right ()
                    -- Whichever scope's codec wrote the file, the Production reader renders its context.
                    assertBool
                        ("context show ends with the written config's composition, saw " ++ T.unpack output)
                        (T.pack (Context.renderComposition (Fixture.context cfg)) `T.isSuffixOf` output)
                    snapshotTree (stateRoot </> ".hostbootstrap") >>= (@?= before)
        , testCase "context show names the Production codec when a file does not decode" $ withIsolatedHarnessState $ do
            stateRoot <- getCurrentDirectory
            withSystemTempDirectory "hostbootstrap-context-undecodable" $ \directory -> do
                let file = directory </> "broken.dhall"
                TIO.writeFile file "{ notAProjectConfig = 1 }"
                before <- snapshotTree (stateRoot </> ".hostbootstrap")
                (result, diagnostic) <- captureCLIExitStderr (withArgs ["context", "show", file] (runHostBootstrapCLI (specWith passingSuite (pure ()) [])))
                result @?= Left (ExitFailure 1)
                assertBool
                    ("the refusal names the Production codec, saw " ++ T.unpack diagnostic)
                    (T.pack ("context: failed to decode " ++ file ++ " with the Production project codec: ") `T.isInfixOf` diagnostic)
                snapshotTree (stateRoot </> ".hostbootstrap") >>= (@?= before)
        , testCase "context inspect refuses a missing sibling config and writes nothing" $ withIsolatedHarnessState $ do
            projectName <- executableProjectName
            cfgPath <- Schema.siblingProjectConfigPath projectName
            stateRoot <- getCurrentDirectory
            present <- doesFileExist cfgPath
            when present (removeFile cfgPath)
            stateBefore <- snapshotTree (stateRoot </> ".hostbootstrap")
            (result, diagnostic) <- captureCLIExitStderr (withArgs ["context", "inspect"] (runHostBootstrapCLI (specWith passingSuite (pure ()) [])))
            result @?= Left (ExitFailure 1)
            assertBool
                ("the refusal names the missing config, saw " ++ T.unpack diagnostic)
                (T.pack ("context: no config at " ++ cfgPath) `T.isInfixOf` diagnostic)
            snapshotTree (stateRoot </> ".hostbootstrap") >>= (@?= stateBefore)
            doesFileExist cfgPath >>= (@?= False)
        , testCase "test init refuses an off-root invocation and writes nothing" $ withIsolatedHarnessState $ do
            projectName <- executableProjectName
            cfgPath <- Schema.siblingProjectConfigPath projectName
            testPath <- Schema.siblingTestConfigPath projectName
            let spec = specWith passingSuite (pure ()) []
            ( do
                    Schema.writeProjectConfigFile Fixture.projectConfigCodec cfgPath (offRootProjectConfig projectName)
                    (result, diagnostic) <- captureCLIExitStderr (withArgs ["test", "init"] (runHostBootstrapCLI spec))
                    result @?= Left (ExitFailure 1)
                    assertBool
                        ("the refusal names the current frame, saw " ++ T.unpack diagnostic)
                        ("test: refusing a non-root invocation: current frame " `T.isInfixOf` diagnostic)
                    doesFileExist testPath >>= (@?= False)
                )
                `finally` (removeFile cfgPath)
        , testCase "test run refuses an off-root invocation before any lifecycle read" $ withIsolatedHarnessState $ do
            projectName <- executableProjectName
            cfgPath <- Schema.siblingProjectConfigPath projectName
            testPath <- Schema.siblingTestConfigPath projectName
            stateRoot <- getCurrentDirectory
            opened <- newIORef False
            let suite =
                    TestSuite
                        (pure (Right ()))
                        (\_ _ -> writeIORef opened True)
                        [Case (fixtureCaseId "ok") AssertOnce]
                        (\_ _ -> pure AssertionPass)
                        (pure ())
                spec = specWith suite (pure ()) []
            ( do
                    initialized <- try (withArgs ["test", "init"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                    initialized @?= Right ()
                    Schema.writeProjectConfigFile Fixture.projectConfigCodec cfgPath (offRootProjectConfig projectName)
                    before <- snapshotTree (stateRoot </> ".hostbootstrap")
                    (result, diagnostic) <- captureCLIExitStderr (withArgs Fixture.fixtureFullRunArgs (runHostBootstrapCLI spec))
                    result @?= Left (ExitFailure 1)
                    assertBool
                        ("the refusal names the current frame, saw " ++ T.unpack diagnostic)
                        ("test: refusing a non-root invocation: current frame " `T.isInfixOf` diagnostic)
                    snapshotTree (stateRoot </> ".hostbootstrap") >>= (@?= before)
                    readIORef opened >>= (@?= False)
                )
                `finally` (removeFile testPath >> removeFile cfgPath)
        , testCase "test init refuses an undecodable sibling config instead of treating it as root" $ withIsolatedHarnessState $ do
            projectName <- executableProjectName
            cfgPath <- Schema.siblingProjectConfigPath projectName
            testPath <- Schema.siblingTestConfigPath projectName
            ( do
                    writeFile cfgPath "not a dhall project config"
                    (result, diagnostic) <- captureCLIExitStderr (withArgs ["test", "init"] (runHostBootstrapCLI (specWith passingSuite (pure ()) [])))
                    result @?= Left (ExitFailure 1)
                    assertBool
                        ("the refusal names the undecodable config, saw " ++ T.unpack diagnostic)
                        (T.pack ("test: failed to decode " ++ cfgPath) `T.isInfixOf` diagnostic)
                    doesFileExist testPath >>= (@?= False)
                )
                `finally` (removeFile cfgPath)
        , testCase "test init admits the root frame and the absent config" $ withIsolatedHarnessState $ do
            projectName <- executableProjectName
            cfgPath <- Schema.siblingProjectConfigPath projectName
            testPath <- Schema.siblingTestConfigPath projectName
            let spec = specWith passingSuite (pure ()) []
            ( do
                    absent <- try (withArgs ["test", "init"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                    absent @?= Right ()
                    Schema.writeProjectConfigFile Fixture.projectConfigCodec cfgPath (Fixture.defaultProjectConfig projectName "." HostOrchestrator)
                    rooted <- try (withArgs ["test", "init", "--replace"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                    rooted @?= Right ()
                )
                `finally` (removeFile testPath >> removeFile cfgPath)
        , testCase "service init writes a ClusterService project config" $
            withPreservedInitSiblings $ \projectName _ -> do
                cfgPath <- Schema.siblingProjectConfigPath projectName
                present <- doesFileExist cfgPath
                if present then removeFile cfgPath else pure ()
                ( do
                        result <-
                            try (withArgs ["service", "init"] (runHostBootstrapCLI (specWithServices Nothing [("web", pure ())]))) ::
                                IO (Either ExitCode ())
                        result @?= Right ()
                        written <- Fixture.decodeProjectConfigFile cfgPath
                        Context.contextKind (Fixture.context written) @?= Context.ClusterService
                    )
                    `finally` (doesFileExist cfgPath >>= \here -> if here then removeFile cfgPath else pure ())
        , testCase "service schema lists variants without a config" $ do
            output <- schemaFixtureOutput "service"
            assertBool "names the variants header and web" ("service variants:\n  web\n" `T.isInfixOf` output)
        , testCase "bare init refuses zero CPU without publishing config" $ bareBudgetRefusal ["--cpu", "0"]
        , testCase "bare init refuses malformed memory without publishing config" $ bareBudgetRefusal ["--memory", "many"]
        , testCase "bare init retains explicit cluster resources" $
            withSystemTempDirectory "hostbootstrap-bare-resources" $ \directory ->
                withCurrentDirectory directory $
                    withPreservedInitSiblings $ \projectName _ -> do
                        let output = directory </> "bare.dhall"
                        (result, _) <- captureCLIExitStderr $ withArgs ["project", "init", "--cpu", "3", "--memory", "3GiB", "--storage", "10GiB", "--output", output] $ CLI.runBareHostBootstrapCLI (T.unpack projectName)
                        result @?= Right ()
                        bytes <- ByteString.readFile output
                        resources <- Dhall.input Dhall.auto ("(" <> TextEncoding.decodeUtf8 bytes <> ").bareResources")
                        resources @?= Context.ResourceEnvelope 3 "3GiB" "10GiB"
        , testCase "project init records the installed config's project root as its source root" $
            withSystemTempDirectory "hostbootstrap-init-root" $ \directory ->
                withCurrentDirectory directory $
                    withPreservedInitSiblings $ \projectName _ -> do
                        installed <- Schema.siblingProjectConfigPath projectName
                        root <- canonicalizePath (takeDirectory installed)
                        (result, _) <- captureCLIExitStderr $ withArgs ["project", "init", "--force"] $ CLI.runBareHostBootstrapCLI (T.unpack projectName)
                        result @?= Right ()
                        bytes <- ByteString.readFile installed
                        recorded <- Dhall.input Dhall.strictText ("(" <> TextEncoding.decodeUtf8 bytes <> ").bareContext.sourceRoot")
                        T.unpack recorded @?= root
        , testCase "bare context schema command output matches its exact snapshot" $ do
            output <- schemaFixtureOutput "bare"
            assertGolden "context_schema_core.txt" output
        , testCase "the bare init builder refuses an incompatible added role through die" $
            withSystemTempDirectory "hostbootstrap-bare-init-refusal" $ \directory ->
                withCurrentDirectory directory $
                    withPreservedInitSiblings $ \projectName before -> do
                        (result, diagnostic) <-
                            captureCLIExitStderr $
                                withArgs ["project", "init", "--also-role", "cluster-service"] $
                                    CLI.runBareHostBootstrapCLI (T.unpack projectName)
                        result @?= Left (ExitFailure 1)
                        diagnostic @?= "binary context: a HostOrchestrator placement may not acquire ClusterService authority\n"
                        listDirectory directory >>= (@?= [])
                        after <- traverse (snapshotInitFile . fst) before
                        assertBool "refused bare init changed an executable sibling or identity file" (after == before)
        , testCase "the bare init builder publishes a valid config at an explicit temporary output" $
            withSystemTempDirectory "hostbootstrap-bare-init-output" $ \directory ->
                withCurrentDirectory directory $
                    withPreservedInitSiblings $ \projectName before -> do
                        let output = directory </> "bare.dhall"
                        result <-
                            try
                                ( withArgs ["project", "init", "--output", output] $
                                    CLI.runBareHostBootstrapCLI (T.unpack projectName)
                                ) ::
                                IO (Either ExitCode ())
                        result @?= Right ()
                        bytes <- ByteString.readFile output
                        assertBool "successful bare init wrote an empty config" (not (ByteString.null bytes))
                        resources <- Dhall.input Dhall.auto ("(" <> TextEncoding.decodeUtf8 bytes <> ").bareResources")
                        resources @?= Context.ResourceEnvelope 2 "2GiB" "8GiB"
                        listDirectory directory >>= (@?= ["bare.dhall"])
                        after <- traverse (snapshotInitFile . fst) before
                        assertBool "alternate-output bare init changed an executable sibling or identity file" (after == before)
        , testCase "consumer context schema command output includes its ordered artifact delta" $ do
            output <- schemaFixtureOutput "consumer"
            assertGolden "context_schema_consumer.txt" output
        , testCase "consumer service schema command output owns the project-config snapshot" $ do
            output <- schemaFixtureOutput "service"
            assertGolden "service_schema_consumer.txt" output
        , testCase "test run names a compiled case, not a suite, in its surface text" $ do
            output <- schemaFixtureOutput "test-run-help"
            assertBool
                ("the metavariable names a case id, saw " ++ T.unpack output)
                ("CASE-ID" `T.isInfixOf` output)
            -- The bare token `all` is a substring of `.dhall`, so pin the exact phrases.
            -- The option help wraps at the terminal width, so this phrase is read with its line breaks folded.
            assertBool
                ("the help names the every-case selector, saw " ++ T.unpack output)
                (T.pack ("or `" ++ allCasesSelector ++ "` for every compiled case (with --gate)") `T.isInfixOf` T.unwords (T.words output))
            assertBool
                ("the help names the whole-matrix selector, saw " ++ T.unpack output)
                (T.pack ("or `" ++ allCasesSelector ++ "` for the whole matrix") `T.isInfixOf` output)
            assertBool
                ("no surface text names a suite, saw " ++ T.unpack output)
                (not ("SUITE" `T.isInfixOf` output) && not ("suite" `T.isInfixOf` output))
            -- The whole matrix is admitted by a named gate, and one row by a named variant.
            forM_ ["--gate", "GATE-ID", "--variant", "VARIANT-ID"] $ \fragment ->
                assertBool
                    ("the help names " ++ T.unpack fragment ++ ", saw " ++ T.unpack output)
                    (fragment `T.isInfixOf` output)
        , testCase "test run refuses an unknown case by naming the compiled set" $ withIsolatedHarnessState $ do
            projectName <- executableProjectName
            testPath <- Schema.siblingTestConfigPath projectName
            opened <- newIORef False
            let suite =
                    TestSuite
                        (pure (Right ()))
                        (\_ _ -> writeIORef opened True)
                        [Case (fixtureCaseId "ok") AssertOnce]
                        (\_ _ -> pure AssertionPass)
                        (pure ())
                spec = specWith suite (pure ()) []
            ( do
                    initialized <- try (withArgs ["test", "init"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                    initialized @?= Right ()
                    (result, diagnostic) <- captureCLIExitStderr (withArgs ["test", "run", "no-such-case"] (runHostBootstrapCLI spec))
                    result @?= Left (ExitFailure 1)
                    assertBool
                        ("the refusal names the compiled set, saw " ++ T.unpack diagnostic)
                        ("unknown test case \"no-such-case\"; available: ok, all" `T.isInfixOf` diagnostic)
                    -- The refusal precedes any assertion environment.
                    readIORef opened >>= (@?= False)
                )
                `finally` removeFile testPath
        , testGroup
            "phase-scoped-dispatch"
            [ testCase "a diagnostic case dispatches only that case through the normal harness" $ do
                rows <- newIORef []
                opened <- newIORef False
                withDispatchProject (recordingSuite dispatchCases (const AssertionPass) rows opened) $ \run _ -> do
                    (result, output) <- run ["test", "run", "beta"]
                    result @?= Right ()
                    -- Only the selected case reached an assertion, once under each variant it runs under.
                    readIORef rows >>= (@?= [("default", "beta"), ("alternate", "beta")])
                    -- The normal harness ran: its safety probe and an assertion environment were reached.
                    readIORef opened >>= (@?= True)
                    assertOutputHas output "safety-probe-reached"
                    assertOutputHas output "test run: diagnostic selection (2 rows): [default] beta, [alternate] beta; not a full-run verdict"
                    assertOutputHas output "test run: diagnostic selection passed 2 rows; this is not a full-run verdict"
                    assertNoFullRunVerdict output
            , testCase "an exact row dispatches one variant of one case" $ do
                rows <- newIORef []
                opened <- newIORef False
                withDispatchProject (recordingSuite dispatchCases (const AssertionPass) rows opened) $ \run _ -> do
                    (result, output) <- run ["test", "run", "--variant", "alternate", "gamma"]
                    result @?= Right ()
                    readIORef rows >>= (@?= [("alternate", "gamma")])
                    assertOutputHas output "test run: diagnostic selection (1 rows): [alternate] gamma; not a full-run verdict"
                    assertNoFullRunVerdict output
            , testCase "an aggregate without a gate is refused before any config is read or resource acquired" $ withIsolatedHarnessState $ do
                projectName <- executableProjectName
                testPath <- Schema.siblingTestConfigPath projectName
                stateRoot <- getCurrentDirectory
                rows <- newIORef []
                opened <- newIORef False
                let spec = specWithHarnessContext stateRoot projectName (recordingSuite dispatchCases (const AssertionPass) rows opened) (pure ()) []
                    refusal = "test run: the whole matrix needs a declared phase gate; pass --gate GATE-ID, or give a case id for a diagnostic run"
                doesFileExist testPath >>= \present -> when present (removeFile testPath)
                -- No test config exists yet: a refusal that read it first would name the missing file instead.
                (early, earlyOutput) <- captureCLIExitOutput (withArgs ["test", "run", "all"] (runHostBootstrapCLI spec))
                early @?= Left (ExitFailure 1)
                assertOutputHas earlyOutput refusal
                assertBool ("the refusal read the test config first: " ++ T.unpack earlyOutput) (not ("test run: missing" `T.isInfixOf` earlyOutput))
                ( do
                        initialized <- try (withArgs ["test", "init"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                        initialized @?= Right ()
                        before <- snapshotTree stateRoot
                        (result, output) <- captureCLIExitOutput (withArgs ["test", "run", "all"] (runHostBootstrapCLI spec))
                        result @?= Left (ExitFailure 1)
                        assertOutputHas output refusal
                        assertNothingAcquired rows opened output
                        snapshotTree stateRoot >>= (@?= before)
                    )
                    `finally` removeFile testPath
            , testCase "no ambient setting, wrapper or earlier run authorizes an aggregate" $ do
                rows <- newIORef []
                opened <- newIORef False
                -- The argv forwarder is all a wrapper can be: it passes arguments, never a declaration.
                withDispatchProject (recordingSuite dispatchCases (const AssertionPass) rows opened) $ \forwardArgv stateRoot -> do
                    let refusal = "test run: the whole matrix needs a declared phase gate"
                    before <- snapshotTree stateRoot
                    (ambient, ambientOutput) <-
                        withEnvironmentBindings
                            [("HOSTBOOTSTRAP_TEST_ALL", "1"), ("CI", "true")]
                            (forwardArgv ["test", "run", "all"])
                    ambient @?= Left (ExitFailure 1)
                    assertOutputHas ambientOutput refusal
                    assertNothingAcquired rows opened ambientOutput
                    snapshotTree stateRoot >>= (@?= before)
                    -- A gated run is a different request; it grants nothing to the next bare one.
                    (gated, gatedOutput) <- forwardArgv Fixture.fixtureFullRunArgs
                    gated @?= Right ()
                    assertOutputHas gatedOutput "test run: full-run verdict: gate fixture-gate passed all 6 expected rows"
                    writeIORef rows []
                    writeIORef opened False
                    (later, laterOutput) <- forwardArgv ["test", "run", "all"]
                    later @?= Left (ExitFailure 1)
                    assertOutputHas laterOutput refusal
                    assertNothingAcquired rows opened laterOutput
            , testCase "contradictory and undeclared requests are refused with nothing acquired" $ do
                rows <- newIORef []
                opened <- newIORef False
                withDispatchProject (recordingSuite dispatchCases (const AssertionPass) rows opened) $ \run stateRoot -> do
                    before <- snapshotTree stateRoot
                    forM_
                        [
                            ( ["test", "run", "--variant", "default", "all"]
                            , "test run: --variant selects one row of one case and cannot be combined with the whole matrix"
                            )
                        ,
                            ( ["test", "run", "--gate", "fixture-gate", "beta"]
                            , "test run: --gate authorizes only the whole matrix; drop it to run one case"
                            )
                        ,
                            ( ["test", "run", "--gate", "no-such-gate", "all"]
                            , "test run: gate no-such-gate is not declared by this project; declared gates: fixture-gate, fixture-stale-gate, fixture-narrow-gate"
                            )
                        ,
                            ( ["test", "run", "--variant", "no-such-variant", "beta"]
                            , "test run: unknown variant \"no-such-variant\"; available: default, alternate"
                            )
                        ,
                            ( ["test", "run", "no-such-case"]
                            , "unknown test case \"no-such-case\"; available: alpha, beta, gamma, all"
                            )
                        ,
                            ( ["test", "run", "--gate", "bad/gate", "all"]
                            , "option --gate: "
                            )
                        ]
                        $ \(args, expected) -> do
                            (result, output) <- run args
                            result @?= Left (ExitFailure 1)
                            assertOutputHas output expected
                            assertNothingAcquired rows opened output
                    snapshotTree stateRoot >>= (@?= before)
            , testCase "a stale or narrow roster is refused naming the missing and the unlisted cases" $ do
                rows <- newIORef []
                opened <- newIORef False
                withDispatchProject (recordingSuite dispatchCases (const AssertionPass) rows opened) $ \run stateRoot -> do
                    before <- snapshotTree stateRoot
                    forM_
                        [
                            ( ["test", "run", "--gate", "fixture-stale-gate", "all"]
                            , "test run: gate fixture-stale-gate names cases this binary does not register: ghost"
                            )
                        ,
                            ( ["test", "run", "--gate", "fixture-narrow-gate", "all"]
                            , "test run: gate fixture-narrow-gate omits registered cases: gamma"
                            )
                        ]
                        $ \(args, expected) -> do
                            (result, output) <- run args
                            result @?= Left (ExitFailure 1)
                            assertOutputHas output expected
                            assertNothingAcquired rows opened output
                    snapshotTree stateRoot >>= (@?= before)
            , testCase "an admitted gate reports its roster before acquiring resources and runs every row" $ do
                let planLines =
                        [ "test run: gate fixture-gate admits the full selection"
                        , "test run: expected cases (3): alpha, beta, gamma"
                        , "test run: variants (2): default, alternate; rows: 6"
                        , "test run: prerequisites: a sibling test config"
                        , "test run: cost: in-process fixture run"
                        ]
                rows <- newIORef []
                opened <- newIORef False
                withDispatchProject (recordingSuite dispatchCases (const AssertionPass) rows opened) $ \run _ -> do
                    (result, output) <- run Fixture.fixtureFullRunArgs
                    result @?= Right ()
                    let (beforeProbe, fromProbe) = T.breakOn "safety-probe-reached" output
                    assertBool ("the safety probe never ran: " ++ T.unpack output) (not (T.null fromProbe))
                    assertBool
                        ("the roster was not printed before the safety probe: " ++ T.unpack output)
                        (T.unlines planLines `T.isInfixOf` beforeProbe)
                    readIORef rows >>= (@?= dispatchFullRows dispatchCases)
                    -- The verdict follows the report card: its last row is already printed when the verdict is.
                    let (beforeVerdict, fromVerdict) = T.breakOn "test run: full-run verdict:" output
                    T.takeWhile (/= '\n') fromVerdict @?= "test run: full-run verdict: gate fixture-gate passed all 6 expected rows"
                    assertBool ("the verdict came before the last report row: " ++ T.unpack output) ("[alternate] gamma" `T.isInfixOf` beforeVerdict)
                -- A refused safety probe still reports what it was asked to run, records nothing, and issues no verdict.
                refusedRows <- newIORef []
                refusedOpened <- newIORef False
                withDispatchProject (refusingSafety (recordingSuite dispatchCases (const AssertionPass) refusedRows refusedOpened)) $ \run _ -> do
                    (result, output) <- run Fixture.fixtureFullRunArgs
                    result @?= Left (ExitFailure 1)
                    assertOutputHas output (T.unlines planLines)
                    assertNoFullRunVerdict output
                    readIORef refusedRows >>= (@?= [])
                    readIORef refusedOpened >>= (@?= False)
            , testCase "a repair sweep of exact selections never issues a full-run verdict" $ do
                rows <- newIORef []
                opened <- newIORef False
                -- The fixture also declares a stale gate and a narrow gate; neither blocks a diagnostic run.
                withDispatchProject (recordingSuite dispatchCases (const AssertionPass) rows opened) $ \run _ -> do
                    outputs <-
                        mapM
                            ( \name -> do
                                (result, output) <- run ["test", "run", T.unpack name]
                                result @?= Right ()
                                pure output
                            )
                            dispatchCases
                    -- Together the exact runs touched every row of the matrix, yet none speaks for the gate.
                    swept <- readIORef rows
                    sort swept @?= sort (dispatchFullRows dispatchCases)
                    forM_ outputs $ \output -> do
                        assertOutputHas output "this is not a full-run verdict"
                        assertNoFullRunVerdict output
                    -- Only a run under the gate speaks for the gate.
                    (gated, gatedOutput) <- run Fixture.fixtureFullRunArgs
                    gated @?= Right ()
                    assertOutputHas gatedOutput "test run: full-run verdict: gate fixture-gate passed all 6 expected rows"
            , testCase "a failing row withholds the full-run verdict and an exact rerun isolates it" $ do
                rows <- newIORef []
                opened <- newIORef False
                let seeded row = if row == ("alternate", "beta") then AssertionFail "seeded failure" else AssertionPass
                withDispatchProject (recordingSuite dispatchCases seeded rows opened) $ \run _ -> do
                    (full, fullOutput) <- run Fixture.fixtureFullRunArgs
                    full @?= Left (ExitFailure 1)
                    assertOutputHas fullOutput "test run: gate fixture-gate admits the full selection"
                    assertOutputHas fullOutput "test: one or more cases failed"
                    assertNoFullRunVerdict fullOutput
                    -- Every row ran; the one failing row is what withholds the verdict.
                    readIORef rows >>= (@?= dispatchFullRows dispatchCases)
                    writeIORef rows []
                    (rerun, rerunOutput) <- run ["test", "run", "--variant", "alternate", "beta"]
                    rerun @?= Left (ExitFailure 1)
                    readIORef rows >>= (@?= [("alternate", "beta")])
                    assertNoFullRunVerdict rerunOutput
                    writeIORef rows []
                    (control, _) <- run ["test", "run", "--variant", "default", "beta"]
                    control @?= Right ()
                    readIORef rows >>= (@?= [("default", "beta")])
            , testCase "an exact selection of the only case runs the same rows but issues no full-run verdict" $ do
                rows <- newIORef []
                opened <- newIORef False
                withDispatchProject (recordingSuite ["ok"] (const AssertionPass) rows opened) $ \run _ -> do
                    (exact, exactOutput) <- run ["test", "run", "ok"]
                    exact @?= Right ()
                    exactRows <- readIORef rows
                    writeIORef rows []
                    (gated, gatedOutput) <- run Fixture.fixtureFullRunArgs
                    gated @?= Right ()
                    gatedRows <- readIORef rows
                    exactRows @?= dispatchFullRows ["ok"]
                    gatedRows @?= exactRows
                    assertNoFullRunVerdict exactOutput
                    assertOutputHas gatedOutput "test run: full-run verdict: gate fixture-gate passed all 2 expected rows"
            , testCase "the resolver admits exactly what the refusal table says" $ do
                let matrix = dispatchMatrix ["default", "alternate"] [("alpha", ["default", "alternate"]), ("beta", ["default"])]
                    declared =
                        Right
                            [ dispatchDeclaration "p-full" ["alpha", "beta"] [] "cheap"
                            , dispatchDeclaration "p-stale" ["alpha", "ghost"] [] "cheap"
                            , dispatchDeclaration "p-narrow" ["alpha"] [] "cheap"
                            , dispatchDeclaration "p-reordered" ["beta", "alpha"] [] "cheap"
                            ]
                    rowsOf declarations selection gate variant =
                        dispatchRows (dispatchAdmit matrix declarations selection gate variant)
                    alpha = fixtureCaseId "alpha"
                    beta = fixtureCaseId "beta"
                    defaultVariant = dispatchVariantId "default"
                    alternateVariant = dispatchVariantId "alternate"
                -- An exact selection reads argv and the registry, never the declarations.
                rowsOf declared "alpha" Nothing Nothing @?= Right [("default", ["alpha"]), ("alternate", ["alpha"])]
                rowsOf declared "beta" Nothing Nothing @?= Right [("default", ["beta"])]
                rowsOf declared "alpha" Nothing (Just "alternate") @?= Right [("alternate", ["alpha"])]
                rowsOf declared "beta" Nothing (Just "alternate") @?= Left (RowNotRegistered alternateVariant [defaultVariant])
                rowsOf declared "alpha" Nothing (Just "elsewhere")
                    @?= Left (UnknownVariant (dispatchVariantId "elsewhere") [defaultVariant, alternateVariant])
                rowsOf declared "nope" Nothing Nothing @?= Left (UnknownCase (fixtureCaseId "nope") [alpha, beta])
                rowsOf declared "nope" Nothing (Just "elsewhere") @?= Left (UnknownCase (fixtureCaseId "nope") [alpha, beta])
                rowsOf (Left BlankCost) "beta" Nothing Nothing @?= Right [("default", ["beta"])]
                -- The shape of argv decides the first refusals.
                rowsOf declared "all" Nothing Nothing @?= Left AggregateWithoutGate
                rowsOf declared "all" (Just "p-full") (Just "default") @?= Left VariantWithAggregate
                rowsOf declared "all" Nothing (Just "default") @?= Left VariantWithAggregate
                rowsOf declared "alpha" (Just "p-full") Nothing @?= Left GateWithExactCase
                rowsOf declared "alpha" (Just "p-full") (Just "default") @?= Left GateWithExactCase
                -- The whole matrix needs a declared gate whose roster is the registry.
                rowsOf declared "all" (Just "p-full") Nothing @?= Right [("default", ["alpha", "beta"]), ("alternate", ["alpha"])]
                rowsOf declared "all" (Just "p-stale") Nothing
                    @?= Left (RosterCasesNotCompiled (dispatchGateId "p-stale") (fixtureCaseId "ghost" NonEmpty.:| []))
                rowsOf declared "all" (Just "p-narrow") Nothing
                    @?= Left (CompiledCasesNotInRoster (dispatchGateId "p-narrow") (beta NonEmpty.:| []))
                rowsOf declared "all" (Just "p-reordered") Nothing @?= Left (RosterOrderDiffers (dispatchGateId "p-reordered"))
                rowsOf declared "all" (Just "p-absent") Nothing
                    @?= Left (GateNotDeclared (dispatchGateId "p-absent") (map dispatchGateId ["p-full", "p-stale", "p-narrow", "p-reordered"]))
                rowsOf (Right []) "all" (Just "p-absent") Nothing @?= Left (GateNotDeclared (dispatchGateId "p-absent") [])
                rowsOf (Right [dispatchDeclaration "p-full" ["alpha", "beta"] [] "cheap", dispatchDeclaration "p-full" ["alpha"] [] "dear"]) "all" (Just "p-full") Nothing
                    @?= Left (GateDeclaredTwice (dispatchGateId "p-full"))
                rowsOf (Left BlankCost) "all" (Just "p-full") Nothing @?= Left (InvalidDeclaration BlankCost)
                -- A reviewed declaration is validated where it is built.
                mkFullSelection "p-full" [] [] "cheap" @?= Left EmptyRoster
                mkFullSelection "all" ["alpha"] [] "cheap" @?= Left (InvalidGate (ReservedCaseId "all"))
                mkFullSelection "p-full" ["bad/case"] [] "cheap" @?= Left (InvalidRosterCase (InvalidCaseId "bad/case"))
                mkFullSelection "p-full" ["alpha", "beta", "alpha"] [] "cheap" @?= Left (DuplicateRosterCase alpha)
                mkFullSelection "p-full" ["alpha"] [] "  " @?= Left BlankCost
                -- Every refusal states its own cause.
                let refusals =
                        [
                            ( AggregateWithoutGate
                            , "test run: the whole matrix needs a declared phase gate; pass --gate GATE-ID, or give a case id for a diagnostic run"
                            )
                        ,
                            ( VariantWithAggregate
                            , "test run: --variant selects one row of one case and cannot be combined with the whole matrix"
                            )
                        , (GateWithExactCase, "test run: --gate authorizes only the whole matrix; drop it to run one case")
                        , (UnknownCase (fixtureCaseId "nope") [alpha, beta], "unknown test case \"nope\"; available: alpha, beta, all")
                        , (SelectionRefused EmptyCaseRegistry, "test run: invalid test-matrix selection: EmptyCaseRegistry")
                        , (UnknownVariant alternateVariant [defaultVariant], "test run: unknown variant \"alternate\"; available: default")
                        ,
                            ( RowNotRegistered alternateVariant [defaultVariant]
                            , "test run: the selected case has no row under variant \"alternate\"; it runs under: default"
                            )
                        , (InvalidDeclaration BlankCost, "test run: invalid gate declaration: BlankCost")
                        ,
                            ( GateNotDeclared (dispatchGateId "p-absent") []
                            , "test run: gate p-absent is not declared by this project; this project declares no phase gates"
                            )
                        ,
                            ( GateNotDeclared (dispatchGateId "p-absent") (map dispatchGateId ["p-full", "p-stale"])
                            , "test run: gate p-absent is not declared by this project; declared gates: p-full, p-stale"
                            )
                        , (GateDeclaredTwice (dispatchGateId "p-full"), "test run: gate p-full is declared more than once")
                        ,
                            ( RosterCasesNotCompiled (dispatchGateId "p-stale") (fixtureCaseId "ghost" NonEmpty.:| [fixtureCaseId "phantom"])
                            , "test run: gate p-stale names cases this binary does not register: ghost, phantom"
                            )
                        ,
                            ( CompiledCasesNotInRoster (dispatchGateId "p-narrow") (beta NonEmpty.:| [])
                            , "test run: gate p-narrow omits registered cases: beta"
                            )
                        ,
                            ( RosterOrderDiffers (dispatchGateId "p-reordered")
                            , "test run: gate p-reordered lists the registered cases in another order than the registry runs them"
                            )
                        ]
                forM_ refusals $ \(refusal, expected) -> renderRunRefusal refusal @?= expected
            , testCase "the verdict never lets a diagnostic plan pass as a full run" $ do
                let matrix = dispatchMatrix ["default", "alternate"] [("alpha", ["default", "alternate"]), ("beta", ["default"])]
                    declared =
                        Right
                            [ dispatchDeclaration "p-full" ["alpha", "beta"] ["a sibling test config", "a pulled base image"] "about ten minutes"
                            , dispatchDeclaration "p-bare" ["alpha", "beta"] [] "cheap"
                            ]
                    admitted gate selection =
                        either (assertFailure . show) pure (dispatchAdmit matrix declared selection gate Nothing)
                    passing labels = Report [(label, Pass) | label <- labels]
                    wholeLabels = ["[default] alpha", "[default] beta", "[alternate] alpha"]
                    alphaLabels = ["[default] alpha", "[alternate] alpha"]
                    full = dispatchGateId "p-full"
                fullPlan <- admitted (Just "p-full") "all"
                barePlan <- admitted (Just "p-bare") "all"
                alphaPlan <- admitted Nothing "alpha"
                -- The plan is printed before anything is acquired, and says what kind of run it is.
                renderRunPlan fullPlan
                    @?= [ "test run: gate p-full admits the full selection"
                        , "test run: expected cases (2): alpha, beta"
                        , "test run: variants (2): default, alternate; rows: 3"
                        , "test run: prerequisites: a sibling test config; a pulled base image"
                        , "test run: cost: about ten minutes"
                        ]
                renderRunPlan barePlan
                    @?= [ "test run: gate p-bare admits the full selection"
                        , "test run: expected cases (2): alpha, beta"
                        , "test run: variants (2): default, alternate; rows: 3"
                        , "test run: prerequisites: none declared"
                        , "test run: cost: cheap"
                        ]
                renderRunPlan alphaPlan
                    @?= ["test run: diagnostic selection (2 rows): [default] alpha, [alternate] alpha; not a full-run verdict"]
                -- Both kinds of plan judge a report by the same facts: failure first, then the exact rows.
                forM_ [(fullPlan, wholeLabels, FullRunPassed full 3), (alphaPlan, alphaLabels, SelectionPassed 2)] $ \(plan, labels, passed) -> do
                    runVerdict plan (passing labels) @?= passed
                    runVerdict plan (passing (reverse labels)) @?= passed
                    runVerdict plan (Report [(label, if label == "[default] alpha" then Fail "seeded failure" else Pass) | label <- labels]) @?= CasesFailed
                    runVerdict plan (passing (take (length labels - 1) labels)) @?= RowsDiffer ["[alternate] alpha"] []
                    runVerdict plan (passing (labels <> ["[default] stray"])) @?= RowsDiffer [] ["[default] stray"]
                    runVerdict plan (passing (labels <> ["[default] alpha"])) @?= RowsDiffer [] ["[default] alpha"]
                    runVerdict plan (passing []) @?= RowsDiffer labels []
                    runVerdict plan (Report [("[default] elsewhere", Fail "seeded failure")]) @?= CasesFailed
                -- A report for the other plan cannot promote a selection or demote the gate.
                runVerdict alphaPlan (passing wholeLabels) @?= RowsDiffer [] ["[default] beta"]
                runVerdict fullPlan (passing alphaLabels) @?= RowsDiffer ["[default] beta"] []
                -- The same rows under either plan: the verdict follows the request, not the row set.
                let onlyMatrix = dispatchMatrix ["default"] [("only", ["default"])]
                    onlyDeclared = Right [dispatchDeclaration "p-only" ["only"] [] "cheap"]
                    onlyReport = passing ["[default] only"]
                onlyFull <- either (assertFailure . show) pure (dispatchAdmit onlyMatrix onlyDeclared "all" (Just "p-only") Nothing)
                onlyExact <- either (assertFailure . show) pure (dispatchAdmit onlyMatrix onlyDeclared "only" Nothing Nothing)
                runVerdict onlyFull onlyReport @?= FullRunPassed (dispatchGateId "p-only") 1
                runVerdict onlyExact onlyReport @?= SelectionPassed 1
                -- The process fails for exactly the verdicts that withhold a pass, including a report whose rows differ.
                map verdictFails [CasesFailed, RowsDiffer [] [], FullRunPassed full 1, SelectionPassed 1] @?= [True, True, False, False]
                -- Each verdict renders its own sentence.
                renderRunVerdict (FullRunPassed full 6) @?= "test run: full-run verdict: gate p-full passed all 6 expected rows"
                renderRunVerdict (SelectionPassed 2) @?= "test run: diagnostic selection passed 2 rows; this is not a full-run verdict"
                renderRunVerdict CasesFailed @?= "test: one or more cases failed"
                renderRunVerdict (RowsDiffer ["[default] beta"] [])
                    @?= "test run: the report rows do not match the plan; missing: [default] beta; unexpected: none"
                renderRunVerdict (RowsDiffer [] ["[default] stray", "[default] other"])
                    @?= "test run: the report rows do not match the plan; missing: none; unexpected: [default] stray, [default] other"
            , testCase "the test command routes through admission and the plan in order" $ do
                cwd <- getCurrentDirectory
                repoRoot <- findRepoRoot cwd >>= maybe (assertFailure ("could not locate repo root from " ++ cwd)) pure
                let packageRoot = repoRoot </> "core" </> "hostbootstrap-core"
                description <- SourceGuard.readPackageDescription
                commandPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Command"
                command <- TIO.readFile commandPath
                let route = "either (die . renderRunRefusal) runTestRun (mkRunRequest selector gate variant)"
                    ending = "defaultInitArgs :: InitArgs"
                    fromRun = snd (T.breakOn "runTestRun selector = do" command)
                    runSlice = T.unwords (T.words (fst (T.breakOn ending fromRun)))
                    appearsBefore earlier later =
                        case T.breakOn earlier runSlice of
                            (_, rest)
                                | T.null rest -> False
                                | otherwise -> later `T.isInfixOf` T.drop (T.length earlier) rest
                    admission = "admitRun selector declarations matrix"
                    report = "mapM_ putStrLn (renderRunPlan admittedPlan)"
                assertBool "could not isolate the test run body" (not (T.null runSlice) && ending `T.isInfixOf` fromRun)
                -- The only route to the interpreter is the argv admission, and it is used once.
                SourceGuard.countHaskellTokenSequence (SourceGuard.haskellTokens route) (T.unpack command) @?= 1
                SourceGuard.countHaskellIdentifier "runTestRun" (T.unpack command) @?= 2
                T.count admission runSlice @?= 1
                T.count report runSlice @?= 1
                -- The verdict alone decides whether the process fails, so no verdict can default to success.
                T.count "(if verdictFails verdict then die else putStrLn) (renderRunVerdict verdict)" runSlice @?= 1
                assertBool "admission must precede the printed plan" (appearsBefore admission report)
                mapM_
                    (\acquisition -> assertBool ("the printed plan must precede " ++ T.unpack acquisition) (appearsBefore report acquisition))
                    ["siblingDirectory <-", "withCanonicalProjectRoot", "runSuiteSelection"]
            ]
        , testCase "service run verifies activation and dispatches exactly its signed program variant" $ do
            webRan <- newIORef False
            acceleratorRan <- newIORef False
            withVerifiedServiceRuntime "accelerator" [("web", writeIORef webRan True), ("accelerator", writeIORef acceleratorRan True)] $ \spec ->
                withArgs ["service", "run"] (runHostBootstrapCLI spec)
            readIORef webRan >>= (@?= False)
            readIORef acceleratorRan >>= (@?= True)
        , testCase "service run refuses an empty Kubernetes UID before revision files" $
            assertMeasuredServiceInstanceRefused
                [ ("HOSTBOOTSTRAP_POD_UID", Just "")
                , ("HOSTBOOTSTRAP_CONTAINER_RESTART_COUNT", Just "0")
                , ("HOSTBOOTSTRAP_SERVICE_INVOCATION_NONCE", Nothing)
                ]
                "service run: activation: the measured Kubernetes pod UID is empty\n"
        , testCase "service run refuses an empty host nonce before revision files" $
            assertMeasuredServiceInstanceRefused
                [ ("HOSTBOOTSTRAP_POD_UID", Nothing)
                , ("HOSTBOOTSTRAP_CONTAINER_RESTART_COUNT", Nothing)
                , ("HOSTBOOTSTRAP_SERVICE_INVOCATION_NONCE", Just "")
                ]
                "service run: activation: the measured host invocation nonce is empty\n"
        , testCase "service run rejects a legacy positional variant" $
            withServiceProjectConfig $ do
                let spec = specWithServices (Just "web") [("web", pure ())]
                result <-
                    try (withArgs ["service", "run", "web"] (runHostBootstrapCLI spec)) ::
                        IO (Either ExitCode ())
                result @?= Left (ExitFailure 1)
        , testCase "service run refuses an activation naming a service the registry does not hold" $
            serviceRunSelfRefusal "ghost" [("web", pure ())] "activation selects unknown service ghost"
        , testCase "service run refuses an empty registry" $
            serviceRunRefusal "accelerator" [("accelerator", pure ())] (specWithServices Nothing []) "does not match finalized registry"
        , testCase "service run refuses a registry whose finalized spec differs from the signed one" $
            serviceRunRefusal "accelerator" [("accelerator", pure ())] (specWithServices (Just "accelerator") [("accelerator", pure ()), ("extra", pure ())]) "does not match finalized registry"
        , testCase "service run refuses each missing platform coordinate" $
            mapM_
                (\name -> serviceRunCoordinateRefusal [(name, Nothing)] ("service run: missing platform runtime coordinate " <> T.pack name <> "\n"))
                ["HOSTBOOTSTRAP_SERVICE_ACTIVATION", "HOSTBOOTSTRAP_ACTIVATION_KEY", "HOSTBOOTSTRAP_AUTHORITY_STORE", "HOSTBOOTSTRAP_SERVICE_DURABLE_ROOT"]
        , testCase "service run refuses each relative platform coordinate" $
            mapM_
                (\name -> serviceRunCoordinateRefusal [(name, Just "relative/path")] ("service run: " <> T.pack name <> " must be an absolute path\n"))
                ["HOSTBOOTSTRAP_SERVICE_ACTIVATION", "HOSTBOOTSTRAP_ACTIVATION_KEY", "HOSTBOOTSTRAP_AUTHORITY_STORE", "HOSTBOOTSTRAP_SERVICE_DURABLE_ROOT"]
        , testCase "the fixed service surface has no down command" $ do
            (result, diagnostic) <-
                captureCLIExitStderr (withArgs ["service", "down"] (runHostBootstrapCLI (specWithServices Nothing [("web", pure ())])))
            result @?= Left (ExitFailure 1)
            assertBool ("the parser rejects the verb, saw " ++ T.unpack diagnostic) ("Invalid argument `down'" `T.isInfixOf` diagnostic)
            help <- schemaFixtureOutput "service-help"
            let verbs =
                    concatMap (map T.unpack . take 1 . T.words)
                        . filter (\line -> "  " `T.isPrefixOf` line && not (" " `T.isPrefixOf` T.drop 2 line))
                        . takeWhile (not . T.null . T.strip)
                        . drop 1
                        . dropWhile (not . ("Available commands:" `T.isInfixOf`))
                        $ T.lines help
            verbs @?= ["init", "schema", "run"]
        , testCase "context render fails fast on an unknown artifact" $ do
            result <-
                try (withArgs ["context", "render", "--artifact", "missing"] (runHostBootstrapCLI (specWith passingSuite (pure ()) []))) ::
                    IO (Either ExitCode ())
            result @?= Left (ExitFailure 1)
        , testCase "context render sees project artifacts from the spec" $ do
            let budgetCodec = requireCodecWitness "CLISpec.Budget" (autoCodecWitness @V.Budget)
                arts = [artifactOf "localBudget" budgetCodec (V.Budget 1 2 3)]
            result <-
                try (withArgs ["context", "render", "--artifact", "localBudget"] (runHostBootstrapCLI (specWith passingSuite (pure ()) arts))) ::
                    IO (Either ExitCode ())
            result @?= Right ()
        , testCase "project up --dry-run renders the exact plan and leaves the protected store byte-identical" $
            withIsolatedProjectConfig $ \paths -> do
                let marker = isolatedCanonicalRoot paths </> "dry-run-effect"
                    markerVariable = "HOSTBOOTSTRAP_CLI_DRY_RUN_MARKER"
                before <- readProtectedStoreImage (isolatedStoreRoot paths)
                previous <- lookupEnv markerVariable
                output <-
                    (setEnv markerVariable marker >> schemaFixtureOutput "project-dry-run")
                        `finally` maybe (unsetEnv markerVariable) (setEnv markerVariable) previous
                output @?= "1. [host-orchestrator-0] deploy-vm — launch the VM\n"
                doesPathExist marker >>= (@?= False)
                -- No Production mode, lease, invocation or profile slot is taken.
                readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= before)
                -- So the preview blocks nothing: a real Production lifecycle follows.
                let releasingChain :: FixtureFragment
                    releasingChain _ _ =
                        [ reversedBy
                            (\_ _ -> pure TeardownReleased)
                            (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                        ]
                    spec = finalized (addSteps releasingChain (builderWith passingSuite (pure ()) []))
                (destroyFirst, destroyDiagnostic) <- captureCLIExitStderr (withArgs ["project", "destroy"] (runHostBootstrapCLI spec))
                assertBool
                    ("destroy after a preview is not refused for an unbindable lease: " <> T.unpack destroyDiagnostic)
                    (not ("ModeLeaseNotBindable" `T.isInfixOf` destroyDiagnostic))
                assertBool
                    ("destroy after a preview names no held mode: " <> show destroyFirst <> " " <> T.unpack destroyDiagnostic)
                    (not ("ModeHeldByAnother" `T.isInfixOf` destroyDiagnostic))
                up <- try (withArgs ["project", "up"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                up @?= Right ()
        , testCase "project up --dry-run after destroy leaves the closed invocation and terminal receipt byte-identical" $
            withIsolatedProjectConfig $ \paths -> do
                let releasingChain :: FixtureFragment
                    releasingChain _ _ =
                        [ reversedBy
                            (\_ _ -> pure TeardownReleased)
                            (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                        ]
                    spec = finalized (addSteps releasingChain (builderWith passingSuite (pure ()) []))
                up <- try (withArgs ["project", "up"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                up @?= Right ()
                destroyed <- try (withArgs ["project", "destroy"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                destroyed @?= Right ()
                closed <- readProtectedStoreImage (isolatedStoreRoot paths)
                -- The closed Up and Destroy invocations.
                assertRecordCount "invocation." 2 closed
                (previewed, output) <- captureCLIExitOutput (withArgs ["project", "up", "--dry-run"] (runHostBootstrapCLI spec))
                previewed @?= Left ExitSuccess
                output @?= "1. [host-orchestrator-0] deploy-vm — launch the VM\n"
                -- No closed invocation is re-armed: every record, including the
                -- terminal Destroy receipt and the closed journal, is unchanged.
                readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= closed)
        , testCase "project down on a never-brought-up project names the absent Production mode, not a reverse intent" $
            withIsolatedProjectConfig $ \paths -> do
                let spec = finalized (builderWith passingSuite (pure ()) [])
                (result, diagnostic) <- captureCLIExitStderr (withArgs ["project", "down"] (runHostBootstrapCLI spec))
                result @?= Left (ExitFailure 1)
                assertBool ("the refusal names the absent Production mode: " <> T.unpack diagnostic) ("observed absent" `T.isInfixOf` diagnostic)
                assertBool "the refusal does not claim a reverse intent" (not ("reverse-root intent" `T.isInfixOf` diagnostic))
                image <- readProtectedStoreImage (isolatedStoreRoot paths)
                assertRecordCount "reverse-root." 0 image
        , testCase "project down reports contended liveness while an in-process holder owns the lock file" $
            withIsolatedProjectConfig $ \paths -> do
                observed <- newIORef ([] :: [TeardownAction])
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            (\_ action -> modifyIORef' observed (action :) >> pure TeardownReleased)
                            (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = captureCLIExitStderr (withArgs ["project", verb] (runHostBootstrapCLI spec))
                _ <- run "up"
                before <- readProtectedStoreImage (isolatedStoreRoot paths)
                livenessName <- either (assertFailure . show) pure (mkRecordName (isolatedProjectName paths))
                store <- openProtectedStore (isolatedStoreRoot paths) >>= either (assertFailure . show) pure
                held <- withRunLiveness store livenessName $ run "down"
                (result, diagnostic) <- either (assertFailure . show) (maybe (assertFailure "the test holder was refused its own liveness") pure) held
                result @?= Left (ExitFailure 1)
                assertBool ("the refusal is contended liveness: " <> T.unpack diagnostic) ("SnapshotLivenessContended" `T.isInfixOf` diagnostic)
                readIORef observed >>= (@?= [])
                readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= before)
        , testCase "project down reports contended liveness while a peer process holds the lock and writes no reverse-root row" $
            withIsolatedProjectConfig $ \paths -> do
                observed <- newIORef ([] :: [TeardownAction])
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            (\_ action -> modifyIORef' observed (action :) >> pure TeardownReleased)
                            (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = captureCLIExitStderr (withArgs ["project", verb] (runHostBootstrapCLI spec))
                _ <- run "up"
                before <- readProtectedStoreImage (isolatedStoreRoot paths)
                self <- getExecutablePath
                (Just peerInput, Just peerOutput, _, peer) <-
                    createProcess
                        (proc self ["--hostbootstrap-liveness-hold-probe", isolatedStoreRoot paths, T.unpack (isolatedProjectName paths)])
                            { std_in = CreatePipe
                            , std_out = CreatePipe
                            }
                (result, diagnostic) <-
                    ( do
                        announced <- hGetLine peerOutput
                        announced @?= "held"
                        run "down"
                    )
                        `finally` hClose peerInput
                _ <- waitForProcess peer
                result @?= Left (ExitFailure 1)
                assertBool ("the refusal is contended liveness: " <> T.unpack diagnostic) ("SnapshotLivenessContended" `T.isInfixOf` diagnostic)
                readIORef observed >>= (@?= [])
                readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= before)
        , testCase "project down reports a liveness store failure and writes no reverse-root row" $
            withIsolatedProjectConfig $ \paths -> do
                observed <- newIORef ([] :: [TeardownAction])
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            (\_ action -> modifyIORef' observed (action :) >> pure TeardownReleased)
                            (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = captureCLIExitStderr (withArgs ["project", verb] (runHostBootstrapCLI spec))
                _ <- run "up"
                before <- readProtectedStoreImage (isolatedStoreRoot paths)
                livenessName <- either (assertFailure . show) pure (mkRecordName (isolatedProjectName paths))
                -- A directory where the lock file belongs cannot be opened as a lock.
                createDirectoryIfMissing True (isolatedStoreRoot paths </> "liveness" </> T.unpack livenessName <> ".lock")
                (result, diagnostic) <- run "down"
                result @?= Left (ExitFailure 1)
                assertBool ("the refusal is the liveness store failure: " <> T.unpack diagnostic) ("SnapshotLivenessFailure" `T.isInfixOf` diagnostic)
                readIORef observed >>= (@?= [])
                readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= before)
        , testCase "project up safety refusal skips automatic project teardown" $
            forM_ [False, True] $ \safety ->
                withIsolatedProjectConfig $ \_paths -> do
                    teardownCalls <- newIORef (0 :: Int)
                    forwardCalls <- newIORef (0 :: Int)
                    let frame = StepFrame "host-orchestrator-0" "metal"
                        refusingChain :: FixtureFragment
                        refusingChain _ _ =
                            [ reversedBy
                                (\_ _ -> modifyIORef' teardownCalls (+ 1) >> pure TeardownReleased)
                                ( projectStep
                                    (fixtureProjectStepId "safety-acquired")
                                    ProjectManagedReverse
                                    "acquire"
                                    frame
                                    (\_ -> modifyIORef' forwardCalls (+ 1) >> pure StepChanged)
                                )
                            , projectStep (fixtureProjectStepId "safety-refusal") ProjectManagedReverse "probe ownership" frame $ \_ -> do
                                modifyIORef' forwardCalls (+ 1)
                                if safety
                                    then throwIO (SafetyRefusal "pre-existing state")
                                    else pure (StepConflict "ready" "failed" "ordinary fixture failure")
                            ]
                        spec = finalized (addSteps refusingChain (builderWith passingSuite (pure ()) []))
                    (result, diagnostic) <- captureCLIExitStderr (withArgs ["project", "up"] (runHostBootstrapCLI spec))
                    result @?= Left (ExitFailure 1)
                    readIORef forwardCalls >>= (@?= 2)
                    readIORef teardownCalls >>= (@?= if safety then 0 else 1)
                    if safety
                        then assertBool (T.unpack diagnostic) ("HOSTBOOTSTRAP_SAFETY_REFUSAL" `T.isInfixOf` diagnostic)
                        else assertBool (T.unpack diagnostic) ("ordinary fixture failure" `T.isInfixOf` diagnostic)
        , testCase "fresh project up persists and binds one exact plan before its first effect" $
            withIsolatedProjectConfig $ \paths -> do
                effects <- newIORef (0 :: Int)
                atEffect <- newIORef Nothing
                let observingChain :: FixtureFragment
                    observingChain _ _ =
                        [ projectStep
                            (fixtureProjectStepId "fresh-admission")
                            ProjectManagedReverse
                            "observe fresh admission"
                            (StepFrame "host-orchestrator-0" "metal")
                            ( \_ -> do
                                modifyIORef' effects (+ 1)
                                readProtectedStoreImage (isolatedStoreRoot paths)
                                    >>= writeIORef atEffect . Just
                                pure StepChanged
                            )
                        ]
                    spec =
                        finalized $
                            addSteps observingChain $
                                builderWith passingSuite (pure ()) []
                result <-
                    try (withArgs ["project", "up"] (runHostBootstrapCLI spec)) ::
                        IO (Either ExitCode ())
                result @?= Right ()
                readIORef effects >>= (@?= 1)
                readIORef atEffect >>= \case
                    Nothing -> assertFailure "the fresh plan effect never observed its durable admission"
                    Just image -> do
                        snapshot <- expectSingleRecord ("snapshot." <> fixtureRecordName (isolatedProjectName paths) <> recordTupleSeparator <> "production") image
                        assertBool "the exact snapshot is present before the effect" (not (ByteString.null (let (_, _, bytes) = snapshot in bytes)))
                        lease <- expectSingleRecord ("lease." <> fixtureRecordName (isolatedProjectName paths) <> recordTupleSeparator <> "production") image
                        case recordImageFields lease of
                            ["bound", epoch, specDigest, planDigest] -> do
                                assertBool "the bound lease retains a positive broker epoch" (epoch /= "0")
                                assertBool "the bound lease carries a specification digest" (not (T.null specDigest))
                                assertBool "the bound lease carries a plan digest" (not (T.null planDigest))
                            fields -> assertFailure ("expected a bound fresh lease, observed " ++ show fields)
                        assertRecordCount "acquisition." 1 image
                        assertRecordCount "cursor." 1 image
                        assertRecordCount "invocation." 1 image
                finalImage <- readProtectedStoreImage (isolatedStoreRoot paths)
                cursor <- expectSingleRecord "cursor." finalImage
                assertBool "the completed fresh invocation advances its cursor to teardown" (recordImageContains "teardown" cursor)
        , testCase "project up persists one exact recursive catalog manifest before its first effect" $
            withIsolatedProjectConfig $ \paths -> do
                atEffect <- newIORef Nothing
                let observingChain :: FixtureFragment
                    observingChain _ _ =
                        [ projectStep
                            (fixtureProjectStepId "catalog-admission")
                            ProjectManagedReverse
                            "observe the admitted catalog"
                            (StepFrame "host-orchestrator-0" "metal")
                            ( \_ -> do
                                readProtectedStoreImage (isolatedStoreRoot paths)
                                    >>= writeIORef atEffect . Just
                                pure StepChanged
                            )
                        ]
                    spec =
                        finalized $
                            addSteps observingChain $
                                builderWith passingSuite (pure ()) []
                result <-
                    try (withArgs ["project", "up"] (runHostBootstrapCLI spec)) ::
                        IO (Either ExitCode ())
                result @?= Right ()
                readIORef atEffect >>= \case
                    Nothing -> assertFailure "the admitted catalog was never observed at the first effect"
                    Just image -> do
                        lease <- expectSingleRecord ("lease." <> fixtureRecordName (isolatedProjectName paths) <> recordTupleSeparator <> "production") image
                        (epoch, specDigest, planDigest) <-
                            case recordImageFields lease of
                                ["bound", epochField, specField, planField] ->
                                    pure (epochField, specField, planField)
                                fields -> assertFailure ("expected a bound lease, observed " ++ show fields)
                        (catalogKey, catalogVersion, catalogBytes) <- expectSingleRecord "catalog." image
                        catalogKey
                            @?= "catalog.." <> isolatedProjectName paths <> "..production.." <> epoch
                        catalogVersion @?= 1
                        assertBool
                            "the durable manifest opens with the framed catalog tag"
                            ( ByteString.isPrefixOf
                                ( LazyByteString.toStrict
                                    ( Builder.toLazyByteString
                                        ( Builder.word64BE
                                            (fromIntegral (ByteString.length catalogTag))
                                            <> Builder.byteString catalogTag
                                            <> Builder.word64BE 1
                                        )
                                    )
                                )
                                catalogBytes
                            )
                        mapM_
                            ( \(label, value) ->
                                assertBool
                                    ("the durable manifest omits its " ++ label)
                                    ( ByteString.isInfixOf
                                        (TextEncoding.encodeUtf8 value)
                                        catalogBytes
                                    )
                            )
                            [ ("installed project", isolatedProjectName paths)
                            , ("stable profile", "production")
                            , ("specification digest", specDigest)
                            , ("root plan digest", planDigest)
                            , ("root frame", "host-orchestrator-0")
                            ]
                        assertBool
                            "a single-frame root plan admits a descent edge"
                            ( ByteString.isSuffixOf
                                (ByteString.replicate 8 0)
                                catalogBytes
                            )
        , testCase "an exact project up retry converges on the recursive catalog it already persisted" $
            withIsolatedProjectConfig $ \paths -> do
                effects <- newIORef (0 :: Int)
                let conflictingChain :: FixtureFragment
                    conflictingChain _ _ =
                        [ projectStep
                            (fixtureProjectStepId "catalog-retry")
                            ProjectManagedReverse
                            "reserve then stop"
                            (StepFrame "host-orchestrator-0" "metal")
                            ( \_ -> do
                                modifyIORef' effects (+ 1)
                                pure (StepConflict "healthy" "conflicting" "repair the fixture")
                            )
                        ]
                    spec = finalized (addSteps conflictingChain (builderWith passingSuite (pure ()) []))
                    run =
                        try (withArgs ["project", "up"] (runHostBootstrapCLI spec)) ::
                            IO (Either ExitCode ())
                run >>= (@?= Left (ExitFailure 1))
                readIORef effects >>= (@?= 1)
                persisted <- readProtectedStoreImage (isolatedStoreRoot paths)
                catalog <- expectSingleRecord "catalog." persisted
                (retryResult, retryDiagnostic) <- captureCLIExitStderr (withArgs ["project", "up"] (runHostBootstrapCLI spec))
                retryResult @?= Left (ExitFailure 1)
                assertBool "retry reached the consumed reservation" ("has already been consumed" `T.isInfixOf` retryDiagnostic)
                assertBool "retry did not refuse the catalog" (not ("durable recursive catalog manifest" `T.isInfixOf` retryDiagnostic))
                readIORef effects >>= (@?= 1)
                replayed <- readProtectedStoreImage (isolatedStoreRoot paths)
                assertRecordCount "catalog." 1 replayed
                expectSingleRecord "catalog." replayed >>= (@?= catalog)
        , conditionalCase
            ["CLISpec", "catalog publication"]
            readOnlyRecordsSupported
            "reports a real store publication error"
            ( withIsolatedProjectConfig $ \paths -> do
                effects <- newIORef (0 :: Int)
                projections <- newIORef (0 :: Int)
                let records = isolatedStoreRoot paths </> "records"
                    steps =
                        [ descendsVia (vmContext (inVM (IncusVM "fixture-vm" "images:ubuntu/24.04") emptyVMStack)) $
                            projectStep
                                (fixtureProjectStepId "catalog-write-parent")
                                PreserveOnReverse
                                "offer child"
                                (StepFrame "host-orchestrator-0" "metal")
                                (\_ -> modifyIORef' effects (+ 1) >> pure StepChanged)
                        , projectStep
                            (fixtureProjectStepId "catalog-write-child")
                            PreserveOnReverse
                            "child"
                            (StepFrame "vm-orchestrator-1" "VM")
                            (\_ -> pure StepChanged)
                        ]
                    spec =
                        finalized $
                            addSteps (\_ _ -> steps) $
                                addForwardChildPlan
                                    ( \cfg parent child route -> unsafePerformIO $ do
                                        modifyIORef' projections (+ 1)
                                        permissions <- getPermissions records
                                        setPermissions records permissions{writable = False}
                                        pure (Fixture.projectingForwardChildPlan "/workspace/demo" steps cfg parent child route)
                                    )
                                    (builderWithoutForwardChildPlan "/workspace/demo" "cli" passingSuite (pure ()) [])
                -- Projection occurs after operator authorization and immediately
                -- before catalog publication. Restore access even on failure.
                _ <- seedBoundExecute paths spec
                permissions <- getPermissions records
                (result, diagnostic) <-
                    captureCLIExitStderr (withArgs ["project", "up"] (runHostBootstrapCLI spec))
                        `finally` setPermissions records permissions
                result @?= Left (ExitFailure 1)
                readIORef projections >>= \count -> assertBool "the catalog projector ran" (count > 0)
                assertBool
                    ("reports the publication error: " ++ T.unpack diagnostic)
                    ("publish a protected record" `T.isInfixOf` diagnostic && "ermission denied" `T.isInfixOf` diagnostic)
                assertBool
                    "does not replace the store error with a missing-record refusal"
                    (not ("manifest did not persist" `T.isInfixOf` diagnostic))
                readIORef effects >>= (@?= 0)
                image <- readProtectedStoreImage (isolatedStoreRoot paths)
                assertRecordCount "catalog." 0 image
                assertRecordCount "invocation." 0 image
            )
            (probeReadOnlyRecords >>= (@?= False))
        , testCase "a conflicting durable recursive catalog refuses before the reservation" $
            withIsolatedProjectConfig $ \paths -> do
                effects <- newIORef (0 :: Int)
                let refusedChain :: FixtureFragment
                    refusedChain _ _ =
                        [ projectStep
                            (fixtureProjectStepId "catalog-conflict")
                            ProjectManagedReverse
                            "must not run"
                            (StepFrame "host-orchestrator-0" "metal")
                            (\_ -> modifyIORef' effects (+ 1) >> pure StepChanged)
                        ]
                    spec = finalized (addSteps refusedChain (builderWith passingSuite (pure ()) []))
                before <- seedBoundExecute paths spec
                lease <- expectSingleRecord ("lease." <> fixtureRecordName (isolatedProjectName paths) <> recordTupleSeparator <> "production") before
                epoch <-
                    case recordImageFields lease of
                        ["bound", epochField, _specDigest, _planDigest] -> pure epochField
                        fields -> assertFailure ("expected a bound seeded lease, observed " ++ show fields)
                assertRecordCount "catalog." 0 before
                assertRecordCount "invocation." 0 before
                let foreignKey =
                        "catalog.." <> isolatedProjectName paths <> "..production.." <> epoch
                    foreignBytes = "not-the-admitted-recursive-catalog"
                writeForeignRecord (isolatedStoreRoot paths) foreignKey foreignBytes
                result <-
                    try (withArgs ["project", "up"] (runHostBootstrapCLI spec)) ::
                        IO (Either ExitCode ())
                result @?= Left (ExitFailure 1)
                readIORef effects >>= (@?= 0)
                after <- readProtectedStoreImage (isolatedStoreRoot paths)
                assertRecordCount "invocation." 0 after
                expectSingleRecord "catalog." after
                    >>= (@?= (foreignKey, 1, foreignBytes))
        , testCase "a declared descent is recursively projected before any effect or reservation" $
            withIsolatedProjectConfig $ \paths -> do
                effects <- newIORef (0 :: Int)
                let descendingChain :: FixtureFragment
                    descendingChain _ _ =
                        [ descendsVia
                            (vmContext (inVM (IncusVM "fixture-vm" "images:ubuntu/24.04") emptyVMStack))
                            ( projectStep
                                (fixtureProjectStepId "catalog-descent-parent")
                                PreserveOnReverse
                                "offer the declared descent"
                                (StepFrame "host-orchestrator-0" "metal")
                                (\_ -> modifyIORef' effects (+ 1) >> pure StepChanged)
                            )
                        , projectStep
                            (fixtureProjectStepId "catalog-descent-child")
                            PreserveOnReverse
                            "work inside the declared child frame"
                            (StepFrame "vm-orchestrator-1" "VM")
                            (\_ -> modifyIORef' effects (+ 1) >> pure StepChanged)
                        ]
                    spec = finalized (addSteps descendingChain (builderWith passingSuite (pure ()) []))
                result <-
                    try (withArgs ["project", "up"] (runHostBootstrapCLI spec)) ::
                        IO (Either ExitCode ())
                result @?= Left (ExitFailure 1)
                readIORef effects >>= (@?= 0)
                image <- readProtectedStoreImage (isolatedStoreRoot paths)
                assertRecordCount "catalog." 0 image
                assertRecordCount "invocation." 0 image
        , testCase "an admitted one-layer descent is cataloged with its exact edge before the first effect" $
            withIsolatedProjectConfig $ \paths -> do
                atEffect <- newIORef Nothing
                projections <- newIORef (0 :: Int)
                let admittedSteps =
                        [ descendsVia
                            (vmContext (inVM (IncusVM "fixture-vm" "images:ubuntu/24.04") emptyVMStack))
                            ( projectStep
                                (fixtureProjectStepId "admitted-descent-parent")
                                PreserveOnReverse
                                "offer the admitted descent"
                                (StepFrame "host-orchestrator-0" "metal")
                                {- The catalog is admitted before the reservation
                                and before this first effect, so the run is
                                halted here rather than descending: executing a
                                real remote frame is later-sprint work and must
                                not depend on a live provider. -}
                                ( \_ -> do
                                    readProtectedStoreImage (isolatedStoreRoot paths)
                                        >>= writeIORef atEffect . Just
                                    pure (StepConflict "healthy" "halted" "stop before the descent")
                                )
                            )
                        , projectStep
                            (fixtureProjectStepId "admitted-descent-child")
                            PreserveOnReverse
                            "work inside the admitted child frame"
                            (StepFrame "vm-orchestrator-1" "VM")
                            (\_ -> pure StepChanged)
                        ]
                    spec =
                        finalized $
                            addSteps (\_ _ -> admittedSteps) $
                                builderWithProjectingChild
                                    projections
                                    "/workspace/demo"
                                    admittedSteps
                                    passingSuite
                                    (pure ())
                                    []
                result <-
                    try (withArgs ["project", "up"] (runHostBootstrapCLI spec)) ::
                        IO (Either ExitCode ())
                result @?= Left (ExitFailure 1)
                readIORef projections >>= \count -> assertBool "the installed projector ran" (count > 0)
                readIORef atEffect >>= \case
                    Nothing -> assertFailure "the admitted catalog was never observed at the first effect"
                    Just image -> do
                        lease <- expectSingleRecord ("lease." <> fixtureRecordName (isolatedProjectName paths) <> recordTupleSeparator <> "production") image
                        epoch <-
                            case recordImageFields lease of
                                ["bound", epochField, _specDigest, _planDigest] -> pure epochField
                                fields -> assertFailure ("expected a bound lease, observed " ++ show fields)
                        (catalogKey, catalogVersion, catalogBytes) <- expectSingleRecord "catalog." image
                        catalogKey
                            @?= "catalog.." <> isolatedProjectName paths <> "..production.." <> epoch
                        catalogVersion @?= 1
                        let framed value =
                                let encoded = TextEncoding.encodeUtf8 value
                                 in Builder.word64BE (fromIntegral (ByteString.length encoded))
                                        <> Builder.byteString encoded
                        assertBool
                            "the durable manifest frames exactly one admitted descent edge"
                            ( ByteString.isInfixOf
                                ( LazyByteString.toStrict
                                    ( Builder.toLazyByteString
                                        ( Builder.word64BE 1
                                            <> framed "host-orchestrator-0"
                                            <> framed "vm-orchestrator-1"
                                        )
                                    )
                                )
                                catalogBytes
                            )
        , testCase "the catalog admits each VM provider with its derived child context"
            $ forM_
                [ (vmContext (inVM (IncusVM "fixture-vm" "images:ubuntu/24.04") emptyVMStack), Context.IncusVMProvider)
                , (vmContext (inLimaVM (LimaVM "fixture-lima") emptyVMStack), Context.LimaVMProvider)
                , (vmContext (inWsl2VM (Wsl2VM "fixture-wsl") emptyVMStack), Context.Wsl2VMProvider)
                ]
            $ \(route, provider) ->
                withIsolatedProjectConfig $ \paths -> do
                    effects <- newIORef (0 :: Int)
                    calls <- newIORef (0 :: Int)
                    let steps =
                            [ descendsVia route $
                                projectStep
                                    (fixtureProjectStepId "provider-table-parent")
                                    PreserveOnReverse
                                    "offer child"
                                    (StepFrame "host-orchestrator-0" "metal")
                                    (\_ -> modifyIORef' effects (+ 1) >> pure (StepConflict "healthy" "halted" "stop before descent"))
                            , projectStep
                                (fixtureProjectStepId "provider-table-child")
                                PreserveOnReverse
                                "child"
                                (StepFrame "vm-orchestrator-1" "VM")
                                (\_ -> pure StepChanged)
                            ]
                        parent = Fixture.defaultProjectConfig "fixture" "/workspace/demo" Context.HostOrchestrator
                        spec =
                            finalized $
                                addSteps (\_ _ -> steps) $
                                    builderWithProjectingChild calls "/workspace/demo" steps passingSuite (pure ()) []
                    (_, projected, _) <- expectRight (Fixture.projectingForwardChildPlan "/workspace/demo" steps parent (CLI.ParentFrameId "host-orchestrator-0") (CLI.ChildFrameId "vm-orchestrator-1") route)
                    Context.contextPlacement (cfgContext projected) @?= Right (Context.VMOrchestratorPlacement provider)
                    result <- try (withArgs ["project", "up"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                    result @?= Left (ExitFailure 1)
                    readIORef calls >>= \count -> assertBool "the installed provider projector ran" (count > 0)
                    readIORef effects >>= (@?= 1)
                    readProtectedStoreImage (isolatedStoreRoot paths) >>= assertRecordCount "catalog." 1
        , testCase "a direct container admits one canonical writable mount rebase" $
            withIsolatedProjectConfig $ \paths -> do
                effects <- newIORef (0 :: Int)
                let socket = V.Mount "/var/run/docker.sock" "/var/run/docker.sock" False
                    bareContainer = ContainerLift "fixture-image" DirectHostContainer [socket, V.Mount "/host/data" "/data" False] [] True Nothing
                    dummyStep =
                        projectStep
                            (fixtureProjectStepId "payload-fixture")
                            PreserveOnReverse
                            "payload"
                            (StepFrame "host-orchestrator-0" "metal")
                            (\_ -> pure StepChanged)
                    template = finalized (addSteps sampleChain (builderWith passingSuite (pure ()) []))
                payload <- withInstalledProjectIdentity (isolatedProjectName paths) $ \(_ :: InstalledProjectIdentity projectId) -> do
                    let parentConfig = Fixture.defaultProjectConfig (isolatedProjectName paths) (T.pack (isolatedCanonicalRoot paths)) HostOrchestrator :: Fixture.ProjectConfig (V.Production projectId)
                    (_, childConfig, _) <- expectRight (Fixture.projectingForwardChildPlan "/workspace/demo" [dummyStep] parentConfig (CLI.ParentFrameId "host-orchestrator-0") (CLI.ChildFrameId "vm-project-container-1") (inContainer bareContainer emptyVMStack))
                    Context.contextPlacement (cfgContext childConfig) @?= Right Context.DirectLinuxGpuContainerPlacement
                    withProductionProjectCodec @Fixture.ProjectConfig @projectId $ \codec ->
                        withFinalizedProjectSpec codec emptyServiceRegistry (projectStepPlan template) Fixture.refusingForwardChildPlan $ \finalizedSpec ->
                            pure (TextEncoding.decodeUtf8 (Schema.renderScopedProjectConfigBytes (finalizedProjectCodec finalizedSpec) childConfig))
                canonicalPayload <- either (assertFailure . show) pure payload
                let parentContainer = bareContainer{clConfigDelivery = Just (ConfigDelivery "/workspace/demo/hostbootstrap.dhall" canonicalPayload)}
                    targetContainer = parentContainer{clMounts = [socket, V.Mount "/data" "/data" False]}
                    parentRoute = inContainer parentContainer emptyVMStack
                    targetRoute = inContainer targetContainer emptyVMStack
                    steps route =
                        [ descendsVia route $
                            projectStep
                                (fixtureProjectStepId "direct-admit-parent")
                                PreserveOnReverse
                                "offer child"
                                (StepFrame "host-orchestrator-0" "metal")
                                (\_ -> modifyIORef' effects (+ 1) >> pure (StepConflict "healthy" "halted" "stop before descent"))
                        , projectStep
                            (fixtureProjectStepId "direct-admit-child")
                            PreserveOnReverse
                            "child"
                            (StepFrame "vm-project-container-1" "container")
                            (\_ -> pure StepChanged)
                        ]
                    spec =
                        finalized $
                            addSteps (\_ _ -> steps parentRoute) $
                                addForwardChildPlan
                                    (\cfg parent child route -> Fixture.projectingForwardChildPlan "/workspace/demo" (steps targetRoute) cfg parent child route)
                                    (builderWithoutForwardChildPlan "/workspace/demo" "cli" passingSuite (pure ()) [])
                result <- try (withArgs ["project", "up"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                result @?= Left (ExitFailure 1)
                readIORef effects >>= (@?= 1)
                readProtectedStoreImage (isolatedStoreRoot paths) >>= assertRecordCount "catalog." 1
        , testCase "direct container rebasing refuses each changed invariant" $ do
            let socket = V.Mount "/var/run/docker.sock" "/var/run/docker.sock" False
                extra = V.Mount "/host/extra" "/extra" False
                parent = ContainerLift "fixture-image" DirectHostContainer [socket, V.Mount "/host/data" "/data" False] [] True Nothing
                target = parent{clMounts = [socket, V.Mount "/data" "/data" False]}
                cases =
                    [ ("placement", parent, target{clPlacement = ProviderGuestContainer}, "direct container placement differs")
                    , ("image", parent, target{clImage = "different"}, "direct container image differs")
                    , ("arguments", parent, target{clExtraArgs = ["--other"]}, "direct container arguments differ")
                    , ("remove policy", parent, target{clRemoveAfter = False}, "direct container remove policy differs")
                    , ("delivery", parent, target{clConfigDelivery = Just (ConfigDelivery "/config" "payload")}, "direct config delivery differs")
                    , ("mount count", parent, target{clMounts = clMounts target <> [extra]}, "direct container mount count differs")
                    , ("missing socket", parent, target{clMounts = [V.Mount "/other.sock" "/var/run/docker.sock" False, V.Mount "/data" "/data" False]}, "Docker socket mount differs")
                    , ("moved socket", parent, target{clMounts = reverse (clMounts target)}, "direct route must rebase exactly one mount source")
                    , ("two changed writable mounts", parent{clMounts = clMounts parent <> [extra]}, target{clMounts = clMounts target <> [V.Mount "/extra" "/extra" False]}, "direct route must rebase exactly one mount source")
                    , ("ambiguous writable mounts", parent{clMounts = clMounts parent <> [extra]}, target{clMounts = clMounts target <> [extra]}, "direct writable mount is ambiguous")
                    , ("changed target", parent, target{clMounts = [socket, V.Mount "/other" "/other" False]}, "direct durable target differs")
                    , ("rebased socket", parent, target{clMounts = [V.Mount "/other.sock" "/var/run/docker.sock" False, V.Mount "/data" "/data" False]}, "Docker socket mount differs")
                    , ("empty source", parent{clMounts = [socket, V.Mount "" "/data" False]}, target, "direct durable source is empty")
                    , ("source differs", parent, target{clMounts = [socket, V.Mount "/elsewhere" "/data" False]}, "child-local durable source does not equal its target")
                    , ("dot path", parent{clMounts = [socket, V.Mount "/host/data" "/a/../data" False]}, target{clMounts = [socket, V.Mount "/a/../data" "/a/../data" False]}, "child-local durable path is not canonical POSIX")
                    , ("trailing slash", parent{clMounts = [socket, V.Mount "/host/data" "/data/" False]}, target{clMounts = [socket, V.Mount "/data/" "/data/" False]}, "child-local durable path is not canonical POSIX")
                    ]
            forM_ cases $ \(label, parentContainer, targetContainer, expected) ->
                withIsolatedProjectConfig $ \paths -> do
                    effects <- newIORef (0 :: Int)
                    let parentRoute = inContainer parentContainer emptyVMStack
                        targetRoute = inContainer targetContainer emptyVMStack
                        steps route =
                            [ descendsVia route $
                                projectStep
                                    (fixtureProjectStepId "direct-parent")
                                    PreserveOnReverse
                                    "offer child"
                                    (StepFrame "host-orchestrator-0" "metal")
                                    (\_ -> modifyIORef' effects (+ 1) >> pure StepChanged)
                            , projectStep
                                (fixtureProjectStepId "direct-child")
                                PreserveOnReverse
                                "child"
                                (StepFrame "vm-project-container-1" "container")
                                (\_ -> pure StepChanged)
                            ]
                        spec =
                            finalized $
                                addSteps (\_ _ -> steps parentRoute) $
                                    addForwardChildPlan
                                        (\cfg parentConfig child route -> Fixture.projectingForwardChildPlan "/workspace/demo" (steps targetRoute) cfg parentConfig child route)
                                        (builderWithoutForwardChildPlan "/workspace/demo" "cli" passingSuite (pure ()) [])
                    (result, diagnostic) <- captureCLIExitStderr (withArgs ["project", "up"] (runHostBootstrapCLI spec))
                    result @?= Left (ExitFailure 1)
                    assertBool (label <> " missed its refusal: " <> T.unpack diagnostic) (expected `T.isInfixOf` diagnostic)
                    readIORef effects >>= (@?= 0)
                    readProtectedStoreImage (isolatedStoreRoot paths) >>= assertRecordCount "catalog." 0
        , testCase "a VM parent refuses nested VM provider lifts before catalog admission"
            $ forM_
                [ vmContext (inVM (IncusVM "nested" "images:ubuntu/24.04") emptyVMStack)
                , vmContext (inLimaVM (LimaVM "nested") emptyVMStack)
                , vmContext (inWsl2VM (Wsl2VM "nested") emptyVMStack)
                ]
            $ \nestedRoute ->
                withIsolatedProjectConfig $ \paths -> do
                    calls <- newIORef (0 :: Int)
                    effects <- newIORef (0 :: Int)
                    let rootRoute = vmContext (inVM (IncusVM "outer" "images:ubuntu/24.04") emptyVMStack)
                        steps =
                            [ descendsVia rootRoute $
                                projectStep
                                    (fixtureProjectStepId "illegal-root")
                                    PreserveOnReverse
                                    "offer VM"
                                    (StepFrame "host-orchestrator-0" "metal")
                                    (\_ -> modifyIORef' effects (+ 1) >> pure StepChanged)
                            , descendsVia nestedRoute $
                                projectStep
                                    (fixtureProjectStepId "illegal-vm")
                                    PreserveOnReverse
                                    "offer nested VM"
                                    (StepFrame "vm-orchestrator-1" "VM")
                                    (\_ -> pure StepChanged)
                            , projectStep
                                (fixtureProjectStepId "illegal-nested")
                                PreserveOnReverse
                                "nested VM"
                                (StepFrame "vm-orchestrator-2" "VM")
                                (\_ -> pure StepChanged)
                            ]
                        spec =
                            finalized $
                                addSteps (\_ _ -> steps) $
                                    builderWithProjectingChild calls "/workspace/demo" steps passingSuite (pure ()) []
                    (result, diagnostic) <- captureCLIExitStderr (withArgs ["project", "up"] (runHostBootstrapCLI spec))
                    result @?= Left (ExitFailure 1)
                    assertBool
                        ("missing illegal placement refusal: " <> T.unpack diagnostic)
                        ("the selected lift is illegal for the parent placement" `T.isInfixOf` diagnostic)
                    readIORef effects >>= (@?= 0)
                    readProtectedStoreImage (isolatedStoreRoot paths) >>= assertRecordCount "catalog." 0
        , testCase "a multi-layer immediate descent refuses before catalog admission" $
            withIsolatedProjectConfig $ \paths -> do
                calls <- newIORef (0 :: Int)
                effects <- newIORef (0 :: Int)
                let route = vmContext (inVM (IncusVM "inner" "images:ubuntu/24.04") (inVM (IncusVM "outer" "images:ubuntu/24.04") emptyVMStack))
                    steps =
                        [ descendsVia route $
                            projectStep
                                (fixtureProjectStepId "multilayer-parent")
                                PreserveOnReverse
                                "offer child"
                                (StepFrame "host-orchestrator-0" "metal")
                                (\_ -> modifyIORef' effects (+ 1) >> pure StepChanged)
                        , projectStep
                            (fixtureProjectStepId "multilayer-child")
                            PreserveOnReverse
                            "child"
                            (StepFrame "vm-orchestrator-1" "VM")
                            (\_ -> pure StepChanged)
                        ]
                    spec =
                        finalized $
                            addSteps (\_ _ -> steps) $
                                builderWithProjectingChild calls "/workspace/demo" steps passingSuite (pure ()) []
                (result, diagnostic) <- captureCLIExitStderr (withArgs ["project", "up"] (runHostBootstrapCLI spec))
                result @?= Left (ExitFailure 1)
                assertBool
                    ("missing multilayer refusal: " <> T.unpack diagnostic)
                    ("the immediate topology edge is not one layer" `T.isInfixOf` diagnostic)
                readIORef calls >>= (@?= 0)
                readIORef effects >>= (@?= 0)
                readProtectedStoreImage (isolatedStoreRoot paths) >>= assertRecordCount "catalog." 0
        , testCase "projected roots are canonical before catalog admission" $
            forM_ [("rel", False), ("/a/../b", False), ("/a/./b", False), ("/a/", False), ("/a//b", False), ("\\a", False), ("/", True), ("/a/b", True)] $ \(descriptor, admitted) ->
                withIsolatedProjectConfig $ \paths -> do
                    effects <- newIORef (0 :: Int)
                    calls <- newIORef (0 :: Int)
                    let steps =
                            [ descendsVia (vmContext (inVM (IncusVM "fixture-vm" "images:ubuntu/24.04") emptyVMStack)) $
                                projectStep
                                    (fixtureProjectStepId "root-table-parent")
                                    PreserveOnReverse
                                    "offer child"
                                    (StepFrame "host-orchestrator-0" "metal")
                                    (\_ -> modifyIORef' effects (+ 1) >> pure (StepConflict "healthy" "halted" "stop before descent"))
                            , projectStep
                                (fixtureProjectStepId "root-table-child")
                                PreserveOnReverse
                                "child"
                                (StepFrame "vm-orchestrator-1" "VM")
                                (\_ -> pure StepChanged)
                            ]
                        spec =
                            finalized $
                                addSteps (\_ _ -> steps) $
                                    builderWithProjectingChild calls descriptor steps passingSuite (pure ()) []
                    (result, diagnostic) <- captureCLIExitStderr (withArgs ["project", "up"] (runHostBootstrapCLI spec))
                    result @?= Left (ExitFailure 1)
                    readIORef calls >>= \count -> assertBool "the configured projector ran" (count > 0)
                    image <- readProtectedStoreImage (isolatedStoreRoot paths)
                    if admitted
                        then do
                            readIORef effects >>= (@?= 1)
                            assertRecordCount "catalog." 1 image
                        else do
                            readIORef effects >>= (@?= 0)
                            assertRecordCount "catalog." 0 image
                            assertBool
                                ("missing projected-root refusal: " <> T.unpack diagnostic)
                                ("projected plan refused: PlanProjectedRootInvalid" `T.isInfixOf` diagnostic)
        , testCase "project up resumes an exact persisted snapshot whose lease is still unbound" $
            withIsolatedProjectConfig $ \paths -> do
                effects <- newIORef (0 :: Int)
                let retryChain :: FixtureFragment
                    retryChain _ _ =
                        [ projectStep
                            (fixtureProjectStepId "persisted-unbound-retry")
                            ProjectManagedReverse
                            "resume the partially persisted invocation"
                            (StepFrame "host-orchestrator-0" "metal")
                            (\_ -> modifyIORef' effects (+ 1) >> pure StepChanged)
                        ]
                    spec = finalized (addSteps retryChain (builderWith passingSuite (pure ()) []))
                snapshotBefore <- seedPersistedUnbound paths spec
                before <- readProtectedStoreImage (isolatedStoreRoot paths)
                leaseBefore <- expectSingleRecord ("lease." <> fixtureRecordName (isolatedProjectName paths) <> recordTupleSeparator <> "production") before
                case recordImageFields leaseBefore of
                    ["unbound", _epoch] -> pure ()
                    fields -> assertFailure ("expected the seeded lease to remain unbound, observed " ++ show fields)
                assertRecordCount "acquisition." 0 before
                assertRecordCount "cursor." 0 before
                assertRecordCount "invocation." 0 before
                result <-
                    try (withArgs ["project", "up"] (runHostBootstrapCLI spec)) ::
                        IO (Either ExitCode ())
                result @?= Right ()
                readIORef effects >>= (@?= 1)
                after <- readProtectedStoreImage (isolatedStoreRoot paths)
                snapshotAfter <- expectSingleRecord ("snapshot." <> fixtureRecordName (isolatedProjectName paths) <> recordTupleSeparator <> "production") after
                snapshotAfter @?= snapshotBefore
                leaseAfter <- expectSingleRecord ("lease." <> fixtureRecordName (isolatedProjectName paths) <> recordTupleSeparator <> "production") after
                case recordImageFields leaseAfter of
                    ["bound", _epoch, _specDigest, _planDigest] -> pure ()
                    fields -> assertFailure ("expected the retry to bind the retained lease, observed " ++ show fields)
                assertRecordCount "acquisition." 1 after
                assertRecordCount "cursor." 1 after
                assertRecordCount "invocation." 1 after
        , testCase "project up recovers one bound Open invocation from its Execute cursor" $
            withIsolatedProjectConfig $ \paths -> do
                effects <- newIORef (0 :: Int)
                let recoveryChain :: FixtureFragment
                    recoveryChain _ _ =
                        [ projectStep
                            (fixtureProjectStepId "bound-open-recovery")
                            ProjectManagedReverse
                            "resume the bound open invocation"
                            (StepFrame "host-orchestrator-0" "metal")
                            (\_ -> modifyIORef' effects (+ 1) >> pure StepChanged)
                        ]
                    spec = finalized (addSteps recoveryChain (builderWith passingSuite (pure ()) []))
                before <- seedBoundExecute paths spec
                snapshotBefore <- expectSingleRecord ("snapshot." <> fixtureRecordName (isolatedProjectName paths) <> recordTupleSeparator <> "production") before
                leaseBefore <- expectSingleRecord ("lease." <> fixtureRecordName (isolatedProjectName paths) <> recordTupleSeparator <> "production") before
                acquisitionBefore <- expectSingleRecord "acquisition." before
                cursorBefore@(_, cursorVersionBefore, _) <- expectSingleRecord "cursor." before
                assertBool "the recovery seed stops at Execute" (recordImageContains "execute" cursorBefore)
                assertRecordCount "invocation." 0 before
                result <-
                    try (withArgs ["project", "up"] (runHostBootstrapCLI spec)) ::
                        IO (Either ExitCode ())
                result @?= Right ()
                readIORef effects >>= (@?= 1)
                after <- readProtectedStoreImage (isolatedStoreRoot paths)
                expectSingleRecord ("snapshot." <> fixtureRecordName (isolatedProjectName paths) <> recordTupleSeparator <> "production") after >>= (@?= snapshotBefore)
                expectSingleRecord ("lease." <> fixtureRecordName (isolatedProjectName paths) <> recordTupleSeparator <> "production") after >>= (@?= leaseBefore)
                expectSingleRecord "acquisition." after >>= (@?= acquisitionBefore)
                cursorAfter@(_, cursorVersionAfter, _) <- expectSingleRecord "cursor." after
                cursorVersionAfter @?= cursorVersionBefore + 1
                assertBool "the recovered invocation advances the same cursor to teardown" (recordImageContains "teardown" cursorAfter)
                assertRecordCount "invocation." 1 after
        , testCase "project up Teardown recovery returns without a second entry, effect, or reservation" $
            withIsolatedProjectConfig $ \paths -> do
                effects <- newIORef (0 :: Int)
                let completedChain :: FixtureFragment
                    completedChain _ _ =
                        [ projectStep
                            (fixtureProjectStepId "completed-entry-replay")
                            ProjectManagedReverse
                            "complete once"
                            (StepFrame "host-orchestrator-0" "metal")
                            (\_ -> modifyIORef' effects (+ 1) >> pure StepChanged)
                        ]
                    spec = finalized (addSteps completedChain (builderWith passingSuite (pure ()) []))
                    run =
                        try (withArgs ["project", "up"] (runHostBootstrapCLI spec)) ::
                            IO (Either ExitCode ())
                run >>= (@?= Right ())
                readIORef effects >>= (@?= 1)
                completed <- readProtectedStoreImage (isolatedStoreRoot paths)
                completedCursor <- expectSingleRecord "cursor." completed
                assertBool "the first run reached Teardown" (recordImageContains "teardown" completedCursor)
                completedInvocation <- expectSingleRecord "invocation." completed
                run >>= (@?= Right ())
                readIORef effects >>= (@?= 1)
                replayed <- readProtectedStoreImage (isolatedStoreRoot paths)
                expectSingleRecord "cursor." replayed >>= (@?= completedCursor)
                expectSingleRecord "invocation." replayed >>= (@?= completedInvocation)
                assertRecordCount "invocation." 1 replayed
        , testCase "project up Execute recovery refuses a consumed reservation without rerunning its callback" $
            withIsolatedProjectConfig $ \paths -> do
                effects <- newIORef (0 :: Int)
                let conflictingChain :: FixtureFragment
                    conflictingChain _ _ =
                        [ projectStep
                            (fixtureProjectStepId "consumed-entry-replay")
                            ProjectManagedReverse
                            "reserve then stop"
                            (StepFrame "host-orchestrator-0" "metal")
                            ( \_ -> do
                                modifyIORef' effects (+ 1)
                                pure (StepConflict "healthy" "conflicting" "repair the fixture")
                            )
                        ]
                    spec = finalized (addSteps conflictingChain (builderWith passingSuite (pure ()) []))
                    run =
                        try (withArgs ["project", "up"] (runHostBootstrapCLI spec)) ::
                            IO (Either ExitCode ())
                first <- run
                first @?= Left (ExitFailure 1)
                readIORef effects >>= (@?= 1)
                consumed <- readProtectedStoreImage (isolatedStoreRoot paths)
                consumedCursor <- expectSingleRecord "cursor." consumed
                assertBool "the failed interpreter retains Execute" (recordImageContains "execute" consumedCursor)
                consumedInvocation <- expectSingleRecord "invocation." consumed
                second <- run
                second @?= Left (ExitFailure 1)
                readIORef effects >>= (@?= 1)
                replayed <- readProtectedStoreImage (isolatedStoreRoot paths)
                expectSingleRecord "cursor." replayed >>= (@?= consumedCursor)
                expectSingleRecord "invocation." replayed >>= (@?= consumedInvocation)
                assertRecordCount "invocation." 1 replayed
        , testCase "root cluster cleanup refuses absent ownership after durable preparation" $
            withIsolatedProjectConfig $ \paths -> do
                let chain :: FixtureFragment
                    chain _ _ = [deployKindStep "cluster without ownership" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged)]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = captureCLIExitStderr (withArgs ["project", verb] (runHostBootstrapCLI spec))
                (up, _) <- run "up"
                up @?= Right ()
                (down, diagnostic) <- run "down"
                down @?= Left (ExitFailure 1)
                assertBool ("the refusal names the cluster: " <> T.unpack diagnostic) ("cluster" `T.isInfixOf` diagnostic)
                image <- readProtectedStoreImage (isolatedStoreRoot paths)
                encoded <- either (assertFailure . show) pure (mkRecordName "core:deploy-kind")
                assertBool
                    "the root operation has an exact prepared-session receipt"
                    (any (\row -> recordImageContains encoded row && "down" `elem` recordImageFields row) (recordsWithPrefix "reverse-session." image))
        , testCase "root destroy retains an absent chart before refusing absent cluster ownership" $
            withIsolatedProjectConfig $ \paths -> do
                let chain :: FixtureFragment
                    chain _ _ =
                        [ deployKindStep "cluster without ownership" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged)
                        , cliChartStep (\_ -> pure StepChanged)
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = try (withArgs ["project", verb] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                run "up" >>= (@?= Right ())
                run "destroy" >>= (@?= Left (ExitFailure 1))
                image <- readProtectedStoreImage (isolatedStoreRoot paths)
                chartName <- either (assertFailure . show) pure (mkRecordName "core:deploy-chart")
                assertBool
                    "the absent chart records a foreign observation"
                    (any (\record@(key, _, _) -> "op." `T.isPrefixOf` key && chartName `T.isSuffixOf` key && recordImageContains "ObservedForeign" record) image)
        , testCase "managed destroy reports corrupt chart ownership" $
            withIsolatedProjectConfig $ \paths -> do
                let corruptChart :: StepAction
                    corruptChart execution = do
                        name <-
                            either (assertFailure . show) pure $
                                resourceRecordKey (stepExecutionPlanDigest execution) (stepExecutionFrame execution) "core:deploy-chart"
                        key <- either (assertFailure . show) pure (mkRecordKey name)
                        store <- openProtectedStore (isolatedStoreRoot paths) >>= either (assertFailure . show) pure
                        written <- withProtectedEntry store $ \session ->
                            compareAndSwapProtectedRecord session key ExpectAbsent "corrupt chart ownership"
                        _ <- either (assertFailure . show) pure written
                        pure StepChanged
                    chain :: FixtureFragment
                    chain _ _ =
                        [ deployKindStep "cluster without ownership" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged)
                        , cliChartStep corruptChart
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                try (withArgs ["project", "up"] (runHostBootstrapCLI spec)) >>= (@?= (Right () :: Either ExitCode ()))
                (result, diagnostic) <- captureCLIExitStderr (withArgs ["project", "destroy"] (runHostBootstrapCLI spec))
                result @?= Left (ExitFailure 1)
                assertBool ("the failure names the chart: " <> T.unpack diagnostic) ("core:deploy-chart" `T.isInfixOf` diagnostic)
        , testCase "failed up refuses cluster cleanup without ownership" $
            withIsolatedProjectConfig $ \paths -> do
                let chain :: FixtureFragment
                    chain _ _ =
                        [ deployKindStep "cluster without ownership" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged)
                        , projectStep
                            (fixtureProjectStepId "late-cluster-failure")
                            ProjectManagedReverse
                            "fail after acquisition"
                            (StepFrame "host-orchestrator-0" "metal")
                            (\_ -> pure (StepConflict "ready" "failed" "fixture failure"))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                result <- try (withArgs ["project", "up"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                result @?= Left (ExitFailure 1)
                image <- readProtectedStoreImage (isolatedStoreRoot paths)
                kindName <- either (assertFailure . show) pure (mkRecordName "core:deploy-kind")
                assertBool
                    "failed-Up cluster cleanup records its refusal"
                    (any (\record@(key, _, _) -> "op." `T.isPrefixOf` key && kindName `T.isSuffixOf` key && recordImageContains "StepObservedTerminal" record) image)
        , testCase "a failed single-frame up unwinds its reached prefix" $
            withIsolatedProjectConfig $ \paths -> do
                let calls = isolatedCanonicalRoot paths </> "failed-up-reverse-calls"
                    chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy (\_ action -> appendFile calls (show action <> "\n") >> pure TeardownReleased) $
                            projectStep
                                (fixtureProjectStepId "acquired-before-failure")
                                ProjectManagedReverse
                                "acquire"
                                (StepFrame "host-orchestrator-0" "metal")
                                (\_ -> pure StepChanged)
                        , projectStep
                            (fixtureProjectStepId "single-frame-failure")
                            ProjectManagedReverse
                            "fail"
                            (StepFrame "host-orchestrator-0" "metal")
                            (\_ -> pure (StepConflict "ready" "failed" "fixture forward failure"))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = captureCLIExitStderr (withArgs ["project", verb] (runHostBootstrapCLI spec))
                (up, _) <- run "up"
                up @?= Left (ExitFailure 1)
                lines <$> readFile' calls >>= (@?= [show ReleaseResource])
                (destroy, _) <- run "destroy"
                destroy @?= Right ()
        , testCase "a failed single-frame up reports cleanup failure" $
            withIsolatedProjectConfig $ \_ -> do
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy (\_ _ -> pure (TeardownFailed "fixture cleanup failure")) $
                            projectStep
                                (fixtureProjectStepId "acquired-before-cleanup-failure")
                                ProjectManagedReverse
                                "acquire"
                                (StepFrame "host-orchestrator-0" "metal")
                                (\_ -> pure StepChanged)
                        , projectStep
                            (fixtureProjectStepId "single-frame-cleanup-failure")
                            ProjectManagedReverse
                            "fail"
                            (StepFrame "host-orchestrator-0" "metal")
                            (\_ -> pure (StepConflict "ready" "failed" "fixture forward failure"))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                (result, diagnostic) <- captureCLIExitStderr (withArgs ["project", "up"] (runHostBootstrapCLI spec))
                result @?= Left (ExitFailure 1)
                assertBool (T.unpack diagnostic) ("fixture forward failure" `T.isInfixOf` diagnostic)
                assertBool (T.unpack diagnostic) ("single-frame-cleanup-failure" `T.isInfixOf` diagnostic)
                assertBool (T.unpack diagnostic) ("left unsettled work" `T.isInfixOf` diagnostic)
        , -- This chain owns no `deploy-kind`, so only its declared reverse runs.
          testCase "project down then destroy runs each declared reverse without reacquiring" $
            withIsolatedProjectConfig $ \paths -> do
                observed <- newIORef ([] :: [TeardownAction])
                acquired <- newIORef (0 :: Int)
                let reversedChain :: FixtureFragment
                    reversedChain _ _ =
                        [ reversedBy
                            (\_ action -> modifyIORef' observed (action :) >> pure TeardownReleased)
                            (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> modifyIORef' acquired (+ 1) >> pure StepChanged))
                        ]
                    spec = finalized (addSteps reversedChain (builderWith passingSuite (pure ()) []))
                prepared <-
                    try (withArgs ["project", "up"] (runHostBootstrapCLI spec)) ::
                        IO (Either ExitCode ())
                prepared @?= Right ()
                result <-
                    try (withArgs ["project", "down"] (runHostBootstrapCLI spec)) ::
                        IO (Either ExitCode ())
                result @?= Right ()
                readIORef observed >>= (@?= [StopFrame])
                downState <- readProtectedStoreImage (isolatedStoreRoot paths)
                (_, downVersion, _) <- expectSingleRecord "reverse-root." downState
                downVersion @?= 3
                repeatedDown <- try (withArgs ["project", "down"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                repeatedDown @?= Right ()
                readIORef observed >>= (@?= [StopFrame])
                destroyed <-
                    try (withArgs ["project", "destroy"] (runHostBootstrapCLI spec)) ::
                        IO (Either ExitCode ())
                destroyed @?= Right ()
                readIORef observed >>= (@?= [DeleteFrame, StopFrame])
                readIORef acquired >>= (@?= 1)
                finalState <- readProtectedStoreImage (isolatedStoreRoot paths)
                (_, destroyVersion, _) <- expectSingleRecord "reverse-root." finalState
                destroyVersion @?= 6
                assertRecordCount "mode." 0 finalState
                repeatedDestroy <- try (withArgs ["project", "destroy"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                repeatedDestroy @?= Right ()
                readIORef observed >>= (@?= [DeleteFrame, StopFrame])
                restarted <- try (withArgs ["project", "up"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                restarted @?= Right ()
                readIORef acquired >>= (@?= 2)
                try (withArgs ["project", "destroy"] (runHostBootstrapCLI spec)) >>= (@?= (Right () :: Either ExitCode ()))
        , testCase "project down after a terminal destroy reports the terminal outcome without an effect" $
            withIsolatedProjectConfig $ \paths -> do
                observed <- newIORef ([] :: [TeardownAction])
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            (\_ action -> modifyIORef' observed (action :) >> pure TeardownReleased)
                            (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = try (withArgs ["project", verb] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                run "up" >>= (@?= Right ())
                run "destroy" >>= (@?= Right ())
                effects <- readIORef observed
                destroyed <- readProtectedStoreImage (isolatedStoreRoot paths)
                (_, destroyVersion, _) <- expectSingleRecord "reverse-root." destroyed
                destroyVersion @?= 3
                run "down" >>= (@?= Right ())
                readIORef observed >>= (@?= effects)
                readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= destroyed)
        , testCase "a repeated destroy refuses a recreated Production mode after its terminal closure" $
            withIsolatedProjectConfig $ \paths -> do
                destroyed <- newIORef (0 :: Int)
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            (\_ action -> (case action of DeleteFrame -> modifyIORef' destroyed (+ 1); _ -> pure ()) >> pure TeardownReleased)
                            (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = try (withArgs ["project", verb] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                run "up" >>= (@?= Right ())
                run "destroy" >>= (@?= Right ())
                readIORef destroyed >>= (@?= 1)
                encodedProject <- either (assertFailure . show) pure (mkRecordName (isolatedProjectName paths))
                modeKey <- either (assertFailure . show) pure (mkRecordKey ("mode." <> encodedProject))
                store <- openProtectedStore (isolatedStoreRoot paths) >>= either (assertFailure . show) pure
                -- The terminal receipt requires an absent mode; a live one means the
                -- closure it records is no longer the current state.
                written <- withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session modeKey ExpectAbsent "production\t1"
                either (assertFailure . show) (const (pure ())) written
                before <- readProtectedStoreImage (isolatedStoreRoot paths)
                run "destroy" >>= (@?= Left (ExitFailure 1))
                readIORef destroyed >>= (@?= 1)
                readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= before)
        , testCase "Destroy resumes the retained Pending continuation after Down" $
            withIsolatedProjectConfig $ \paths -> do
                acquired <- newIORef (0 :: Int)
                destroyed <- newIORef (0 :: Int)
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            ( \_ action -> do
                                case action of
                                    DeleteFrame -> modifyIORef' destroyed (+ 1)
                                    _ -> pure ()
                                pure TeardownReleased
                            )
                            (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> modifyIORef' acquired (+ 1) >> pure StepChanged))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = try (withArgs ["project", verb] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                run "up" >>= (@?= Right ())
                run "down" >>= (@?= Right ())
                image <- readProtectedStoreImage (isolatedStoreRoot paths)
                (keyText, version, bytes) <- expectSingleRecord "reverse-root." image
                version @?= 3
                pending <- pendingDestroyAfterDown bytes
                key <- either (assertFailure . show) pure (mkRecordKey keyText)
                store <- openProtectedStore (isolatedStoreRoot paths) >>= either (assertFailure . show) pure
                written <- withProtectedEntry store $ \session -> do
                    found <- readProtectedRecord session key >>= either (assertFailure . show) pure
                    record <- maybe (assertFailure "terminal Down disappeared") pure found
                    compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion record)) pending
                either (assertFailure . show) (\v -> recordVersionWord v @?= 4) written
                run "destroy" >>= (@?= Right ())
                readIORef acquired >>= (@?= 1)
                readIORef destroyed >>= (@?= 1)
                terminal <- readProtectedStoreImage (isolatedStoreRoot paths)
                (_, terminalVersion, _) <- expectSingleRecord "reverse-root." terminal
                terminalVersion @?= 6
                run "destroy" >>= (@?= Right ())
                readIORef destroyed >>= (@?= 1)
                readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= terminal)
        , testCase "project down refuses while a Destroy Pending intent is retained, leaving the store unchanged" $
            withIsolatedProjectConfig $ \paths -> do
                effects <- newIORef (0 :: Int)
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            (\_ _ -> modifyIORef' effects (+ 1) >> pure TeardownReleased)
                            (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = captureCLIExitStderr (withArgs ["project", verb] (runHostBootstrapCLI spec))
                _ <- run "up"
                _ <- run "down"
                readIORef effects >>= (@?= 1)
                image <- readProtectedStoreImage (isolatedStoreRoot paths)
                (keyText, _, bytes) <- expectSingleRecord "reverse-root." image
                pending <- pendingDestroyAfterDown bytes
                key <- either (assertFailure . show) pure (mkRecordKey keyText)
                store <- openProtectedStore (isolatedStoreRoot paths) >>= either (assertFailure . show) pure
                written <- withProtectedEntry store $ \session -> do
                    found <- readProtectedRecord session key >>= either (assertFailure . show) pure
                    record <- maybe (assertFailure "terminal Down disappeared") pure found
                    compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion record)) pending
                either (assertFailure . show) (const (pure ())) written
                before <- readProtectedStoreImage (isolatedStoreRoot paths)
                (result, diagnostic) <- run "down"
                result @?= Left (ExitFailure 1)
                assertBool
                    ("the refusal names the retained reverse-root intent: " <> T.unpack diagnostic)
                    ("a durable reverse-root intent owns ordinary lifecycle admission" `T.isInfixOf` diagnostic)
                readIORef effects >>= (@?= 1)
                readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= before)
        , testCase "project up after project down rebinds the retained run and a later destroy still settles it" $
            withIsolatedProjectConfig $ \paths -> do
                observed <- newIORef ([] :: [TeardownAction])
                acquired <- newIORef (0 :: Int)
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            (\_ action -> modifyIORef' observed (action :) >> pure TeardownReleased)
                            (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> modifyIORef' acquired (+ 1) >> pure StepChanged))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = try (withArgs ["project", verb] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                    reverseRootVersion = do
                        image <- readProtectedStoreImage (isolatedStoreRoot paths)
                        (_, version, _) <- expectSingleRecord "reverse-root." image
                        pure version
                run "up" >>= (@?= Right ())
                run "down" >>= (@?= Right ())
                reverseRootVersion >>= (@?= 3)
                -- The Down retained the Production mode for the Destroy that may continue it.
                readProtectedStoreImage (isolatedStoreRoot paths) >>= assertRecordCount "mode." 1
                run "up" >>= (@?= Right ())
                readIORef acquired >>= (@?= 2)
                -- The rebinding consumed the terminal row: no reverse-root intent stands over the new run.
                readProtectedStoreImage (isolatedStoreRoot paths) >>= assertRecordCount "reverse-root." 0
                run "down" >>= (@?= Right ())
                reverseRootVersion >>= (@?= 3)
                readIORef observed >>= (@?= [StopFrame, StopFrame])
                run "destroy" >>= (@?= Right ())
                readIORef observed >>= (@?= [DeleteFrame, StopFrame, StopFrame])
                readIORef acquired >>= (@?= 2)
                reverseRootVersion >>= (@?= 6)
                readProtectedStoreImage (isolatedStoreRoot paths) >>= assertRecordCount "mode." 0
        , testCase "project up after a refused rearm leaves a store the next up and destroy settle" $
            withIsolatedProjectConfig $ \paths -> do
                observed <- newIORef ([] :: [TeardownAction])
                acquired <- newIORef (0 :: Int)
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            (\_ action -> modifyIORef' observed (action :) >> pure TeardownReleased)
                            (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> modifyIORef' acquired (+ 1) >> pure StepChanged))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = try (withArgs ["project", verb] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                    original = Fixture.defaultProjectConfig (isolatedProjectName paths) (T.pack (isolatedCanonicalRoot paths)) HostOrchestrator
                    changed = original{Fixture.resources = Fixture.Resources 6 "8GiB" "20GiB"}
                run "up" >>= (@?= Right ())
                run "down" >>= (@?= Right ())
                -- A changed project config makes the fresh Up refuse after it rearmed the lease and before any step ran.
                Schema.writeProjectConfigFile Fixture.projectConfigCodec (isolatedConfigPath paths) changed
                run "up" >>= (@?= Left (ExitFailure 1))
                readIORef acquired >>= (@?= 1)
                refused <- readProtectedStoreImage (isolatedStoreRoot paths)
                assertRecordCount "reverse-root." 0 refused
                (_, _, lease) <- expectSingleRecord "lease." refused
                assertBool "the refused Up left the rearmed lease unbound" ("unbound\t" `ByteString.isPrefixOf` lease)
                Schema.writeProjectConfigFile Fixture.projectConfigCodec (isolatedConfigPath paths) original
                run "up" >>= (@?= Right ())
                readIORef acquired >>= (@?= 2)
                run "destroy" >>= (@?= Right ())
                readIORef observed >>= (@?= [DeleteFrame, StopFrame])
                settled <- readProtectedStoreImage (isolatedStoreRoot paths)
                -- A destroy that no down preceded records its own terminal row.
                (_, version, _) <- expectSingleRecord "reverse-root." settled
                version @?= 3
                (_, _, closed) <- expectSingleRecord "lease." settled
                assertBool "the destroy closed the lease" ("closed\t" `ByteString.isPrefixOf` closed)
                assertRecordCount "mode." 0 settled
        , testCase "project up after a failed project up and its project down rebinds the retained run" $
            withIsolatedProjectConfig $ \paths -> do
                attempts <- newIORef (0 :: Int)
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            (\_ _ -> pure TeardownReleased)
                            ( projectStep
                                (fixtureProjectStepId "acquired-before-failure")
                                ProjectManagedReverse
                                "acquire"
                                (StepFrame "host-orchestrator-0" "metal")
                                (\_ -> pure StepChanged)
                            )
                        , projectStep
                            (fixtureProjectStepId "fails-once")
                            ProjectManagedReverse
                            "fail once"
                            (StepFrame "host-orchestrator-0" "metal")
                            ( \_ -> do
                                attempt <- readIORef attempts
                                writeIORef attempts (attempt + 1)
                                pure (if attempt == 0 then StepConflict "ready" "failed" "fixture forward failure" else StepChanged)
                            )
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = try (withArgs ["project", verb] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                run "up" >>= (@?= Left (ExitFailure 1))
                run "down" >>= (@?= Right ())
                readProtectedStoreImage (isolatedStoreRoot paths) >>= assertRecordCount "reverse-root." 1
                -- The fresh Up the failed-Up recovery names rebinds the lease the Down retained.
                run "up" >>= (@?= Right ())
                readIORef attempts >>= (@?= 2)
                readProtectedStoreImage (isolatedStoreRoot paths) >>= assertRecordCount "reverse-root." 0
                run "destroy" >>= (@?= Right ())
                readProtectedStoreImage (isolatedStoreRoot paths) >>= assertRecordCount "mode." 0
        , testCase "project up refuses while a Destroy Pending intent is retained, leaving the store unchanged" $
            withIsolatedProjectConfig $ \paths -> do
                acquired <- newIORef (0 :: Int)
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            (\_ _ -> pure TeardownReleased)
                            (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> modifyIORef' acquired (+ 1) >> pure StepChanged))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = captureCLIExitStderr (withArgs ["project", verb] (runHostBootstrapCLI spec))
                _ <- run "up"
                _ <- run "down"
                readIORef acquired >>= (@?= 1)
                image <- readProtectedStoreImage (isolatedStoreRoot paths)
                (keyText, _, bytes) <- expectSingleRecord "reverse-root." image
                pending <- pendingDestroyAfterDown bytes
                key <- either (assertFailure . show) pure (mkRecordKey keyText)
                store <- openProtectedStore (isolatedStoreRoot paths) >>= either (assertFailure . show) pure
                written <- withProtectedEntry store $ \session -> do
                    found <- readProtectedRecord session key >>= either (assertFailure . show) pure
                    record <- maybe (assertFailure "terminal Down disappeared") pure found
                    compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion record)) pending
                either (assertFailure . show) (const (pure ())) written
                before <- readProtectedStoreImage (isolatedStoreRoot paths)
                (result, diagnostic) <- run "up"
                result @?= Left (ExitFailure 1)
                assertBool
                    ("the refusal names the retained reverse-root intent: " <> T.unpack diagnostic)
                    ("a durable reverse-root intent owns ordinary lifecycle admission" `T.isInfixOf` diagnostic)
                readIORef acquired >>= (@?= 1)
                readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= before)
        , testCase "project down refuses a source cursor still at Prepare" $
            withIsolatedProjectConfig $ \paths -> do
                effects <- newIORef (0 :: Int)
                let chain :: FixtureFragment
                    chain _ _ =
                        [ projectStep
                            (fixtureProjectStepId "prepare-refusal")
                            ProjectManagedReverse
                            "must not run"
                            (StepFrame "host-orchestrator-0" "metal")
                            (\_ -> modifyIORef' effects (+ 1) >> pure StepChanged)
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                before <- seedBoundPrepare paths spec
                (result, diagnostic) <- captureCLIExitStderr (withArgs ["project", "down"] (runHostBootstrapCLI spec))
                result @?= Left (ExitFailure 1)
                assertBool ("the refusal names the source cursor: " <> T.unpack diagnostic) ("reverse-root source phase" `T.isInfixOf` diagnostic && "prepare" `T.isInfixOf` diagnostic)
                readIORef effects >>= (@?= 0)
                readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= before)
        , testGroup "project down refuses a non-Prepare acquisition seed" $
            [ testCase (T.unpack phase) $
                withIsolatedProjectConfig $ \paths -> do
                    effects <- newIORef (0 :: Int)
                    let chain :: FixtureFragment
                        chain _ _ =
                            [ projectStep
                                (fixtureProjectStepId "seed-phase-refusal")
                                ProjectManagedReverse
                                "must not run"
                                (StepFrame "host-orchestrator-0" "metal")
                                (\_ -> modifyIORef' effects (+ 1) >> pure StepChanged)
                            ]
                        spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    seeded <- seedBoundPrepare paths spec
                    (keyText, _, bytes) <- expectSingleRecord "acquisition." seeded
                    let fields = ByteStringChar8.split '\t' bytes
                    assertBool "the seed contains the expected Prepare phase" (length fields > 12 && fields !! 12 == "prepare")
                    key <- either (assertFailure . show) pure (mkRecordKey keyText)
                    store <- openProtectedStore (isolatedStoreRoot paths) >>= either (assertFailure . show) pure
                    written <- withProtectedEntry store $ \session -> do
                        found <- readProtectedRecord session key >>= either (assertFailure . show) pure
                        record <- maybe (assertFailure "acquisition seed disappeared") pure found
                        let changed = ByteStringChar8.intercalate "\t" (take 12 fields <> [TextEncoding.encodeUtf8 phase] <> drop 13 fields)
                        compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion record)) changed
                    _ <- expectRight written
                    before <- readProtectedStoreImage (isolatedStoreRoot paths)
                    (result, diagnostic) <- captureCLIExitStderr (withArgs ["project", "down"] (runHostBootstrapCLI spec))
                    result @?= Left (ExitFailure 1)
                    assertBool ("the refusal names the acquisition seed: " <> T.unpack diagnostic) ("reverse-root source acquisition seed" `T.isInfixOf` diagnostic && phase `T.isInfixOf` diagnostic)
                    readIORef effects >>= (@?= 0)
                    readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= before)
            | phase <- ["execute", "teardown"]
            ]
        , testGroup "project down refuses an exhausted source record version" $
            [ testCase (T.unpack prefix) $
                withIsolatedProjectConfig $ \paths -> do
                    effects <- newIORef (0 :: Int)
                    let chain :: FixtureFragment
                        chain _ _ =
                            [ reversedBy
                                (\_ _ -> modifyIORef' effects (+ 1) >> pure TeardownReleased)
                                (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                            ]
                        spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                        run verb = captureCLIExitStderr (withArgs ["project", verb] (runHostBootstrapCLI spec))
                    (up, _) <- run "up"
                    up @?= Right ()
                    initial <- readProtectedStoreImage (isolatedStoreRoot paths)
                    (keyText, _, bytes) <- expectSingleRecord prefix initial
                    let path = isolatedStoreRoot paths </> "records" </> T.unpack keyText <> ".rec"
                    ByteString.writeFile path ("hbps1 18446744073709551615\n" <> bytes)
                    before <- readProtectedStoreImage (isolatedStoreRoot paths)
                    (result, diagnostic) <- run "down"
                    result @?= Left (ExitFailure 1)
                    assertBool ("the refusal names the exhausted record: " <> T.unpack diagnostic) (field `T.isInfixOf` diagnostic)
                    readIORef effects >>= (@?= 0)
                    readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= before)
            | (prefix, field) <- [("mode.", "mode record version"), ("lease.", "lease record version")]
            ]
        , testGroup "project down refuses drifted source broker epochs" $
            [ testCase (T.unpack prefix) $
                withIsolatedProjectConfig $ \paths -> do
                    effects <- newIORef (0 :: Int)
                    let chain :: FixtureFragment
                        chain _ _ =
                            [ projectStep
                                (fixtureProjectStepId "source-epoch-refusal")
                                ProjectManagedReverse
                                "must not run"
                                (StepFrame "host-orchestrator-0" "metal")
                                (\_ -> modifyIORef' effects (+ 1) >> pure StepChanged)
                            ]
                        spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    seeded <- seedBoundExecute paths spec
                    (keyText, _, bytes) <- expectSingleRecord prefix seeded
                    let fields = ByteStringChar8.split '\t' bytes
                    assertBool "the source record has an epoch" (length fields > 1 && fields !! 1 /= "999999")
                    key <- either (assertFailure . show) pure (mkRecordKey keyText)
                    store <- openProtectedStore (isolatedStoreRoot paths) >>= either (assertFailure . show) pure
                    written <- withProtectedEntry store $ \session -> do
                        found <- readProtectedRecord session key >>= either (assertFailure . show) pure
                        record <- maybe (assertFailure "source record disappeared") pure found
                        let changed = ByteStringChar8.intercalate "\t" (take 1 fields <> ["999999"] <> drop 2 fields)
                        compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion record)) changed
                    _ <- expectRight written
                    before <- readProtectedStoreImage (isolatedStoreRoot paths)
                    (result, diagnostic) <- captureCLIExitStderr (withArgs ["project", "down"] (runHostBootstrapCLI spec))
                    result @?= Left (ExitFailure 1)
                    assertBool
                        ("the refusal names the epoch mismatch: " <> T.unpack diagnostic)
                        (expected `T.isInfixOf` diagnostic && ("epoch" `T.isInfixOf` T.toLower diagnostic || "generation" `T.isInfixOf` T.toLower diagnostic))
                    readIORef effects >>= (@?= 0)
                    readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= before)
            | (prefix, expected) <-
                [ ("mode.", "the recorded broker generation does not match the allocated counter")
                , ("lease.", "999999")
                ]
            ]
        , testCase "project down refuses a source session from another broker generation" $
            withIsolatedProjectConfig $ \paths -> do
                effects <- newIORef (0 :: Int)
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            (\_ _ -> modifyIORef' effects (+ 1) >> pure TeardownReleased)
                            (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = try (withArgs ["project", verb] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                run "up" >>= (@?= Right ())
                image <- readProtectedStoreImage (isolatedStoreRoot paths)
                (keyText, _, bytes) <- expectSingleRecord "session." image
                let fields = ByteStringChar8.split '\t' bytes
                assertBool
                    "the fixture session is closed and has a generation"
                    ( case fields of
                        _magic : stamped : marker : _ -> "\nclosed" `ByteString.isSuffixOf` stamped && marker /= "999999"
                        _ -> False
                    )
                key <- either (assertFailure . show) pure (mkRecordKey keyText)
                store <- openProtectedStore (isolatedStoreRoot paths) >>= either (assertFailure . show) pure
                written <- withProtectedEntry store $ \session -> do
                    found <- readProtectedRecord session key >>= either (assertFailure . show) pure
                    record <- maybe (assertFailure "source session disappeared") pure found
                    compareAndSwapProtectedRecord
                        session
                        key
                        (ExpectVersion (protectedRecordVersion record))
                        (ByteStringChar8.intercalate "\t" (take 2 fields <> ["999999"] <> drop 3 fields))
                _ <- expectRight written
                before <- readProtectedStoreImage (isolatedStoreRoot paths)
                (result, diagnostic) <- captureCLIExitStderr (withArgs ["project", "down"] (runHostBootstrapCLI spec))
                result @?= Left (ExitFailure 1)
                assertBool
                    ("the refusal names the session generation: " <> T.unpack diagnostic)
                    ("session" `T.isInfixOf` diagnostic && "generation" `T.isInfixOf` diagnostic)
                readIORef effects >>= (@?= 0)
                readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= before)
        , testCase "project down refuses a rewritten source session" $
            withIsolatedProjectConfig $ \paths -> do
                effects <- newIORef (0 :: Int)
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            (\_ _ -> modifyIORef' effects (+ 1) >> pure (TeardownFailed "fixture refusal"))
                            (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = captureCLIExitStderr (withArgs ["project", verb] (runHostBootstrapCLI spec))
                (up, _) <- run "up"
                up @?= Right ()
                upImage <- readProtectedStoreImage (isolatedStoreRoot paths)
                (sourceKey, _, _) <- expectSingleRecord "session." upImage
                (down, _) <- run "down"
                down @?= Left (ExitFailure 1)
                readIORef effects >>= (@?= 1)
                key <- either (assertFailure . show) pure (mkRecordKey sourceKey)
                store <- openProtectedStore (isolatedStoreRoot paths) >>= either (assertFailure . show) pure
                written <- withProtectedEntry store $ \session -> do
                    found <- readProtectedRecord session key >>= either (assertFailure . show) pure
                    record <- maybe (assertFailure "source session disappeared") pure found
                    compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion record)) (protectedRecordBytes record)
                _ <- expectRight written
                before <- readProtectedStoreImage (isolatedStoreRoot paths)
                (retried, diagnostic) <- run "down"
                retried @?= Left (ExitFailure 1)
                assertBool
                    ("the refusal names the source session commitment: " <> T.unpack diagnostic)
                    ("source session commitment" `T.isInfixOf` diagnostic)
                readIORef effects >>= (@?= 1)
                readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= before)
        , testCase "a legacy reverse intent only regenerates its independently empty source commitment" $
            forM_ [False, True] $ \emptySource ->
                withIsolatedProjectConfig $ \paths -> do
                    effects <- newIORef (0 :: Int)
                    let chain :: FixtureFragment
                        chain _ _ =
                            [ reversedBy
                                ( \_ _ -> do
                                    attempt <- readIORef effects
                                    modifyIORef' effects (+ 1)
                                    pure (if attempt == 0 then TeardownFailed "fixture retained failure" else TeardownReleased)
                                )
                                (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                            ]
                        spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                        run verb = captureCLIExitStderr (withArgs ["project", verb] (runHostBootstrapCLI spec))
                        image = readProtectedStoreImage (isolatedStoreRoot paths)
                    (up, _) <- run "up"
                    up @?= Right ()
                    store <- expectRight =<< openProtectedStore (isolatedStoreRoot paths)
                    let deleteFixtureRecord (rawKey, _, _) = do
                            key <- expectRight (mkRecordKey rawKey)
                            expectRight
                                =<< withProtectedEntry
                                    store
                                    ( \session -> do
                                        observed <- expectRight =<< readProtectedRecord session key
                                        record <- maybe (assertFailure "a fixture record disappeared") pure observed
                                        compareAndDeleteProtectedRecord session key (ExpectVersion (protectedRecordVersion record))
                                    )
                    when emptySource $ do
                        acquired <- image
                        mapM_ deleteFixtureRecord (recordsWithPrefix "op." acquired <> recordsWithPrefix "session." acquired)
                    (initial, _) <- run "down"
                    initial @?= Left (ExitFailure 1)
                    readIORef effects >>= (@?= 1)
                    recorded <- image
                    commitment@(_, _, bytes) <- expectSingleRecord "reverse-source." recorded
                    case ByteStringChar8.split '\t' bytes of
                        ["v1", _, _, _, _, count, _] -> count @?= if emptySource then "0" else "1"
                        _ -> assertFailure "the fixture source commitment is malformed"
                    _ <- deleteFixtureRecord commitment
                    before <- image
                    (retried, reason) <- run "down"
                    if emptySource
                        then do
                            assertBool (T.unpack reason) (retried == Right ())
                            readIORef effects >>= (@?= 2)
                            after <- image
                            expectSingleRecord "reverse-source." after >>= (@?= commitment)
                        else do
                            retried @?= Left (ExitFailure 1)
                            assertBool (T.unpack reason) ("source session commitment" `T.isInfixOf` reason)
                            readIORef effects >>= (@?= 1)
                            image >>= (@?= before)
        , testCase "project down attributes a legacy recovered session only with its exact terminal receipt" $
            forM_ ["exact", "absent", "foreign", "changed version"] $ \witness ->
                withIsolatedProjectConfig $ \paths -> do
                    calls <- newIORef (0 :: Int)
                    let chain :: FixtureFragment
                        chain _ _ =
                            [ reversedBy
                                ( \_ _ -> do
                                    attempt <- readIORef calls
                                    modifyIORef' calls (+ 1)
                                    pure (if attempt == 0 then TeardownFailed "fixture known failure" else TeardownReleased)
                                )
                                (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                            ]
                        spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                        run verb = captureCLIExitStderr (withArgs ["project", verb] (runHostBootstrapCLI spec))
                        keyOf (name, _, _) = name
                        image = readProtectedStoreImage (isolatedStoreRoot paths)
                        file key = isolatedStoreRoot paths </> "records" </> T.unpack key <> ".rec"
                        atVersion key version bytes =
                            ByteString.writeFile (file key) ("hbps1 " <> ByteStringChar8.pack (show (version :: Word64)) <> "\n" <> bytes)
                    (up, _) <- run "up"
                    up @?= Right ()
                    initial <- image
                    (sourceKey, _, _) <- expectSingleRecord "session." initial
                    (down, _) <- run "down"
                    down @?= Left (ExitFailure 1)
                    readIORef calls >>= (@?= 1)
                    afterFailure <- image
                    (key, version, bytes) <- case filter ((/= sourceKey) . keyOf) (recordsWithPrefix "session." afterFailure) of
                        [row] -> pure row
                        rows -> assertFailure ("expected one target session: " <> show rows)
                    generation <- case ByteStringChar8.split '\t' bytes of
                        magic : stamped : generation : trailing
                            | "\nclosed" `ByteString.isSuffixOf` stamped -> do
                                atVersion key version (ByteStringChar8.intercalate "\t" ([magic, stamped, "recovered"] <> trailing))
                                pure generation
                        _ -> assertFailure "the exact target session did not close"
                    receipt@(receiptKey, receiptVersion, receiptBytes) <- expectSingleRecord "reverse-session." afterFailure
                    case witness :: String of
                        "absent" -> removeFile (file receiptKey)
                        "foreign" -> case ByteStringChar8.split '\t' receiptBytes of
                            fields@[_, _, _, _, _, _, _, _, _] ->
                                atVersion receiptKey receiptVersion (ByteStringChar8.intercalate "\t" (init fields <> ["other-operation"]))
                            _ -> assertFailure "the target receipt is malformed"
                        "changed version" -> atVersion receiptKey (receiptVersion + 1) receiptBytes
                        _ -> pure ()
                    before <- image
                    (retry, diagnostic) <- run "down"
                    if witness == "exact"
                        then do
                            assertBool (T.unpack diagnostic) (retry == Right ())
                            readIORef calls >>= (@?= 2)
                            after <- image
                            case filter ((== key) . keyOf) after of
                                [(_, promotedVersion, promoted)] -> do
                                    promotedVersion @?= version + 1
                                    drop 2 (ByteStringChar8.split '\t' promoted) @?= drop 2 (ByteStringChar8.split '\t' bytes)
                                    assertBool "the original receipt generation survives" (generation `elem` ByteStringChar8.split '\t' promoted)
                                _ -> assertFailure "the attributed session was lost"
                            assertBool "the exact receipt was preserved" (receipt `elem` after)
                            (replayed, _) <- run "down"
                            replayed @?= Right ()
                            readIORef calls >>= (@?= 2)
                        else do
                            retry @?= Left (ExitFailure 1)
                            assertBool (T.unpack diagnostic) ("legacy recovered session" `T.isInfixOf` diagnostic)
                            readIORef calls >>= (@?= 1)
                            image >>= (@?= before)
        , testCase "project down restores only the attributable legacy root release"
            $ forM_
                [ ("released", TeardownReleased)
                , ("foreign", TeardownForeignRetained "fixture foreign owner")
                , ("refused", TeardownRefused "fixture operation refused")
                , ("failed", TeardownReleased)
                ]
            $ \(removedKind, firstResult) -> withIsolatedProjectConfig $ \paths -> do
                observed <- newIORef (0 :: Int)
                retried <- newIORef (0 :: Int)
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            ( \_ _ -> do
                                attempt <- readIORef retried
                                modifyIORef' retried (+ 1)
                                pure (if attempt == 0 then TeardownFailed "fixture retained failure" else TeardownReleased)
                            )
                            (projectStep (fixtureProjectStepId "legacy-outcome-retry") ProjectManagedReverse "retry after definitive failure" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                        , reversedBy
                            (\_ _ -> modifyIORef' observed (+ 1) >> pure firstResult)
                            (projectStep (fixtureProjectStepId "legacy-root-outcome") ProjectManagedReverse "root outcome" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = captureCLIExitStderr (withArgs ["project", verb] (runHostBootstrapCLI spec))
                    root = isolatedStoreRoot paths
                    image = readProtectedStoreImage root
                    nameOf (_, _, payload) = case ByteStringChar8.split '\t' payload of
                        "v1" : name : _ -> name
                        _ -> ""
                (up, _) <- run "up"
                up @?= Right ()
                (down, _) <- run "down"
                down @?= Left (ExitFailure 1)
                readIORef observed >>= (@?= 1)
                readIORef retried >>= (@?= 1)
                old <- image
                original@(key, _, _) <- case filter ((== removedKind) . nameOf) (recordsWithPrefix "root-outcome." old) of
                    [row] -> pure row
                    rows -> assertFailure ("expected one exact outcome: " <> show rows)
                removeFile (root </> "records" </> T.unpack key <> ".rec")
                before <- image
                (retry, diagnostic) <- run "down"
                if removedKind == "released"
                    then do
                        assertBool (T.unpack diagnostic) (retry == Right ())
                        readIORef observed >>= (@?= 1)
                        readIORef retried >>= (@?= 2)
                        committed <- image
                        assertBool "the exact outcome was reconstructed at its original address and version" (original `elem` committed)
                        (replayed, _) <- run "down"
                        replayed @?= Right ()
                        image >>= (@?= committed)
                    else do
                        retry @?= Left (ExitFailure 1)
                        assertBool (T.unpack diagnostic) ("root operation outcome detail is absent" `T.isInfixOf` diagnostic)
                        readIORef observed >>= (@?= 1)
                        readIORef retried >>= (@?= 1)
                        image >>= (@?= before)
        , testCase "project down retry reuses an open released root operation once" $
            withIsolatedProjectConfig $ \paths -> do
                released <- newIORef (0 :: Int)
                retried <- newIORef (0 :: Int)
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            ( \_ _ -> do
                                attempt <- readIORef retried
                                modifyIORef' retried (+ 1)
                                pure (if attempt == 0 then TeardownFailed "retry fixture" else TeardownReleased)
                            )
                            ( projectStep
                                (fixtureProjectStepId "retry-release")
                                ProjectManagedReverse
                                "retry release"
                                (StepFrame "host-orchestrator-0" "metal")
                                (\_ -> pure StepChanged)
                            )
                        , reversedBy
                            (\_ _ -> modifyIORef' released (+ 1) >> pure TeardownReleased)
                            ( projectStep
                                (fixtureProjectStepId "released-once")
                                ProjectManagedReverse
                                "release once"
                                (StepFrame "host-orchestrator-0" "metal")
                                (\_ -> pure StepChanged)
                            )
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = try (withArgs ["project", verb] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                run "up" >>= (@?= Right ())
                upImage <- readProtectedStoreImage (isolatedStoreRoot paths)
                run "down" >>= (@?= Left (ExitFailure 1))
                readIORef released >>= (@?= 1)
                readIORef retried >>= (@?= 1)
                image <- readProtectedStoreImage (isolatedStoreRoot paths)
                let sourceKeys = [key | (key, _, _) <- recordsWithPrefix "session." upImage]
                    candidates = [row | row@(key, _, _) <- recordsWithPrefix "session." image, key `notElem` sourceKeys, recordImageContains "project:released-once" row]
                (keyText, _, bytes) <- case candidates of
                    [row] -> pure row
                    _ -> assertFailure "expected the released operation's reverse session"
                reopened <- case ByteStringChar8.split '\t' bytes of
                    magic : stamped : rest -> case ByteStringChar8.stripSuffix "\nclosed" stamped of
                        Just prefix -> pure (ByteStringChar8.intercalate "\t" (magic : (prefix <> "\nopen") : rest))
                        Nothing -> assertFailure "released session was not closed"
                    _ -> assertFailure "released session record is malformed"
                key <- either (assertFailure . show) pure (mkRecordKey keyText)
                store <- openProtectedStore (isolatedStoreRoot paths) >>= either (assertFailure . show) pure
                written <- withProtectedEntry store $ \session -> do
                    found <- readProtectedRecord session key >>= either (assertFailure . show) pure
                    record <- maybe (assertFailure "released session disappeared") pure found
                    compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion record)) reopened
                _ <- expectRight written
                run "down" >>= (@?= Right ())
                readIORef released >>= (@?= 1)
                readIORef retried >>= (@?= 2)
        , testCase "project down retry retains a foreign root outcome once" $
            withIsolatedProjectConfig $ \_paths -> do
                foreignCalls <- newIORef (0 :: Int)
                retried <- newIORef (0 :: Int)
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            ( \_ _ -> do
                                attempt <- readIORef retried
                                modifyIORef' retried (+ 1)
                                pure (if attempt == 0 then TeardownFailed "retry fixture" else TeardownReleased)
                            )
                            ( projectStep
                                (fixtureProjectStepId "retry-foreign")
                                ProjectManagedReverse
                                "retry foreign"
                                (StepFrame "host-orchestrator-0" "metal")
                                (\_ -> pure StepChanged)
                            )
                        , reversedBy
                            (\_ _ -> modifyIORef' foreignCalls (+ 1) >> pure (TeardownForeignRetained "foreign\towner"))
                            ( projectStep
                                (fixtureProjectStepId "foreign-once")
                                ProjectManagedReverse
                                "foreign once"
                                (StepFrame "host-orchestrator-0" "metal")
                                (\_ -> pure StepChanged)
                            )
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = try (withArgs ["project", verb] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                run "up" >>= (@?= Right ())
                run "down" >>= (@?= Left (ExitFailure 1))
                readIORef foreignCalls >>= (@?= 1)
                run "down" >>= (@?= Right ())
                readIORef foreignCalls >>= (@?= 1)
                readIORef retried >>= (@?= 2)
        , testCase "project down retry retains a refused root outcome once" $
            withIsolatedProjectConfig $ \_paths -> do
                refusedCalls <- newIORef (0 :: Int)
                retried <- newIORef (0 :: Int)
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            ( \_ _ -> do
                                attempt <- readIORef retried
                                modifyIORef' retried (+ 1)
                                pure (if attempt == 0 then TeardownFailed "retry fixture" else TeardownReleased)
                            )
                            ( projectStep
                                (fixtureProjectStepId "retry-refusal")
                                ProjectManagedReverse
                                "retry refusal"
                                (StepFrame "host-orchestrator-0" "metal")
                                (\_ -> pure StepChanged)
                            )
                        , reversedBy
                            (\_ _ -> modifyIORef' refusedCalls (+ 1) >> pure (TeardownRefused "policy refusal"))
                            ( projectStep
                                (fixtureProjectStepId "refused-once")
                                ProjectManagedReverse
                                "refused once"
                                (StepFrame "host-orchestrator-0" "metal")
                                (\_ -> pure StepChanged)
                            )
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = try (withArgs ["project", verb] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                run "up" >>= (@?= Right ())
                run "down" >>= (@?= Left (ExitFailure 1))
                readIORef refusedCalls >>= (@?= 1)
                run "down" >>= (@?= Right ())
                readIORef refusedCalls >>= (@?= 1)
                readIORef retried >>= (@?= 2)
        , testCase "project down recovers an open settled root session" $
            withIsolatedProjectConfig $ \paths -> do
                calls <- newIORef (0 :: Int)
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            ( \_ _ -> do
                                attempt <- readIORef calls
                                modifyIORef' calls (+ 1)
                                pure (if attempt == 0 then TeardownFailed "retry fixture" else TeardownReleased)
                            )
                            (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = captureCLIExitStderr (withArgs ["project", verb] (runHostBootstrapCLI spec))
                (up, _) <- run "up"
                up @?= Right ()
                upImage <- readProtectedStoreImage (isolatedStoreRoot paths)
                (down, _) <- run "down"
                down @?= Left (ExitFailure 1)
                downImage <- readProtectedStoreImage (isolatedStoreRoot paths)
                let sourceKeys = [key | (key, _, _) <- recordsWithPrefix "session." upImage]
                    added = [row | row@(key, _, _) <- recordsWithPrefix "session." downImage, key `notElem` sourceKeys]
                (keyText, _, bytes) <- case added of
                    [row] -> pure row
                    _ -> assertFailure "expected exactly one reverse session"
                let fields = ByteStringChar8.split '\t' bytes
                reopened <- case fields of
                    magic : stamped : rest -> case ByteStringChar8.stripSuffix "\nclosed" stamped of
                        Just prefix -> pure (ByteStringChar8.intercalate "\t" (magic : (prefix <> "\nopen") : rest))
                        Nothing -> assertFailure "reverse session was not closed"
                    _ -> assertFailure "reverse session record is malformed"
                key <- either (assertFailure . show) pure (mkRecordKey keyText)
                store <- openProtectedStore (isolatedStoreRoot paths) >>= either (assertFailure . show) pure
                written <- withProtectedEntry store $ \session -> do
                    found <- readProtectedRecord session key >>= either (assertFailure . show) pure
                    record <- maybe (assertFailure "reverse session disappeared") pure found
                    compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion record)) reopened
                _ <- expectRight written
                (retry, diagnostic) <- run "down"
                assertBool ("settled open session continues: " <> T.unpack diagnostic) (retry == Right ())
                readIORef calls >>= (@?= 2)
        , testCase "project down refuses a rewritten root outcome" $
            withIsolatedProjectConfig $ \paths -> do
                calls <- newIORef (0 :: Int)
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            (\_ _ -> modifyIORef' calls (+ 1) >> pure (TeardownFailed "fixture refusal"))
                            (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = captureCLIExitStderr (withArgs ["project", verb] (runHostBootstrapCLI spec))
                (up, _) <- run "up"
                up @?= Right ()
                upImage <- readProtectedStoreImage (isolatedStoreRoot paths)
                (down, _) <- run "down"
                down @?= Left (ExitFailure 1)
                image <- readProtectedStoreImage (isolatedStoreRoot paths)
                let sourceKeys = [name | (name, _, _) <- recordsWithPrefix "session." upImage]
                    added = [row | row@(name, _, _) <- recordsWithPrefix "session." image, name `notElem` sourceKeys]
                (sessionKeyText, _, sessionBytes) <- case added of
                    [row] -> pure row
                    _ -> assertFailure "expected one reverse session"
                reopened <- case ByteStringChar8.split '\t' sessionBytes of
                    magic : stamped : rest -> case ByteStringChar8.stripSuffix "\nclosed" stamped of
                        Just prefix -> pure (ByteStringChar8.intercalate "\t" (magic : (prefix <> "\nopen") : rest))
                        Nothing -> assertFailure "reverse session was not closed"
                    _ -> assertFailure "reverse session record is malformed"
                (keyText, _, bytes) <- expectSingleRecord "root-outcome." image
                key <- either (assertFailure . show) pure (mkRecordKey keyText)
                sessionKey <- either (assertFailure . show) pure (mkRecordKey sessionKeyText)
                store <- openProtectedStore (isolatedStoreRoot paths) >>= either (assertFailure . show) pure
                reopenedVersion <- withProtectedEntry store $ \session -> do
                    found <- readProtectedRecord session sessionKey >>= either (assertFailure . show) pure
                    record <- maybe (assertFailure "reverse session disappeared") pure found
                    compareAndSwapProtectedRecord session sessionKey (ExpectVersion (protectedRecordVersion record)) reopened
                _ <- expectRight reopenedVersion
                written <- withProtectedEntry store $ \session -> do
                    found <- readProtectedRecord session key >>= either (assertFailure . show) pure
                    record <- maybe (assertFailure "root outcome disappeared") pure found
                    compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion record)) bytes
                _ <- expectRight written
                before <- readProtectedStoreImage (isolatedStoreRoot paths)
                (retry, diagnostic) <- run "down"
                retry @?= Left (ExitFailure 1)
                assertBool ("the refusal names the outcome: " <> T.unpack diagnostic) ("root operation outcome" `T.isInfixOf` diagnostic)
                readIORef calls >>= (@?= 1)
                readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= before)
        , testCase "project down refuses a changed reverse session receipt" $
            withIsolatedProjectConfig $ \paths -> do
                effects <- newIORef (0 :: Int)
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            (\_ _ -> modifyIORef' effects (+ 1) >> pure (TeardownFailed "fixture refusal"))
                            (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = captureCLIExitStderr (withArgs ["project", verb] (runHostBootstrapCLI spec))
                (up, _) <- run "up"
                up @?= Right ()
                (down, _) <- run "down"
                down @?= Left (ExitFailure 1)
                readIORef effects >>= (@?= 1)
                image <- readProtectedStoreImage (isolatedStoreRoot paths)
                (keyText, _, bytes) <- expectSingleRecord "reverse-session." image
                key <- either (assertFailure . show) pure (mkRecordKey keyText)
                store <- openProtectedStore (isolatedStoreRoot paths) >>= either (assertFailure . show) pure
                written <- withProtectedEntry store $ \session -> do
                    found <- readProtectedRecord session key >>= either (assertFailure . show) pure
                    record <- maybe (assertFailure "reverse session receipt disappeared") pure found
                    compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion record)) bytes
                _ <- expectRight written
                before <- readProtectedStoreImage (isolatedStoreRoot paths)
                (retried, diagnostic) <- run "down"
                retried @?= Left (ExitFailure 1)
                assertBool
                    ("the refusal names reverse session provenance: " <> T.unpack diagnostic)
                    ("reverse session provenance" `T.isInfixOf` diagnostic)
                readIORef effects >>= (@?= 1)
                readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= before)
        , testCase "project down refuses a changed target cursor version" $
            withIsolatedProjectConfig $ \paths -> do
                effects <- newIORef (0 :: Int)
                let chain :: FixtureFragment
                    chain _ _ =
                        [ reversedBy
                            (\_ _ -> modifyIORef' effects (+ 1) >> throwIO (userError "fixture interruption"))
                            (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                        ]
                    spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                    run verb = captureCLIExitStderr (withArgs ["project", verb] (runHostBootstrapCLI spec))
                (up, _) <- run "up"
                up @?= Right ()
                upImage <- readProtectedStoreImage (isolatedStoreRoot paths)
                interrupted <- try (run "down") :: IO (Either IOException (Either ExitCode (), T.Text))
                case interrupted of
                    Left _ -> pure ()
                    Right (Left (ExitFailure 1), _) -> pure ()
                    other -> assertFailure ("expected interrupted Down, observed " <> show other)
                firstEffects <- readIORef effects
                assertBool "the first Down reached the refusing teardown" (firstEffects > 0)
                pending <- readProtectedStoreImage (isolatedStoreRoot paths)
                let existingKeys = [key | (key, _, _) <- recordsWithPrefix "cursor." upImage]
                    newCursors = [record | record@(key, _, _) <- recordsWithPrefix "cursor." pending, key `notElem` existingKeys]
                (keyText, _, _) <- case newCursors of
                    [record] -> pure record
                    records -> assertFailure ("expected one target cursor, observed " <> show records)
                key <- either (assertFailure . show) pure (mkRecordKey keyText)
                store <- openProtectedStore (isolatedStoreRoot paths) >>= either (assertFailure . show) pure
                written <- withProtectedEntry store $ \session -> do
                    found <- readProtectedRecord session key >>= either (assertFailure . show) pure
                    record <- maybe (assertFailure "target cursor disappeared") pure found
                    compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion record)) (protectedRecordBytes record)
                _ <- expectRight written
                before <- readProtectedStoreImage (isolatedStoreRoot paths)
                (result, diagnostic) <- run "down"
                result @?= Left (ExitFailure 1)
                assertBool ("the refusal names the target cursor version: " <> T.unpack diagnostic) ("reverse root target cursor version" `T.isInfixOf` diagnostic)
                readIORef effects >>= (@?= firstEffects)
                readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= before)
        , testGroup "project down refuses a non-Prepare target acquisition seed" $
            [ testCase (T.unpack phase) $
                withIsolatedProjectConfig $ \paths -> do
                    effects <- newIORef (0 :: Int)
                    let chain :: FixtureFragment
                        chain _ _ =
                            [ reversedBy
                                (\_ _ -> modifyIORef' effects (+ 1) >> throwIO (userError "fixture interruption"))
                                (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                            ]
                        spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                        run verb = captureCLIExitStderr (withArgs ["project", verb] (runHostBootstrapCLI spec))
                    (up, _) <- run "up"
                    up @?= Right ()
                    upImage <- readProtectedStoreImage (isolatedStoreRoot paths)
                    interrupted <- try (run "down") :: IO (Either IOException (Either ExitCode (), T.Text))
                    case interrupted of
                        Left _ -> pure ()
                        Right (Left (ExitFailure 1), _) -> pure ()
                        other -> assertFailure ("expected interrupted Down, observed " <> show other)
                    firstEffects <- readIORef effects
                    assertBool "the first Down reached teardown" (firstEffects > 0)
                    pending <- readProtectedStoreImage (isolatedStoreRoot paths)
                    let existingKeys = [key | (key, _, _) <- recordsWithPrefix "acquisition." upImage]
                        newSeeds = [record | record@(key, _, _) <- recordsWithPrefix "acquisition." pending, key `notElem` existingKeys]
                    (keyText, _, bytes) <- case newSeeds of
                        [record] -> pure record
                        records -> assertFailure ("expected one target seed, observed " <> show records)
                    let fields = ByteStringChar8.split '\t' bytes
                    assertBool "the target seed has Prepare phase" (length fields > 12 && fields !! 12 == "prepare")
                    key <- either (assertFailure . show) pure (mkRecordKey keyText)
                    store <- openProtectedStore (isolatedStoreRoot paths) >>= either (assertFailure . show) pure
                    written <- withProtectedEntry store $ \session -> do
                        found <- readProtectedRecord session key >>= either (assertFailure . show) pure
                        record <- maybe (assertFailure "target seed disappeared") pure found
                        let changed = ByteStringChar8.intercalate "\t" (take 12 fields <> [TextEncoding.encodeUtf8 phase] <> drop 13 fields)
                        compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion record)) changed
                    _ <- expectRight written
                    before <- readProtectedStoreImage (isolatedStoreRoot paths)
                    (result, diagnostic) <- run "down"
                    result @?= Left (ExitFailure 1)
                    assertBool ("the refusal names the target seed phase: " <> T.unpack diagnostic) ("seed phase" `T.isInfixOf` diagnostic && phase `T.isInfixOf` diagnostic)
                    readIORef effects >>= (@?= firstEffects)
                    readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= before)
            | phase <- ["execute", "teardown"]
            ]
        , testCase "project destroy on a never-brought-up project names the absent Production mode" $
            withIsolatedProjectConfig $ \paths -> do
                let spec = finalized (builderWith passingSuite (pure ()) [])
                (result, diagnostic) <- captureCLIExitStderr (withArgs ["project", "destroy"] (runHostBootstrapCLI spec))
                result @?= Left (ExitFailure 1)
                assertBool ("the refusal names the absent Production mode: " <> T.unpack diagnostic) ("observed absent" `T.isInfixOf` diagnostic)
                image <- readProtectedStoreImage (isolatedStoreRoot paths)
                assertRecordCount "reverse-root." 0 image
        , testGroup "Destroy after Down refuses stale predecessor evidence" $
            [ testCase (T.unpack prefix) $
                withIsolatedProjectConfig $ \paths -> do
                    destroyed <- newIORef (0 :: Int)
                    let chain :: FixtureFragment
                        chain _ _ =
                            [ reversedBy
                                ( \_ action -> do
                                    case action of
                                        DeleteFrame -> modifyIORef' destroyed (+ 1)
                                        _ -> pure ()
                                    pure TeardownReleased
                                )
                                (deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged))
                            ]
                        spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                        run verb = try (withArgs ["project", verb] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
                    run "up" >>= (@?= Right ())
                    run "down" >>= (@?= Right ())
                    image <- readProtectedStoreImage (isolatedStoreRoot paths)
                    (keyText, _, _) <- case recordsWithPrefix prefix image of
                        record : _ -> pure record
                        [] -> assertFailure ("missing predecessor " ++ T.unpack prefix)
                    key <- either (assertFailure . show) pure (mkRecordKey keyText)
                    store <- openProtectedStore (isolatedStoreRoot paths) >>= either (assertFailure . show) pure
                    changed <- withProtectedEntry store $ \session -> do
                        found <- readProtectedRecord session key >>= either (assertFailure . show) pure
                        record <- maybe (assertFailure "predecessor disappeared") pure found
                        compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion record)) (protectedRecordBytes record)
                    _ <- either (assertFailure . show) pure changed
                    before <- readProtectedStoreImage (isolatedStoreRoot paths)
                    run "destroy" >>= (@?= Left (ExitFailure 1))
                    readIORef destroyed >>= (@?= 0)
                    after <- readProtectedStoreImage (isolatedStoreRoot paths)
                    recordsWithPrefix "reverse-root." after @?= recordsWithPrefix "reverse-root." before
                    recordsWithPrefix "mode." after @?= recordsWithPrefix "mode." before
                    recordsWithPrefix "lease." after @?= recordsWithPrefix "lease." before
            | prefix <- ["reverse-root.", "mode.", "lease.", "acquisition.", "cursor."]
            ]
        , testCase "chain steps see the snapshot admitted at project up, not a replaced sibling" $
            withIsolatedProjectConfig $ \paths -> do
                let projectName = isolatedProjectName paths
                    path = isolatedConfigPath paths
                seen <- newIORef ([] :: [(T.Text, T.Text)])
                let frame = StepFrame "host-orchestrator-0" "metal"
                    admitted = Fixture.defaultProjectConfig projectName "." HostOrchestrator
                    replaced = admitted{Fixture.dockerfile = "replaced-mid-run.Dockerfile"}
                    -- Step one replaces @<project>.dhall@ underneath the running
                    -- chain; step two records both what its injected snapshot
                    -- says and what a fresh read of the file would have said.
                    toctouChain :: FixtureFragment
                    toctouChain _ cfg =
                        [ projectStep
                            (fixtureProjectStepId "replace-sibling")
                            ProjectManagedReverse
                            "replace the sibling config mid-run"
                            frame
                            ( \_ -> do
                                Schema.writeProjectConfigFile Fixture.projectConfigCodec path replaced
                                pure StepChanged
                            )
                        , projectStep
                            (fixtureProjectStepId "observe-config")
                            ProjectManagedReverse
                            "record the config this step runs against"
                            frame
                            ( \_ -> do
                                onDisk <- Fixture.decodeProjectConfigFile path
                                modifyIORef' seen ((Fixture.dockerfile cfg, Fixture.dockerfile onDisk) :)
                                pure StepChanged
                            )
                        ]
                    spec =
                        finalized $
                            addSteps toctouChain (builderWith passingSuite (pure ()) [])
                result <-
                    try (withArgs ["project", "up"] (runHostBootstrapCLI spec)) ::
                        IO (Either ExitCode ())
                result @?= Right ()
                -- The step kept the admitted snapshot even though a reload at
                -- that same instant would have returned different bytes.
                readIORef seen
                    >>= (@?= [(Fixture.dockerfile admitted, "replaced-mid-run.Dockerfile")])
        , testCase "Production command source has one exact plan route and no compatibility escape" $ do
            cwd <- getCurrentDirectory
            repoRoot <- findRepoRoot cwd >>= maybe (assertFailure ("could not locate repo root from " ++ cwd)) pure
            let packageRoot = repoRoot </> "core" </> "hostbootstrap-core"
                sourceRoot = packageRoot </> "src" </> "HostBootstrap"
            description <- SourceGuard.readPackageDescription
            commandPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Command"
            entryPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Command.LifecycleEntry"
            reconcilePath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Reconcile"
            teardownPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Teardown"
            commandSource <- TIO.readFile commandPath
            entrySource <- TIO.readFile entryPath
            reconcileSource <- TIO.readFile reconcilePath
            teardownSource <- TIO.readFile teardownPath
            mainLibrary <- maybe (assertFailure "main library stanza missing") pure (SourceGuard.mainLibraryStanza description)
            mainComponent <- case [component | component <- SourceGuard.componentStanzas description, SourceGuard.componentHeader component == "library"] of
                [component] -> pure component
                _ -> assertFailure "main library component is missing or ambiguous"
            sources <- concat <$> traverse (SourceGuard.listHaskellSources . (packageRoot </>)) (SourceGuard.componentSourceDirs mainComponent)
            sourceContents <- traverse (\path -> (,) path <$> readFile' path) sources
            let entryImporters = [path | (path, body) <- sourceContents, SourceGuard.importsModule "HostBootstrap.Command.LifecycleEntry" body]
            assertBool "qualified imports count as lifecycle entry imports" $
                SourceGuard.importsModule "HostBootstrap.Command.LifecycleEntry" "import qualified HostBootstrap.Command.LifecycleEntry as E"
            assertBool "commented imports do not count" $
                not (SourceGuard.importsModule "HostBootstrap.Command.LifecycleEntry" "-- import HostBootstrap.Command.LifecycleEntry")
            productionTokens <-
                concat
                    <$> traverse
                        (\name -> either assertFailure pure (SourceGuard.haskellDefinitionTokens name (T.unpack commandSource)))
                        ["projectCommandGroup", "runExactProjectUp", "runExactHarnessDestroyProjection"]
            let entryTokens = SourceGuard.haskellTokens (T.unpack entrySource)
                contains fragment tokens = SourceGuard.haskellTokens (T.unpack fragment) `isInfixOf` tokens
                require fragment =
                    assertBool
                        ("Production command lost its exact route: " ++ T.unpack fragment)
                        (contains fragment productionTokens)
                forbid label source fragment =
                    assertBool
                        (label ++ " still contains compatibility shape " ++ T.unpack fragment)
                        (not (contains fragment (SourceGuard.haskellTokens (T.unpack source))))
                count fragment = SourceGuard.countHaskellTokenSequence (SourceGuard.haskellTokens fragment) (unwords productionTokens)
            sort (map (repoRelativePath packageRoot) entryImporters)
                @?= ["src/HostBootstrap/Command.hs", "src/HostBootstrap/Harness/Ownership.hs"]
            assertBool "the lifecycle entry must be a main-library other-module" $
                "HostBootstrap.Command.LifecycleEntry" `elem` SourceGuard.fieldModules "other-modules" mainLibrary
            mapM_
                ( \component ->
                    assertBool "the lifecycle entry must never be exposed" $
                        "HostBootstrap.Command.LifecycleEntry" `notElem` SourceGuard.fieldModules "exposed-modules" (SourceGuard.componentBody component)
                )
                (SourceGuard.componentStanzas description)
            mapM_
                require
                [ "withProjectPlan profile root validated drafts"
                , "withRecoveredProductionProjectPlan profile root verified bound binding recoveredConfig recoveredDrafts"
                , "case withCurrentFrame plan ctx"
                , "SnapshotVerificationError (ModeWrongMode \"production\" \"absent\") -> True"
                , "SnapshotVerificationError (ModeLeaseNotBindable \"production\" \"unbound\") -> True"
                , "LifecycleContext.withValidatedLifecycleContext"
                , "runExactProjectUp"
                , "withRootProjectUpLifecycleEntry"
                , "runRootProjectUpLifecycleEntry"
                , "withRootProjectUpLifecycleEntry exactSpec rootAuthority Authority.ProjectUp verified bound binding lease plan lifecycleContext project (runRootProjectUpLifecycleEntry cfg self handoffScope loadSigningKey loadActivationSigningKey runFailedLocal)"
                , "withBoundProjectDestroyLifecycleEntry exactSpec rootAuthority verified bound binding lease plan lifecycleContext project ( \\entry current -> runRootProjectReverseLifecycleEntry"
                ]
            mapM_
                ( \fragment ->
                    assertBool
                        ("hidden lifecycle entry lost its exact route: " ++ T.unpack fragment)
                        (contains fragment entryTokens)
                )
                [ "withValidatedRootLifecycleContext"
                , "teardownPlan plan current verb"
                , "withAcquisitionJournal"
                , "withCurrentLifecycleCursor journal frame verb"
                , "withRootedPlanCatalogKernel finalized root plan current lifecycleContext"
                , "settleRootedPlanCatalog store catalog"
                , "compareAndSwapProtectedRecord session key ExpectAbsent manifest"
                , "rootedPlanCatalogManifestMatchesKernel catalog (protectedRecordBytes record)"
                , "ProjectAuthority.authorizeRootProject rootAuthority verb verified bound binding lease plan journal executeCursor lifecycleContext project"
                , "ProjectAuthority.authorizeRootProject rootAuthority ProjectDestroy verified bound binding lease plan journal teardownCursor lifecycleContext project"
                , "runChainFromFrameWithDescentFailure cfg self store plan authority cursor"
                , "withTeardownLifecycleCursor cursor"
                ]
            count "withProjectPlan profile root validated drafts" @?= 1
            count "withRecoveredProductionProjectPlan profile root verified bound binding recoveredConfig recoveredDrafts" @?= 1
            count "withRootProjectUpLifecycleEntry" @?= 1
            mapM_
                (\fragment -> assertBool ("Production command retains compatibility shape " ++ T.unpack fragment) (not (contains fragment productionTokens)))
                [ "projectPlanStepPlan"
                , "withLifecyclePlan"
                , "LifecyclePlan"
                , "StepPlan"
                , "HostBootstrap.Chain.Compatibility"
                , "compatibilityStepExecutionFor"
                , "withCompatibilityTeardownPlan"
                , "ProjectAuthority.authorizeRootProject"
                , "runChainFromFrame cfg self store plan"
                , "withCurrentLifecycleCursor"
                ]
            assertBool "Command must import the public Chain facade" (SourceGuard.importsModule "HostBootstrap.Chain" (T.unpack commandSource))
            forbid "Command" commandSource "HostBootstrap.Chain.Compatibility"
            forbid "Reconcile" reconcileSource "compatibilityStepExecutionFor"
            forbid "Teardown" teardownSource "withCompatibilityTeardownPlan"
            forbid "Teardown" teardownSource "compatibilityReverseStepFor"
            mapM_
                ( \component ->
                    assertBool "Cabal retains the Chain compatibility module" $
                        "HostBootstrap.Chain.Compatibility" `notElem` concatMap (\field -> SourceGuard.fieldModules field (SourceGuard.componentBody component)) ["exposed-modules", "other-modules", "reexported-modules"]
                )
                (SourceGuard.componentStanzas description)
            doesFileExist (sourceRoot </> "Chain" </> "Compatibility.hs") >>= (@?= False)
        , testGroup
            "operator refusal precedes lifecycle work"
            [ conditionalCase
                ["CLISpec", "operator refusal precedes lifecycle work"]
                readOnlyRecordsSupported
                verb
                ( withIsolatedProjectConfig $ \paths -> do
                    effects <- newIORef (0 :: Int)
                    let chain :: FixtureFragment
                        chain _ _ =
                            [ reversedBy
                                (\_ _ -> modifyIORef' effects (+ 1) >> pure TeardownReleased)
                                (deployVMStep "count effects" (StepFrame "host-orchestrator-0" "metal") (\_ -> modifyIORef' effects (+ 1) >> pure StepChanged))
                            ]
                        spec = finalized (addSteps chain (builderWith passingSuite (pure ()) []))
                        run action = captureCLIExitStderr $ withArgs ["project", action] (runHostBootstrapCLI spec)
                    if verb == "up" then pure () else fst <$> run "up" >>= (@?= Right ())
                    before <- readProtectedStoreImage (isolatedStoreRoot paths)
                    countBefore <- readIORef effects
                    let records = isolatedStoreRoot paths </> "records"
                    permissions <- getPermissions records
                    (result, diagnostic) <-
                        bracket
                            (setPermissions records permissions{writable = False})
                            (const (setPermissions records permissions))
                            (const (run verb))
                    result @?= Left (ExitFailure 1)
                    assertBool ("reports operator authorization refusal: " ++ T.unpack diagnostic) ("operator authorization refused:" `T.isInfixOf` diagnostic)
                    readProtectedStoreImage (isolatedStoreRoot paths) >>= (@?= before)
                    readIORef effects >>= (@?= countBefore)
                )
                (probeReadOnlyRecords >>= (@?= False))
            | verb <- ["up", "down", "destroy"]
            ]
        , testCase "parentless VM orchestrator cannot enter project up or down" $
            withIsolatedProjectConfig $ \paths -> do
                let config =
                        Fixture.defaultProjectConfig
                            (isolatedProjectName paths)
                            (T.pack (isolatedCanonicalRoot paths))
                            Context.VMOrchestrator
                    run verb =
                        captureCLIExitStderr $
                            withArgs ["project", verb] (runHostBootstrapCLI (specWith passingSuite (pure ()) []))
                Schema.writeProjectConfigFile Fixture.projectConfigCodec (isolatedConfigPath paths) config
                (upResult, upDiagnostic) <- run "up"
                (downResult, downDiagnostic) <- run "down"
                upResult @?= Left (ExitFailure 1)
                downResult @?= Left (ExitFailure 1)
                upDiagnostic @?= downDiagnostic
                assertBool "refusal identifies the host orchestrator command" ("HostOrchestratorCommand" `T.isInfixOf` upDiagnostic)
                doesPathExist (isolatedStoreRoot paths) >>= (@?= False)
        , testGroup
            "child frame refuses operator entry"
            [ testCase verb $
                withIsolatedProjectConfig $ \paths -> do
                    let root = T.pack (isolatedCanonicalRoot paths)
                        parent = Fixture.defaultProjectConfig (isolatedProjectName paths) root HostOrchestrator
                    child <- either assertFailure pure (Fixture.deriveProjectConfigForKind Context.VMOrchestrator parent root)
                    Schema.writeProjectConfigFile Fixture.projectConfigCodec (isolatedConfigPath paths) child
                    (result, diagnostic) <-
                        captureCLIExitStderr $
                            withArgs ["project", verb] (runHostBootstrapCLI (specWith passingSuite (pure ()) []))
                    result @?= Left (ExitFailure 1)
                    assertBool "context gate refuses the operator command" ("HostOrchestratorCommand" `T.isInfixOf` diagnostic)
                    doesPathExist (isolatedStoreRoot paths) >>= (@?= False)
            | verb <- ["up", "down", "destroy"]
            ]
        , testCase "project up fails fast without a sibling context" $
            withPreservedInitSiblings $ \projectName _ -> do
                cfgPath <- Schema.siblingProjectConfigPath projectName
                present <- doesFileExist cfgPath
                if present then removeFile cfgPath else pure ()
                doesFileExist cfgPath >>= (@?= False)
                (result, diagnostic) <-
                    captureCLIExitStderr $
                        withArgs ["project", "up", "--dry-run"] (runHostBootstrapCLI (specWith passingSuite (pure ()) []))
                result @?= Left (ExitFailure 1)
                assertBool "reports the missing sibling configuration" (T.pack ("missing " ++ cfgPath) `T.isInfixOf` diagnostic)
        ]

specWithServices ::
    Maybe String ->
    [(String, IO ())] ->
    ProjectSpec Fixture.ProjectConfig Fixture.TestConfig
specWithServices selected handlers =
    finalized $
        addServices
            (fixtureServiceRegistry selected handlers)
            ( addSteps sampleChain $
                builderWith passingSuite (pure ()) []
            )

fixtureServiceRegistry ::
    Maybe String ->
    [(String, IO ())] ->
    ServiceRegistry Fixture.ProjectConfig
fixtureServiceRegistry selected handlers =
    either (error . show) id $
        serviceRegistry
            [ serviceProgramDefinition
                (either error id (serviceId name))
                (\_ -> Right (if selected == Just name then Just () else Nothing))
                -- The fixture declares a listen-only row: enough that the
                -- selection carries a real declaration, narrow enough that a
                -- widening would show up as a diff here.
                (WithEffect NetworkListenName NoEffects)
                cliServiceResources
                cliServiceBackend
                ( \_ -> withReadyServiceHandles $ \ready -> case lookupAcquiredResource ready "listener" of
                    Nothing -> pure ()
                    Just listener -> serve [(listener, handler)]
                )
            | (name, handler) <- handlers
            ]

data CliServicePayloads

instance ServicePayloads CliServicePayloads where
    type ListenApp CliServicePayloads = IO ()
    type CallRequest CliServicePayloads = ()
    type CallReply CliServicePayloads = ()
    type WorkRequest CliServicePayloads = ()
    type WorkReply CliServicePayloads = ()

withVerifiedServiceRuntime ::
    String ->
    [(String, IO ())] ->
    (ProjectSpec Fixture.ProjectConfig Fixture.TestConfig -> IO ()) ->
    IO ()
withVerifiedServiceRuntime selected = withVerifiedServiceRuntimeNaming selected selected

{- | Like 'withVerifiedServiceRuntime', but the signed activation names @named@ while the
registry's configured selection is @selected@.
-}
withVerifiedServiceRuntimeNaming ::
    String ->
    String ->
    [(String, IO ())] ->
    (ProjectSpec Fixture.ProjectConfig Fixture.TestConfig -> IO ()) ->
    IO ()
withVerifiedServiceRuntimeNaming selected named handlers use =
    withSystemTempDirectory "hostbootstrap-cli-service-runtime" $ \directory -> do
        let draft = serviceRolePlanDraft cliServiceResources
            registry = fixtureServiceRegistry (Just selected) handlers
            spec =
                finalized $
                    addServices registry $
                        addSteps sampleChain $
                            builderWith passingSuite (pure ()) []
            cfg = Fixture.defaultProjectConfig "cli-service-runtime" (T.pack directory) Context.ClusterService
        executable <- getExecutablePath
        binaryBytes <- ByteString.readFile executable
        let binaryDigest = T.pack (show (Hash.hash binaryBytes :: Hash.Digest Hash.SHA256))
        withProductionProjectCodec @Fixture.ProjectConfig @Fixture.FixtureProject $ \baseCodec ->
            withFinalizedServiceRegistry baseCodec registry $ \codec finalizedRegistry -> do
                let roleWire =
                        TextEncoding.encodeUtf8 $
                            either error id $
                                withSelectedServiceProgram
                                    "projection-only"
                                    (inspectLocalContext (Fixture.context cfg))
                                    cfg
                                    finalizedRegistry
                                    (\_ roleCodec selectedRequest _ _ -> renderValidatedServiceRequest roleCodec selectedRequest)
                manifest <-
                    expectRight $
                        activationManifest
                            ( ActivationManifestInput
                                { manifestInputScope = "Production"
                                , manifestInputPlanDigest = "cli-service-plan"
                                , manifestInputSpecDigest = projectCodecSpecDigest codec
                                , manifestInputBinaryDigest = binaryDigest
                                , manifestInputFrame = localCurrentFrame (inspectLocalContext (Fixture.context cfg))
                                , manifestInputRevision = "cli-service-revision"
                                , manifestInputConfigDigest = digestBytes roleWire
                                , manifestInputSecretDigest = activationSecretDigestFromBytes ByteString.empty
                                , manifestInputService = T.pack named
                                , manifestInputRolePlanDigest = rolePlanDraftDigest draft
                                , manifestInputPermittedEffects = ["network-listen"]
                                , manifestInputSecretChannel = "/run/hostbootstrap/empty"
                                }
                            )
                withBrokerFor [manifest] $ \broker store key -> do
                    revision <-
                        expectRight
                            =<< installServiceActivationRevision
                                broker
                                key
                                (directory </> "revisions")
                                manifest
                                roleWire
                                ByteString.empty
                    let keyPath = directory </> "activation.pub"
                    ByteString.writeFile keyPath (activationVerificationKeyBytes key)
                    withEnvironmentBindings
                        [ ("HOSTBOOTSTRAP_SERVICE_ACTIVATION", serviceActivationRevisionPath revision)
                        , ("HOSTBOOTSTRAP_ACTIVATION_KEY", keyPath)
                        , ("HOSTBOOTSTRAP_AUTHORITY_STORE", protectedStoreRoot store)
                        , ("HOSTBOOTSTRAP_SERVICE_DURABLE_ROOT", directory </> "durable")
                        , ("HOSTBOOTSTRAP_SERVICE_INVOCATION_NONCE", "cli-service-instance")
                        ]
                        (use spec)

cliServiceResources :: ServiceResourceBackend
cliServiceResources =
    ServiceResourceBackend
        { serviceRolePlanDraft = either (error . show) id $ do
            request <- mkRoleResourceRequest "listener" False
            rolePlanDraft [request]
        , servicePrerequisite = pure PrereqSatisfied
        , serviceAcquireResource = \_ -> pure Acquired
        , serviceProbeResource = \_ -> pure ProbeReadyNow
        , serviceReleaseResource = \_ -> pure Released
        }

cliServiceBackend :: ServiceBackend CliServicePayloads
cliServiceBackend =
    ServiceBackend
        { backendServe = \pairs -> mapM_ snd pairs >> pure (Right ())
        , backendCallDigest = \_ _ -> Nothing
        , backendWorkDigest = \_ _ -> Nothing
        , backendCall = \_ _ -> pure (Right ())
        , backendWork = \_ _ -> pure (Right ())
        }

{- | Run @service run@ against a genuine signed revision for @selected@ but with another spec, and
assert the refusal names its own reason and no handler runs.
-}
serviceRunRefusal ::
    String ->
    [(String, IO ())] ->
    ProjectSpec Fixture.ProjectConfig Fixture.TestConfig ->
    T.Text ->
    IO ()
serviceRunRefusal selected handlers otherSpec expected =
    withVerifiedServiceRuntime selected handlers $ \_ -> do
        (result, diagnostic) <- captureCLIExitStderr (withArgs ["service", "run"] (runHostBootstrapCLI otherSpec))
        result @?= Left (ExitFailure 1)
        assertBool ("the diagnostic names its own reason " ++ show expected ++ ", saw " ++ T.unpack diagnostic) (expected `T.isInfixOf` diagnostic)

-- | The signed activation names @selected@, which the spec's own registry does not hold.
serviceRunSelfRefusal :: String -> [(String, IO ())] -> T.Text -> IO ()
serviceRunSelfRefusal named handlers expected =
    withVerifiedServiceRuntimeNaming "accelerator" named (("accelerator", pure ()) : handlers) $ \spec -> do
        (result, diagnostic) <- captureCLIExitStderr (withArgs ["service", "run"] (runHostBootstrapCLI spec))
        result @?= Left (ExitFailure 1)
        assertBool ("the diagnostic names its own reason " ++ show expected ++ ", saw " ++ T.unpack diagnostic) (expected `T.isInfixOf` diagnostic)

serviceRunCoordinateRefusal :: [(String, Maybe String)] -> T.Text -> IO ()
serviceRunCoordinateRefusal bindings expected =
    withVerifiedServiceRuntime "accelerator" [("accelerator", pure ())] $ \spec ->
        withMeasuredServiceInstanceEnvironment bindings $ do
            (result, diagnostic) <- captureCLIExitStderr (withArgs ["service", "run"] (runHostBootstrapCLI spec))
            result @?= Left (ExitFailure 1)
            diagnostic @?= expected

assertMeasuredServiceInstanceRefused :: [(String, Maybe String)] -> T.Text -> IO ()
assertMeasuredServiceInstanceRefused instanceBindings expectedDiagnostic = do
    callbackRuns <- newIORef (0 :: Int)
    withVerifiedServiceRuntime "accelerator" [("accelerator", modifyIORef' callbackRuns (+ 1))] $ \spec -> do
        selectedRevision <- lookupEnv "HOSTBOOTSTRAP_SERVICE_ACTIVATION" >>= maybe (assertFailure "the genuine activation revision is absent") pure
        let missingRevision = selectedRevision </> replicate 64 '0'
        doesPathExist missingRevision >>= (@?= False)
        withEnvironmentBindings [("HOSTBOOTSTRAP_SERVICE_ACTIVATION", missingRevision)] $
            withMeasuredServiceInstanceEnvironment instanceBindings $ do
                (result, diagnostic) <- captureCLIExitStderr (withArgs ["service", "run"] (runHostBootstrapCLI spec))
                result @?= Left (ExitFailure 1)
                let observedDiagnostic =
                        if os == "mingw32"
                            then "service run: supply exactly Kubernetes pod UID plus restart count, or one host-service invocation nonce\n"
                            else expectedDiagnostic
                diagnostic @?= observedDiagnostic
    readIORef callbackRuns >>= (@?= 0)

withMeasuredServiceInstanceEnvironment :: [(String, Maybe String)] -> IO result -> IO result
withMeasuredServiceInstanceEnvironment bindings action =
    bracket
        (traverse (\(name, _) -> do old <- BlankEnvironment.getEnv name; pure (name, old)) bindings)
        (mapM_ restore)
        ( \_ -> do
            mapM_ restore bindings
            rawValues <- traverse (\(name, _) -> do value <- BlankEnvironment.getEnv name; pure (name, value)) bindings
            rawValues @?= bindings
            ordinaryValues <- traverse (\(name, _) -> do value <- lookupEnv name; pure (name, value)) bindings
            let expectedOrdinaryValues =
                    [(name, if os == "mingw32" && value == Just "" then Nothing else value) | (name, value) <- bindings]
            ordinaryValues @?= expectedOrdinaryValues
            action
        )
  where
    restore (name, Just value) = BlankEnvironment.setEnv name value True
    restore (name, Nothing) = unsetEnv name

withEnvironmentBindings :: [(String, String)] -> IO result -> IO result
withEnvironmentBindings bindings action = do
    previous <- traverse (\(name, _) -> do old <- lookupEnv name; pure (name, old)) bindings
    mapM_ (uncurry setEnv) bindings
    action `finally` mapM_ restore previous
  where
    restore (name, Just old) = setEnv name old
    restore (name, Nothing) = unsetEnv name

digestBytes :: ByteString.ByteString -> T.Text
digestBytes bytes = T.pack (show (Hash.hash bytes :: Hash.Digest Hash.SHA256))

{- | One additive step fragment. Rank-2 in the admitted root, so a fragment can
derive project-relative paths from it without ever seeing its phantoms.
-}
type FixtureFragment =
    forall scope rootId.
    CanonicalProjectRoot scope rootId ->
    Fixture.ProjectConfig scope ->
    [Step]

-- A compile-time-only generative run index for the scope-polymorphic planner
-- case above. No authority is minted from this descriptive fixture type.
data HarnessPlanRun

-- A one-step demo-shaped chain used to prove `project up --dry-run` renders.
sampleChain :: FixtureFragment
sampleChain _ _ =
    [deployVMStep "launch the VM" (StepFrame "host-orchestrator-0" "metal") (const (pure StepChanged))]

fixtureProjectStepId :: String -> ProjectStepId
fixtureProjectStepId = either error id . projectStepId

-- Harness derives its authority store from the working directory. A runtime
-- case therefore owns a fresh working directory, and leaves any operator store
-- under the suite's original directory untouched.
harnessCoreFailedUpCase :: IO ()
harnessCoreFailedUpCase = withIsolatedHarnessState $ do
    projectName <- executableProjectName
    testPath <- Schema.siblingTestConfigPath projectName
    stateRoot <- getCurrentDirectory
    let storeRoot = stateRoot </> ".hostbootstrap" </> "authority" </> T.unpack projectName
        chain :: FixtureFragment
        chain _ _ =
            [ deployKindStep "fixture cluster" (StepFrame "host-orchestrator-0" "metal") (\_ -> pure StepChanged)
            , projectStep
                (fixtureProjectStepId "harness-after-cluster-failure")
                ProjectManagedReverse
                "fail after cluster"
                (StepFrame "host-orchestrator-0" "metal")
                (\_ -> pure (StepConflict "ready" "failed" "fixture forward failure"))
            ]
        spec = finalized (addSteps chain (builderWithHarnessContext stateRoot projectName passingSuite (pure ()) []))
    ( do
            initialized <- try (withArgs ["test", "init"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
            initialized @?= Right ()
            result <- try (withArgs Fixture.fixtureFullRunArgs (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
            result @?= Left (ExitFailure 1)
            records <- readProtectedStoreImage storeRoot
            assertBool
                "the failed-Up report defers the acquired core cluster to Harness reverse"
                ( any
                    ( \record@(key, _, _) ->
                        "lifecycle-child." `T.isPrefixOf` key
                            && recordImageContains "core:deploy-kind" record
                            && recordImageContains "deferred to the Harness reverse owner" record
                    )
                    records
                )
        )
        `finally` removeFile testPath

withIsolatedHarnessState :: IO result -> IO result
withIsolatedHarnessState action =
    withSystemTempDirectory "hostbootstrap-cli-harness" $ \stateRoot ->
        withCurrentDirectory stateRoot action

{- | One CLI invocation gets its own absolute canonical root and therefore its
own protected Production store.  The executable-sibling config path is fixed
by the real CLI contract, but no durable authority row is shared with another
case.
-}
data IsolatedProductionPaths = IsolatedProductionPaths
    { isolatedProjectName :: T.Text
    , isolatedConfigPath :: FilePath
    , isolatedCanonicalRoot :: FilePath
    , isolatedStoreRoot :: FilePath
    }

-- Probe the same temporary filesystem used by the cases, including effective
-- principal and ACL behavior; a permissions bit alone is not sufficient.
{-# NOINLINE readOnlyRecordsSupported #-}
readOnlyRecordsSupported :: Bool
readOnlyRecordsSupported = unsafePerformIO probeReadOnlyRecords

probeReadOnlyRecords :: IO Bool
probeReadOnlyRecords =
    withSystemTempDirectory "hostbootstrap-readonly-capability" $ \directory -> do
        permissions <- getPermissions directory
        changed <- try @IOException (setPermissions directory permissions{writable = False})
        case changed of
            Left failure
                | isPermissionError failure -> pure False
                | otherwise -> ioError failure
            Right () ->
                ( do
                    probe <-
                        try @IOException $
                            bracket
                                (openBinaryTempFile directory ".write-probe")
                                (\(path, handle) -> hClose handle `finally` removeFile path)
                                (const (pure ()))
                    case probe of
                        Left failure
                            | isPermissionError failure -> pure True
                            | otherwise -> ioError failure
                        Right () -> pure False
                )
                    `finally` setPermissions directory permissions

cliChartStep :: StepAction -> Step
cliChartStep action =
    declaresChartWorkloadResource
        (Fixture.chartWorkloadFixture "sha256:chart" "demo" "demo-system" "sha256:values" "registry.example/demo@sha256:image" "workload/demo" "sha256:workload" "host-orchestrator-0" "api" ["namespace:demo-system", "deployment:demo"])
        (deployChartStep "observe chart" (StepFrame "host-orchestrator-0" "metal") action)

productionUpMigrationCase :: IO ()
productionUpMigrationCase =
    withProductionRevisionFixture $ \paths up -> do
        up
        prior <- readProtectedStoreImage (isolatedStoreRoot paths)
        (_, _, oldLease) <- expectSingleRecord "lease." prior
        (sourceSpec, sourcePlan) <- case ByteStringChar8.split '\t' oldLease of
            ["bound", _, spec, digest] -> pure (spec, digest)
            _ -> assertFailure "the first public Up must bind a normal revision"
        let original = Fixture.defaultProjectConfig (isolatedProjectName paths) (T.pack (isolatedCanonicalRoot paths)) HostOrchestrator
            candidate = original{Fixture.resources = Fixture.Resources 5 "8GiB" "20GiB"}
        Schema.writeProjectConfigFile Fixture.projectConfigCodec (isolatedConfigPath paths) candidate
        up
        after <- readProtectedStoreImage (isolatedStoreRoot paths)
        (_, _, newLease) <- expectSingleRecord "lease." after
        (_, _, revision) <- expectSingleRecord "migration." after
        let retained prefix = recordsWithPrefix prefix after @?= recordsWithPrefix prefix prior
        assertRecordCount "acquisition." 1 prior
        assertRecordCount "catalog.." 1 prior
        retained "acquisition."
        retained "catalog.."
        assertRecordCount "acquisition-migration." 1 after
        assertRecordCount "catalog-migration.." 1 after
        assertRecordCount "prospective." 1 after
        case ByteStringChar8.split '\t' newLease of
            ["migrated", _, key, recordSetDigest, oldSpec, oldPlan, newSpec, newPlan] -> do
                (oldSpec, oldPlan) @?= (sourceSpec, sourcePlan)
                newSpec @?= sourceSpec
                assertBool "the updated config must select a different plan" (oldPlan /= newPlan)
                key @?= "production." <> oldPlan <> "." <> newPlan
                revision @?= "completed\t" <> key
                let encoded field = Builder.word64BE (fromIntegral (ByteString.length field)) <> Builder.byteString field
                    sourceSet =
                        LazyByteString.toStrict $
                            Builder.toLazyByteString $
                                encoded "hostbootstrap/resource-record-set" <> encoded oldPlan
                recordSetDigest @?= TextEncoding.encodeUtf8 (digestBytes sourceSet)
            _ -> assertFailure "the second public Up must retain the migration barrier"
        up
        replayed <- readProtectedStoreImage (isolatedStoreRoot paths)
        forM_ ["acquisition.", "catalog..", "acquisition-migration.", "catalog-migration..", "lease.", "migration.", "prospective."] $ \prefix ->
            recordsWithPrefix prefix replayed @?= recordsWithPrefix prefix after

productionUpSameRevisionCase :: IO ()
productionUpSameRevisionCase =
    withProductionRevisionFixture $ \paths up -> do
        up
        up
        after <- readProtectedStoreImage (isolatedStoreRoot paths)
        assertRecordCount "prospective." 0 after
        assertRecordCount "migration." 0 after

productionUpMigrationRestartCase :: IO ()
productionUpMigrationRestartCase =
    forM_ [("prefix", "incomplete"), ("frozen", "incomplete"), ("committed", "completed")] $ \(boundary, revisionKind) ->
        forM_ [False, True] $ \editAfterInterruption ->
            withProductionRevisionFixture $ \paths up -> do
                up
                let root = isolatedCanonicalRoot paths
                    config = Fixture.defaultProjectConfig (isolatedProjectName paths) (T.pack root) HostOrchestrator
                    candidate = config{Fixture.resources = Fixture.Resources 5 "8GiB" "20GiB"}
                    changed = config{Fixture.resources = Fixture.Resources 6 "8GiB" "20GiB"}
                    readImage = readProtectedStoreImage (isolatedStoreRoot paths)
                Schema.writeProjectConfigFile Fixture.projectConfigCodec (isolatedConfigPath paths) candidate
                interceptor <- compileMigrationWriteInterceptor root
                executable <- getExecutablePath
                inherited <- getEnvironment
                let child = proc executable ["--hostbootstrap-production-migration-probe", "up"]
                    instrumentation = [("LD_PRELOAD", interceptor), ("HOSTBOOTSTRAP_FIXTURE_MIGRATION_BOUNDARY", boundary)]
                    clean = filter ((`notElem` map fst instrumentation) . fst) inherited
                (stopped, output, diagnostic) <- readCreateProcessWithExitCode child{env = Just (instrumentation <> clean)} ""
                assertBool (show stopped <> ": " <> output <> diagnostic) (stopped == ExitFailure (-9))
                before <- readImage
                (_, _, barrier) <- expectSingleRecord "migration." before
                assertBool
                    "the expected migration state was not durable at interruption"
                    ((revisionKind <> "\t") `ByteString.isPrefixOf` barrier)
                when (boundary == "prefix") $ do
                    (_, _, lease) <- expectSingleRecord "lease." before
                    assertBool "the retained incomplete lease is still bound" (ByteString.isPrefixOf "bound\t" lease)
                if editAfterInterruption
                    then do
                        Schema.writeProjectConfigFile Fixture.projectConfigCodec (isolatedConfigPath paths) changed
                        (refused, _, reason) <- readCreateProcessWithExitCode child{env = Just clean} ""
                        assertBool
                            ("the changed candidate was not refused: " <> reason)
                            (refused /= ExitSuccess && "expected " `isPrefixOf` reason && " but the persisted record says " `isInfixOf` reason)
                        readImage >>= (@?= before)
                    else do
                        (resumed, _, reason) <- readCreateProcessWithExitCode child{env = Just clean} ""
                        assertBool ("the exact candidate did not resume: " <> reason) (resumed == ExitSuccess)
                        after <- readImage
                        (_, _, lease) <- expectSingleRecord "lease." after
                        case ByteStringChar8.split '\t' lease of
                            ["migrated", _, key, _, _, _, _, _] -> do
                                (_, _, revision) <- expectSingleRecord "migration." after
                                revision @?= "completed\t" <> key
                            _ -> assertFailure "the resumed candidate did not retain its migrated lease"
                        assertRecordCount "catalog-migration.." 1 after

productionMigrationReversePreparationCases :: IO ()
productionMigrationReversePreparationCases =
    forM_ ["prefix", "frozen", "committed"] $ \boundary ->
        withProductionRevisionFixture $ \paths up -> do
            up
            let root = isolatedCanonicalRoot paths
                config = Fixture.defaultProjectConfig (isolatedProjectName paths) (T.pack root) HostOrchestrator
                candidate = config{Fixture.resources = Fixture.Resources 5 "8GiB" "20GiB"}
                image = readProtectedStoreImage (isolatedStoreRoot paths)
            acquired <- image
            (_, _, oldLease) <- expectSingleRecord "lease." acquired
            original <- case ByteStringChar8.split '\t' oldLease of
                ["bound", _, _, plan] -> expectRight (TextEncoding.decodeUtf8' plan)
                _ -> assertFailure "the source Production lease is not bound"
            Schema.writeProjectConfigFile Fixture.projectConfigCodec (isolatedConfigPath paths) candidate
            interceptor <- compileMigrationWriteInterceptor root
            executable <- getExecutablePath
            inherited <- getEnvironment
            let instrumentation = [("LD_PRELOAD", interceptor), ("HOSTBOOTSTRAP_FIXTURE_MIGRATION_BOUNDARY", boundary)]
                clean = filter ((notElemIn instrumentation) . fst) inherited
                command = proc executable ["--hostbootstrap-production-migration-probe", "up"]
            (killed, _, diagnostic) <- readCreateProcessWithExitCode command{env = Just (instrumentation <> clean)} ""
            assertBool diagnostic (killed == ExitFailure (-9))
            removeFile (isolatedConfigPath paths)
            store <- expectRight =<< openProtectedStore (isolatedStoreRoot paths)
            selected <-
                expectRight
                    =<< withInstalledProjectIdentity
                        (isolatedProjectName paths)
                        ( \project ->
                            if boundary /= "committed"
                                then
                                    expectRight
                                        =<< withPreparedProductionMigrationReverse
                                            store
                                            project
                                            Authority.ProjectDown
                                            root
                                            (const (Right ()))
                                            (assertFailure "unexpected settled Down")
                                            ( \authority lease snapshot _ source resources _signing finish -> do
                                                expectRight =<< settleEmptyProductionMigrationReverseKernel snapshot source resources finish
                                                pure (Authority.projectVerbName (Authority.rootAuthorityVerb authority), boundRunLeasePlanDigest lease, planSnapshotPlanDigest snapshot, planSnapshotPlanDigest source)
                                            )
                                else
                                    expectRight
                                        =<< withPreparedProductionMigrationReverse
                                            store
                                            project
                                            Authority.ProjectDestroy
                                            root
                                            (const (Right ()))
                                            (assertFailure "unexpected settled Destroy")
                                            ( \authority lease snapshot _ source resources _signing finish -> do
                                                expectRight =<< settleEmptyProductionMigrationReverseKernel snapshot source resources finish
                                                pure (Authority.projectVerbName (Authority.rootAuthorityVerb authority), boundRunLeasePlanDigest lease, planSnapshotPlanDigest snapshot, planSnapshotPlanDigest source)
                                            )
                        )
            durable <- image
            (_, _, revised) <- expectSingleRecord "migration." durable
            (_, _, lease) <- expectSingleRecord "lease." durable
            case (boundary, selected, ByteStringChar8.split '\t' lease) of
                (branch, Just ("down", plan, snapshot, source), ["bound", _, _, recorded]) | branch /= "committed" -> do
                    (plan, snapshot, recorded) @?= (original, original, TextEncoding.encodeUtf8 original)
                    source @?= original
                    revised @?= "normal"
                    assertRecordCount "mode." 1 durable
                ("committed", Just ("destroy", plan, snapshot, source), ["closed", _]) -> do
                    plan @?= snapshot
                    source @?= original
                    assertBool "completed activation uses the persisted candidate" (plan /= original)
                    revised @?= "completed\tproduction." <> TextEncoding.encodeUtf8 original <> "." <> TextEncoding.encodeUtf8 plan
                    assertRecordCount "mode." 0 durable
                other -> assertFailure ("unexpected configless migration preparation: " <> show other)
            doesFileExist (isolatedConfigPath paths) >>= (@?= False)
            repeated <-
                expectRight
                    =<< withInstalledProjectIdentity
                        (isolatedProjectName paths)
                        ( \project ->
                            if boundary /= "committed"
                                then
                                    expectRight
                                        =<< withPreparedProductionMigrationReverse
                                            store
                                            project
                                            Authority.ProjectDown
                                            root
                                            (const (Right ()))
                                            (pure "settled")
                                            (\_ _ _ _ _ _ _ _ -> assertFailure "terminal Down cannot rerun the forest")
                                else
                                    expectRight
                                        =<< withPreparedProductionMigrationReverse
                                            store
                                            project
                                            Authority.ProjectDestroy
                                            root
                                            (const (Right ()))
                                            (pure "settled")
                                            (\_ _ _ _ _ _ _ _ -> assertFailure "terminal Destroy cannot rerun the forest")
                        )
            repeated @?= Just ("settled" :: String)
            image >>= (@?= durable)
  where
    notElemIn pairs key = all ((/= key) . fst) pairs

productionMigrationReverseCommandCases :: IO ()
productionMigrationReverseCommandCases =
    forM_ [("prefix", "down"), ("frozen", "down"), ("committed", "destroy")] $ \(boundary, reverseVerb) ->
        forM_ [False, True] $ \editConfig ->
            withProductionRevisionFixture $ \paths up -> do
                up
                let root = isolatedCanonicalRoot paths
                    config = Fixture.defaultProjectConfig (isolatedProjectName paths) (T.pack root) HostOrchestrator
                    candidate = config{Fixture.resources = Fixture.Resources 5 "8GiB" "20GiB"}
                    different = config{Fixture.resources = Fixture.Resources 6 "8GiB" "20GiB"}
                    configPath = isolatedConfigPath paths
                    image = readProtectedStoreImage (isolatedStoreRoot paths)
                Schema.writeProjectConfigFile Fixture.projectConfigCodec configPath candidate
                interceptor <- compileMigrationWriteInterceptor root
                executable <- getExecutablePath
                inherited <- getEnvironment
                let instrumentation = [("LD_PRELOAD", interceptor), ("HOSTBOOTSTRAP_FIXTURE_MIGRATION_BOUNDARY", boundary)]
                    clean = filter ((\key -> all ((/= key) . fst) instrumentation) . fst) inherited
                    invoke verb environment =
                        readCreateProcessWithExitCode
                            (proc executable ["--hostbootstrap-production-migration-probe", verb])
                                { Process.cwd = Just root
                                , env = Just environment
                                }
                            ""
                (killed, _, diagnostic) <- invoke "up" (instrumentation <> clean)
                assertBool diagnostic (killed == ExitFailure (-9))
                edited <-
                    if editConfig
                        then Schema.writeProjectConfigFile Fixture.projectConfigCodec configPath different >> (Just <$> ByteString.readFile configPath)
                        else removeFile configPath >> pure Nothing
                let reverseBoundary = if reverseVerb == "down" then "reverse-pending" else "reverse-terminal"
                (interrupted, _, reverseDiagnostic) <-
                    invoke
                        reverseVerb
                        ([("LD_PRELOAD", interceptor), ("HOSTBOOTSTRAP_FIXTURE_MIGRATION_BOUNDARY", reverseBoundary)] <> clean)
                assertBool ("the native reverse boundary was not reached: " <> reverseDiagnostic) (interrupted == ExitFailure (-9))
                (finished, _, reason) <- invoke reverseVerb clean
                assertBool ("public reverse recovery refused: " <> reason) (finished == ExitSuccess)
                terminal <- image
                (_, _, lease) <- expectSingleRecord "lease." terminal
                assertBool "the selected lease reached its terminal state" $
                    ByteString.isPrefixOf (if reverseVerb == "down" then "bound\t" else "closed\t") lease
                assertRecordCount "mode." (if reverseVerb == "down" then 1 else 0) terminal
                (retried, _, retryReason) <- invoke reverseVerb clean
                assertBool ("terminal reverse retry refused: " <> retryReason) (retried == ExitSuccess)
                image >>= (@?= terminal)
                when (reverseVerb == "down") $ do
                    (destroyed, _, destroyReason) <- invoke "destroy" clean
                    assertBool ("Destroy after configless Down refused: " <> destroyReason) (destroyed == ExitSuccess)
                    destroyedImage <- image
                    assertRecordCount "mode." 0 destroyedImage
                    (_, _, finalLease) <- expectSingleRecord "lease." destroyedImage
                    assertBool "following Destroy closed the restored lease" (ByteString.isPrefixOf "closed\t" finalLease)
                case edited of
                    Nothing -> doesFileExist configPath >>= (@?= False)
                    Just exact -> ByteString.readFile configPath >>= (@?= exact)

compileMigrationWriteInterceptor :: FilePath -> IO FilePath
compileMigrationWriteInterceptor root = do
    let source = root </> "migration-write-interceptor.c"
        library = root </> "migration-write-interceptor.so"
    writeFile source $
        unlines
            [ "#define _GNU_SOURCE"
            , "#include <dlfcn.h>"
            , "#include <fcntl.h>"
            , "#include <signal.h>"
            , "#include <stdlib.h>"
            , "#include <string.h>"
            , "#include <unistd.h>"
            , "int rename(const char *source, const char *target) {"
            , "  static int (*publish)(const char *, const char *);"
            , "  if (!publish) publish = dlsym(RTLD_NEXT, \"rename\");"
            , "  const char *stage = getenv(\"HOSTBOOTSTRAP_FIXTURE_MIGRATION_BOUNDARY\");"
            , "  int crash = 0;"
            , "  if (stage && strstr(target, \"/.hostbootstrap/authority/\")) {"
            , "    int frozen = !strcmp(stage, \"frozen\");"
            , "    int prefix = !strcmp(stage, \"prefix\");"
            , "    int reverse_pending = !strcmp(stage, \"reverse-pending\");"
            , "    int reverse_terminal = !strcmp(stage, \"reverse-terminal\");"
            , "    const char *key = prefix ? \"/migration.\" : frozen || reverse_terminal ? \"/lease.\""
            , "                     : reverse_pending ? \"/reverse-root.\" : \"/acquisition-migration.\";"
            , "    const char *marker = prefix ? \"incomplete\\t\" : frozen ? \"frozen\\t\""
            , "                        : reverse_pending ? \"production-migration-reverse-v1\\tpending\\t\""
            , "                        : reverse_terminal ? \"closed\\t\" : \"acquisition-journal-v1\";"
            , "    if (strstr(target, key)) {"
            , "      char bytes[16384];"
            , "      int fd = open(source, O_RDONLY);"
            , "      if (fd >= 0) {"
            , "        ssize_t size = read(fd, bytes, sizeof(bytes)); close(fd);"
            , "        crash = size > 0 && memmem(bytes, size, marker, strlen(marker));"
            , "      }"
            , "    }"
            , "  }"
            , "  int result = publish(source, target);"
            , "  if (crash && result == 0) { kill(getpid(), SIGKILL); _exit(99); }"
            , "  return result;"
            , "}"
            ]
    compiler <- findExecutable "gcc" >>= maybe (assertFailure "the C compiler is unavailable") pure
    (status, _, diagnostic) <- readProcessWithExitCode compiler ["-shared", "-fPIC", "-O2", "-o", library, source, "-ldl"] ""
    assertBool diagnostic (status == ExitSuccess)
    pure library

runProductionMigrationProbe :: String -> IO ()
runProductionMigrationProbe verb =
    withArgs ["project", verb] (runHostBootstrapCLI productionRevisionSpec)

productionRevisionSpec :: ProjectSpec Fixture.ProjectConfig Fixture.TestConfig
productionRevisionSpec =
    finalized (addSteps chain (builderWith passingSuite (pure ()) []))
  where
    chain :: FixtureFragment
    chain _ _ =
        [ projectStep
            (fixtureProjectStepId "migrated-revision")
            PreserveOnReverse
            "activate revision"
            (StepFrame "host-orchestrator-0" "Host")
            (const (pure StepChanged))
        ]

withProductionRevisionFixture :: (IsolatedProductionPaths -> IO () -> IO ()) -> IO ()
withProductionRevisionFixture use =
    withIsolatedProjectConfig $ \paths -> do
        let up = do
                (result, diagnostic) <- captureCLIExitStderr (runProductionMigrationProbe "up")
                assertBool ("public Up refused: " <> T.unpack diagnostic) (result == Right ())
        use paths up

withIsolatedProjectConfig :: (IsolatedProductionPaths -> IO result) -> IO result
withIsolatedProjectConfig use =
    withSystemTempDirectory "hostbootstrap-cli-production" $ \configuredRoot -> do
        projectName <- executableProjectName
        configPath <- Schema.siblingProjectConfigPath projectName
        rooted <-
            withCanonicalProjectRoot
                configPath
                configuredRoot
                (pure . canonicalProjectRootPath)
        canonicalRoot <- either (assertFailure . show) pure rooted
        let config =
                Fixture.defaultProjectConfig
                    projectName
                    (T.pack canonicalRoot)
                    HostOrchestrator
            cleanup = removeIfPresent configPath
        ( do
                Schema.writeProjectConfigFile Fixture.projectConfigCodec configPath config
                use
                    IsolatedProductionPaths
                        { isolatedProjectName = projectName
                        , isolatedConfigPath = configPath
                        , isolatedCanonicalRoot = canonicalRoot
                        , isolatedStoreRoot =
                            canonicalRoot
                                </> ".hostbootstrap"
                                </> "authority"
                                </> T.unpack projectName
                        }
            )
            `finally` cleanup
  where
    removeIfPresent path = do
        present <- doesFileExist path
        if present then removeFile path else pure ()

type ProtectedRecordImage = (T.Text, Word64, ByteString.ByteString)

-- Materialize the exact new Pending boundary in an isolated fixture, as if
-- the process died after its CAS but before allocating the Destroy epoch.
pendingDestroyAfterDown :: ByteString.ByteString -> IO ByteString.ByteString
pendingDestroyAfterDown bytes = do
    let magic = "HOSTBOOTSTRAP-REVERSE-ROOT"
        header =
            LazyByteString.toStrict . Builder.toLazyByteString $
                Builder.byteString magic <> Builder.word64BE 1 <> Builder.word64BE 28
        readFields :: Int -> ByteString.ByteString -> Either String [ByteString.ByteString]
        readFields 0 rest
            | ByteString.null rest = Right []
        readFields count rest
            | count > 0
            , ByteString.length rest >= 8 =
                let (encodedSize, payload) = ByteString.splitAt 8 rest
                    size = ByteString.foldl' (\value byte -> value * 256 + fromIntegral byte) (0 :: Word64) encodedSize
                 in if size <= fromIntegral (ByteString.length payload)
                        then
                            let (field, remaining) = ByteString.splitAt (fromIntegral size) payload
                             in (field :) <$> readFields (count - 1) remaining
                        else Left "truncated reverse-root fixture field"
        readFields _ _ = Left "invalid reverse-root fixture framing"
    ByteString.take (ByteString.length header) bytes @?= header
    fields <- either assertFailure pure (readFields 28 (ByteString.drop (ByteString.length header) bytes))
    length fields @?= 28
    take 2 fields @?= ["terminal", "down"]
    let pending = ["pending", "destroy"] ++ take 17 (drop 2 fields) ++ drop 24 fields
        frame field = Builder.word64BE (fromIntegral (ByteString.length field)) <> Builder.byteString field
    pure . LazyByteString.toStrict . Builder.toLazyByteString $
        Builder.byteString magic <> Builder.word64BE 1 <> Builder.word64BE 23 <> foldMap frame pending

readProtectedStoreImage :: FilePath -> IO [ProtectedRecordImage]
readProtectedStoreImage storeRoot = do
    store <- openProtectedStore storeRoot >>= either (assertFailure . show) pure
    entered <-
        withProtectedEntry store $ \session -> do
            keys <- listProtectedRecords session >>= either (assertFailure . show) pure
            rows <-
                mapM
                    ( \key -> do
                        observed <- readProtectedRecord session key >>= either (assertFailure . show) pure
                        record <-
                            maybe
                                (assertFailure ("protected record disappeared: " ++ T.unpack (recordKeyText key)))
                                pure
                                observed
                        pure
                            ( recordKeyText key
                            , recordVersionWord (protectedRecordVersion record)
                            , protectedRecordBytes record
                            )
                    )
                    keys
            pure (Right rows)
    either (assertFailure . show) pure entered

recordsWithPrefix :: T.Text -> [ProtectedRecordImage] -> [ProtectedRecordImage]
recordsWithPrefix prefix = filter (T.isPrefixOf prefix . recordImageKey)
  where
    recordImageKey (key, _, _) = key

assertRecordCount :: T.Text -> Int -> [ProtectedRecordImage] -> IO ()
assertRecordCount prefix expected image =
    length (recordsWithPrefix prefix image) @?= expected

expectSingleRecord :: T.Text -> [ProtectedRecordImage] -> IO ProtectedRecordImage
expectSingleRecord prefix image =
    case recordsWithPrefix prefix image of
        [record] -> pure record
        observed ->
            assertFailure
                ( "expected one protected record with prefix "
                    ++ T.unpack prefix
                    ++ ", observed "
                    ++ show (map (\(key, _, _) -> key) observed)
                )

-- | The shipped recovery observation re-admits the exact plan and runs only the named observer.
recoveryObservationInterpreterCase :: TestTree
recoveryObservationInterpreterCase =
    testCase "the shipped recovery observation runs only the exact admitted step's observer" $
        withIsolatedProjectConfig $ \paths -> do
            effects <- newIORef (0 :: Int)
            observed <- newIORef ([] :: [(T.Text, T.Text)])
            observer <- either assertFailure pure $
                mkRecoveryObserver "fixture-inspector" 2 NoDelayedEffect $ \operation frame -> do
                    modifyIORef' observed (++ [(operation, frame)])
                    pure (RecoveryEffectPresent "fixture-identity")
            let chain =
                    [ observesRecoveryWith observer $
                        projectStep
                            (fixtureProjectStepId "observed-effect")
                            ProjectManagedReverse
                            "an effect a crash may have interrupted"
                            (StepFrame "host-orchestrator-0" "metal")
                            (\_ -> modifyIORef' effects (+ 1) >> pure StepChanged)
                    ]
                spec = finalized (addSteps (\_ _ -> chain) (builderWith passingSuite (pure ()) []))
            withRecoveryObservationSeed paths spec $ \finalizedSpec config plan -> do
                let digest = stablePlanSnapshotDigest (renderSnapshot plan)
                    request frame operation planDigest name revision =
                        RootedWire.RecoveryObservationRequest
                            (TestLifecyclePlan.projectPlanProfileNameKernel plan)
                            (TestLifecyclePlan.projectPlanProfileEpochKernel plan)
                            (TestLifecyclePlan.projectPlanProfileProjectNameKernel plan)
                            (TestLifecyclePlan.projectPlanProfileStoreIdentityKernel plan)
                            planDigest
                            frame
                            operation
                            3
                            4
                            name
                            revision
                            config
                    ask frame operation planDigest name revision = do
                        wire <-
                            either
                                (assertFailure . T.unpack)
                                pure
                                (RootedWire.renderRecoveryObservationRequestKernel (request frame operation planDigest name revision))
                        CLI.interpretProjectFrameTransaction finalizedSpec wire
                    exact = ask "host-orchestrator-0" "project:observed-effect" digest "fixture-inspector" 2
                    refused label expected outcome = case outcome of
                        Left detail -> assertBool (label <> ": " <> T.unpack detail) (expected `T.isInfixOf` detail)
                        Right _ -> assertFailure (label <> " was answered")
                answer <- exact >>= either (assertFailure . T.unpack) pure
                RootedWire.readRootedRecoveryObservationKernel answer
                    @?= Right (RootedWire.RootedRecoveryObservation "project:observed-effect" 3 4 "fixture-inspector" 2 (RootedWire.RootedRecoveryPresent "fixture-identity"))
                readIORef observed >>= (@?= [("project:observed-effect", "host-orchestrator-0")])
                refused "another frame" "the local frame differs" =<< ask "vm-orchestrator-1" "project:observed-effect" digest "fixture-inspector" 2
                refused "another operation" "no such admitted operation" =<< ask "host-orchestrator-0" "project:other-effect" digest "fixture-inspector" 2
                refused "another plan digest" "stable plan digest" =<< ask "host-orchestrator-0" "project:observed-effect" (T.replicate 64 "0") "fixture-inspector" 2
                refused "another observer" "observer differs" =<< ask "host-orchestrator-0" "project:observed-effect" digest "other-inspector" 2
                refused "a stale revision" "observer differs" =<< ask "host-orchestrator-0" "project:observed-effect" digest "fixture-inspector" 1
                -- Only the one matching act ran the observer, and nothing ran the step's effect.
                readIORef observed >>= (@?= [("project:observed-effect", "host-orchestrator-0")])
                readIORef effects >>= (@?= 0)
                -- Another act's bytes fall through to the closed core interpreters, not the observer.
                fallthrough <- CLI.interpretProjectFrameTransaction finalizedSpec "hostbootstrap/ownership/request/v1"
                assertBool
                    "an ownership act reached the recovery observer"
                    (either (not . ("recovery observation" `T.isInfixOf`)) (const True) fallthrough)
                readIORef observed >>= (@?= [("project:observed-effect", "host-orchestrator-0")])

recordImageFields :: ProtectedRecordImage -> [T.Text]
recordImageFields (_, _, bytes) =
    map (T.pack . ByteStringChar8.unpack) (ByteStringChar8.split '\t' bytes)

recordImageContains :: T.Text -> ProtectedRecordImage -> Bool
recordImageContains needle (_, _, bytes) =
    TextEncoding.encodeUtf8 needle `ByteString.isInfixOf` bytes

{- | Admit the exact finalized Production plan the CLI will reconstruct from
the same static spec and on-disk config.  The callback cannot retain any of the
fresh local identities.
-}
withExactSeedPlan ::
    IsolatedProductionPaths ->
    ProjectSpec Fixture.ProjectConfig Fixture.TestConfig ->
    ( forall projectId brokerGeneration specDigest planId configId rootId.
      ProtectedStore ->
      InstalledProjectIdentity projectId ->
      ProductionRoot projectId brokerGeneration Authority.VerbUp ->
      CanonicalProjectRoot (V.Production projectId) rootId ->
      ProjectPlan
        (V.Production projectId)
        specDigest
        planId
        configId
        Fixture.ProjectConfig ->
      Context.BinaryContext ->
      IO result
    ) ->
    IO result
withExactSeedPlan paths spec use = do
    store <- openProtectedStore (isolatedStoreRoot paths) >>= either (assertFailure . show) pure
    installed <-
        withInstalledProjectIdentity (isolatedProjectName paths) $ \(project :: InstalledProjectIdentity projectId) -> do
            rooted <-
                withCanonicalProjectRoot
                    (isolatedConfigPath paths)
                    (isolatedCanonicalRoot paths)
                    ( \(root :: CanonicalProjectRoot (V.Production projectId) rootId) -> do
                        started <-
                            withProductionRoot store project Authority.ProjectUp $ \productionRoot -> do
                                let rootAuthority = productionRootAuthority productionRoot
                                    unbound = productionRootUnboundLease productionRoot
                                profiled <-
                                    withProductionLifecycleProfile
                                        (Authority.rootScopeAuthority rootAuthority)
                                        (productionActiveMode (productionRootModeLease productionRoot))
                                        unbound
                                        ( \profile ->
                                            withProductionProjectCodec @Fixture.ProjectConfig @projectId $ \baseCodec ->
                                                withFinalizedProjectSpec
                                                    baseCodec
                                                    emptyServiceRegistry
                                                    (projectStepPlan spec)
                                                    Fixture.refusingForwardChildPlan
                                                    ( \finalizedSpec -> do
                                                        let value =
                                                                Fixture.defaultProjectConfig
                                                                    (installedProjectName project)
                                                                    (T.pack (isolatedCanonicalRoot paths))
                                                                    HostOrchestrator
                                                        validated <-
                                                            Schema.withValidatedConfig
                                                                (finalizedProjectCodec finalizedSpec)
                                                                value
                                                                ( \_wire config -> do
                                                                    drafts <- expectRight (projectPlanDrafts finalizedSpec root config)
                                                                    planAction <-
                                                                        expectRight
                                                                            ( withProjectPlan
                                                                                profile
                                                                                root
                                                                                config
                                                                                drafts
                                                                                ( \plan ->
                                                                                    use
                                                                                        store
                                                                                        project
                                                                                        productionRoot
                                                                                        root
                                                                                        plan
                                                                                        (Fixture.context value)
                                                                                )
                                                                            )
                                                                    planAction
                                                                )
                                                        either assertFailure pure validated
                                                    )
                                        )
                                action <- either (assertFailure . T.unpack . authorityErrorMessage) pure profiled
                                Right <$> action
                        expectRight started
                    )
            expectRight rooted
    either (assertFailure . T.unpack . authorityErrorMessage) pure installed

{- | Admit the same exact Production plan as 'withExactSeedPlan', exposing the
finalized spec and the canonical config bytes a frame re-admits it from.
-}
withRecoveryObservationSeed ::
    IsolatedProductionPaths ->
    ProjectSpec Fixture.ProjectConfig Fixture.TestConfig ->
    ( forall projectId specDigest planId configId.
      FinalizedProjectSpec (V.Production projectId) specDigest Fixture.ProjectConfig ->
      ByteString.ByteString ->
      ProjectPlan (V.Production projectId) specDigest planId configId Fixture.ProjectConfig ->
      IO result
    ) ->
    IO result
withRecoveryObservationSeed paths spec use = do
    store <- openProtectedStore (isolatedStoreRoot paths) >>= either (assertFailure . show) pure
    installed <-
        withInstalledProjectIdentity (isolatedProjectName paths) $ \(project :: InstalledProjectIdentity projectId) -> do
            rooted <-
                withCanonicalProjectRoot
                    (isolatedConfigPath paths)
                    (isolatedCanonicalRoot paths)
                    ( \(root :: CanonicalProjectRoot (V.Production projectId) rootId) -> do
                        started <-
                            withProductionRoot store project Authority.ProjectUp $ \productionRoot -> do
                                let rootAuthority = productionRootAuthority productionRoot
                                    unbound = productionRootUnboundLease productionRoot
                                profiled <-
                                    withProductionLifecycleProfile
                                        (Authority.rootScopeAuthority rootAuthority)
                                        (productionActiveMode (productionRootModeLease productionRoot))
                                        unbound
                                        ( \profile ->
                                            withProductionProjectCodec @Fixture.ProjectConfig @projectId $ \baseCodec ->
                                                withFinalizedProjectSpec
                                                    baseCodec
                                                    emptyServiceRegistry
                                                    (projectStepPlan spec)
                                                    Fixture.refusingForwardChildPlan
                                                    ( \finalizedSpec -> do
                                                        let value =
                                                                Fixture.defaultProjectConfig
                                                                    (installedProjectName project)
                                                                    (T.pack (isolatedCanonicalRoot paths))
                                                                    HostOrchestrator
                                                        validated <-
                                                            Schema.withValidatedConfig
                                                                (finalizedProjectCodec finalizedSpec)
                                                                value
                                                                ( \_wire config -> do
                                                                    drafts <- expectRight (projectPlanDrafts finalizedSpec root config)
                                                                    planAction <-
                                                                        expectRight
                                                                            ( withProjectPlan
                                                                                profile
                                                                                root
                                                                                config
                                                                                drafts
                                                                                ( \plan ->
                                                                                    use
                                                                                        finalizedSpec
                                                                                        (Schema.renderScopedProjectConfigBytes (finalizedProjectCodec finalizedSpec) value)
                                                                                        plan
                                                                                )
                                                                            )
                                                                    planAction
                                                                )
                                                        either assertFailure pure validated
                                                    )
                                        )
                                action <- either (assertFailure . T.unpack . authorityErrorMessage) pure profiled
                                Right <$> action
                        expectRight started
                    )
            expectRight rooted
    either (assertFailure . T.unpack . authorityErrorMessage) pure installed

fixtureRecordName :: T.Text -> T.Text
fixtureRecordName = either (error . show) id . mkRecordName

writeExactStableSnapshot ::
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    ProjectPlan scope specDigest planId configId cfg ->
    IO ProtectedRecordImage
writeExactStableSnapshot store project plan = do
    let stable = renderSnapshot plan
        keyText = "snapshot." <> fixtureRecordName (installedProjectName project) <> recordTupleSeparator <> "production"
        key = either (error . show) id (mkRecordKey keyText)
        canonicalBytes = stablePlanSnapshotBytes stable
        encodeBytes bytes =
            Builder.word64BE (fromIntegral (ByteString.length bytes))
                <> Builder.byteString bytes
        encodeText = encodeBytes . TextEncoding.encodeUtf8
        payload =
            LazyByteString.toStrict
                ( Builder.toLazyByteString
                    ( Builder.byteString "HOSTBOOTSTRAP-SNAPSHOT"
                        <> Builder.word64BE 1
                        <> Builder.word64BE 1
                        <> encodeText (stablePlanSnapshotSpecDigest stable)
                        <> encodeText (stablePlanSnapshotDigest stable)
                        <> Builder.word8 1
                        <> encodeText (stablePlanSnapshotConfigDigest stable)
                        <> encodeBytes canonicalBytes
                    )
                )
    written <-
        withProtectedEntry store $ \session ->
            compareAndSwapProtectedRecord session key ExpectAbsent payload
    _ <- expectRight written
    image <- readProtectedStoreImage (isolatedStoreForPlan stable)
    expectSingleRecord keyText image
  where
    -- Stable snapshots expose the canonical root used by the command.  The
    -- store path is therefore derived from that authority, never from cwd.
    isolatedStoreForPlan stable =
        stablePlanSnapshotRoot stable
            </> ".hostbootstrap"
            </> "authority"
            </> T.unpack (installedProjectName project)

-- | The framed vocabulary tag every recursive catalog manifest opens with.
catalogTag :: ByteString.ByteString
catalogTag = "hostbootstrap/rooted-plan-catalog"

{- | Publish one foreign durable record under an exact key.

The lifecycle never writes these bytes, so a run that accepts them has stopped
comparing the durable manifest with the catalog it admitted.
-}
writeForeignRecord :: FilePath -> T.Text -> ByteString.ByteString -> IO ()
writeForeignRecord storeRoot keyText bytes = do
    store <- openProtectedStore storeRoot >>= either (assertFailure . show) pure
    key <- either (assertFailure . show) pure (mkRecordKey keyText)
    written <-
        withProtectedEntry store $ \session ->
            compareAndSwapProtectedRecord session key ExpectAbsent bytes
    _ <- expectRight written
    pure ()

seedPersistedUnbound ::
    IsolatedProductionPaths ->
    ProjectSpec Fixture.ProjectConfig Fixture.TestConfig ->
    IO ProtectedRecordImage
seedPersistedUnbound paths spec =
    withExactSeedPlan paths spec $ \store project _productionRoot _root plan _context ->
        writeExactStableSnapshot store project plan

seedBoundExecute ::
    IsolatedProductionPaths ->
    ProjectSpec Fixture.ProjectConfig Fixture.TestConfig ->
    IO [ProtectedRecordImage]
seedBoundExecute paths spec =
    seedBoundCursor True paths spec

seedBoundPrepare ::
    IsolatedProductionPaths ->
    ProjectSpec Fixture.ProjectConfig Fixture.TestConfig ->
    IO [ProtectedRecordImage]
seedBoundPrepare = seedBoundCursor False

seedBoundCursor ::
    Bool ->
    IsolatedProductionPaths ->
    ProjectSpec Fixture.ProjectConfig Fixture.TestConfig ->
    IO [ProtectedRecordImage]
seedBoundCursor advance paths spec =
    withExactSeedPlan paths spec $ \_store _project productionRoot _root plan context -> do
        let rootAuthority = productionRootAuthority productionRoot
            unbound = productionRootUnboundLease productionRoot
        persisted <-
            withPersistedPlanSnapshot
                rootAuthority
                unbound
                plan
                ( \_verified bound binding lease _normalRecovery -> do
                    framed <-
                        expectRight
                            ( withCurrentFrame plan context $ \_current frame _validated -> do
                                journaled <-
                                    withAcquisitionJournal
                                        rootAuthority
                                        lease
                                        bound
                                        binding
                                        plan
                                        ( \journal -> do
                                            prepared <-
                                                withLifecycleCursor
                                                    journal
                                                    frame
                                                    Authority.ProjectUp
                                                    Authority.Prepare
                                                    ( \prepareCursor -> do
                                                        if advance
                                                            then do
                                                                executed <-
                                                                    withExecuteLifecycleCursor
                                                                        prepareCursor
                                                                        (const (pure ()))
                                                                expectRight executed
                                                            else pure ()
                                                    )
                                            expectRight prepared
                                        )
                                expectRight journaled
                            )
                    framed
                )
        _ <- expectRight persisted
        readProtectedStoreImage (isolatedStoreRoot paths)

{- | Inspect the protected records from inside the suite body. At this point the
production command path must already have written one immutable revision-1
snapshot and bound the exact acquired run lease to those same digests.
-}
observeBoundHarnessPlan ::
    FilePath ->
    T.Text ->
    IO (Either String (T.Text, T.Text, T.Text, [ProtectedRecordImage]))
observeBoundHarnessPlan storeRoot projectName = do
    opened <- openProtectedStore storeRoot
    case opened of
        Left failure -> pure (Left (T.unpack (protectedErrorMessage failure)))
        Right store -> do
            entered <-
                tryProtectedEntry store $ \session ->
                    Right <$> inspect session
            pure $ case entered of
                Left failure -> Left (T.unpack (protectedErrorMessage failure))
                Right Nothing -> Left "the plan-binding transaction was still holding the protected entry"
                Right (Just result) -> result
  where
    inspect ::
        ProtectedSession session ->
        IO (Either String (T.Text, T.Text, T.Text, [ProtectedRecordImage]))
    inspect session = do
        listed <- listProtectedRecords session
        case listed of
            Left failure -> pure (Left (T.unpack (protectedErrorMessage failure)))
            Right keys -> do
                let leasePrefix = "lease." <> fixtureRecordName projectName <> recordTupleSeparator
                    leaseKeys =
                        filter
                            ((leasePrefix `T.isPrefixOf`) . recordKeyText)
                            keys
                leases <- mapM (readLease session leasePrefix) leaseKeys
                case sequence leases of
                    Left failure -> pure (Left failure)
                    Right observed ->
                        case [bound | Just bound <- observed] of
                            [(runName, specDigest, planDigest)] -> do
                                snapshot <- inspectSnapshot session runName specDigest planDigest
                                image <- traverse (readImage session) keys
                                pure $ do
                                    (exactRun, exactSpec, exactPlan) <- snapshot
                                    exactImage <- sequence image
                                    Right (exactRun, exactSpec, exactPlan, exactImage)
                            other ->
                                pure
                                    ( Left
                                        ( "expected exactly one bound Harness lease, observed "
                                            ++ show other
                                        )
                                    )
    readImage ::
        ProtectedSession session ->
        RecordKey ->
        IO (Either String ProtectedRecordImage)
    readImage session key = do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (T.unpack (protectedErrorMessage failure))
            Right Nothing -> Left ("protected record disappeared: " ++ T.unpack (recordKeyText key))
            Right (Just record) ->
                Right
                    ( recordKeyText key
                    , recordVersionWord (protectedRecordVersion record)
                    , protectedRecordBytes record
                    )
    readLease ::
        ProtectedSession session ->
        T.Text ->
        RecordKey ->
        IO (Either String (Maybe (T.Text, T.Text, T.Text)))
    readLease session leasePrefix key = do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (T.unpack (protectedErrorMessage failure))
            Right Nothing -> Left ("lease record disappeared: " ++ T.unpack (recordKeyText key))
            Right (Just record) -> case recordFields record of
                ["bound", _epoch, specDigest, planDigest] ->
                    Right
                        ( Just
                            ( recordNameIdentity (T.drop (T.length leasePrefix) (recordKeyText key))
                            , specDigest
                            , planDigest
                            )
                        )
                _ -> Right Nothing
    {- Read the persisted snapshot back through the production snapshot-view
    decoder ('Mode.inspectPlanSnapshot') rather than re-parsing the record bytes here.
    The record is a versioned, length-framed wire, and a second hand-written
    parser in the test is exactly what drifts when that framing changes: this
    assertion previously split the payload on tabs and could no longer match any
    record the encoder writes. Going through the shipped decoder means the test
    observes what production observes, by construction. -}
    inspectSnapshot ::
        ProtectedSession session ->
        T.Text ->
        T.Text ->
        T.Text ->
        IO (Either String (T.Text, T.Text, T.Text))
    inspectSnapshot session runName specDigest planDigest =
        do
            admitted <-
                withInstalledProjectIdentity projectName $ \project -> do
                    inspected <- inspectPlanSnapshot session project runName
                    pure $ case inspected of
                        Left failure -> Left (T.unpack (modeErrorMessage failure))
                        Right snapshot
                            | planSnapshotViewRevision snapshot == 1
                            , planSnapshotViewSpecDigest snapshot == specDigest
                            , planSnapshotViewPlanDigest snapshot == planDigest ->
                                Right (runName, specDigest, planDigest)
                        Right snapshot ->
                            Left
                                ( "the bound lease and revision-1 snapshot disagree: "
                                    ++ show
                                        ( planSnapshotViewRevision snapshot
                                        , planSnapshotViewSpecDigest snapshot
                                        , planSnapshotViewPlanDigest snapshot
                                        )
                                )
            pure $ case admitted of
                Left failure -> Left (T.unpack (authorityErrorMessage failure))
                Right result -> result
    recordFields :: ProtectedRecord -> [T.Text]
    recordFields =
        map (T.pack . ByteStringChar8.unpack)
            . ByteStringChar8.split '\t'
            . protectedRecordBytes

-- | A stack-driven suite with a trivial bring-up and a single passing assertion.
passingSuite :: TestSuite
passingSuite =
    TestSuite
        (pure (Right ()))
        (\_ _ -> pure ())
        [Case (fixtureCaseId "ok") AssertOnce]
        (\_ _ -> pure AssertionPass)
        (pure ())

-- | A suite with no cases (rejected by the project-spec validator).
emptySuiteFixture :: TestSuite
emptySuiteFixture =
    TestSuite (pure (Right ())) (\_ _ -> pure ()) [] (\_ _ -> pure AssertionPass) (pure ())

fixtureCaseId :: T.Text -> CaseId
fixtureCaseId value = either (error . show) id (mkCaseId value)

{- | A suite that records which row each assertion saw and whether an assertion
environment was ever opened. Its safety precondition prints a marker, so the order
of a printed plan against the first acquisition is observable in the output.
-}
recordingSuite ::
    [T.Text] ->
    ((T.Text, T.Text) -> AssertionVerdict) ->
    IORef [(T.Text, T.Text)] ->
    IORef Bool ->
    TestSuite
recordingSuite names verdictFor rows opened =
    TestSuite
        (putStrLn "safety-probe-reached" >> pure (Right ()))
        (\_ variant -> writeIORef opened True >> pure variant)
        [Case (fixtureCaseId name) AssertOnce | name <- names]
        ( \variant (Case selected _) -> do
            let row = (variantIdText variant, caseIdText selected)
            modifyIORef' rows (<> [row])
            pure (verdictFor row)
        )
        (pure ())

-- | The same suite behind a safety precondition that refuses, so no variant is entered.
refusingSafety :: TestSuite -> TestSuite
refusingSafety (TestSuite _ open registered assertCase reversed) =
    TestSuite (pure (Left "operator state present")) open registered assertCase reversed
refusingSafety other = other

-- | The compiled cases of the dispatch fixtures; the fixture project runs each under two variants.
dispatchCases :: [T.Text]
dispatchCases = ["alpha", "beta", "gamma"]

-- | Every row of the fixture matrix in the order the harness runs it: variant-major, registry order within.
dispatchFullRows :: [T.Text] -> [(T.Text, T.Text)]
dispatchFullRows names = [(variant, name) | variant <- ["default", "alternate"], name <- names]

{- | An isolated harness state with a generated test config. The body receives a
forwarder that runs the real command line with the given argv and returns the exit
and the captured output, and the state root a run would write under.
-}
withDispatchProject ::
    TestSuite ->
    (([String] -> IO (Either ExitCode (), T.Text)) -> FilePath -> IO ()) ->
    IO ()
withDispatchProject suite body = withIsolatedHarnessState $ do
    projectName <- executableProjectName
    testPath <- Schema.siblingTestConfigPath projectName
    stateRoot <- getCurrentDirectory
    let spec = specWithHarnessContext stateRoot projectName suite (pure ()) []
    ( do
            initialized <- try (withArgs ["test", "init"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
            initialized @?= Right ()
            body (\args -> captureCLIExitOutput (withArgs args (runHostBootstrapCLI spec))) stateRoot
        )
        `finally` removeFile testPath

assertOutputHas :: T.Text -> T.Text -> IO ()
assertOutputHas output expected =
    assertBool ("expected " ++ show expected ++ " in the output, saw: " ++ T.unpack output) (expected `T.isInfixOf` output)

assertNoFullRunVerdict :: T.Text -> IO ()
assertNoFullRunVerdict output =
    assertBool
        ("a full-run verdict was issued: " ++ T.unpack output)
        (not ("test run: full-run verdict:" `T.isInfixOf` output))

-- | After a refusal nothing was acquired: no assertion ran, no environment opened, the safety probe never reached.
assertNothingAcquired :: IORef [(T.Text, T.Text)] -> IORef Bool -> T.Text -> IO ()
assertNothingAcquired rows opened output = do
    readIORef rows >>= (@?= [])
    readIORef opened >>= (@?= False)
    assertBool ("a refusal reached the safety probe: " ++ T.unpack output) (not ("safety-probe-reached" `T.isInfixOf` output))

dispatchVariantId :: T.Text -> VariantId
dispatchVariantId raw = either (error . show) id (mkVariantId raw)

dispatchGateId :: T.Text -> GateId
dispatchGateId raw = either (error . show) id (mkGateId raw)

dispatchDeclaration :: T.Text -> [T.Text] -> [T.Text] -> T.Text -> FullSelection
dispatchDeclaration gate roster prerequisites cost =
    either (error . show) id (mkFullSelection gate roster prerequisites cost)

-- | A matrix over the named variants and, for each case, the variants it runs under.
dispatchMatrix :: [T.Text] -> [(T.Text, [T.Text])] -> TestMatrix T.Text
dispatchMatrix variants rows =
    either
        (error . show)
        id
        ( mkTestMatrix
            (map (fixtureCaseId . fst) rows)
            [variantDraft (dispatchVariantId variant) variant | variant <- variants]
            [(fixtureCaseId name, map dispatchVariantId under) | (name, under) <- rows]
        )

-- | Resolve one request the way the command does: argv first, then the declarations and the matrix.
dispatchAdmit ::
    TestMatrix T.Text ->
    Either FullSelectionError [FullSelection] ->
    T.Text ->
    Maybe T.Text ->
    Maybe T.Text ->
    Either RunRefusal (RunPlan T.Text)
dispatchAdmit matrix declarations selection gate variant = do
    selector <- either (error . show) Right (parseCaseSelector selection)
    request <- mkRunRequest selector (dispatchGateId <$> gate) (dispatchVariantId <$> variant)
    admitRun request declarations matrix

-- | The rows a resolution would run, as (variant, cases) in the order the harness receives them.
dispatchRows :: Either RunRefusal (RunPlan T.Text) -> Either RunRefusal [(T.Text, [T.Text])]
dispatchRows =
    fmap
        ( map
            ( \selected ->
                ( variantIdText (variantDraftId (selectedVariantDraft selected))
                , map caseIdText (NonEmpty.toList (selectedVariantCaseIds selected))
                )
            )
            . planVariants
        )

{- | Run the public @check-code@ command for a spec against whatever sibling
config the caller installed, returning how it ended and what it wrote to
standard error.
-}
checkCodeOutcome :: ProjectSpec Fixture.ProjectConfig Fixture.TestConfig -> IO (Either ExitCode (), T.Text)
checkCodeOutcome spec = captureCLIExitStderr (withArgs ["check-code"] (runHostBootstrapCLI spec))

{- | Run an action with the working directory set to a fresh directory that holds
the required @src@ root, so a check that read the working directory instead of
the project root the command admitted would find the root and pass.
-}
withDecoyWorkingDirectory :: IO result -> IO result
withDecoyWorkingDirectory action =
    withSystemTempDirectory "hostbootstrap-check-code-decoy" $ \decoy -> do
        createDirectoryIfMissing True (decoy </> "src")
        withCurrentDirectory decoy action

withServiceProjectConfig :: IO () -> IO ()
withServiceProjectConfig action = do
    projectName <- executableProjectName
    let witnessName = "HOSTBOOTSTRAP_CURRENT_FRAME"
        parentCfg = Fixture.defaultProjectConfig projectName "." HostOrchestrator
        cfg = parentCfg{Fixture.context = Context.deriveHostDaemonContext (Fixture.context parentCfg) "."}
        frame = T.unpack (Context.currentFrame (Fixture.context cfg))
    path <- Schema.siblingProjectConfigPath projectName
    previous <- lookupEnv witnessName
    let restore = do
            removeFile path
            maybe (unsetEnv witnessName) (setEnv witnessName) previous
    (Schema.writeProjectConfigFile Fixture.projectConfigCodec path cfg >> setEnv witnessName frame >> action) `finally` restore

-- Preserve the real executable siblings even if a failing test unexpectedly
-- reaches publication or identity provisioning. Unchanged files are not rewritten.
withPreservedInitSiblings :: (T.Text -> [(FilePath, Maybe ByteString.ByteString)] -> IO result) -> IO result
withPreservedInitSiblings use = do
    projectName <- executableProjectName
    sibling <- Schema.siblingProjectConfigPath projectName
    executable <- getExecutablePath
    let paths =
            sibling
                : map (executable <>) [".handoff.key", ".handoff.pub", ".build.key", ".activation.key", ".activation.pub"]
        restoreFile original@(path, contents) = do
            current <- snapshotInitFile path
            if current == original
                then pure ()
                else case contents of
                    Just bytes -> writePrivateFile path bytes
                    Nothing -> do
                        present <- doesFileExist path
                        if present then removeFile path else pure ()
    bracket (traverse snapshotInitFile paths) (mapM_ restoreFile) (use projectName)

snapshotInitFile :: FilePath -> IO (FilePath, Maybe ByteString.ByteString)
snapshotInitFile path = do
    present <- doesFileExist path
    contents <- if present then Just <$> ByteString.readFile path else pure Nothing
    pure (path, contents)

{- | Run a command with stdout and stderr both captured, for refusals the report card prints
on one stream and a parser prints on the other.
-}
captureCLIExitOutput :: IO () -> IO (Either ExitCode (), T.Text)
captureCLIExitOutput action =
    withSystemTempFile "hostbootstrap-cli-output" $ \_ captured -> do
        hFlush stdout
        hFlush stderr
        result <-
            bracket
                ((,) <$> hDuplicate stdout <*> hDuplicate stderr)
                ( \(savedOut, savedErr) -> do
                    hFlush stdout
                    hFlush stderr
                    hDuplicateTo savedOut stdout
                    hDuplicateTo savedErr stderr
                    hClose savedOut
                    hClose savedErr
                )
                (\_ -> hDuplicateTo captured stdout >> hDuplicateTo captured stderr >> try action)
        hSeek captured AbsoluteSeek 0
        output <- TIO.hGetContents captured
        pure (result, output)

-- | Run a command with only stdout captured, for output compared exactly.
captureCLIExitStdout :: IO () -> IO (Either ExitCode (), T.Text)
captureCLIExitStdout action =
    withSystemTempFile "hostbootstrap-cli-stdout" $ \_ captured -> do
        hFlush stdout
        result <-
            bracket
                (hDuplicate stdout)
                (\saved -> hFlush stdout `finally` (hDuplicateTo saved stdout `finally` hClose saved))
                (\_ -> hDuplicateTo captured stdout >> try action)
        hSeek captured AbsoluteSeek 0
        output <- TIO.hGetContents captured
        pure (result, output)

-- | A directory's regular files as sorted (relative path, bytes), recursively; absent is empty.
snapshotTree :: FilePath -> IO [(FilePath, ByteString.ByteString)]
snapshotTree root = do
    present <- doesDirectoryExist root
    if present then walk "" else pure []
  where
    walk relative = do
        entries <- sort <$> listDirectory (root </> relative)
        concat
            <$> traverse
                ( \entry -> do
                    let path = relative </> entry
                    isDirectory <- doesDirectoryExist (root </> path)
                    if isDirectory
                        then walk path
                        else (\bytes -> [(path, bytes)]) <$> ByteString.readFile (root </> path)
                )
                entries

-- | A project config whose current frame is a VM orchestrator under the host root, so it is off-root.
offRootProjectConfig :: T.Text -> Fixture.ProjectConfig scope
offRootProjectConfig projectName =
    base{Fixture.context = Context.deriveVMContext (Fixture.context base) "."}
  where
    base = Fixture.defaultProjectConfig projectName "." HostOrchestrator

-- | A service role wire's framework envelope, enough for the first-stage wire-kind check.
serviceRoleWireFixture :: T.Text
serviceRoleWireFixture =
    T.unlines
        [ "{ roleFrameworkValidation ="
        , "    { frameworkWireKind = < FullProjectWire | ServiceRoleWire >.ServiceRoleWire"
        , "    , frameworkScopeKind = < ProductionScope | HarnessScope >.ProductionScope"
        , "    , frameworkSpecDigest = \"digest\""
        , "    , frameworkLocalContext ="
        , "        { localProject = \"demo\""
        , "        , localBinary = \"demo\""
        , "        , localSourceRoot = \".\""
        , "        , localContextKind = < HostOrchestrator | VMOrchestrator | VMProjectContainer | ImageBuildContainer | ClusterService | Daemon | OneShotJob | TestHarness >.ClusterService"
        , "        , localRoleName = \"web\""
        , "        , localCurrentFrame = \"cluster-service-0\""
        , "        }"
        , "    }"
        , ", roleServiceFields = {=}"
        , "}"
        ]

captureCLIExitStderr :: IO () -> IO (Either ExitCode (), T.Text)
captureCLIExitStderr action =
    withSystemTempFile "hostbootstrap-cli-stderr" $ \_ captured -> do
        hFlush stderr
        result <-
            bracket
                (hDuplicate stderr)
                (\saved -> hFlush stderr `finally` (hDuplicateTo saved stderr `finally` hClose saved))
                (\_ -> hDuplicateTo captured stderr >> try action)
        hSeek captured AbsoluteSeek 0
        diagnostic <- TIO.hGetContents captured
        pure (result, diagnostic)

schemaFixtureOutput :: String -> IO T.Text
schemaFixtureOutput fixture = do
    executable <- getExecutablePath
    (exitCode, output, err) <-
        readProcessWithExitCode executable ["--hostbootstrap-schema-fixture", fixture] ""
    case exitCode of
        ExitSuccess -> pure (T.pack output)
        _ -> assertFailure ("schema fixture " ++ fixture ++ " failed: " ++ err)

-- | Run valid parser arguments under a deliberately different declared identity.
runIdentityMismatchProbe :: IO ()
runIdentityMismatchProbe = do
    actualProject <- executableProjectName
    withArgs ["context", "path"] $
        CLI.runHostBootstrapCLI
            (T.unpack (actualProject <> "-declared-mismatch"))
            (specWith passingSuite (pure ()) [])

{- | Run one schema command in an isolated copy of this test executable. The
parent test captures this process's stdout, avoiding Tasty's own progress
renderer while still exercising the literal command parser and action.
-}
runSchemaFixture :: String -> IO ()
runSchemaFixture fixture = do
    projectName <- executableProjectName
    case fixture of
        "bare" ->
            withArgs ["context", "schema"] $
                CLI.runBareHostBootstrapCLI (T.unpack projectName)
        "consumer" -> do
            let budgetCodec = requireCodecWitness "CLISpec.Budget" (autoCodecWitness @V.Budget)
                arts = [artifactOf "localBudget" budgetCodec (V.Budget 1 2 3)]
            withArgs ["context", "schema"] $
                runHostBootstrapCLI (specWith passingSuite (pure ()) arts)
        "service" -> do
            let spec = specWithServices Nothing [("web", pure ())]
            withArgs ["service", "schema"] $
                runHostBootstrapCLI spec
        "project-dry-run" -> do
            marker <-
                lookupEnv "HOSTBOOTSTRAP_CLI_DRY_RUN_MARKER"
                    >>= maybe (die "missing dry-run effect marker") pure
            let probingChain :: FixtureFragment
                probingChain _ _ =
                    [ deployVMStep
                        "launch the VM"
                        (StepFrame "host-orchestrator-0" "metal")
                        (\_ -> writeFile marker "effect ran\n" >> pure StepChanged)
                    ]
                spec = finalized (addSteps probingChain (builderWith passingSuite (pure ()) []))
            withArgs ["project", "up", "--dry-run"] $
                runHostBootstrapCLI spec
        -- @--help@ prints to stdout and exits successfully, so the rendered
        -- surface text is captured the same way a schema snapshot is.
        "test-run-help" ->
            withArgs ["test", "run", "--help"] $
                runHostBootstrapCLI (specWith passingSuite (pure ()) [])
        "service-help" ->
            withArgs ["service", "--help"] $
                runHostBootstrapCLI (specWithServices Nothing [("web", pure ())])
        "top-level-help" ->
            withArgs ["--help"] $
                runHostBootstrapCLI (specWith passingSuite (pure ()) [])
        "bare-top-level-help" ->
            withArgs ["--help"] $
                CLI.runBareHostBootstrapCLI (T.unpack projectName)
        -- The Harness assembler refuses; the variant must render that cause, not
        -- a bare @ExitFailure 1@.
        "assembly-failure" -> withIsolatedHarnessState $ do
            name <- executableProjectName
            root <- getCurrentDirectory
            let frame = StepFrame "host-orchestrator-0" "metal"
                chain :: FixtureFragment
                chain _ _ =
                    [ reversedBy
                        (\_ _ -> pure TeardownReleased)
                        ( projectStep
                            (fixtureProjectStepId "assembly-probe")
                            ProjectManagedReverse
                            "record the assembly probe"
                            frame
                            (\_ -> pure StepChanged)
                        )
                    ]
                spec =
                    finalized $
                        addSteps chain $
                            addForwardChildPlan Fixture.refusingForwardChildPlan $
                                projectSpec
                                    passingSuite
                                    Fixture.fixtureCommonQuality
                                    (projectActionExtension (pure ()))
                                    []
                                    Fixture.testConfigCodec
                                    fixtureTestInit
                                    ( \request -> case request of
                                        HarnessAssembly{} -> failConfigAssembly "seeded assembly refusal"
                                        _ -> fixtureAssembleAt root name request
                                    )
            _ <- try (withArgs ["test", "init"] (runHostBootstrapCLI spec)) :: IO (Either ExitCode ())
            withArgs Fixture.fixtureFullRunArgs (runHostBootstrapCLI spec)
        _ -> die ("unknown schema fixture " ++ show fixture)

assertGolden :: FilePath -> T.Text -> IO ()
assertGolden name actual = do
    cwd <- getCurrentDirectory
    root <- findRepoRoot cwd >>= maybe (assertFailure ("could not locate repo root from " ++ cwd)) pure
    expected <- TIO.readFile (root </> "core" </> "hostbootstrap-core" </> "test" </> "golden" </> name)
    actual @?= expected

bareBudgetRefusal :: [String] -> IO ()
bareBudgetRefusal arguments =
    withSystemTempDirectory "hostbootstrap-bare-budget-refusal" $ \directory ->
        withCurrentDirectory directory $
            withPreservedInitSiblings $ \projectName _ -> do
                let output = directory </> "bare.dhall"
                (result, _) <- captureCLIExitStderr $ withArgs (["project", "init", "--output", output] <> arguments) $ CLI.runBareHostBootstrapCLI (T.unpack projectName)
                result @?= Left (ExitFailure 1)
                listDirectory directory >>= (@?= [])
