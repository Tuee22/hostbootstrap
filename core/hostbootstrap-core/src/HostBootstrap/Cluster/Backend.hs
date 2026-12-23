{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}
{-# LANGUAGE ScopedTypeVariables #-}

{- | The IO backend that produces cluster observations while holding the four
ownership clauses, plus the loopback-bound exposure operation the cluster's
published ports must consume.

This is the cluster peer of "HostBootstrap.Substrate.Provider.Backend": the
classification and receipt gating live in "HostBootstrap.Cluster.Reconcile", and
this module supplies only the effects that feed it.

__Nothing here is written in another language, and nothing here runs a string.__
Every effect is a described command interpreted by the one interpreter (§ KK),
every decision above it is a total function over the bytes a tool wrote, and the
four clauses are held by "HostBootstrap.Cluster.Ownership" over the one seam
(§ EE, § LL). What is left for this module is the __join__: turning a prepared
plan-owned package into the object that driver is about, and turning the driver's
answer into the observation the reconciler classifies.

Clause realization (see @documents/architecture/ownership_invariant.md@):

* clause 1 — the protected store's exclusive entry, taken for exactly one
  transaction and released by the kernel if the holder dies;
* clause 2 — that store's compare-and-swap, published over an explicit absence
  before the creating command;
* clause 3 — the node container's immutable identity, one per record: the
  cluster's own record binds the control-plane container and every other node
  carries its own record beside it, so a later cordon addresses a node by the
  identity this run bound rather than by the name a replacement inherits;
* clause 4 — every node re-observed as that identity before the destructive
  command, and a record forgotten only over a reported absence.

__A backend is a value the declaration decides.__ Nothing is probed here: the
writable state directory and clause-holding protected store are established when
a transaction enters it, and tools are resolved once through typed @HostConfig@
(§ K). What is admitted is only that the selected Kind/nvkind creation driver and
Docker, Kubectl, and Helm are in that configuration, so a backend that cannot
reach one of them mints no
capability rather than failing at the first effect.
-}
module HostBootstrap.Cluster.Backend (
    -- * The clause-holding backend
    StrongClusterBackend,
    discoverStrongClusterBackend,
    runClusterReconcileCall,
    releaseRetainedCluster,
    releaseRetainedClusterFenced,
    retainedClusterPlan,
    runRecoveredKindDelete,
    releaseHostedRegistryDeployment,
    withPreparedReadyRegistryDeployment,
    runClusterCordonCall,
    ClusterStatusObservation (..),
    runClusterStatusCall,
    runRetainedClusterStatusCall,
    classifyClusterStatus,
    runClusterReadinessCall,
    registerClusterRuntimeDependencyPackage,
    withFreshClusterRuntimeDependency,
    PreparedChartWorkload,
    describeChartWorkloadEffect,
    withPreparedActivatedChartWorkload,
    runChartWorkloadCall,
    runChartWorkloadCleanupCall,
    runVerifiedChartWorkloadCleanupCall,

    -- * Runtime-owned loopback exposure
    ExposureIntent,
    mkExposureIntent,
    exposureIntentService,
    exposureIntentTargetHost,
    exposureIntentTargetPort,
    PreparedClusterExposure,
    withPreparedClusterExposure,
    ResolvedExposure,
    ResolvedExposureSet,
    withResolvedExposures,
    withResolvedExposure,
    resolvedExposureScope,
    resolvedExposureService,
    resolvedExposureListenAddress,
    resolvedExposureHostPort,
    resolvedExposureTargetHost,
    resolvedExposureTargetPort,
    resolvedExposureRelayIdentity,
    resolvedExposureClusterGeneration,
    resolvedExposureOwnershipOperation,
    RelayIdentity (..),
    ClusterGeneration (..),
    OwnershipOperation (..),
    RuntimeIdentity (..),
    resolvedExposureRuntimeIdentity,
    runClusterExposureCall,
    releaseClusterExposureCall,
    RecordedClusterExposure,
    recordedClusterExposureHostPort,
    observeRecordedClusterExposure,
    releaseRecordedClusterExposure,
    releaseRecordedClusterExposureFenced,
)
where

import Crypto.Hash (Digest, SHA256, hash)
import Crypto.Random (getRandomBytes)
import Data.Aeson (Value (Array, Null, Object, String), eitherDecodeStrict')
import qualified Data.Aeson.Key as AesonKey
import qualified Data.Aeson.KeyMap as AesonKeyMap
import Data.ByteArray.Encoding (Base (Base16), convertToBase)
import qualified Data.ByteString as ByteString
import Data.Char (isDigit, isSpace)
import Data.Foldable (toList)
import Data.IORef (IORef, atomicModifyIORef', newIORef)
import Data.List (intercalate, isInfixOf, sort)
import Data.Maybe (isJust, isNothing)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64)
import HostBootstrap.Cluster.Backend.Internal (
    StrongClusterBackend,
    mkStrongClusterBackend,
    strongClusterConfigBytes,
    strongClusterConfigDigest,
    strongClusterDriver,
    strongClusterHostConfig,
    strongClusterKubeconfigPath,
    strongClusterOwnershipIdentity,
    strongClusterReadinessVersion,
 )
import HostBootstrap.Cluster.Command (clusterDriverTools, listClustersCommand)
import HostBootstrap.Cluster.Cordon (ResourceBudget)
import HostBootstrap.Cluster.Exposure.Internal (exposureRelayMarker)
import HostBootstrap.Cluster.Lifecycle (
    ClusterDriver (KindDriver, NvkindDriver),
    ClusterPlan (clusterDriver, clusterName, dataPath),
    ClusterProfile,
    ExposureIntent,
    PlanOwnedClusterConfig,
    RetainedClusterProjection,
    clusterKubeconfigPath,
    clusterRuntimeStateDirectory,
    exposureIntentService,
    exposureIntentTargetHost,
    exposureIntentTargetPort,
    mkPlanExposureIntent,
    planOwnedClusterConfigBase,
    planOwnedClusterConfigBytes,
    planOwnedClusterConfigDigest,
    planOwnedClusterConfigDriver,
    planOwnedClusterOwnershipIdentity,
    planOwnedClusterStateDirectory,
    profileFromPlanName,
    resolveAcceleratorPlan,
    retainedClusterKubeconfigPath,
    retainedClusterName,
    retainedClusterNodeNames,
    retainedClusterProjection,
    retainedClusterStateDirectory,
    validExposureService,
 )
import HostBootstrap.Cluster.Observation.Internal (
    ClusterBackendBinding (..),
    ClusterCordonCallResult (..),
    ClusterCordonObservation (..),
    ClusterReadinessCallResult (..),
    ClusterReadinessObservation (..),
    ClusterReconcileCallResult (..),
    ClusterReconcileObservation (..),
    VerifiedClusterProbeResponse,
    managedClusterBackendIdentity,
    verifyClusterProbeResponse,
    withRecoveredClusterReadiness,
 )
import qualified HostBootstrap.Cluster.Ownership as Owned
import HostBootstrap.Cluster.Reconcile (
    AppliedClusterCordon,
    ClusterReadiness,
    ClusterReadinessResultView (..),
    PreparedClusterCordon,
    PreparedClusterReconcile,
    appliedClusterCordonFrameContext,
    appliedClusterCordonHandle,
    appliedClusterCordonName,
    appliedClusterCordonNodeNames,
    appliedClusterCordonOwnershipIdentity,
    appliedClusterCordonStateDirectory,
    clusterReadinessProbe,
    clusterReadinessResultView,
    managedClusterGeneration,
    managedClusterKey,
    preparedClusterConfigBytes,
    preparedClusterConfigDigest,
    preparedClusterConfigPath,
    preparedClusterCordonBudget,
    preparedClusterCordonName,
    preparedClusterCordonNodeNames,
    preparedClusterCordonOwnershipIdentity,
    preparedClusterCordonStateDirectory,
    preparedClusterDriver,
    preparedClusterName,
    preparedClusterNodeNames,
    preparedClusterOwnershipIdentity,
    preparedClusterStateDirectory,
    reprobeClusterReadiness,
    withClusterReadinessResourceHandle,
 )
import HostBootstrap.Cluster.Report (
    ClusterPresence (ClusterAbsent, ClusterPresent),
    classifyClusterListing,
    clusterReportFaultMessage,
    containerReference,
    safeClusterName,
 )
import HostBootstrap.Cluster.Resume (ClusterStandingConflict (ClusterUnderNoRecord, NodeReplaced))
import HostBootstrap.Cluster.Workload (
    ClusterKey (..),
    PreparedChartWorkload,
    describeChartWorkloadEffect,
    partsActivationRevision,
    partsArtifact,
    partsCallDigest,
    partsClusterKey,
    partsEffects,
    partsExecution,
    partsImage,
    partsNamespace,
    partsObserved,
    partsRelease,
    partsValues,
    settlePreparedChartWorkload,
    settlePreparedChartWorkloadUnchanged,
    withPreparedActivatedChartWorkload,
    withPreparedChartWorkloadParts,
    withSettledChartWorkloadCleanup,
 )
import HostBootstrap.Config.Class (ProjectCfg)
import qualified HostBootstrap.Context as Context
import HostBootstrap.Effect.Run (CapturedRun (..))
import HostBootstrap.Effect.Vocabulary (HostCommand, hostCommand, withCommandStdin)
import HostBootstrap.HostConfig (HostConfig (hcSubstrate), resolveMaybe)
import HostBootstrap.HostTool (HostTool (Docker, Helm, Kubectl), toolCommandName)
import HostBootstrap.Lifecycle.Dependency.Internal (
    ChartArtifactDigest (..),
    ChartNamespace (..),
    ChartRelease (..),
    ChartRequest (..),
    ImageIdentity (..),
    RuntimeDependencyPackage,
    mkClusterRuntimeDependencyPackage,
    renderRuntimeDependencyChartResponse,
    renderRuntimeDependencyExposureResponse,
    renderRuntimeDependencyProbeResponse,
    runtimeDependencyChartRequest,
    runtimeDependencyExposureRequest,
    runtimeDependencyPackageGeneration,
    runtimeDependencyPackageKey,
    runtimeDependencyProbeRequest,
    verifyRuntimeDependencyChartResponse,
    verifyRuntimeDependencyExposureResponse,
    withClusterRuntimeDependencySuccessor,
    withRuntimeDependencyChartRequest,
    withRuntimeDependencyExposureRequest,
    withRuntimeDependencyProbeRequest,
 )
import HostBootstrap.Lifecycle.Execution.Internal (
    StepExecution,
    invokeStepRuntimeDependencyService,
    mintPlanBinding,
    registerStepRuntimeDependencyPackage,
    replaceStepRuntimeDependencyService,
    stepExecutionFrame,
    stepExecutionPlanDigest,
    stepExecutionRuntime,
    stepRuntimeDependencyPackages,
 )
import HostBootstrap.Lifecycle.Plan (CanonicalPlanSnapshot, canonicalPlanRecoveryClusterObjectKernel, canonicalPlanSnapshotDigest, canonicalPlanSnapshotRoot)
import HostBootstrap.Lifecycle.Prepared (
    PreparedGate,
    preparedGateCommitment,
    preparedGateFence,
    preparedGateOperation,
    preparedGatePlan,
    preparedGateSession,
 )
import HostBootstrap.Lifecycle.Prepared.Internal (preparedGateSupersessionGeneration)
import HostBootstrap.Lifecycle.ResourceRecord (renderRecoveredResourceReleaseKernel)
import HostBootstrap.Network.Port (Port, mkPort, portNumber)
import HostBootstrap.Network.Scope (ScopeName (..))
import HostBootstrap.Ownership.Object (ObjectIdentity, Origin (OriginAbsent, OriginPresent))
import HostBootstrap.ProjectPlan (ChartWorkloadResource)
import qualified HostBootstrap.ProjectPlan as ProjectPlan
import HostBootstrap.Protected (
    Expectation (ExpectAbsent, ExpectVersion),
    ProtectedError,
    ProtectedRecord (protectedRecordBytes, protectedRecordVersion),
    ProtectedSession,
    RecordKey,
    RecordVersion,
    compareAndDeleteProtectedRecord,
    compareAndSwapProtectedRecord,
    mkRecordKey,
    openProtectedStore,
    protectedErrorMessage,
    readProtectedRecord,
    withProtectedEntry,
 )
import HostBootstrap.Reconcile (
    BackendReconcileObservation (..),
    ClusterResource,
    ConflictDetail (..),
    FailureDetail (..),
    Managed,
    Observed,
    PlannedResource,
    PreparedOperation,
    PreparedPreconditions,
    PriorCommitProof,
    Provisioned,
    ReconcileError (..),
    ReconcileResult,
    RecoveryDisposition (DoNotRetry, ReprobeBeforeRetry),
    RegistryResource,
    ResourceHandle,
    Unclassified,
    UnsupportedDetail (..),
    VerifiedResourceRecordBundle,
    resourceHandleGeneration,
    withCarriedManagedResourceOfKind,
    withPreparedRegistryDeployment,
    withVerifiedResourceRecordBundle,
 )
import HostBootstrap.Step (ClusterObjectProbeDescription (ClusterObjectProbeDescription))
import System.Directory (doesDirectoryExist, doesFileExist)
import System.Exit (ExitCode (ExitSuccess))
import System.FilePath (isAbsolute, (</>))
import qualified System.FilePath.Posix as Posix
import Text.Read (readMaybe)

-- The clause-holding backend --------------------------------------------------

{- | Capability for a backend that holds the four clauses for a cluster.

Its constructor is not exported, so a caller cannot mint one from chosen tool
paths. It retains the exact plan-owned driver, config bytes/digest, ownership
identity, typed host configuration, and readiness-observation counter.
-}

{- | Admit the declared backend.

No probe, and no discovery of its own: the tools were resolved once into the
typed configuration (§ K), and the state directory, the exclusive entry, and the
durable record are the protected store's to establish when the first transaction
enters it. A tool the configuration does not carry is 'Unsupported' here rather
than a failure at the first effect, because a backend that cannot reach its
driver should mint no capability at all.
-}
discoverStrongClusterBackend ::
    HostConfig ->
    PlanOwnedClusterConfig scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId ->
    IO (Either ReconcileError StrongClusterBackend)
discoverStrongClusterBackend cfg configured =
    case filter (isNothing . resolveMaybe cfg) requiredTools of
        [] -> do
            readiness <- newIORef 0
            pure
                ( Right
                    ( mkStrongClusterBackend
                        cfg
                        driver
                        (planOwnedClusterConfigBytes configured)
                        (planOwnedClusterConfigDigest configured)
                        (planOwnedClusterOwnershipIdentity (planOwnedClusterConfigBase configured))
                        (planOwnedClusterStateDirectory (planOwnedClusterConfigBase configured) </> "cluster.kubeconfig")
                        readiness
                    )
                )
        (missing : _) ->
            pure
                ( Left
                    ( Unsupported
                        ( UnsupportedDetail
                            "reconcile cluster"
                            ( "required cluster tool was not resolved through HostConfig: "
                                <> Text.pack (toolCommandName missing)
                            )
                        )
                    )
                )
  where
    driver = planOwnedClusterConfigDriver configured
    requiredTools = clusterDriverTools driver

runChartWorkloadCall ::
    Maybe (PriorCommitProof scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame)) ->
    PreparedChartWorkload scope planId chartId chartFrame clusterId clusterPhase operationKey callDigest attempt journalVersion ->
    IO (Either ReconcileError (ReconcileResult scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) Provisioned))
runChartWorkloadCall prior prepared =
    withPreparedChartWorkloadParts prepared $ \parts ->
        case (TextEncoding.decodeUtf8' (partsValues parts), deployments) of
            (Left _, _) -> pure (failed "canonical values are not UTF-8")
            (_, []) -> pure (failed "the admitted effects contain no deployment readiness target")
            (_, _ : _ : _) -> pure (failed "the admitted effects contain multiple deployment readiness targets")
            (Right valuesText, [deployment]) -> do
                let execution = partsExecution parts
                packages <- stepRuntimeDependencyPackages (stepExecutionRuntime execution)
                case filter ((== "cluster:" <> clusterKeyText (partsClusterKey parts)) . runtimeDependencyPackageKey) packages of
                    [package] ->
                        case runtimeDependencyChartRequest package (chartRequestOf parts deployment valuesText) of
                            Left refusal -> pure (failed refusal)
                            Right request -> do
                                response <- invokeStepRuntimeDependencyService (stepExecutionRuntime execution) package request
                                pure $ case response >>= verifyRuntimeDependencyChartResponse package (partsCallDigest parts) of
                                    Left refusal -> failed refusal
                                    Right "unchanged" -> maybe (settlePreparedChartWorkload prepared (BackendRepaired generation)) (settlePreparedChartWorkloadUnchanged prepared) prior
                                    Right "created" -> settlePreparedChartWorkload prepared (BackendCreated generation)
                                    Right "repaired" -> settlePreparedChartWorkload prepared (BackendRepaired generation)
                                    Right _ -> failed "runtime dependency returned an impossible chart outcome"
                    [] -> pure (failed "the exact cluster runtime dependency package is absent")
                    _ -> pure (failed "the cluster runtime dependency registry contains duplicate resource keys")
  where
    deployments = [Text.drop 11 effect | effect <- preparedEffects, "deployment:" `Text.isPrefixOf` effect]
    preparedEffects = withPreparedChartWorkloadParts prepared partsEffects
    generation = withPreparedChartWorkloadParts prepared (resourceHandleGeneration . partsObserved)
    chartRequestOf parts deployment valuesText =
        ChartRequest
            { chartRequestCall = partsCallDigest parts
            , chartRequestArtifact = partsArtifact parts
            , chartRequestRelease = partsRelease parts
            , chartRequestNamespace = partsNamespace parts
            , chartRequestImage = partsImage parts
            , chartRequestDeployment = deployment
            , chartRequestActivationRevision = partsActivationRevision parts
            , chartRequestValues = valuesText
            }
    failed reason = settlePreparedChartWorkload prepared (BackendFailed reason (refusalDisposition reason))
    -- A foreign release is never adopted, so retrying cannot succeed.
    refusalDisposition reason
        | foreignChartReleasePrefix `Text.isPrefixOf` reason = DoNotRetry
        | otherwise = ReprobeBeforeRetry

runChartWorkloadCleanupCall ::
    StrongClusterBackend ->
    ChartWorkloadResource scope planId chartId chartFrame ->
    ReconcileResult scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) Provisioned ->
    IO (Either ReconcileError ())
runChartWorkloadCleanupCall backend chart settlement =
    case withSettledChartWorkloadCleanup chart settlement (,) of
        Left failure -> pure (Left failure)
        Right (release, namespace) ->
            runChartCleanup
                (strongClusterHostConfig backend)
                (strongClusterKubeconfigPath backend)
                release
                namespace

runVerifiedChartWorkloadCleanupCall ::
    HostConfig ->
    ClusterPlan ->
    ChartWorkloadResource scope planId chartId chartFrame ->
    VerifiedResourceRecordBundle scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) ->
    IO (Either ReconcileError ())
runVerifiedChartWorkloadCleanupCall cfg cluster chart bundle =
    withVerifiedResourceRecordBundle
        bundle
        (\_receipt -> let (release, namespace, _) = ProjectPlan.chartWorkloadReverseIdentity chart in runChartCleanup cfg (clusterKubeconfigPath cluster) release namespace)
        (\_ _ _ _ _ _ _ -> pure (Right ()))

runChartCleanup :: HostConfig -> FilePath -> Text -> Text -> IO (Either ReconcileError ())
runChartCleanup cfg kubeconfig release namespace = do
    removed <-
        Owned.interpretClusterCommand
            cfg
            (hostCommand Helm ["--kubeconfig", kubeconfig, "uninstall", Text.unpack release, "--namespace", Text.unpack namespace, "--wait"])
    case classifyHelmUninstall release removed of
        Left reason -> pure (Left (cleanupFailure reason))
        Right () -> do
            absent <-
                Owned.interpretClusterCommand
                    cfg
                    (hostCommand Helm ["--kubeconfig", kubeconfig, "status", Text.unpack release, "--namespace", Text.unpack namespace])
            pure $ case absent of
                Right captured
                    | capturedExit captured == ExitSuccess -> Left (cleanupFailure "Helm still reports the release after uninstall")
                    | "not found" `isInfixOf` capturedStderr captured -> Right ()
                    | otherwise -> Left (cleanupFailure (Text.pack (capturedStderr captured)))
                Left reason -> Left (cleanupFailure (Text.pack reason))

cleanupFailure :: Text -> ReconcileError
cleanupFailure reason = Failure (FailureDetail "cleanup chart workload" reason ReprobeBeforeRetry)

classifyHelmUninstall :: Text -> Either String CapturedRun -> Either Text ()
classifyHelmUninstall release result = case result of
    Right captured
        | capturedExit captured == ExitSuccess
        , null (capturedStderr captured)
        , ("release \"" <> Text.unpack release <> "\" uninstalled") `isInfixOf` capturedStdout captured ->
            Right ()
        | capturedExit captured /= ExitSuccess
        , "not found" `isInfixOf` capturedStderr captured ->
            Right ()
    _ -> successfulRun result >> Left "Helm returned an unrecognized uninstall result"

classifyHelm :: Text -> Either String CapturedRun -> Either Text (Maybe Bool)
classifyHelm release result = do
    output <- successfulRun result
    let renderedRelease = Text.unpack release
        outputLines = lines output
        installed = "Release \"" <> renderedRelease <> "\" has been installed"
        installing = "Release \"" <> renderedRelease <> "\" does not exist. Installing it now."
        upgraded = "Release \"" <> Text.unpack release <> "\" has been upgraded"
        helmFourInstall =
            all
                (`elem` outputLines)
                [ installing
                , "NAME: " <> renderedRelease
                , "STATUS: deployed"
                , "REVISION: 1"
                , "DESCRIPTION: Install complete"
                ]
    if "no changes" `isInfixOf` output
        then Right Nothing
        else
            if installed `isInfixOf` output || helmFourInstall
                then Right (Just True)
                else
                    if upgraded `isInfixOf` output
                        then Right (Just False)
                        else Left "Helm returned an unrecognized successful result"

successfulRun :: Either String CapturedRun -> Either Text String
successfulRun (Left reason) = Left (Text.pack reason)
successfulRun (Right captured)
    | capturedExit captured /= ExitSuccess = Left (Text.pack (capturedStderr captured))
    | not (null (capturedStderr captured)) = Left "the command wrote stderr on success"
    | otherwise = Right (capturedStdout captured)

-- The object a prepared call owns ---------------------------------------------

{- | Where this run's records live, and the cluster they are about.

Both are derived from the prepared plan-owned package, so no caller supplies a
name, a node, or a directory. Deriving them in one place is what keeps reconcile,
cordon, readiness, and cleanup from coming to disagree about which object they
are each addressing.
-}
data ClusterCallTarget = ClusterCallTarget FilePath Owned.OwnedCluster

{- | Derive that object, or refuse before anything is opened.

The refusals are exactly the ones a name or a path can earn: an unusable cluster
or node name, a state directory or configuration that is not absolute in the
grammar of the process that will read it (§ MM), an embedded NUL, an owner
binding outside its bound, a configuration path and digest that were not retained
together, and a declared node set whose first entry is not the control plane the
cluster's own identity comes from.

What a configuration drift changes is __upstream of here__. The ownership
identity is derived from the plan's own stable snapshot digest, which the
rendered cluster configuration is part of, so a plan whose configuration changed
presents a different identity, mints a different claim, and finds a record it
does not recognize. The digest is therefore checked for shape and carried to the
creating command rather than folded into the binding a second time — and it has
to be, because the later transactions are prepared from packages that declare no
configuration at all and would otherwise derive a different claim for the same
cluster.
-}
clusterCallTarget ::
    -- | the cluster's own name
    String ->
    -- | where this run's protected store lives
    FilePath ->
    -- | every declared node container, control plane first
    [String] ->
    -- | the declared configuration snapshot, where the plan declares one
    Maybe FilePath ->
    -- | that snapshot's digest, retained with it
    Maybe Text ->
    -- | this run's durable ownership identity
    Text ->
    Either ReconcileError ClusterCallTarget
clusterCallTarget name stateDirectory nodes configPath configDigest owner
    | not (safeClusterName name) =
        invalid "cluster name must be a bounded ASCII letter, digit, dot, underscore, or hyphen value"
    | not (isAbsolute stateDirectory) =
        invalid "cluster state directory must be an absolute path"
    | maybe False (not . isAbsolute) configPath =
        invalid "cluster driver config must be an absolute path"
    | '\0' `elem` stateDirectory || maybe False ('\0' `elem`) configPath =
        invalid "cluster identifiers must not contain NUL"
    | Text.null owner || Text.length owner > 2048 || Text.any (== '\0') owner =
        invalid "cluster ownership identity must be non-empty, bounded, and contain no NUL"
    | isJust configPath /= isJust configDigest =
        invalid "cluster config path and digest must be retained together"
    | maybe False (not . validSha256) configDigest =
        invalid "cluster config digest must be a lowercase SHA-256 value"
    | not (all safeClusterName nodes) =
        invalid "every declared cluster node must be a bounded ASCII name"
    | otherwise = case nodes of
        [] -> invalid "the plan declares no cluster node containers"
        (controlPlane : workers)
            | controlPlane /= name <> "-control-plane" ->
                invalid "the first declared node must be the cluster's own control plane"
            | otherwise ->
                let owned =
                        Owned.OwnedCluster
                            { Owned.ownedClusterName = name
                            , Owned.ownedClusterControlPlane = controlPlane
                            , Owned.ownedClusterWorkers = workers
                            , Owned.ownedClusterConfig = Nothing
                            , Owned.ownedClusterKubeconfig = stateDirectory </> "cluster.kubeconfig"
                            , Owned.ownedClusterOwner = owner
                            }
                    addresses = do
                        _ <- Owned.ownedClusterRecordKey owned
                        _ <- traverse (Owned.ownedNodeRecordKey owned) workers
                        Owned.clusterExposureRecordKey name
                 in case addresses of
                        Left failure -> invalid (protectedErrorMessage failure)
                        Right _ -> Right (ClusterCallTarget stateDirectory owned)
  where
    invalid reason =
        Left (Failure (FailureDetail "validate cluster spec" reason DoNotRetry))

validSha256 :: Text -> Bool
validSha256 digest =
    Text.length digest == 64
        && Text.all (\character -> isDigit character || character >= 'a' && character <= 'f') digest

-- The one transaction shape ----------------------------------------------------

{- | Why a transaction did not produce an answer at all.

Two, because two authorities can refuse before the driver has anything to say:
the protected store, which is where clause 1 and clause 2 live, and the driver
itself, whose refusals carry which clause or which standing they are about.
-}
data ClusterCallFault
    = ClusterCallStore Text
    | ClusterCallOwnership Owned.ClusterOwnershipFault

-- | One rendering, so no observation writes a second description of a refusal.
clusterCallFaultMessage :: ClusterCallFault -> Text
clusterCallFaultMessage (ClusterCallStore reason) = reason
clusterCallFaultMessage (ClusterCallOwnership fault) =
    Owned.clusterOwnershipFaultMessage fault

{- | Run one clause-holding transaction inside this run's own exclusive entry.

Every call below is this function with a different continuation, so the store is
opened once per transaction, the entry covers the whole of it, and no operation
can come to hold a different notion of what its exclusive entry is.
-}
withClusterTransaction ::
    StrongClusterBackend ->
    ClusterCallTarget ->
    ( forall session.
      HostConfig ->
      ProtectedSession session ->
      RecordKey ->
      Owned.OwnedCluster ->
      IO (Either Owned.ClusterOwnershipFault result)
    ) ->
    IO (Either ClusterCallFault result)
withClusterTransaction backend (ClusterCallTarget stateDirectory target) run =
    case Owned.ownedClusterRecordKey owned of
        Left failure -> pure (Left (storeFault failure))
        Right key -> do
            opened <- openProtectedStore stateDirectory
            case opened of
                Left failure -> pure (Left (storeFault failure))
                Right store -> do
                    outcome <- withProtectedEntry store (\session -> Right <$> run (strongClusterHostConfig backend) session key owned)
                    pure $ case outcome of
                        Left failure -> Left (storeFault failure)
                        Right (Left fault) -> Left (ClusterCallOwnership fault)
                        Right (Right value) -> Right value
  where
    owned = target{Owned.ownedClusterConfig = Just (strongClusterConfigBytes backend, strongClusterConfigDigest backend)}
    storeFault = ClusterCallStore . protectedErrorMessage

{- | The container a conflict says took a node's name, where that is what happened.

Clause 4 and the applied cordon both refuse on the same standing, and both owe
their caller the identity that is standing there now rather than a sentence about
it, so the one projection is written here.
-}
replacedIdentity :: ClusterCallFault -> Maybe Text
replacedIdentity (ClusterCallOwnership (Owned.ClusterOwnershipStanding (NodeReplaced _ observed))) =
    Just (identityText observed)
replacedIdentity _ = Nothing

-- | Whether the refusal is "something stands here under no record of this project's".
standsUnderNoRecord :: ClusterCallFault -> Bool
standsUnderNoRecord (ClusterCallOwnership (Owned.ClusterOwnershipStanding ClusterUnderNoRecord)) = True
standsUnderNoRecord _ = False

{- | An identity as the runtime's own reference for it.

The hexadecimal rendering is what a journal carries; what an operator reading a
conflict wants, and what a caller compares against the identity settlement
retained, is the container identifier the runtime answered with.
-}
identityText :: ObjectIdentity -> Text
identityText = Text.pack . containerReference

-- The clause-holding reconcile/cordon/readiness/cleanup calls ------------------

{- | Observe the cluster inside the exclusive entry and, when it is absent, create
it.

The raw observation reports the control-plane node container's immutable
identity. Settlement retains it beside, rather than in place of, the prepared
journal generation, and the durable record binds the same identity so conditional
deletion can compare against it (clauses 2–4).

A cluster this record already owned is asked one further question the creation
path does not need: whether every node container the record bound is still
running. That is a different authority from readiness — the runtime rather than
the API server — and an owned cluster whose containers are stopped is a conflict
an operator resolves rather than something to recreate.
-}
runClusterReconcileCall ::
    StrongClusterBackend ->
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    IO (ClusterReconcileCallResult scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion)
runClusterReconcileCall backend prepared =
    ClusterReconcileCallResult <$> case validateReconcileBinding backend prepared >> reconcileTarget prepared of
        Left err -> pure (ClusterProbeFailed (Text.pack (show err)))
        Right target -> do
            outcome <- withClusterTransaction backend target $ \cfg session key owned -> do
                reconciled <- Owned.reconcileOwnedCluster (strongClusterDriver backend) cfg session key owned
                case reconciled of
                    Left (Owned.ClusterOwnershipStanding ClusterUnderNoRecord) -> do
                        origin <- Owned.observeOwnedNode cfg (Owned.ownedClusterControlPlane owned)
                        pure (fmap foreignObservation origin)
                    Left fault -> pure (Left fault)
                    Right (Owned.ClusterCreated identity) ->
                        pure (Right (ClusterCreated (ClusterBackendBinding (identityText identity))))
                    Right (Owned.ClusterRecovered identity) ->
                        pure (Right (ClusterCreated (ClusterBackendBinding (identityText identity))))
                    Right (Owned.ClusterAlreadyOwned identity) -> do
                        running <- Owned.ownedClusterRunning cfg session key owned
                        pure $
                            fmap
                                ( \healthy ->
                                    if healthy
                                        then ClusterHealthy (ClusterBackendBinding (identityText identity))
                                        else ClusterUnhealthy (identityText identity)
                                )
                                running
            pure $ case outcome of
                Left fault -> ClusterProbeFailed (clusterCallFaultMessage fault)
                Right observed -> observed
  where
    foreignObservation (OriginPresent identity) = ClusterForeign (identityText identity)
    foreignObservation OriginAbsent = ClusterProbeFailed "the listed foreign cluster has no control-plane container"

{- | Release the exact cluster described by a retained lifecycle plan.

The recursive reverse command retains the canonical 'ClusterPlan' but not the
forward action's lexical managed handle.  The ownership store beneath that
plan's durable root is therefore the authority: its claim and bound node
identities are re-read under one protected entry, and only those identities can
reach the destructive driver call.
-}
releaseRetainedCluster :: HostConfig -> RetainedClusterProjection -> IO (Either ReconcileError ())
releaseRetainedCluster cfg retained = releaseRetainedClusterWithFence cfg retained Nothing Nothing

releaseRetainedClusterFenced :: HostConfig -> ProjectPlan.ProjectPlan scope specDigest planId configId cfg -> PreparedGate -> IO (Either ReconcileError ())
releaseRetainedClusterFenced cfg plan gate = case admittedCleanupCluster cfg plan gate of
    Left failure -> pure (Left failure)
    Right cluster -> releaseRetainedClusterWithFence cfg (retainedClusterProjection cluster) (Just gate) Nothing

-- | Release a recovered Kind claim under the exact child's signed cleanup gate.
runRecoveredKindDelete ::
    HostConfig ->
    Text ->
    Text ->
    CanonicalPlanSnapshot ->
    Text ->
    PreparedGate ->
    ByteString.ByteString ->
    IO (Either Text ())
runRecoveredKindDelete cfg project profile snapshot frame gate predecessor =
    case selected of
        Left failure -> pure (Left failure)
        Right target -> do
            released <- releaseRetainedClusterWithFence cfg (retainedClusterProjection target) (Just gate) (Just (plan <> ":" <> operation))
            pure (either (Left . Text.pack . show) Right released)
  where
    plan = canonicalPlanSnapshotDigest snapshot
    operation = "core:deploy-kind"
    selected = do
        if (preparedGatePlan gate, preparedGateOperation gate) == (plan, operation)
            && preparedGateFence gate > 0
            && maybe False (> 0) (preparedGateSupersessionGeneration gate)
            && not (Text.null (preparedGateSession gate))
            then Right ()
            else Left "the recovered cluster cleanup has a foreign gate"
        _ <- renderRecoveredResourceReleaseKernel plan frame operation predecessor
        retainedProfile <- either (Left . Text.pack . show) Right (profileFromPlanName profile)
        pure (retainedClusterPlan cfg (Text.unpack project) (canonicalPlanSnapshotRoot snapshot) retainedProfile)

{- | Prepare the registry Deployment's acquisition from the cluster readiness
the node just obtained: the handle and the dependency probe both come out of
that evidence, so a project supplies neither.
-}
withPreparedReadyRegistryDeployment ::
    StepExecution scope planId ->
    PlannedResource scope planId registryId RegistryResource registryFrame ->
    PlannedResource scope planId clusterId ClusterResource clusterFrame ->
    ClusterReadiness scope planId clusterId phase ->
    Maybe Word64 ->
    Text ->
    PreparedGate ->
    ( forall operationKey callDigest attempt journalVersion.
      ResourceHandle scope planId registryId RegistryResource Unclassified Observed ->
      PreparedOperation scope planId registryId RegistryResource operationKey callDigest attempt journalVersion ->
      PreparedPreconditions scope planId registryId RegistryResource operationKey callDigest attempt journalVersion ->
      result
    ) ->
    IO (Either ReconcileError result)
withPreparedReadyRegistryDeployment execution registry cluster readiness prior callDigest gate consume =
    withClusterReadinessResourceHandle readiness $ \managed ->
        withPreparedRegistryDeployment execution registry cluster managed (clusterReadinessProbe readiness) prior callDigest gate consume

{- | Remove the in-cluster registry Deployment one owned record names, under the
hosting cluster's lock. @Right ()@ is the only answer on which the caller may
record the release: the cluster client deleted the object (or found none), or
the cluster has no node container left to hold it.

The target is the cluster object the admitted snapshot retains for the owning
step; the caller supplies no name. The retained state directory is the one the
root reads, which the executing frame may mount elsewhere. Where it is absent,
the frame's own state directory for the same cluster is used, resolved from the
retained root, profile and project as the cluster's release resolves it. A gate for another plan or operation, a
record that is not owned, and a superseded cleanup generation refuse before any
effect.
-}
releaseHostedRegistryDeployment ::
    HostConfig ->
    Text ->
    Text ->
    CanonicalPlanSnapshot ->
    Text ->
    PreparedGate ->
    ByteString.ByteString ->
    IO (Either Text ())
releaseHostedRegistryDeployment cfg project profile snapshot frame gate predecessor =
    case selected of
        Left failure -> pure (Left failure)
        Right (ClusterObjectProbeDescription declared cluster namespace kind name, own) -> do
            stateDirectory <- frameStateDirectory declared cluster own
            opened <- openProtectedStore stateDirectory
            case opened of
                Left failure -> pure (Left (protectedErrorMessage failure))
                Right store -> do
                    outcome <- withProtectedEntry store $ \session -> do
                        current <- refuseSupersededCleanup session gate
                        Right <$> case current of
                            Left failure -> pure (Left failure)
                            Right () -> removeObject stateDirectory cluster namespace (kind <> "/" <> name)
                    pure (either (Left . protectedErrorMessage) id outcome)
  where
    plan = canonicalPlanSnapshotDigest snapshot
    operation = "project:deploy-registry"
    selected = do
        if (preparedGatePlan gate, preparedGateOperation gate) == (plan, operation)
            && preparedGateFence gate > 0
            && maybe False (> 0) (preparedGateSupersessionGeneration gate)
            && not (Text.null (preparedGateSession gate))
            then Right ()
            else Left "the registry release has a foreign gate"
        _ <- renderRecoveredResourceReleaseKernel plan frame operation predecessor
        description@(ClusterObjectProbeDescription _ _ _ kind _) <- canonicalPlanRecoveryClusterObjectKernel snapshot frame operation
        retainedProfile <- either (Left . Text.pack . show) Right (profileFromPlanName profile)
        if kind == "deployment"
            then Right (description, retainedClusterPlan cfg (Text.unpack project) (canonicalPlanSnapshotRoot snapshot) retainedProfile)
            else Left "the retained registry object is not a Deployment"
    frameStateDirectory declared cluster own = do
        declaredHere <- doesDirectoryExist declared
        ownHere <- doesDirectoryExist (clusterRuntimeStateDirectory own)
        pure $
            if not declaredHere && ownHere && Text.unpack cluster == clusterName own
                then clusterRuntimeStateDirectory own
                else declared
    removeObject stateDirectory cluster namespace object = do
        let kubeconfig = stateDirectory Posix.</> "cluster.kubeconfig"
        present <- doesFileExist kubeconfig
        removed <-
            if not present
                then pure (Left "the cluster kubeconfig is absent")
                else
                    exitedCleanly
                        <$> Owned.interpretClusterCommand
                            cfg
                            ( hostCommand
                                Kubectl
                                ["--kubeconfig", kubeconfig, "delete", Text.unpack object, "--namespace", Text.unpack namespace, "--ignore-not-found=true", "--wait=true", "--timeout=60s"]
                            )
        case removed of
            Right _ -> pure (Right ())
            Left failure -> do
                nodes <-
                    successfulRun
                        <$> Owned.interpretClusterCommand
                            cfg
                            (hostCommand Docker ["container", "ls", "--all", "--filter", "label=io.x-k8s.kind.cluster=" <> Text.unpack cluster, "--format", "{{.Names}}"])
                pure $ case nodes of
                    Right listing | all (all isSpace) (lines listing) -> Right ()
                    _ -> Left ("the registry Deployment was not removed: " <> Text.take 512 failure)

    exitedCleanly (Left reason) = Left (Text.pack reason)
    exitedCleanly (Right captured)
        | capturedExit captured /= ExitSuccess = Left (Text.pack (capturedStderr captured))
        | otherwise = Right ()

-- | Refuse a cleanup older than the one the cluster has already admitted.
refuseSupersededCleanup :: ProtectedSession session -> PreparedGate -> IO (Either Text ())
refuseSupersededCleanup session gate = case mkRecordKey "routed-cluster-cleanup-fence" of
    Left failure -> pure (Left (protectedErrorMessage failure))
    Right key -> do
        existing <- readProtectedRecord session key
        pure $ case existing of
            Left failure -> Left (protectedErrorMessage failure)
            Right Nothing -> Right ()
            Right (Just record) ->
                case readMaybe (Text.unpack (TextEncoding.decodeUtf8Lenient (protectedRecordBytes record))) ::
                        Maybe (Word64, Word64, Text, Text, Text) of
                    Just (recorded, _, _, _, _)
                        | maybe False (>= recorded) (preparedGateSupersessionGeneration gate) -> Right ()
                        | otherwise -> Left "the registry release has been superseded"
                    Nothing -> Left "the recorded routed fence is malformed"

{- | The cluster a retained release resolves: the host's own driver, because the plan snapshot names no
driver and a Linux GPU cluster keeps its records under the accelerator driver's state directory. Resolving it
as the kind driver reads a directory that holds no ownership record and so releases nothing.
-}
retainedClusterPlan :: HostConfig -> String -> FilePath -> ClusterProfile -> ClusterPlan
retainedClusterPlan cfg project root profile = resolveAcceleratorPlan project root profile (hcSubstrate cfg)

-- The gate chooses the admitted plan; the plan alone chooses the target.
-- Do not accept a caller-supplied ClusterPlan beside that authority.
admittedCleanupCluster :: HostConfig -> ProjectPlan.ProjectPlan scope specDigest planId configId cfg -> PreparedGate -> Either ReconcileError ClusterPlan
admittedCleanupCluster cfg plan gate
    | preparedGatePlan gate /= ProjectPlan.stablePlanSnapshotDigest snapshot
        || preparedGateOperation gate /= "core:deploy-kind"
        || preparedGateFence gate == 0
        || maybe True (== 0) (preparedGateSupersessionGeneration gate)
        || Text.null (preparedGateSession gate) =
        Left (Conflict (ConflictDetail "cluster cleanup" "the admitted plan and operation" "a different routed gate" "use the gate issued for this plan and cluster operation"))
    | otherwise = case profileFromPlanName (ProjectPlan.projectPlanProfileName plan) of
        Left failure -> Left (Failure (FailureDetail "resolve routed cluster cleanup" (Text.pack (show failure)) DoNotRetry))
        Right profile -> Right (retainedClusterPlan cfg (Text.unpack (ProjectPlan.projectPlanProjectName plan)) (ProjectPlan.stablePlanSnapshotRoot snapshot) profile)
  where
    snapshot = ProjectPlan.renderSnapshot plan

releaseRetainedClusterWithFence :: HostConfig -> RetainedClusterProjection -> Maybe PreparedGate -> Maybe Text -> IO (Either ReconcileError ())
releaseRetainedClusterWithFence cfg retained gate recoveredOwner =
    case retainedClusterNodeNames retained of
        [] -> pure (Left (Failure (FailureDetail "release retained cluster" "the retained cluster plan declares no nodes" DoNotRetry)))
        nodes -> case clusterCallTarget (retainedClusterName retained) stateDirectory nodes Nothing Nothing (maybe "retained-record" id recoveredOwner) of
            Left failure -> pure (Left failure)
            Right (ClusterCallTarget _ target) ->
                releaseTarget target{Owned.ownedClusterKubeconfig = retainedClusterKubeconfigPath retained}
  where
    stateDirectory = retainedClusterStateDirectory retained
    ownershipFailure fault = Failure (FailureDetail "release retained cluster" (Owned.clusterOwnershipFaultMessage fault) ReprobeBeforeRetry)
    releaseTarget owned = case Owned.ownedClusterRecordKey owned of
        Left failure -> pure (Left (Failure (FailureDetail "release retained cluster" (protectedErrorMessage failure) DoNotRetry)))
        Right key -> do
            opened <- openProtectedStore stateDirectory
            case opened of
                Left failure -> pure (Left (Failure (FailureDetail "release retained cluster" (protectedErrorMessage failure) ReprobeBeforeRetry)))
                Right store -> do
                    outcome <-
                        withProtectedEntry store $ \session -> do
                            verified <- case recoveredOwner of
                                Nothing -> pure (Right ())
                                Just _ -> fmap (either (Left . ownershipFailure) Right) (Owned.verifyRecoveredOwnedCluster cfg session key owned)
                            admitted <- either (pure . Left) (const (admitClusterCleanupFence session gate)) verified
                            exposureReleased <- either (pure . Left) (const (releaseRecoveryExposure session owned)) admitted
                            case exposureReleased of
                                Left failure -> pure (Right (Left failure))
                                Right () -> do
                                    released <- releaseClusterAfterExposureUsing (isJust recoveredOwner) cfg session key owned
                                    pure
                                        ( Right
                                            ( case released of
                                                Left fault -> Left (ownershipFailure fault)
                                                Right (Left reason) -> Left (Failure (FailureDetail "release retained cluster" reason DoNotRetry))
                                                Right (Right Owned.ClusterReleased) -> Right ()
                                                Right (Right Owned.ClusterAlreadyReleased) -> Right ()
                                                Right (Right Owned.ClusterStillPresent) -> Left (Failure (FailureDetail "release retained cluster" "the runtime still reports an owned node" ReprobeBeforeRetry))
                                            )
                                        )
                    pure $ case outcome of
                        Left failure -> Left (Failure (FailureDetail "release retained cluster" (protectedErrorMessage failure) ReprobeBeforeRetry))
                        Right result -> result

    releaseRecoveryExposure :: ProtectedSession session -> Owned.OwnedCluster -> IO (Either ReconcileError ())
    releaseRecoveryExposure session owned = case recoveredOwner of
        Nothing -> pure (Right ())
        Just _ -> case Owned.clusterExposureRecordKey (Owned.ownedClusterName owned) of
            Left failure -> pure (storeExposureFailure "open recovered exposure record" failure)
            Right key -> releaseRecordedExposureUnder cfg (Owned.ownedClusterName owned) session key

{- | Record the greatest routed cleanup fence while holding the cluster ownership lock.
A target can reject an older request after observing its successor; coordination
with root supersession before that observation remains a separate obligation.
-}
admitClusterCleanupFence :: ProtectedSession session -> Maybe PreparedGate -> IO (Either ReconcileError ())
admitClusterCleanupFence _ Nothing = pure (Right ())
admitClusterCleanupFence session (Just gate) =
    case (preparedGateSupersessionGeneration gate, mkRecordKey "routed-cluster-cleanup-fence") of
        (Just generation, Right key)
            | generation > 0 && preparedGateFence gate > 0
            , not (Text.null (preparedGateSession gate))
            , not (Text.null (preparedGatePlan gate))
            , preparedGateOperation gate == "core:deploy-kind" -> do
                let incoming = (generation, preparedGateFence gate, preparedGateSession gate, preparedGatePlan gate, preparedGateOperation gate)
                    bytes = TextEncoding.encodeUtf8 (Text.pack (show incoming))
                existing <- readProtectedRecord session key
                case existing of
                    Left failure -> pure (storeExposureFailure "read routed cleanup fence" failure)
                    Right Nothing -> write key ExpectAbsent bytes
                    Right (Just record) ->
                        case TextEncoding.decodeUtf8' (protectedRecordBytes record) of
                            Left _ -> pure (refuse "the recorded routed fence is not UTF-8")
                            Right text -> case readMaybe (Text.unpack text) of
                                Nothing -> pure (refuse "the recorded routed fence is malformed")
                                Just previous@(oldGeneration, oldFence, _, _, _)
                                    | Text.pack (show previous) /= text -> pure (refuse "the recorded routed fence is not canonical")
                                    | (generation, preparedGateFence gate) < (oldGeneration, oldFence) -> pure (refuse "the routed cleanup fence has been superseded")
                                    | (generation, preparedGateFence gate) == (oldGeneration, oldFence) ->
                                        pure (if previous == incoming then Right () else refuse "the routed fence names another session or operation")
                                    | otherwise -> write key (ExpectVersion (protectedRecordVersion record)) bytes
        _ -> pure (refuse "the routed cleanup gate is incomplete or names another operation")
  where
    write key expectation bytes = do
        written <- compareAndSwapProtectedRecord session key expectation bytes
        pure (either (storeExposureFailure "publish routed cleanup fence") (const (Right ())) written)
    refuse reason = Left (Conflict (ConflictDetail "cluster cleanup" "current routed cleanup fence" "stale or invalid routed cleanup fence" reason))

releaseClusterAfterExposureUsing ::
    Bool ->
    HostConfig ->
    ProtectedSession session ->
    RecordKey ->
    Owned.OwnedCluster ->
    IO (Either Owned.ClusterOwnershipFault (Either Text Owned.ClusterReleaseOutcome))
releaseClusterAfterExposureUsing recovered cfg session key owned =
    case Owned.clusterExposureRecordKey (Owned.ownedClusterName owned) of
        Left failure -> pure (Left (Owned.ClusterOwnershipStore failure))
        Right exposureKey -> do
            exposure <- readProtectedRecord session exposureKey
            case exposure of
                Left failure -> pure (Left (Owned.ClusterOwnershipStore failure))
                Right (Just _) -> pure (Right (Left "the owned exposure relay must be released before the cluster"))
                Right Nothing
                    | recovered -> fmap (fmap Right) (Owned.releaseRecoveredOwnedCluster cfg session key owned)
                    | otherwise -> do
                        record <- readProtectedRecord session key
                        case record of
                            Left failure -> pure (Left (Owned.ClusterOwnershipStore failure))
                            Right Nothing -> pure (Right (Left "the cluster ownership record is absent"))
                            Right (Just _) -> fmap (fmap Right) (Owned.releaseRetainedOwnedCluster cfg session key owned)

{- | Apply the exact admitted cluster slice only after ownership settlement has
minted cordon authority.

The wall lands on the container identity each durable record bound, never on a
node name, and no caller supplies resource values or node names here: the budget
is the plan's own and the nodes are the ones the record already owns.
-}
runClusterCordonCall ::
    StrongClusterBackend ->
    PreparedClusterCordon scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId phase ->
    IO (ClusterCordonCallResult scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId phase)
runClusterCordonCall backend prepared =
    ClusterCordonCallResult <$> case cordonTarget prepared of
        Left err -> pure (ClusterCordonFailed (Text.pack (show err)))
        Right target -> do
            outcome <- withClusterTransaction backend target (cordonWith budget)
            pure $ case outcome of
                Right _ -> ClusterCordonApplied
                Left fault -> case replacedIdentity fault of
                    Just identity -> ClusterCordonReplaced identity
                    Nothing -> ClusterCordonFailed (clusterCallFaultMessage fault)
  where
    budget = preparedClusterCordonBudget prepared

cordonWith ::
    ResourceBudget ->
    HostConfig ->
    ProtectedSession session ->
    RecordKey ->
    Owned.OwnedCluster ->
    IO (Either Owned.ClusterOwnershipFault [String])
cordonWith budget cfg session key owned =
    Owned.cordonOwnedCluster cfg session key owned budget

{- | Ask the live control plane whether this run's own cluster is ready.

Read-only, and versioned: the counter advances only when this call freshly
observed the same managed container identity with the API server and every
declared node reporting ready, so a stale observation cannot be presented as a
fresh one. The retained action reruns exactly this pair and is never projected
publicly.
-}
runClusterReadinessCall ::
    StrongClusterBackend ->
    AppliedClusterCordon scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId phase ->
    IO (ClusterReadinessCallResult scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId phase)
runClusterReadinessCall backend applied = runFresh
  where
    readinessVersion = strongClusterReadinessVersion backend
    expectedIdentity = managedClusterBackendIdentity (appliedClusterCordonHandle applied)

    runFresh = do
        observation <- case readinessTarget applied of
            Left err -> pure (ClusterReadinessProbeFailed (Text.pack (show err)))
            Right target -> do
                outcome <- withClusterTransaction backend target Owned.observeOwnedClusterReadiness
                pure $ case outcome of
                    Left fault -> case replacedIdentity fault of
                        -- A container that took a node's name is not this
                        -- plan's cluster failing to be ready: it is somebody
                        -- else's standing there. Reporting the identity that is
                        -- actually there is what lets settlement tell the two
                        -- apart, because a readiness observation naming an
                        -- identity the record did not bind is a conflict rather
                        -- than a retry.
                        Just other -> ClusterNotReady other
                        Nothing -> ClusterReadinessProbeFailed (clusterCallFaultMessage fault)
                    Right (observedIdentity, readyOutcome) ->
                        let actualIdentity = identityText observedIdentity
                         in if actualIdentity /= expectedIdentity
                                then ClusterNotReady actualIdentity
                                else case readyOutcome of
                                    Owned.ClusterReady -> ClusterReady actualIdentity
                                    Owned.ClusterApiUnready diagnostic -> ClusterApiNotReady actualIdentity diagnostic
                                    Owned.ClusterNodesUnready -> ClusterNotReady actualIdentity
                                    Owned.ClusterNodesUndeclared -> ClusterNotReady actualIdentity
        (version, versionedObservation) <- case observation of
            ClusterReady identity
                | identity == expectedIdentity -> do
                    advanced <- nextReadinessVersion readinessVersion
                    pure $ case advanced of
                        Right fresh -> (fresh, observation)
                        Left reason -> (0, ClusterReadinessProbeFailed reason)
            _ -> pure (0, observation)
        pure (ClusterReadinessCallResult version versionedObservation runFresh)

nextReadinessVersion :: IORef Word64 -> IO (Either Text Word64)
nextReadinessVersion counter =
    atomicModifyIORef' counter $ \current ->
        if current == maxBound
            then (current, Left "the readiness phase-observation version is exhausted")
            else
                let next = current + 1
                 in (next, Right next)

{- | Register one pending cluster-domain commitment and its separately held
fresh-readiness service. Registration is possible only after an already-settled
cordon and readiness witness agree with a fresh backend reprobe.
-}
registerClusterRuntimeDependencyPackage ::
    StrongClusterBackend ->
    StepExecution scope planId ->
    Text ->
    PreparedGate ->
    AppliedClusterCordon scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId phase ->
    ClusterReadiness scope planId clusterId phase ->
    PreparedClusterExposure scope planId clusterId clusterFrame ->
    Text ->
    Word64 ->
    IO (Either ReconcileError (RuntimeDependencyPackage scope planId))
registerClusterRuntimeDependencyPackage backend execution scopeCommitment gate applied readiness preparedExposure route expiry =
    -- Every pure validation precedes the first exposure call, so a refused
    -- registration starts no relay and writes no exposure record.
    case refusal of
        Just reason -> pure (dependencyFailure reason)
        Nothing -> registerValidatedClusterRuntimeDependencyPackage backend execution scopeCommitment gate applied readiness preparedExposure route expiry
  where
    handle = appliedClusterCordonHandle applied
    refusal
        | preparedGatePlan gate /= stepExecutionPlanDigest execution = Just "the producer gate names another plan"
        | otherwise =
            either
                Just
                (const Nothing)
                ( mkClusterRuntimeDependencyPackage
                    (mintPlanBinding execution scopeCommitment)
                    (managedClusterKey handle)
                    (stepExecutionFrame execution)
                    "pending-origin"
                    (managedClusterGeneration handle)
                    (preparedGateCommitment gate)
                    "pending-readiness"
                    route
                    expiry
                )
    dependencyFailure reason = Left (Failure (FailureDetail "register cluster runtime dependency" reason ReprobeBeforeRetry))

registerValidatedClusterRuntimeDependencyPackage ::
    StrongClusterBackend ->
    StepExecution scope planId ->
    Text ->
    PreparedGate ->
    AppliedClusterCordon scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId phase ->
    ClusterReadiness scope planId clusterId phase ->
    PreparedClusterExposure scope planId clusterId clusterFrame ->
    Text ->
    Word64 ->
    IO (Either ReconcileError (RuntimeDependencyPackage scope planId))
registerValidatedClusterRuntimeDependencyPackage backend execution scopeCommitment gate applied readiness preparedExposure route expiry = do
    exposed <- runClusterExposureCall backend preparedExposure
    case exposed of
        Left failure -> pure (Left failure)
        Right settledExposure -> do
            let origin = clusterBackendOrigin backend <> ":" <> exposureSetOrigin settledExposure
            fresh <- reprobeClusterReadiness readiness
            case fresh of
                Left failure -> pure (Left failure)
                Right generation ->
                    case mkClusterRuntimeDependencyPackage
                        (mintPlanBinding execution scopeCommitment)
                        resource
                        (stepExecutionFrame execution)
                        origin
                        (managedClusterGeneration handle)
                        (preparedGateCommitment gate)
                        (clusterReadyCommitment generation)
                        route
                        expiry of
                        Left refusal -> pure (dependencyFailure refusal)
                        Right package -> do
                            registered <- registerStepRuntimeDependencyPackage runtime package
                            case registered of
                                Left refusal -> pure (dependencyFailure refusal)
                                Right () -> do
                                    usedNonces <- newIORef []
                                    installed <- replaceStepRuntimeDependencyService runtime package $ \request ->
                                        case withRuntimeDependencyExposureRequest package request id of
                                            Right nonce -> consumeNonce usedNonces nonce $ do
                                                observed <- runClusterExposureCall backend preparedExposure
                                                pure $ do
                                                    resolved <- either (Left . Text.pack . show) Right observed
                                                    if exposureSetCommitment resolved /= exposureSetCommitment settledExposure
                                                        then Left "cluster runtime exposure identity or mapping changed"
                                                        else renderRuntimeDependencyExposureResponse package nonce (withResolvedExposures resolved (map exposureResponseFields))
                                            Left _ -> case withRuntimeDependencyProbeRequest package request id of
                                                Left _ -> serveClusterChartRequest backend package request
                                                Right nonce -> consumeNonce usedNonces nonce $ do
                                                    observed <- runClusterReadinessCall backend applied
                                                    pure $ case clusterReadinessResultView observed of
                                                        ClusterReadinessResultReady version _ ->
                                                            renderRuntimeDependencyProbeResponse package nonce version
                                                        ClusterReadinessResultNotReady reason -> Left reason
                                                        ClusterReadinessResultProbeFailed reason -> Left reason
                                    pure $ either dependencyFailure (const (Right package)) installed
  where
    runtime = stepExecutionRuntime execution
    handle = appliedClusterCordonHandle applied
    resource = managedClusterKey handle
    dependencyFailure reason = Left (Failure (FailureDetail "register cluster runtime dependency" reason ReprobeBeforeRetry))

consumeNonce :: IORef [Text] -> Text -> IO (Either Text ByteString.ByteString) -> IO (Either Text ByteString.ByteString)
consumeNonce usedNonces nonce action = do
    replay <- atomicModifyIORef' usedNonces $ \seen ->
        if nonce `elem` seen then (seen, True) else (nonce : seen, False)
    if replay
        then pure (Left "cluster runtime dependency nonce has already been consumed")
        else action

exposureResponseFields :: ResolvedExposure network scope planId clusterId service -> (Text, Text, Port, Text, Port, Text, Word64, Text)
exposureResponseFields resolved =
    ( resolvedExposureService resolved
    , resolvedExposureListenAddress resolved
    , resolvedExposureHostPort resolved
    , resolvedExposureTargetHost resolved
    , resolvedExposureTargetPort resolved
    , resolvedExposureRelayIdentity resolved
    , resolvedExposureClusterGeneration resolved
    , resolvedExposureOwnershipOperation resolved
    )

exposureSetOrigin :: ResolvedExposureSet scope planId clusterId -> Text
exposureSetOrigin resolved@(ResolvedExposureSet scope _) =
    exposureScopeTag scope <> ":" <> exposureSetCommitment resolved

exposureSetCommitment :: ResolvedExposureSet scope planId clusterId -> Text
exposureSetCommitment (ResolvedExposureSet scope mappings) =
    digestText (Text.concat (map frameField ("hostbootstrap/inspected-exposure-set/v1" : exposureScopeTag scope : concatMap fields mappings)))
  where
    frameField field = Text.pack (show (Text.length field)) <> ":" <> field
    fields resolved =
        let (service, address, hostPort, target, targetPort, relay, generation, operation) = exposureResponseFields resolved
         in [ service
            , address
            , Text.pack (show (portNumber hostPort))
            , target
            , Text.pack (show (portNumber targetPort))
            , relay
            , Text.pack (show generation)
            , operation
            ]

serveClusterChartRequest ::
    StrongClusterBackend ->
    RuntimeDependencyPackage scope planId ->
    ByteString.ByteString ->
    IO (Either Text ByteString.ByteString)
serveClusterChartRequest backend package request =
    case withRuntimeDependencyChartRequest package request id of
        Left refusal -> pure (Left refusal)
        Right (ChartRequest call (ChartArtifactDigest artifact) (ChartRelease release) (ChartNamespace namespace) (ImageIdentity image) deployment activationRevision values) -> do
            -- A read-only query decides ownership before anything is upgraded.
            inspected <-
                Owned.interpretClusterCommand
                    (strongClusterHostConfig backend)
                    (hostCommand Helm ["--kubeconfig", strongClusterKubeconfigPath backend, "get", "metadata", Text.unpack release, "--namespace", Text.unpack namespace, "--output", "json"])
            let owner = chartOwnerIdentity release namespace deployment
            case classifyChartOwnership release owner inspected of
                Left refusal -> pure (Left refusal)
                Right () -> do
                    helm <-
                        Owned.interpretClusterCommand
                            (strongClusterHostConfig backend)
                            ( withCommandStdin
                                (Text.unpack values)
                                ( hostCommand
                                    Helm
                                    ( [ "--kubeconfig"
                                      , strongClusterKubeconfigPath backend
                                      , "upgrade"
                                      , "--install"
                                      , Text.unpack release
                                      , Text.unpack artifact
                                      , "--namespace"
                                      , Text.unpack namespace
                                      , "--create-namespace=false"
                                      , "--values"
                                      , "-"
                                      , "--set-string"
                                      , "image.identity=" <> Text.unpack image
                                      ]
                                        <> activationArgs activationRevision
                                        <> [ "--labels"
                                           , Text.unpack chartOwnerLabelKey <> "=" <> Text.unpack owner
                                           , "--rollback-on-failure"
                                           , "--wait"
                                           ]
                                    )
                                )
                            )
                    case classifyHelm release helm of
                        Left reason -> pure (Left reason)
                        Right change -> do
                            rollout <-
                                Owned.interpretClusterCommand
                                    (strongClusterHostConfig backend)
                                    (hostCommand Kubectl ["--kubeconfig", strongClusterKubeconfigPath backend, "rollout", "status", "--namespace", Text.unpack namespace, "deployment/" <> Text.unpack deployment, "--timeout=5m"])
                            pure $ do
                                _ <- successfulRun rollout
                                renderRuntimeDependencyChartResponse package call $ case change of
                                    Nothing -> "unchanged"
                                    Just True -> "created"
                                    Just False -> "repaired"
  where
    activationArgs revision
        | Text.null revision = []
        | otherwise = ["--set-string", "activation.revision=" <> Text.unpack revision]

-- | The Helm release label that records which chart resource installed a release.
chartOwnerLabelKey :: Text
chartOwnerLabelKey = "hostbootstrap.io/chart-owner"

{- | The label value for one planned release. It is derived from the planned
release, namespace, and deployment alone, so it is stable across upgrades and
the same for every attempt that deploys this chart resource.
-}
chartOwnerIdentity :: Text -> Text -> Text -> Text
chartOwnerIdentity release namespace deployment =
    Text.take 40 (digestText (Text.intercalate "\NUL" ["hostbootstrap/chart-release-owner/v1", release, namespace, deployment]))

-- | The refusal prefix the successor settles as non-retryable.
foreignChartReleasePrefix :: Text
foreignChartReleasePrefix = "foreign Helm release "

{- | Decide from a read-only `helm get metadata` whether the planned release is
absent or already carries this chart resource's ownership label. A release with
no label, or another identity, is foreign and is never adopted.
-}
classifyChartOwnership :: Text -> Text -> Either String CapturedRun -> Either Text ()
classifyChartOwnership release owner result = case result of
    Left reason -> Left (Text.pack reason)
    Right captured
        | capturedExit captured == ExitSuccess ->
            case eitherDecodeStrict' (TextEncoding.encodeUtf8 (Text.pack (capturedStdout captured))) of
                Right (Object metadata)
                    | Just (Object labels) <- AesonKeyMap.lookup "labels" metadata
                    , Just (String observed) <- AesonKeyMap.lookup (AesonKey.fromText chartOwnerLabelKey) labels
                    , observed == owner ->
                        Right ()
                Right (Object _) -> Left foreignRefusal
                _ -> Left "Helm returned an unrecognized release metadata result"
        | "not found" `isInfixOf` capturedStderr captured -> Right ()
        | otherwise -> Left (Text.pack (capturedStderr captured))
  where
    foreignRefusal = foreignChartReleasePrefix <> release <> " exists without this chart resource's ownership label"

{- | Open the exact canonical/live cluster package and reconstruct readiness
only in the supplied continuation after a nonce-bound service observation and
a second fresh backend observation both succeed.
-}
withFreshClusterRuntimeDependency ::
    forall scope planId clusterId clusterFrame result.
    StepExecution scope planId ->
    Text ->
    PlannedResource scope planId clusterId ClusterResource clusterFrame ->
    Text ->
    Text ->
    Word64 ->
    Text ->
    (forall phase. ClusterReadiness scope planId clusterId phase -> ResolvedExposureSet scope planId clusterId -> result) ->
    IO (Either ReconcileError result)
withFreshClusterRuntimeDependency execution scopeCommitment plannedCluster dependencyKey route now nonce consume = do
    packages <- stepRuntimeDependencyPackages runtime
    case filter ((== "cluster:" <> dependencyKey) . runtimeDependencyPackageKey) packages of
        [package] -> do
            carried <- withCarriedManagedResourceOfKind execution plannedCluster $ \handle ->
                case withClusterRuntimeDependencySuccessor
                    (stepExecutionPlanDigest execution)
                    scopeCommitment
                    dependencyKey
                    (stepExecutionFrame execution)
                    (resourceHandleGeneration handle)
                    route
                    now
                    package
                    id of
                    Left refusal -> pure (dependencyFailure refusal)
                    Right origin -> do
                        initial <- invokeProbe handle package nonce
                        case initial of
                            Left failure -> pure (Left failure)
                            Right verified -> do
                                let exposureNonce = nonce <> "-exposure"
                                case runtimeDependencyExposureRequest package exposureNonce of
                                    Left refusal -> pure (dependencyFailure refusal)
                                    Right exposureRequest -> do
                                        exposureResponse <- invokeStepRuntimeDependencyService runtime package exposureRequest
                                        case exposureResponse >>= verifyRuntimeDependencyExposureResponse package exposureNonce of
                                            Left refusal -> pure (dependencyFailure refusal)
                                            Right fields ->
                                                case recoverResolvedExposureSet origin (runtimeDependencyPackageGeneration package) fields of
                                                    Left refusal -> pure (dependencyFailure refusal)
                                                    Right resolved -> do
                                                        sequenceRef <- newIORef (0 :: Word64)
                                                        let reprobe = do
                                                                next <- atomicModifyIORef' sequenceRef $ \value ->
                                                                    if value == maxBound then (value, Nothing) else (value + 1, Just (value + 1))
                                                                case next of
                                                                    Nothing -> pure (dependencyFailure "cluster runtime dependency probe sequence is exhausted")
                                                                    Just sequenceNumber -> invokeProbe handle package (nonce <> "-reprobe-" <> Text.pack (show sequenceNumber))
                                                        withRecoveredClusterReadiness handle verified reprobe (\readiness -> consume readiness resolved)
            either (pure . Left) id carried
        [] -> pure (dependencyFailure "the exact cluster package is absent")
        _ -> pure (dependencyFailure "the cluster package registry contains duplicate resource keys")
  where
    runtime = stepExecutionRuntime execution
    dependencyFailure reason = Left (Failure (FailureDetail "recover cluster runtime dependency" reason ReprobeBeforeRetry))
    invokeProbe ::
        ResourceHandle scope planId clusterId ClusterResource Managed observedPhase ->
        RuntimeDependencyPackage scope planId ->
        Text ->
        IO (Either ReconcileError (VerifiedClusterProbeResponse scope planId clusterId))
    invokeProbe handle package requestNonce =
        case runtimeDependencyProbeRequest package requestNonce of
            Left refusal -> pure (dependencyFailure refusal)
            Right request -> do
                response <- invokeStepRuntimeDependencyService runtime package request
                pure $ case response of
                    Left refusal -> dependencyFailure refusal
                    Right bytes -> verifyClusterProbeResponse handle package requestNonce bytes

recoverResolvedExposureSet ::
    Text ->
    Word64 ->
    [(Text, Text, Port, Text, Port, Text, Word64, Text)] ->
    Either Text (ResolvedExposureSet scope planId clusterId)
recoverResolvedExposureSet origin generation fields =
    case reverse (Text.splitOn ":" origin) of
        commitment : scopeTag : _ : _ -> do
            ExposureNetwork scope <- case scopeTag of
                "host-local" -> Right (ExposureNetwork HostLocalName)
                "vm-local" -> Right (ExposureNetwork VmLocalName)
                _ -> Left "cluster runtime exposure has no retained loopback scope"
            resolved <- ResolvedExposureSet scope <$> traverse (resolvedExposureFromFields scope generation) fields
            if exposureSetCommitment resolved == commitment
                then Right resolved
                else Left "cluster runtime exposure differs from the retained inspection"
        _ -> Left "cluster runtime exposure has no retained inspection commitment"

resolvedExposureFromFields ::
    ScopeName network ->
    Word64 ->
    (Text, Text, Port, Text, Port, Text, Word64, Text) ->
    Either Text (ResolvedExposure network scope planId clusterId ())
resolvedExposureFromFields scope expectedGeneration (service, address, hostPort, target, targetPort, relay, generation, operation)
    | address /= "127.0.0.1" = Left "cluster runtime exposure is not loopback-bound"
    | generation /= expectedGeneration = Left "cluster runtime exposure generation changed"
    | otherwise =
        Right
            ( ResolvedExposure
                scope
                service
                hostPort
                target
                targetPort
                (RuntimeIdentity (RelayIdentity relay) (ClusterGeneration generation) (OwnershipOperation operation))
            )

clusterBackendOrigin :: StrongClusterBackend -> Text
clusterBackendOrigin backend =
    Text.intercalate
        ":"
        [ Text.pack (show (strongClusterDriver backend))
        , strongClusterConfigDigest backend
        , strongClusterOwnershipIdentity backend
        ]

clusterReadyCommitment :: Word64 -> Text
clusterReadyCommitment generation = "ready:" <> Text.pack (show generation)

-- The four targets, each derived from its own prepared package ------------------

reconcileTarget ::
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    Either ReconcileError ClusterCallTarget
reconcileTarget prepared =
    clusterCallTarget
        (preparedClusterName prepared)
        (preparedClusterStateDirectory prepared)
        (preparedClusterNodeNames prepared)
        (preparedClusterConfigPath prepared)
        (preparedClusterConfigDigest prepared)
        (preparedClusterOwnershipIdentity prepared)

cordonTarget ::
    PreparedClusterCordon scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId phase ->
    Either ReconcileError ClusterCallTarget
cordonTarget prepared =
    clusterCallTarget
        (preparedClusterCordonName prepared)
        (preparedClusterCordonStateDirectory prepared)
        (preparedClusterCordonNodeNames prepared)
        Nothing
        Nothing
        (preparedClusterCordonOwnershipIdentity prepared)

readinessTarget ::
    AppliedClusterCordon scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId phase ->
    Either ReconcileError ClusterCallTarget
readinessTarget applied =
    clusterCallTarget
        (appliedClusterCordonName applied)
        (appliedClusterCordonStateDirectory applied)
        (appliedClusterCordonNodeNames applied)
        Nothing
        Nothing
        (appliedClusterCordonOwnershipIdentity applied)

-- The read-only status path -----------------------------------------------------

-- | Read-only status returned by the exact plan-owned status path.
data ClusterStatusObservation
    = ClusterStatusPresent
    | ClusterStatusAbsent
    | ClusterStatusProbeFailed Text
    deriving (Eq, Show)

{- | Ask the cluster driver which clusters it names, and decide from the answer.

Read-only, and outside every ownership clause, because it mutates nothing: one
described command through the one interpreter and one total classification of
what came back.
-}
runClusterStatusCall ::
    StrongClusterBackend ->
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    IO ClusterStatusObservation
runClusterStatusCall backend prepared =
    case validateReconcileBinding backend prepared of
        Left err -> pure (ClusterStatusProbeFailed (Text.pack (show err)))
        Right () -> observeClusterStatus (strongClusterHostConfig backend) (preparedClusterName prepared)

-- | Observe a retained name without preparing a mutation or opening its store.
runRetainedClusterStatusCall :: HostConfig -> ClusterPlan -> IO ClusterStatusObservation
runRetainedClusterStatusCall cfg plan =
    observeClusterStatus cfg (retainedClusterName (retainedClusterProjection plan))

observeClusterStatus :: HostConfig -> String -> IO ClusterStatusObservation
observeClusterStatus cfg name =
    classifyClusterStatus name <$> Owned.interpretClusterCommand cfg listClustersCommand

validateReconcileBinding ::
    StrongClusterBackend ->
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    Either ReconcileError ()
validateReconcileBinding backend prepared
    | strongClusterDriver backend /= preparedClusterDriver prepared = mismatch "the prepared cluster driver differs from backend discovery"
    | strongClusterConfigBytes backend /= preparedClusterConfigBytes prepared = mismatch "the prepared canonical config bytes differ from backend discovery"
    | Just (strongClusterConfigDigest backend) /= preparedClusterConfigDigest prepared = mismatch "the prepared config digest differs from backend discovery"
    | strongClusterOwnershipIdentity backend /= preparedClusterOwnershipIdentity prepared = mismatch "the prepared ownership identity differs from backend discovery"
    | otherwise = Right ()
  where
    mismatch reason = Left (Conflict (ConflictDetail (Text.pack (preparedClusterName prepared)) "discovered backend package" "changed prepared package" reason))

{- | What the driver's listing says about one cluster, as a total function of it.

Narrow on purpose, because a listing is another program's output. The refusals
are the cluster report vocabulary's own — a command that produced no child, a
non-zero exit, anything at all on standard error, a body that does not end in
exactly one newline, a carriage return, a byte outside ASCII, an empty row, a
name outside the portable alphabet, and the same name listed twice — and this is
one projection of them rather than a second copy. Telling "the driver says this
cluster is not here" apart from "the driver did not answer" is the whole point:
the first authorizes creation and the second must not.
-}
classifyClusterStatus :: String -> Either String CapturedRun -> ClusterStatusObservation
classifyClusterStatus name captured = case classifyClusterListing name captured of
    Left fault -> ClusterStatusProbeFailed (clusterReportFaultMessage fault)
    Right ClusterPresent -> ClusterStatusPresent
    Right ClusterAbsent -> ClusterStatusAbsent

-- Runtime-owned loopback exposure --------------------------------------------

mkExposureIntent :: Text -> Text -> Int -> Either ReconcileError ExposureIntent
mkExposureIntent service target port =
    case mkPlanExposureIntent service target port of
        Left refusal -> Left (Failure (FailureDetail "validate cluster exposure intent" (Text.pack (show refusal)) DoNotRetry))
        Right intent -> Right intent

type role PreparedClusterExposure nominal nominal nominal nominal

-- | Exact exposure work derived from one already-cordoned cluster package.
data PreparedClusterExposure scope planId clusterId clusterFrame = PreparedClusterExposure
    { preparedExposureKey :: Text
    , preparedExposureClusterName :: String
    , preparedExposureStateDirectory :: FilePath
    , preparedExposureNodeNames :: [String]
    , preparedExposureOwner :: Text
    , preparedExposureClusterIdentity :: Text
    , preparedExposureGeneration :: Word64
    , preparedExposureImage :: Text
    , preparedExposureIntents :: [ExposureIntent]
    , preparedExposureNetwork :: ExposureNetwork
    }

withPreparedClusterExposure ::
    (ProjectCfg cfg) =>
    AppliedClusterCordon scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId phase ->
    Text ->
    [ExposureIntent] ->
    (PreparedClusterExposure scope planId clusterId clusterFrame -> result) ->
    Either ReconcileError result
withPreparedClusterExposure applied image intents consume
    | not (immutableImage image) = invalid "relay image must be an immutable repository@sha256 or sha256 image identity"
    | null intents = invalid "at least one service exposure is required"
    | length intents > maxExposureCount = invalid "too many service exposures"
    | not (distinct (map exposureIntentService intents)) = invalid "service identities must be distinct"
    | otherwise = do
        network <- maybe (invalid "the inspecting frame is absent") exposureNetworkFor (appliedClusterCordonFrameContext applied)
        Right
            ( consume
                PreparedClusterExposure
                    { preparedExposureKey = managedClusterKey handle
                    , preparedExposureClusterName = appliedClusterCordonName applied
                    , preparedExposureStateDirectory = appliedClusterCordonStateDirectory applied
                    , preparedExposureNodeNames = appliedClusterCordonNodeNames applied
                    , preparedExposureOwner = appliedClusterCordonOwnershipIdentity applied
                    , preparedExposureClusterIdentity = managedClusterBackendIdentity handle
                    , preparedExposureGeneration = managedClusterGeneration handle
                    , preparedExposureImage = image
                    , preparedExposureIntents = intents
                    , preparedExposureNetwork = network
                    }
            )
  where
    handle = appliedClusterCordonHandle applied
    invalid reason = Left (Failure (FailureDetail "prepare cluster exposure" reason DoNotRetry))
    exposureNetworkFor context = case Context.contextPlacement context of
        Right Context.HostOrchestratorPlacement -> Right (ExposureNetwork HostLocalName)
        Right Context.DirectLinuxGpuContainerPlacement -> Right (ExposureNetwork HostLocalName)
        Right (Context.VMOrchestratorPlacement _) -> Right (ExposureNetwork VmLocalName)
        Right Context.VMBackedProjectContainerPlacement -> Right (ExposureNetwork VmLocalName)
        Right Context.TestHarnessPlacement
            | any ((== Context.VMOrchestrator) . Context.frameKind) (Context.parentChain context) ->
                Right (ExposureNetwork VmLocalName)
            | otherwise -> Right (ExposureNetwork HostLocalName)
        _ -> invalid "the inspecting frame has no supported local relay scope"

data ExposureNetwork where
    ExposureNetwork :: ScopeName network -> ExposureNetwork

exposureScopeTag :: ScopeName network -> Text
exposureScopeTag HostLocalName = "host-local"
exposureScopeTag VmLocalName = "vm-local"
exposureScopeTag ClusterOnlyName = "cluster-only"

type role ResolvedExposure nominal nominal nominal nominal nominal

{- | The observed loopback mapping and the inspecting frame's scope. The
inspection supplies the scope before this value can be projected as an endpoint.
-}
data ResolvedExposure network scope planId clusterId service
    = ResolvedExposure (ScopeName network) Text Port Text Port RuntimeIdentity

type role ResolvedExposureSet nominal nominal nominal

-- | All relay mappings from one exact inspection have the same local scope.
data ResolvedExposureSet scope planId clusterId where
    ResolvedExposureSet ::
        ScopeName network ->
        [ResolvedExposure network scope planId clusterId ()] ->
        ResolvedExposureSet scope planId clusterId

withResolvedExposures ::
    ResolvedExposureSet scope planId clusterId ->
    (forall network. [ResolvedExposure network scope planId clusterId ()] -> result) ->
    result
withResolvedExposures (ResolvedExposureSet _ mappings) use = use mappings

withResolvedExposure ::
    Text ->
    ResolvedExposureSet scope planId clusterId ->
    (forall network service. ResolvedExposure network scope planId clusterId service -> result) ->
    Either ReconcileError result
withResolvedExposure service resolved consume =
    withResolvedExposures resolved $ \mappings ->
        case filter ((== service) . resolvedExposureService) mappings of
            [ResolvedExposure scope name hostPort target targetPort identity] ->
                Right (consume (ResolvedExposure scope name hostPort target targetPort identity))
            [] -> exposureFailure "open resolved cluster exposure" "the requested service is absent" DoNotRetry
            _ -> exposureFailure "open resolved cluster exposure" "the requested service is duplicated" DoNotRetry

resolvedExposureScope :: ResolvedExposure network scope planId clusterId service -> ScopeName network
resolvedExposureScope (ResolvedExposure scope _ _ _ _ _) = scope

resolvedExposureService :: ResolvedExposure network scope planId clusterId service -> Text
resolvedExposureService (ResolvedExposure _ service _ _ _ _) = service

resolvedExposureListenAddress :: ResolvedExposure network scope planId clusterId service -> Text
resolvedExposureListenAddress _ = "127.0.0.1"

resolvedExposureHostPort :: ResolvedExposure network scope planId clusterId service -> Port
resolvedExposureHostPort (ResolvedExposure _ _ port _ _ _) = port

resolvedExposureTargetHost :: ResolvedExposure network scope planId clusterId service -> Text
resolvedExposureTargetHost (ResolvedExposure _ _ _ target _ _) = target

resolvedExposureTargetPort :: ResolvedExposure network scope planId clusterId service -> Port
resolvedExposureTargetPort (ResolvedExposure _ _ _ _ port _) = port

resolvedExposureRelayIdentity :: ResolvedExposure network scope planId clusterId service -> Text
resolvedExposureRelayIdentity (ResolvedExposure _ _ _ _ _ (RuntimeIdentity (RelayIdentity relay) _ _)) = relay

resolvedExposureClusterGeneration :: ResolvedExposure network scope planId clusterId service -> Word64
resolvedExposureClusterGeneration (ResolvedExposure _ _ _ _ _ (RuntimeIdentity _ (ClusterGeneration generation) _)) = generation

resolvedExposureOwnershipOperation :: ResolvedExposure network scope planId clusterId service -> Text
resolvedExposureOwnershipOperation (ResolvedExposure _ _ _ _ _ (RuntimeIdentity _ _ (OwnershipOperation operation))) = operation

-- | The identity of the relay container an inspection observed.
newtype RelayIdentity = RelayIdentity Text
    deriving (Eq, Show)

-- | The cluster generation an inspection observed.
newtype ClusterGeneration = ClusterGeneration Word64
    deriving (Eq, Show)

-- | The ownership operation that created the observed exposure.
newtype OwnershipOperation = OwnershipOperation Text
    deriving (Eq, Show)

{- | The runtime identity an inspection returned, as three distinct coordinates so
the relay and the operation cannot be transposed.
-}
data RuntimeIdentity = RuntimeIdentity
    { runtimeRelay :: RelayIdentity
    , runtimeGeneration :: ClusterGeneration
    , runtimeOperation :: OwnershipOperation
    }
    deriving (Eq, Show)

resolvedExposureRuntimeIdentity :: ResolvedExposure network scope planId clusterId service -> RuntimeIdentity
resolvedExposureRuntimeIdentity (ResolvedExposure _ _ _ _ _ identity) = identity

data ExposureRecord
    = ExposurePending Text Text Text
    | ExposureManaged Text Text Text Text [(Text, Int, Int)]
    deriving (Eq, Read, Show)

data RelayObservation = RelayStopped | RelayObservation Text Text Text Text Word64 Text Text [(Int, Text, Int)]

data RecordedRelayPurpose = ResolveRecordedRelay | ReleaseRecordedRelay
    deriving (Eq)

{- | One loopback port minted only after the durable managed-exposure record and
its Docker relay have been re-observed together.

The constructor stays private: a caller can consume the port, but cannot turn a
number obtained from configuration or an earlier invocation into a successful
observation.
-}
newtype RecordedClusterExposure = RecordedClusterExposure Int
    deriving (Eq, Show)

recordedClusterExposureHostPort :: RecordedClusterExposure -> Int
recordedClusterExposureHostPort (RecordedClusterExposure hostPort) = hostPort

runClusterExposureCall ::
    StrongClusterBackend ->
    PreparedClusterExposure scope planId clusterId clusterFrame ->
    IO (Either ReconcileError (ResolvedExposureSet scope planId clusterId))
runClusterExposureCall backend prepared = do
    case exposureTarget prepared of
        Left refusal -> pure (Left refusal)
        Right target -> do
            transacted <- withClusterTransaction backend target $ \cfg session _ owned -> do
                case ownedKey owned of
                    Left fault -> pure (Left fault)
                    Right key -> do
                        standing <- Owned.ownedClusterNodes cfg session key owned
                        case standing of
                            Left fault -> pure (Left fault)
                            Right [] -> pure (Right (exposureConflict prepared "the cluster has no owned node identity"))
                            Right (controlPlane : _)
                                | identityText (third controlPlane) /= preparedExposureClusterIdentity prepared ->
                                    pure (Right (exposureConflict prepared "the cluster identity differs from the exposure package"))
                            Right _ -> Right <$> reconcileExposure cfg session prepared
            pure $ case transacted of
                Left fault -> clusterExposureFault "reconcile cluster exposure" prepared fault
                Right result -> result
  where
    third (_, _, value) = value
    ownedKey owned = case Owned.ownedClusterRecordKey owned of
        Left failure -> Left (Owned.ClusterOwnershipStore failure)
        Right key -> Right key

releaseClusterExposureCall ::
    StrongClusterBackend ->
    PreparedClusterExposure scope planId clusterId clusterFrame ->
    IO (Either ReconcileError ())
releaseClusterExposureCall backend prepared =
    case exposureTarget prepared of
        Left refusal -> pure (Left refusal)
        Right target -> do
            transacted <- withClusterTransaction backend target $ \cfg session _ _ ->
                Right <$> releaseExposure cfg session prepared
            pure $ case transacted of
                Left fault -> clusterExposureFault "release cluster exposure" prepared fault
                Right result -> result

clusterExposureFault :: Text -> PreparedClusterExposure scope planId clusterId clusterFrame -> ClusterCallFault -> Either ReconcileError value
clusterExposureFault operation prepared fault = case replacedIdentity fault of
    Just identity -> conflict identity
    Nothing
        | standsUnderNoRecord fault -> conflict "unrecorded cluster"
        | otherwise -> exposureFailure operation (clusterCallFaultMessage fault) ReprobeBeforeRetry
  where
    conflict observed = Left (Conflict (ConflictDetail (preparedExposureKey prepared) (exposureSpecDigest prepared) observed (clusterCallFaultMessage fault)))

{- | Re-open one exact service from a durable exposure row.

This is deliberately read-only and creates nothing: a state directory with no
@store.identity@ is reported as an absent record before any store is opened, so
no @records/@ directory, identity file, or lock file appears. Over an existing
store the protected entry takes that store's lock and gives the record a stable
read interval, and 'openRecordedRelay' then checks the recorded name, immutable
identity, operation, specification, and complete loopback mapping set against
Docker. Only a managed record with one exact service row can mint the result.
-}
observeRecordedClusterExposure ::
    HostConfig ->
    FilePath ->
    String ->
    Text ->
    IO (Either ReconcileError RecordedClusterExposure)
observeRecordedClusterExposure cfg stateDirectory name service
    | not (isAbsolute stateDirectory) = pure (invalid "the cluster state directory is not absolute")
    | '\0' `elem` stateDirectory = pure (invalid "the cluster state directory contains NUL")
    | not (safeClusterName name) = pure (invalid "the cluster name is outside the portable alphabet")
    | not (validExposureService service) = pure (invalid "the service identity is invalid or unbounded")
    | otherwise = do
        case Owned.clusterExposureRecordKey name of
            Left failure -> pure (storeExposureFailure operation failure)
            Right key -> do
                recorded <- doesFileExist (stateDirectory </> "store.identity")
                if not recorded
                    then pure (exposureFailure operation "the exact exposure record is absent" ReprobeBeforeRetry)
                    else do
                        opened <- openProtectedStore stateDirectory
                        case opened of
                            Left failure -> pure (storeExposureFailure operation failure)
                            Right store -> do
                                observed <- withProtectedEntry store (\session -> Right <$> readRecorded session key)
                                pure $ case observed of
                                    Left failure -> storeExposureFailure operation failure
                                    Right result -> result
  where
    operation = "observe recorded cluster exposure"
    invalid reason = exposureFailure operation reason DoNotRetry
    readRecorded :: ProtectedSession session -> RecordKey -> IO (Either ReconcileError RecordedClusterExposure)
    readRecorded session key = do
        readBack <- readProtectedRecord session key
        case readBack of
            Left failure -> pure (storeExposureFailure operation failure)
            Right Nothing -> pure (exposureFailure operation "the exact exposure record is absent" ReprobeBeforeRetry)
            Right (Just protected) -> case parseExposureRecord (protectedRecordBytes protected) of
                Left reason -> pure (recordedConflict reason)
                Right (ExposurePending _ _ _) -> pure (exposureFailure operation "the exact exposure is still pending" ReprobeBeforeRetry)
                Right record@(ExposureManaged digest nonce recordedName identity mappings)
                    | not (validManagedExposureRecord digest nonce recordedName identity mappings) ->
                        pure (invalid "the managed exposure record contains invalid fields")
                    | not (distinct (map firstOfThree mappings)) ->
                        pure (invalid "the managed exposure record duplicates a service identity")
                    | otherwise -> do
                        relay <- openRecordedRelay ResolveRecordedRelay operation cfg record
                        pure $ case relay of
                            Left refusal -> Left refusal
                            Right Nothing -> exposureFailure operation "the exact exposure relay is absent" ReprobeBeforeRetry
                            Right (Just _) -> case [hostPort | (candidate, _, hostPort) <- mappings, candidate == service] of
                                [hostPort] -> Right (RecordedClusterExposure hostPort)
                                [] -> exposureFailure operation "the requested service is absent" DoNotRetry
                                _ -> exposureFailure operation "the requested service is duplicated" DoNotRetry

    recordedConflict reason = Left (Conflict (ConflictDetail (Text.pack name) "canonical exposure ownership record" "changed exposure ownership record" reason))

    firstOfThree (value, _, _) = value

{- | Release the exact durable exposure record before compatibility cluster
teardown. The record, immutable relay identity, nonce-bound labels, and exact
loopback mapping set provide the four ownership clauses; no caller supplies a
container name or port.
-}
releaseRecordedClusterExposure :: HostConfig -> ClusterPlan -> IO (Either ReconcileError ())
releaseRecordedClusterExposure cfg plan = releaseRecordedClusterExposureWithFence cfg plan Nothing

releaseRecordedClusterExposureFenced :: HostConfig -> ProjectPlan.ProjectPlan scope specDigest planId configId cfg -> PreparedGate -> IO (Either ReconcileError ())
releaseRecordedClusterExposureFenced cfg plan gate = case admittedCleanupCluster cfg plan gate of
    Left failure -> pure (Left failure)
    Right cluster -> releaseRecordedClusterExposureWithFence cfg cluster (Just gate)

releaseRecordedClusterExposureWithFence :: HostConfig -> ClusterPlan -> Maybe PreparedGate -> IO (Either ReconcileError ())
releaseRecordedClusterExposureWithFence cfg plan gate =
    case Owned.clusterExposureRecordKey (clusterName plan) of
        Left failure -> pure (storeExposureFailure "open recorded exposure record" failure)
        Right key -> do
            opened <- openProtectedStore stateDirectory
            case opened of
                Left failure -> pure (storeExposureFailure "open recorded exposure store" failure)
                Right store -> do
                    released <-
                        withProtectedEntry
                            store
                            ( \session -> do
                                admitted <- admitClusterCleanupFence session gate
                                case admitted of
                                    Left failure -> pure (Right (Left failure))
                                    Right () -> Right <$> releaseRecordedExposureUnder cfg (clusterName plan) session key
                            )
                    pure $ case released of
                        Left failure -> storeExposureFailure "lock recorded exposure" failure
                        Right result -> result
  where
    driverName = case clusterDriver plan of
        KindDriver -> "kind"
        NvkindDriver -> "nvkind"
    stateDirectory = dataPath plan </> "cluster" </> driverName </> "state"

-- | Release the recorded relay inside the caller's fenced cluster entry.
releaseRecordedExposureUnder :: HostConfig -> String -> ProtectedSession session -> RecordKey -> IO (Either ReconcileError ())
releaseRecordedExposureUnder cfg name session key = do
    observed <- readProtectedRecord session key
    case observed of
        Left failure -> pure (storeExposureFailure "read recorded exposure" failure)
        Right Nothing -> pure (Right ())
        Right (Just protected) -> case parseExposureRecord (protectedRecordBytes protected) of
            Left reason -> pure (recordedConflict reason)
            Right record -> do
                openedRelay <- openRecordedRelay ReleaseRecordedRelay "release recorded cluster exposure" cfg record
                case openedRelay of
                    Left refusal -> pure (Left refusal)
                    Right Nothing -> forget protected
                    Right (Just identity) -> do
                        removed <- successfulCommand cfg (hostCommand Docker ["container", "rm", "--force", Text.unpack identity])
                        case removed of
                            Left refusal -> pure (Left refusal)
                            Right output
                                | output /= Text.unpack identity <> "\n" -> pure (exposureFailure "remove recorded exposure relay" "the runtime returned an unexpected removal report" ReprobeBeforeRetry)
                                | otherwise -> do
                                    remaining <- listRelayByIdentity cfg identity
                                    case remaining of
                                        Left refusal -> pure (Left refusal)
                                        Right True -> pure (recordedConflict "the relay identity remains after removal")
                                        Right False -> forget protected
  where
    forget protected = do
        deleted <- compareAndDeleteProtectedRecord session key (ExpectVersion (protectedRecordVersion protected))
        pure (either (storeExposureFailure "forget recorded exposure") (const (Right ())) deleted)
    recordedConflict reason =
        Left (Conflict (ConflictDetail (Text.pack name) "canonical exposure ownership record" "changed exposure ownership record" reason))

openRecordedRelay :: RecordedRelayPurpose -> Text -> HostConfig -> ExposureRecord -> IO (Either ReconcileError (Maybe Text))
openRecordedRelay purpose operationName cfg record = do
    let (digest, nonce, name, expectedIdentity, expectedMappings) = case record of
            ExposurePending spec operation recordedName -> (spec, operation, recordedName, Nothing, Nothing)
            ExposureManaged spec operation recordedName identity mappings -> (spec, operation, recordedName, Just identity, Just [(listener, hostPort) | (_, listener, hostPort) <- mappings])
    named <- listRelayByName cfg name
    case (named, expectedIdentity) of
        (Left refusal, _) -> pure (Left refusal)
        (Right Nothing, Nothing) -> pure (Right Nothing)
        (Right Nothing, Just identity) -> do
            present <- listRelayByIdentity cfg identity
            case present of
                Left refusal -> pure (Left refusal)
                Right False -> pure (Right Nothing)
                Right True -> verify digest nonce name identity expectedMappings
        (Right (Just identity), Nothing) -> verify digest nonce name identity expectedMappings
        (Right (Just actual), Just expected)
            | actual /= expected -> pure (recordedRelayConflict ("another relay stands at the recorded name: " <> actual))
            | otherwise -> verify digest nonce name expected expectedMappings
  where
    verify digest nonce name identity expectedMappings = do
        inspected <- successfulCommand cfg (hostCommand Docker ["inspect", "--format", relayInspectionTemplate, Text.unpack identity])
        pure $ do
            output <- inspected
            case lines output of
                [actualIdentity, rawName, owner, cluster, generation, operation, spec, running, ports]
                    | Text.pack actualIdentity /= identity -> recordedRelayConflict "the inspected relay identity changed"
                    | Text.pack rawName /= "/" <> name -> recordedRelayConflict "the inspected relay name changed"
                    | null owner || null cluster || readMaybe generation == (Nothing :: Maybe Word64) -> recordedRelayConflict "the inspected relay ownership labels are malformed"
                    | Text.pack operation /= nonce -> recordedRelayConflict "the inspected relay operation changed"
                    | Text.pack spec /= digest -> recordedRelayConflict "the inspected relay specification changed"
                    | running == "false" && emptyRelayPorts ports ->
                        if purpose == ReleaseRecordedRelay
                            then Right (Just identity)
                            else exposureFailure operationName "the owned exposure relay is stopped" ReprobeBeforeRetry
                    | running /= "true" -> recordedRelayConflict "the inspected relay running state or stopped bindings are malformed"
                    | otherwise -> do
                        mappings <- parseRecordedPortBindings operationName (TextEncoding.encodeUtf8 (Text.pack ports))
                        case expectedMappings of
                            Just expected | sort expected /= sort mappings -> recordedRelayConflict "the inspected relay mapping set changed"
                            _ -> Right (Just identity)
                _ -> recordedRelayConflict "the runtime returned malformed relay metadata"
    recordedRelayConflict reason = Left (Conflict (ConflictDetail operationName "recorded relay identity and bindings" "changed runtime relay" reason))

parseRecordedPortBindings :: Text -> ByteString.ByteString -> Either ReconcileError [(Int, Int)]
parseRecordedPortBindings operationName raw = case eitherDecodeStrict' raw of
    Right (Object ports) -> traverse parseOne (AesonKeyMap.toList (nonNullPortBindings ports))
    _ -> exposureFailure operationName "the runtime returned malformed port JSON" ReprobeBeforeRetry
  where
    parseOne (key, Array bindings)
        | Just listenerText <- Text.stripSuffix "/tcp" (AesonKey.toText key)
        , Just listener <- readMaybe (Text.unpack listenerText)
        , [Object binding] <- toList bindings
        , Just (String address) <- AesonKeyMap.lookup "HostIp" binding
        , Just (String portText) <- AesonKeyMap.lookup "HostPort" binding
        , Just hostPort <- readMaybe (Text.unpack portText)
        , address == "127.0.0.1"
        , isJust (mkPort listener)
        , isJust (mkPort hostPort) =
            Right (listener, hostPort)
    parseOne _ = exposureFailure operationName "the runtime returned a wildcard, duplicate, absent, or malformed relay binding" ReprobeBeforeRetry

reconcileExposure ::
    HostConfig ->
    ProtectedSession session ->
    PreparedClusterExposure scope planId clusterId clusterFrame ->
    IO (Either ReconcileError (ResolvedExposureSet scope planId clusterId))
reconcileExposure cfg session prepared = do
    keyed <- pure (exposureRecordKey prepared)
    case keyed of
        Left failure -> pure (storeExposureFailure "open exposure record" failure)
        Right key -> do
            observed <- readProtectedRecord session key
            case observed of
                Left failure -> pure (storeExposureFailure "read exposure record" failure)
                Right Nothing -> beginExposure cfg session key prepared
                Right (Just record) -> resumeExposure cfg session key record prepared

beginExposure :: HostConfig -> ProtectedSession session -> RecordKey -> PreparedClusterExposure scope planId clusterId clusterFrame -> IO (Either ReconcileError (ResolvedExposureSet scope planId clusterId))
beginExposure cfg session key prepared = do
    nonce <- nonceText <$> (getRandomBytes 32 :: IO ByteString.ByteString)
    let name = relayName prepared nonce
        pending = ExposurePending (exposureSpecDigest prepared) nonce name
    published <- compareAndSwapProtectedRecord session key ExpectAbsent (renderExposureRecord pending)
    case published of
        Left failure -> pure (storeExposureFailure "publish pending exposure" failure)
        Right version -> realizeExposure cfg session key version prepared pending

resumeExposure :: HostConfig -> ProtectedSession session -> RecordKey -> ProtectedRecord -> PreparedClusterExposure scope planId clusterId clusterFrame -> IO (Either ReconcileError (ResolvedExposureSet scope planId clusterId))
resumeExposure cfg session key protected prepared =
    case parseExposureRecord (protectedRecordBytes protected) of
        Left reason -> pure (exposureConflict prepared reason)
        Right pending@(ExposurePending digest nonce name)
            | digest /= exposureSpecDigest prepared || name /= relayName prepared nonce -> pure (exposureConflict prepared "the pending exposure record names another operation")
            | otherwise -> realizeExposure cfg session key (protectedRecordVersion protected) prepared pending
        Right managed@(ExposureManaged digest nonce name _ _)
            | digest /= exposureSpecDigest prepared || name /= relayName prepared nonce -> pure (exposureConflict prepared "the managed exposure record names another operation")
            | otherwise -> inspectManagedExposure cfg session prepared managed

realizeExposure :: HostConfig -> ProtectedSession session -> RecordKey -> RecordVersion -> PreparedClusterExposure scope planId clusterId clusterFrame -> ExposureRecord -> IO (Either ReconcileError (ResolvedExposureSet scope planId clusterId))
realizeExposure cfg session key version prepared (ExposurePending _ nonce name) = do
    listed <- listRelayByName cfg name
    identity <- case listed of
        Left refusal -> pure (Left refusal)
        Right Nothing -> createRelay cfg prepared nonce name
        Right (Just existing) -> pure (Right existing)
    case identity of
        Left refusal -> pure (Left refusal)
        Right relay -> do
            inspected <- inspectRelay cfg prepared nonce name relay
            case inspected of
                Left refusal -> pure (Left refusal)
                Right RelayStopped -> case listed of
                    Right (Just _) -> restartExposure cfg session prepared
                    _ -> pure (exposureFailure "create exposure relay" "the newly created relay is stopped" ReprobeBeforeRetry)
                Right observation -> do
                    let mappings = observationRecordMappings prepared observation
                        managed = ExposureManaged (exposureSpecDigest prepared) nonce name relay mappings
                    settled <- compareAndSwapProtectedRecord session key (ExpectVersion version) (renderExposureRecord managed)
                    case settled of
                        Left failure -> pure (storeExposureFailure "bind managed exposure" failure)
                        Right _ -> inspectManagedExposure cfg session prepared managed
realizeExposure _ _ _ _ prepared _ = pure (exposureConflict prepared "an impossible managed record reached pending realization")

inspectManagedExposure :: HostConfig -> ProtectedSession session -> PreparedClusterExposure scope planId clusterId clusterFrame -> ExposureRecord -> IO (Either ReconcileError (ResolvedExposureSet scope planId clusterId))
inspectManagedExposure cfg session prepared (ExposureManaged _ nonce name expectedIdentity expectedMappings) = do
    listed <- listRelayByName cfg name
    case listed of
        Left refusal -> pure (Left refusal)
        Right Nothing -> pure (exposureConflict prepared "the owned exposure relay is absent")
        Right (Just identity)
            | identity /= expectedIdentity -> pure (exposureConflict prepared ("another relay stands at the owned relay name: " <> identity))
            | otherwise -> do
                inspected <- inspectRelay cfg prepared nonce name expectedIdentity
                case inspected of
                    Left refusal -> pure (Left refusal)
                    Right RelayStopped -> restartExposure cfg session prepared
                    Right observation ->
                        pure $
                            if observationRecordMappings prepared observation /= expectedMappings
                                then exposureConflict prepared "the relay mapping set differs from its durable ownership record"
                                else resolvedSet prepared observation
inspectManagedExposure _ _ prepared _ = pure (exposureConflict prepared "a pending record cannot be opened as managed exposure")

restartExposure :: HostConfig -> ProtectedSession session -> PreparedClusterExposure scope planId clusterId clusterFrame -> IO (Either ReconcileError (ResolvedExposureSet scope planId clusterId))
restartExposure cfg session prepared = do
    released <- releaseExposure cfg session prepared
    case released of
        Left refusal -> pure (Left refusal)
        Right () -> reconcileExposure cfg session prepared

releaseExposure :: HostConfig -> ProtectedSession session -> PreparedClusterExposure scope planId clusterId clusterFrame -> IO (Either ReconcileError ())
releaseExposure cfg session prepared = case exposureRecordKey prepared of
    Left failure -> pure (storeExposureFailure "open exposure record" failure)
    Right key -> do
        readBack <- readProtectedRecord session key
        case readBack of
            Left failure -> pure (storeExposureFailure "read exposure record" failure)
            Right Nothing -> pure (Right ())
            Right (Just protected) -> case parseExposureRecord (protectedRecordBytes protected) of
                Left reason -> pure (exposureConflict prepared reason)
                Right record -> do
                    opened <- openRecordForRelease cfg prepared record
                    case opened of
                        Left refusal -> pure (Left refusal)
                        Right Nothing -> forget key protected
                        Right (Just identity) -> do
                            removed <- successfulCommand cfg (hostCommand Docker ["container", "rm", "--force", Text.unpack identity])
                            case removed of
                                Left refusal -> pure (Left refusal)
                                Right output
                                    | output /= Text.unpack identity <> "\n" -> pure (exposureFailure "remove exposure relay" "the runtime returned an unexpected removal report" ReprobeBeforeRetry)
                                    | otherwise -> do
                                        absent <- listRelayByIdentity cfg identity
                                        case absent of
                                            Left refusal -> pure (Left refusal)
                                            Right True -> pure (exposureConflict prepared "the relay identity remains after removal")
                                            Right False -> forget key protected
  where
    forget key protected = do
        deleted <- compareAndDeleteProtectedRecord session key (ExpectVersion (protectedRecordVersion protected))
        pure (either (storeExposureFailure "forget released exposure") (const (Right ())) deleted)

openRecordForRelease :: HostConfig -> PreparedClusterExposure scope planId clusterId clusterFrame -> ExposureRecord -> IO (Either ReconcileError (Maybe Text))
openRecordForRelease cfg prepared record = case record of
    ExposurePending digest nonce name
        | digest /= exposureSpecDigest prepared || name /= relayName prepared nonce -> pure (exposureConflict prepared "the pending exposure record names another operation")
        | otherwise -> do
            listed <- listRelayByName cfg name
            case listed of
                Left refusal -> pure (Left refusal)
                Right Nothing -> pure (Right Nothing)
                Right (Just identity) -> fmap (fmap (const (Just identity))) (inspectRelay cfg prepared nonce name identity)
    ExposureManaged digest nonce name identity mappings
        | digest /= exposureSpecDigest prepared || name /= relayName prepared nonce -> pure (exposureConflict prepared "the managed exposure record names another operation")
        | otherwise -> do
            named <- listRelayByName cfg name
            case named of
                Left refusal -> pure (Left refusal)
                Right (Just current)
                    | current /= identity -> pure (exposureConflict prepared "another relay stands at the owned relay name")
                    | otherwise -> verifyManaged
                Right Nothing -> do
                    present <- listRelayByIdentity cfg identity
                    case present of
                        Left refusal -> pure (Left refusal)
                        Right False -> pure (Right Nothing)
                        Right True -> verifyManaged
      where
        verifyManaged = do
            inspected <- inspectRelay cfg prepared nonce name identity
            pure $ do
                observation <- inspected
                case observation of
                    RelayStopped -> Right (Just identity)
                    _
                        | observationRecordMappings prepared observation == mappings -> Right (Just identity)
                        | otherwise -> exposureConflict prepared "the relay mappings changed before release"

createRelay :: HostConfig -> PreparedClusterExposure scope planId clusterId clusterFrame -> Text -> Text -> IO (Either ReconcileError Text)
createRelay cfg prepared nonce name = do
    outcome <- Owned.interpretClusterCommand cfg (hostCommand Docker arguments)
    pure $ case outcome of
        Right run | capturedExit run == ExitSuccess -> exactIdentityLine "create exposure relay" (capturedStdout run)
        Right run -> exposureFailure "create exposure relay" (Text.pack (show (capturedExit run) <> ": " <> capturedStderr run)) ReprobeBeforeRetry
        Left reason -> exposureFailure "create exposure relay" (Text.pack reason) ReprobeBeforeRetry
  where
    arguments =
        ["container", "run", "--detach", "--quiet", "--name", Text.unpack name]
            <> concatMap (\(key, value) -> ["--label", Text.unpack key <> "=" <> Text.unpack value]) (relayLabels prepared nonce)
            <> ["--network", "kind"]
            <> concatMap (\(_, listener, _) -> ["--publish", "127.0.0.1::" <> show listener <> "/tcp"]) (intentBindings prepared)
            <> [Text.unpack (preparedExposureImage prepared), exposureRelayMarker]
            <> concatMap renderIntent (intentBindings prepared)
    renderIntent (intent, listener, _) =
        [ Text.unpack (exposureIntentService intent)
        , show listener
        , Text.unpack (exposureIntentTargetHost intent)
        , show (portNumber (exposureIntentTargetPort intent))
        ]

inspectRelay :: HostConfig -> PreparedClusterExposure scope planId clusterId clusterFrame -> Text -> Text -> Text -> IO (Either ReconcileError RelayObservation)
inspectRelay cfg prepared nonce expectedName expectedIdentity = do
    outcome <- successfulCommand cfg (hostCommand Docker ["inspect", "--format", relayInspectionTemplate, Text.unpack expectedIdentity])
    pure $ outcome >>= classifyRelayInspection prepared nonce expectedName expectedIdentity

relayInspectionTemplate :: String
relayInspectionTemplate = intercalate "{{\"\\n\"}}" ["{{.Id}}", "{{.Name}}", label "owner", label "cluster", label "generation", label "operation", label "spec", "{{.State.Running}}", "{{json .NetworkSettings.Ports}}"]
  where
    label name = "{{index .Config.Labels \"io.hostbootstrap." <> name <> "\"}}"

classifyRelayInspection :: PreparedClusterExposure scope planId clusterId clusterFrame -> Text -> Text -> Text -> String -> Either ReconcileError RelayObservation
classifyRelayInspection prepared nonce expectedName expectedIdentity output = case lines output of
    [identity, rawName, owner, cluster, generation, operation, spec, running, ports]
        | Text.pack identity /= expectedIdentity -> exposureConflict prepared "the inspected relay identity changed"
        | Text.pack rawName /= "/" <> expectedName -> exposureConflict prepared "the inspected relay name changed"
        | Text.pack owner /= ownerDigest prepared -> exposureConflict prepared "the inspected relay owner changed"
        | Text.pack cluster /= preparedExposureKey prepared -> exposureConflict prepared "the inspected relay cluster changed"
        | readMaybe generation /= Just (preparedExposureGeneration prepared) -> exposureConflict prepared "the inspected relay generation changed"
        | Text.pack operation /= nonce -> exposureConflict prepared "the inspected relay operation changed"
        | Text.pack spec /= exposureSpecDigest prepared -> exposureConflict prepared "the inspected relay specification changed"
        | running == "false" && emptyRelayPorts ports -> Right RelayStopped
        | running /= "true" -> exposureConflict prepared "the inspected relay running state or stopped bindings are malformed"
        | otherwise -> do
            mappings <- parsePortBindings prepared (TextEncoding.encodeUtf8 (Text.pack ports))
            Right (RelayObservation expectedIdentity expectedName (Text.pack owner) (Text.pack cluster) (preparedExposureGeneration prepared) nonce (Text.pack spec) mappings)
    _ -> exposureFailure "inspect exposure relay" "the runtime returned malformed relay metadata" ReprobeBeforeRetry

parsePortBindings :: PreparedClusterExposure scope planId clusterId clusterFrame -> ByteString.ByteString -> Either ReconcileError [(Int, Text, Int)]
parsePortBindings prepared raw = case eitherDecodeStrict' raw of
    Left _ -> exposureFailure "inspect exposure relay" "the runtime returned malformed port JSON" ReprobeBeforeRetry
    Right (Object ports) ->
        let published = nonNullPortBindings ports
         in if AesonKeyMap.size published /= length expected
                then exposureConflict prepared "the runtime returned a missing or additional relay mapping"
                else traverse (parseOne published) expected
    Right _ -> exposureFailure "inspect exposure relay" "the runtime returned a non-object port mapping" ReprobeBeforeRetry
  where
    expected = [(listener, exposureIntentService intent) | (intent, listener, _) <- intentBindings prepared]
    parseOne ports (listener, _) = case AesonKeyMap.lookup (AesonKey.fromString (show listener <> "/tcp")) ports of
        Just (Array bindings)
            | [Object binding] <- toList bindings
            , Just (String address) <- AesonKeyMap.lookup "HostIp" binding
            , Just (String portText) <- AesonKeyMap.lookup "HostPort" binding
            , Just hostPort <- readMaybe (Text.unpack portText)
            , address == "127.0.0.1"
            , isJust (mkPort hostPort) ->
                Right (listener, address, hostPort)
        _ -> exposureConflict prepared "the runtime returned a wildcard, duplicate, absent, or malformed relay binding"

nonNullPortBindings :: AesonKeyMap.KeyMap Value -> AesonKeyMap.KeyMap Value
nonNullPortBindings = AesonKeyMap.filter (/= Null)

emptyRelayPorts :: String -> Bool
emptyRelayPorts raw = case eitherDecodeStrict' (TextEncoding.encodeUtf8 (Text.pack raw)) of
    Right (Object ports) -> AesonKeyMap.null (nonNullPortBindings ports)
    _ -> False

listRelayByName :: HostConfig -> Text -> IO (Either ReconcileError (Maybe Text))
listRelayByName cfg name = do
    outcome <- successfulCommand cfg (hostCommand Docker ["container", "ls", "--all", "--quiet", "--no-trunc", "--filter", "name=^/" <> Text.unpack name <> "$"])
    pure $ outcome >>= optionalIdentityLines "find exposure relay"

listRelayByIdentity :: HostConfig -> Text -> IO (Either ReconcileError Bool)
listRelayByIdentity cfg identity = do
    outcome <- successfulCommand cfg (hostCommand Docker ["container", "ls", "--all", "--quiet", "--no-trunc", "--filter", "id=" <> Text.unpack identity])
    pure $ do
        found <- outcome >>= optionalIdentityLines "find exposure relay identity"
        case found of
            Nothing -> Right False
            Just exact
                | exact == identity -> Right True
                | otherwise -> exposureFailure "find exposure relay identity" "the runtime returned another identity" ReprobeBeforeRetry

optionalIdentityLines :: Text -> String -> Either ReconcileError (Maybe Text)
optionalIdentityLines _ "" = Right Nothing
optionalIdentityLines operation output = Just <$> exactIdentityLine operation output

exactIdentityLine :: Text -> String -> Either ReconcileError Text
exactIdentityLine operation output = case lines output of
    [identity]
        | length identity == 64 && all lowerHex identity && output == identity <> "\n" -> Right (Text.pack identity)
    _ -> exposureFailure operation "the runtime returned a malformed or ambiguous container identity" ReprobeBeforeRetry

successfulCommand :: HostConfig -> HostCommand -> IO (Either ReconcileError String)
successfulCommand cfg command = do
    outcome <- successfulRun <$> Owned.interpretClusterCommand cfg command
    pure (either (\reason -> exposureFailure "run exposure runtime command" reason ReprobeBeforeRetry) Right outcome)

resolvedSet ::
    forall scope planId clusterId clusterFrame.
    PreparedClusterExposure scope planId clusterId clusterFrame ->
    RelayObservation ->
    Either ReconcileError (ResolvedExposureSet scope planId clusterId)
resolvedSet _ RelayStopped = exposureFailure "resolve exposure relay" "the owned exposure relay is stopped" ReprobeBeforeRetry
resolvedSet prepared observation@(RelayObservation relay _ _ _ generation operation _ _) =
    case preparedExposureNetwork prepared of
        ExposureNetwork scope -> ResolvedExposureSet scope <$> traverse (resolve scope) (intentBindings prepared)
  where
    resolve :: ScopeName network -> (ExposureIntent, Int, Text) -> Either ReconcileError (ResolvedExposure network scope planId clusterId ())
    resolve scope (intent, listener, _) = case lookup listener (observationPorts observation) of
        Just hostPort
            | Just admittedHost <- mkPort hostPort ->
                Right
                    ( ResolvedExposure
                        scope
                        (exposureIntentService intent)
                        admittedHost
                        (exposureIntentTargetHost intent)
                        (exposureIntentTargetPort intent)
                        (RuntimeIdentity (RelayIdentity relay) (ClusterGeneration generation) (OwnershipOperation operation))
                    )
            | otherwise -> exposureConflict prepared "an inspected mapping names a port outside the admitted range"
        Nothing -> exposureConflict prepared "an inspected mapping has no matching semantic service"

observationPorts :: RelayObservation -> [(Int, Int)]
observationPorts RelayStopped = []
observationPorts (RelayObservation _ _ _ _ _ _ _ mappings) = [(listener, hostPort) | (listener, _, hostPort) <- mappings]

observationRecordMappings :: PreparedClusterExposure scope planId clusterId clusterFrame -> RelayObservation -> [(Text, Int, Int)]
observationRecordMappings prepared observation =
    [ (service, listener, hostPort)
    | (listener, service) <- [(listener, name) | (listener, name) <- expected]
    , Just hostPort <- [lookup listener (observationPorts observation)]
    ]
  where
    expected = [(listener, exposureIntentService intent) | (intent, listener, _) <- intentBindings prepared]

intentBindings :: PreparedClusterExposure scope planId clusterId clusterFrame -> [(ExposureIntent, Int, Text)]
intentBindings prepared =
    [ (intent, exposureRelayPortBase + offset, exposureIntentService intent)
    | (offset, intent) <- zip [0 ..] (preparedExposureIntents prepared)
    ]

exposureTarget :: PreparedClusterExposure scope planId clusterId clusterFrame -> Either ReconcileError ClusterCallTarget
exposureTarget prepared =
    clusterCallTarget
        (preparedExposureClusterName prepared)
        (preparedExposureStateDirectory prepared)
        (preparedExposureNodeNames prepared)
        Nothing
        Nothing
        (preparedExposureOwner prepared)

exposureRecordKey :: PreparedClusterExposure scope planId clusterId clusterFrame -> Either ProtectedError RecordKey
exposureRecordKey = Owned.clusterExposureRecordKey . preparedExposureClusterName

renderExposureRecord :: ExposureRecord -> ByteString.ByteString
renderExposureRecord = TextEncoding.encodeUtf8 . Text.pack . show

parseExposureRecord :: ByteString.ByteString -> Either Text ExposureRecord
parseExposureRecord bytes = case TextEncoding.decodeUtf8' bytes of
    Left _ -> Left "the exposure ownership record is not UTF-8"
    Right raw -> case readMaybe (Text.unpack raw) of
        Just record | renderExposureRecord record == bytes -> Right record
        _ -> Left "the exposure ownership record is not canonical"

exposureSpecDigest :: PreparedClusterExposure scope planId clusterId clusterFrame -> Text
exposureSpecDigest prepared = digestText (Text.intercalate "\NUL" fields)
  where
    fields =
        [ "hostbootstrap/exposure/v1"
        , preparedExposureKey prepared
        , Text.pack (show (preparedExposureGeneration prepared))
        , preparedExposureClusterIdentity prepared
        , ownerDigest prepared
        , preparedExposureImage prepared
        ]
            <> concatMap intentFields (preparedExposureIntents prepared)
    intentFields intent =
        [ exposureIntentService intent
        , "tcp"
        , exposureIntentTargetHost intent
        , Text.pack (show (portNumber (exposureIntentTargetPort intent)))
        ]

ownerDigest :: PreparedClusterExposure scope planId clusterId clusterFrame -> Text
ownerDigest = digestText . preparedExposureOwner

relayLabels :: PreparedClusterExposure scope planId clusterId clusterFrame -> Text -> [(Text, Text)]
relayLabels prepared nonce =
    [ ("io.hostbootstrap.owner", ownerDigest prepared)
    , ("io.hostbootstrap.cluster", preparedExposureKey prepared)
    , ("io.hostbootstrap.generation", Text.pack (show (preparedExposureGeneration prepared)))
    , ("io.hostbootstrap.operation", nonce)
    , ("io.hostbootstrap.spec", exposureSpecDigest prepared)
    ]

relayName :: PreparedClusterExposure scope planId clusterId clusterFrame -> Text -> Text
relayName prepared nonce = "hostbootstrap-exposure-" <> Text.take 32 (digestText (exposureSpecDigest prepared <> nonce))

nonceText :: ByteString.ByteString -> Text
nonceText = TextEncoding.decodeUtf8 . convertToBase Base16

digestText :: Text -> Text
digestText = Text.pack . show . (hash :: ByteString.ByteString -> Digest SHA256) . TextEncoding.encodeUtf8

immutableImage :: Text -> Bool
immutableImage image = repositoryDigest || imageId
  where
    repositoryDigest = case Text.splitOn "@sha256:" image of
        [name, digest] -> validImageName name && validDigest digest
        _ -> False
    imageId = maybe False validDigest (Text.stripPrefix "sha256:" image)
    validDigest digest = Text.length digest == 64 && Text.all lowerHex digest

-- The Docker reference grammar admits an optional registry and tag before a digest.
-- A path is bounded independently of its registry and never starts with an option.
validImageName :: Text -> Bool
validImageName named = case reverse (Text.splitOn "/" named) of
    final : prefix ->
        let (base, suffix) = Text.breakOn ":" final
            components = reverse prefix <> [base]
            tagged = Text.null suffix || validImageTag (Text.drop 1 suffix)
         in tagged
                && ( validImagePath components || case components of
                        registry : remaining@(_ : _) -> validImageDomain registry && validImagePath remaining
                        _ -> False
                   )
    [] -> False

validImagePath :: [Text] -> Bool
validImagePath components =
    not (null components)
        && Text.length (Text.intercalate "/" components) <= 255
        && all validImageComponent components

validImageComponent :: Text -> Bool
validImageComponent = word
  where
    word value =
        let (letters, remaining) = Text.span imageLowerNum value
         in not (Text.null letters) && separator remaining
    separator remaining = case Text.uncons remaining of
        Nothing -> True
        Just ('.', rest) -> word rest
        Just ('_', rest) -> word (maybe rest id (Text.stripPrefix "_" rest))
        Just ('-', rest) -> word (Text.dropWhile (== '-') rest)
        _ -> False

validImageTag :: Text -> Bool
validImageTag tag =
    Text.length tag <= 128 && case Text.uncons tag of
        Just (initialCharacter, _) ->
            (imageAlphaNum initialCharacter || initialCharacter == '_')
                && Text.all (\c -> imageAlphaNum c || elem c ['_', '.', '-']) tag
        Nothing -> False

validImageDomain :: Text -> Bool
validImageDomain domain = case Text.stripPrefix "[" domain of
    Just rest ->
        let (address, ending) = Text.breakOn "]" rest
         in not (Text.null address)
                && Text.all ipv6Character address
                && maybe False portSuffix (Text.stripPrefix "]" ending)
    Nothing ->
        let (host, port) = Text.breakOn ":" domain
         in all label (Text.splitOn "." host) && portSuffix port
  where
    ipv6Character c = lowerHex c || c >= 'A' && c <= 'F' || c == ':'
    portSuffix suffix
        | Text.null suffix = True
        | otherwise = case Text.stripPrefix ":" suffix of
            Just port -> not (Text.null port) && Text.all imageDigit port
            Nothing -> False
    label value = case (Text.uncons value, Text.unsnoc value) of
        (Just (initialCharacter, _), Just (_, lastCharacter)) ->
            imageAlphaNum initialCharacter
                && imageAlphaNum lastCharacter
                && Text.all (\c -> imageAlphaNum c || c == '-') value
        _ -> False

imageLowerNum :: Char -> Bool
imageLowerNum c = imageDigit c || c >= 'a' && c <= 'z'

imageAlphaNum :: Char -> Bool
imageAlphaNum c = imageLowerNum c || c >= 'A' && c <= 'Z'

imageDigit :: Char -> Bool
imageDigit c = c >= '0' && c <= '9'

validManagedExposureRecord :: Text -> Text -> Text -> Text -> [(Text, Int, Int)] -> Bool
validManagedExposureRecord digest nonce name identity mappings =
    validDigest digest
        && validDigest nonce
        && name == "hostbootstrap-exposure-" <> Text.take 32 (digestText (digest <> nonce))
        && validDigest identity
        && not (null mappings)
        && length mappings <= maxExposureCount
        && all validMapping mappings
        && distinct [listener | (_, listener, _) <- mappings]
  where
    validDigest value = Text.length value == 64 && Text.all lowerHex value
    validMapping (service, listener, hostPort) =
        validExposureService service && isJust (mkPort listener) && isJust (mkPort hostPort)

lowerHex :: Char -> Bool
lowerHex character = isDigit character || character >= 'a' && character <= 'f'

distinct :: (Eq value) => [value] -> Bool
distinct [] = True
distinct (value : values) = value `notElem` values && distinct values

maxExposureCount, exposureRelayPortBase :: Int
maxExposureCount = 128
exposureRelayPortBase = 20000

exposureFailure :: Text -> Text -> RecoveryDisposition -> Either ReconcileError value
exposureFailure operation reason disposition = Left (Failure (FailureDetail operation reason disposition))

exposureConflict :: PreparedClusterExposure scope planId clusterId clusterFrame -> Text -> Either ReconcileError value
exposureConflict prepared reason =
    Left (Conflict (ConflictDetail (preparedExposureKey prepared) (exposureSpecDigest prepared) "changed runtime exposure" reason))

storeExposureFailure :: Text -> ProtectedError -> Either ReconcileError value
storeExposureFailure operation = (\reason -> Left (Failure (FailureDetail operation reason ReprobeBeforeRetry))) . protectedErrorMessage
