{-# LANGUAGE AllowAmbiguousTypes #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeApplications #-}
{-# LANGUAGE TypeFamilies #-}

{- | The core @optparse-applicative@ command tree.

'coreCommands' is the list of fixed core subcommand entries every derived
binary exposes. 'allReconcilers' is the concrete reconciler library projects
compose into @ensure-*@ chain steps.

The command tree is **generic over a project's scope-indexed config family**
('ProjectCfg'): it never names a concrete config record. It decodes/encodes the
sibling config through a scope-correct 'ProjectCodec', reaches the embedded
context through 'cfgContext', and obtains project config solely from the
project-owned restricted assembler threaded in from the spec — the **only**
place project-config defaults live.
-}
module HostBootstrap.Command (
    coreCommands,
    coreCommandNames,
    allReconcilers,
    LifecycleEntry,
    lifecycleEntryFrameName,
)
where

import Control.Exception (SomeException, displayException, mask, throwIO)
import Control.Exception.Safe (finally, try)
import Control.Monad (unless, when)
import qualified Crypto.Hash as Hash
import qualified Data.ByteString as ByteString
import Data.Functor.Identity (Identity (Identity), runIdentity)
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.List (find, intercalate, isInfixOf, stripPrefix)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TextEncoding
import qualified Dhall
import HostBootstrap.Activation (
    ActivationSigningKey,
    activationErrorMessage,
    activationSigningKeyFromBytes,
    activationVerificationKeyFromBytes,
    hostServiceInstance,
    kubernetesInstance,
 )
import qualified HostBootstrap.Authority as Authority
import HostBootstrap.Build (
    authorizeCheckCode,
    buildConfigDigestFromText,
    buildErrorMessage,
    buildProjectNameFromText,
    buildSourceRootFromFilePath,
    buildSpecDigestFromText,
    builderPathFromFilePath,
    coordinatorDigestFromText,
    installedBuildVerificationKey,
    readBuildChannel,
    verifyBuildInvocation,
 )
import HostBootstrap.CLI.CodeCheck (CheckRoute, runCheckRoute)
import HostBootstrap.Chain (
    renderChainPreview,
 )
import HostBootstrap.Cluster.Backend (releaseRecordedClusterExposure, releaseRetainedCluster, runRecoveredKindDelete, runVerifiedChartWorkloadCleanupCall)
import HostBootstrap.Cluster.Lifecycle (
    ClusterPlan,
    ClusterProfile (..),
    durableDataPath,
    profileFromPlanName,
    resolvePlan,
    retainedClusterProjection,
 )
import HostBootstrap.Command.LifecycleEntry (
    LifecycleEntry,
    lifecycleEntryFrameName,
    runProductionMigrationChildBatchLifecycleKernel,
    runRootProjectReverseLifecycleEntry,
    runRootProjectUpLifecycleEntry,
    withBoundProjectDestroyLifecycleEntry,
    withRootProjectReverseLifecycleEntry,
    withRootProjectUpLifecycleEntry,
 )
import HostBootstrap.Command.Selection (
    admitRun,
    mkRunRequest,
    planVariants,
    renderRunPlan,
    renderRunRefusal,
    renderRunVerdict,
    runVerdict,
    verdictFails,
 )
import HostBootstrap.Config.Class (
    AssemblyRequest (..),
    ConfigAssembly,
    ConfigInput,
    ExistingOutputPolicy (..),
    InitArgs (..),
    ProjectCfg (..),
    ProjectCodec,
    TestCfg (..),
    decodeProjectCodecFile,
    decodeProjectCodecWithSettings,
    mkGateId,
    projectCodecSchemaText,
    projectCodecSpecDigest,
 )
import HostBootstrap.Config.Fields (KnownScopeKind, WireKind (ServiceRoleWire), inspectConfigWireKind)
import HostBootstrap.Config.Schema (
    ConfigPublishOutcome (ConfigKeptExisting, ConfigPublished, ConfigRefusedExisting),
    TestConfigReplacement (RefuseExistingTestConfig, ReplaceExistingTestConfig),
    TestConfigWriteOutcome (TestConfigExists, TestConfigReplaced, TestConfigWritten),
    ValidatedConfig,
    VerifiedConfigWire,
    configRoleNames,
    installTestConfig,
    parseConfigRole,
    projectConfigFileName,
    publishScopedProjectConfigFile,
    renderConfigRole,
    renderScopedProjectConfigBytes,
    siblingProjectConfigPath,
    siblingTestConfigPath,
    testConfigWriteFor,
    validatedConfigDigest,
    validatedConfigValue,
    withAssembledHarnessConfig,
    withSiblingValidatedProjectConfigRoot,
 )
import qualified HostBootstrap.Config.Vocab as V
import qualified HostBootstrap.Context as Context
import HostBootstrap.Dhall.Gen (
    CodecWitness,
    ConfigArtifact,
    artifactName,
    coreArtifacts,
    decodeFile,
    renderText,
    schemaUnion,
 )
import HostBootstrap.Ensure (Reconciler)
import qualified HostBootstrap.Ensure.AppleMetal as AppleMetal
import qualified HostBootstrap.Ensure.Cuda as Cuda
import qualified HostBootstrap.Ensure.CudaWin as CudaWin
import qualified HostBootstrap.Ensure.Docker as Docker
import qualified HostBootstrap.Ensure.Ghc as Ghc
import qualified HostBootstrap.Ensure.Homebrew as Homebrew
import qualified HostBootstrap.Ensure.Incus as Incus
import qualified HostBootstrap.Ensure.Lima as Lima
import qualified HostBootstrap.Ensure.Wsl2 as Wsl2
import HostBootstrap.Handoff (
    HandoffScope,
    ProjectSigningKey,
    handoffErrorMessage,
    harnessHandoffScope,
    installedProjectSigningKey,
    productionHandoffScope,
 )
import HostBootstrap.Harness (
    ConfigVariant (..),
    LifecycleFailure (..),
    SafetyRefusal (..),
    TestSuite,
    allCasesSelector,
    mkVariantId,
    parseCaseSelector,
    refusedObservationMarker,
    reportCard,
    runSuiteSelection,
    safetyRefusalMarker,
    selectedVariantCaseIds,
    selectedVariantDraft,
    testDataRoot,
    testMatrixCaseIds,
    testSuiteCaseIds,
    variantDraftId,
    variantIdText,
 )
import HostBootstrap.Harness.Lifecycle.Internal (restartingHarnessLifecycle)
import HostBootstrap.Harness.Ownership (
    DataParent (..),
    SiblingDirectory (..),
    acquireOwnedRunConfig,
    ownedHarnessConfigPath,
    protectedProjectRunOwnership,
    releaseOwnedRunConfig,
    withOwnedHarnessRoot,
 )
import HostBootstrap.Harness.Ownership.Internal (
    OwnedHarnessCloseControl,
    armOwnedHarnessBoundClose,
    beginOwnedHarnessBinding,
    markOwnedHarnessClosePending,
    rearmOwnedHarnessBoundClose,
    settleOwnedHarnessClose,
 )
import HostBootstrap.HostConfig (HostConfig (..), buildHostConfig)
import HostBootstrap.Identity.Install (provisionInstalledIdentity, validateInstalledIdentity)
import qualified HostBootstrap.Lifecycle.Context as LifecycleContext
import HostBootstrap.Lifecycle.Mode (
    BoundRunLease,
    HarnessCloseRoot,
    HarnessMode,
    ModeError (..),
    ProductionMode,
    ProductionRoot,
    ProjectClosureEvidence,
    ProjectModeLease,
    VerifiedPlanSnapshot,
    authorizeHarnessClose,
    currentHarnessCloseRoot,
    destroySettledClosure,
    harnessActiveMode,
    harnessRootAuthority,
    harnessRootHarnessAuthority,
    harnessRootModeLease,
    harnessRootRunId,
    harnessRootUnboundLease,
    modeErrorMessage,
    planSnapshotSpecDigest,
    productionActiveMode,
    productionRootAuthority,
    productionRootModeLease,
    productionRootUnboundLease,
    recoveredProjectUpCandidateDiffers,
    settleLocalProductionMigrationReverseKernel,
    validateProductionMigrationReverseRoute,
    verifyBoundRunHasNoProjectResourcesAcquired,
    withActivatedRecoveredProductionMigration,
    withFreshHarnessDestroyInvocation,
    withFreshHarnessInvocationFrom,
    withHarnessLifecycleProfile,
    withPreparedProductionMigrationReverse,
    withProductionLifecycleProfile,
    withProductionRoot,
    withRecoveredProductionLifecycleProfile,
    withResumedProductionMigrationUp,
 )
import HostBootstrap.Lifecycle.Prepared (PreparedGate, preparedGateOperation, preparedGatePlan)
import HostBootstrap.Lifecycle.Session (admissionBrokerGeneration, admissionPlanDigest, sessionErrorMessage, verifyAllSessionsClosed)
import HostBootstrap.Lift (
    InVMSelfPath (InVMSelfPath),
    SelfRef,
    currentSelfRef,
 )
import HostBootstrap.ProjectPlan (
    ProjectPlan,
    forward,
    plannedStepFrameId,
    plannedStepIdentity,
    renderSnapshot,
    stablePlanSnapshotDigest,
    withChartWorkloadResource,
    withProjectPlanPreview,
 )
import qualified HostBootstrap.ProjectPlan as ProjectPlan
import HostBootstrap.ProjectPlan.Construct (
    FinalizedProjectSpec,
    finalizedProjectCodec,
    projectPlanDrafts,
    withFinalizedProjectSpecParts,
    withHarnessFinalizedProjectSpec,
    withProjectPlan,
    withRecoveredProductionProjectPlan,
    withRecoveredProductionProjectPlanInputs,
 )
import HostBootstrap.ProjectPlan.Frame (
    CurrentFrame,
    ProjectFrame,
    ValidatedContext,
    validatedContextValue,
    withCurrentFrame,
 )
import HostBootstrap.ProjectPlan.Snapshot (
    BoundPlanSnapshot,
    PlanDigestBinding,
    SnapshotError (..),
    withBoundPlanSnapshot,
    withPersistedPlanSnapshot,
    withRestartedBoundPlanSnapshot,
 )
import HostBootstrap.ProjectRoot (
    CanonicalProjectRoot,
    canonicalProjectRootPath,
    withCanonicalProjectRoot,
 )
import HostBootstrap.Protected (
    ProtectedRecord (protectedRecordBytes),
    ProtectedStore,
    mkRecordKey,
    mkRecordName,
    openExistingProtectedStore,
    openProtectedStore,
    protectedErrorMessage,
    readProtectedRecord,
    withProtectedEntry,
    withRunLiveness,
 )
import HostBootstrap.Reconcile (resourceRecordKey, verifyProjectChartResourceRecordBundle)
import HostBootstrap.Recovery.Provider (runRecoveredProviderDelete, runRecoveredProviderStop)
import HostBootstrap.RoleLifecycle (
    renderRoleExitReport,
    roleExitReportOk,
 )
import HostBootstrap.Service (
    FinalizedServiceRegistry,
    finalizedServiceVariantNames,
    runInstalledServiceProgram,
    serviceActivationErrorMessage,
    serviceActivationRevision,
    serviceRoleSchemaFamilies,
    serviceRuntimeErrorMessage,
 )
import HostBootstrap.Step (
    CoreStepId (DeployKindId),
    StepIdentity (CoreStepIdentity),
 )
import qualified HostBootstrap.Step as Step
import HostBootstrap.Substrate (detect)
import qualified HostBootstrap.Teardown as Teardown
import Numeric.Natural (Natural)
import Options.Applicative
import System.Directory (canonicalizePath, doesDirectoryExist, doesFileExist, getCurrentDirectory, makeAbsolute, withCurrentDirectory)
import System.Environment (getExecutablePath, lookupEnv)
import System.Exit (die, exitSuccess)
import System.FilePath (isAbsolute, normalise, takeDirectory, takeFileName, (</>))
import System.IO (hPutStrLn, stderr)
import Text.Read (readMaybe)

{- | The context-free @ensure@ reconciler library — the host-configuration
primitives, including the cross-substrate host-provider @incus@ reconciler.
Project/config/plan-dependent provider adapters such as the prepared Colima
wall cannot appear in this list.
-}
allReconcilers :: [Reconciler]
allReconcilers =
    [ Docker.reconciler
    , AppleMetal.reconciler
    , Cuda.reconciler
    , CudaWin.reconciler
    , Homebrew.reconciler
    , Ghc.reconciler
    , Lima.reconciler
    , Incus.reconciler
    , Wsl2.reconciler
    ]

{- | The top-level core command names. The surface is fixed and closed; projects
extend behavior through the 'ProjectSpec' streams, not new verbs.
-}
coreCommandNames :: [String]
coreCommandNames = ["context", "project", "test", "service", "check-code"]

{- | The core subcommands every @hostbootstrap@-derived binary exposes. The
project's 'TestSuite' is threaded into the inherited @test@ verb so a project's
cases run under @test@ (not a per-noun subcommand). The project's config seams
are threaded in too: @project init@ uses the Production request of the single
restricted assembler, @test init@ writes via 'psTestInit', and @test run@
generates each exact-run-scoped config through the Harness request.
-}
coreCommands ::
    forall projectId cfg tcfg specDigest.
    (ProjectCfg cfg, TestCfg tcfg) =>
    Authority.InstalledProjectIdentity projectId ->
    FinalizedProjectSpec (V.Production projectId) specDigest cfg ->
    CodecWitness tcfg ->
    String ->
    [ConfigArtifact] ->
    TestSuite ->
    CheckRoute ->
    [ConfigInput] ->
    ( forall scope.
      AssemblyRequest projectId tcfg (TestVariant tcfg) scope ->
      ConfigAssembly scope (cfg scope)
    ) ->
    (InitArgs -> IO (cfg (V.Production projectId))) ->
    (InitArgs -> tcfg) ->
    [Mod CommandFields (IO ())]
coreCommands project finalizedSpec testCodec progName projectArtifacts suite checkRoute assemblyInputs assemble initBuilder testInit =
    withFinalizedProjectSpecParts finalizedSpec $ \cfgCodec services _scopePlanBuilder ->
        [ contextCommand @cfg @(V.Production projectId) cfgCodec progName projectArtifacts initBuilder
        , projectCommandGroup project finalizedSpec progName initBuilder
        , testCommand @projectId @cfg @tcfg cfgCodec project finalizedSpec testCodec progName suite assemblyInputs assemble testInit
        , serviceCommandGroup cfgCodec progName services initBuilder
        , checkCodeCommand @cfg @(V.Production projectId) cfgCodec progName checkRoute
        ]

{- | The @test@ verb: a two-subcommand surface (@init@ and @run@). @test run@
selects over the project's case matrix and prints the report card — @test run
\<case\>@ runs the single case with that id (an unknown id fails fast, listing
the valid ids), and @test run --gate \<gate\> all@ runs the whole matrix only under
a declared phase gate. The bare binary reaches this
through the explicit bare entrypoint; a project supplies its non-empty matrix and
seams as the 'TestSuite' threaded through 'HostBootstrap.CLI.runHostBootstrapCLI'.

@test init@ writes the project's test config via 'psTestInit' (it needs **no**
pre-existing project config — a bootstrap entrypoint). @test run@ reads that test
config, builds each run's project config through the Harness request of the
restricted assembler and its matching codec, writes it as the sibling
@<project>.dhall@, drives the suite against the live stack, then deletes the
**generated** config (keeping the test config).
-}
testCommand ::
    forall projectId cfg tcfg specDigest.
    (ProjectCfg cfg, TestCfg tcfg) =>
    ProjectCodec (V.Production projectId) specDigest cfg ->
    Authority.InstalledProjectIdentity projectId ->
    FinalizedProjectSpec (V.Production projectId) specDigest cfg ->
    CodecWitness tcfg ->
    String ->
    TestSuite ->
    [ConfigInput] ->
    ( forall scope.
      AssemblyRequest projectId tcfg (TestVariant tcfg) scope ->
      ConfigAssembly scope (cfg scope)
    ) ->
    (InitArgs -> tcfg) ->
    Mod CommandFields (IO ())
testCommand codec project productionSpec testCodec progName suite assemblyInputs assemble testInit =
    command
        "test"
        ( info
            (hsubparser (testInitCmd <> testRunCmd))
            (progDesc "Test surface: `init` writes <project>.test.dhall; `run` runs compiled cases against the live stack; both refuse an off-root sibling project config")
        )
  where
    testInitCmd =
        command
            "init"
            ( info
                (runTestInit <$> replaceFlag)
                (progDesc "Write <project>.test.dhall next to the project config (needs no pre-existing project config)")
            )
    {- The policy is a flag rather than a default, because both defaults are
    wrong: overwriting silently loses an edited matrix, and skipping silently
    runs yesterday's. -}
    replaceFlag =
        flag
            RefuseExistingTestConfig
            ReplaceExistingTestConfig
            ( long "replace"
                <> help "replace an existing <project>.test.dhall instead of refusing"
            )
    {- The one root gate, evaluated before a test config is built or read and before
    any protected-store access. When the executable's sibling project config exists it
    must decode, validate its topology, and name a root frame; with no sibling config
    the invocation is admitted, so @test init@ stays a bootstrap entrypoint. -}
    rootGate :: IO ()
    rootGate = do
        path <- siblingProjectConfigPath (T.pack progName)
        exists <- doesFileExist path
        when exists $ do
            decoded <- try (decodeProjectCodecFile codec path)
            case decoded of
                Left (e :: SomeException) ->
                    die ("test: failed to decode " ++ path ++ ": " ++ takeWhile (/= '\n') (show e))
                Right cfg -> do
                    let context = cfgContext cfg
                    either
                        (\failure -> die ("test: refusing an invalid topology in " ++ path ++ ": " ++ show failure))
                        pure
                        (Context.validateTopology context)
                    unless (Context.isRootFrame context) $
                        die
                            ( "test: refusing a non-root invocation: current frame "
                                ++ T.unpack (Context.currentFrame context)
                                ++ " is not the root frame"
                            )
    testRunCmd =
        command
            "run"
            ( info
                (runTestRequest <$> caseArg <*> optional gateOption <*> optional variantOption)
                (progDesc ("Run one compiled test case, or `" ++ allCasesSelector ++ "` for the whole matrix under a declared phase gate (needs <project>.test.dhall)"))
            )
    {- The selector's vocabulary is the compiled case registry, so the surface
    text names a case. It said @SUITE@, which described a grouping the typed
    vocabulary does not have: what a project contributes is a non-empty set of
    'Case's with validated 'CaseId's, and the only other selector is
    'allCasesSelector'. An operator reading @SUITE@ has no way to discover what
    to type, because nothing anywhere is named a suite. -}
    caseArg =
        argument
            (eitherReader (either (Left . show) Right . parseCaseSelector . T.pack))
            ( metavar "CASE-ID"
                <> help ("test case to run, or `" ++ allCasesSelector ++ "` for every compiled case (with --gate)")
            )
    gateOption =
        option
            (eitherReader (either (Left . show) Right . mkGateId . T.pack))
            ( long "gate"
                <> metavar "GATE-ID"
                <> help "phase gate that authorizes the whole matrix (declared by the project)"
            )
    variantOption =
        option
            (eitherReader (either (Left . show) Right . mkVariantId . T.pack))
            ( long "variant"
                <> metavar "VARIANT-ID"
                <> help "run only this variant's row of the selected case"
            )
    -- Stage one of admission reads argv alone, before the root gate or any file.
    runTestRequest selector gate variant =
        either (die . renderRunRefusal) runTestRun (mkRunRequest selector gate variant)
    -- @test init@ writes the project's test config from defaults (no flags, no
    -- pre-existing project config required): the project's 'psTestInit'
    -- interprets the same defaultless 'InitArgs' the harness uses.
    {- The writer takes an opaque request, not a path and not bytes: the
    request's producer resolves the sibling destination itself from the
    project's own name, and what a caller supplies is the project's typed
    test-config value. So @test init@ cannot be asked to write arbitrary bytes,
    or to write them anywhere but the file @test run@ reads. -}
    runTestInit replacement = do
        rootGate
        request <- testConfigWriteFor project testCodec (testInit defaultInitArgs)
        outcome <- installTestConfig replacement request
        case outcome of
            TestConfigWritten path -> putStrLn ("test init: wrote " ++ path)
            TestConfigReplaced path -> putStrLn ("test init: replaced " ++ path)
            TestConfigExists path ->
                die
                    ( "test init: "
                        ++ path
                        ++ " already exists; pass --replace to overwrite it"
                    )
    -- @test run@ is not context-gated: it does NOT load a sibling project config
    -- (the harness generates it); its guards are the test config's existence
    -- precondition plus the suite's own safety preconditions.
    runTestRun selector = do
        rootGate
        tpath <- siblingTestConfigPath (T.pack progName)
        exists <- doesFileExist tpath
        unless exists (die ("test run: missing " ++ tpath ++ "; run `" ++ progName ++ " test init` first"))
        tc <- decodeFile testCodec tpath
        cfgPath <- siblingProjectConfigPath (T.pack progName)
        -- There is deliberately no `doesFileExist cfgPath` refusal here. That
        -- check used to fire *before* `withHarnessRoot` reached
        -- `recoverAbandonedHarnessRuns`, so after the common failure mode — an
        -- interrupted run leaving its own generated config behind — the sweep
        -- that would resolve it never ran, and both the config and the bound
        -- lease had to be cleared by hand. The authoritative refusal is
        -- `harnessPreconditions`, which derives its subject from installed
        -- project identity and runs inside the protected transaction, after the
        -- sweep (the test-harness-and-run-ownership phase).
        matrix <-
            either
                (die . ("test run: invalid test matrix: " ++) . show)
                pure
                (projectTestMatrix (testSuiteCaseIds suite) tc)
        when (testMatrixCaseIds matrix /= testSuiteCaseIds suite) $
            die "test run: project test-matrix projection did not preserve the executable Haskell case registry"
        -- Stage two of admission: the declared gates meet the compiled matrix, and the plan prints first.
        let declarations = projectFullSelections (testSuiteCaseIds suite) tc
        admittedPlan <- either (die . renderRunRefusal) pure (admitRun selector declarations matrix)
        mapM_ putStrLn (renderRunPlan admittedPlan)
        -- Exclusive run ownership is taken by the protected-store bracket, not
        -- by a bare lock directory: an interrupted run leaves a classifiable
        -- lease the next run's sweep resolves or names for recovery.
        siblingDirectory <- takeDirectory <$> siblingProjectConfigPath (T.pack progName)
        stateRoot <- getCurrentDirectory
        resolved <-
            withCanonicalProjectRoot cfgPath stateRoot $ \ownershipRoot -> do
                let variantFor selectedVariant =
                        ScopedConfigVariant
                            (variantDraftId draft)
                            (selectedVariantCaseIds selectedVariant)
                            ( \ownedRoot useLifecycle ->
                                withOwnedHarnessRoot ownedRoot $ \store ownedProject root closeControl -> do
                                    let authority = harnessRootHarnessAuthority root
                                        runName = V.harnessRunName authority
                                        rootAuthority = harnessRootAuthority root
                                        unbound = harnessRootUnboundLease root
                                    mask $ \restore -> do
                                        withHarnessFinalizedProjectSpec
                                            (V.harnessConfigAuthority authority)
                                            productionSpec
                                            ( \harnessSpec -> do
                                                let harnessCodec = finalizedProjectCodec harnessSpec
                                                assembled <-
                                                    restore
                                                        ( withAssembledHarnessConfig
                                                            assemblyInputs
                                                            authority
                                                            harnessCodec
                                                            ( assemble
                                                                ( HarnessAssembly
                                                                    authority
                                                                    (canonicalProjectRootPath ownershipRoot)
                                                                    tc
                                                                    draft
                                                                )
                                                            )
                                                            ( \_wire validated -> do
                                                                scoped <-
                                                                    withCanonicalProjectRoot cfgPath stateRoot $ \runRoot -> do
                                                                        opened <-
                                                                            withHarnessLifecycleProfile
                                                                                ( Authority.rootScopeAuthority
                                                                                    rootAuthority
                                                                                )
                                                                                authority
                                                                                (harnessRootRunId root)
                                                                                (harnessActiveMode (harnessRootModeLease root))
                                                                                unbound
                                                                                ( \profile -> do
                                                                                    drafts <-
                                                                                        either
                                                                                            (throwIO . LifecycleFailure . ("project plan: " ++) . show)
                                                                                            pure
                                                                                            (projectPlanDrafts harnessSpec runRoot validated)
                                                                                    planAction <-
                                                                                        either
                                                                                            (throwIO . LifecycleFailure . ("project plan: " ++) . show)
                                                                                            pure
                                                                                            ( withProjectPlan profile runRoot validated drafts $ \plan ->
                                                                                                case withCurrentFrame
                                                                                                    plan
                                                                                                    (cfgContext (validatedConfigValue validated))
                                                                                                    ( \_current _frame admittedContext -> do
                                                                                                        lifecycleAdmitted <-
                                                                                                            LifecycleContext.withValidatedLifecycleContext
                                                                                                                runRoot
                                                                                                                store
                                                                                                                plan
                                                                                                                (validatedContextValue admittedContext)
                                                                                                                ( \lifecycleContext ->
                                                                                                                    mask $ \restoreBound -> do
                                                                                                                        bindingStarted <- beginOwnedHarnessBinding closeControl
                                                                                                                        either (throwIO . LifecycleFailure) pure bindingStarted
                                                                                                                        persisted <-
                                                                                                                            withPersistedPlanSnapshot
                                                                                                                                rootAuthority
                                                                                                                                unbound
                                                                                                                                plan
                                                                                                                                ( \verified bound binding lease _normalRecovery -> do
                                                                                                                                    armed <-
                                                                                                                                        armOwnedHarnessBoundClose
                                                                                                                                            closeControl
                                                                                                                                            (currentHarnessCloseRoot root)
                                                                                                                                            (harnessRootModeLease root)
                                                                                                                                            lease
                                                                                                                                    either (throwIO . LifecycleFailure) pure armed
                                                                                                                                    restoreBound $ do
                                                                                                                                        ownedPayload <-
                                                                                                                                            either (throwIO . LifecycleFailure) pure
                                                                                                                                                =<< acquireOwnedRunConfig
                                                                                                                                                    ownedRoot
                                                                                                                                                    ( renderScopedProjectConfigBytes
                                                                                                                                                        harnessCodec
                                                                                                                                                        (validatedConfigValue validated)
                                                                                                                                                    )
                                                                                                                                        cfg <- variantHostConfig
                                                                                                                                        self <- currentSelfRef (InVMSelfPath ("/usr/local/bin/" ++ progName))
                                                                                                                                        rollbackAcquired <- newIORef False
                                                                                                                                        let forwardAction = do
                                                                                                                                                ran <-
                                                                                                                                                    runExactProjectUp
                                                                                                                                                        cfg
                                                                                                                                                        self
                                                                                                                                                        (harnessHandoffScope ownedProject authority)
                                                                                                                                                        loadForwardSigningKey
                                                                                                                                                        (runHarnessFailed rollbackAcquired cfg)
                                                                                                                                                        harnessSpec
                                                                                                                                                        rootAuthority
                                                                                                                                                        lease
                                                                                                                                                        verified
                                                                                                                                                        bound
                                                                                                                                                        binding
                                                                                                                                                        plan
                                                                                                                                                        lifecycleContext
                                                                                                                                                        ownedProject
                                                                                                                                                either (raiseForwardFailure lease) pure ran
                                                                                                                                            reverseAction = do
                                                                                                                                                destroyed <-
                                                                                                                                                    withExactHarnessDestroyGeneration
                                                                                                                                                        cfg
                                                                                                                                                        self
                                                                                                                                                        ownedProject
                                                                                                                                                        (harnessHandoffScope ownedProject authority)
                                                                                                                                                        store
                                                                                                                                                        closeControl
                                                                                                                                                        harnessSpec
                                                                                                                                                        runRoot
                                                                                                                                                        validated
                                                                                                                                                        (cfgContext (validatedConfigValue validated))
                                                                                                                                                        rootAuthority
                                                                                                                                                        (currentHarnessCloseRoot root)
                                                                                                                                                        (harnessRootModeLease root)
                                                                                                                                                        lease
                                                                                                                                                        verified
                                                                                                                                                        ( \destroyCloseRoot destroyMode destroyLease destroyPlan settled -> do
                                                                                                                                                            closing <- authorizeAndMarkExactHarnessClose store ownedProject closeControl destroyCloseRoot destroyMode destroyLease destroyPlan settled
                                                                                                                                                            case closing of
                                                                                                                                                                Left failure -> throwIO (LifecycleFailure failure)
                                                                                                                                                                Right closure -> do
                                                                                                                                                                    closeSettled <- settleOwnedHarnessClose closeControl closure
                                                                                                                                                                    either (throwIO . LifecycleFailure) pure closeSettled
                                                                                                                                                        )
                                                                                                                                                either (throwIO . LifecycleFailure) pure destroyed
                                                                                                                                            raiseForwardFailure refusalLease failure
                                                                                                                                                | not (isRefusal failure) =
                                                                                                                                                    throwIO (LifecycleFailure failure)
                                                                                                                                                | otherwise = do
                                                                                                                                                    acquired <- readIORef rollbackAcquired
                                                                                                                                                    if acquired
                                                                                                                                                        then throwIO (LifecycleFailure (lateRefusal failure))
                                                                                                                                                        else do
                                                                                                                                                            noEffects <- verifyBoundRunHasNoProjectResourcesAcquired refusalLease
                                                                                                                                                            case noEffects of
                                                                                                                                                                Right _ ->
                                                                                                                                                                    throwIO (SafetyRefusal (refusalDetail failure))
                                                                                                                                                                Left _ ->
                                                                                                                                                                    throwIO (LifecycleFailure (lateRefusal failure))
                                                                                                                                            runHarnessFailed rollbackAcquiredRef host _gate local =
                                                                                                                                                case Teardown.localWorkRun local of
                                                                                                                                                    Just _ -> do
                                                                                                                                                        writeIORef rollbackAcquiredRef True
                                                                                                                                                        pure (Step.TeardownForeignRetained "deferred to the Harness reverse owner")
                                                                                                                                                    Nothing | Teardown.localWorkPolicy local == Step.CoreManagedReverse -> do
                                                                                                                                                        writeIORef rollbackAcquiredRef True
                                                                                                                                                        pure (Step.TeardownForeignRetained "deferred to the Harness reverse owner")
                                                                                                                                                    Nothing -> runFailedDeclared host local
                                                                                                                                            isRefusal failure =
                                                                                                                                                safetyRefusalMarker `isInfixOf` failure
                                                                                                                                                    || refusedObservationMarker `isInfixOf` failure
                                                                                                                                            refusalDetail failure =
                                                                                                                                                case stripPrefix (safetyRefusalMarker ++ " ") failure of
                                                                                                                                                    Just detail -> detail
                                                                                                                                                    Nothing -> case stripPrefix (refusedObservationMarker ++ " ") failure of
                                                                                                                                                        Just detail -> detail
                                                                                                                                                        Nothing -> failure
                                                                                                                                            lateRefusal failure
                                                                                                                                                | refusedObservationMarker `isInfixOf` failure = failure
                                                                                                                                                | otherwise = refusedObservationMarker ++ " " ++ refusalDetail failure
                                                                                                                                            lifecycleBody = do
                                                                                                                                                putStrLn
                                                                                                                                                    ( "test run: generated the run config at "
                                                                                                                                                        ++ ownedHarnessConfigPath ownedRoot
                                                                                                                                                        ++ " (variant "
                                                                                                                                                        ++ T.unpack (variantIdText (variantDraftId draft))
                                                                                                                                                        ++ ", run "
                                                                                                                                                        ++ T.unpack runName
                                                                                                                                                        ++ ")"
                                                                                                                                                    )
                                                                                                                                                finalReverseRef <- newIORef reverseAction
                                                                                                                                                let finalReverseAction = readIORef finalReverseRef >>= id
                                                                                                                                                    restartAction = do
                                                                                                                                                        destroyed <-
                                                                                                                                                            withExactHarnessDestroyGeneration
                                                                                                                                                                cfg
                                                                                                                                                                self
                                                                                                                                                                ownedProject
                                                                                                                                                                (harnessHandoffScope ownedProject authority)
                                                                                                                                                                store
                                                                                                                                                                closeControl
                                                                                                                                                                harnessSpec
                                                                                                                                                                runRoot
                                                                                                                                                                validated
                                                                                                                                                                (cfgContext (validatedConfigValue validated))
                                                                                                                                                                rootAuthority
                                                                                                                                                                (currentHarnessCloseRoot root)
                                                                                                                                                                (harnessRootModeLease root)
                                                                                                                                                                lease
                                                                                                                                                                verified
                                                                                                                                                                ( \destroyCloseRoot destroyMode destroyLease destroyPlan settled -> do
                                                                                                                                                                    closureResult <- verifyExactHarnessDestroyClosure store destroyLease destroyPlan settled
                                                                                                                                                                    closure <- either (throwIO . LifecycleFailure) pure closureResult
                                                                                                                                                                    transitioned <-
                                                                                                                                                                        withFreshHarnessInvocationFrom
                                                                                                                                                                            store
                                                                                                                                                                            ownedProject
                                                                                                                                                                            destroyCloseRoot
                                                                                                                                                                            destroyMode
                                                                                                                                                                            destroyLease
                                                                                                                                                                            closure
                                                                                                                                                                            $ \freshRoot freshMode freshLease freshProfile freshCloseRoot -> do
                                                                                                                                                                                rearmed <-
                                                                                                                                                                                    rearmOwnedHarnessBoundClose
                                                                                                                                                                                        closeControl
                                                                                                                                                                                        freshCloseRoot
                                                                                                                                                                                        freshMode
                                                                                                                                                                                        freshLease
                                                                                                                                                                                either (throwIO . LifecycleFailure) pure rearmed
                                                                                                                                                                                freshDrafts <-
                                                                                                                                                                                    either
                                                                                                                                                                                        (throwIO . LifecycleFailure . ("project plan: " ++) . show)
                                                                                                                                                                                        pure
                                                                                                                                                                                        (projectPlanDrafts harnessSpec runRoot validated)
                                                                                                                                                                                freshPlanAction <-
                                                                                                                                                                                    either
                                                                                                                                                                                        (throwIO . LifecycleFailure . ("project plan: " ++) . show)
                                                                                                                                                                                        pure
                                                                                                                                                                                        ( withProjectPlan freshProfile runRoot validated freshDrafts $ \freshPlan ->
                                                                                                                                                                                            case withCurrentFrame
                                                                                                                                                                                                freshPlan
                                                                                                                                                                                                (cfgContext (validatedConfigValue validated))
                                                                                                                                                                                                ( \_freshCurrent _freshFrame freshAdmittedContext -> do
                                                                                                                                                                                                    freshLifecycleAdmitted <-
                                                                                                                                                                                                        LifecycleContext.withValidatedLifecycleContext
                                                                                                                                                                                                            runRoot
                                                                                                                                                                                                            store
                                                                                                                                                                                                            freshPlan
                                                                                                                                                                                                            (validatedContextValue freshAdmittedContext)
                                                                                                                                                                                                            ( \freshLifecycleContext -> do
                                                                                                                                                                                                                rebound <-
                                                                                                                                                                                                                    withRestartedBoundPlanSnapshot
                                                                                                                                                                                                                        freshRoot
                                                                                                                                                                                                                        freshLease
                                                                                                                                                                                                                        verified
                                                                                                                                                                                                                        freshPlan
                                                                                                                                                                                                                        ( \freshBound freshBinding -> do
                                                                                                                                                                                                                            let freshReverseAction = do
                                                                                                                                                                                                                                    destroyed <-
                                                                                                                                                                                                                                        withExactHarnessDestroyGeneration
                                                                                                                                                                                                                                            cfg
                                                                                                                                                                                                                                            self
                                                                                                                                                                                                                                            ownedProject
                                                                                                                                                                                                                                            (harnessHandoffScope ownedProject authority)
                                                                                                                                                                                                                                            store
                                                                                                                                                                                                                                            closeControl
                                                                                                                                                                                                                                            harnessSpec
                                                                                                                                                                                                                                            runRoot
                                                                                                                                                                                                                                            validated
                                                                                                                                                                                                                                            (cfgContext (validatedConfigValue validated))
                                                                                                                                                                                                                                            freshRoot
                                                                                                                                                                                                                                            freshCloseRoot
                                                                                                                                                                                                                                            freshMode
                                                                                                                                                                                                                                            freshLease
                                                                                                                                                                                                                                            verified
                                                                                                                                                                                                                                            ( \terminalCloseRoot terminalMode terminalLease terminalPlan terminalSettled -> do
                                                                                                                                                                                                                                                closing <- authorizeAndMarkExactHarnessClose store ownedProject closeControl terminalCloseRoot terminalMode terminalLease terminalPlan terminalSettled
                                                                                                                                                                                                                                                case closing of
                                                                                                                                                                                                                                                    Left failure -> throwIO (LifecycleFailure failure)
                                                                                                                                                                                                                                                    Right terminalClosure -> do
                                                                                                                                                                                                                                                        closeSettled <- settleOwnedHarnessClose closeControl terminalClosure
                                                                                                                                                                                                                                                        either (throwIO . LifecycleFailure) pure closeSettled
                                                                                                                                                                                                                                            )
                                                                                                                                                                                                                                    either (throwIO . LifecycleFailure) pure destroyed
                                                                                                                                                                                                                            writeIORef finalReverseRef freshReverseAction
                                                                                                                                                                                                                            writeIORef rollbackAcquired False
                                                                                                                                                                                                                            ran <-
                                                                                                                                                                                                                                runExactProjectUp
                                                                                                                                                                                                                                    cfg
                                                                                                                                                                                                                                    self
                                                                                                                                                                                                                                    (harnessHandoffScope ownedProject authority)
                                                                                                                                                                                                                                    loadForwardSigningKey
                                                                                                                                                                                                                                    (runHarnessFailed rollbackAcquired cfg)
                                                                                                                                                                                                                                    harnessSpec
                                                                                                                                                                                                                                    freshRoot
                                                                                                                                                                                                                                    freshLease
                                                                                                                                                                                                                                    verified
                                                                                                                                                                                                                                    freshBound
                                                                                                                                                                                                                                    freshBinding
                                                                                                                                                                                                                                    freshPlan
                                                                                                                                                                                                                                    freshLifecycleContext
                                                                                                                                                                                                                                    ownedProject
                                                                                                                                                                                                                            case ran of
                                                                                                                                                                                                                                Right () -> pure ()
                                                                                                                                                                                                                                Left failure
                                                                                                                                                                                                                                    | not (isRefusal failure) -> throwIO (LifecycleFailure failure)
                                                                                                                                                                                                                                    | otherwise -> do
                                                                                                                                                                                                                                        acquired <- readIORef rollbackAcquired
                                                                                                                                                                                                                                        if acquired
                                                                                                                                                                                                                                            then throwIO (LifecycleFailure (lateRefusal failure))
                                                                                                                                                                                                                                            else do
                                                                                                                                                                                                                                                noEffects <- verifyBoundRunHasNoProjectResourcesAcquired freshLease
                                                                                                                                                                                                                                                case noEffects of
                                                                                                                                                                                                                                                    Right _ -> throwIO (SafetyRefusal (refusalDetail failure))
                                                                                                                                                                                                                                                    Left _ -> throwIO (LifecycleFailure (lateRefusal failure))
                                                                                                                                                                                                                        )
                                                                                                                                                                                                                either
                                                                                                                                                                                                                    (throwIO . LifecycleFailure . ("project snapshot: " ++) . show)
                                                                                                                                                                                                                    pure
                                                                                                                                                                                                                    rebound
                                                                                                                                                                                                            )
                                                                                                                                                                                                    either
                                                                                                                                                                                                        (throwIO . LifecycleFailure . LifecycleContext.lifecycleContextErrorMessage)
                                                                                                                                                                                                        pure
                                                                                                                                                                                                        freshLifecycleAdmitted
                                                                                                                                                                                                ) of
                                                                                                                                                                                                Left failure -> throwIO (LifecycleFailure ("project frame: " ++ show failure))
                                                                                                                                                                                                Right admittedAction -> admittedAction
                                                                                                                                                                                        )
                                                                                                                                                                                freshPlanAction
                                                                                                                                                                    either
                                                                                                                                                                        (throwIO . LifecycleFailure . T.unpack . modeErrorMessage)
                                                                                                                                                                        pure
                                                                                                                                                                        transitioned
                                                                                                                                                                )
                                                                                                                                                        either (throwIO . LifecycleFailure) pure destroyed
                                                                                                                                                useLifecycle
                                                                                                                                                    authority
                                                                                                                                                    (renderScopedProjectConfigBytes harnessCodec (validatedConfigValue validated))
                                                                                                                                                    (restartingHarnessLifecycle forwardAction restartAction finalReverseAction)
                                                                                                                                        lifecycleBody
                                                                                                                                            `finally` removeGeneratedConfig ownedRoot ownedPayload
                                                                                                                                )
                                                                                                                        either
                                                                                                                            (throwIO . LifecycleFailure . ("project snapshot: " ++) . show)
                                                                                                                            pure
                                                                                                                            persisted
                                                                                                                )
                                                                                                        either
                                                                                                            (throwIO . LifecycleFailure . LifecycleContext.lifecycleContextErrorMessage)
                                                                                                            pure
                                                                                                            lifecycleAdmitted
                                                                                                    ) of
                                                                                                    Left failure -> throwIO (LifecycleFailure ("project frame: " ++ show failure))
                                                                                                    Right admittedAction -> admittedAction
                                                                                            )
                                                                                    planAction
                                                                                )
                                                                        either
                                                                            (throwIO . LifecycleFailure . T.unpack . Authority.authorityErrorMessage)
                                                                            id
                                                                            opened
                                                                either
                                                                    (throwIO . LifecycleFailure . ("test run: invalid project root: " ++) . show)
                                                                    pure
                                                                    scoped
                                                            )
                                                        )
                                                either (throwIO . LifecycleFailure) pure assembled
                                            )
                            )
                      where
                        draft = selectedVariantDraft selectedVariant
                    ownership =
                        protectedProjectRunOwnership
                            project
                            ownershipRoot
                            (SiblingDirectory siblingDirectory)
                            (DataParent (canonicalProjectRootPath ownershipRoot </> testDataRoot))
                runSuiteSelection (durableDataPath (canonicalProjectRootPath ownershipRoot)) ownership suite (map variantFor (planVariants admittedPlan))
        outcome <-
            either
                (die . ("test run: invalid project root: " ++) . show)
                pure
                resolved
        case outcome of
            Left err -> die err
            Right report -> do
                putStr (reportCard report)
                let verdict = runVerdict admittedPlan report
                (if verdictFails verdict then die else putStrLn) (renderRunVerdict verdict)
    removeGeneratedConfig ownedRoot ownedPayload = do
        removed <- releaseOwnedRunConfig ownedRoot ownedPayload
        -- A release conflict is cleanup, not a broken variant: leave the origin
        -- record standing so the ownership finalizer's reclaim reports it as
        -- 'HarnessGeneratedConfigCleanupFailed' instead of raising out of the body.
        either (hPutStrLn stderr . ("test run: generated config left in place: " ++)) pure removed

{- | The defaultless @init@ flag bundle the @test init@ / harness path uses: no
output/source-root/role overrides, so the project's builder supplies all
defaults.
-}
defaultInitArgs :: InitArgs
defaultInitArgs =
    InitArgs
        { role = Context.HostOrchestrator
        , alsoRoles = []
        , output = Nothing
        , sourceRoot = Nothing
        , mCpu = Nothing
        , memory = Nothing
        , storage = Nothing
        , dockerfile = Nothing
        , haReplicas = Nothing
        , existingOutput = RefuseExistingOutput
        }

{- | The @check-code@ verb: the fail-fast image-build quality gate. After admission
it interprets one 'CheckRoute' at the root it admitted: the common check, then the project's extension.
-}
checkCodeCommand ::
    forall cfg configScope specDigest.
    (KnownScopeKind configScope, ProjectCfg cfg) =>
    ProjectCodec configScope specDigest cfg ->
    String ->
    CheckRoute ->
    Mod CommandFields (IO ())
checkCodeCommand codec progName route =
    command
        "check-code"
        ( info
            (pure authenticatedGate)
            (progDesc "Run the mandatory common code check, then the project's additive checks")
        )
  where
    authenticatedGate =
        withSiblingValidatedProjectConfigRoot codec (T.pack progName) Context.CheckCodeCommand [] $ \_wire validated ctx root ->
            if Context.contextKind ctx == Context.ImageBuildContainer
                then runAuthenticated validated ctx
                else runCheckRoute route (canonicalProjectRootPath root)

    runAuthenticated ::
        forall configId.
        ValidatedConfig configScope specDigest configId (cfg configScope) ->
        Context.BinaryContext ->
        IO ()
    runAuthenticated validated ctx = do
        let signedRoot = T.unpack (Context.sourceRoot ctx)
        executable <- getExecutablePath
        verification <- installedBuildVerificationKey "/run/secrets/hostbootstrap-build-verification"
        channel <- readBuildChannel "/run/secrets/hostbootstrap-build-channel"
        coordinatorRead <- try (ByteString.readFile "/run/secrets/hostbootstrap-build-coordinator")
        key <- either (die . buildErrorMessage) pure verification
        delivered <- either (die . buildErrorMessage) pure channel
        coordinatorBytes <-
            either
                (die . ("build authority: coordinator identity is unavailable: " <>) . displayException)
                pure
                (coordinatorRead :: Either SomeException ByteString.ByteString)
        coordinator <-
            either
                (die . const "build authority: coordinator identity is not UTF-8")
                (pure . T.strip)
                (TextEncoding.decodeUtf8' coordinatorBytes)
        verified <-
            verifyBuildInvocation
                key
                (buildProjectNameFromText (T.pack progName))
                (buildSpecDigestFromText (projectCodecSpecDigest codec))
                (buildConfigDigestFromText (validatedConfigDigest validated))
                (coordinatorDigestFromText coordinator)
                (buildSourceRootFromFilePath signedRoot)
                (builderPathFromFilePath executable)
                delivered
                ( \frame authority -> do
                    admitted <- authorizeCheckCode frame authority
                    either (die . buildErrorMessage) (const (runCheckRoute route signedRoot)) admitted
                )
        either (die . buildErrorMessage) pure verified

{- | The @context@ command group (§ Z): read-only composition introspection plus
the absorbed read-only config-inspection surfaces (@show@ / @schema@ / @render@ /
@path@). Child-config creation is the @context-init@ chain step inside @project
up@, not a @context@ subcommand; config generation is @project init@.
-}
contextCommand ::
    forall cfg configScope specDigest.
    (ProjectCfg cfg) =>
    ProjectCodec configScope specDigest cfg ->
    String ->
    [ConfigArtifact] ->
    (InitArgs -> IO (cfg configScope)) ->
    Mod CommandFields (IO ())
contextCommand codec progName projectArtifacts _initBuilder =
    command
        "context"
        ( info
            (hsubparser (inspectCmd <> showCmd <> schemaCmd <> renderCmd <> showPathCmd))
            (progDesc "Read-only: render the lift composition and inspect/describe the project-local config")
        )
  where
    artifacts = coreArtifacts ++ projectArtifacts

    showPathCmd =
        command
            "path"
            ( info
                (pure (putStrLn (projectConfigFileName (T.pack progName))))
                (progDesc "Print the canonical project-local config filename")
            )

    showCmd =
        command
            "show"
            ( info
                (showAction <$> fileArg progName)
                (progDesc "Decode a <project>.dhall and print its composition")
            )
    showAction path = do
        cfg <- readContextConfig path
        putStr (Context.renderComposition (cfgContext cfg))

    schemaCmd =
        command
            "schema"
            ( info
                (pure schemaAction)
                (progDesc "Print the Dhall schema the binary's decoders accept (the in-scope artifact union)")
            )
    schemaAction =
        putStrLn $ T.unpack $ schemaUnion artifacts

    renderCmd =
        command
            "render"
            ( info
                (renderAction <$> optional artifactOpt)
                (progDesc "Render static Dhall artifact examples from the reusable vocabulary")
            )
    artifactOpt =
        strOption (long "artifact" <> metavar "NAME" <> help "render only the named artifact")
    renderAction mname = case mname of
        Nothing -> putStr (concatMap renderOne artifacts)
        Just n ->
            case find ((== T.pack n) . artifactName) artifacts of
                Just a -> putStr (renderOne a)
                Nothing ->
                    die $
                        "context render: unknown artifact "
                            ++ show n
                            ++ "; available: "
                            ++ intercalate ", " (map (T.unpack . artifactName) artifacts)
    renderOne a = T.unpack (artifactName a) <> ":\n" <> T.unpack (renderText a) <> "\n\n"
    inspectCmd =
        command
            "inspect"
            ( info
                (pure runInspect)
                (progDesc "Render the lift composition with the current frame highlighted (read-only)")
            )
    runInspect = do
        path <- siblingProjectConfigPath (T.pack progName)
        cfg <- readContextConfig path
        putStr (Context.renderComposition (cfgContext cfg))
    -- Read-only guarded decode for the @context@ introspection subcommands.
    -- Unlike the gated command path ('loadSiblingProjectConfig'), @context@
    -- introspects ANY sibling <project>.dhall uniformly, so this guards the read
    -- (missing / unreadable / ill-typed) with a one-line diagnostic instead of a
    -- raw backtrace, and imposes no command-class gate.
    readContextConfig path = do
        exists <- doesFileExist path
        unless exists (die ("context: no config at " ++ path))
        -- First-stage envelope check, before any decoder runs: a service role wire is
        -- not a project config, and the Production codec would only mislead about it.
        raw <- ByteString.readFile path
        text <-
            either
                (const (die ("context: failed to decode " ++ path ++ " with the Production project codec: the file is not valid UTF-8")))
                pure
                (TextEncoding.decodeUtf8' raw)
        -- Imports resolve from the file's own directory, as the sibling-config read does.
        let settings = runIdentity (Dhall.rootDirectory (const (Identity (takeDirectory path))) Dhall.defaultInputSettings)
        kind <- inspectConfigWireKind settings text
        when (kind == ServiceRoleWire) $
            die ("context: " ++ path ++ " holds a service role wire; context renders a full project config")
        decoded <- try (decodeProjectCodecWithSettings codec settings text)
        case decoded of
            Left (e :: SomeException) ->
                die
                    ( "context: failed to decode "
                        ++ path
                        ++ " with the Production project codec: "
                        ++ takeWhile (/= '\n') (show e)
                    )
            Right cfg -> pure cfg

{- | The @init@ parser shared by @project init@ (§ Y) and @service init@ (§ AA):
write a project-local @<project>.dhall@ without requiring an existing config (a
bootstrap entrypoint). @defaultRole@ selects the role the generated config
declares when @--role@ is not given ('Context.HostOrchestrator' for @project init@,
'Context.ClusterService' for @service init@). It is the parsed role kind, not its
rendered text, because @--role@ accepts aliases and normalises case and
separators: an operator who writes @--role host@ asks for the same role as one
who writes @--role host-orchestrator@, and the identity decision below is about
the role, not about the spelling it arrived in. The flags carry **no** core default values
(the project's Production assembly supplies every omitted default), so the
parser yields a defaultless 'InitArgs' which the single assembler interprets.
Python does not trigger this
surface; it builds the host-native binary and execs it (§ M).
When @project init@ writes the root host-orchestrator config at the executable's
actual sibling path, root handoff and build identity provisioning runs after
config publication and is not rolled back with it. A provisioning failure
leaves the published config; rerunning with @--if-missing@ completes provisioning.
Alternate output paths, child roles, and @service init@ cannot mint those root
secrets.
-}
initParserInfo ::
    forall cfg configScope specDigest.
    ProjectCodec configScope specDigest cfg ->
    String ->
    String ->
    Context.ContextKind ->
    Bool ->
    (InitArgs -> IO (cfg configScope)) ->
    ParserInfo (IO ())
initParserInfo codec progName commandLabel defaultRole installRootIdentity initBuilder =
    info
        ( initAction
            <$> optional outputOpt
            <*> roleOpt
            <*> optional initSourceRootOpt
            <*> optional dockerfileOpt
            <*> optional initCpuOpt
            <*> optional memoryOpt
            <*> optional storageOpt
            <*> optional haReplicasOpt
            <*> existingOutputOpt
            <*> many alsoRoleOpt
        )
        (progDesc "Write a project-local <project>.dhall without requiring an existing config")
  where
    initAction moutput roleName mroot mDockerfile mcpu mMemory mStorage mha existingPolicy alsoRolesRaw = do
        roleKind <- either die pure (parseConfigRole roleName)
        -- Leaf service placements may declare additional service roles (§ X).
        -- The project assembler interprets and validates these --also-role
        -- additions alongside the primary --role.
        extraRoles <- mapM (either die pure . parseConfigRole) alsoRolesRaw
        outPath <- maybe defaultProjectConfigPath pure moutput
        -- Only the root's installed config is the one the lifecycle verbs read.
        installsRoot <-
            if installRootIdentity && roleKind == defaultRole
                then do
                    installedConfig <- normalise <$> makeAbsolute outPath
                    expectedConfig <- defaultProjectConfigPath >>= fmap normalise . makeAbsolute
                    pure (installedConfig == expectedConfig)
                else pure False
        root <- case mroot of
            Nothing | installsRoot -> Just <$> installedSourceRoot outPath
            _ -> pure mroot
        let args =
                InitArgs
                    { role = roleKind
                    , alsoRoles = extraRoles
                    , output = moutput
                    , sourceRoot = root
                    , mCpu = mcpu
                    , memory = T.pack <$> mMemory
                    , storage = T.pack <$> mStorage
                    , dockerfile = T.pack <$> mDockerfile
                    , haReplicas = mha
                    , existingOutput = existingPolicy
                    }
        cfg <- initBuilder args
        published <- publishScopedProjectConfigFile existingPolicy codec outPath cfg
        case published of
            ConfigPublished -> pure ()
            ConfigKeptExisting ->
                putStrLn (commandLabel ++ ": " ++ outPath ++ " already present")
            ConfigRefusedExisting ->
                die (commandLabel ++ ": " ++ outPath ++ " already exists (pass --force to overwrite)")
        when installsRoot $ do
            executable <- getExecutablePath
            provisioned <- provisionInstalledIdentity executable
            either die pure provisioned
    defaultProjectConfigPath = do
        exe <- getExecutablePath
        pure (takeDirectory exe </> progName ++ ".dhall")
    {- Lifecycle admission compares the recorded source root with the canonical
    project root, and the project's plan derives host paths from it, so the
    installed config records that root itself. The assembler cannot read it,
    and the invoking directory can be elsewhere. -}
    installedSourceRoot outPath = do
        directory <- takeDirectory <$> makeAbsolute outPath
        canonicalizePath $
            if takeFileName directory == ".build" then takeDirectory directory else directory
    outputOpt =
        strOption
            ( long "output"
                <> short 'o'
                <> metavar "FILE"
                <> help "path to write; defaults to the executable sibling <project>.dhall"
            )
    roleOpt =
        strOption
            ( long "role"
                <> metavar "ROLE"
                <> value (T.unpack (renderConfigRole defaultRole))
                <> showDefault
                <> help ("local role (" ++ T.unpack (T.intercalate (T.pack ", ") configRoleNames) ++ ")")
            )
    {- The two behaviours are mutually exclusive options over one value, so
    "overwrite it" and "leave it alone" cannot both be asked for. -}
    existingOutputOpt =
        flag' OverwriteExistingOutput (long "force" <> help "overwrite OUTPUT when it already exists")
            <|> flag'
                KeepExistingOutput
                (long "if-missing" <> help "no-op when OUTPUT already exists (idempotent ensure)")
            <|> pure RefuseExistingOutput
    alsoRoleOpt =
        strOption
            ( long "also-role"
                <> metavar "ROLE"
                <> help "grant an additional role's authority to this config (repeatable; a multi-role config, see X)"
            )
    dockerfileOpt =
        strOption
            ( long "dockerfile"
                <> metavar "PATH"
                <> help "project Dockerfile path recorded in the generated config (project default when omitted)"
            )
    initSourceRootOpt =
        strOption
            ( long "source-root"
                <> metavar "DIR"
                <> help "source root recorded in the generated context; the installed root config defaults to its project root"
            )
    initCpuOpt =
        option auto (long "cpu" <> metavar "N" <> help "CPU resource budget (project default when omitted)") :: Parser Natural
    memoryOpt =
        strOption
            ( long "memory"
                <> metavar "TEXT"
                <> help "memory resource budget (project default when omitted)"
            )
    storageOpt =
        strOption
            ( long "storage"
                <> metavar "TEXT"
                <> help "storage resource budget (project default when omitted)"
            )
    haReplicasOpt =
        option auto (long "ha-replicas" <> metavar "N" <> help "HA replica count recorded in deploy settings (project default when omitted)") :: Parser Natural

{- | The @project@ lifecycle command (§ Y): @init@ writes the root config, then
the recursive interpreter brings the chain @up@ / @down@ / @destroy@. @project up
--dry-run@ renders the pure @chain cfg@ plan (the single representation, § W);
@project up@ interprets it recursively from the current frame; @project down@
stops service/VM frames and tears down kind clusters, removing no filesystem path
(the teardown removal set is empty); @project destroy@ also deletes everything the
chain provisioned — for a VM-backed project, the provider VM and its disk. Cluster
teardown never enumerates the plan's @.data@ path for removal, which is the whole
of the never-delete-@.data@ invariant: it is not host mirroring, and the path
still lives inside whatever frame @destroy@ deletes.
-}
projectCommandGroup ::
    forall projectId cfg specDigest.
    (ProjectCfg cfg) =>
    Authority.InstalledProjectIdentity projectId ->
    FinalizedProjectSpec (V.Production projectId) specDigest cfg ->
    String ->
    (InitArgs -> IO (cfg (V.Production projectId))) ->
    Mod CommandFields (IO ())
projectCommandGroup project finalizedSpec progName initBuilder =
    command
        "project"
        ( info
            (hsubparser (pInit <> pUp <> pDown <> pDestroy))
            (progDesc "Project lifecycle: init the root config, then interpret the chain (up/down/destroy)")
        )
  where
    codec = finalizedProjectCodec finalizedSpec
    pInit = command "init" (initParserInfo codec progName "project init" Context.HostOrchestrator True initBuilder)
    pUp =
        command
            "up"
            ( info
                (runUp <$> switch (long "dry-run" <> help "render the chain plan without acting"))
                (progDesc "Interpret the chain from the current frame (idempotent); --dry-run renders the plan")
            )
    pDown =
        command
            "down"
            (info (pure runDown) (progDesc "Stop service/VM frames and tear down kind clusters; remove no filesystem path"))
    pDestroy =
        command
            "destroy"
            (info (pure runDestroy) (progDesc "Stop then delete everything the chain provisioned, including any provider VM and its disk"))

    -- @project up@ is an operator entry at the host root. Child frames enter
    -- through the lifecycle-child dispatch, not another operator command.
    --
    -- The sibling is read and admitted **once** here (§ 15.9). Plan
    -- construction and every step the plan runs consume that one
    -- 'ValidatedConfig' snapshot, so replacing @<project>.dhall@ mid-run cannot
    -- change what the running chain executes.
    runUp dryRun =
        withSiblingValidatedProjectConfigRoot codec (T.pack progName) Context.HostOrchestratorCommand [] $ \wire validated ctx root -> do
            unless (null (Context.parentChain ctx)) $
                die "project up: operator entry requires the root frame; invoke this command from the installed root binary"
            -- A preview renders the chain an admission would run from the
            -- validated config alone and exits before the protected store is
            -- opened: it takes no Production mode, writes no lease, re-arms no
            -- closed invocation and consumes no lifecycle-profile slot.
            when dryRun $ do
                case projectPlanDrafts finalizedSpec root validated >>= \drafts -> withProjectPlanPreview root validated drafts renderChainPreview of
                    Left failure -> die ("project up --dry-run: " ++ show failure)
                    Right rendered -> putStr rendered
                exitSuccess
            executable <- getExecutablePath
            installedIdentity <- validateInstalledIdentity executable
            either die pure installedIdentity
            store <- openAuthorityStore root
            resumed <-
                withResumedProductionMigrationUp
                    store
                    project
                    codec
                    wire
                    validated
                    (either (Left . ModeInvalidIdentity . T.pack . show) Right (projectPlanDrafts finalizedSpec root validated))
                    $ \authority lease verified bound binding candidate ->
                        case withCurrentFrame
                            candidate
                            ctx
                            ( \current _frame admitted ->
                                runRecoveredProjectUp store root finalizedSpec authority lease verified bound binding candidate current admitted
                            ) of
                            Left failure -> die ("project frame: " <> show failure)
                            Right admittedAction -> admittedAction
            case resumed of
                Left failure -> die (T.unpack (modeErrorMessage failure))
                Right (Just ()) -> pure ()
                Right Nothing -> do
                    recovered <-
                        withRecoveredProductionPlan store root wire validated ctx $
                            \recoveredSpec authority _mode lease verified bound binding plan current _frame admitted ->
                                runRecoveredProjectUp store root recoveredSpec authority lease verified bound binding plan current admitted
                    case recovered of
                        Right () -> pure ()
                        Left failure
                            | startsFreshProductionInvocation failure ->
                                withFreshProductionPlan store root validated ctx Authority.ProjectUp $ \productionRoot plan current _frame admittedContext ->
                                    do
                                        let rootAuthority = productionRootAuthority productionRoot
                                            unbound = productionRootUnboundLease productionRoot
                                        lifecycle <-
                                            LifecycleContext.withValidatedLifecycleContext
                                                root
                                                store
                                                plan
                                                (validatedContextValue admittedContext)
                                                ( \validatedLifecycle -> do
                                                    cfg <- hostConfig
                                                    self <- currentSelfRef (InVMSelfPath ("/usr/local/bin/" ++ progName))
                                                    persisted <-
                                                        withPersistedPlanSnapshot
                                                            rootAuthority
                                                            unbound
                                                            plan
                                                            ( \verified bound binding lease _normalRecovery ->
                                                                runBoundProjectUp
                                                                    root
                                                                    cfg
                                                                    self
                                                                    finalizedSpec
                                                                    rootAuthority
                                                                    lease
                                                                    verified
                                                                    bound
                                                                    binding
                                                                    plan
                                                                    current
                                                                    (validatedContextValue admittedContext)
                                                                    validatedLifecycle
                                                            )
                                                    either (die . ("project snapshot: " ++) . show) pure persisted
                                                )
                                        either
                                            (die . LifecycleContext.lifecycleContextErrorMessage)
                                            pure
                                            lifecycle
                        Left failure -> die ("project snapshot: " ++ show failure)
    runDown = withRecordedProductionMigrationReverse Authority.ProjectDown $
        withSiblingValidatedProjectConfigRoot codec (T.pack progName) Context.HostOrchestratorCommand [] $ \_wire validated ctx root -> do
            unless (null (Context.parentChain ctx)) $
                die "project down: operator entry requires the root frame; invoke this command from the installed root binary"
            cfg <- hostConfig
            runProductionTeardown
                root
                validated
                ctx
                cfg
                Authority.ProjectDown
    runDestroy = withRecordedProductionMigrationReverse Authority.ProjectDestroy $
        withSiblingValidatedProjectConfigRoot codec (T.pack progName) Context.HostOrchestratorCommand [] $ \_wire validated ctx root -> do
            unless (null (Context.parentChain ctx)) $
                die "project destroy: operator entry requires the root frame; invoke this command from the installed root binary"
            cfg <- hostConfig
            runProductionTeardown
                root
                validated
                ctx
                cfg
                Authority.ProjectDestroy

    withRecordedProductionMigrationReverse :: Authority.ProjectVerb verb -> IO () -> IO ()
    withRecordedProductionMigrationReverse verb ordinary = do
        configPath <- siblingProjectConfigPath (T.pack progName)
        cwd <- getCurrentDirectory
        let sibling = takeDirectory configPath
            anchor
                | takeFileName sibling == ".build" = takeDirectory sibling
                | otherwise = sibling
        selected <- resumeAt configPath cwd
        case selected of
            Just () -> pure ()
            Nothing
                | cwd == anchor -> ordinary
                | otherwise -> resumeAt configPath anchor >>= maybe ordinary pure
      where
        resumeAt configPath base = do
            resolved <- withCanonicalProjectRoot configPath base $ \root -> do
                let canonical = canonicalProjectRootPath root
                    authorityPath = canonical </> ".hostbootstrap" </> "authority" </> T.unpack (Authority.installedProjectName project)
                present <- doesDirectoryExist authorityPath
                if not present
                    then pure Nothing
                    else do
                        store <- either (dieAuthority . T.unpack . protectedErrorMessage) pure =<< openExistingProtectedStore authorityPath
                        liveness <- either (dieAuthority . T.unpack . protectedErrorMessage) pure (mkRecordName (Authority.installedProjectName project))
                        reportedFrame <- fmap T.pack <$> lookupEnv "HOSTBOOTSTRAP_CURRENT_FRAME"
                        held <- withRunLiveness store liveness $
                            withPreparedProductionMigrationReverse store project verb canonical (validateProductionMigrationReverseRoute verb reportedFrame) (pure ()) $
                                \rootAuthority _lease selected _admission source resources signing finish -> do
                                    host <- hostConfig
                                    result <-
                                        settleLocalProductionMigrationReverseKernel
                                            store
                                            rootAuthority
                                            selected
                                            source
                                            resources
                                            (runNativeRelease host)
                                            (runNativeStop host)
                                            ( \snapshot target requests acknowledge -> do
                                                loaded <- loadForwardSigningKey
                                                case loaded of
                                                    Left failure -> pure (Left (T.pack failure))
                                                    Right key ->
                                                        runProductionMigrationChildBatchLifecycleKernel
                                                            host
                                                            store
                                                            key
                                                            (T.pack ("/usr/local/bin/" <> progName))
                                                            rootAuthority
                                                            signing
                                                            snapshot
                                                            target
                                                            requests
                                                            acknowledge
                                            )
                                            finish
                                    either (dieAuthority . T.unpack . modeErrorMessage) pure result
                        case held of
                            Left failure -> dieAuthority (T.unpack (protectedErrorMessage failure))
                            Right Nothing -> dieAuthority "another operator invocation owns Production run liveness"
                            Right (Just result) -> either (dieAuthority . T.unpack . modeErrorMessage) pure result
            either (dieAuthority . show) pure resolved

        runNativeRelease host snapshot frame operation adapter revision gate previous =
            case (operation, adapter, revision) of
                ("core:deploy-kind", "core-managed", 1) ->
                    runRecoveredKindDelete host (Authority.installedProjectName project) "production" snapshot frame gate previous
                ("core:deploy-vm", "project-managed", 1) ->
                    fmap (either (Left . T.pack . show) Right) (runRecoveredProviderDelete host snapshot frame gate previous)
                _ -> pure (Left "the retained root release adapter is unrecognized")

        runNativeStop host snapshot frame gate previous =
            fmap (either (Left . T.pack . show) Right) (runRecoveredProviderStop host snapshot frame gate previous)

    -- \| Admit the sole fresh Production plan for one command invocation.
    --
    --    The Production root, lifecycle profile, draft stream, exact plan, and
    --    current-frame evidence are opened in that order.  The one 'withProjectPlan'
    --    site is deliberately private to this helper, so a command body cannot mint
    --    another local plan identity after receiving the first one.
    --
    withFreshProductionPlan ::
        forall rootId configId verb result.
        ProtectedStore ->
        CanonicalProjectRoot (V.Production projectId) rootId ->
        ValidatedConfig
            (V.Production projectId)
            specDigest
            configId
            (cfg (V.Production projectId)) ->
        Context.BinaryContext ->
        Authority.ProjectVerb verb ->
        ( forall brokerGeneration planId frame.
          ProductionRoot projectId brokerGeneration verb ->
          ProjectPlan
            (V.Production projectId)
            specDigest
            planId
            configId
            cfg ->
          CurrentFrame (V.Production projectId) planId frame ->
          ProjectFrame
            (V.Production projectId)
            specDigest
            planId
            configId
            frame ->
          ValidatedContext (V.Production projectId) planId frame ->
          IO result
        ) ->
        IO result
    withFreshProductionPlan store root validated ctx verb use = do
        opened <-
            withProductionRoot store project verb $ \productionRoot -> do
                let rootAuthority = productionRootAuthority productionRoot
                    unbound = productionRootUnboundLease productionRoot
                profiled <-
                    withProductionLifecycleProfile
                        (Authority.rootScopeAuthority rootAuthority)
                        (productionActiveMode (productionRootModeLease productionRoot))
                        unbound
                        ( \profile -> do
                            drafts <-
                                either
                                    (die . ("project plan: " ++) . show)
                                    pure
                                    (projectPlanDrafts finalizedSpec root validated)
                            planAction <-
                                either
                                    (die . ("project plan: " ++) . show)
                                    pure
                                    ( withProjectPlan
                                        profile
                                        root
                                        validated
                                        drafts
                                        ( \plan ->
                                            case withCurrentFrame plan ctx (use productionRoot plan) of
                                                Left failure -> die ("project frame: " ++ show failure)
                                                Right admittedAction -> admittedAction
                                        )
                                    )
                            planAction
                        )
                case profiled of
                    Left failure -> pure (Left (ModeAuthorityFailure failure))
                    Right admittedAction -> Right <$> admittedAction
        either (die . T.unpack . modeErrorMessage) pure opened

    -- \| Reconstruct the sole local plan identity named by an existing bound
    --    Production invocation.
    --
    --    Snapshot admission owns the @planId@ quantifier.  Profile refinement,
    --    candidate-spec/config alignment, reconstruction, current-frame admission,
    --    and the consumer all remain beneath that same binder.
    --
    withRecoveredProductionPlan ::
        forall rootId configDigest configId result.
        ProtectedStore ->
        CanonicalProjectRoot (V.Production projectId) rootId ->
        VerifiedConfigWire (V.Production projectId) configDigest configId ->
        ValidatedConfig
            (V.Production projectId)
            specDigest
            configId
            (cfg (V.Production projectId)) ->
        Context.BinaryContext ->
        ( forall brokerGeneration recoveredSpecDigest planDigest planId frame.
          FinalizedProjectSpec
            (V.Production projectId)
            recoveredSpecDigest
            cfg ->
          Authority.RootInvocationAuthority
            (V.Production projectId)
            brokerGeneration
            Authority.VerbUp ->
          ProjectModeLease projectId ProductionMode brokerGeneration ->
          BoundRunLease
            (V.Production projectId)
            recoveredSpecDigest
            planDigest
            brokerGeneration ->
          VerifiedPlanSnapshot
            (V.Production projectId)
            recoveredSpecDigest
            planDigest ->
          BoundPlanSnapshot
            (V.Production projectId)
            recoveredSpecDigest
            planDigest
            planId ->
          PlanDigestBinding
            (V.Production projectId)
            recoveredSpecDigest
            planDigest
            planId ->
          ProjectPlan
            (V.Production projectId)
            recoveredSpecDigest
            planId
            configId
            cfg ->
          CurrentFrame (V.Production projectId) planId frame ->
          ProjectFrame
            (V.Production projectId)
            recoveredSpecDigest
            planId
            configId
            frame ->
          ValidatedContext (V.Production projectId) planId frame ->
          IO result
        ) ->
        IO (Either SnapshotError result)
    withRecoveredProductionPlan store root candidateWire candidateConfig ctx use =
        withBoundPlanSnapshot
            store
            project
            ( \closeKey ->
                die
                    ( "project recovery: the prior Production invocation has a terminal acknowledgment "
                        ++ show closeKey
                        ++ "; terminal close recovery is required"
                    )
            )
            ( \rootAuthority modeLease lease verified bound binding recovery -> do
                profiledAction <-
                    either
                        (die . T.unpack . modeErrorMessage)
                        pure
                        ( withRecoveredProductionLifecycleProfile
                            rootAuthority
                            modeLease
                            lease
                            verified
                            bound
                            binding
                            recovery
                            ( \profile -> do
                                candidateDrafts <-
                                    either
                                        (die . ("project plan: " <>) . show)
                                        pure
                                        (projectPlanDrafts finalizedSpec root candidateConfig)
                                differs <-
                                    either
                                        (die . T.unpack . modeErrorMessage)
                                        pure
                                        (recoveredProjectUpCandidateDiffers profile candidateConfig candidateDrafts)
                                if differs
                                    then do
                                        migrated <-
                                            withActivatedRecoveredProductionMigration project profile lease verified codec candidateWire candidateConfig candidateDrafts $
                                                \newVerified newBound newBinding newLease admission candidate -> do
                                                    unless
                                                        ( admissionPlanDigest admission == stablePlanSnapshotDigest (renderSnapshot candidate)
                                                            && admissionBrokerGeneration admission == Authority.brokerEpochWord (Authority.rootAuthorityEpoch rootAuthority)
                                                        )
                                                        (die "project migration: the active session admission differs from the committed candidate")
                                                    case withCurrentFrame candidate ctx (use finalizedSpec rootAuthority modeLease newLease newVerified newBound newBinding candidate) of
                                                        Left failure -> die ("project frame: " <> show failure)
                                                        Right admittedAction -> admittedAction
                                        either (die . T.unpack . modeErrorMessage) pure migrated
                                    else do
                                        inputsAction <-
                                            either
                                                (die . ("project recovery: " ++) . show)
                                                pure
                                                ( withRecoveredProductionProjectPlanInputs
                                                    profile
                                                    root
                                                    finalizedSpec
                                                    candidateConfig
                                                    ( \recoveredSpec recoveredConfig recoveredDrafts -> do
                                                        planAction <-
                                                            either
                                                                (die . ("project recovery: " ++) . show)
                                                                pure
                                                                ( withRecoveredProductionProjectPlan
                                                                    profile
                                                                    root
                                                                    verified
                                                                    bound
                                                                    binding
                                                                    recoveredConfig
                                                                    recoveredDrafts
                                                                    ( \plan ->
                                                                        case withCurrentFrame plan ctx (use recoveredSpec rootAuthority modeLease lease verified bound binding plan) of
                                                                            Left failure -> die ("project frame: " ++ show failure)
                                                                            Right admittedAction -> admittedAction
                                                                    )
                                                                )
                                                        planAction
                                                    )
                                                )
                                        inputsAction
                            )
                        )
                profiledAction
            )

    -- Only a genuinely new store, an exactly retained unbound retry, or a
    -- durable reverse-root refusal may enter the fresh branch.  The refusal
    -- enters it so that Production root admission decides: that admission
    -- accepts only the lease a settled Down retained and refuses every
    -- in-flight row before any write.  Every corruption, immutable-snapshot
    -- conflict, wrong mode, missing lease, or store failure stays fatal.
    startsFreshProductionInvocation :: SnapshotError -> Bool
    startsFreshProductionInvocation failure = case failure of
        SnapshotVerificationError (ModeWrongMode "production" "absent") -> True
        SnapshotVerificationError (ModeLeaseNotBindable "production" "unbound") -> True
        SnapshotVerificationError ModeReverseRootInProgress -> True
        _ -> False

    -- \| Run one already bound exact Production @up@ invocation.
    --
    --    Journal, frame cursor, authority, Chain, and the final Execute-to-Teardown
    --    transition all consume the same plan identity.  A recovered Teardown cursor
    --    means this invocation's current-frame interpretation already completed.
    --
    runRecoveredProjectUp ::
        forall rootId brokerGeneration exactSpecDigest planDigest planId configId frame.
        ProtectedStore ->
        CanonicalProjectRoot (V.Production projectId) rootId ->
        FinalizedProjectSpec
            (V.Production projectId)
            exactSpecDigest
            cfg ->
        Authority.RootInvocationAuthority
            (V.Production projectId)
            brokerGeneration
            Authority.VerbUp ->
        BoundRunLease
            (V.Production projectId)
            exactSpecDigest
            planDigest
            brokerGeneration ->
        VerifiedPlanSnapshot
            (V.Production projectId)
            exactSpecDigest
            planDigest ->
        BoundPlanSnapshot
            (V.Production projectId)
            exactSpecDigest
            planDigest
            planId ->
        PlanDigestBinding
            (V.Production projectId)
            exactSpecDigest
            planDigest
            planId ->
        ProjectPlan
            (V.Production projectId)
            exactSpecDigest
            planId
            configId
            cfg ->
        CurrentFrame (V.Production projectId) planId frame ->
        ValidatedContext (V.Production projectId) planId frame ->
        IO ()
    runRecoveredProjectUp store root exactSpec authority lease verified bound binding plan current admitted = do
        lifecycle <-
            LifecycleContext.withValidatedLifecycleContext root store plan (validatedContextValue admitted) $ \context -> do
                cfg <- hostConfig
                self <- currentSelfRef (InVMSelfPath ("/usr/local/bin/" ++ progName))
                runBoundProjectUp root cfg self exactSpec authority lease verified bound binding plan current (validatedContextValue admitted) context
        either (die . LifecycleContext.lifecycleContextErrorMessage) pure lifecycle

    runBoundProjectUp ::
        forall rootId brokerGeneration exactSpecDigest planDigest planId configId failureFrame entryFrame.
        CanonicalProjectRoot (V.Production projectId) rootId ->
        HostConfig ->
        SelfRef ->
        FinalizedProjectSpec
            (V.Production projectId)
            exactSpecDigest
            cfg ->
        Authority.RootInvocationAuthority
            (V.Production projectId)
            brokerGeneration
            Authority.VerbUp ->
        BoundRunLease
            (V.Production projectId)
            exactSpecDigest
            planDigest
            brokerGeneration ->
        VerifiedPlanSnapshot
            (V.Production projectId)
            exactSpecDigest
            planDigest ->
        BoundPlanSnapshot
            (V.Production projectId)
            exactSpecDigest
            planDigest
            planId ->
        PlanDigestBinding
            (V.Production projectId)
            exactSpecDigest
            planDigest
            planId ->
        ProjectPlan
            (V.Production projectId)
            exactSpecDigest
            planId
            configId
            cfg ->
        CurrentFrame (V.Production projectId) planId failureFrame ->
        Context.BinaryContext ->
        LifecycleContext.ValidatedLifecycleContext
            (V.Production projectId)
            exactSpecDigest
            planId
            configId
            entryFrame ->
        IO ()
    runBoundProjectUp root cfg self exactSpec rootAuthority lease verified bound binding plan _current admittedContext lifecycleContext = do
        -- The shared @exactSpecDigest@ index already fixes which finalized
        -- specification may be threaded here.  This is that agreement's runtime
        -- witness, and it is the digest the root catalog manifest is keyed by,
        -- so a recovered index that reached this entry without its own
        -- digest-proven relabelling is refused before any lifecycle effect.
        unless
            ( projectCodecSpecDigest (finalizedProjectCodec exactSpec)
                == planSnapshotSpecDigest verified
            )
            (die "project up: the finalized specification is not the bound plan snapshot's")
        let runFailedLocal ::
                forall localPlanId localFrame.
                PreparedGate ->
                Teardown.LocalWork (V.Production projectId) localPlanId localFrame Authority.VerbUp ->
                IO Step.TeardownOutcome
            runFailedLocal gate local =
                case (Teardown.localWorkRun local, Teardown.localWorkPolicy local) of
                    (Just declared, _) -> guardedFailed (declared cfg (Teardown.localWorkAction local))
                    (Nothing, Step.CoreManagedReverse) ->
                        case Teardown.localWorkAction local of
                            Step.DeleteCluster
                                | preparedGatePlan gate /= stablePlanSnapshotDigest (renderSnapshot plan) ->
                                    pure (Step.TeardownFailed "cluster cleanup: the durable gate names another plan")
                                | preparedGateOperation gate /= Teardown.localWorkKey local ->
                                    pure (Step.TeardownFailed "cluster cleanup: the durable gate names another operation")
                                | otherwise ->
                                    guardedFailed $ do
                                        withCurrentDirectory
                                            (canonicalProjectRootPath root)
                                            (releaseRetainedClusterLifecycle cfg (planForRoot root admittedContext))
                                        pure Step.TeardownReleased
                            _ -> pure (Step.TeardownForeignRetained "released with the cluster that contains it")
                    (Nothing, _) -> pure (Step.TeardownForeignRetained "the node acquired nothing this frame must release")
            guardedFailed effect = do
                attempted <- try effect
                pure $ case attempted of
                    Right outcome -> outcome
                    Left exc -> Step.TeardownFailed (displayException (exc :: SomeException))
        ran <-
            runExactProjectUp
                cfg
                self
                (productionHandoffScope project)
                loadForwardSigningKey
                runFailedLocal
                exactSpec
                rootAuthority
                lease
                verified
                bound
                binding
                plan
                lifecycleContext
                project
        case ran of
            Right () -> pure ()
            Left err -> die err

    runProductionTeardown ::
        forall rootId configId verb.
        CanonicalProjectRoot (V.Production projectId) rootId ->
        ValidatedConfig
            (V.Production projectId)
            specDigest
            configId
            (cfg (V.Production projectId)) ->
        Context.BinaryContext ->
        HostConfig ->
        Authority.ProjectVerb verb ->
        IO ()
    runProductionTeardown root validated ctx cfg verb = do
        store <- openAuthorityStore root
        self <- currentSelfRef (InVMSelfPath ("/usr/local/bin/" ++ progName))
        ran <-
            withRootProjectReverseLifecycleEntry
                store
                cfg
                self
                project
                root
                finalizedSpec
                validated
                ctx
                verb
                ( \entry terminalize ->
                    runRootProjectReverseLifecycleEntry
                        cfg
                        self
                        (productionHandoffScope project)
                        loadForwardSigningKey
                        entry
                        (runSealedLocal store)
                        terminalize
                )
        either die pure ran
      where
        runSealedLocal ::
            forall planId frame localSpec localConfigId localCfg.
            ProtectedStore ->
            ProjectPlan (V.Production projectId) localSpec planId localConfigId localCfg ->
            PreparedGate ->
            Teardown.LocalWork (V.Production projectId) planId frame verb ->
            IO Step.TeardownOutcome
        runSealedLocal store plan gate local =
            case (Teardown.localWorkRun local, Teardown.localWorkPolicy local) of
                (Just declared, _) ->
                    guardedReverse (declared cfg (Teardown.localWorkAction local))
                (Nothing, Step.CoreManagedReverse) ->
                    case Teardown.localWorkAction local of
                        Step.DeleteCluster ->
                            case verb of
                                Authority.ProjectUp ->
                                    pure (Step.TeardownFailed "project up cannot execute reverse cluster work")
                                Authority.ProjectDown -> runCluster plan gate local
                                Authority.ProjectDestroy -> runCluster plan gate local
                        _ -> runCoreManagedChart store plan local
                (Nothing, _) ->
                    pure (Step.TeardownForeignRetained "the node acquired nothing this frame must release")

        runCluster ::
            forall planId frame localSpec localConfigId localCfg cleanupVerb.
            ProjectPlan (V.Production projectId) localSpec planId localConfigId localCfg ->
            PreparedGate ->
            Teardown.LocalWork (V.Production projectId) planId frame cleanupVerb ->
            IO Step.TeardownOutcome
        runCluster plan gate local = case rootClusterGateFailure plan gate local of
            Just failure -> pure (Step.TeardownFailed failure)
            Nothing -> guardedReverse $ do
                withCurrentDirectory
                    (canonicalProjectRootPath root)
                    (releaseRetainedClusterLifecycle cfg (planForRoot root ctx))
                pure Step.TeardownReleased

        runCoreManagedChart ::
            forall planId frame localSpec localConfigId localCfg.
            ProtectedStore ->
            ProjectPlan (V.Production projectId) localSpec planId localConfigId localCfg ->
            Teardown.LocalWork (V.Production projectId) planId frame verb ->
            IO Step.TeardownOutcome
        runCoreManagedChart protected plan local =
            case withChartWorkloadResource plan (Teardown.localWorkOperationKey local) $ \chart -> do
                let planDigest = stablePlanSnapshotDigest (renderSnapshot plan)
                    frame = ProjectPlan.chartWorkloadResourceFrame chart
                    resource = ProjectPlan.chartWorkloadResourceKey chart
                case resourceRecordKey planDigest frame resource of
                    Left failure -> pure (Step.TeardownFailed (show failure))
                    Right recordName ->
                        case mkRecordKey recordName of
                            Left failure -> pure (Step.TeardownFailed (T.unpack (protectedErrorMessage failure)))
                            Right recordKey -> do
                                opened <- withProtectedEntry protected $ \session -> readProtectedRecord session recordKey
                                case opened of
                                    Left failure -> pure (Step.TeardownFailed (T.unpack (protectedErrorMessage failure)))
                                    Right Nothing -> pure (Step.TeardownForeignRetained "the exact chart ownership record is absent")
                                    Right (Just record) ->
                                        case verifyProjectChartResourceRecordBundle plan chart (protectedRecordBytes record) of
                                            Left failure -> pure (Step.TeardownFailed (show failure))
                                            Right bundle -> do
                                                cleaned <- runVerifiedChartWorkloadCleanupCall cfg (planForRoot root ctx) chart bundle
                                                pure (either (Step.TeardownFailed . show) (const Step.TeardownReleased) cleaned) of
                Left _ -> pure (Step.TeardownForeignRetained "the core-managed node has no chart cleanup projection")
                Right cleanup -> cleanup

        guardedReverse effect = do
            attempted <- try effect
            pure $ case attempted of
                Right outcome -> outcome
                Left exc -> Step.TeardownFailed (displayException (exc :: SomeException))

    {- The project's own protected authority store, under the canonical root
    (§ X) rather than the caller's working directory.

    It is keyed by the **installed project name** as well as the root, because a
    single project root can legitimately host more than one installed binary —
    this repository hosts both @hostbootstrap@ and @hostbootstrap-demo@ — and
    each is a distinct installed project with its own broker generations and
    invocation records. The Mode root entry uses
    'Authority.withVerifiedRootInvocationKernel' to refuse a store whose recorded
    project is not this one, so a directory copied under another name is caught.
    -}
    openAuthorityStore ::
        forall rootScope rootId. CanonicalProjectRoot rootScope rootId -> IO ProtectedStore
    openAuthorityStore root = do
        opened <-
            openProtectedStore
                ( canonicalProjectRootPath root
                    </> ".hostbootstrap"
                    </> "authority"
                    </> T.unpack (Authority.installedProjectName project)
                )
        either (dieAuthority . T.unpack . protectedErrorMessage) pure opened

    dieAuthority :: String -> IO a
    dieAuthority reason = die ("project: " ++ reason)

-- | Run a declared local reverse or retain a node with no local release.
runFailedDeclared ::
    HostConfig ->
    Teardown.LocalWork scope planId frame Authority.VerbUp ->
    IO Step.TeardownOutcome
runFailedDeclared cfg local =
    case Teardown.localWorkRun local of
        Just declared -> do
            attempted <- try (declared cfg (Teardown.localWorkAction local))
            pure $ case attempted of
                Right outcome -> outcome
                Left exc -> Step.TeardownFailed (displayException (exc :: SomeException))
        Nothing -> pure (Step.TeardownForeignRetained "the node acquired nothing this frame must release")

{- | Run the exact current-frame @up@ transaction shared by Production and
Harness command dispatch.

The returned failure is still descriptive rather than authorizing. Callers
decide whether it is a Production command failure or a Harness report outcome;
neither can replace any of the indexed evidence consumed here.
-}
runExactProjectUp ::
    forall scope specDigest planDigest planId configId cfg frame brokerGeneration projectId.
    (ProjectCfg cfg) =>
    HostConfig ->
    SelfRef ->
    HandoffScope scope ->
    IO (Either String ProjectSigningKey) ->
    (forall localPlanId localFrame. PreparedGate -> Teardown.LocalWork scope localPlanId localFrame Authority.VerbUp -> IO Step.TeardownOutcome) ->
    FinalizedProjectSpec scope specDigest cfg ->
    Authority.RootInvocationAuthority scope brokerGeneration Authority.VerbUp ->
    BoundRunLease scope specDigest planDigest brokerGeneration ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    BoundPlanSnapshot scope specDigest planDigest planId ->
    PlanDigestBinding scope specDigest planDigest planId ->
    ProjectPlan scope specDigest planId configId cfg ->
    LifecycleContext.ValidatedLifecycleContext scope specDigest planId configId frame ->
    Authority.InstalledProjectIdentity projectId ->
    IO (Either String ())
runExactProjectUp cfg self handoffScope loadSigningKey runFailedLocal exactSpec rootAuthority lease verified bound binding plan lifecycleContext project =
    withRootProjectUpLifecycleEntry
        exactSpec
        rootAuthority
        Authority.ProjectUp
        verified
        bound
        binding
        lease
        plan
        lifecycleContext
        project
        (runRootProjectUpLifecycleEntry cfg self handoffScope loadSigningKey loadActivationSigningKey runFailedLocal)

rootClusterGateFailure :: ProjectPlan scope specDigest planId configId cfg -> PreparedGate -> Teardown.LocalWork scope planId frame verb -> Maybe String
rootClusterGateFailure plan gate local
    | preparedGatePlan gate /= stablePlanSnapshotDigest (renderSnapshot plan) = Just "cluster cleanup: the durable gate names another plan"
    | preparedGateOperation gate /= Teardown.localWorkKey local = Just "cluster cleanup: the durable gate names another operation"
    | otherwise = Nothing

{- | Drive one already-rotated Harness destroy generation through the same
authenticated recursive reverse coordinator used by Production.

The caller retains the exact plan and snapshot binding.  This helper supplies
only root-local cleanup; every child frame is admitted and settled by the
sealed reverse-child protocol before the root can produce 'DestroySettled'.
-}
runExactHarnessDestroyProjection ::
    forall scope specDigest planDigest planId configId cfg frame brokerGeneration rootId projectId.
    (ProjectCfg cfg) =>
    HostConfig ->
    ClusterProfile ->
    SelfRef ->
    HandoffScope scope ->
    ProtectedStore ->
    FinalizedProjectSpec scope specDigest cfg ->
    Authority.RootInvocationAuthority scope brokerGeneration Authority.VerbDestroy ->
    BoundRunLease scope specDigest planDigest brokerGeneration ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    BoundPlanSnapshot scope specDigest planDigest planId ->
    PlanDigestBinding scope specDigest planDigest planId ->
    ProjectPlan scope specDigest planId configId cfg ->
    CanonicalProjectRoot scope rootId ->
    Context.BinaryContext ->
    LifecycleContext.ValidatedLifecycleContext scope specDigest planId configId frame ->
    Authority.InstalledProjectIdentity projectId ->
    IO (Either String (Teardown.DestroySettled scope planId))
runExactHarnessDestroyProjection cfg profile self handoffScope store exactSpec rootAuthority lease verified bound binding plan root ctx lifecycleContext project = do
    settledRef <- newIORef Nothing
    ran <-
        withBoundProjectDestroyLifecycleEntry
            exactSpec
            rootAuthority
            verified
            bound
            binding
            lease
            plan
            lifecycleContext
            project
            ( \entry current ->
                runRootProjectReverseLifecycleEntry
                    cfg
                    self
                    handoffScope
                    loadForwardSigningKey
                    entry
                    runLocal
                    ( \subtree ->
                        case Teardown.verifyDestroySettled plan current subtree of
                            Left failure -> pure (Left (show failure))
                            Right settled -> writeIORef settledRef (Just settled) >> pure (Right ())
                    )
            )
    case ran of
        Left failure -> pure (Left failure)
        Right () -> do
            settled <- readIORef settledRef
            pure (maybe (Left "Harness reverse completed without a destroy-settled proof") Right settled)
  where
    runLocal ::
        forall localSpec localConfigId localCfg.
        ProjectPlan scope localSpec planId localConfigId localCfg ->
        PreparedGate ->
        Teardown.LocalWork scope planId frame Authority.VerbDestroy ->
        IO Step.TeardownOutcome
    runLocal exactPlan gate local =
        case (Teardown.localWorkRun local, Teardown.localWorkPolicy local) of
            (Just declared, _) -> guardedReverse (declared cfg (Teardown.localWorkAction local))
            (Nothing, Step.CoreManagedReverse) ->
                case Teardown.localWorkAction local of
                    Step.DeleteCluster
                        | Just failure <- rootClusterGateFailure exactPlan gate local ->
                            pure (Step.TeardownFailed failure)
                        | currentFrameOwnsCluster ctx exactPlan ->
                            guardedReverse $ do
                                withCurrentDirectory
                                    (canonicalProjectRootPath root)
                                    (releaseRetainedClusterLifecycle cfg (planForRootWithProfile profile root ctx))
                                pure Step.TeardownReleased
                        | otherwise ->
                            pure
                                ( Step.TeardownForeignRetained
                                    ( "cluster is owned by a different chain frame; skipping kind cleanup in "
                                        ++ T.unpack (Context.currentFrame ctx)
                                    )
                                )
                    _ -> runCoreManagedChart exactPlan local
            (Nothing, _) ->
                pure (Step.TeardownForeignRetained "the node acquired nothing this frame must release")

    runCoreManagedChart ::
        forall localSpec localConfigId localCfg.
        ProjectPlan scope localSpec planId localConfigId localCfg ->
        Teardown.LocalWork scope planId frame Authority.VerbDestroy ->
        IO Step.TeardownOutcome
    runCoreManagedChart exactPlan local =
        case withChartWorkloadResource exactPlan (Teardown.localWorkOperationKey local) $ \chart -> do
            let digest = stablePlanSnapshotDigest (renderSnapshot exactPlan)
                chartFrame = ProjectPlan.chartWorkloadResourceFrame chart
                resource = ProjectPlan.chartWorkloadResourceKey chart
            case resourceRecordKey digest chartFrame resource of
                Left failure -> pure (Step.TeardownFailed (show failure))
                Right recordName ->
                    case mkRecordKey recordName of
                        Left failure -> pure (Step.TeardownFailed (T.unpack (protectedErrorMessage failure)))
                        Right recordKey -> do
                            opened <- withProtectedEntry store $ \session -> readProtectedRecord session recordKey
                            case opened of
                                Left failure -> pure (Step.TeardownFailed (T.unpack (protectedErrorMessage failure)))
                                Right Nothing -> pure (Step.TeardownForeignRetained "the exact chart ownership record is absent")
                                Right (Just record) ->
                                    case verifyProjectChartResourceRecordBundle exactPlan chart (protectedRecordBytes record) of
                                        Left failure -> pure (Step.TeardownFailed (show failure))
                                        Right bundle -> do
                                            cleaned <- runVerifiedChartWorkloadCleanupCall cfg (planForRootWithProfile profile root ctx) chart bundle
                                            pure (either (Step.TeardownFailed . show) (const Step.TeardownReleased) cleaned) of
            Left _ -> pure (Step.TeardownForeignRetained "the core-managed node has no chart cleanup projection")
            Right cleanup -> cleanup

    guardedReverse effect = do
        attempted <- try effect
        pure $ case attempted of
            Right outcome -> outcome
            Left exc -> Step.TeardownFailed (displayException (exc :: SomeException))

releaseRetainedClusterLifecycle :: HostConfig -> ClusterPlan -> IO ()
releaseRetainedClusterLifecycle cfg plan = do
    exposure <- releaseRecordedClusterExposure cfg plan
    either (throwIO . LifecycleFailure . show) pure exposure
    released <- releaseRetainedCluster cfg (retainedClusterProjection plan)
    either (throwIO . LifecycleFailure . show) pure released

verifyExactHarnessDestroyClosure ::
    ProtectedStore ->
    BoundRunLease
        (V.Harness projectId runId)
        specDigest
        planDigest
        brokerGeneration ->
    ProjectPlan
        (V.Harness projectId runId)
        specDigest
        planId
        configId
        cfg ->
    Teardown.DestroySettled (V.Harness projectId runId) planId ->
    IO (Either String (ProjectClosureEvidence (V.Harness projectId runId)))
verifyExactHarnessDestroyClosure store boundLease exactPlan settled = do
    entered <-
        withProtectedEntry store $ \protected -> do
            sessions <-
                verifyAllSessionsClosed
                    protected
                    (stablePlanSnapshotDigest (renderSnapshot exactPlan))
            pure . Right $ case sessions of
                Left failure -> Left (sessionErrorMessage failure)
                Right closed ->
                    case destroySettledClosure boundLease closed settled of
                        Left failure -> Left (T.unpack (modeErrorMessage failure))
                        Right closure -> Right closure
    pure $ case entered of
        Left failure -> Left (T.unpack (protectedErrorMessage failure))
        Right result -> result

authorizeAndMarkExactHarnessClose ::
    ProtectedStore ->
    Authority.InstalledProjectIdentity projectId ->
    OwnedHarnessCloseControl projectId runId sourceBrokerGeneration ->
    HarnessCloseRoot projectId runId targetBrokerGeneration ->
    ProjectModeLease projectId (HarnessMode runId) targetBrokerGeneration ->
    BoundRunLease
        (V.Harness projectId runId)
        specDigest
        planDigest
        targetBrokerGeneration ->
    ProjectPlan
        (V.Harness projectId runId)
        specDigest
        planId
        configId
        cfg ->
    Teardown.DestroySettled (V.Harness projectId runId) planId ->
    IO (Either String (ProjectClosureEvidence (V.Harness projectId runId)))
authorizeAndMarkExactHarnessClose store project closeControl closeRoot modeLease boundLease exactPlan settled = do
    entered <-
        withProtectedEntry store $ \protected -> do
            sessions <-
                verifyAllSessionsClosed
                    protected
                    (stablePlanSnapshotDigest (renderSnapshot exactPlan))
            case sessions of
                Left failure ->
                    pure (Right (Left (sessionErrorMessage failure)))
                Right closed ->
                    case destroySettledClosure boundLease closed settled of
                        Left failure ->
                            pure (Right (Left (T.unpack (modeErrorMessage failure))))
                        Right closure -> do
                            authorized <-
                                authorizeHarnessClose
                                    protected
                                    project
                                    closeRoot
                                    modeLease
                                    boundLease
                                    closed
                                    closure
                            pure . Right $ case authorized of
                                Left failure -> Left (T.unpack (modeErrorMessage failure))
                                Right authorization -> Right (closure, authorization)
    case entered of
        Left failure -> pure (Left (T.unpack (protectedErrorMessage failure)))
        Right (Left failure) -> pure (Left failure)
        Right (Right (closure, authorization)) -> do
            pending <- markOwnedHarnessClosePending closeControl authorization
            pure (closure <$ pending)

{- | Rotate one live Harness generation to destroy-only authority, rebuild the
same immutable plan under that fresh broker epoch, and run its authenticated
reverse projection.
-}
withExactHarnessDestroyGeneration ::
    forall projectId runId controlBrokerGeneration sourceBrokerGeneration specDigest planDigest configId cfg rootId result.
    (ProjectCfg cfg) =>
    HostConfig ->
    SelfRef ->
    Authority.InstalledProjectIdentity projectId ->
    HandoffScope (V.Harness projectId runId) ->
    ProtectedStore ->
    OwnedHarnessCloseControl projectId runId controlBrokerGeneration ->
    FinalizedProjectSpec (V.Harness projectId runId) specDigest cfg ->
    CanonicalProjectRoot (V.Harness projectId runId) rootId ->
    ValidatedConfig
        (V.Harness projectId runId)
        specDigest
        configId
        (cfg (V.Harness projectId runId)) ->
    Context.BinaryContext ->
    Authority.RootInvocationAuthority
        (V.Harness projectId runId)
        sourceBrokerGeneration
        Authority.VerbUp ->
    HarnessCloseRoot projectId runId sourceBrokerGeneration ->
    ProjectModeLease projectId (HarnessMode runId) sourceBrokerGeneration ->
    BoundRunLease
        (V.Harness projectId runId)
        specDigest
        planDigest
        sourceBrokerGeneration ->
    VerifiedPlanSnapshot (V.Harness projectId runId) specDigest planDigest ->
    ( forall targetBrokerGeneration targetPlanId.
      HarnessCloseRoot projectId runId targetBrokerGeneration ->
      ProjectModeLease projectId (HarnessMode runId) targetBrokerGeneration ->
      BoundRunLease
        (V.Harness projectId runId)
        specDigest
        planDigest
        targetBrokerGeneration ->
      ProjectPlan
        (V.Harness projectId runId)
        specDigest
        targetPlanId
        configId
        cfg ->
      Teardown.DestroySettled (V.Harness projectId runId) targetPlanId ->
      IO result
    ) ->
    IO (Either String result)
withExactHarnessDestroyGeneration cfg self project handoffScope store closeControl exactSpec root validated ctx sourceAuthority sourceCloseRoot sourceMode sourceLease verified use =
    case projectPlanDrafts exactSpec root validated of
        Left failure -> pure (Left ("project plan: " ++ show failure))
        Right drafts -> do
            transitioned <-
                withFreshHarnessDestroyInvocation
                    store
                    project
                    sourceAuthority
                    sourceCloseRoot
                    sourceMode
                    sourceLease
                    ( \destroyRoot destroyMode destroyLease destroyProfile destroyCloseRoot -> do
                        -- The rotation superseded the generation the close
                        -- control holds, so a reverse that stops short of
                        -- settlement must still close under this one.
                        rearmed <- rearmOwnedHarnessBoundClose closeControl destroyCloseRoot destroyMode destroyLease
                        either (throwIO . LifecycleFailure) pure rearmed
                        case withProjectPlan destroyProfile root validated drafts $ \destroyPlan ->
                            case withCurrentFrame destroyPlan ctx $ \_current _frame admittedContext -> do
                                lifecycle <-
                                    LifecycleContext.withValidatedLifecycleContext
                                        root
                                        store
                                        destroyPlan
                                        (validatedContextValue admittedContext)
                                        ( \destroyLifecycleContext -> do
                                            rebound <-
                                                withRestartedBoundPlanSnapshot
                                                    destroyRoot
                                                    destroyLease
                                                    verified
                                                    destroyPlan
                                                    ( \destroyBound destroyBinding -> do
                                                        settled <-
                                                            case profileFromPlanName (ProjectPlan.projectPlanProfileName destroyPlan) of
                                                                Left failure -> pure (Left (show failure))
                                                                Right clusterProfile ->
                                                                    runExactHarnessDestroyProjection
                                                                        cfg
                                                                        clusterProfile
                                                                        self
                                                                        handoffScope
                                                                        store
                                                                        exactSpec
                                                                        destroyRoot
                                                                        destroyLease
                                                                        verified
                                                                        destroyBound
                                                                        destroyBinding
                                                                        destroyPlan
                                                                        root
                                                                        ctx
                                                                        destroyLifecycleContext
                                                                        project
                                                        case settled of
                                                            Left failure -> pure (Left failure)
                                                            Right proof -> Right <$> use destroyCloseRoot destroyMode destroyLease destroyPlan proof
                                                    )
                                            pure $ case rebound of
                                                Left failure -> Left ("project snapshot: " ++ show failure)
                                                Right result -> result
                                        )
                                pure $ case lifecycle of
                                    Left failure -> Left (LifecycleContext.lifecycleContextErrorMessage failure)
                                    Right result -> result of
                                Left failure -> pure (Left ("project frame: " ++ show failure))
                                Right frameAction -> frameAction of
                            Left failure -> pure (Left ("project plan: " ++ show failure))
                            Right planAction -> planAction
                    )
            pure $ case transitioned of
                Left failure -> Left (T.unpack (modeErrorMessage failure))
                Right result -> result

loadActivationSigningKey :: IO (Either String ActivationSigningKey)
loadActivationSigningKey = do
    executable <- getExecutablePath
    bytes <- try (ByteString.readFile (executable <> ".activation.key"))
    pure $ case bytes of
        Left exception -> Left (displayException (exception :: SomeException))
        Right keyBytes -> either (Left . activationErrorMessage) Right (activationSigningKeyFromBytes keyBytes)

loadForwardSigningKey :: IO (Either String ProjectSigningKey)
loadForwardSigningKey = do
    executable <- getExecutablePath
    fmap
        (either (Left . handoffErrorMessage) Right)
        (installedProjectSigningKey (executable <> ".handoff.key"))

-- | Whether the current binary frame owns the chain's cluster lifecycle step.
currentFrameOwnsCluster ::
    Context.BinaryContext ->
    ProjectPlan scope specDigest planId configId cfg ->
    Bool
currentFrameOwnsCluster ctx plan =
    any ownsKind (forward plan)
  where
    current = Context.currentFrame ctx
    ownsKind step =
        plannedStepFrameId step == current
            && plannedStepIdentity step == CoreStepIdentity DeployKindId

{- | The @service@ lifecycle command (§ AA): the third DSL-driven core command,
for a project's long-running roles (the @HostDaemon@ run model). @init@ writes a service-configured
@<project>.dhall@; @schema@ prints the registered variants and the service config
schema (the in-scope artifact union, § Q); @run@ runs the service variant the
signed activation names. There is __no @service down@__: a service's lifetime is
owned by its Kubernetes controller and torn down by @project destroy@ (§ Y).

@service run@ reads no project config and has no context-class or leaf-kind gate.
It takes four absolute platform-installed coordinates —
@HOSTBOOTSTRAP_SERVICE_ACTIVATION@ (the immutable revision directory),
@HOSTBOOTSTRAP_ACTIVATION_KEY@, @HOSTBOOTSTRAP_AUTHORITY_STORE@, and
@HOSTBOOTSTRAP_SERVICE_DURABLE_ROOT@ (under which the engine mints the selected
service's durable root) — plus exactly
one measured instance identity. The gate is the activation signature plus the
measured binary, role wire, private bundle, and instance identity; a missing or
relative coordinate, an activation naming a service the finalized registry does
not hold, and a registry whose finalized spec differs from the signed one each
refuse before the role starts. There is no variant CLI argument.
-}
serviceCommandGroup ::
    forall cfg configScope specDigest.
    ProjectCodec configScope specDigest cfg ->
    String ->
    FinalizedServiceRegistry configScope specDigest (cfg configScope) ->
    (InitArgs -> IO (cfg configScope)) ->
    Mod CommandFields (IO ())
serviceCommandGroup codec progName registry initBuilder =
    command
        "service"
        ( info
            (hsubparser (sInit <> sSchema <> sRun))
            (progDesc "Service lifecycle: init the service config, print the schema, run a long-running role")
        )
  where
    sInit = command "init" (initParserInfo codec progName "service init" Context.ClusterService False initBuilder)
    sSchema =
        command
            "schema"
            ( info
                (pure runSchema)
                (progDesc "Print the registered service variants and the service config schema")
            )
    sRun =
        command
            "run"
            ( info
                (pure runServiceRun)
                (progDesc "Run the service variant the signed activation names (needs the platform activation coordinates)")
            )
    runSchema = do
        putStrLn "service variants:"
        case finalizedServiceVariantNames registry of
            [] -> putStrLn "  (none registered)"
            names -> mapM_ (\n -> putStrLn ("  " ++ n)) names
        putStrLn ""
        putStrLn "-- full project schema (not a service-role wire)"
        putStrLn (T.unpack (projectCodecSchemaText codec))
        putStrLn ""
        putStrLn (T.unpack (serviceRoleSchemaFamilies registry))
    runServiceRun = do
        revisionPath <- requiredAbsoluteRuntimePath "HOSTBOOTSTRAP_SERVICE_ACTIVATION"
        keyPath <- requiredAbsoluteRuntimePath "HOSTBOOTSTRAP_ACTIVATION_KEY"
        authorityPath <- requiredAbsoluteRuntimePath "HOSTBOOTSTRAP_AUTHORITY_STORE"
        durableCoordinate <- requiredAbsoluteRuntimePath "HOSTBOOTSTRAP_SERVICE_DURABLE_ROOT"
        revision <- either (die . serviceRuntimePrefix . serviceActivationErrorMessage) pure (serviceActivationRevision revisionPath)
        keyBytes <- ByteString.readFile keyPath
        verification <-
            either
                (die . serviceRuntimePrefix . show)
                pure
                (activationVerificationKeyFromBytes keyBytes)
        opened <- openProtectedStore authorityPath
        store <- either (die . serviceRuntimePrefix . T.unpack . protectedErrorMessage) pure opened
        executable <- getExecutablePath
        binaryDigest <- hashFile executable
        instanceIdentity <- measuredServiceInstance
        outcome <-
            runInstalledServiceProgram
                store
                verification
                revision
                binaryDigest
                instanceIdentity
                durableCoordinate
                (runIdentity (Dhall.rootDirectory (const (Identity revisionPath)) Dhall.defaultInputSettings))
                registry
        report <- either (die . serviceRuntimePrefix . serviceRuntimeErrorMessage) pure outcome
        putStrLn (renderRoleExitReport report)
        unless (roleExitReportOk report) (die "service run: the verified role lifecycle did not exit cleanly")

    serviceRuntimePrefix detail = "service run: " ++ detail

    requiredAbsoluteRuntimePath name = do
        coordinate <- lookupEnv name
        case coordinate of
            Just path | isAbsolute path -> pure path
            Just _ -> die ("service run: " ++ name ++ " must be an absolute path")
            Nothing -> die ("service run: missing platform runtime coordinate " ++ name)

    hashFile path = do
        bytes <- ByteString.readFile path
        pure (T.pack (show (Hash.hash bytes :: Hash.Digest Hash.SHA256)))

    measuredServiceInstance = do
        podUid <- lookupEnv "HOSTBOOTSTRAP_POD_UID"
        restartCount <- lookupEnv "HOSTBOOTSTRAP_CONTAINER_RESTART_COUNT"
        hostNonce <- lookupEnv "HOSTBOOTSTRAP_SERVICE_INVOCATION_NONCE"
        case (podUid, restartCount, hostNonce) of
            (Just uid, Just rawCount, Nothing)
                | Just count <- readMaybe rawCount ->
                    either
                        (die . serviceRuntimePrefix . activationErrorMessage)
                        pure
                        (kubernetesInstance (T.pack uid) count)
            (Nothing, Nothing, Just nonce) ->
                either
                    (die . serviceRuntimePrefix . activationErrorMessage)
                    pure
                    (hostServiceInstance (T.pack nonce))
            _ ->
                die
                    "service run: supply exactly Kubernetes pod UID plus restart count, or one host-service invocation nonce"

{- | The substrate detection a Harness variant runs: the same detection as 'hostConfig', but a
failure is the variant's own 'LifecycleFailure' so the report row carries the cause rather than a
bare @ExitFailure 1@.
-}
variantHostConfig :: IO HostConfig
variantHostConfig = do
    detected <- detect
    case detected of
        Left err -> throwIO (LifecycleFailure err)
        Right sub -> buildHostConfig sub

hostConfig :: IO HostConfig
hostConfig = do
    detected <- detect
    case detected of
        Left err -> die err
        Right sub -> buildHostConfig sub

-- | A @FILE@ argument defaulting to @<project>.dhall@.
fileArg :: String -> Parser FilePath
fileArg progName =
    strArgument
        ( metavar "FILE"
            <> value (progName ++ ".dhall")
            <> showDefault
            <> help "path to the project-local <project>.dhall"
        )

-- | The production cluster plan, rooted only from canonical admission authority.
planForRoot :: CanonicalProjectRoot scope rootId -> Context.BinaryContext -> ClusterPlan
planForRoot = planForRootWithProfile Production

-- | Resolve a cluster plan from the lifecycle profile already admitted for this invocation.
planForRootWithProfile :: ClusterProfile -> CanonicalProjectRoot scope rootId -> Context.BinaryContext -> ClusterPlan
planForRootWithProfile profile root ctx =
    resolvePlan (T.unpack (Context.project ctx)) (canonicalProjectRootPath root) profile
