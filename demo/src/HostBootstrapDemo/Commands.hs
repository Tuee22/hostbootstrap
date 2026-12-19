{-# LANGUAGE DataKinds #-}
{-# LANGUAGE DeriveAnyClass #-}
{-# LANGUAGE DeriveGeneric #-}
{-# LANGUAGE EmptyDataDecls #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TupleSections #-}
{-# LANGUAGE TypeApplications #-}
{-# LANGUAGE TypeFamilies #-}

{- | The hostbootstrap-demo project extension streams.

The command surface is **fixed** (development_plan_standards § P): the demo adds
**no** verbs. @hostbootstrap-core@ is a library of composable tools, so the demo
extends the core only through the parallel extension streams threaded into its
@ProjectSpec@ (@app/Main.hs@):

  * the **lift chain** — 'demoChain' the core @project up@ interprets
    recursively (§ Y). Each frame's descent is declared on the plan node that
    owns the boundary ('descendsVia'), so the announced handoff and the child
    config crossing it are one value (§ W). Each node that acquires a resource
    also declares the effect that releases it ('reversedBy'), so @project down@
    and @project destroy@ are two verb-indexed projections of that same plan
    rather than a hook beside it;
  * the **schema-gen registry** — @context render@ / @context schema@ receive
    'demoArtifacts' (registry concatenation, § T);
  * the **test suite** — 'demoTestSuite' supplies assertions over the live stack
    the command boundary creates and destroys from one exact Harness-scoped
    project plan (the suite owns no lifecycle path, § W);
  * the **service registry** — 'demoServices' binds each leaf-context role to
    its typed role-field projection, reflected wire codec, and handler.

The former @incus@ / @vm@ provider verbs are dissolved: their IO is retained as
the chain-step library functions 'runVmEnsure' / 'runVmUp' / 'runVmBootstrap'
the metal chain interprets. The former @web@ verb is
dissolved too: @web serve@ → the typed @web@ registry definition, @web bridge@ → the
build-image step ('runVmBootstrap' generates the PureScript bridge before the
image build). On Apple Silicon the demo VM is a Lima VM; on Linux it is native
Incus.
-}
module HostBootstrapDemo.Commands (
    dependencyLifetime,
    trySynchronous,
    demoChain,
    demoChainFor,
    demoForwardChildPlan,
    admitDemoVmProviderDescription,
    demoShareProbeDescription,
    admitDemoShareDescription,
    demoAliasProbeDescription,
    admitDemoAliasDescription,
    admitDemoDirectProviderDescription,
    containerPlan,
    declaredChartStep,
    demoClusterObjectDescription,
    demoTestFrameContext,
    demoAssertionDurableRoot,
    demoProviderReverse,
    demoProviderReachAdmission,
    demoProviderReachSteps,
    demoProviderStopOutcome,
    preflightDemoLifecycleHost,
    demoVMHandles,
    limaListReportsRunning,
    providerExistenceDecision,
    demoArtifacts,
    directImageBuildArgs,
    ignoredBuildEntry,
    demoCases,
    absoluteHostAcceleratorDaemonExePath,
    hostAcceleratorDaemonArgs,
    hostAcceleratorDaemonLaunch,
    renderRetainedDaemonOutput,
    hostAcceleratorDaemonPowerShellScript,
    hostClusterStateDirectory,
    hostAcceleratorSubstrate,
    HostDaemonPidFile (..),
    HostDaemonStopFacts (..),
    HostDaemonStopStep (..),
    hostDaemonStopStep,
    hostDaemonScanMatches,
    hostDaemonIdentityMatches,
    readHostAcceleratorDaemonPid,
    HostTeardownRefusal (..),
    harnessHostArtifactsRefusal,
    verifyHarnessHostArtifacts,
    acceleratorDaemonManifest,
    acceleratorHelmValuesForContext,
    chartValues,
    VmBuildGuest (..),
    withVmBuildGuest,
    DemoDurableBind (..),
    GuestDescriptorRoot (..),
    ChildDurableSource (..),
    demoDeployImage,
    guestProfileDataPath,
    renderActivationConfig,
    renderServiceConfigForContext,
    serviceConfigMapManifest,
    validateAcceleratorReplicaCount,
    demoBaseImageFor,
    demoImageBuildBinding,
    demoImageBuildConfig,
    pushDiagnosticProbes,
    shareReadinessLeaves,
    shareFilesystemArgs,
    shareFilesystemVerdict,
    shareProbeRoutes,
    GuestStep,
    vmKeyInstallCommands,
    vmProviderWitnessSteps,
    vmConfigDeliverySteps,
    vmBuildContextCommands,
    vmBuilderContextCommands,
    vmSourceExtractCommands,
    vmSourceCompletenessArgs,
    sha256sumDigest,
    networkCloudInitArgs,
    networkDnsArgs,
    dockerInfoArgs,
    discardCorruptImageCommands,
    exportedProjectImageStatArgv,
    exportedProjectImageVerdict,
    exportedProjectImageHelpArgv,
    projectImageArchiveProbeArgv,
    projectImageBuildArgv,
    publishedBasePullArgv,
    trimGuestOutput,
    demoImageBuildSpecDigest,
    demoTestSafetyWith,
    dockerBuildArgsWithVerificationKey,
    clusterReadinessProbeResult,
    nvidiaAllocatableProbeResult,
    directClusterPresence,
    renderDirectProviderWallDecision,
    directContainerCandidates,
    directContainerMountObservation,
    directContainerMountSources,
    directDurableMountSource,
    directHarnessDataRootPermissionArgs,
    guestShareRestoreCommand,
    DurableReadbackProbes (..),
    durableReadbackProbes,
    durableReadbackDiagnostics,
    durableMarker,
    closeE2E,
    e2eRunnerArgs,
    e2eVerdict,
    registryRestartArgs,
    registryRolloutArgs,
    registryPodUidArgs,
    registryRestartVerdict,
    registryManifestUrl,
    registryTagsUrl,
    registryManifestProbeArgs,
    registryTagsProbeArgs,
    registryManifestDigest,
    registryTagList,
    registryPullVerdict,
    registryPullContinuity,
    pushedDigestOf,
    repeatedPushVerdict,
    demoImageRepository,
    demoImageTag,
    clusterServiceProbeResult,
    tarExitIsFatal,
    installDockerCommands,
    wsl2ImageStoreVerdict,
    demoDirectDataRootReverse,
    repoRootOfProjectRoot,
    demoServices,
    demoServicesFor,
    WebRoleFields (..),
    webRoleBackends,
    acceleratorRoleBackends,
    AcceleratorLaunch (..),
    clusterAcceleratorReadyFile,
    demoTestSuite,
    demoRegistryPlan,
    demoDockerResourceKey,
    demoRegistryResourceKey,
    registryConfigYaml,
    registryEndpoint,
    demoObjectStoreEndpoint,
    objectStoreClusterEndpoint,
    responseStatus,
    withDigestQuery,
    withWsl2SwapStorage,
    uploadSessionUrl,
    canaryBlobDigest,
    canaryBlobPayload,
    isTransientPushError,
    demoVM,
    demoLimaVM,
    demoManagedVMName,
    demoGuardPrefix,
    demoDirectParentJoin,
    foldDemoOperationRole,
    clusterDependencyAdmission,
)
where

import Control.Concurrent (threadDelay)
import Control.Concurrent.MVar (modifyMVar, modifyMVar_, newMVar, readMVar)
import Control.Exception (Exception, IOException, SomeAsyncException, SomeException, displayException, finally, fromException, mask, onException, throwIO, try)
import Control.Monad (join, unless, void, when)
import Control.Monad.IO.Class (liftIO)
import Control.Monad.Trans.Except (ExceptT (..), runExceptT, throwE)
import qualified Crypto.Hash as Hash
import Crypto.Random (getRandomBytes)
import qualified Data.Aeson as Aeson
import qualified Data.Aeson.KeyMap as KeyMap
import Data.Bifunctor (first)
import qualified Data.ByteString as BS
import qualified Data.ByteString.Char8 as BSC
import Data.Char (isDigit, isHexDigit, isSpace, toLower)
import qualified Data.Foldable as Foldable
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.List (dropWhileEnd, find, intercalate, isInfixOf, isPrefixOf, isSuffixOf, tails)
import qualified Data.List.NonEmpty as NonEmpty
import Data.Maybe (fromMaybe, isJust, listToMaybe)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TextEncoding
import qualified Data.Text.IO as TIO
import Data.Word (Word64)
import Dhall (FromDhall, ToDhall)
import qualified Dhall
import GHC.Generics (Generic)
import HostBootstrap.Activation (
    ActivationManifestInput (..),
    activationErrorMessage,
    activationManifest,
    activationSecretDigestFromBytes,
    activationVerificationKeyBytes,
    activationVerificationKeyFromBytes,
    adoptRelayedActivationGrant,
    renderActivationManifest,
 )
import HostBootstrap.Build (
    BuildBinding (..),
    BuildChannel (..),
    buildConfigDigestFromText,
    buildErrorMessage,
    buildFrameNameFromText,
    buildIdentifierFromText,
    buildProjectNameFromText,
    buildSigningVerificationKey,
    buildSourceDigestFromText,
    buildSpecDigestFromText,
    buildVerificationKeyBytes,
    builderDigestFromText,
    coordinatorDigestFromText,
    installedBuildSigningKey,
    measureBinaryDigest,
    measureSourceDigest,
    renderBuildChannel,
    signBuildGrant,
    withBuildCoordinator,
 )
import HostBootstrap.CLI (ChildFrameId (ChildFrameId), ParentFrameId (ParentFrameId))
import HostBootstrap.Cluster.Backend (
    ResolvedExposure,
    discoverStrongClusterBackend,
    registerClusterRuntimeDependencyPackage,
    runChartWorkloadCall,
    runClusterCordonCall,
    runClusterReadinessCall,
    runClusterReconcileCall,
    withFreshClusterRuntimeDependency,
    withPreparedActivatedChartWorkload,
    withPreparedClusterExposure,
    withPreparedReadyRegistryDeployment,
    withResolvedExposure,
 )
import HostBootstrap.Cluster.Budget (clusterBudgetPlanWorkloadDigest, clusterBudgetPlanWorkloadKey, withExecutionClusterBudget, withProviderKeyForBackend)
import HostBootstrap.Cluster.Cordon (
    budgetCpu,
    budgetFromResources,
    budgetMemoryBytes,
    budgetStorageBytes,
    gibibytes,
    preflightHostBudget,
    renderQuantityError,
    resolveHostCapacity,
 )
import HostBootstrap.Cluster.Lifecycle (
    AcceleratorDaemonPlacement (InClusterDaemon),
    AcceleratorIngressPlan,
    ClusterDriver (KindDriver, NvkindDriver),
    ClusterPlan (..),
    ClusterProfile (Production),
    NvidiaDevicePluginOps (..),
    acceleratorIngressPlan,
    clusterKubeconfigPath,
    clusterNodeNames,
    clusterProfileRunKey,
    ensureNvidiaDevicePluginWith,
    ingressNodePort,
    ingressServicePort,
    ingressServiceType,
    nvidiaAllocatableProbeArgs,
    nvidiaAllocatableReady,
    nvidiaDevicePluginHelmArgs,
    nvidiaDevicePluginReadyArgs,
    nvidiaRuntimeClassObserved,
    nvidiaRuntimeClassProbeArgs,
    nvidiaRuntimeProbeArgs,
    nvidiaRuntimeProbeReady,
    planOwnedClusterConfigBytes,
    planOwnedClusterConfigExposureIntents,
    planOwnedRenderedConfigPath,
    profileDataPath,
    profileDataSegments,
    resolvePlan,
    resolvePlanWithDriver,
    withExecutionOwnedCluster,
 )
import HostBootstrap.Cluster.Reconcile (
    ClusterReadiness,
    ClusterReadinessResultView (..),
    carryClusterReconcileSettlement,
    clusterReadinessResultView,
    settleClusterCordon,
    settleClusterReadiness,
    settleClusterReconcile,
    withClusterReconcileSettlement,
    withPreparedClusterCordon,
    withPreparedClusterReconcile,
 )
import HostBootstrap.Cluster.Shipped (observeShippedClusterExposure, observeShippedClusterExposureAt)
import HostBootstrap.Cluster.Workload.Binding (withMatchingChartWorkloadDeclaration)
import HostBootstrap.Config.Class (ProjectCfg (withProductionProjectCodec), decodeProjectCodecWithSettings, projectCodecSpecDigest)
import HostBootstrap.Config.Fields (inspectLocalContext, localCurrentFrame, renderValidatedServiceRequest, roleParamsValue)
import HostBootstrap.Config.Schema (projectConfigSnapshotHash, projectConfigSnapshotHashBytes, renderProjectConfigSnapshotLog, siblingProjectConfigPath, writeProjectConfigFile)
import HostBootstrap.Config.Vocab (Mount (..), PodResources (..))
import qualified HostBootstrap.Context as Context
import HostBootstrap.Detached (
    DetachedLaunch,
    awaitDetachedChild,
    detachedChildOutput,
    detachedChildPid,
    detachedLaunch,
    liftDetachedIO,
    mkDetachedOutputSink,
    mkDetachedWorkingDirectory,
    onDetachedException,
    renderDetachedLaunchError,
    terminateDetachedChild,
    tryDetachedIO,
    withDetachedChild,
 )
import HostBootstrap.Dhall.Gen (CodecWitness, ConfigArtifact, artifactOf, autoCodecWitness, requireCodecWitness)
import HostBootstrap.DockerDaemon (
    DockerDaemonObservation (..),
    dockerDaemonReport,
    dockerDaemonResourceAdapter,
    dockerDaemonServiceArgs,
    parseDockerDaemonObservation,
    settleDockerDaemon,
 )
import HostBootstrap.Effect (
    CapturedRun (capturedExit, capturedStderr, capturedStdout),
    EffectEnvironment (..),
    EffectFailure,
    EffectFailurePolicy (BestEffort, FailFast),
    interpretHostEffects,
    powerShellQuoteArg,
    renderEffectFailure,
    renderRunFailure,
    runCaptured,
 )
import HostBootstrap.Ensure (runEnsure, runTool, runToolWithStdin, toolPresent)
import qualified HostBootstrap.Ensure.Cuda as EnsureCuda
import qualified HostBootstrap.Ensure.Docker as EnsureDocker
import HostBootstrap.Ensure.GuestBootstrap (
    GuestStepOutcome (GuestStepInstalled, GuestStepSatisfied),
    PinnedToolchain (PinnedToolchain),
    mkGuestBootstrapTarget,
    mkGuestBootstrapperExe,
    mkGuestBuiltBinary,
    mkGuestInstalledBinary,
    mkGuestPath,
    mkGuestProjectDir,
    mkGuestSourceRoot,
    mkGuestToolchainHome,
    runGuestBootstrap,
    stepLabel,
 )
import qualified HostBootstrap.Ensure.Incus as Incus
import qualified HostBootstrap.Ensure.Lima as EnsureLima
import qualified HostBootstrap.Ensure.Wsl2 as EnsureWsl2
import HostBootstrap.Handoff (childConfigDigest, installedVerificationKey, verificationKeyBytes)
import HostBootstrap.Harness (
    AssertionPhase (..),
    AssertionVerdict (..),
    Case (..),
    CaseId,
    CaseLifecycle (..),
    LifecycleFailure (..),
    SafetyRefusal (..),
    TestSuite (..),
    VariantId,
    caseIdText,
    mkCaseId,
    testSafetyPreconditions,
    variantIdText,
 )
import HostBootstrap.HostConfig (HostConfig (..), buildHostConfig)
import HostBootstrap.HostTool (HostTool (Cabal, Docker, Helm, Kill, Kind, Kubectl, Lima, Mc, PowerShell, Ps, Tar, Wsl), mkAbsExe, toolCommandName)
import HostBootstrap.Incus (IncusVM (..))
import HostBootstrap.Lifecycle.Execution (
    StepExecution,
    stepExecutionConfigDigest,
    stepExecutionDependencyKeys,
    stepExecutionFrame,
    stepExecutionHostConfig,
    stepExecutionOperationKey,
    stepExecutionPlanDigest,
    stepExecutionPreparedGate,
    stepExecutionSignActivationManifest,
 )
import HostBootstrap.Lifecycle.Prepared (PreparedGate, preparedGateJournalVersion)
import HostBootstrap.Lift (ConfigDelivery (..), ContainerLift (..), ContainerPlacement (..), InVMSelfPath (InVMSelfPath), LiftContext, LiftLayer (ViaContainer), LiftLeaf (..), SelfRef, blobHeadLeaf, blobUploadFinishLeaf, blobUploadPatchLeaf, blobUploadSessionLeaf, canonicalHostMount, currentSelfRef, emptyVMStack, inContainer, liftLayers, liftLeaf, localContext, reachLeaf)
import HostBootstrap.Lima (LimaVM (..), statusVMArgs)
import HostBootstrap.Network (
    Endpoint,
    Exposure,
    NetworkError,
    NetworkScope (ClusterOnly),
    clusterOnlyEndpoint,
    endpointAuthority,
    exposureEndpoint,
    networkClientForEndpoint,
    resolvedLocalExposure,
 )
import HostBootstrap.Ownership.Shipped (
    ShippedAct (ShipGiveBackSymbolicLink),
    ShippedOutcome (ShippedObjectGivenBack),
    shipOwnedTransaction,
 )
import HostBootstrap.ProjectPlan (
    PlannedResourceKind (ClusterResourceKind, DockerResourceKind, DurableShareResourceKind, ProviderResourceKind, RegistryResourceKind),
 )
import HostBootstrap.ProjectRoot (
    CanonicalHostPath,
    CanonicalProjectRoot,
    canonicalHostSubPath,
    canonicalProjectRootPath,
 )
import HostBootstrap.Protected (
    Expectation (ExpectAbsent, ExpectVersion),
    ProtectedError,
    ProtectedRecord (protectedRecordVersion),
    ProtectedSession,
    ProtectedStore,
    RecordKey,
    compareAndDeleteProtectedRecord,
    compareAndSwapProtectedRecord,
    mkRecordKey,
    openProtectedStore,
    protectedErrorMessage,
    readProtectedRecord,
    tryProtectedEntry,
    withProtectedEntry,
 )
import HostBootstrap.Readiness (
    BackendProbeKey (DockerDaemonProbe, RegistryServingProbe),
    BackendReady,
    DockerDaemonReady,
    ObservedReady,
    PollPolicy,
    ProbeConflict (ProbeConflict),
    ProbeFailure (..),
    ProbeResult (..),
    Ready,
    RegistryReady,
    awaitManagedPlanReady,
    awaitObservedReady,
    awaitObservedReadyWith,
    dockerPoll,
    networkPoll,
    nodePoll,
    pollUntilReady,
    pollUntilReadyWith,
    pushPoll,
    reachPoll,
    renderPollError,
    rolloutPoll,
    vmBootPoll,
    withAttempts,
    withPlanProbe,
 )
import HostBootstrap.Reconcile (
    ClusterResource,
    ConflictDetail (conflictExpected, conflictObserved, conflictRemedy),
    DockerResource,
    FailureDetail (FailureDetail),
    Managed,
    PlannedResource,
    Provisioned,
    ReconcileError (Conflict, Failure),
    RecoveryDisposition (DoNotRetry),
    RegistryResource,
    ResourceHandle,
    carryManagedResourceSettlement,
    pendingReconcileEffects,
    resourceHandleObservationVersion,
    withCarriedManagedResourceOfKind,
    withNodeChartWorkloadResource,
    withNodeObservedResource,
    withNodeResourceOfKind,
    withPreparedDockerDaemon,
    withReconcileResult,
 )
import qualified HostBootstrap.Reconcile as Reconcile
import HostBootstrap.Registry (
    RegistryAuth,
    RegistryDockerOperation (RegistryDockerBuild, RegistryDockerPull),
    discoverHostRegistryAuth,
    registryDockerInVM,
 )
import HostBootstrap.Registry.Deployment (
    RegistryDeploymentObservation (..),
    parseRegistryDeploymentObservation,
    registryDeploymentGeneration,
    registryDeploymentNotFound,
    registryDeploymentStatusJsonPath,
    registryServingReport,
    settleRegistryDeployment,
 )
import HostBootstrap.RegistryPlan (
    BlobProbe (BlobHeadProbe),
    ReadyBlobRoute,
    RegistryPlan,
    RegistryPlanError,
    blobRouteObservation,
    hostServedRegistryPlan,
    readyBlobRouteFor,
    registryPlanEndpoint,
    renderStorageRedirect,
    renderStorageStoreEndpoint,
    settleBlobRoute,
 )
import HostBootstrap.RoleLifecycle (
    DeclaredEffects (NoEffects, WithEffect),
    EffectName (DurableStoreName, NetworkConnectName, NetworkListenName, ProcessSpawnName),
    RoleAcquireOutcome (AcquireFailed, Acquired),
    RoleEffect (NetworkConnect, ProcessSpawn),
    RolePlanDraft,
    RolePrereqOutcome (PrereqSatisfied),
    RoleProbeOutcome (ProbeNotReady, ProbeReadyNow),
    RoleReleaseOutcome (ReleaseFailed, Released),
    RoleResourceRequest,
    declaredEffectList,
    mkRoleResourceRequest,
    roleEffectName,
    rolePlanDraft,
    rolePlanDraftDigest,
    roleResourceName,
 )
import HostBootstrap.Service (
    ServiceRegistry,
    ServiceResourceBackend (..),
    installRelayedServiceActivationRevision,
    serviceActivationErrorMessage,
    serviceActivationRevisionPath,
    serviceId,
    serviceIdText,
    serviceProgramBuilderDefinition,
    serviceRegistry,
    withFinalizedServiceRegistry,
    withSelectedServiceProgram,
 )
import HostBootstrap.Service.Program (
    AcquiredResource,
    ReadyServiceHandles,
    ServiceBackend (..),
    ServicePayloads (..),
    call,
    durablePathValue,
    lookupAcquiredResource,
    serve,
    serviceDurablePath,
    withReadyServiceHandles,
    withServiceDurableRoot,
    work,
    writeDurable,
 )
import HostBootstrap.Service.Routed (Identity (Identity), Receipt, Refusal, Witness (Witness), admitPlan, closeRun)
import HostBootstrap.Service.Routed.Wire (decodeDiscovery, decodeJournal, decodeReport, decodeRoutes)
import HostBootstrap.Step (
    CoreStepId (..),
    ProjectStepId,
    ReversePolicy (..),
    Step,
    StepAction,
    StepFrame (..),
    StepIdentity (..),
    StepPlan,
    TeardownAction (DeleteFrame, ReachFrame, RetainResource),
    TeardownOutcome,
    buildImageStep,
    buildPbStep,
    contextInitStep,
    copySourceStep,
    deployChartStep,
    deployKindStep,
    deployVMStep,
    descendsVia,
    ensureStep,
    exposePortStep,
    mkStepPlan,
    postHandoffStep,
    projectStep,
    projectStepId,
    reversedBy,
 )
import qualified HostBootstrap.Step as Step
import HostBootstrap.Substrate (Substrate (Substrate), SubstrateName (LinuxCpu, LinuxGpu, WindowsCpu, WindowsGpu), detect, isAppleSilicon, isLinux, isWindows, parseDockerArch, parseSubstrateName, renderArch, renderSubstrateName, substrateArch, substrateName)
import HostBootstrap.Substrate.Provider (
    HostEffect (..),
    HostPathShare (..),
    Membership,
    ProviderKind (..),
    ProviderProvisionPlan (..),
    ProviderWallDecision (..),
    ProviderWallDimension (..),
    RebootReadyPlan (..),
    StagedFile (..),
    SubstrateProvider,
    VMHandles (..),
    discoverProvider,
    foldExistsProbe,
    foldWaitProbe,
    membersOf,
    planProviderDelete,
    planProviderProvision,
    planProviderRebootReady,
    planProviderShare,
    planProviderStop,
    providerExistsProbe,
    providerFileTransfer,
    providerKind,
    providerKindForSubstrate,
    providerLiftContext,
    providerTopologyKind,
    providerVmId,
    providerWaitProbe,
    selectProviderKind,
    stageFileEffects,
    vmShellArgs,
 )
import qualified HostBootstrap.Substrate.Provider as Provider
import HostBootstrap.Substrate.Provider.Alias (
    discoverStrongAliasBackend,
    guestAliasLinkTarget,
    guestAliasOwnershipTransaction,
    mkGuestAliasSpec,
    reconcileNodeGuestAlias,
 )
import HostBootstrap.Substrate.Provider.Backend (
    ProviderBackendSpec,
    StrongProviderBackend,
    discoverStrongProviderBackend,
    mkDirectHostBackendSpec,
    mkIncusBackendSpec,
    mkLimaBackendSpec,
    mkWsl2BackendSpec,
    providerBackendBinding,
    registerProviderShareDependencyPackage,
    registerRunningProviderDependencyPackage,
    runProviderProvisionCall,
    runProviderReadyCall,
    runProviderShareCall,
    runRetainedProviderDelete,
    runRetainedProviderReady,
    runRetainedProviderStop,
    withProviderBoundExec,
    withProviderShareDependency,
    withResolvedProviderBinding,
 )
import HostBootstrap.Substrate.Provider.Reconcile (
    PreparedProviderReady,
    ProviderShareDependency,
    carryProviderShareSettlement,
    carryRunningProviderSettlement,
    mkProviderShareSpec,
    preparedProviderShareHandle,
    providerProvisionCallDigest,
    settleProviderProvision,
    settleProviderReady,
    settleProviderShare,
    withFreshCarriedProviderShareDependency,
    withFreshCarriedRunningProviderDependency,
    withFreshRunningProviderHandle,
    withPreparedProviderProvision,
    withPreparedProviderReadinessSuccessor,
    withPreparedProviderShare,
    withProviderProvisionSettlement,
    withProviderShareSettlement,
 )
import HostBootstrap.Wsl2 (Wsl2VM (..), wslShutdownArgs)
import HostBootstrap.Wsl2.GlobalWall (PersistedWallRecord (persistedFenceValue))
import HostBootstrap.Wsl2.GlobalWall.Host (
    AppliedWslConfigFile,
    CurrentUserWallRequest,
    HostWallError (HostWallJournalFailure, HostWallNoActiveRecord),
    appliedWslConfigRecord,
    hostWallOwnershipPresent,
    mkCurrentUserWallRequest,
 )
import HostBootstrap.Wsl2.GlobalWall.Windows (applyCurrentUserGlobalWall, restoreCurrentUserGlobalWall)
import HostBootstrapDemo.Accelerator (backendName)
import HostBootstrapDemo.Accelerator.Daemon (WorkerSupervisor (..), acceleratorBackendForSubstrate, acquireAcceleratorWorker, parseWebSocketEndpoint, runAcceleratorIngress)
import HostBootstrapDemo.ClusterConfig (
    DemoScopeProjection,
    demoAuthoredScopeProjection,
    demoClusterBudgetPlan,
    demoClusterBudgetShape,
    demoClusterResourceKey,
    demoDaemonLeafResources,
    demoOwnedScopeProjection,
    demoProviderBackend,
    demoScopeCommitment,
    demoScopeProjection,
    demoWebReplicaResources,
    requireHostDurableRoot,
    scopeClusterProfile,
    scopeExplicitGpu,
    scopeGuestAliasTarget,
    scopeInNodePath,
    scopeSourceRoot,
    withExactPlanOwnedClusterConfig,
 )
import HostBootstrapDemo.Config (
    AcceleratorPort (..),
    AcceleratorServiceConfig,
    DeployConfig (..),
    ProjectConfig (..),
    PublicPort (..),
    Resources,
    RunProfile (ProductionRun),
    WebServiceConfig (WebServiceConfig),
    acceleratorPlacementForContext,
    configuredServiceVariant,
    cpu,
    decodeProjectConfigFile,
    demoDefaultProjectConfig,
    demoDefaultResources,
    envelopeOfResources,
    haReplicasNat,
    memory,
    mkResources,
    objectStoreNodePort,
    portNumber,
    projectConfigCodec,
    projectConfigFromContext,
    projectLeafConfigFromContext,
    quantityText,
    registryNodePort,
    renderProjectConfig,
    storage,
 )
import HostBootstrapDemo.Container (dockerBuildArgs, publishedReferenceFromInspect, resolvePublishedBase)
import HostBootstrapDemo.Journeys (
    AcceleratorLane (DaemonLane, NoDaemonLane),
    E2EInputs (..),
    E2EMode (ListCases, RunCases),
    checkServedMessage,
    e2eClientArgs,
    parseBinaryDigest,
    renderReceipt,
    renderRefusals,
    rowInventory,
    splitServiceLog,
    storedWitness,
    webLogArgs,
 )
import HostBootstrapDemo.Quality (captureQualityStep, manifestFileName, resolveCheckTool, sourceInventoryStep)
import HostBootstrapDemo.Web.Api (demoWebPod, mkAcceleratorAddRequest)
import HostBootstrapDemo.Web.Bridge (writeBridge)
import HostBootstrapDemo.Web.Server (AcceleratorHub, bindListenerSocket, demoServedRoutes, newAcceleratorHub, runLinkedListeners, serveAcceleratorIngress, serveWebWithConfig)
import Network.Socket (Socket, close)
import Numeric (showHex)
import Numeric.Natural (Natural)
import System.Directory (copyFile, createDirectory, createDirectoryIfMissing, doesDirectoryExist, doesFileExist, doesPathExist, getCurrentDirectory, getPermissions, listDirectory, makeAbsolute, removeFile, renameFile, setPermissions, withCurrentDirectory)
import System.Environment (getEnv, getEnvironment, getExecutablePath, setEnv, unsetEnv)
import System.Exit (ExitCode (..), die)
import System.FilePath (normalise, takeDirectory, takeFileName, (</>))
import qualified System.FilePath.Posix as Posix
import System.IO (hFlush, hPutStr, hPutStrLn, stderr, stdout)
import System.IO.Error (isDoesNotExistError, tryIOError)
import System.IO.Temp (withSystemTempDirectory)
import System.Info (os)

{- | One SPA tab as typed data: its label and the API endpoint it reads (empty
for a static tab).
-}
data WebTab = WebTab
    { tabLabel :: T.Text
    , tabEndpoint :: T.Text
    }
    deriving (Eq, Show, Generic, FromDhall, ToDhall)

{- | The demo SPA described as **typed Dhall data** (the minimal instance of the
"UI generated from typed Dhall" pattern, see
@documents/engineering/composition_patterns.md@): the app title and its tabs.
Contributed through the schema-gen registry stream as the @demoWebApp@ artifact,
so the SPA's shape is reflectable/renderable Dhall rather than only hand-written
Halogen. Mirrors the four tabs the Halogen app renders (@web/src/Main.purs@) and
the @/api/budget@ binding the @Budget@ tab reads.
-}
data WebAppSpec = WebAppSpec
    { appTitle :: T.Text
    , appTabs :: [WebTab]
    }
    deriving (Eq, Show, Generic, FromDhall, ToDhall)

-- | The demo SPA as typed data (the @demoWebApp@ schema-gen artifact).
demoWebApp :: WebAppSpec
demoWebApp =
    WebAppSpec
        { appTitle = "hostbootstrap-demo"
        , appTabs =
            [ WebTab "Overview" ""
            , WebTab "Budget" "/api/budget"
            , WebTab "Status" ""
            ]
        }

{- | The demo's schema-gen artifacts, appended to @coreArtifacts@ (the registry
concatenation stream): a demo web-pod footprint reflected from the vocabulary,
and the SPA described as typed Dhall data ('demoWebApp').
-}
demoArtifacts :: [ConfigArtifact]
demoArtifacts =
    [ artifactOf "demoWeb" demoWebCodec demoWebPod
    , artifactOf "demoWebApp" demoWebAppCodec demoWebApp
    , artifactOf "demoProjectProduction" projectConfigCodec demoDefaultProjectConfig
    , artifactOf "demoProjectHarness" projectConfigCodec demoDefaultProjectConfig
    ]

demoWebCodec :: CodecWitness PodResources
demoWebCodec =
    requireCodecWitness "HostBootstrapDemo.demoWeb" (autoCodecWitness @PodResources)

demoWebAppCodec :: CodecWitness WebAppSpec
demoWebAppCodec =
    requireCodecWitness "HostBootstrapDemo.WebAppSpec" (autoCodecWitness @WebAppSpec)

{- | The demo's harness case matrix (the app supplies only this; the L0 engine
drives it). The headline @pristine-bootstrap@ case plus the web/e2e cases.
-}
demoCases :: [Case]
demoCases =
    [ Case (literalCaseId "pristine-bootstrap") AssertOnce
    , Case (literalCaseId "web-build") AssertOnce
    , Case (literalCaseId "e2e-tabs") AssertOnce
    , Case (literalCaseId "registry-persistence") AssertOnce
    , Case (literalCaseId "durable-readback") AssertAcrossRestart
    ]

literalCaseId :: T.Text -> CaseId
literalCaseId value =
    either (error . ("invalid built-in demo case id: " ++) . show) id (mkCaseId value)

-- | The demo project name (used to resolve per-case cluster plans).
demoProject :: String
demoProject = "hostbootstrap-demo"

{- | The host-side durable root this run owns, as a path the admitted canonical
root vouches for.

The segments come from 'profileDataSegments', which is also where a resolved
cluster plan's preserved @dataPath@ comes from — so the directory the container
mounts and the directory teardown preserves are the same one by construction. A
production run gets @.data@; a harness run gets the @.test_data\/\<run\>@
generation its ownership bracket already holds, which is what keeps the long gate
off the operator's durable state.
-}
runDurableHostPath ::
    ClusterProfile ->
    CanonicalProjectRoot rootScope rootId ->
    Either String (CanonicalHostPath rootScope rootId)
runDurableHostPath profile root =
    first
        (\err -> "the run's durable root is not under the admitted project root: " ++ show err)
        (canonicalHostSubPath root (profileDataSegments profile))

demoDirectParentJoin ::
    [T.Text] ->
    [T.Text] ->
    (T.Text -> Maybe T.Text) ->
    Either String (T.Text, T.Text)
demoDirectParentJoin providerFrames clusterFrames parentOf = do
    providerFrame <- exactlyOne "provider" providerFrames
    clusterFrame <- exactlyOne "cluster" clusterFrames
    parent <- maybe (Left "demo plan join: the cluster frame has no immediate parent") Right (parentOf clusterFrame)
    if providerFrame == parent
        then Right (providerFrame, clusterFrame)
        else
            Left
                ( "demo plan join: provider frame "
                    ++ T.unpack providerFrame
                    ++ " is not the cluster frame's immediate parent "
                    ++ T.unpack parent
                )
  where
    exactlyOne label values = case values of
        [value] -> Right value
        [] -> Left ("demo plan join: no " ++ label ++ " resource was authored")
        _ -> Left ("demo plan join: multiple " ++ label ++ " resources were authored")

{- | Eliminate one typed demo identity into exactly one of the five closed
roles.  Supplying continuations keeps the role algebra closed without adding a
second named contract solely for the demo projection.
-}
foldDemoOperationRole :: StepIdentity -> result -> result -> result -> result -> result -> Either String result
foldDemoOperationRole identity provider cluster workload service assertion =
    case identity of
        CoreStepIdentity coreIdentity ->
            case coreIdentity of
                DeployVMId -> Right provider
                EnsureToolId _ -> Right provider
                BuildPbId -> Right provider
                BuildImageId -> Right provider
                ContextInitId -> Right provider
                CopySourceId -> Right provider
                DeployKindId -> Right cluster
                DeployChartId -> Right workload
                ExposePortId -> Right assertion
                PostHandoffId _ -> Right service
        ProjectStepIdentity projectIdentity
            | projectIdentity == demoEnsureVMProviderStep -> Right provider
            | projectIdentity == demoStepId "direct-data-root" -> Right provider
            | projectIdentity `elem` workloadIdentities -> Right workload
            | projectIdentity == demoStepId "deploy-accelerator-daemon" -> Right service
            | otherwise -> Left ("demo plan slices: unclassified project operation " ++ show projectIdentity)
  where
    workloadIdentities = map demoStepId ["deploy-object-store", "deploy-registry", "push-image"]

{- | The VM-backed persistent stack shared by the Apple/Windows host-daemon chain
('demoChain') and the Linux CPU in-cluster-daemon chain ('demoLinuxCpuChain') — a
contributed @chain :: ProjectConfig -> [Step]@ value the core @project up@ interprets
recursively (§ Y; @project up --dry-run@ renders it). It descends three frames (the
full fractal): the metal host-orchestrator provisions the VM and builds the pb (#2) +
the project image (#3); the in-VM @vm-orchestrator-1@ mints the project-container child
config and hands off; the in-container @vm-project-container-2@ stands up the persistent
stack (@deploy-kind@ → @deploy-object-store@ → @deploy-registry@ → @push-image@ →
@deploy-chart@ → @expose-port@), ending at a live webservice on the NodePort. The two
chains differ ONLY in how the accelerator daemon is placed (host-resident vs.
in-cluster), appended after this stack.
-}
demoVmBackedStackAt :: Substrate -> Maybe FilePath -> LiftContext -> ProjectConfig configScope -> [Step]
demoVmBackedStackAt sub root providerContext cfg =
    -- host-orchestrator-0 (metal): provision the VM, build the pb (#2) + image (#3) in it.
    -- Every step closes over the one admitted snapshot (§ 15.9); none re-reads
    -- the sibling config.
    [ ensureProviderStep
    , launchVmStep
    , -- Bootstrap the pristine guest before asking its installed binary to own
      -- the durable alias transaction.
      buildPbStep "pristine-bootstrap: build the binary host-native in the VM" demoMetalFrame (changed (runVmBootstrap cfg))
    , -- The in-VM Docker daemon is its own resource of the plan: the install and the wait that
      -- the image build below consumes as a plan-indexed `Ready`.
      Step.declaresEffectPreflight pendingReconcileEffects $
        ensureStep "docker" "install Docker in the VM and wait for its daemon" demoMetalFrame (changed runVmDockerInstall)
    , buildGuestImageStep
    , -- The metal frame's descent into @vm-orchestrator-1@ is declared on the
      -- last step of the segment. The share and shipped alias settle first, so
      -- the child enters with its durable path already established.
      descendsVia
        providerContext
        ( reversedBy
            (demoGuestAliasReverse cfg)
            probedCopySource
        )
    , childConfigStep
    , kindClusterStep
    , objectStoreStep
    , registryStep
    , imagePushStep
    , chartStep
    , webPortStep
    ]
  where
    ensureProviderStep = projectStep demoEnsureVMProviderStep PreserveOnReverse "ensure the VM provider (Lima on Apple Silicon, Incus on Linux, WSL2 on Windows)" demoMetalFrame (changed (const (runVmEnsure cfg)))
    launchVmStep =
        reversedBy (demoProviderReverse cfg) $
            maybe id Step.declaresProviderProbe description $
                provisionPreflight $
                    Step.declaresProviderResource Step.providerResourceAtImmediateChild launchVm
    launchVm = deployVMStep "launch the budget-sized VM (cordon #1: the VM is the wall)" demoMetalFrame (changed (runVmUp root description cfg))
    buildGuestImageStep = buildImageStep "build the project image FROM the published base, in the VM" demoMetalFrame (changed (runVmImageBuild cfg))
    probedCopySource =
        maybe id Step.declaresAliasProbe aliasDescription $
            maybe id Step.declaresShareProbe shareDescription $
                sharePreflight $
                    Step.projectsOperation "core:deploy-vm/core:copy-source/guest-alias" copySource
    copySource = copySourceStep "attach the exact writable durable source to the managed VM" demoMetalFrame (changed (runCopySource root shareDescription aliasDescription cfg))
    -- vm-orchestrator-1 (the in-VM pb): mint the project-container child config, then hand off.
    -- The announcement and the delivery are now one plan node: the same step
    -- that says the child config is prepared carries the payload that crosses
    -- the boundary (§ W/§ X), so the two can no longer disagree.
    childConfigStep =
        descendsVia
            (inContainer (demoDeployImage (demoAuthoredScopeProjection cfg) ProviderGuestDurable containerRuntimeFrameId False (containerConfigPayload cfg)) emptyVMStack)
            (contextInitStep "prepare the project-container child config for in-place delivery" demoVMFrame (changed contextInitAnnounce))
    -- vm-project-container-2 (the in-container pb): stand up the persistent stack.
    kindClusterStep =
        Step.declaresClusterObjectProbe (demoClusterIdentityDescription (demoAuthoredScopeProjection cfg)) $
            Step.declaresEffectPreflight pendingReconcileEffects $
                deployKindStep "deploy the persistent kind cluster (cordon #2, at the run's own profile)" demoContainerFrame (changed (deployKindAction cfg))
    objectStoreStep =
        Step.declaresClusterObjectProbe (demoClusterObjectDescription (demoAuthoredScopeProjection cfg) "object-store") $
            demoProjectStep "deploy-object-store" "install the in-cluster S3 backing store + create the registry bucket" demoContainerFrame (changed (deployObjectStoreAction cfg))
    registryStep =
        Step.declaresClusterObjectProbe (demoClusterObjectDescription (demoAuthoredScopeProjection cfg) "registry") $
            Step.declaresEffectPreflight pendingReconcileEffects $
                demoProjectStep "deploy-registry" "install the in-cluster registry (registry:2, NodePort 30500), backed by the S3 store" demoContainerFrame (changed (deployRegistryAction cfg))
    imagePushStep = demoProjectStep "push-image" "load the project image into kind + push it to the in-cluster registry" demoContainerFrame (changed (pushImageAction cfg))
    chartStep =
        Step.declaresClusterObjectProbe (demoClusterObjectDescription (demoAuthoredScopeProjection cfg) "hostbootstrap-demo-web") $
            declaredChartStep sub cfg demoContainerFrame
    webPortStep = exposePortStep "verify the web NodePort (30080) is reachable" demoContainerFrame (changed (exposeAction cfg))
    provisionPreflight = Step.declaresEffectPreflight (demoVmProvisionPreflight root description cfg)
    sharePreflight = Step.declaresEffectPreflight pendingReconcileEffects
    description = fmap (either (error . ("demo provider plan: " ++)) id . demoVmProviderDescription cfg providerContext) root
    shareDescription = fmap (either (error . ("demo share plan: " ++)) id . demoShareProbeDescription cfg providerContext) root
    aliasDescription = fmap (either (error . ("demo alias plan: " ++)) id . demoAliasProbeDescription cfg providerContext) root

{- | The Apple Silicon / Windows GPU chain: the VM-backed stack plus a HOST-resident
accelerator daemon started after the web ingress is exposed. The host daemon reaches
the in-VM cluster's local-only accelerator ingress because Lima and WSL2 forward the
guest NodePort to the host loopback (Incus does not — hence Linux CPU uses an
in-cluster pod, 'demoLinuxCpuChain'; accelerator_daemon.md § Cluster Exposure).
-}
demoChain :: Substrate -> CanonicalProjectRoot scope rootId -> ProjectConfig scope -> [Step]
demoChain sub root cfg =
    demoVmBackedStackAt sub (Just (canonicalProjectRootPath root)) (demoVMFrameContext sub) cfg
        ++ [hostDaemonStep]
  where
    hostDaemonStep =
        declaredHostAcceleratorStep cfg $
            reversedBy
                (demoHostAcceleratorReverse cfg)
                (postHandoffStep "accelerator-daemon" "start the host-resident accelerator daemon after ingress is reachable" demoMetalFrame (changed (startHostAcceleratorDaemonAction cfg)))

{- | The Linux CPU chain: the same VM-backed stack, but the accelerator daemon runs
as an IN-CLUSTER pod that dials the web service over ClusterIP — because Incus does
not forward the guest NodePort to the host, a host-resident daemon could not reach
the in-VM cluster. The pod is the CPU-base project image, whose @clang++@ builds the
C++ worker (accelerator_daemon.md § Substrate Matrix).
-}
demoLinuxCpuChainAt :: Substrate -> Maybe FilePath -> LiftContext -> ProjectConfig configScope -> [Step]
demoLinuxCpuChainAt sub root providerContext cfg =
    selectProductionRecovery (demoVmBackedStackAt sub root providerContext cfg <> [accelerator])
  where
    accelerator =
        declaredInClusterAcceleratorStep cfg $
            demoProjectStep "deploy-accelerator-daemon" "deploy the in-cluster accelerator daemon pod (Linux CPU: clang++ C++ worker, dials the web ClusterIP)" demoContainerFrame (changed (deployAcceleratorDaemonAction cfg))
    selectProductionRecovery
        | runProfile cfg == ProductionRun = map declareRecovery
        | otherwise = id
    declareRecovery step
        | Step.stepIdentity step `elem` nativeProviderSteps = Step.withNativeProviderReverse step
        | Step.stepIdentity step `elem` containedWork = Step.withoutOwnResourceRecord step
        | otherwise = step
    nativeProviderSteps = map CoreStepIdentity [DeployVMId, CopySourceId]
    containedWork =
        map CoreStepIdentity [BuildPbId, BuildImageId, ContextInitId, DeployChartId, ExposePortId]
            <> map (ProjectStepIdentity . demoStepId) ["deploy-object-store", "push-image", "deploy-accelerator-daemon"]

{- | Select the demo's chain. The chain shape must be a pure function of the ROOT
parameters (§ Y): a WSL2 VM on a Windows GPU host detects @linux-gpu@ through GPU
passthrough, and an Incus/Lima VM detects @linux-cpu@/@apple@ — so a nested frame's
pb that re-derived the chain from its OWN locally detected substrate would build a
frame-incompatible chain (e.g. the VM-less direct @linux-gpu@ chain, whose frames
lack @vm-orchestrator-1@, under a metal handoff that targets @vm-orchestrator-1@),
failing the recursive interpreter's frame check with no output. So only the
validated topology ROOT frame chooses the chain from the locally detected
substrate; a nested frame recovers the shape the root chose from the topology
providers forwarded in its config — the VM-orchestrator frame's provider
(Wsl2/Lima ⇒ the host-daemon VM-backed chain, Incus ⇒ the in-cluster Linux CPU
chain) or, with no VM-orchestrator frame, the direct Linux GPU chain.
-}
demoChainFor ::
    Substrate ->
    CanonicalProjectRoot scope rootId ->
    ProjectConfig scope ->
    Either String [Step]
demoChainFor sub root cfg = do
    first (("demo chain: invalid retained topology: " ++) . Context.contextErrorMessage) (Context.validateTopology ctx)
    if Context.isRootFrame ctx then rootChain else nestedChain
  where
    ctx = context cfg
    rootChain
        | substrateName sub == LinuxGpu = demoLinuxGpuChain sub root cfg
        | substrateName sub == LinuxCpu = Right (demoLinuxCpuChainAt sub (Just (canonicalProjectRootPath root)) (demoVMFrameContext sub) cfg)
        | substrateName sub == WindowsCpu = Right (demoVmBackedStackAt sub (Just (canonicalProjectRootPath root)) (demoVMFrameContext sub) cfg)
        | otherwise = Right (demoChain sub root cfg)
    nestedChain = case retainedProvider cfg of
        Right provider
            | providerKind provider == ProviderIncus -> Right (demoLinuxCpuChainAt sub Nothing (providerLiftContext provider) cfg)
            | providerKind provider `elem` [ProviderLima, ProviderWsl2] -> Right (demoVmBackedStackAt sub Nothing (providerLiftContext provider) cfg)
        Left _
            | Context.isExplicitLinuxGpuContainer ctx -> demoLinuxGpuChain sub root cfg
        _ -> Left "demo chain: validated nested topology has no supported provider route"

demoLinuxGpuChain ::
    Substrate ->
    CanonicalProjectRoot scope rootId ->
    ProjectConfig scope ->
    Either String [Step]
demoLinuxGpuChain sub root cfg = do
    durable <- runDurableHostPath (authoredProfile cfg) root
    pure $
        demoLinuxGpuChainAt
            sub
            (CanonicalHostDurable root durable)
            (canonicalProjectRootPath root)
            (if Context.isRootFrame (context cfg) then Just (T.pack (demoBaseImageFor sub)) else Nothing)
            cfg

demoLinuxGpuChainAt ::
    Substrate ->
    DemoDurableBind scope rootId ->
    FilePath ->
    Maybe T.Text ->
    ProjectConfig configScope ->
    [Step]
demoLinuxGpuChainAt sub durableBind descriptor image cfg =
    [ reserveProviderStep
    , buildHostImageStep
    , handoffStep
    , dataRootStep
    , kindClusterStep
    , objectStoreStep
    , registryStep
    , imagePushStep
    , declaredChartStep sub cfg demoDirectContainerFrame
    , exposePortStep "verify the web NodePort (30080) is reachable" demoDirectContainerFrame (changed (exposeAction cfg))
    , acceleratorPodStep
    ]
  where
    reserveProviderStep =
        maybe id Step.declaresProviderProbe description $
            Step.declaresEffectPreflight (demoDirectProvisionPreflight description) $
                Step.declaresProviderResource Step.providerResourceAtCurrentFrame reservation
    reservation = deployVMStep "reserve the exact Direct host provider" demoMetalFrame (changed (runDirectProviderReservation description cfg))
    buildHostImageStep = buildImageStep "build the project image on the Linux GPU host for the direct container handoff" demoMetalFrame (changed (runDirectHostBootstrap cfg))
    -- The direct lane's one descent: metal → the nvkind project container. It
    -- consumes the admitted canonical root for the durable host mount (§ X).
    handoffStep =
        descendsVia
            ( inContainer
                (demoDeployImage (demoAuthoredScopeProjection cfg) durableBind directContainerRuntimeFrameId True (directContainerConfigPayload cfg))
                emptyVMStack
            )
            (contextInitStep "prepare the Linux GPU direct project-container config for in-place delivery" demoMetalFrame (changed contextInitDirectAnnounce))
    -- The Direct frame's one reverse callback. It is declared on a node that
    -- precedes @deploy-kind@ in this frame, so the frame's reverse order runs it
    -- after the core-managed cluster release.
    dataRootStep =
        reversedBy
            (demoDirectDataRootReverse (authoredProfile cfg) descriptor)
            (demoProjectStep "direct-data-root" "own the Direct durable run root for the frame's reverse" demoDirectContainerFrame (changed directDataRootAnnounce))
    kindClusterStep =
        Step.declaresEffectPreflight pendingReconcileEffects $
            deployKindStep "deploy the persistent nvkind cluster (at the run's own profile)" demoDirectContainerFrame (changed (deployKindAction cfg))
    objectStoreStep = demoProjectStep "deploy-object-store" "install the in-cluster S3 backing store + create the registry bucket" demoDirectContainerFrame (changed (deployObjectStoreAction cfg))
    registryStep =
        Step.declaresClusterObjectProbe (demoDirectRegistryObjectDescription (demoAuthoredScopeProjection cfg)) $
            Step.declaresEffectPreflight pendingReconcileEffects $
                demoProjectStep "deploy-registry" "install the in-cluster registry (registry:2, NodePort 30500), backed by the S3 store" demoDirectContainerFrame (changed (deployRegistryAction cfg))
    imagePushStep = demoProjectStep "push-image" "load the project image into nvkind + push it to the in-cluster registry" demoDirectContainerFrame (changed (pushImageAction cfg))
    acceleratorPodStep =
        declaredInClusterAcceleratorStep cfg $
            demoProjectStep "deploy-accelerator-daemon" "deploy the CUDA accelerator daemon pod with one NVIDIA GPU (dials the web ClusterIP)" demoDirectContainerFrame (changed (deployAcceleratorDaemonAction cfg))
    description = Step.DirectProviderProbe descriptor <$> image

{- | Project the exact next demo child and independently rebuild its complete
child-local plan. Local substrate detection remains outside this projector and
influences only root plan selection. A root VM edge reconstructs its known
provider from the supplied lift; the
[recursive-lifecycle-command phase](../../../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md)
rechecks that lift's topology provenance before admitting the catalog-bound
package.
-}
demoForwardChildPlan ::
    Substrate ->
    ProjectConfig scope ->
    ParentFrameId ->
    ChildFrameId ->
    LiftContext ->
    Either String (FilePath, ProjectConfig scope, StepPlan)
demoForwardChildPlan sub cfg (ParentFrameId parentId) (ChildFrameId childId) suppliedLift = do
    first (("demo forward child: invalid retained topology: " ++) . Context.contextErrorMessage) (Context.validateTopology ctx)
    current <-
        maybe
            (Left "demo forward child: current frame is absent from retained topology")
            Right
            (find ((== Context.currentFrame ctx) . Context.topologyFrameId) (Context.topologyFrames ctx))
    requireForward (Context.topologyKind current == Context.contextKind ctx) "current frame kind differs from the retained context kind"
    _ <- first (("demo forward child: invalid current placement: " ++) . Context.contextErrorMessage) (Context.contextPlacement ctx)
    requireForward
        (parentId == Context.currentFrame ctx && parentId == Context.topologyFrameId current)
        "parent frame does not equal the retained current frame"
    case (Context.contextKind ctx, Context.topologyProvider current, parentId, childId) of
        (Context.HostOrchestrator, Context.HostProvider, "host-orchestrator-0", "vm-orchestrator-1") -> do
            requireForward (Context.isRootFrame ctx) "root VM edge requires the retained root frame"
            requireCanonicalRoot current
            provider <- providerFromLift suppliedLift
            let routeKind = providerKind provider
            let childCfg =
                    projectConfigFromContext
                        cfg
                        (Context.deriveVMContextWithProvider (providerTopologyKind routeKind) ctx (T.pack vmDemoRoot))
                steps
                    | routeKind == ProviderIncus = demoLinuxCpuChainAt sub Nothing (providerLiftContext provider) childCfg
                    | otherwise = demoVmBackedStackAt sub Nothing (providerLiftContext provider) childCfg
            finish vmDemoRoot childCfg steps
        (Context.VMOrchestrator, topologyProvider, "vm-orchestrator-1", child)
            | child == T.pack containerRuntimeFrameId -> do
                requireForward (not (Context.isRootFrame ctx)) "VM-to-container edge requires a nested VM frame"
                requireCanonicalVMParent current
                provider <- providerFromTopology topologyProvider
                let childCfg = projectConfigFromContext cfg (Context.deriveContainerContext ctx (T.pack containerSourceRoot))
                    expectedLift =
                        inContainer
                            (demoDeployImage (demoAuthoredScopeProjection cfg) ProviderGuestDurable containerRuntimeFrameId False (canonicalProjectConfigPayload childCfg))
                            emptyVMStack
                    steps
                        | providerKind provider == ProviderIncus = demoLinuxCpuChainAt sub Nothing (providerLiftContext provider) childCfg
                        | otherwise = demoVmBackedStackAt sub Nothing (providerLiftContext provider) childCfg
                requireForward
                    (providerKind provider `elem` [ProviderIncus, ProviderLima, ProviderWsl2])
                    "container edge requires a retained VM provider"
                requireForward (suppliedLift == expectedLift) "VM-to-container lift differs from the canonical projected child"
                finish containerSourceRoot childCfg steps
        (Context.HostOrchestrator, Context.HostProvider, "host-orchestrator-0", child)
            | child == T.pack directContainerRuntimeFrameId -> do
                requireForward (Context.isRootFrame ctx) "direct child edge requires the retained root frame"
                requireCanonicalRoot current
                let childCfg = projectConfigFromContext cfg (Context.deriveLinuxGpuContainerContext ctx (T.pack containerSourceRoot))
                    profile = authoredProfile childCfg
                    childDurable = guestProfileDataPath profile containerSourceRoot
                    steps = demoLinuxGpuChainAt sub (ProjectedDurable (GuestDescriptorRoot containerSourceRoot) (ChildDurableSource childDurable)) containerSourceRoot Nothing childCfg
                validateDirectParentLift childDurable (canonicalProjectConfigPayload childCfg) suppliedLift
                finish containerSourceRoot childCfg steps
        _ -> Left "demo forward child: unsupported parent/child frame, kind, or provider route"
  where
    ctx = context cfg
    requireCanonicalRoot current = do
        requireForward (length (Context.topologyFrames ctx) == 1) "root parent topology must contain exactly one frame"
        requireForward (T.null (Context.topologyParentId current)) "root parent frame must have no parent"
    requireCanonicalVMParent current = do
        requireForward (length (Context.topologyFrames ctx) == 2) "VM parent topology must contain exactly the root and current VM frames"
        requireForward (Context.topologyParentId current == "host-orchestrator-0") "VM parent must descend directly from the canonical root frame"
        root <-
            maybe
                (Left "demo forward child: canonical root frame is absent")
                Right
                (find ((== "host-orchestrator-0") . Context.topologyFrameId) (Context.topologyFrames ctx))
        requireForward
            ( Context.topologyKind root == Context.HostOrchestrator
                && Context.topologyProvider root == Context.HostProvider
                && T.null (Context.topologyParentId root)
            )
            "VM parent root has the wrong kind, provider, or parent"
    finish descriptor childCfg steps =
        first (("demo forward child: invalid child-local step plan: " ++) . show) $ do
            plan <- mkStepPlan steps
            pure (descriptor, childCfg, plan)

requireForward :: Bool -> String -> Either String ()
requireForward True _ = Right ()
requireForward False reason = Left ("demo forward child: " ++ reason)

providerFromTopology :: Context.ProviderKind -> Either String SubstrateProvider
providerFromTopology topologyProvider = case topologyProvider of
    Context.IncusVMProvider -> Right (selectProviderKind ProviderIncus demoVMHandles)
    Context.LimaVMProvider -> Right (selectProviderKind ProviderLima demoVMHandles)
    Context.Wsl2VMProvider -> Right (selectProviderKind ProviderWsl2 demoVMHandles)
    _ -> Left "demo forward child: retained topology is not a VM provider"

providerFromLift :: LiftContext -> Either String SubstrateProvider
providerFromLift supplied =
    case filter ((== supplied) . providerLiftContext) providers of
        [provider] -> Right provider
        [] -> Left "demo forward child: root VM lift is not a known provider route"
        _ -> Left "demo forward child: root VM lift ambiguously matches multiple provider routes"
  where
    providers = map (`selectProviderKind` demoVMHandles) [ProviderIncus, ProviderLima, ProviderWsl2]

retainedProvider :: ProjectConfig scope -> Either String SubstrateProvider
retainedProvider cfg =
    currentFrameOf ctx >>= providerFromCurrentAncestry
  where
    ctx = context cfg
    providerFromCurrentAncestry current
        | Context.topologyProvider current `elem` vmProviders = providerFromTopology (Context.topologyProvider current)
        | T.null (Context.topologyParentId current) = Left "demo chain: retained current ancestry has no VM provider"
        | otherwise =
            frameById (Context.topologyParentId current) >>= providerFromCurrentAncestry
    currentFrameOf currentContext =
        maybe
            (Left "demo chain: retained current frame is absent")
            Right
            (findFrame (Context.currentFrame currentContext))
    frameById wantedFrameId =
        maybe
            (Left "demo chain: retained ancestry parent is absent")
            Right
            (findFrame wantedFrameId)
    findFrame wantedFrameId =
        find ((== wantedFrameId) . Context.topologyFrameId) (Context.topologyFrames ctx)
    vmProviders = [Context.IncusVMProvider, Context.LimaVMProvider, Context.Wsl2VMProvider]

validateDirectParentLift :: FilePath -> T.Text -> LiftContext -> Either String ()
validateDirectParentLift childDurable payload supplied =
    case liftLayers supplied of
        [ViaContainer container] -> do
            requireForward (clImage container == clImage expected) "direct lift image differs from the demo child image"
            requireForward (clExtraArgs container == clExtraArgs expected) "direct lift arguments differ from the canonical child route"
            requireForward (clRemoveAfter container == clRemoveAfter expected) "direct lift removal policy differs from the canonical child route"
            requireForward (clPlacement container == clPlacement expected) "direct lift placement differs from the canonical child route"
            requireForward (clConfigDelivery container == clConfigDelivery expected) "direct lift config delivery differs from the canonical child config"
            case clMounts container of
                [dockerMount, Mount durableSource durableTarget durableReadOnly] -> do
                    requireForward (dockerMount == Mount "/var/run/docker.sock" "/var/run/docker.sock" False) "direct lift Docker mount differs from the canonical route"
                    requireForward (durableTarget == T.pack childDurable && not durableReadOnly) "direct lift durable target differs from the child-derived path"
                    requireForward (not (T.null durableSource)) "direct lift durable source is empty"
                _ -> Left "demo forward child: direct lift must carry exactly Docker and durable mounts"
        _ -> Left "demo forward child: direct child route is not exactly one container layer"
  where
    expected = demoDeployImageWithMount (Mount "opaque-parent-source" (T.pack childDurable) False) directContainerRuntimeFrameId True payload

demoEnsureVMProviderStep :: ProjectStepId
demoEnsureVMProviderStep = demoStepId "ensure-vm-provider"

{- | Lift one of the demo's effectful step bodies into a 'StepAction'.

This wrapper reports completion for actions that do not expose an idempotence
observation. It does not mint ownership or readiness evidence. Prepared provider,
cluster, chart, and alias adapters retain their own exact settlement authorities;
a node that observes conflict, unsupported behavior, or refusal returns that
observation directly instead of going through this wrapper.
-}
changed :: (forall scope planId. StepExecution scope planId -> IO ()) -> StepAction
changed act execution = act execution >> pure Step.StepChanged

demoProjectStep :: String -> String -> StepFrame -> StepAction -> Step
demoProjectStep rawIdentity =
    projectStep (demoStepId rawIdentity) ProjectManagedReverse

demoStepId :: String -> ProjectStepId
demoStepId = either (error . ("invalid demo step identity: " ++)) id . projectStepId

demoMetalFrame :: StepFrame
demoMetalFrame = StepFrame "host-orchestrator-0" "metal"

demoVMFrame :: StepFrame
demoVMFrame = StepFrame "vm-orchestrator-1" "vm-orchestrator"

demoContainerFrame :: StepFrame
demoContainerFrame = StepFrame containerRuntimeFrameId "project-container"

demoDirectContainerFrame :: StepFrame
demoDirectContainerFrame = StepFrame directContainerRuntimeFrameId "linux-gpu-project-container"

{- | The narrowed project-container projection rendered to Dhall text (pure): the
child config the VM→container handoff streams in-place on its @stdin@ (§ X). It
reproduces exactly what the former @context-init@ write minted, but the result is
carried on the handoff @stdin@ and written by the container entrypoint to its own
sibling @<project>.dhall@ before dispatch — no host-side file, no config bind-mount.
Only this narrowed projection crosses the boundary; the parent's full config never
does.
-}
containerConfigPayload :: ProjectConfig configScope -> T.Text
containerConfigPayload cfg
    | Context.contextKind (context cfg) == Context.VMProjectContainer = canonicalProjectConfigPayload cfg
    | otherwise =
        canonicalProjectConfigPayload
            ( projectConfigFromContext
                cfg
                (Context.deriveContainerContext (context cfg) (T.pack containerSourceRoot))
            )

directContainerConfigPayload :: ProjectConfig configScope -> T.Text
directContainerConfigPayload cfg
    | Context.isExplicitLinuxGpuContainer (context cfg) = canonicalProjectConfigPayload cfg
    | otherwise =
        canonicalProjectConfigPayload
            ( projectConfigFromContext
                cfg
                (Context.deriveLinuxGpuContainerContext (context cfg) (T.pack containerSourceRoot))
            )

canonicalProjectConfigPayload :: ProjectConfig scope -> T.Text
canonicalProjectConfigPayload cfg = renderProjectConfig cfg <> "\n"

{- | The route from the metal/harness frame into the demo provider, selected by
the closed provider dispatch: one VM layer for Lima/Incus/WSL2 and the empty
local context for direct host. Shared by
the metal frame's declared descent (the @project up@ handoff) and 'demoOpenAssertions'
(so the harness's reachability probes run inside the VM, where the NodePort is
published, on both providers — § U).
-}
demoVMFrameContext :: Substrate -> LiftContext
demoVMFrameContext sub =
    providerLiftContext (selectProviderKind (providerKindForSubstrate sub) demoVMHandles)

{- | Assertions run where the production NodePorts are published: in the
provider VM for VM-backed lanes, directly on the host for Linux GPU's
VM-less nvkind lane.
-}
demoTestFrameContext :: Substrate -> LiftContext
demoTestFrameContext = demoVMFrameContext

{- | @context-init@ (the @vm-orchestrator-1@ step): the project-container child
@<project>.dhall@ is streamed in-place into the container over the handoff
@stdin@ — 'containerConfigPayload' folded into 'demoDeployImage' by the
'descendsVia' this very step declares. Keeping it in the chain is what makes
@vm-orchestrator-1@ a real frame in the topology (so the metal→VM→container
descent is three-deep and the recursive interpreter hands off into the container
rather than folding a local @docker run@ on the metal host). The body stays a
no-op announce because the payload is carried by the step's own descent rather
than recomputed here; the two cannot disagree, which is exactly what the recursive-lifecycle-command phase required of the @context-init@ label (§ W).
-}
contextInitAnnounce :: StepExecution scope planId -> IO ()
contextInitAnnounce _ =
    putStrLn
        "context-init: the project-container config is streamed into the container in-place on handoff (stdin, no config bind-mount)"

contextInitDirectAnnounce :: StepExecution scope planId -> IO ()
contextInitDirectAnnounce _ =
    putStrLn
        "context-init: the Linux GPU direct project-container config is streamed into the host-launched container with the direct topology witness"

{- | The cluster plan for the demo's container-frame steps, rooted at the
container's source root.

The profile is the __run's own__ (the projection's), not a hardcoded
@Production@: a production run gets the fixed name and the never-removed @.data@
path (§ Y), while a harness run gets its own run-scoped cluster and removable
state. Neither plan publishes a host port; local publication is owned by the
runtime exposure operation (the worked-demo phase).
-}
containerPlan :: DemoScopeProjection -> ClusterPlan
containerPlan scope =
    containerPlanAt (scopeClusterProfile scope) (scopeExplicitGpu scope) (scopeSourceRoot scope)

{- | The exact plan's scope projection for one executing step: the profile, the
cluster, and the durable paths of the step's retained configuration, refused
before any effect when that configuration is not the one the plan retained.
-}
stepScopeProjection :: ProjectConfig configScope -> StepExecution scope planId -> IO DemoScopeProjection
stepScopeProjection projectCfg execution =
    either (throwIO . LifecycleFailure) pure (demoScopeProjection (stepExecutionConfigDigest execution) projectCfg)

{- | The cluster profile of the configuration a plan is being authored from, read
through the authoring-time projection. Plan declarations, probe descriptions, and
reverse callbacks are built before any plan is retained, so they have no retained
digest to check; every site that holds a step execution takes the digest-checked
'stepScopeProjection' instead.
-}
authoredProfile :: ProjectConfig configScope -> ClusterProfile
authoredProfile = scopeClusterProfile . demoAuthoredScopeProjection

{- | The container cluster plan from its frame-invariant inputs: the profile,
whether the container is the explicit Linux GPU one, and its source root.
-}
containerPlanAt :: ClusterProfile -> Bool -> FilePath -> ClusterPlan
containerPlanAt profile gpu root =
    basePlan
        { dataPath = guestProfileDataPath profile root
        , derivedStatePath = root Posix.</> ".cluster" Posix.</> clusterName basePlan
        , clusterConfigFile = Just configFile
        }
  where
    basePlan
        | gpu =
            resolvePlanWithDriver demoProject root profile NvkindDriver
        | otherwise = resolvePlan demoProject root profile
    -- Two branches, because two templates differ. There used to be three: the
    -- in-cluster and host-resident kind configs were byte-identical apart from
    -- their comments, so one branch was a distinction the YAML did not make and
    -- a reader had to open both files to discover that.
    configFile
        | gpu = "nvkind-in-cluster.yaml"
        | otherwise = "kind.yaml"

demoClusterKubeconfigPath :: DemoScopeProjection -> FilePath
demoClusterKubeconfigPath = clusterKubeconfigPath . containerPlan

kubectlWith :: FilePath -> [String] -> [String]
kubectlWith kubeconfig arguments = ["--kubeconfig", kubeconfig] <> arguments

{- | The accelerator Service's ingress for one lane and context. A lane with no accelerator
daemon ('acceleratorPlacementForContext' answers 'Nothing') gets the @ClusterIP@ Service with
no node port, so no host-reachable accelerator port exists there.
-}
acceleratorIngressFor :: Substrate -> Context.BinaryContext -> Int -> AcceleratorIngressPlan
acceleratorIngressFor sub ctx servicePort =
    acceleratorIngressPlan (fromMaybe InClusterDaemon (acceleratorPlacementForContext sub ctx)) servicePort 30081

acceleratorHelmValuesForContext :: Substrate -> ProjectConfig configScope -> Context.BinaryContext -> Either String [(T.Text, T.Text)]
acceleratorHelmValuesForContext sub projectCfg ctx = do
    WebServiceConfig publicPort' acceleratorPort' <- validatedWebServiceConfigForContext projectCfg ctx
    let ingress = acceleratorIngressFor sub ctx (fromIntegral (portNumber (acceleratorPortValue acceleratorPort')))
        webPortText = T.pack (show (portNumber (publicPortValue publicPort')))
        acceleratorPortText = T.pack (show (ingressServicePort ingress))
    pure $
        [ ("service.port", webPortText)
        , ("service.accelerator.type", T.pack (ingressServiceType ingress))
        , ("service.accelerator.port", acceleratorPortText)
        , ("service.accelerator.targetPort", acceleratorPortText)
        ]
            ++ maybe [] (\nodePort -> [("service.accelerator.nodePort", T.pack (show nodePort))]) (ingressNodePort ingress)

validatedWebServiceConfigForContext :: ProjectConfig configScope -> Context.BinaryContext -> Either String WebServiceConfig
validatedWebServiceConfigForContext projectCfg ctx = do
    _ <- configuredServiceVariant serviceCfg
    pure (webServiceConfig serviceCfg)
  where
    serviceCfg = projectConfigForServiceContext projectCfg ctx

clusterProviderDependencyKey :: T.Text
clusterProviderDependencyKey = "core:deploy-vm"

clusterShareDependencyKey :: T.Text
clusterShareDependencyKey = "core:copy-source"

{- | Admit the cluster node's dependency keys before any backend work: the
provider key is always required, and the provider-share key is required unless
the run is on the Direct lane, which has no copied share.
-}
clusterDependencyAdmission :: Bool -> [T.Text] -> Either String ()
clusterDependencyAdmission direct keys
    | clusterProviderDependencyKey `notElem` keys =
        Left "cluster reconcile: the exact provider is absent from the cluster node's admitted prefix"
    | not direct && clusterShareDependencyKey `notElem` keys =
        Left "cluster reconcile: the exact provider share is absent from the cluster node's admitted prefix"
    | otherwise = Right ()

{- | Container-frame (@vm-project-container-2@) workload step actions. They run in
the project container, where the VM's Docker socket is mounted (kind nodes are
siblings on the VM daemon) and @kubectl@/@helm@/@kind@ resolve on @$PATH@ (baked
into the base image). Each reads the container's local @<project>.dhall@ for the
source root + resources, then drives the real reconcile — reusing the core
cluster lifecycle and the demo's registry logic. The persistent stack: a cordoned
kind cluster (at the run's own profile) → the in-cluster registry → the image (kind-loaded
+ pushed) → the web chart pod → the verified NodePort.
-}
deployKindAction :: forall configScope scope planId. ProjectConfig configScope -> StepExecution scope planId -> IO ()
deployKindAction stepCfg execution = demoConfigContext stepCfg Context.ClusterLifecycleCommand [] reconcileDemoCluster
  where
    -- The cluster reconcile of @deploy-kind@ once the command context is admitted: validate the plan, hold the provider
    -- (and, off the Direct lane, its share) running, then reconcile the cordoned cluster inside the resource budget.
    reconcileDemoCluster projectCfg ctx = do
        cfg <- resolveHostConfig
        gate <- stepExecutionPreparedGate execution >>= maybe (failLifecycle "cluster reconcile: the exact producer gate is absent") pure
        scope <- either failLifecycle pure (demoScopeProjection (stepExecutionConfigDigest execution) projectCfg)
        budgetShape <- either failLifecycle pure (demoClusterBudgetShape projectCfg)
        -- The pure derivation refuses an unfitting workload set or an unusable slice before any provider, cordon, or cluster effect.
        _ <- either (failLifecycle . ("cluster reconcile: " ++)) pure (demoClusterBudgetPlan projectCfg (stepExecutionFrame execution))
        lifetime <- either (failLifecycle . ("cluster reconcile: " ++)) pure (dependencyLifetime (preparedGateJournalVersion gate))
        let direct = Context.isExplicitLinuxGpuContainer ctx
            driver = if direct then NvkindDriver else KindDriver
            providerBackend = demoProviderBackend direct (hcSubstrate cfg)
            providerKey = clusterProviderDependencyKey
            shareKey = clusterShareDependencyKey
            providerRoute = if direct then "runtime://provider/demo-direct-readiness" else "runtime://provider/demo-vm-readiness"
            shareRoute = "runtime://provider-share/demo-vm-share-readiness"
            clusterRoute = "runtime://cluster/demo-cluster-readiness"
            scopeCommitment = demoScopeCommitment scope
            now = preparedGateJournalVersion gate
            nonce = "deploy-cluster-" <> T.pack (show now)
            clusterSlice = [(stepExecutionConfigDigest execution, stepExecutionFrame execution)]
            workload = ["project:deploy-object-store", "project:deploy-registry", "project:push-image", "core:deploy-chart"]
        either failLifecycle pure (clusterDependencyAdmission direct (stepExecutionDependencyKeys execution))
        dockerHostDataPath <-
            if direct
                then discoverDirectDockerHostDataPath cfg scope
                else pure (scopeGuestAliasTarget scope)
        opened <-
            withFreshCarriedRunningProviderDependency execution scopeCommitment providerKey providerRoute now nonce $ \plannedProvider runningProvider ->
                let reconcileCluster :: forall shareId. Maybe (ProviderShareDependency scope planId shareId) -> IO ()
                    reconcileCluster providerShare =
                        case withNodeResourceOfKind execution ClusterResourceKind (stepExecutionOperationKey execution) $ \plannedCluster ->
                            withProviderKeyForBackend providerBackend $ \budgetProviderKey ->
                                either refuseBudget id $ withExecutionClusterBudget execution plannedProvider budgetProviderKey plannedCluster budgetShape $ \_workloads _partition resourceSlice ->
                                    let ownedCluster =
                                            case withExecutionOwnedCluster execution plannedCluster plannedProvider resourceSlice driver of
                                                Left refusal -> failLifecycle (show refusal)
                                                Right base -> configureOwned base
                                        configureOwned base =
                                            case withExactPlanOwnedClusterConfig base (acceleratorPlacementForContext (hcSubstrate cfg) ctx) dockerHostDataPath (scopeInNodePath scope) (stepExecutionConfigDigest execution) projectCfg clusterSlice workload applyConfigured of
                                                Left refusal -> failLifecycle refusal
                                                Right action -> action
                                        applyConfigured configured = do
                                            installRenderedConfig (planOwnedRenderedConfigPath configured) (planOwnedClusterConfigBytes configured)
                                            discovered <- discoverStrongClusterBackend cfg configured
                                            backend <- either (failLifecycle . show) pure discovered
                                            prepared <- withPreparedClusterReconcile configured runningProvider providerShare gate $ \clusterPrepared ->
                                                let reconcileStage = do
                                                        observed <- runClusterReconcileCall backend clusterPrepared
                                                        case settleClusterReconcile Nothing clusterPrepared observed of
                                                            Left failure -> pure (Left failure)
                                                            Right settlement -> withClusterReconcileSettlement settlement settledStage foreignStage
                                                    settledStage managed receipt _ = do
                                                        carried <- carryClusterReconcileSettlement execution managed receipt
                                                        case carried of
                                                            Left failure -> pure (Left failure)
                                                            Right () -> cordonStage managed
                                                    foreignStage _ _ _ _ = failLifecycle "cluster reconcile: the cluster remains foreign"
                                                    cordonStage managed = case withPreparedClusterCordon clusterPrepared managed id of
                                                        Left failure -> pure (Left failure)
                                                        Right cordon -> do
                                                            cordoned <- runClusterCordonCall backend cordon
                                                            case settleClusterCordon cordon cordoned of
                                                                Left failure -> pure (Left failure)
                                                                Right applied -> readinessStage applied
                                                    readinessStage applied = do
                                                        readyOutcome <- pollUntilReady nodePoll "cluster reconcile: exact managed cluster readiness" (clusterReadyProbe applied) cfg
                                                        case readyOutcome of
                                                            Left failure -> failLifecycle (renderPollError failure)
                                                            Right ready -> publishStage applied ready
                                                    clusterReadyProbe applied _ = do
                                                        readyCall <- runClusterReadinessCall backend applied
                                                        pure
                                                            ( clusterReadinessProbeResult
                                                                (clusterReadinessResultView readyCall)
                                                                (settleClusterReadiness applied readyCall)
                                                            )
                                                    publishStage applied ready = do
                                                        when direct (ensureDirectNvidiaClusterRuntime cfg (demoClusterKubeconfigPath scope))
                                                        imageIdentity <- exactProjectImageIdentity cfg
                                                        case withPreparedClusterExposure applied imageIdentity (planOwnedClusterConfigExposureIntents configured) id of
                                                            Left failure -> pure (Left failure)
                                                            Right exposure -> fmap void (registerClusterRuntimeDependencyPackage backend execution scopeCommitment gate applied ready exposure clusterRoute lifetime)
                                                 in reconcileStage
                                            case prepared of
                                                Left failure -> failLifecycle (show failure)
                                                Right action -> action >>= either (failLifecycle . show) pure
                                     in ownedCluster of
                            Left failure -> failLifecycle (show failure)
                            Right action -> action
                    reconcileViaShare = do
                        openedShare <-
                            withFreshCarriedProviderShareDependency execution scopeCommitment shareKey shareRoute now (nonce <> "-share") $ \_plannedShare providerShare ->
                                reconcileCluster (Just providerShare)
                        case openedShare of
                            Left failure -> failLifecycle (show failure)
                            Right action -> action
                 in if direct then reconcileCluster Nothing else reconcileViaShare
        either (failLifecycle . show) id opened
    failLifecycle = throwIO . LifecycleFailure
    refuseBudget failure = failLifecycle ("cluster reconcile: " ++ show failure)

-- | Create the directory of the rendered cluster config and write the config bytes there.
installRenderedConfig :: FilePath -> BS.ByteString -> IO ()
installRenderedConfig path bytes = do
    createDirectoryIfMissing True (takeDirectory path)
    BS.writeFile path bytes

{- | Complete the nvkind platform contract before publishing cluster
readiness to downstream workloads. The metal Docker runtime, device-plugin
DaemonSet, and positive allocatable capacity are all prerequisites; cluster
startup alone is not accelerator readiness.
-}
ensureDirectNvidiaClusterRuntime :: HostConfig -> FilePath -> IO ()
ensureDirectNvidiaClusterRuntime cfg kubeconfig = do
    runtime <- runTool cfg Docker nvidiaRuntimeProbeArgs
    unless (nvidiaRuntimeProbeReady runtime) $
        die "cluster reconcile: Docker NVIDIA runtime probe did not report a GPU"
    runtimeClass <-
        runTool cfg Kubectl (kubectlWith kubeconfig nvidiaRuntimeClassProbeArgs)
            >>= either die pure . nvidiaRuntimeClassObserved
    unless runtimeClass $
        die "cluster reconcile: nvkind returned without its exact nvidia RuntimeClass"
    ensureNvidiaDevicePluginWith
        NvidiaDevicePluginOps
            { ndpProbeAllocatable = probeExistingAllocatable
            , ndpReconcilePlugin = do
                runOrDie cfg Helm ["repo", "add", "nvdp", "https://nvidia.github.io/k8s-device-plugin", "--force-update"]
                runOrDie cfg Helm (["--kubeconfig", kubeconfig] <> nvidiaDevicePluginHelmArgs)
            , ndpWaitPluginReady =
                runOrDie cfg Kubectl (kubectlWith kubeconfig nvidiaDevicePluginReadyArgs)
            , ndpRequireAllocatable = do
                outcome <-
                    pollUntilReady
                        nodePoll
                        "cluster reconcile: NVIDIA GPU allocatable"
                        (\c -> nvidiaAllocatableProbeResult <$> runTool c Kubectl (kubectlWith kubeconfig nvidiaAllocatableProbeArgs))
                        cfg
                case outcome of
                    Left failure -> die (renderPollError failure)
                    Right () -> putStrLn "cluster reconcile: NVIDIA device plugin and allocatable GPU are ready"
            }
  where
    probeExistingAllocatable = do
        result <- runTool cfg Kubectl (kubectlWith kubeconfig nvidiaAllocatableProbeArgs)
        case nvidiaAllocatableProbeResult result of
            ProbeReady () -> do
                putStrLn "cluster reconcile: nvidia.com/gpu is already allocatable; NVIDIA device plugin is unchanged"
                pure True
            NotReady _ -> pure False
            Unavailable reason -> die ("cluster reconcile: NVIDIA allocatable probe failed: " ++ reason)
            Failed failure -> die ("cluster reconcile: NVIDIA allocatable probe failed: " ++ show failure)
            ProbeConflicted conflict -> die ("cluster reconcile: NVIDIA allocatable probe conflicted: " ++ show conflict)

{- | Only a successful Kubernetes read with zero advertised devices is
retryable. Tool/API failures are unavailable and therefore fail the bounded
poll immediately rather than masquerading as device-plugin startup latency.
-}
nvidiaAllocatableProbeResult :: Either String (ExitCode, String, String) -> ProbeResult ()
nvidiaAllocatableProbeResult result
    | nvidiaAllocatableReady result = ProbeReady ()
nvidiaAllocatableProbeResult (Left err) = Unavailable err
nvidiaAllocatableProbeResult (Right (ExitFailure code, _, err)) =
    Unavailable ("kubectl exited " ++ show code ++ ": " ++ err)
nvidiaAllocatableProbeResult (Right (ExitSuccess, _, _)) =
    NotReady "nvidia.com/gpu is not yet allocatable"

{- | Interpret one strong-backend readiness observation for the shared bounded
poller. Startup latency is retryable only while the same managed identity is
reported not-ready. A replacement is a conflict and a probe fault is
unavailable, so neither can be mistaken for ordinary cluster startup.
-}
clusterReadinessProbeResult ::
    ClusterReadinessResultView ->
    Either ReconcileError readiness ->
    ProbeResult readiness
clusterReadinessProbeResult view settled = case (view, settled) of
    (ClusterReadinessResultReady _ _, Right readiness) -> ProbeReady readiness
    (ClusterReadinessResultReady _ _, Left failure) ->
        Failed (ProbeFailure "settle exact cluster readiness" (show failure))
    (ClusterReadinessResultNotReady _, Left (Conflict detail)) ->
        ProbeConflicted
            ( ProbeConflict
                (T.unpack (conflictExpected detail))
                (T.unpack (conflictObserved detail))
                (T.unpack (conflictRemedy detail))
            )
    (ClusterReadinessResultNotReady identity, _) ->
        NotReady ("managed cluster identity is not ready: " ++ T.unpack identity)
    (ClusterReadinessResultProbeFailed reason, _) -> Unavailable (T.unpack reason)

{- | The in-cluster OCI registry image: the single-binary, natively multi-arch
CNCF @distribution@ registry. Because it ships one multi-arch manifest, it runs on
every substrate (amd64 + arm64) with no per-component image override (a multi-pod
registry stack would otherwise need a dual-arch mirror per component).
-}
registryImage :: String
registryImage = "registry:2"

-- ---------------------------------------------------------------------------
-- S3 backing store for the in-cluster registry.
-- ---------------------------------------------------------------------------

{- | A versioned multi-architecture S3 gateway image with a persistent POSIX
backend. The registry's storage driver uses the same S3 protocol on every
substrate, while the backing PVC survives pod restarts.
-}
objectStoreImage :: String
objectStoreImage = "ghcr.io/versity/versitygw:v1.7.0"

{- | The demo's ONE finalized registry plan (§ GG, the composition-and-network-algebra phase).

Every registry and store address below is a projection of this value, so the
rendered registry configuration, the endpoint @push-image@ dials, and the
reachability the delivery strategy assumes cannot disagree — they have one
source.

The topology is the interesting part: the client is host-local (a Docker client
dialing a runtime-resolved loopback exposure) and the blob store is cluster-only. There is **no**
'HostBootstrap.Network.Reachability' constructor for that pair, because a
host-local client genuinely cannot resolve @object-store.default.svc@. So
'hostServedRegistryPlan' can only produce 'ProxyBlobs' — proxying is selected by
construction, not by remembering to set a flag.

The rendered @storage@ stanza disables redirects. The registry proxies requests
from the inspecting frame to @object-store.default.svc:9000@ inside the cluster.
-}
demoRegistryPlan :: ResolvedExposure network lifecycleScope planId clusterId service -> RegistryPlan network 'ClusterOnly lifecycleScope planId clusterId service
demoRegistryPlan = registryPlanFromExposure . resolvedLocalExposure

registryPlanFromExposure :: Exposure network lifecycleScope planId clusterId service -> RegistryPlan network 'ClusterOnly lifecycleScope planId clusterId service
registryPlanFromExposure exposure =
    builtInPlan "demo registry plan" $
        first RegistryPlanFailure (hostServedRegistryPlan (networkClientForEndpoint (exposureEndpoint exposure)) exposure demoObjectStoreEndpoint 1)

{- | The one place the in-cluster S3 gateway's authority is written down: the
store every registry plan is built over. 'registryPlanFromExposure' hands it to
the plan, so @registryPlanStore@ of every demo plan is this value and the
registry configuration renders it through @renderStorageStoreEndpoint@, while
'objectStoreClusterEndpoint' projects its authority for the step that announces
the store. A second spelling of the address anywhere in the demo is a defect.
-}
demoObjectStoreEndpoint :: Endpoint 'ClusterOnly
demoObjectStoreEndpoint =
    builtInPlan "demo object-store endpoint" (first RegistryNetworkError (clusterOnlyEndpoint "object-store.default.svc:9000"))

-- | Construction failures for the demo's own plan assembly.
data DemoRegistryPlanError
    = RegistryNetworkError NetworkError
    | RegistryPlanFailure RegistryPlanError
    deriving (Show)

builtInPlan :: String -> Either DemoRegistryPlanError a -> a
builtInPlan label = either (error . (("invalid " ++ label ++ ": ") ++) . show) id

{- | The in-cluster DNS the registry pod reaches the store's S3 API on (same
namespace) — the authority of 'demoObjectStoreEndpoint', the endpoint every
demo registry plan's store is built from, projected and never assembled
separately.
-}
objectStoreClusterEndpoint :: String
objectStoreClusterEndpoint = T.unpack (endpointAuthority demoObjectStoreEndpoint)

{- | The bucket the registry stores all its blobs/manifests in. Created idempotently
by @deploy-object-store@ before the registry starts — the s3 driver requires it to
pre-exist.
-}
registryBucket :: String
registryBucket = "registry"

{- | Fixed demo-internal S3 root credentials — also the credentials the
registry authenticates with. They live only in the in-cluster @object-store-credentials@
Secret and the bucket-init @MC_HOST_local@ env, never in Dhall, @argv@, or a
persisted host file. These are NOT the host Docker Hub credential
"HostBootstrap.Registry" governs, so that credential doctrine does not apply.
-}
objectStoreAccessKey :: String
objectStoreAccessKey = "hostbootstrap"

objectStoreSecretKey :: String
objectStoreSecretKey = "hostbootstrap-demo-secret"

{- | The registry's @config.yml@ storage stanza — the @s3@ driver ONLY. Stock
@registry:2@ ships a default config carrying a @filesystem@ driver; layering
@REGISTRY_STORAGE_S3_*@ env on top of it makes @registry:2@ refuse to start ("must
provide exactly one storage type"). So the whole config is replaced by this
ConfigMap-mounted file declaring only @s3@; the two secret keys are merged in
separately by env @secretKeyRef@ (env-over-config into this same @storage.s3@ map),
which adds credentials without introducing a second driver.
-}
registryConfigYaml :: RegistryPlan network 'ClusterOnly lifecycleScope planId clusterId service -> [String]
registryConfigYaml plan =
    [ "version: 0.1"
    , "storage:"
    , "  cache: { blobdescriptor: inmemory }"
    ]
        -- Rendered from the plan's delivery strategy, which is `Proxy` by
        -- construction for this topology. There is no independent redirect flag
        -- to get wrong: the boolean is output, never input (§ GG).
        ++ map T.unpack (renderStorageRedirect plan)
        ++ map T.unpack (renderStorageStoreEndpoint plan)
        ++ [ "    region: us-east-1"
           , "    bucket: " ++ registryBucket
           , "    forcepathstyle: true"
           , "    secure: false"
           , "http: { addr: \":5000\" }"
           , "health: { storagedriver: { enabled: true, interval: 10s, threshold: 3 } }"
           ]

{- | The in-cluster registry manifest: a @registry:2@ Deployment plus a NodePort
Service on 30500, now backed by the S3 store. The registry image stays
single-binary and multi-arch; storage is externalized so the pushed blobs
survive a registry pod restart (see 'objectStoreManifest'). Anonymous + HTTP — the resolved
loopback exposure is insecure-by-default in Docker, so @push-image@ needs no
@docker login@ and no TLS. The s3 storage stanza is supplied by the @registry-config@ ConfigMap
('registryConfigYaml') mounted over the image's default @config.yml@; only the two
S3 secrets come from the @object-store-credentials@ Secret via env.
-}
registryManifest :: RegistryPlan network 'ClusterOnly lifecycleScope planId clusterId service -> String
registryManifest plan = unlines (concat [configMapLines, deploymentLines, serviceLines])
  where
    configMapLines =
        [ "apiVersion: v1"
        , "kind: ConfigMap"
        , "metadata:"
        , "  name: registry-config"
        , "data:"
        , "  config.yml: |"
        ]
            ++ map ("    " ++) (registryConfigYaml plan)
    deploymentLines =
        [ "---"
        , "apiVersion: apps/v1"
        , "kind: Deployment"
        , "metadata:"
        , "  name: registry"
        , "  labels: { app: registry }"
        , "spec:"
        , "  replicas: 1"
        , "  selector: { matchLabels: { app: registry } }"
        , "  template:"
        , "    metadata: { labels: { app: registry } }"
        , "    spec:"
        , "      containers:"
        , "        - name: registry"
        , "          image: " ++ registryImage
        , "          imagePullPolicy: IfNotPresent"
        , -- The two S3 secrets come from the object-store-credentials Secret (env-over-
          -- config merge into storage.s3), never the ConfigMap. The non-secret s3
          -- params live in the mounted config.yml.
          "          env:"
        , "            - name: REGISTRY_STORAGE_S3_ACCESSKEY"
        , "              valueFrom: { secretKeyRef: { name: object-store-credentials, key: accesskey } }"
        , "            - name: REGISTRY_STORAGE_S3_SECRETKEY"
        , "              valueFrom: { secretKeyRef: { name: object-store-credentials, key: secretkey } }"
        , -- Gate the Service endpoints on the registry actually serving GET /v2/, so
          -- push-image cannot race a scheduled-but-not-yet-listening registry (a
          -- NodePort Service routes only to Ready pods). A generous failureThreshold
          -- tolerates a slow first (unauthenticated) registry:2 pull.
          "          readinessProbe:"
        , "            httpGet: { path: /v2/, port: 5000 }"
        , "            periodSeconds: 5"
        , "            failureThreshold: 60"
        , "          ports: [ { containerPort: 5000 } ]"
        , "          volumeMounts:"
        , "            - { name: config, mountPath: /etc/docker/registry/config.yml, subPath: config.yml, readOnly: true }"
        , "      volumes:"
        , "        - name: config"
        , "          configMap: { name: registry-config }"
        ]
    serviceLines =
        [ "---"
        , "apiVersion: v1"
        , "kind: Service"
        , "metadata:"
        , "  name: registry"
        , "spec:"
        , "  type: NodePort"
        , "  selector: { app: registry }"
        , "  ports:"
        , "    - { port: 5000, targetPort: 5000, nodePort: " ++ show registryNodePort ++ " }"
        ]

{- | The in-cluster S3 deployment the registry's @s3@ storage driver targets:
an @object-store-credentials@ Secret, an @object-store-data@ PVC (bound to
kind's default @local-path@ StorageClass, so blobs survive pod restarts but
not @project destroy@), one VersityGW POSIX-backed Deployment with @Recreate@
strategy for the RWO PVC, and a NodePort Service exposing its S3 API on 9000.
-}
objectStoreManifest :: String
objectStoreManifest = unlines (concat [secretLines, claimLines, deploymentLines, serviceLines])
  where
    secretLines =
        [ "apiVersion: v1"
        , "kind: Secret"
        , "metadata:"
        , "  name: object-store-credentials"
        , "type: Opaque"
        , "stringData:"
        , "  accesskey: " ++ objectStoreAccessKey
        , "  secretkey: " ++ objectStoreSecretKey
        ]
    claimLines =
        [ "---"
        , "apiVersion: v1"
        , "kind: PersistentVolumeClaim"
        , "metadata:"
        , "  name: object-store-data"
        , "spec:"
        , "  accessModes: [ ReadWriteOnce ]"
        , "  resources: { requests: { storage: 10Gi } }"
        ]
    deploymentLines =
        [ "---"
        , "apiVersion: apps/v1"
        , "kind: Deployment"
        , "metadata:"
        , "  name: object-store"
        , "  labels: { app: object-store }"
        , "spec:"
        , "  replicas: 1"
        , "  strategy: { type: Recreate }"
        , "  selector: { matchLabels: { app: object-store } }"
        , "  template:"
        , "    metadata: { labels: { app: object-store } }"
        , "    spec:"
        , "      containers:"
        , "        - name: object-store"
        , "          image: " ++ objectStoreImage
        , "          imagePullPolicy: IfNotPresent"
        , "          env:"
        , "            - name: ROOT_ACCESS_KEY"
        , "              valueFrom: { secretKeyRef: { name: object-store-credentials, key: accesskey } }"
        , "            - name: ROOT_SECRET_KEY"
        , "              valueFrom: { secretKeyRef: { name: object-store-credentials, key: secretkey } }"
        , "            - { name: VGW_PORT, value: ':9000' }"
        , "            - { name: VGW_BACKEND, value: posix }"
        , "            - { name: VGW_BACKEND_ARGS, value: /data }"
        , "          ports: [ { containerPort: 9000 } ]"
        , "          readinessProbe:"
        , "            tcpSocket: { port: 9000 }"
        , "            periodSeconds: 5"
        , "            failureThreshold: 30"
        , -- The registry streams multi-GiB project image layers through this
          -- S3 endpoint, so the store must have room for multipart uploads.
          "          resources:"
        , "            requests: { cpu: 250m, memory: 1Gi }"
        , "            limits: { cpu: \"2\", memory: 4Gi }"
        , "          volumeMounts:"
        , "            - { name: data, mountPath: /data }"
        , "      volumes:"
        , "        - name: data"
        , "          persistentVolumeClaim: { claimName: object-store-data }"
        ]
    serviceLines =
        [ "---"
        , "apiVersion: v1"
        , "kind: Service"
        , "metadata:"
        , "  name: object-store"
        , "spec:"
        , "  type: NodePort"
        , "  selector: { app: object-store }"
        , "  ports:"
        , "    - { name: api, port: 9000, targetPort: 9000, nodePort: " ++ show objectStoreNodePort ++ " }"
        ]

-- Phantom readiness tags (empty marker types): each names a dependency whose readiness an
-- 'ObservedReady' value records. An 'ObservedReady' is a non-authorizing observation made at
-- one boundary: it is a distinct type per dependency, so one cannot be passed where another is
-- expected, but it proves nothing about a plan or step. Plan-indexed 'Ready' is minted only by the
-- polling transition over a plan-registered probe: the image push consumes one for the registry
-- (see 'registryServingProbe', held against the carried managed handle), and the VM image build consumes one for the in-VM Docker daemon
-- (see 'dockerDaemonProbe').
data VMReady

data ObjectStoreReady

-- The durable-share readiness order (§ CC/§ DD): the VM answers ('VMReady'), then
-- the network is up ('NetworkReady'), then the host-backed share is a writable
-- guest directory ('DurableShareMounted') — only then can the alias be minted.
-- Each tag is distinct, so alias reconciliation requiring 'Ready DurableShareMounted'
-- cannot run before 'awaitDurableShareMounted' observed the mount, which itself
-- records the 'ObservedReady NetworkReady' 'waitVMNetwork' returns: the ordering is
-- carried by those non-authorizing observations, not by a plan-indexed proof.
data NetworkReady

data DurableShareMounted

type PollProbe a = HostConfig -> IO (ProbeResult a)

{- | The demo's readiness probes and rollout waits share these small combinators over
"HostBootstrap.Readiness". 'exitZeroProbe' treats an exit-0 run as ready; 'stdoutProbe'
additionally carries the captured stdout so rollout progress still prints; 'reachProbe'
folds a @curl@ into a lift frame; 'pollRolloutOrDie' is the rollout-style wait — poll,
echo a retry note between attempts and the probe's stdout on success, die on timeout.
-}
exitZeroProbe :: HostTool -> [String] -> PollProbe ()
exitZeroProbe tool args c = classify <$> runTool c tool args
  where
    classify (Right (ExitSuccess, _, _)) = ProbeReady ()
    classify _ = NotReady "command has not succeeded"

stdoutProbe :: HostTool -> [String] -> PollProbe String
stdoutProbe tool args c = classify <$> runTool c tool args
  where
    classify (Right (ExitSuccess, out, _)) = ProbeReady out
    classify _ = NotReady "command has not succeeded"

{- | The registry's plan probe: @GET /v2/@ must answer, and the live Deployment
must be the generation on the managed handle the consumer carries.
-}
registryServingProbe ::
    LiftContext ->
    String ->
    IO (Either String RegistryDeploymentObservation) ->
    ResourceHandle scope planId id RegistryResource Managed phase ->
    PollProbe (BackendReady ())
registryServingProbe frame endpoint observe handle c = do
    answered <- reachProbe frame ("http://" ++ endpoint ++ "/v2/") c
    case answered of
        ProbeReady () -> either NotReady (registryServingReport handle) <$> observe
        NotReady reason -> pure (NotReady reason)
        Unavailable reason -> pure (Unavailable reason)
        ProbeConflicted conflict -> pure (ProbeConflicted conflict)
        Failed failure -> pure (Failed failure)

{- | The in-VM Docker daemon's @docker info@ answer as a plan probe's observation, again at the
first generation: the demo registers no managed handle for the daemon it installs.
-}
dockerDaemonProbe ::
    SubstrateProvider ->
    ResourceHandle scope planId id DockerResource Managed phase ->
    PollProbe (BackendReady ())
dockerDaemonProbe provider handle c = case demoGuestArgv provider dockerInfoArgs of
    Left refusal -> pure (Unavailable ("guest Docker readiness is unsupported: " ++ show refusal))
    Right (tool, args) -> do
        answered <- exitZeroProbe tool args c
        case answered of
            ProbeReady () -> either Unavailable (dockerDaemonReport handle) <$> readDockerDaemon c provider
            NotReady reason -> pure (NotReady reason)
            Unavailable reason -> pure (Unavailable reason)
            ProbeConflicted conflict -> pure (ProbeConflicted conflict)
            Failed failure -> pure (Failed failure)

-- | One read of the in-VM daemon's service, which carries the start instant that is its generation.
readDockerDaemon :: HostConfig -> SubstrateProvider -> IO (Either String DockerDaemonObservation)
readDockerDaemon cfg provider = do
    answered <- captureInVMStdout cfg provider ("systemctl" : dockerDaemonServiceArgs)
    pure (answered >>= either (Left . T.unpack) Right . parseDockerDaemonObservation)

-- | The operation key of the Docker resource the plan names: the demo's @ensure-docker@ node.
demoDockerResourceKey :: T.Text
demoDockerResourceKey = "core:ensure-docker"

-- | The operation key of the registry resource the plan names: the demo's @deploy-registry@ step.
demoRegistryResourceKey :: T.Text
demoRegistryResourceKey = "project:deploy-registry"

reachProbe :: LiftContext -> String -> PollProbe ()
reachProbe frame url c = classify <$> liftLeaf c frame (reachLeaf url)
  where
    classify (Right (ExitSuccess, _, _)) = ProbeReady ()
    classify _ = NotReady "endpoint has not answered"

pollRolloutOrDie :: HostConfig -> PollPolicy -> String -> String -> PollProbe String -> IO ()
pollRolloutOrDie cfg pol retryNote failMsg probe = do
    outcome <- pollUntilReadyWith pol failMsg (const (putStrLn retryNote)) probe cfg
    either (const (die failMsg)) (\out -> unless (null out) (putStr out)) outcome

{- | @deploy-object-store@ (the demo's contributed workload step, ordered BEFORE
@deploy-registry@): stand up the S3 backing store, wait for it Ready, and
create the registry bucket idempotently. The @s3@ driver requires the bucket to
pre-exist, so this completes fully before the registry pod schedules.
-}

{- | An in-cluster workload node's cluster object on a VM chain: the demo's
named Deployment (@object-store@ or @registry@) in the default namespace of the
container's Kind cluster, at that cluster's state directory as the provider
guest sees it, where the root reads it. The Direct chain declares only
'demoDirectRegistryObjectDescription'. 'requireDeclaredDemoCluster' refuses any
other VM-chain cluster.
-}
demoClusterObjectDescription :: DemoScopeProjection -> T.Text -> Step.ClusterObjectProbeDescription
demoClusterObjectDescription scope =
    Step.ClusterObjectProbeDescription
        (hostClusterStateDirectory scope)
        (T.pack (clusterName (containerPlanAt (scopeClusterProfile scope) False containerSourceRoot)))
        "default"
        "deployment"

{- | The cluster node's identity object on a VM chain: the Kind cluster's
@kube-system@ namespace, whose UID the cluster's own API server assigned when it
was created, at the same guest-side state directory as its workloads.
-}
demoClusterIdentityDescription :: DemoScopeProjection -> Step.ClusterObjectProbeDescription
demoClusterIdentityDescription scope =
    let Step.ClusterObjectProbeDescription state cluster _ _ _ = demoClusterObjectDescription scope ""
     in Step.ClusterObjectProbeDescription state cluster "kube-system" "namespace" "kube-system"

{- | The Direct chain's one retained cluster object, the registry Deployment, at
the cluster's state directory as the direct project container sees it. The
reverse that releases the registry record runs there; the root cannot reach it
and does not read it.
-}
demoDirectRegistryObjectDescription :: DemoScopeProjection -> Step.ClusterObjectProbeDescription
demoDirectRegistryObjectDescription scope =
    Step.ClusterObjectProbeDescription
        (guestProfileDataPath profile containerSourceRoot Posix.</> "cluster" Posix.</> "nvkind" Posix.</> "state")
        (T.pack (clusterName (containerPlanAt profile True containerSourceRoot)))
        "default"
        "deployment"
        "registry"
  where
    profile = scopeClusterProfile scope

-- | Refuse a VM-chain workload whose actual cluster is not the declared one.
requireDeclaredDemoCluster :: String -> DemoScopeProjection -> IO ()
requireDeclaredDemoCluster label scope = do
    let actual = containerPlan scope
        Step.ClusterObjectProbeDescription _ declaredCluster _ _ _ = demoClusterObjectDescription scope ""
        differsFromDeclared = clusterDriver actual /= KindDriver || declaredCluster /= T.pack (clusterName actual)
    when (not (scopeExplicitGpu scope) && differsFromDeclared) $
        die (label <> ": the actual cluster differs from the declared cluster")

deployObjectStoreAction :: ProjectConfig configScope -> StepExecution scope planId -> IO ()
deployObjectStoreAction stepCfg execution = demoAction stepCfg Context.ClusterLifecycleCommand [] $ do
    cfg <- resolveHostConfig
    scope <- stepScopeProjection stepCfg execution
    requireDeclaredDemoCluster "deploy-object-store" scope
    withDemoServiceExposure stepCfg execution "deploy-object-store" "object-store" $
        installObjectStore cfg (demoClusterKubeconfigPath scope)

-- | Apply the object-store manifest, wait for its rollout, and create the registry bucket through the exposed S3 endpoint.
installObjectStore :: HostConfig -> FilePath -> Exposure network scope planId clusterId service -> IO ()
installObjectStore cfg kubeconfig exposure = do
    runOrDieStdin cfg Kubectl (kubectlWith kubeconfig ["apply", "-f", "-"]) objectStoreManifest
    objectStoreReady <- waitObjectStoreRollout cfg kubeconfig
    ensureRegistryBucket objectStoreReady cfg (T.unpack (endpointAuthority (exposureEndpoint exposure)))
    putStrLn
        ( "deploy-object-store: S3 store ready at "
            ++ objectStoreClusterEndpoint
            ++ "; registry bucket '"
            ++ registryBucket
            ++ "' present"
        )

{- | Poll @kubectl rollout status deployment/object-store@ to Ready with backoff
(the peer of 'waitRegistryRollout'), tolerating a slow first image pull.
-}
waitObjectStoreRollout :: HostConfig -> FilePath -> IO (ObservedReady ObjectStoreReady)
waitObjectStoreRollout cfg kubeconfig = do
    outcome <-
        awaitObservedReadyWith
            rolloutPoll
            "deploy-object-store"
            (const (putStrLn "deploy-object-store: S3 store not Ready yet; retrying"))
            (stdoutProbe Kubectl (kubectlWith kubeconfig ["rollout", "status", "deployment/object-store", "--timeout=60s"]))
            cfg
    either (const (die "deploy-object-store: S3 store deployment did not become Ready")) pure outcome

{- | Create the registry bucket through S3 with @mc mb --ignore-existing@ (idempotent,
so a re-run of @project up@ is safe). Runs from the container frame — the
base-derived project image ships @mc@ — reaching the store over the loopback NodePort,
the same idiom @push-image@ uses for the registry. The credentials travel in the
@MC_HOST_local@ env (mc auto-registers the alias from it), never in @argv@. Bounded
retry covers the window between pod-Ready and its S3 endpoint accepting a
MakeBucket.
-}
ensureRegistryBucket :: ObservedReady ObjectStoreReady -> HostConfig -> String -> IO ()
ensureRegistryBucket _objectStoreReady cfg endpoint = do
    -- The credential is in the process environment only while the one @mc mb@ run needs it:
    -- the interpreter has no per-command environment overlay, so the setting is bracketed.
    setEnv "MC_HOST_local" credentialUrl
    -- The @Ready ObjectStoreReady@ witness proves the store rolled out before we make the
    -- bucket, so the @s3@ driver's "bucket must pre-exist" invariant is a type
    -- dependency here, not a comment.
    ( pollRolloutOrDie
            cfg
            rolloutPoll
            "deploy-object-store: S3 endpoint not ready for bucket create; retrying"
            "deploy-object-store: could not create the registry bucket"
            (stdoutProbe Mc ["mb", "--ignore-existing", "local/" ++ registryBucket])
        )
        `finally` unsetEnv "MC_HOST_local"
  where
    credentialUrl = "http://" ++ objectStoreAccessKey ++ ":" ++ objectStoreSecretKey ++ "@" ++ endpoint

{- | @deploy-registry@ (the demo's contributed workload step): stand up the
in-cluster OCI registry the @push-image@ step pushes to. A single @registry:2@
Deployment + NodePort Service applied with @kubectl@ (no Helm, no multi-pod
chart), the Deployment then waited to Ready. The pod pulls @registry:2@ from
Docker Hub itself: containerd on the node selects the node platform from the
multi-arch manifest, whereas @kind load docker-image@ cannot pre-load a
multi-arch image (its @ctr import --all-platforms@ fails "content digest not
found"). @registry:2@ is natively multi-arch, so one manifest serves every
substrate with no component overrides.
-}
deployRegistryAction :: ProjectConfig configScope -> StepExecution scope planId -> IO ()
deployRegistryAction stepCfg execution = demoAction stepCfg Context.ClusterLifecycleCommand [] $ do
    cfg <- resolveHostConfig
    scope <- stepScopeProjection stepCfg execution
    requireDeclaredDemoCluster "deploy-registry" scope
    -- Apply the registry Deployment + NodePort and wait for the rollout. The pod
    -- pulls registry:2 from Docker Hub itself — NOT `kind load docker-image`, which
    -- cannot pre-load a multi-arch image (its `ctr import --all-platforms` fails
    -- "content digest not found"). containerd on the node selects the node platform
    -- from registry:2's multi-arch manifest on pull. The demo's own single-arch
    -- project image is still delivered locally by push-image's `kind load`.
    withDemoServiceExposure stepCfg execution "deploy-registry" "registry" $
        deployExposedRegistry stepCfg execution cfg (demoClusterKubeconfigPath scope)

-- | Acquire the registry Deployment for one resolved exposure and report the endpoint it serves.
deployExposedRegistry ::
    ProjectConfig configScope ->
    StepExecution scope planId ->
    HostConfig ->
    FilePath ->
    Exposure network scope planId clusterId service ->
    IO ()
deployExposedRegistry stepCfg execution cfg kubeconfig exposure = do
    let plan = registryPlanFromExposure exposure
    acquireDemoRegistry stepCfg execution cfg kubeconfig (registryManifest plan)
    putStrLn ("deploy-registry: in-cluster registry rollout complete at http://" ++ registryEndpoint plan)

{- | Acquire the registry Deployment as the plan's managed registry resource.
The cluster handle and its dependency probe come from the cluster readiness this
node obtains, the Deployment is applied inside the prepared acquisition, and the
managed record is carried to the push.
-}
acquireDemoRegistry ::
    forall configScope scope planId.
    ProjectConfig configScope ->
    StepExecution scope planId ->
    HostConfig ->
    FilePath ->
    String ->
    IO ()
acquireDemoRegistry stepCfg execution cfg kubeconfig manifest = do
    gate <- stepExecutionPreparedGate execution >>= maybe (die "deploy-registry: the exact producer gate is absent") pure
    scope <- stepScopeProjection stepCfg execution
    let now = preparedGateJournalVersion gate
        route = "runtime://cluster/demo-cluster-readiness"
        nonce = "deploy-registry-acquire-" <> T.pack (show now)
        opened =
            withNodeResourceOfKind execution RegistryResourceKind demoRegistryResourceKey $ \registry ->
                withNodeResourceOfKind execution ClusterResourceKind demoClusterResourceKey (acquireOnCluster registry)
        acquireOnCluster ::
            forall registryId registryFrame clusterId clusterFrame.
            PlannedResource scope planId registryId RegistryResource registryFrame ->
            PlannedResource scope planId clusterId ClusterResource clusterFrame ->
            IO ()
        acquireOnCluster registry cluster = do
            fresh <- withFreshClusterRuntimeDependency execution (demoScopeCommitment scope) cluster demoClusterResourceKey route now nonce $ \readiness _resolved ->
                applyOnReady registry cluster readiness
            either (die . show) id fresh
        applyOnReady ::
            forall registryId registryFrame clusterId clusterFrame phase.
            PlannedResource scope planId registryId RegistryResource registryFrame ->
            PlannedResource scope planId clusterId ClusterResource clusterFrame ->
            ClusterReadiness scope planId clusterId phase ->
            IO ()
        applyOnReady registry cluster readiness = do
            prior <- readDemoRegistry cfg kubeconfig >>= either die (pure . registryDeploymentGeneration)
            prepared <- withPreparedReadyRegistryDeployment execution registry cluster readiness prior (T.pack ("demo-registry-" ++ show now)) gate $ \observed operation preconditions -> do
                after <- applyRegistryManifest cfg kubeconfig manifest
                settleApplied execution prior after observed operation preconditions
            either (die . show) id prepared
        settleApplied owner prior after observed operation preconditions =
            case settleRegistryDeployment observed operation preconditions prior after of
                Left failure -> die (show failure)
                Right settlement ->
                    withReconcileResult
                        settlement
                        (\managed receipt _ -> carryManagedResourceSettlement owner managed receipt "registry-deployment-v1" >>= either (die . show) pure)
                        (\_ _ -> die "deploy-registry: the registry Deployment remains foreign")
    case opened of
        Right (Right action) -> action
        Right (Left failure) -> die (show failure)
        Left failure -> die (show failure)

-- | Apply the registry manifest, wait for the rollout, and read the Deployment back.
applyRegistryManifest :: HostConfig -> FilePath -> String -> IO RegistryDeploymentObservation
applyRegistryManifest cfg kubeconfig manifest = do
    runOrDieStdin cfg Kubectl (kubectlWith kubeconfig ["apply", "-f", "-"]) manifest
    -- Poll the rollout with backoff: the pod's first unauthenticated
    -- registry:2 pull can exceed a fixed window under Docker Hub load.
    waitRegistryRollout cfg kubeconfig
    readDemoRegistry cfg kubeconfig >>= either die pure

-- | One read of the live registry Deployment; only @(NotFound)@ reads as absence.
readDemoRegistry :: HostConfig -> FilePath -> IO (Either String RegistryDeploymentObservation)
readDemoRegistry cfg kubeconfig = do
    answered <- runToolWithStdin cfg Kubectl (kubectlWith kubeconfig ["get", "deployment/registry", "-o", registryDeploymentStatusJsonPath]) ""
    pure $ case answered of
        Right (ExitSuccess, out, _) -> either (Left . T.unpack) Right (parseRegistryDeploymentObservation out)
        Right (ExitFailure _, _, err)
            | registryDeploymentNotFound err -> Right RegistryDeploymentAbsent
            | otherwise -> Left ("the registry Deployment could not be read: " ++ err)
        Left failure -> Left ("the registry Deployment could not be read: " ++ failure)

{- | Poll @kubectl rollout status deployment/registry@ to Ready with backoff,
tolerating a slow first registry:2 pull. Each attempt waits up to 60 s; @n@
attempts with a 5 s backoff give generous headroom, then a final failure dies so a
genuinely stuck rollout still surfaces.
-}
waitRegistryRollout :: HostConfig -> FilePath -> IO ()
waitRegistryRollout cfg kubeconfig =
    pollRolloutOrDie
        cfg
        rolloutPoll
        "deploy-registry: registry not Ready yet (kubelet still pulling registry:2); retrying"
        "deploy-registry: registry deployment did not become Ready"
        (stdoutProbe Kubectl (kubectlWith kubeconfig ["rollout", "status", "deployment/registry", "--timeout=60s"]))

loadProjectImageIntoKind :: Bool -> HostConfig -> String -> IO ()
loadProjectImageIntoKind wslGuest cfg name =
    if wslGuest
        then attempt (3 :: Int)
        else runOrDie cfg Kind args
  where
    args = ["load", "docker-image", demoProjectImage, "--name", name]
    importFailure code remaining = "kind image import failed (exit " ++ show code ++ ", attempts remaining " ++ show remaining ++ "):\n"
    attempt remaining = do
        result <- runToolWithStdin cfg Kind args ""
        case result of
            Right (ExitSuccess, out, _) -> unless (null out) (hPutStr stderr out)
            Right (ExitFailure n, out, err) -> do
                hPutStr stderr (importFailure n (remaining - 1))
                unless (null out) (hPutStr stderr out)
                unless (null err) (hPutStr stderr err)
                hFlush stderr
                if remaining > 1
                    then attempt (remaining - 1)
                    else throwIO (LifecycleFailure ("kind load docker-image failed (exit " ++ show n ++ ")"))
            Left failure -> throwIO (LifecycleFailure failure)

pushImageAction :: forall configScope scope planId. ProjectConfig configScope -> StepExecution scope planId -> IO ()
pushImageAction stepCfg execution = demoContext stepCfg Context.ProjectCommand [] $ \ctx -> do
    cfg <- resolveHostConfig
    let wslGuest = any ((== Context.Wsl2VMProvider) . Context.topologyProvider) (Context.topologyFrames ctx)
    -- Load the image into the kind nodes (so the web chart pod's IfNotPresent pull
    -- resolves without a registry round-trip), then also push it to the in-cluster
    -- registry (the capability the demo demonstrates). The runtime-resolved
    -- loopback registry is insecure-by-default in Docker, and @registry:2@ is
    -- anonymous, so the HTTP endpoint needs no @docker login@ and no TLS.
    withDemoServiceExposure stepCfg execution "push-image" "registry" (pushThroughExposure cfg wslGuest)
  where
    -- Load the project image into kind, prove the registry's blob route, and push the image twice through the exposure.
    pushThroughExposure :: forall network clusterId service. HostConfig -> Bool -> Exposure network scope planId clusterId service -> IO ()
    pushThroughExposure cfg wslGuest exposure = do
        let plan = registryPlanFromExposure exposure
            endpoint = registryEndpoint plan
        scope <- stepScopeProjection stepCfg execution
        loadProjectImageIntoKind wslGuest cfg (clusterName (containerPlan scope))
        let ref = endpoint ++ "/" ++ demoImageRepository ++ ":" ++ demoImageTag
            kubeconfig = demoClusterKubeconfigPath scope
        -- Poll GET /v2/ on the registry NodePort from this frame through a probe
        -- minted for the plan's own registry resource: the tag-and-push does not race
        -- a scheduled-but-not-yet-serving registry (the readinessProbe gates the Service
        -- endpoints; this confirms it answers here too), and the plan-indexed `Ready`
        -- the blob route consumes can authorize no other plan's or resource's registry.
        --
        -- `/v2/` answering proves the registry PROCESS is listening; it says nothing
        -- about whether a blob can actually be fetched by THIS client (§ GG). So
        -- prove the blob route before pushing: upload one canary blob, then HEAD it
        -- and classify the answer against the plan's delivery strategy. A registry
        -- that redirects a host-local client to the cluster-only store answers 307
        -- here and the push is refused, instead of succeeding and leaving an image
        -- nobody can pull.
        route <- awaitRegistryRoute plan cfg kubeconfig
        runOrDie cfg Docker ["tag", demoProjectImage, ref]
        firstPush <- pushImageBlob plan route cfg kubeconfig ref
        -- A repeated push of the image just pushed must settle without a new upload and
        -- leave the tag at the same digest, so a registry that re-accepts content it
        -- already holds is observed here rather than assumed.
        secondPush <- pushImageBlob plan route cfg kubeconfig ref
        either (\failure -> die ("push-image: " ++ failure)) pure (repeatedPushVerdict firstPush secondPush)
        putStrLn ("push-image: kind-loaded " ++ demoProjectImage ++ " and pushed " ++ ref)
    -- Settle the blob route through the plan's own registry resource, once a probe minted for it sees @/v2/@ answer.
    awaitRegistryRoute ::
        forall network clusterId service.
        RegistryPlan network 'ClusterOnly scope planId clusterId service ->
        HostConfig ->
        FilePath ->
        IO (ReadyBlobRoute network 'ClusterOnly scope planId clusterId service)
    awaitRegistryRoute plan cfg kubeconfig = do
        carried <-
            either (die . show) pure $
                withNodeResourceOfKind execution RegistryResourceKind demoRegistryResourceKey $ \registry ->
                    withCarriedManagedResourceOfKind execution registry (serveRegistry registry)
        carried >>= either (die . show) id
      where
        endpoint = registryEndpoint plan
        serveRegistry ::
            forall registryId registryFrame phase.
            PlannedResource scope planId registryId RegistryResource registryFrame ->
            ResourceHandle scope planId registryId RegistryResource Managed phase ->
            IO (ReadyBlobRoute network 'ClusterOnly scope planId clusterId service)
        serveRegistry registry handle =
            withPlanProbe RegistryServingProbe registry (registryServingProbe localContext endpoint (readDemoRegistry cfg kubeconfig) handle) $ \probe -> do
                serving <- awaitManagedPlanReady reachPoll ("push-image: registry /v2/ at " ++ endpoint) handle probe cfg
                registryServing <- either servingFailure pure serving
                awaitBlobRoute stepCfg execution plan registryServing cfg
          where
            servingFailure failure = die ("push-image: in-cluster registry is not serving at " ++ endpoint ++ ": " ++ show failure)

{- | The transient @docker push@ failure markers a bounded retry safely absorbs:
the digest/blob-upload races and connection blips that occur under registry load.
A push is idempotent (it re-uploads only the missing blobs and re-verifies each
digest), so retrying these is safe; anything else is a deterministic failure that
must surface immediately, not be retried. Pure, so the classifier is unit-tested.
-}
isTransientPushError :: String -> Bool
isTransientPushError s = any (`isInfixOf` s) markers
  where
    markers =
        [ "provided digest did not match uploaded content"
        , "blob upload unknown"
        , "blob upload invalid"
        , "connection refused"
        , "connection reset"
        , "i/o timeout"
        , "TLS handshake timeout"
        , "unexpected EOF"
        , "500 Internal Server Error"
        , "502 Bad Gateway"
        , "503 Service Unavailable"
        ]

{- | The canary blob the route proof is taken over: the one-byte blob
'canaryBlobPayload', whose SHA-256 digest is a constant. Uploading it is
idempotent — a registry that already has it answers the same way — so a re-run
neither accumulates garbage nor needs cleanup.
-}
canaryBlobDigest :: String
canaryBlobDigest =
    "sha256:ca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb"

{- | The canary's bytes: the single byte @a@, whose digest is
'canaryBlobDigest'. One byte rather than zero, and a real @PATCH@ rather than a
body on the final @PUT@, because the S3 driver rejects a multipart upload with
no parts.
-}
canaryBlobPayload :: String
canaryBlobPayload = "a"

canaryBlobRepository :: String
canaryBlobRepository = demoImageRepository

{- | Prove the plan's blob route works from this frame, minting the
'ReadyBlobRoute' @push-image@ requires.

Consumes the @/v2/@ readiness witness, so the route can never be probed before
the registry answers at all — but it deliberately does not TRUST it: a listening
process is not a working delivery path.
-}
awaitBlobRoute ::
    ProjectConfig configScope ->
    StepExecution scope planId ->
    RegistryPlan network 'ClusterOnly lifecycleScope routePlanId clusterId service ->
    Ready scope planId registryId RegistryResource RegistryReady ->
    HostConfig ->
    IO (ReadyBlobRoute network 'ClusterOnly lifecycleScope routePlanId clusterId service)
awaitBlobRoute stepCfg execution plan _serving cfg = do
    let endpoint = registryEndpoint plan
        base = "http://" ++ endpoint ++ "/v2/" ++ canaryBlobRepository ++ "/blobs/"
        headUrl = base ++ canaryBlobDigest
    let seedCanary attemptsLeft = do
            -- Step 1: open an upload session and read its Location.
            opened <-
                pollUntilReadyWith
                    reachPoll
                    ("push-image: opening the canary blob upload at " ++ endpoint)
                    (const (pure ()))
                    (\c -> classifyUploadStep <$> liftLeaf c localContext (blobUploadSessionLeaf (base ++ "uploads/")))
                    cfg
            headers <-
                either
                    (const (die ("push-image: the registry did not open a blob upload at " ++ endpoint)))
                    pure
                    opened
            session <-
                maybe
                    (die ("push-image: the blob upload session carried no Location at " ++ endpoint))
                    pure
                    (uploadSessionUrl endpoint headers)
            -- Step 2: send the bytes. Required even for one byte: without it the S3
            -- driver completes a multipart upload with no parts.
            patched <-
                pollUntilReadyWith
                    reachPoll
                    ("push-image: sending the canary blob bytes at " ++ endpoint)
                    (const (pure ()))
                    (\c -> classifyUploadStep <$> liftLeaf c localContext (blobUploadPatchLeaf canaryBlobPayload session))
                    cfg
            patchHeaders <-
                either
                    (const (die ("push-image: the registry did not accept the canary blob bytes at " ++ endpoint)))
                    pure
                    patched
            committed <-
                maybe
                    (die ("push-image: the blob upload carried no next Location at " ++ endpoint))
                    pure
                    (uploadSessionUrl endpoint patchHeaders)
            -- Step 3: commit with the digest. Idempotent: re-seeding the same blob
            -- answers 201 again.
            uploaded <-
                awaitObservedReady
                    reachPoll
                    ("push-image: seeding the route canary blob at " ++ endpoint)
                    (\c -> classifyExit <$> liftLeaf c localContext (blobUploadFinishLeaf (withDigestQuery committed canaryBlobDigest)))
                    cfg
            case uploaded of
                Right _ -> pure ()
                Left _
                    | attemptsLeft > (1 :: Int) -> do
                        -- A failed commit consumed its upload session: restart from a fresh one
                        -- rather than re-PUT a session URL the registry has already closed.
                        putStrLn "push-image: the canary commit failed; restarting from a fresh upload session"
                        seedCanary (attemptsLeft - 1)
                    | otherwise -> die ("push-image: could not seed the blob-route canary at " ++ endpoint)
    seedCanary 3
    let headCanary = do
            observed <-
                pollUntilReadyWith
                    reachPoll
                    ("push-image: blob route for " ++ endpoint)
                    (const (pure ()))
                    (\c -> classifyStdout <$> liftLeaf c localContext (blobHeadLeaf headUrl))
                    cfg
            either
                (const (die ("push-image: the registry did not answer a blob HEAD at " ++ endpoint)))
                pure
                observed
    -- The relay inspection is run for this probe, after the blob HEAD's preconditions and
    -- never reusing the one the plan was built from, so a relay, generation, or operation
    -- that differs from the plan's is observed and refused rather than copied.
    withDemoResolvedExposure stepCfg execution "push-image-route" "registry" $ \resolved ->
        headCanary >>= settleBlobHeadAnswer plan resolved
  where
    classifyExit (Right (ExitSuccess, _, _)) = ProbeReady ()
    classifyExit _ = NotReady "the canary upload has not succeeded"
    classifyStdout (Right (ExitSuccess, out, _)) = ProbeReady out
    classifyStdout _ = NotReady "the blob HEAD has not answered"
    classifyUploadStep (Right (ExitSuccess, out, _))
        | maybe False (>= 500) (responseStatus out) = NotReady "the registry answered a 5xx; retrying"
        | otherwise = ProbeReady out
    classifyUploadStep _ = NotReady "the blob upload step has not answered"

{- | Read the blob HEAD answer against the freshly resolved exposure and settle the plan's blob
route from it, refusing the push when the answer cannot be read or the route is not proved.
-}
settleBlobHeadAnswer ::
    RegistryPlan network 'ClusterOnly lifecycleScope routePlanId clusterId service ->
    ResolvedExposure resolvedNetwork resolvedScope resolvedPlanId resolvedClusterId resolvedService ->
    String ->
    IO (ReadyBlobRoute network 'ClusterOnly lifecycleScope routePlanId clusterId service)
settleBlobHeadAnswer plan resolved raw = do
    observation <-
        either
            (\err -> die ("push-image: could not read the blob-route answer: " ++ show err))
            pure
            (blobRouteObservation plan resolved (BlobHeadProbe (T.pack canaryBlobDigest)) (T.pack raw))
    either
        (\err -> die ("push-image: refusing to push — " ++ show err))
        pure
        (settleBlobRoute plan observation)

{- | Append the @digest@ parameter to an upload @Location@, joining with @?@ when the URL carries
no query yet and @&@ when it does (@registry:2@ always sends one; the API does not promise it).
Pure, so it is unit-tested.
-}
withDigestQuery :: String -> String -> String
withDigestQuery location digest =
    location ++ (if '?' `elem` location then "&" else "?") ++ "digest=" ++ digest

{- | The HTTP status code of the first status line in a @curl -D -@ header dump, so a 5xx from
the registry is retried as not-ready rather than read for a @Location@ it does not carry. Pure,
so it is unit-tested.
-}
responseStatus :: String -> Maybe Int
responseStatus headers =
    case [code | line <- lines headers, ("HTTP/" : rest) <- [words' line], Just code <- [statusOf rest]] of
        [] -> Nothing
        codes -> Just (last codes)
  where
    words' line = case break (== ' ') (dropWhile isSpace line) of
        (proto, remainder) | "HTTP/" `isPrefixOf` proto -> "HTTP/" : words remainder
        _ -> []
    statusOf (code : _) | length code == 3, all isDigit code = Just (read code)
    statusOf _ = Nothing

{- | Extract the upload session URL from the @POST@ response headers.

@registry:2@ answers with an absolute @Location@, but the registry API permits a
relative one, so a relative value is resolved against the endpoint this frame
dialled rather than assumed. Pure, so it is unit-tested.
-}
uploadSessionUrl :: String -> String -> Maybe String
uploadSessionUrl endpoint headers =
    case [value | line <- lines headers, Just value <- [locationOf line]] of
        [] -> Nothing
        (value : _)
            | "http://" `isPrefixOf` value || "https://" `isPrefixOf` value -> Just value
            | otherwise -> Just ("http://" ++ endpoint ++ value)
  where
    locationOf raw = case words (map toLower raw) of
        ("location:" : _) -> case words raw of
            (_ : value : _) -> Just (dropWhileEnd isSpace value)
            _ -> Nothing
        _ -> Nothing

{- | Retry @docker push@ **only** for the transient registry class
('isTransientPushError'); a non-transient failure dies immediately with the
registry's full diagnostics rather than burning the retry budget on a deterministic
error. The retries are bounded by the policy-bounded poll ('pushPoll'), not a counter; when
the budget is spent the poll's @PollTimeout@ is rendered by 'renderPollError' after the cluster
diagnostics, and there is no final unclassified 'runOrDie'.

It consumes the 'ReadyBlobRoute' and checks it against the plan it pushes through, so a
push cannot be attempted for a registry whose blob delivery has not been proved to work
from this client, or for a replacement plan the route was not settled for.
-}
pushImageBlob ::
    RegistryPlan network 'ClusterOnly lifecycleScope planId clusterId service ->
    ReadyBlobRoute network 'ClusterOnly lifecycleScope planId clusterId service ->
    HostConfig ->
    FilePath ->
    String ->
    IO String
pushImageBlob plan route cfg kubeconfig ref = do
    either (\e -> die ("push-image: the blob route was settled for a different plan: " ++ show e)) pure (readyBlobRouteFor plan route)
    outcome <- pollUntilReadyWith pushPoll "push-image" backoffNote pushProbe cfg
    either (\e -> dumpPushDiagnostics cfg kubeconfig >> die (renderPollError e)) (\out -> emitProgress out >> pure out) outcome
  where
    -- The 'push-image' label is prepended to a 'Failed' message by 'pollStep', so
    -- the rendered non-transient / could-not-run errors read exactly as before.
    pushProbe c = classify <$> runToolWithStdin c Docker ["push", ref] ""
    classify (Right (ExitSuccess, out, _)) = ProbeReady out
    classify (Right (ExitFailure code, out, err))
        | isTransientPushError (out ++ err) = NotReady "registry push reported a transient error"
        | otherwise = Failed (ProbeFailure "docker push" detail)
      where
        detail = "exit " ++ show code ++ " (non-transient)\n" ++ out ++ err
    classify (Left err) = Failed (ProbeFailure "docker push" ("could not run: " ++ err))
    backoffNote _ = putStrLn "push-image: transient registry error; retrying after backoff"
    emitProgress out = unless (null out) (putStr out)

-- | The repository the demo pushes its project image to on the in-cluster registry.
demoImageRepository :: String
demoImageRepository = "library/hostbootstrap-demo"

-- | The one tag the demo pushes.
demoImageTag :: String
demoImageTag = "demo"

{- | The manifest digest a @docker push@ reports on its final line (@<tag>: digest:
sha256:<hex> size: <n>@), when it reports a well-formed one. Pure, so it is unit-tested.
-}
pushedDigestOf :: String -> Maybe String
pushedDigestOf output =
    case [candidate | wordsOnLine <- map words (lines output), ("digest:" : candidate : _) <- tails wordsOnLine, isSha256Digest candidate] of
        [] -> Nothing
        candidates -> Just (last candidates)

-- | A @sha256:@ digest of exactly 64 lowercase hexadecimal digits.
isSha256Digest :: String -> Bool
isSha256Digest candidate = case stripPrefixOf "sha256:" candidate of
    Just hex -> length hex == 64 && all (\c -> isDigit c || c >= 'a' && c <= 'f') hex
    Nothing -> False
  where
    stripPrefixOf prefix text
        | prefix `isPrefixOf` text = Just (drop (length prefix) text)
        | otherwise = Nothing

{- | The decision over a first push and the repeated push of the same image: both report
the same manifest digest, and the repeated one uploads no layer (@docker push@ prints
@Pushed@ for each layer it sends and @Layer already exists@ or @Mounted from@ for one the
registry holds). Pure, so it is unit-tested.
-}
repeatedPushVerdict :: String -> String -> Either String ()
repeatedPushVerdict firstPush secondPush =
    case (pushedDigestOf firstPush, pushedDigestOf secondPush) of
        (Just firstDigest, Just secondDigest)
            | firstDigest /= secondDigest ->
                Left ("the repeated push moved the tag from " ++ firstDigest ++ " to " ++ secondDigest)
            | any (": Pushed" `isSuffixOf`) (map (dropWhileEnd isSpace) (lines secondPush)) ->
                Left "the repeated push uploaded a layer the registry already held"
            | otherwise -> Right ()
        (Nothing, _) -> Left "the first push reported no manifest digest"
        (_, Nothing) -> Left "the repeated push reported no manifest digest"

{- | DIAGNOSTIC: on a push failure, dump the in-cluster
registry/object-store pod state and logs so the generic "unknown error" the registry
returns is backed by its real cause.
-}
dumpPushDiagnostics :: HostConfig -> FilePath -> IO ()
dumpPushDiagnostics cfg kubeconfig = do
    putStrLn "push-image: DIAGNOSTIC — in-cluster registry/object-store state and logs:"
    mapM_ dump (pushDiagnosticProbes kubeconfig)
  where
    dump (label, args) = do
        putStrLn ("--- kubectl " ++ label ++ " ---")
        result <- runToolWithStdin cfg Kubectl args ""
        case result of
            Right (_, out, err) -> putStr out >> putStr err
            Left e -> putStrLn ("(kubectl failed: " ++ e ++ ")")

{- | The diagnostic @kubectl@ argument vectors, each addressed to the demo cluster's own
kubeconfig so a push failure never reads another cluster's state. Pure, so it is unit-tested.
-}
pushDiagnosticProbes :: FilePath -> [(String, [String])]
pushDiagnosticProbes kubeconfig =
    [ (label, kubectlWith kubeconfig args)
    | (label, args) <-
        [ ("get pods", ["get", "pods", "-o", "wide"])
        , ("describe registry", ["describe", "pod", "-l", "app=registry"])
        , ("registry logs", ["logs", "-l", "app=registry", "--tail=100"])
        , ("object-store logs", ["logs", "-l", "app=object-store", "--tail=60"])
        , ("df on registry", ["exec", "deploy/registry", "--", "df", "-h"])
        ]
    ]

{- | Render the service projection from the actual validated parent topology.
This replaces the chart's former hand-written Lima-only context: Incus, WSL2,
and the direct Linux GPU topology now produce their own correct providers,
parents, frame id, and witness.
-}
renderServiceConfigForContext :: ProjectConfig configScope -> Context.BinaryContext -> (T.Text, T.Text)
renderServiceConfigForContext projectCfg parentCtx =
    ( renderProjectConfig serviceCfg
    , Context.currentFrame serviceCtx
    )
  where
    serviceCtx = Context.deriveServiceContext parentCtx (Context.sourceRoot parentCtx)
    serviceCfg = projectConfigForServiceContext projectCfg parentCtx

{- | Render the exact leaf configuration whose activation is being signed.

Chart reconciliation calls this with its project-container configuration, so
that non-leaf parent is projected once to the web service. Accelerator
reconciliation has already projected a 'Daemon' configuration before it calls
the shared activation installer; preserve that leaf verbatim. Projecting an
already-leaf daemon through 'deriveServiceContext' would invent a sibling role
at the next topology depth (for example @daemon-3@ → @cluster-service-4@), a
frame the admitted lifecycle plan quite correctly does not authorize.
-}
renderActivationConfig :: ProjectConfig configScope -> (T.Text, T.Text)
renderActivationConfig projectCfg
    | Context.contextKind ctx `elem` [Context.ClusterService, Context.Daemon] =
        (renderProjectConfig projectCfg, Context.currentFrame ctx)
    | otherwise = renderServiceConfigForContext projectCfg ctx
  where
    ctx = context projectCfg

projectConfigForServiceContext ::
    ProjectConfig configScope ->
    Context.BinaryContext ->
    ProjectConfig configScope
projectConfigForServiceContext projectCfg parentCtx =
    projectLeafConfigFromContext
        demoWebReplicaResources
        projectCfg
        (Context.deriveServiceContext parentCtx (Context.sourceRoot parentCtx))

serviceConfigMapManifest :: String -> T.Text -> String
serviceConfigMapManifest releaseName serviceConfig =
    unlines
        [ "apiVersion: v1"
        , "kind: ConfigMap"
        , "metadata:"
        , "  name: " ++ releaseName ++ "-config"
        , "data:"
        , "  hostbootstrap-demo.dhall: |"
        ]
        ++ indentBlock 4 serviceConfig

declaredInClusterAcceleratorStep :: ProjectConfig configScope -> Step -> Step
declaredInClusterAcceleratorStep cfg =
    Step.declaresServiceActivation
        (Step.ActivationFrame (Context.currentFrame daemonContext))
        (Step.ServiceRole "accelerator")
        (map roleEffectName [NetworkConnect, ProcessSpawn])
  where
    parentContext = context cfg
    daemonContext = Context.deriveClusterDaemonContext parentContext (Context.sourceRoot parentContext)

declaredHostAcceleratorStep :: ProjectConfig configScope -> Step -> Step
declaredHostAcceleratorStep cfg =
    Step.declaresServiceActivation
        (Step.ActivationFrame (Context.currentFrame daemonContext))
        (Step.ServiceRole "accelerator")
        (map roleEffectName [NetworkConnect, ProcessSpawn])
  where
    parentContext = context cfg
    daemonContext = Context.deriveHostDaemonContext parentContext (Context.sourceRoot parentContext)

{- | The declared chart resource. An invalid web configuration has no chart
values, so the declaration binds the typed refusal text in place of the values
digest and 'deployChartAction' refuses with that same refusal before any gate,
activation, or backend work.
-}
declaredChartStep :: Substrate -> ProjectConfig configScope -> StepFrame -> Step
declaredChartStep sub cfg frame =
    case declaration of
        -- A refused coordinate leaves the step undeclared; plan admission then refuses the missing chart declaration.
        Left _ -> Step.declaresEffectPreflight pendingReconcileEffects chart
        Right chartDeclaration ->
            Step.declaresEffectPreflight pendingReconcileEffects $
                Step.declaresChartWorkloadResource chartDeclaration chart
  where
    -- The key and digest are the plan-free derivation of the cluster partition the chart is bound to.
    workloadIdentity = fmap (\planned -> (clusterBudgetPlanWorkloadKey planned, clusterBudgetPlanWorkloadDigest planned)) (demoClusterBudgetPlan cfg (T.pack (Step.frameId frame)))
    chart = deployChartStep "deploy the web service chart pod (NodePort 30080)" frame (changed (deployChartAction cfg))
    declaration = either (Left . T.pack) Right workloadIdentity >>= chartDeclarationFor
    chartDeclarationFor (workloadKey, workloadDigest) =
        Step.mkChartWorkloadDeclaration
            (Step.ChartArtifactDigest artifact)
            (Step.ChartRelease release)
            (Step.ChartNamespace namespace)
            (Step.ChartValuesDigest (sha256Bytes (either (TextEncoding.encodeUtf8 . T.pack) id values)))
            (Step.ImageIdentity image)
            (Step.WorkloadKey workloadKey)
            (Step.WorkloadDigest workloadDigest)
            (Step.ActivationFrame serviceFrame)
            (Step.ServiceRole "web")
            ["deployment:" <> release <> "-web", "network-listen", "durable-store"]
    values = demoOwnedScopeProjection cfg >>= \scope -> chartValues sub scope cfg
    release = "hostbootstrap-demo"
    namespace = "default"
    image = "hostbootstrap-demo:local"
    artifact = Context.sourceRoot (context cfg) <> "/chart"
    serviceFrame = snd (renderServiceConfigForContext cfg (context cfg))

chartValues :: Substrate -> DemoScopeProjection -> ProjectConfig configScope -> Either String BS.ByteString
chartValues sub scope cfg = do
    WebServiceConfig publicPortRole acceleratorPortRole <- validatedWebServiceConfigForContext cfg rootContext
    let publicPort = portNumber (publicPortValue publicPortRole)
        ingress = acceleratorIngressFor sub rootContext (fromIntegral (portNumber (acceleratorPortValue acceleratorPortRole)))
    pure (TextEncoding.encodeUtf8 (T.unlines (valueLines publicPort ingress)))
  where
    valueLines publicPort ingress =
        concat
            [ workloadLines
            , serviceLines publicPort
            , acceleratorLines ingress
            , ["serviceConfig: |"]
            , map ("  " <>) (T.lines serviceConfig)
            ]
    workloadLines =
        [ "image:"
        , "  identity: \"hostbootstrap-demo:local\""
        , "haReplicas: " <> T.pack (show (haReplicas (deploy cfg)))
        , "durable:"
        , "  nodePath: \"" <> T.pack (scopeInNodePath scope) <> "\""
        ]
    serviceLines publicPort =
        [ "service:"
        , "  currentFrame: \"" <> serviceFrame <> "\""
        , "  configHash: \"" <> projectConfigSnapshotHash (configMapMountedText serviceConfig) <> "\""
        , "  port: " <> T.pack (show publicPort)
        , "  nodePort: 30080"
        ]
    acceleratorLines ingress =
        [ "  accelerator:"
        , "    type: " <> T.pack (ingressServiceType ingress)
        , "    port: " <> T.pack (show (ingressServicePort ingress))
        , "    targetPort: " <> T.pack (show (ingressServicePort ingress))
        ]
            <> maybe [] (\nodePort -> ["    nodePort: " <> T.pack (show nodePort)]) (ingressNodePort ingress)
    rootContext = context cfg
    (serviceConfig, serviceFrame) = renderServiceConfigForContext cfg rootContext

sha256Bytes :: BS.ByteString -> T.Text
sha256Bytes bytes = "sha256:" <> T.pack (show (Hash.hash bytes :: Hash.Digest Hash.SHA256))

{- | @deploy-chart@: install the chart through the readiness-gated planned
workload transaction. The chart's own @templates/configmap.yaml@ renders the
service ConfigMap from the @serviceConfig@ Helm value, and the @configHash@
pod-template annotation rolls the Deployment when that content changes. The
service frame is also a Helm value so the pod witness is exact.
-}
deployChartAction :: forall configScope scope planId. ProjectConfig configScope -> StepExecution scope planId -> IO ()
deployChartAction stepCfg execution =
    demoConfigContext stepCfg Context.ClusterLifecycleCommand [] (\projectCfg _ctx -> deployChart projectCfg)
  where
    deployChart projectCfg = do
        either die pure (validateAcceleratorReplicaCount (haReplicasNat (haReplicas (deploy projectCfg))))
        gate <- stepExecutionPreparedGate execution >>= maybe (die "chart reconcile: the exact gate is absent") pure
        scope <- stepScopeProjection projectCfg execution
        let scopeCommitment = demoScopeCommitment scope
            route = "runtime://cluster/demo-cluster-readiness"
            now = preparedGateJournalVersion gate
            nonce = "deploy-chart-" <> T.pack (show now)
        values <- either die pure (chartValues (hcSubstrate (stepExecutionHostConfig execution)) scope projectCfg)
        activationRevision <- prepareDemoServiceActivation Nothing scope projectCfg execution
        budgetShape <- either die pure (demoClusterBudgetShape projectCfg)
        let backend = demoProviderBackend (scopeExplicitGpu scope) (hcSubstrate (stepExecutionHostConfig execution))
            refused :: (Show failure) => failure -> ReconcileError
            refused failure = Failure (FailureDetail "bind chart workload" (T.pack (show failure)) DoNotRetry)
            opened =
                join $
                    withNodeResourceOfKind execution ClusterResourceKind demoClusterResourceKey $ \cluster ->
                        join $
                            withNodeResourceOfKind execution ProviderResourceKind clusterProviderDependencyKey (deployChartThrough cluster)
            deployChartThrough ::
                Reconcile.PlannedResource scope planId clusterId Reconcile.ClusterResource clusterFrame ->
                Reconcile.PlannedResource scope planId providerId Reconcile.ProviderResource providerFrame ->
                Either ReconcileError (IO (Either ReconcileError ()))
            deployChartThrough cluster provider =
                withProviderKeyForBackend backend $ \providerKey ->
                    withNodeChartWorkloadResource execution $ \chart ->
                        let bindWorkload =
                                case withExecutionClusterBudget execution provider providerKey cluster budgetShape $ \workloads partition _slice ->
                                    withMatchingChartWorkloadDeclaration chart cluster workloads partition id of
                                    Left budgetFailure -> Left (refused budgetFailure)
                                    Right (Left bindingFailure) -> Left (refused bindingFailure)
                                    Right (Right binding) -> Right binding
                            deployBinding binding = do
                                fresh <- withFreshClusterRuntimeDependency execution scopeCommitment cluster demoClusterResourceKey route now nonce $ \readiness _resolved -> do
                                    prepared <- withPreparedActivatedChartWorkload binding chart cluster readiness execution values activationRevision gate callChart
                                    either (pure . Left) id prepared
                                either (pure . Left) id fresh
                         in either (pure . Left) deployBinding bindWorkload
            callChart = fmap void . runChartWorkloadCall Nothing
        case opened of
            Left failure -> die (show failure)
            Right action -> action >>= either (die . show) (const (pure ()))

prepareDemoServiceActivation :: Maybe AcceleratorLaunch -> DemoScopeProjection -> ProjectConfig configScope -> StepExecution scope planId -> IO T.Text
prepareDemoServiceActivation launch scope projectCfg execution = do
    cfg <- resolveHostConfig
    imageIdentity <- exactProjectImageIdentity cfg
    binaryDigest <- exactProjectBinaryDigest cfg
    prepareDemoServiceActivationFor launch scope projectCfg execution binaryDigest imageIdentity

{- | The service's configuration may be one derived from the step's (the cluster
and host daemons carry their own context), but the run profile is the exact
plan's: it is read from the step's projection, never from the derived
configuration.
-}
prepareDemoServiceActivationFor ::
    Maybe AcceleratorLaunch ->
    DemoScopeProjection ->
    ProjectConfig configScope ->
    StepExecution scope planId ->
    T.Text ->
    T.Text ->
    IO T.Text
prepareDemoServiceActivationFor launch scope projectCfg execution binaryDigest rolloutRevision = do
    executable <- getExecutablePath
    verificationBytes <- BS.readFile (executable <> ".activation.pub")
    verification <- either (die . activationErrorMessage) pure (activationVerificationKeyFromBytes verificationBytes)
    sourceRoot <- makeAbsolute (T.unpack (Context.sourceRoot (context projectCfg)))
    let serviceCfgWire = fst (renderActivationConfig projectCfg)
        activationRoot = profileDataPath (scopeClusterProfile scope) sourceRoot </> "activation" </> "revisions"
        services = demoServicesFor launch
    withProductionProjectCodec @ProjectConfig @() $ \baseCodec ->
        withFinalizedServiceRegistry baseCodec services $ \codec registry -> do
            serviceCfg <- decodeProjectCodecWithSettings codec Dhall.defaultInputSettings serviceCfgWire
            let selected =
                    withSelectedServiceProgram
                        (stepExecutionConfigDigest execution)
                        (inspectLocalContext (context serviceCfg))
                        serviceCfg
                        registry
                        ( \identity roleCodec request effects roleDraft ->
                            ( T.pack (serviceIdText identity)
                            , renderValidatedServiceRequest roleCodec request
                            , map roleEffectName (declaredEffectList effects)
                            , rolePlanDraftDigest roleDraft
                            )
                        )
                installActivation (serviceName, roleWireText, permittedEffects, roleDraftDigest) = do
                    let roleWire = TextEncoding.encodeUtf8 roleWireText
                    manifest <-
                        either
                            (die . activationErrorMessage)
                            pure
                            ( activationManifest
                                ( ActivationManifestInput
                                    { manifestInputScope = "Production"
                                    , manifestInputPlanDigest = stepExecutionPlanDigest execution
                                    , manifestInputSpecDigest = projectCodecSpecDigest codec
                                    , manifestInputBinaryDigest = binaryDigest
                                    , manifestInputFrame = localCurrentFrame (inspectLocalContext (context serviceCfg))
                                    , manifestInputRevision = rolloutRevision
                                    , manifestInputConfigDigest = sha256HexBytes roleWire
                                    , manifestInputSecretDigest = activationSecretDigestFromBytes BS.empty
                                    , manifestInputService = serviceName
                                    , manifestInputRolePlanDigest = roleDraftDigest
                                    , manifestInputPermittedEffects = permittedEffects
                                    , manifestInputSecretChannel = "/run/hostbootstrap/activation/secret.bundle"
                                    }
                                )
                            )
                    signature <- stepExecutionSignActivationManifest execution (renderActivationManifest manifest) >>= either (die . T.unpack) pure
                    installed <-
                        installRelayedServiceActivationRevision
                            verification
                            (adoptRelayedActivationGrant signature)
                            activationRoot
                            manifest
                            roleWire
                            BS.empty
                    revision <- either (die . serviceActivationErrorMessage) pure installed
                    pure (T.pack (takeFileName (serviceActivationRevisionPath revision)))
            selection <- either die pure selected
            installActivation selection

exactProjectBinaryDigest :: HostConfig -> IO T.Text
exactProjectBinaryDigest cfg = do
    measured <- runTool cfg Docker ["run", "--rm", "--entrypoint", "sha256sum", demoProjectImage, "/usr/local/bin/hostbootstrap-demo"]
    case measured of
        Right (ExitSuccess, out, err)
            | null err
            , Just digest <- parseBinaryDigest out ->
                pure digest
        Right (ExitFailure code, _, err) -> die ("service activation: measuring the project-image binary failed (exit " ++ show code ++ "): " ++ err)
        Right _ -> die "service activation: Docker returned a malformed project-image binary digest"
        Left refusal -> die ("service activation: measuring the project-image binary failed: " ++ refusal)

sha256HexBytes :: BS.ByteString -> T.Text
sha256HexBytes bytes = T.pack (show (Hash.hash bytes :: Hash.Digest Hash.SHA256))

exactProjectImageIdentity :: HostConfig -> IO T.Text
exactProjectImageIdentity cfg = do
    inspected <- runTool cfg Docker ["image", "inspect", "--format", "{{.Id}}", demoProjectImage]
    case inspected of
        Right (ExitSuccess, out, err)
            | null err
            , Just identity <- parseImageIdentity out ->
                pure identity
        Right (ExitFailure code, _, err) -> die ("cluster exposure: inspecting the exact project image failed (exit " ++ show code ++ "): " ++ err)
        Right _ -> die "cluster exposure: Docker returned a malformed project image identity"
        Left refusal -> die ("cluster exposure: inspecting the exact project image failed: " ++ refusal)

-- | The exact image identity Docker reports: one @sha256:@ line of 64 lowercase hex digits.
parseImageIdentity :: String -> Maybe T.Text
parseImageIdentity out
    | [identity] <- lines out
    , Just digest <- T.stripPrefix "sha256:" (T.pack identity)
    , T.length digest == 64
    , T.all (\character -> isDigit character || character >= 'a' && character <= 'f') digest
    , out == identity ++ "\n" =
        Just (T.pack identity)
    | otherwise = Nothing

withDemoServiceExposure ::
    ProjectConfig configScope ->
    StepExecution scope planId ->
    T.Text ->
    T.Text ->
    (forall network clusterId service. Exposure network scope planId clusterId service -> IO result) ->
    IO result
withDemoServiceExposure projectCfg execution noncePrefix service consume =
    withDemoResolvedExposure projectCfg execution noncePrefix service (consume . resolvedLocalExposure)

{- | Run the backend's relay inspection and hand the exact 'ResolvedExposure' to the
consumer. Every call inspects afresh, so a probe can be observed against the relay
that answers it rather than against the inspection its plan was built from.
-}
withDemoResolvedExposure ::
    ProjectConfig configScope ->
    StepExecution scope planId ->
    T.Text ->
    T.Text ->
    (forall network clusterId service. ResolvedExposure network scope planId clusterId service -> IO result) ->
    IO result
withDemoResolvedExposure projectCfg execution noncePrefix service consume = do
    gate <- stepExecutionPreparedGate execution >>= maybe (die (T.unpack noncePrefix ++ ": the exact cluster dependency gate is absent")) pure
    scope <- stepScopeProjection projectCfg execution
    let scopeCommitment = demoScopeCommitment scope
        route = "runtime://cluster/demo-cluster-readiness"
        now = preparedGateJournalVersion gate
        nonce = noncePrefix <> "-" <> T.pack (show now)
        opened =
            withNodeResourceOfKind execution ClusterResourceKind "core:deploy-kind" $ \cluster -> do
                fresh <- withFreshClusterRuntimeDependency execution scopeCommitment cluster "core:deploy-kind" route now nonce $ \_readiness resolved ->
                    withResolvedExposure service resolved consume
                pure (join fresh)
    action <- either (die . show) pure opened
    join (action >>= either (die . show) pure)

{- | The accelerator hub is process-local, so requests and the daemon connection
must meet in one web pod. Reject an HA value that would make routing
nondeterministic instead of deploying a topology that only works by chance.
-}
validateAcceleratorReplicaCount :: Natural -> Either String ()
validateAcceleratorReplicaCount 1 = Right ()
validateAcceleratorReplicaCount actual =
    Left
        ( "deploy-chart: accelerator routing requires exactly one web replica; configured haReplicas="
            ++ show actual
        )

exposeAction :: ProjectConfig configScope -> StepExecution scope planId -> IO ()
exposeAction stepCfg execution =
    demoContext stepCfg Context.ClusterLifecycleCommand [] $ \_ ->
        withDemoServiceExposure stepCfg execution "expose-port" "web" (confirmWebReachable (stepExecutionHostConfig execution))
  where
    confirmWebReachable cfg exposure = do
        let endpoint = T.unpack (endpointAuthority (exposureEndpoint exposure))
        ready <- waitWebReachable cfg localContext ("http://" ++ endpoint ++ "/api/budget") 60
        unless ready (die ("expose-port: the web service did not become reachable at " ++ endpoint))
        putStrLn ("expose-port: web service reachable at http://" ++ endpoint ++ "/")

{- | @deploy-accelerator-daemon@ (Linux CPU/GPU): deploy the accelerator daemon as an
IN-CLUSTER pod rather than a host-resident process. Apple/Windows run the daemon on
the host because Lima/WSL2 forward the guest NodePort so a host daemon can dial the
local-only ingress; Incus does not forward guest ports, so the Linux daemon runs
inside the cluster and dials the web service over its ClusterIP (accelerator_daemon.md
§ Cluster Exposure). The pod is the project image running @service run@ with an
@Accelerator@ config;
its daemon-role @<project>.dhall@ is delivered as a ConfigMap overriding the baked
container config (§ X / § AA), and the role wire carries its ingress endpoint, which points at the
web ClusterIP accelerator port. Runs in the container frame (where @kubectl@
resolves), the peer of @deploy-chart@.
-}
deployAcceleratorDaemonAction :: ProjectConfig configScope -> StepExecution scope planId -> IO ()
deployAcceleratorDaemonAction stepCfg execution =
    demoConfigContext stepCfg Context.ClusterLifecycleCommand [] deployDaemon
  where
    deployDaemon projectCfg ctx = do
        cfg <- resolveHostConfig
        WebServiceConfig _ acceleratorServicePort <- either die pure (validatedWebServiceConfigForContext projectCfg ctx)
        daemonResources <- either die pure (demoDaemonLeafResources projectCfg)
        let daemonCtx = Context.deriveClusterDaemonContext ctx (Context.sourceRoot ctx)
            gpuDaemon = Context.isExplicitLinuxGpuContainer ctx
            daemonProjectCfg = projectLeafConfigFromContext daemonResources projectCfg daemonCtx
            daemonConfig = renderProjectConfig daemonProjectCfg
            frame = T.unpack (Context.currentFrame daemonCtx)
        scope <- stepScopeProjection projectCfg execution
        let kubeconfig = demoClusterKubeconfigPath scope
        _ <- either die pure (configuredServiceVariant daemonProjectCfg)
        let acceleratorPort = portNumber (acceleratorPortValue acceleratorServicePort)
            launch =
                AcceleratorLaunch
                    { launchSubstrate = hcSubstrate cfg
                    , launchReadyFile = clusterAcceleratorReadyFile
                    , launchShutdownFile = Nothing
                    , launchIngressEndpoint = concat ["ws://", demoProject, "-accelerator:", show acceleratorPort, "/api/accelerator/daemon"]
                    }
        activationRevision <- prepareDemoServiceActivation (Just launch) scope daemonProjectCfg execution
        runOrDieStdin cfg Kubectl (kubectlWith kubeconfig ["apply", "-f", "-"]) (acceleratorDaemonManifest (scopeInNodePath scope) gpuDaemon frame (T.unpack activationRevision) daemonConfig)
        pollRolloutOrDie
            cfg
            rolloutPoll
            "deploy-accelerator-daemon: daemon not Ready yet (kubelet pulling / worker building); retrying"
            "deploy-accelerator-daemon: the in-cluster accelerator daemon did not become Ready"
            (stdoutProbe Kubectl (kubectlWith kubeconfig ["rollout", "status", "deployment/accelerator-daemon", "--timeout=60s"]))
        putStrLn "deploy-accelerator-daemon: in-cluster accelerator daemon deployed (dials the web ClusterIP ingress)"

-- | The readiness marker the in-cluster daemon's role writes and its pod's readiness probe tests.
clusterAcceleratorReadyFile :: FilePath
clusterAcceleratorReadyFile = "/tmp/hostbootstrap-accelerator.ready"

{- | The in-cluster accelerator daemon manifest: a ConfigMap carrying the daemon's
generated @<project>.dhall@ and a Deployment that runs config-selected @service run@ from
the project image, mounting the ConfigMap over the baked container config. The daemon's ingress
endpoint and readiness file are fields of its signed role wire, not environment.
-}
acceleratorDaemonManifest :: FilePath -> Bool -> String -> String -> T.Text -> String
acceleratorDaemonManifest nodePath gpuDaemon frame activationRevision daemonConfig =
    configMap ++ "---\n" ++ deployment
  where
    configMap =
        unlines
            [ "apiVersion: v1"
            , "kind: ConfigMap"
            , "metadata:"
            , "  name: accelerator-daemon-config"
            , "data:"
            , "  hostbootstrap-demo.dhall: |"
            ]
            ++ indentBlock 4 daemonConfig
    deployment =
        unlines (concat [deploymentHeader, podTemplateMetadata, podSpec, daemonContainer, daemonEnvironment, daemonMounts])
            -- Order matters: container resources precede the pod-level
            -- RuntimeClass dedent.
            ++ gpuResources
            ++ gpuRuntimeClass
    deploymentHeader =
        [ "apiVersion: apps/v1"
        , "kind: Deployment"
        , "metadata:"
        , "  name: accelerator-daemon"
        , "  labels:"
        , "    app: accelerator-daemon"
        , "spec:"
        , "  replicas: 1"
        , "  strategy:"
        , "    type: Recreate"
        , "  selector:"
        , "    matchLabels:"
        , "      app: accelerator-daemon"
        ]
    podTemplateMetadata =
        [ "  template:"
        , "    metadata:"
        , "      labels:"
        , "        app: accelerator-daemon"
        , "      annotations:"
        , "        hostbootstrap.io/config-hash: \"" ++ T.unpack (projectConfigSnapshotHash (configMapMountedText daemonConfig)) ++ "\""
        ]
    podSpec =
        [ "    spec:"
        , -- Runtime RBAC is owned by the stable Helm release.  It must not
          -- inherit the Harness cluster's generative suffix.
          "      serviceAccountName: " ++ demoProject ++ "-runtime"
        , "      volumes:"
        , "        - name: daemon-config"
        , "          configMap:"
        , "            name: accelerator-daemon-config"
        , "        - name: activation-revisions"
        , "          hostPath:"
        , "            path: " ++ nodePath ++ "/activation/revisions"
        , "            type: Directory"
        , "        - name: service-authority"
        , "          hostPath:"
        , "            path: " ++ nodePath ++ "/service-authority"
        , "            type: DirectoryOrCreate"
        , "      containers:"
        ]
    daemonContainer =
        [ "        - name: daemon"
        , "          image: \"" ++ demoProjectImage ++ "\""
        , "          imagePullPolicy: IfNotPresent"
        , "          command: [\"/bin/sh\", \"-c\"]"
        , "          args:"
        , "            - >-"
        , "              restart_count=\"$(kubectl"
        , "              --server=\"https://${KUBERNETES_SERVICE_HOST}:${KUBERNETES_SERVICE_PORT_HTTPS}\""
        , "              --certificate-authority=/var/run/secrets/kubernetes.io/serviceaccount/ca.crt"
        , "              --token=\"$(cat /var/run/secrets/kubernetes.io/serviceaccount/token)\""
        , "              --namespace=\"$(cat /var/run/secrets/kubernetes.io/serviceaccount/namespace)\""
        , "              get pod \"${HOSTNAME}\""
        , "              --output=jsonpath='{.status.containerStatuses[?(@.name==\"daemon\")].restartCount}')\""
        , "              && case \"${restart_count}\" in ''|*[!0-9]*) exit 64;; esac"
        , "              && export HOSTBOOTSTRAP_CONTAINER_RESTART_COUNT=\"${restart_count}\""
        , "              && exec /usr/local/bin/hostbootstrap-demo service run"
        ]
    daemonEnvironment =
        [ "          env:"
        , "            - name: HOSTBOOTSTRAP_CURRENT_FRAME"
        , "              value: \"" ++ frame ++ "\""
        , "            - name: HOSTBOOTSTRAP_SERVICE_ACTIVATION"
        , "              value: \"/run/hostbootstrap/activation/revisions/" ++ activationRevision ++ "\""
        , "            - name: HOSTBOOTSTRAP_ACTIVATION_KEY"
        , "              value: /usr/local/bin/hostbootstrap-demo.activation.pub"
        , "            - name: HOSTBOOTSTRAP_AUTHORITY_STORE"
        , "              value: /run/hostbootstrap/authority"
        , "            - name: HOSTBOOTSTRAP_SERVICE_DURABLE_ROOT"
        , "              value: " ++ nodePath
        , "            - name: HOSTBOOTSTRAP_POD_UID"
        , "              valueFrom:"
        , "                fieldRef:"
        , "                  fieldPath: metadata.uid"
        ]
    daemonMounts =
        [ "          volumeMounts:"
        , "            - name: daemon-config"
        , "              mountPath: /usr/local/bin/hostbootstrap-demo.dhall"
        , "              subPath: hostbootstrap-demo.dhall"
        , "              readOnly: true"
        , "            - name: activation-revisions"
        , "              mountPath: /run/hostbootstrap/activation/revisions"
        , "              readOnly: true"
        , "            - name: service-authority"
        , "              mountPath: /run/hostbootstrap/authority"
        , "          readinessProbe:"
        , "            exec:"
        , "              command: [\"/usr/bin/test\", \"-f\", \"" ++ clusterAcceleratorReadyFile ++ "\"]"
        , "            initialDelaySeconds: 1"
        , "            periodSeconds: 2"
        ]
    gpuRuntimeClass
        | gpuDaemon = "      runtimeClassName: nvidia\n"
        | otherwise = ""
    gpuResources
        | gpuDaemon =
            unlines
                [ "          resources:"
                , "            limits:"
                , "              nvidia.com/gpu: 1"
                ]
        | otherwise = ""

{- | YAML's literal block scalar (@|@) mounts one final newline. Hash that exact
payload so rollout annotations and the runtime snapshot log name the same
bytes.
-}
configMapMountedText :: T.Text -> T.Text
configMapMountedText value
    | T.isSuffixOf "\n" value = value
    | otherwise = value <> "\n"

indentBlock :: Int -> T.Text -> String
indentBlock n = unlines . map (replicate n ' ' ++) . lines . T.unpack

{- | Re-open the exact owned VM provider and ask that frame to re-observe the
accelerator relay it owns. The child cluster package is invocation-local and is
intentionally gone by the time this post-handoff metal step runs; only the
freshly checked loopback port returns through this continuation.
-}
withHostAcceleratorExposure ::
    forall configScope scope planId result.
    ProjectConfig configScope ->
    StepExecution scope planId ->
    (Int -> IO result) ->
    IO result
withHostAcceleratorExposure projectCfg execution consume = do
    gate <- stepExecutionPreparedGate execution >>= maybe (die "accelerator-daemon: the exact provider dependency gate is absent") pure
    scope <- stepScopeProjection projectCfg execution
    let cfg = stepExecutionHostConfig execution
        configured = resources projectCfg
        scopeCommitment = demoScopeCommitment scope
        route = "runtime://provider/demo-vm-readiness"
        now = preparedGateJournalVersion gate
        nonce = "accelerator-daemon-provider-" <> T.pack (show now)
        cluster = clusterName (resolvePlan demoProject containerSourceRoot (scopeClusterProfile scope))
        stateDirectory = hostClusterStateDirectory scope
    provider <- demoProvider cfg
    projectRoot <- makeAbsolute =<< getCurrentDirectory
    hostDurableRoot <- requireHostDurableRoot scope projectRoot >>= either die pure
    durableShare <- either (die . show) pure (planProviderShare provider hostDurableRoot)
    self <- currentSelfRef (InVMSelfPath "/usr/local/bin/hostbootstrap-demo")
    let limaExposure = do
            backendSpec <-
                either (die . show) pure $
                    mkLimaBackendSpec cfg provider (envelopeOfResources configured) durableShare
            discovered <- discoverStrongProviderBackend cfg backendSpec openProvider
            either (die . show) pure discovered
        openProvider :: StrongProviderBackend backendId -> IO result
        openProvider backend = do
            opened <-
                withFreshRunningProviderHandle
                    execution
                    scopeCommitment
                    (providerBackendBinding backend)
                    "core:deploy-vm"
                    route
                    now
                    nonce
                    ( \_ managedProvider _ ->
                        settleDiscovery
                            ( withProviderBoundExec backend managedProvider $ \bound ->
                                discoverProvider managedProvider provider bound observeAccelerator
                            )
                    )
            either (die . show) id opened
        observeAccelerator :: Provider.ProviderCapability scope planId providerId backendId capabilityId -> IO result
        observeAccelerator capability =
            observeShippedClusterExposure cfg self capability stateDirectory cluster "accelerator"
                >>= either (die . ("accelerator-daemon: " ++) . T.unpack) consume
        wsl2Exposure = do
            putStrLn "accelerator-daemon: probing the WSL2 cluster exposure"
            attempted <-
                trySynchronous
                    ( observeShippedClusterExposureAt
                        cfg
                        self
                        (providerLiftContext provider)
                        stateDirectory
                        cluster
                        "accelerator"
                    )
            observed <-
                either
                    (die . ("accelerator-daemon: WSL2 cluster exposure probe raised an exception: " ++) . displayException)
                    pure
                    attempted
            case observed of
                Left refusal -> do
                    let refusalMessage = "accelerator-daemon: WSL2 cluster exposure refused: " ++ T.unpack refusal
                    -- This callback executes across the prepared-step handoff.  Keep
                    -- its semantic refusal on the parent's streamed stdout before
                    -- throwing: the outer lifecycle exception can otherwise retain
                    -- only @ExitFailure 1@ and erase the actionable child cause.
                    putStrLn refusalMessage
                    hFlush stdout
                    die refusalMessage
                Right hostPort -> do
                    putStrLn "accelerator-daemon: WSL2 cluster exposure resolved"
                    hFlush stdout
                    consume hostPort
    case providerKind provider of
        ProviderLima -> limaExposure
        ProviderWsl2 -> wsl2Exposure
        _ -> die "accelerator-daemon: the host-resident placement requires a VM provider frame"

{- | Run a provider discovery to its answer, dying on the refusal to bind the provider
or on the provider's own error.
-}
settleDiscovery :: (Show failure, Show providerFailure) => Either failure (IO (Either providerFailure result)) -> IO result
settleDiscovery (Left failure) = die (show failure)
settleDiscovery (Right discoverAction) = discoverAction >>= either (die . show) pure

{- | The provider-child path of the Kind ownership store.  It remains POSIX
even when the process constructing the frame transaction runs on Windows.
-}
hostClusterStateDirectory :: DemoScopeProjection -> FilePath
hostClusterStateDirectory scope = scopeGuestAliasTarget scope Posix.</> "cluster" Posix.</> "kind" Posix.</> "state"

startHostAcceleratorDaemonAction :: ProjectConfig configScope -> StepExecution scope planId -> IO ()
startHostAcceleratorDaemonAction stepCfg execution
    | hostAcceleratorSubstrate (hcSubstrate cfg) =
        demoConfigContext stepCfg Context.HostOrchestratorCommand [Context.HostTools] startHostDaemon
    | otherwise =
        putStrLn "accelerator-daemon: in-cluster daemon placement; host daemon hook is a no-op"
  where
    cfg = stepExecutionHostConfig execution
    startHostDaemon projectCfg ctx = do
        daemonScope <- stepScopeProjection projectCfg execution
        withHostAcceleratorExposure projectCfg execution $ \hostPort -> do
            putStrLn "accelerator-daemon: entering the host-daemon lifecycle operation"
            let launchHostDaemon :: ProtectedSession session -> IO ()
                launchHostDaemon session = do
                    putStrLn "accelerator-daemon: clearing any prior host-daemon lifecycle"
                    stopHostAcceleratorDaemonUnlocked cfg ctx session
                    putStrLn "accelerator-daemon: prior host-daemon lifecycle is clear"
                    daemonExe <- installHostAcceleratorDaemonBinary ctx
                    putStrLn "accelerator-daemon: host-daemon binary installed"
                    shutdownPath <- makeAbsolute ((hostAcceleratorDaemonPath ctx "accelerator.shutdown"))
                    readyPath <- makeAbsolute ((hostAcceleratorDaemonPath ctx "accelerator.ready"))
                    outputPath <- makeAbsolute ((hostAcceleratorDaemonPath ctx "accelerator.output"))
                    daemonResources <- either die pure (demoDaemonLeafResources projectCfg)
                    let daemonCtx = Context.deriveHostDaemonContext (context projectCfg) (Context.sourceRoot ctx)
                        daemonCfg =
                            projectLeafConfigFromContext
                                daemonResources
                                projectCfg
                                daemonCtx
                        daemonCfgPath = (hostAcceleratorDaemonPath ctx "dhall")
                        endpoint = "ws://127.0.0.1:" ++ show hostPort ++ "/api/accelerator/daemon"
                    pidPath <- makeAbsolute ((hostAcceleratorDaemonPath ctx "accelerator.pid"))
                    _ <- either die pure (configuredServiceVariant daemonCfg)
                    binaryDigest <- measureBinaryDigest daemonExe >>= either (die . buildErrorMessage) pure
                    putStrLn "accelerator-daemon: host-daemon binary measured"
                    let acceleratorLaunch =
                            AcceleratorLaunch
                                { launchSubstrate = hcSubstrate cfg
                                , launchReadyFile = readyPath
                                , launchShutdownFile = Just shutdownPath
                                , launchIngressEndpoint = endpoint
                                }
                    activationRevision <- prepareDemoServiceActivationFor (Just acceleratorLaunch) daemonScope daemonCfg execution binaryDigest binaryDigest
                    putStrLn "accelerator-daemon: host-daemon activation installed"
                    sourceRoot <- makeAbsolute (T.unpack (Context.sourceRoot (context daemonCfg)))
                    invocationNonce <- sha256Bytes <$> getRandomBytes 24
                    let activationPath =
                            profileDataPath (scopeClusterProfile daemonScope) sourceRoot
                                </> "activation"
                                </> "revisions"
                                </> T.unpack activationRevision
                        authorityPath = profileDataPath (scopeClusterProfile daemonScope) sourceRoot </> "service-authority"
                    removeIfExists readyPath
                    writeProjectConfigFile projectConfigCodec daemonCfgPath daemonCfg
                    daemonPayload <- BS.readFile daemonCfgPath
                    TIO.putStrLn
                        ( renderProjectConfigSnapshotLog
                            daemonCfgPath
                            (projectConfigSnapshotHashBytes daemonPayload)
                            daemonCtx
                        )
                    env0 <- getEnvironment
                    let daemonOverrides =
                            [ ("HOSTBOOTSTRAP_CURRENT_FRAME", T.unpack (Context.currentFrame daemonCtx))
                            , ("HOSTBOOTSTRAP_SERVICE_ACTIVATION", activationPath)
                            , ("HOSTBOOTSTRAP_ACTIVATION_KEY", daemonExe <> ".activation.pub")
                            , ("HOSTBOOTSTRAP_AUTHORITY_STORE", authorityPath)
                            , ("HOSTBOOTSTRAP_SERVICE_INVOCATION_NONCE", T.unpack invocationNonce)
                            ]
                        daemonEnv =
                            daemonOverrides
                                ++ filter
                                    ( \kv ->
                                        fst kv
                                            `notElem` [ "HOSTBOOTSTRAP_CURRENT_FRAME"
                                                      , "HOSTBOOTSTRAP_SERVICE_ACTIVATION"
                                                      , "HOSTBOOTSTRAP_ACTIVATION_KEY"
                                                      , "HOSTBOOTSTRAP_AUTHORITY_STORE"
                                                      , "HOSTBOOTSTRAP_SERVICE_INVOCATION_NONCE"
                                                      ]
                                    )
                                    env0
                    mask $ \restore -> do
                        claimHostAcceleratorDaemon session
                        let abortTracked = do
                                cleanup <- try (stopHostAcceleratorDaemonUnlocked cfg ctx session) :: IO (Either SomeException ())
                                case cleanup of
                                    Right () -> pure ()
                                    Left err ->
                                        ioError
                                            ( userError
                                                ( "accelerator-daemon: startup failed and owned cleanup also failed; preserving lifecycle state: "
                                                    ++ show err
                                                )
                                            )
                            awaitReadiness pid =
                                restore (waitForHostAcceleratorDaemonReady cfg pid daemonExe readyPath hostDaemonReadyAttempts)
                                    `onException` abortTracked
                            announceReady pid =
                                restore (putStrLn (hostDaemonReadyMessage endpoint pid))
                                    `onException` abortTracked
                            -- @quoteChildOutput@ is the § CC half of the launch: a
                            -- daemon that dies before readiness names its own cause
                            -- from its retained output instead of collapsing to
                            -- "the process is gone". It runs before 'abortTracked',
                            -- which removes the sink along with the other lifecycle
                            -- witnesses.
                            finishTracked quoteChildOutput pid = do
                                readiness <- awaitReadiness pid
                                case readiness of
                                    Left err -> do
                                        retained <- quoteChildOutput
                                        abortTracked
                                        die (err ++ renderRetainedDaemonOutput retained)
                                    Right () -> announceReady pid
                            startWindows = do
                                putStrLn "accelerator-daemon: launching the hidden Windows host daemon"
                                let abortWindowsLaunch = do
                                        tracked <- doesFileExist pidPath
                                        if tracked
                                            then abortTracked
                                            else do
                                                removeIfExists readyPath
                                                releaseHostAcceleratorDaemon session
                                pid <-
                                    restore (startWindowsHostAcceleratorDaemon cfg daemonExe pidPath daemonOverrides)
                                        `onException` abortWindowsLaunch
                                -- The hidden PowerShell parent owns the Windows
                                -- child's streams, so there is no sink to quote.
                                finishTracked (pure T.empty) pid
                            startPosix = do
                                launch <-
                                    either
                                        (\err -> releaseHostAcceleratorDaemon session >> die ("accelerator-daemon: " ++ err))
                                        pure
                                        (hostAcceleratorDaemonLaunch daemonExe hostAcceleratorDaemonArgs daemonEnv (takeDirectory daemonExe) outputPath)
                                -- Acquire-and-spawn is total (§ HH), so a failed
                                -- launch is a value rather than an exception and
                                -- needs no unmasked window to be reported: it
                                -- either created no child, or the body below owns
                                -- the one it created.
                                launched <- withDetachedChild launch $ \child -> do
                                    let abortUntracked = do
                                            removed <- liftDetachedIO (try (removeIfExists pidPath) :: IO (Either SomeException ()))
                                            removedReady <- liftDetachedIO (try (removeIfExists readyPath) :: IO (Either SomeException ()))
                                            _ <- tryDetachedIO (terminateDetachedChild child)
                                            waited <- tryDetachedIO (awaitDetachedChild 5000000 child)
                                            case (removed, removedReady, waited) of
                                                (Right (), Right (), Right (Just _)) -> liftDetachedIO (releaseHostAcceleratorDaemon session)
                                                _ -> liftDetachedIO (ioError (userError (untrackedCleanupRefusal removed removedReady waited)))
                                        trackChild pid = do
                                            liftDetachedIO (restore (writeHostAcceleratorDaemonPidAtomic pidPath (show pid)))
                                                `onDetachedException` abortUntracked
                                            readiness <- liftDetachedIO (awaitReadiness (show pid))
                                            case readiness of
                                                Left err -> do
                                                    retained <- detachedChildOutput child
                                                    liftDetachedIO (abortTracked >> die (err ++ renderRetainedDaemonOutput retained))
                                                Right () -> liftDetachedIO (announceReady (show pid))
                                    mpid <- detachedChildPid child `onDetachedException` abortUntracked
                                    case mpid of
                                        Nothing -> do
                                            abortUntracked
                                            liftDetachedIO (die "accelerator-daemon: process id unavailable; terminated untrackable daemon")
                                        Just pid -> trackChild pid
                                case launched of
                                    Right () -> pure ()
                                    Left err -> do
                                        releaseHostAcceleratorDaemon session
                                        die ("accelerator-daemon: " ++ renderDetachedLaunchError err)
                        if isWindows (hcSubstrate cfg)
                            then startWindows
                            else startPosix
            withHostAcceleratorDaemonOperation ctx launchHostDaemon

-- | The line announcing that the host daemon answered readiness at its ingress endpoint.
hostDaemonReadyMessage :: String -> String -> String
hostDaemonReadyMessage endpoint pid =
    concat ["accelerator-daemon: host daemon ready at ", endpoint, " (pid ", pid, ")"]

-- | The refusal for an untracked daemon whose cleanup could not be proved, naming each observation.
untrackedCleanupRefusal :: Either SomeException () -> Either SomeException () -> Either SomeException (Maybe ExitCode) -> String
untrackedCleanupRefusal removed removedReady waited =
    concat
        [ "accelerator-daemon: could not prove cleanup of an untracked daemon; preserving lifecycle ownership (pid cleanup="
        , show removed
        , ", readiness cleanup="
        , show removedReady
        , ", process exit="
        , show waited
        , ")"
        ]

hostAcceleratorDaemonDir :: Context.BinaryContext -> FilePath
hostAcceleratorDaemonDir ctx =
    T.unpack (Context.sourceRoot ctx) </> ".build" </> "accelerator-daemon"

{- | One host-daemon file, named by the suffix that distinguishes it.

There were nine of these, each a one-line function appending one constant to one
directory. Nine names for one join is nine places a reader has to look to learn
that the directory is the same, and nine places a directory change has to be
made. Two of them — the ownership and operation claims — are not files at all any
more; the rest are this.
-}
hostAcceleratorDaemonPath :: Context.BinaryContext -> String -> FilePath
hostAcceleratorDaemonPath ctx suffix =
    hostAcceleratorDaemonDir ctx </> (demoProject ++ "." ++ suffix)

hostAcceleratorDaemonExePath :: Context.BinaryContext -> FilePath
hostAcceleratorDaemonExePath ctx
    | os == "mingw32" = hostAcceleratorDaemonPath ctx "exe"
    | otherwise = hostAcceleratorDaemonDir ctx </> demoProject

{- | The protected store that holds this daemon's two lifecycle claims.

It is the daemon's own directory, so the claims sit beside the witnesses they
are about and a project root that has never started a daemon has no store.
-}
withHostAcceleratorDaemonStore ::
    Context.BinaryContext ->
    (ProtectedStore -> IO result) ->
    IO result
withHostAcceleratorDaemonStore ctx use = do
    createDirectoryIfMissing True (hostAcceleratorDaemonDir ctx)
    opened <- openProtectedStore (hostAcceleratorDaemonDir ctx </> ".claims")
    either (die . T.unpack . protectedErrorMessage) use opened

{- | Hold the daemon's lifecycle operation for exactly one bracket.

This was a directory created at the start and removed in a @finally@, which is
precisely the shape the run-ownership module records itself as existing to
replace: a hard kill skips the @finally@, the directory outlives its holder,
and every later run refuses with a message telling an operator which directory
to delete by hand. The protected store's entry is an OS-released exclusive lock
over the whole bracket, so a dead holder is released by the kernel and the next
run proceeds — the stale claim is resolved rather than reported.
-}
withHostAcceleratorDaemonOperation ::
    Context.BinaryContext ->
    (forall session. ProtectedSession session -> IO a) ->
    IO a
withHostAcceleratorDaemonOperation ctx action =
    withHostAcceleratorDaemonStore ctx $ \store -> do
        held <- withProtectedEntry store (\session -> Right <$> action session)
        either (die . ("accelerator-daemon: " ++) . T.unpack . protectedErrorMessage) pure held

-- | The record naming the daemon this project owns, under that same store.
hostAcceleratorDaemonOwnerKey :: Either ProtectedError RecordKey
hostAcceleratorDaemonOwnerKey = mkRecordKey (T.pack (demoProject ++ ".accelerator.owner"))

{- | Publish the ownership claim, refusing a second live holder.

The claim outlives this process — the daemon keeps running after @project up@
returns — so unlike the operation above it is a durable record rather than a
lock. It is written under the operation entry, so the compare-and-swap that
refuses a second holder is taken while no other run can be between its own
observation and its own write.
-}
claimHostAcceleratorDaemon :: ProtectedSession session -> IO ()
claimHostAcceleratorDaemon session = do
    key <- either (die . T.unpack . protectedErrorMessage) pure hostAcceleratorDaemonOwnerKey
    claimed <- compareAndSwapProtectedRecord session key ExpectAbsent hostAcceleratorDaemonOwnerBytes
    case claimed of
        Right _ -> pure ()
        Left err ->
            die
                ( "accelerator-daemon: lifecycle ownership already held: "
                    ++ T.unpack (protectedErrorMessage err)
                )

-- | Drop the ownership claim, whatever version it currently carries.
releaseHostAcceleratorDaemon :: ProtectedSession session -> IO ()
releaseHostAcceleratorDaemon session = do
    key <- either (die . T.unpack . protectedErrorMessage) pure hostAcceleratorDaemonOwnerKey
    present <- readProtectedRecord session key
    case present of
        Right (Just record) -> do
            dropped <-
                compareAndDeleteProtectedRecord
                    session
                    key
                    (ExpectVersion (protectedRecordVersion record))
            either (die . ("accelerator-daemon: " ++) . T.unpack . protectedErrorMessage) pure dropped
        Right Nothing -> pure ()
        Left err -> die ("accelerator-daemon: " ++ T.unpack (protectedErrorMessage err))

-- | What the ownership record says. Its presence is the claim; the bytes name it.
hostAcceleratorDaemonOwnerBytes :: BS.ByteString
hostAcceleratorDaemonOwnerBytes = BSC.pack (demoProject ++ "/accelerator-daemon\n")

-- | Whether the ownership claim is currently published.
hostAcceleratorDaemonOwned :: ProtectedSession session -> IO Bool
hostAcceleratorDaemonOwned session = do
    key <- either (die . T.unpack . protectedErrorMessage) pure hostAcceleratorDaemonOwnerKey
    present <- readProtectedRecord session key
    either (die . ("accelerator-daemon: " ++) . T.unpack . protectedErrorMessage) (pure . isJust) present

hostAcceleratorSubstrate :: Substrate -> Bool
hostAcceleratorSubstrate sub =
    isAppleSilicon sub || substrateName sub == WindowsGpu

{- | The host daemon's argv, written once.

Both the launch and the process-identity matcher read it: the matcher compares
against the spellings a host reports a command line in, and those spellings must
be derived from the argv actually launched rather than restated beside it.
-}
hostAcceleratorDaemonArgs :: [String]
hostAcceleratorDaemonArgs = ["service", "run"]

{- | Build the POSIX host-daemon launch through the sealed shape boundary
(@HostBootstrap.Detached@, § HH).

The launch's stdio disposition is not selectable here, which is the point: a
host daemon must neither inherit the @project up@ process's capture pipe (an
inherited writer prevents the harness from ever observing EOF) nor have its
descriptors closed (a threaded-RTS child then claims the freed descriptors for
its own IO-manager control channel and wedges before it can report anything).
The boundary supplies the one lawful shape and retains the child's output so a
startup failure names its cause.

Windows uses 'hostAcceleratorDaemonPowerShellScript' instead, because @process@
only honors @close_fds@ there when all three streams are inherited; hidden
@Start-Process@ supplies the independent Windows lifetime.
-}
hostAcceleratorDaemonLaunch ::
    FilePath ->
    [String] ->
    [(String, String)] ->
    FilePath ->
    FilePath ->
    Either String DetachedLaunch
hostAcceleratorDaemonLaunch daemonExe daemonArgs daemonEnv workingDirectory outputPath = do
    exe <- mkAbsExe daemonExe
    workDir <- mkDetachedWorkingDirectory workingDirectory
    sink <- mkDetachedOutputSink outputPath
    pure (detachedLaunch exe daemonArgs daemonEnv workDir sink)

{- | Quote whatever the host daemon managed to write before it failed, so the
readiness failure carries the child's own cause (§ CC). An empty retention adds
nothing rather than an empty banner.
-}
renderRetainedDaemonOutput :: T.Text -> String
renderRetainedDaemonOutput retained
    | T.null (T.strip retained) = ""
    | otherwise =
        "\n--- host daemon output ---\n"
            ++ T.unpack (T.stripEnd retained)
            ++ "\n--- end host daemon output ---"

{- | Render the Windows-only hidden launch script. The short-lived PowerShell
parent receives the daemon environment overrides and uses
@Start-Process@ without @-NoNewWindow@. That child does not retain the captured
@project up@ pipe. The script writes the PID before reporting success and
force-stops the child if PID persistence fails, so the Haskell lifecycle never
creates an untrackable daemon.
-}
hostAcceleratorDaemonPowerShellScript :: FilePath -> FilePath -> [(String, String)] -> String
hostAcceleratorDaemonPowerShellScript daemonExe pidPath overrides =
    concat
        [ "$ErrorActionPreference = 'Stop'; "
        , concatMap setOverride overrides
        , "$p = Start-Process -FilePath "
        , powerShellQuoteArg daemonExe
        , " -ArgumentList @("
        , intercalate ", " (map powerShellQuoteArg hostAcceleratorDaemonArgs)
        , ") -WindowStyle Hidden -PassThru; "
        , "try { [System.IO.File]::WriteAllText("
        , powerShellQuoteArg pidPath
        , ", ([string]$p.Id + [Environment]::NewLine), [System.Text.Encoding]::ASCII); "
        , "[Console]::WriteLine($p.Id) } catch { "
        , "Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue; throw }"
        ]
  where
    setOverride (name, value) = "$env:" ++ name ++ " = " ++ powerShellQuoteArg value ++ "; "

startWindowsHostAcceleratorDaemon :: HostConfig -> FilePath -> FilePath -> [(String, String)] -> IO String
startWindowsHostAcceleratorDaemon cfg daemonExe pidPath overrides = do
    result <-
        runTool
            cfg
            PowerShell
            [ "-NoProfile"
            , "-Command"
            , hostAcceleratorDaemonPowerShellScript daemonExe pidPath overrides
            ]
    pid <- case result of
        Left err -> die ("accelerator-daemon: hidden Windows launch failed: " ++ err)
        Right (ExitFailure n, _, err) -> die ("accelerator-daemon: hidden Windows launch failed (exit " ++ show n ++ "): " ++ err)
        Right (ExitSuccess, out, _) -> pure (T.unpack (T.strip (T.pack out)))
    unless (not (null pid) && all isDigit pid) $
        die ("accelerator-daemon: hidden Windows launch returned an invalid pid: " ++ show pid)
    recorded <- readHostAcceleratorDaemonPid pidPath
    unless (recorded == pid) $
        die ("accelerator-daemon: hidden Windows launch pid disagrees with its lifecycle file: " ++ pid ++ " /= " ++ recorded)
    pure pid

-- | Strictly read the teardown pid so Windows releases the pid-file handle.
readHostAcceleratorDaemonPid :: FilePath -> IO String
readHostAcceleratorDaemonPid pidPath = do
    raw <- TIO.readFile pidPath
    let value = T.unpack (T.strip raw)
    if not (null value) && all isDigit value
        then pure value
        else ioError (userError ("accelerator-daemon: invalid pid file: " ++ pidPath))

installHostAcceleratorDaemonBinary :: Context.BinaryContext -> IO FilePath
installHostAcceleratorDaemonBinary ctx = do
    daemonExe <- absoluteHostAcceleratorDaemonExePath ctx
    let daemonDir = takeDirectory daemonExe
    createDirectoryIfMissing True daemonDir
    currentExe <- getExecutablePath
    copyFile currentExe daemonExe
    copyFile (currentExe <> ".activation.pub") (daemonExe <> ".activation.pub")
    getPermissions currentExe >>= setPermissions daemonExe
    pure daemonExe

-- | Resolve the copied daemon executable before launch and identity checks.
absoluteHostAcceleratorDaemonExePath :: Context.BinaryContext -> IO FilePath
absoluteHostAcceleratorDaemonExePath = makeAbsolute . hostAcceleratorDaemonExePath

stopHostAcceleratorDaemon :: HostConfig -> Context.BinaryContext -> IO ()
stopHostAcceleratorDaemon cfg ctx =
    withHostAcceleratorDaemonOperation ctx (stopHostAcceleratorDaemonUnlocked cfg ctx)

stopHostAcceleratorDaemonUnlocked ::
    HostConfig -> Context.BinaryContext -> ProtectedSession session -> IO ()
stopHostAcceleratorDaemonUnlocked cfg ctx session = do
    daemonExe <- absoluteHostAcceleratorDaemonExePath ctx
    readyPath <- makeAbsolute (hostAcceleratorDaemonPath ctx "accelerator.ready")
    let pidPath = hostAcceleratorDaemonPath ctx "accelerator.pid"
        shutdownPath = hostAcceleratorDaemonPath ctx "accelerator.shutdown"
    pidFile <- readHostAcceleratorDaemonPidFile pidPath
    ownerExists <- hostAcceleratorDaemonOwned session
    settled <- settle daemonExe pidPath shutdownPath (HostDaemonStopFacts pidFile ownerExists Nothing Nothing Nothing Nothing)
    when settled $ do
        removeIfExists shutdownPath
        removeIfExists readyPath
        removeIfExists (hostAcceleratorDaemonPath ctx "accelerator.output")
        removeIfExists (pidPath ++ ".tmp")
        releaseHostAcceleratorDaemon session
  where
    -- The thin shell: observe the one fact the pure step asks for, record it,
    -- and ask again. 'hostDaemonStopStep' owns every decision.
    settle daemonExe pidPath shutdownPath facts = case hostDaemonStopStep facts of
        StopNothing -> pure True
        StopRelease -> forgetPid
        StopRemovePid -> forgetPid
        StopRefuseDisagreement ->
            die "accelerator-daemon: pid and lifecycle ownership disagree; refusing ambiguous cleanup"
        StopRefuseUnrecorded ->
            die "accelerator-daemon: a process with the daemon's identity runs but no pid is recorded; refusing lossy cleanup"
        StopScan -> scanUnrecorded
        StopGraceful pid -> stopGracefully pid
        StopProbe pid -> probeIdentity pid
        StopForce pid -> forceStop pid
        StopRefuseSurvivor pid -> refuseSurvivor pid
      where
        forgetPid = removeIfExists pidPath >> pure True
        scanUnrecorded = do
            running <- hostDaemonIdentityScan cfg daemonExe
            either die (\found -> settle daemonExe pidPath shutdownPath facts{factUnrecordedRunning = Just found}) running
        stopGracefully pid = do
            TIO.writeFile shutdownPath "stop\n"
            graceful <- waitForExit pid daemonExe 20
            either die (\exited -> settle daemonExe pidPath shutdownPath facts{factGracefulExit = Just exited}) graceful
        probeIdentity pid = do
            stillOurs <- hostDaemonProcessRunning cfg pid daemonExe
            either die (\ours -> settle daemonExe pidPath shutdownPath facts{factIdentityOurs = Just ours}) stillOurs
        forceStop pid = do
            stopPid pid
            forced <- waitForExit pid daemonExe 20
            either die (\exited -> settle daemonExe pidPath shutdownPath facts{factForcedExit = Just exited}) forced
        refuseSurvivor pid =
            die ("accelerator-daemon: pid " ++ pid ++ " remained live after forced stop; preserving pid file")
    waitForExit :: String -> FilePath -> Int -> IO (Either String Bool)
    waitForExit _ _ 0 = pure (Right False)
    waitForExit pid daemonExe attempts = do
        running <- hostDaemonProcessRunning cfg pid daemonExe
        case running of
            Left err -> pure (Left err)
            Right False -> pure (Right True)
            Right True -> threadDelay 250000 >> waitForExit pid daemonExe (attempts - 1)
    stopPid pid
        | isWindows (hcSubstrate cfg) = do
            putStrLn ("accelerator-daemon: stopping host daemon pid " ++ pid)
            requireStop =<< runTool cfg PowerShell ["-NoProfile", "-Command", "Stop-Process -Id " ++ pid ++ " -Force -ErrorAction Stop"]
        | otherwise = do
            putStrLn ("accelerator-daemon: stopping host daemon pid " ++ pid)
            requireStop =<< runTool cfg Kill [pid]
    requireStop (Right (ExitSuccess, _, _)) = pure ()
    requireStop (Right (ExitFailure n, _, err)) = die ("accelerator-daemon: forced stop failed (exit " ++ show n ++ "): " ++ err)
    requireStop (Left err) = die ("accelerator-daemon: forced stop failed: " ++ err)

-- | What the daemon's pid file says: absent, present but empty, or one recorded pid.
data HostDaemonPidFile
    = PidFileAbsent
    | PidFileEmpty
    | PidFileRecorded String
    deriving (Eq, Show)

{- | Everything the stop sequence has observed so far.

Each @Maybe@ is a fact not yet observed. The step function asks for exactly the
next one, so the order of observation is decided in pure code and the IO shell
only gathers.
-}
data HostDaemonStopFacts = HostDaemonStopFacts
    { factPidFile :: HostDaemonPidFile
    , factOwnerPresent :: Bool
    , factGracefulExit :: Maybe Bool
    , factIdentityOurs :: Maybe Bool
    , factForcedExit :: Maybe Bool
    , factUnrecordedRunning :: Maybe Bool
    }
    deriving (Eq, Show)

-- | The next thing the stop sequence does: observe a fact, or settle.
data HostDaemonStopStep
    = -- | Nothing is recorded; nothing to stop.
      StopNothing
    | -- | Look for a running process with the daemon's identity when no pid is recorded.
      StopScan
    | -- | The claim is stale: no pid and no process with the daemon's identity.
      StopRelease
    | -- | A process with the daemon's identity runs but no pid names it.
      StopRefuseUnrecorded
    | -- | Ask the recorded pid to exit and observe whether it did.
      StopGraceful String
    | -- | The pid survived: observe whether it is still the daemon.
      StopProbe String
    | -- | The pid is still the daemon: force it, then observe.
      StopForce String
    | -- | The pid is gone or no longer ours: drop the file without any signal.
      StopRemovePid
    | -- | The forced stop did not take: keep the pid file and refuse.
      StopRefuseSurvivor String
    | -- | A pid file with no ownership record, which no sequence of this module produces.
      StopRefuseDisagreement
    deriving (Eq, Show)

{- | The pure decision of the stop sequence.

It never signals a PID whose identity probe does not match: 'StopForce' is
reachable only through @factIdentityOurs == Just True@.
-}
hostDaemonStopStep :: HostDaemonStopFacts -> HostDaemonStopStep
hostDaemonStopStep facts = case (factPidFile facts, factOwnerPresent facts) of
    (PidFileAbsent, False) -> StopNothing
    (PidFileAbsent, True) -> unrecorded
    (PidFileEmpty, True) -> unrecorded
    (PidFileEmpty, False) -> StopRefuseDisagreement
    (PidFileRecorded _, False) -> StopRefuseDisagreement
    (PidFileRecorded pid, True) -> recorded pid
  where
    unrecorded = case factUnrecordedRunning facts of
        Nothing -> StopScan
        Just False -> StopRelease
        Just True -> StopRefuseUnrecorded
    recorded pid = case factGracefulExit facts of
        Nothing -> StopGraceful pid
        Just True -> StopRemovePid
        Just False -> case factIdentityOurs facts of
            Nothing -> StopProbe pid
            Just False -> StopRemovePid
            Just True -> case factForcedExit facts of
                Nothing -> StopForce pid
                Just True -> StopRemovePid
                Just False -> StopRefuseSurvivor pid

-- | Read the pid file as a witness; a present file that is not a pid is refused.
readHostAcceleratorDaemonPidFile :: FilePath -> IO HostDaemonPidFile
readHostAcceleratorDaemonPidFile pidPath = do
    present <- doesFileExist pidPath
    if not present
        then pure PidFileAbsent
        else do
            raw <- TIO.readFile pidPath
            if T.null (T.strip raw)
                then pure PidFileEmpty
                else PidFileRecorded <$> readHostAcceleratorDaemonPid pidPath

{- | Write the POSIX pid file atomically: a temporary file, then a rename, so a
hard kill leaves either no pid file or a whole one.
-}
writeHostAcceleratorDaemonPidAtomic :: FilePath -> String -> IO ()
writeHostAcceleratorDaemonPidAtomic pidPath pid = do
    let temporary = pidPath ++ ".tmp"
    writeFile temporary (pid ++ "\n")
    renameFile temporary pidPath

{- | Whether any process carries the daemon's identity, found without a pid.

POSIX lists every process with its pid and command and matches each command
against the daemon's argv; Windows lists the pids whose executable is the
daemon's copy and confirms each through the same identity probe the pid path
uses.
-}
hostDaemonIdentityScan :: HostConfig -> FilePath -> IO (Either String Bool)
hostDaemonIdentityScan cfg daemonExe
    | isWindows (hcSubstrate cfg) = scanWindowsProcesses
    | otherwise = scanPosixProcesses
  where
    scanWindowsProcesses = do
        listed <-
            runTool
                cfg
                PowerShell
                [ "-NoProfile"
                , "-Command"
                , "Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -eq "
                    ++ powerShellQuoteArg daemonExe
                    ++ " } | ForEach-Object { [Console]::WriteLine($_.ProcessId) }"
                ]
        case listed of
            Left err -> pure (Left ("accelerator-daemon: process identity scan failed: " ++ err))
            Right (ExitFailure n, _, err) -> pure (Left ("accelerator-daemon: process identity scan failed (exit " ++ show n ++ "): " ++ err))
            Right (ExitSuccess, out, _) -> anyRunning (filter (all isDigit) (filter (not . null) (map trim (lines out))))
    scanPosixProcesses = do
        listed <- runTool cfg Ps ["-ww", "-A", "-o", "pid=,command="]
        pure $ case listed of
            Left err -> Left ("accelerator-daemon: process identity scan failed: " ++ err)
            Right (ExitFailure n, _, err) -> Left ("accelerator-daemon: process identity scan failed (exit " ++ show n ++ "): " ++ err)
            Right (ExitSuccess, out, _) -> Right (hostDaemonScanMatches daemonExe out)
    trim = reverse . dropWhile isSpace . reverse . dropWhile isSpace
    anyRunning [] = pure (Right False)
    anyRunning (pid : rest) = do
        running <- hostDaemonProcessRunning cfg pid daemonExe
        case running of
            Left err -> pure (Left err)
            Right True -> pure (Right True)
            Right False -> anyRunning rest

-- | Whether any @pid command@ line of a POSIX process listing is the daemon's own command.
hostDaemonScanMatches :: FilePath -> String -> Bool
hostDaemonScanMatches daemonExe listing = any matchesLine (lines listing)
  where
    matchesLine line = hostDaemonIdentityMatches False daemonExe (Right (ExitSuccess, commandOf line, ""))
    commandOf line = dropWhile isSpace (dropWhile isDigit (dropWhile isSpace line))

waitForHostAcceleratorDaemonReady :: HostConfig -> String -> FilePath -> FilePath -> Int -> IO (Either String ())
waitForHostAcceleratorDaemonReady _ pid _ _ 0 = pure (Left readyTimeoutMessage)
  where
    readyTimeoutMessage =
        "accelerator-daemon: pid "
            ++ pid
            ++ " did not become ready within "
            ++ show hostDaemonReadyTimeoutSeconds
            ++ " seconds"
waitForHostAcceleratorDaemonReady cfg pid daemonExe readyPath attempts = do
    ready <- doesFileExist readyPath
    running <- hostDaemonProcessRunning cfg pid daemonExe
    case running of
        Left err -> pure (Left err)
        Right False -> pure (Left ("accelerator-daemon: pid " ++ pid ++ " exited before readiness"))
        Right True
            | ready -> pure (Right ())
            | otherwise -> threadDelay hostDaemonReadyPollMicros >> waitForHostAcceleratorDaemonReady cfg pid daemonExe readyPath (attempts - 1)

-- A pristine host may install CUDA, VS Build Tools, LLVM, or the Apple build stack before connecting.
hostDaemonReadyTimeoutSeconds :: Int
hostDaemonReadyTimeoutSeconds = 30 * 60

hostDaemonReadyPollMicros :: Int
hostDaemonReadyPollMicros = 5 * 1000000

hostDaemonReadyAttempts :: Int
hostDaemonReadyAttempts = hostDaemonReadyTimeoutSeconds `div` (hostDaemonReadyPollMicros `div` 1000000)

hostDaemonProcessRunning :: HostConfig -> String -> FilePath -> IO (Either String Bool)
hostDaemonProcessRunning cfg pid daemonExe = do
    result <-
        if isWindows (hcSubstrate cfg)
            then
                runTool
                    cfg
                    PowerShell
                    [ "-NoProfile"
                    , "-Command"
                    , "$p = Get-CimInstance Win32_Process -Filter 'ProcessId = " ++ pid ++ "' -ErrorAction SilentlyContinue; if ($null -ne $p) { [Console]::WriteLine($p.ExecutablePath); [Console]::WriteLine($p.CommandLine) }"
                    ]
            else runTool cfg Ps ["-ww", "-p", pid, "-o", "command="]
    pure $ case result of
        Left err -> probeFailure (": " ++ err)
        Right (ExitFailure 1, out, err)
            | not (isWindows (hcSubstrate cfg)) && null (trim (out ++ err)) -> Right False
        Right (ExitFailure n, _, err) -> probeFailure (" (exit " ++ show n ++ "): " ++ err)
        success -> Right (hostDaemonIdentityMatches (isWindows (hcSubstrate cfg)) daemonExe success)
  where
    trim = reverse . dropWhile isSpace . reverse . dropWhile isSpace
    probeFailure detail = Left ("accelerator-daemon: process identity probe failed for pid " ++ pid ++ detail)

hostDaemonIdentityMatches :: Bool -> FilePath -> Either String (ExitCode, String, String) -> Bool
hostDaemonIdentityMatches windows daemonExe result = case result of
    Right (ExitSuccess, out, _) ->
        if windows
            then case filter (not . null) (map trim (lines out)) of
                observedExe : observedCommand : _ ->
                    map toLower (normalise observedExe) == map toLower (normalise daemonExe)
                        && commandMatches True observedCommand
                _ -> False
            else commandMatches False (trim out)
    _ -> False
  where
    trim = reverse . dropWhile isSpace . reverse . dropWhile isSpace
    -- A host reports a command line in one of four spellings depending on
    -- whether it quotes the executable, the arguments, or both. All four are
    -- derived from the one 'hostAcceleratorDaemonArgs' the launch uses, so the
    -- matcher cannot drift from the argv it is matching.
    commandMatches caseInsensitive observed =
        let normalize = if caseInsensitive then map toLower else id
            quote value = "\"" ++ value ++ "\""
            spelling quoteExe quoteArgs =
                normalize
                    ( unwords
                        ( (if quoteExe then quote daemonExe else daemonExe)
                            : map (if quoteArgs then quote else id) hostAcceleratorDaemonArgs
                        )
                    )
         in normalize (trim observed)
                `elem` [spelling exeQuoted argsQuoted | exeQuoted <- [False, True], argsQuoted <- [False, True]]

removeIfExists :: FilePath -> IO ()
removeIfExists path = do
    exists <- doesFileExist path
    when exists (removeFile path)

{- | Poll a resolved URL by folding a 'reachLeaf' (@curl@) into @frame@ via the
self-reference lift. The @expose-port@ step passes 'localContext' because its
authenticated cluster-package opener resolves an endpoint in that exact
container frame. Bounded by @n@ five-second attempts.
-}
waitWebReachable :: HostConfig -> LiftContext -> String -> Int -> IO Bool
waitWebReachable cfg frame url n =
    case withAttempts reachPoll (fromIntegral (max 0 n)) of
        Left _ -> pure False
        Right policy -> do
            outcome <- pollUntilReady policy url (reachProbe frame url) cfg
            pure (either (const False) (const True) outcome)

{- | Gate a chain step against the config snapshot the lifecycle **already
admitted**, without reopening @<project>.dhall@ (§ 15.9).

@project up@ reads and validates the sibling exactly once and hands that
'ValidatedConfig' snapshot to the chain builder, which closes every step over
it. Each step previously called its own @withSiblingProjectConfigContext@, so a
ten-step chain re-read the file ten times and a replacement between two steps
silently split the run across two different configs. The per-step
command-class/capability and runtime-witness gate is unchanged — it is simply
applied to the injected value instead of a fresh read.
-}
demoConfigContext ::
    ProjectConfig configScope ->
    Context.CommandClass ->
    [Context.Capability] ->
    (ProjectConfig configScope -> Context.BinaryContext -> IO a) ->
    IO a
demoConfigContext projectCfg cls caps use = do
    gated <-
        Context.validateRuntimeContext
            (Context.contextRequirement (T.pack demoProject) cls caps)
            (context projectCfg)
    case gated of
        Left err -> die (Context.contextErrorMessage err)
        Right ctx -> use projectCfg ctx

demoContext ::
    ProjectConfig configScope ->
    Context.CommandClass ->
    [Context.Capability] ->
    (Context.BinaryContext -> IO a) ->
    IO a
demoContext projectCfg cls caps use =
    demoConfigContext projectCfg cls caps (const use)

demoAction :: ProjectConfig configScope -> Context.CommandClass -> [Context.Capability] -> IO a -> IO a
demoAction projectCfg cls caps body =
    demoContext projectCfg cls caps (const body)

{- | The full demo lifecycle pulls the large base image, builds the project
image, and duplicates layers through kind. Smaller budgets fail late in
Docker extraction, so reject them before launching the VM. This is the **one
ceiling** — the budget — used **once** as the VM wall (§ O).
-}
demoFullLifecycleResources :: Resources
demoFullLifecycleResources = demoDefaultResources

{- | On Windows the WSL2 swap file (sized to the memory budget) lands on the system
drive alongside the distro's vhdx, so the storage preflight must reserve room for
vhdx **+** swap. Returns the budget resources with storage bumped by the memory
(swap) size; off-Windows callers skip this and preflight the plain budget. Pure.
-}
withWsl2SwapStorage :: Resources -> Either String Resources
withWsl2SwapStorage r = do
    b <- first renderQuantityError (budgetFromResources (envelopeOfResources r))
    let store = gibibytes (budgetStorageBytes b) + gibibytes (budgetMemoryBytes b)
    mkResources (cpu r) (quantityText (memory r)) (T.pack (show store ++ "GiB"))

{- | A case's live environment: the resolved host config, the assertion-frame
lift context where the NodePort is published, the active variant's expected
@message@, its cluster node, its exact durable root projected into that
same assertion frame, the node's own path to that root and the variant's id.
Direct assertions run on the host; VM-backed assertions run in the provider
guest (§ U).
-}
data CaseEnv = CaseEnv AssertionPhase HostConfig LiftContext T.Text String FilePath FilePath T.Text

{- | The demo's assertion-only test suite (development_plan_standards § W, § Z).

The command boundary retains and interprets one exact Harness-scoped project
plan; this value contributes only the safety probe, post-forward assertion
environment, cases, case assertions, and post-reverse absence assertion.  It
therefore has no project-lifecycle self-invocation path.
-}
demoTestSuite :: TestSuite
demoTestSuite =
    TestSuite
        demoTestSafety
        demoOpenAssertions
        demoCases
        demoAssert
        demoAssertReversed

{- | The suite-level fail-fast safety precondition (§ Z): never touch a running
production cluster. Checked before any bring-up; if it holds, no tests run.

The peer precondition — never overwrite a production config — is derived from
installed project identity inside the ownership transaction and runs after the
abandoned-run sweep, so it is deliberately not repeated here (the test-harness-and-run-ownership phase).
-}
demoTestSafety :: IO (Either String ())
demoTestSafety = do
    cfg <- resolveHostConfig
    root <- getCurrentDirectory
    demoTestSafetyWith cfg root

-- | The harness safety check over a given host configuration and project root.
demoTestSafetyWith :: HostConfig -> FilePath -> IO (Either String ())
demoTestSafetyWith cfg root = do
    -- The running-cluster precondition keys off the root's production plan.
    let prodPlan
            | substrateName (hcSubstrate cfg) == LinuxGpu = resolvePlanWithDriver demoProject root Production NvkindDriver
            | otherwise = resolvePlan demoProject root Production
    testSafetyPreconditions (productionClusterRunning cfg prodPlan)

{- | The "production cluster running" safety probe (§ Z), folded into the VM frame
so it actually fires. The demo's cluster lives **inside** the provider VM, so a
metal @kind get clusters@ never sees it (the probe was a
structural no-op). The total provider probe fold checks the direct Docker stack
for the local-host route and VM existence for a guest route. An existing VM is an operator's live stack
(or a crashed run's leftover) whose in-VM cluster the harness must not disturb, so a
present VM refuses the run. The operator tears it down first (@project destroy@, or
@wsl --unregister@ for a crashed WSL2 run). This is also the demo's spatial-isolation
guard: because the cluster and its NodePorts are the VM's, a metal port is never a
collision — a second run is refused by the existing VM (and by the sibling-config
precondition), so runs are mutually exclusive rather than racing.
-}
productionClusterRunning :: HostConfig -> ClusterPlan -> IO Bool
productionClusterRunning cfg plan = do
    provider <- demoProvider cfg
    foldExistsProbe
        (if toolPresent cfg Docker then directClusterExists cfg plan else pure False)
        ( \tool _ _ ->
            if toolPresent cfg tool
                then substrateExists cfg provider
                else pure False
        )
        (providerExistsProbe provider)

{- | The direct lane has no Incus provider. Refuse the harness whenever Docker
still has the managed kind/nvkind control-plane, running or stopped.
-}
directClusterExists :: HostConfig -> ClusterPlan -> IO Bool
directClusterExists cfg plan
    | not (toolPresent cfg Docker) =
        die "test safety: Docker CLI is unavailable, so the direct production-cluster precondition cannot be proven"
    | otherwise = do
        result <- runTool cfg Docker ["ps", "-a", "--format", "{{.Names}}"]
        either die pure (directClusterPresence (clusterNodeNames plan) result)

{- | Fail-closed classifier for the direct harness safety probe. A missing Docker
CLI means no Docker-backed production stack can exist and is handled by the
caller; once the CLI is present, daemon/probe errors are ambiguous and must
refuse the test rather than hiding a stopped control-plane or worker.
-}
directClusterPresence :: [String] -> Either String (ExitCode, String, String) -> Either String Bool
directClusterPresence expected result = case result of
    Right (ExitSuccess, out, _) -> Right (any (`elem` lines out) expected)
    Right (ExitFailure n, _, err) -> Left ("test safety: Docker cluster probe failed (exit " ++ show n ++ "): " ++ err)
    Left err -> Left ("test safety: Docker cluster probe failed: " ++ err)

{- | Observe the metal-host source of the Direct child's exact durable bind.

The child-visible path is a destination inside the project container and is not
meaningful to the sibling Docker daemon that creates nvkind nodes. The current
container is itself the admitted handoff effect, so inspecting its exact mount
destination recovers the Docker-visible source without inventing a second path
contract or falling back to the provider-guest alias.
-}
discoverDirectDockerHostDataPath :: HostConfig -> DemoScopeProjection -> IO FilePath
discoverDirectDockerHostDataPath cfg scope =
    discoverDirectDockerHostDataPathAt cfg (scopeClusterProfile scope) (scopeSourceRoot scope)

discoverDirectDockerHostDataPathAt :: HostConfig -> ClusterProfile -> FilePath -> IO FilePath
discoverDirectDockerHostDataPathAt cfg profile root = do
    let destinationPath = guestProfileDataPath profile root
        template = "{{json .Mounts}}"
    listed <- runTool cfg Docker ["ps", "--format", "{{.ID}}"]
    candidates <- either die pure (directContainerCandidates listed)
    observations <- mapM (\containerId -> runTool cfg Docker ["inspect", "--format", template, containerId]) candidates
    sources <- either die pure (traverse (\observed -> directContainerMountObservation observed >>= directContainerMountSources destinationPath) observations)
    either die pure (directDurableMountSource profile destinationPath (Right (ExitSuccess, unlines (concat sources), "")))

{- | Select, in Haskell, every source Docker reports for the exact destination
from one container's JSON mount list, so a destination that is not ASCII
matches the same way it was written. A departed container yields no output.
-}
directContainerMountSources :: FilePath -> String -> Either String [FilePath]
directContainerMountSources destinationPath raw
    | all isSpace raw = Right []
    | otherwise = case Aeson.eitherDecodeStrict (TextEncoding.encodeUtf8 (T.pack raw)) of
        Left failure -> Left ("direct nvkind durable bind: Docker reported a malformed mount list: " ++ failure)
        Right Aeson.Null -> Right []
        Right (Aeson.Array mounts) -> concat <$> traverse mountSource (Foldable.toList mounts)
        Right _ -> Left "direct nvkind durable bind: Docker reported a mount list that is not an array"
  where
    mountSource (Aeson.Object fields) = case (KeyMap.lookup "Destination" fields, KeyMap.lookup "Source" fields) of
        (Just (Aeson.String mountDestination), Just (Aeson.String mountSourcePath))
            | T.unpack mountDestination == destinationPath -> Right [T.unpack mountSourcePath]
            | otherwise -> Right []
        (Just (Aeson.String _), _) -> Right []
        _ -> Left "direct nvkind durable bind: Docker reported a mount without a destination"
    mountSource _ = Left "direct nvkind durable bind: Docker reported a mount that is not an object"

directContainerMountObservation :: Either String (ExitCode, String, String) -> Either String String
directContainerMountObservation observed = case observed of
    Left failure -> Left ("direct nvkind durable bind: Docker inspect failed: " ++ failure)
    -- A container that exited between Docker's listing and its inspection has no mount to report.
    Right (ExitFailure _, _, err) | "No such object" `isInfixOf` err -> Right ""
    Right (ExitFailure n, _, err) ->
        Left ("direct nvkind durable bind: Docker inspect exited " ++ show n ++ ": " ++ err)
    Right (ExitSuccess, out, _) -> Right out

{- | Validate the complete current Docker container listing before any member
is inspected. Host-network containers inherit the metal hostname, so container
identity comes only from this Docker-owned listing rather than from @HOSTNAME@
or @/etc/hostname@.
-}
directContainerCandidates :: Either String (ExitCode, String, String) -> Either String [String]
directContainerCandidates result = case result of
    Left failure -> Left ("direct nvkind durable bind: Docker container listing failed: " ++ failure)
    Right (ExitFailure n, _, err) ->
        Left ("direct nvkind durable bind: Docker container listing exited " ++ show n ++ ": " ++ err)
    Right (ExitSuccess, out, _) -> case lines out of
        [] -> Left "direct nvkind durable bind: Docker reported no running containers"
        candidates
            | all validContainerId candidates -> Right candidates
            | otherwise -> Left "direct nvkind durable bind: Docker reported a malformed container identity"
  where
    validContainerId candidate = length candidate `elem` [12, 64] && all isHexDigit candidate

{- | Select and validate the sole Docker-visible source reported for the exact
child destination. The source remains profile-scoped and lexical-canonical; an
absent, duplicate, relative, or cross-profile answer is refused before nvkind
configuration is rendered.
-}
directDurableMountSource ::
    ClusterProfile ->
    FilePath ->
    Either String (ExitCode, String, String) ->
    Either String FilePath
directDurableMountSource profile destinationPath result = case result of
    Left failure -> Left ("direct nvkind durable bind: Docker inspect failed: " ++ failure)
    Right (ExitFailure n, _, err) ->
        Left ("direct nvkind durable bind: Docker inspect exited " ++ show n ++ ": " ++ err)
    Right (ExitSuccess, out, _) -> case filter (not . null) (lines out) of
        [sourcePath] -> admitSource sourcePath
        [] -> Left "direct nvkind durable bind: the admitted child destination is absent"
        _ -> Left "direct nvkind durable bind: the admitted child destination is duplicated"
  where
    admitSource sourcePath
        | not (Posix.isAbsolute destinationPath) || Posix.normalise destinationPath /= destinationPath =
            Left "direct nvkind durable bind: child destination is not absolute lexical-canonical"
        | not (Posix.isAbsolute sourcePath) || Posix.normalise sourcePath /= sourcePath =
            Left "direct nvkind durable bind: Docker reported a non-canonical source"
        | not (profileDataSegments profile `isSuffixOf` Posix.splitDirectories sourcePath) =
            Left "direct nvkind durable bind: Docker source does not retain the exact run profile"
        | otherwise = Right sourcePath

{- | Project the admitted host root's exact profile into the assertion frame.
The provider's share projection retains native paths for Direct, Lima, and
Incus, and maps Windows drive paths into the WSL2 guest.
-}
demoAssertionDurableRoot :: Substrate -> ClusterProfile -> FilePath -> Either String FilePath
demoAssertionDurableRoot sub profile root =
    hpsGuestPath <$> first show (planProviderShare provider (profileDataPath profile root))
  where
    provider = selectProviderKind (providerKindForSubstrate sub) demoVMHandles

{- | Resolve the assertion environment after the command-owned exact forward
interpreter has brought this Harness variant up.  The variant identity is
threaded into reporting by the engine; the expected served message comes from
the still-owned generated config.
-}
demoOpenAssertions :: AssertionPhase -> VariantId -> IO CaseEnv
demoOpenAssertions phase ident = do
    putStrLn ("test run: opening assertions for exact Harness variant " ++ T.unpack (variantIdText ident))
    cfg <- resolveHostConfig
    cfgPath <- siblingProjectConfigPath (T.pack demoProject)
    projectCfg <- decodeProjectConfigFile cfgPath
    scope <- either die pure (demoOwnedScopeProjection projectCfg)
    let node = clusterName (containerPlan scope) ++ "-control-plane"
    durableRoot <-
        either die pure $
            demoAssertionDurableRoot
                (hcSubstrate cfg)
                (scopeClusterProfile scope)
                (scopeSourceRoot scope)
    pure (CaseEnv phase cfg (demoTestFrameContext (hcSubstrate cfg)) (message projectCfg) node durableRoot (scopeInNodePath scope) (variantIdText ident))

{- | Prove the command-owned exact reverse projection left no live test stack.

This assertion runs only after that projection settles and while the generated
Harness config is still owned, so it can derive the exact run-scoped cluster
profile without performing lifecycle work itself.
-}
demoAssertReversed :: IO ()
demoAssertReversed = do
    cfgPath <- siblingProjectConfigPath (T.pack demoProject)
    projectCfg <- decodeProjectConfigFile cfgPath
    scope <- either die pure (demoOwnedScopeProjection projectCfg)
    verifyHarnessTeardown (scopeClusterProfile scope)

{- | A green variant requires a proven-empty teardown, not merely a zero exit
from best-effort lifecycle cleanup.
-}
verifyHarnessTeardown :: ClusterProfile -> IO ()
verifyHarnessTeardown profile = do
    cfg <- resolveHostConfig
    root <- getCurrentDirectory
    windowsHome <- if isWindows (hcSubstrate cfg) then Just <$> getEnv "USERPROFILE" else pure Nothing
    verifyHarnessHostArtifacts root windowsHome
    provider <- demoProvider cfg
    foldExistsProbe
        ( do
            unless (toolPresent cfg Docker) $
                die "test teardown: Docker is unavailable, so absence of the direct nvkind stack cannot be proven"
            let plan = resolvePlanWithDriver demoProject root profile NvkindDriver
            remaining <- directClusterExists cfg plan
            when remaining (die "test teardown: the direct nvkind stack still exists after project destroy")
        )
        ( \tool _ _ -> do
            unless (toolPresent cfg tool) $
                die "test teardown: the provider probe is unavailable, so VM deletion cannot be proven"
            remaining <- substrateExists cfg provider
            when remaining (die ("test teardown: managed VM still exists after project destroy: " ++ providerVmId provider))
        )
        (providerExistsProbe provider)

{- | A refusal of the harness host teardown check, carrying the reason it names. The
check raises it as a value so a caller can tell "lifecycle operation remains active",
"ownership remains", "PID remains" and "cannot inspect" apart.
-}
newtype HostTeardownRefusal = HostTeardownRefusal String
    deriving (Eq, Show)

instance Exception HostTeardownRefusal

-- | The harness host teardown check as a value: the first refusal, or success.
harnessHostArtifactsRefusal :: FilePath -> Maybe FilePath -> IO (Either HostTeardownRefusal ())
harnessHostArtifactsRefusal root windowsHome = try (checkHarnessHostArtifacts root windowsHome)

{- | Assert absence through the same protected state the host lifecycle owns.

The optional home names the Windows wall's user profile; other hosts have no
wall. A never-used store is absent, while a live exclusive entry, retained
record, or failed observation refuses the teardown proof. Existing scaffolding
and a released wall's monotonic fence do not mean a resource remains owned.
-}
verifyHarnessHostArtifacts :: FilePath -> Maybe FilePath -> IO ()
verifyHarnessHostArtifacts root windowsHome =
    harnessHostArtifactsRefusal root windowsHome >>= either (\(HostTeardownRefusal reason) -> die reason) pure

checkHarnessHostArtifacts :: FilePath -> Maybe FilePath -> IO ()
checkHarnessHostArtifacts root windowsHome = do
    let ctx = Context.hostOrchestratorContext (T.pack demoProject) (T.pack demoProject) (T.pack root)
        assertNoPid = do
            present <- pathPresent (hostAcceleratorDaemonPath ctx "accelerator.pid")
            when present (refuse "test teardown: host accelerator daemon PID remains after project destroy")
    daemonStorePresent <- pathPresent (hostAcceleratorDaemonDir ctx </> ".claims")
    if daemonStorePresent
        then do
            opened <- openProtectedStore (hostAcceleratorDaemonDir ctx </> ".claims")
            store <-
                either
                    (refuse . ("test teardown: cannot inspect host accelerator daemon: " ++) . T.unpack . protectedErrorMessage)
                    pure
                    opened
            assertReleased "host accelerator daemon" store $ \session -> do
                assertNoPid
                hostAcceleratorDaemonOwned session
        else assertNoPid
    case windowsHome of
        Nothing -> pure ()
        Just home -> do
            let stateDirectory = home </> ".hostbootstrap" </> "global-wall"
            wallStorePresent <- pathPresent stateDirectory
            when wallStorePresent $ do
                opened <- openProtectedStore stateDirectory
                store <-
                    either
                        ( refuse
                            . ("test teardown: cannot inspect the global WSL2 wall: " ++)
                            . show
                            . HostWallJournalFailure
                            . T.unpack
                            . protectedErrorMessage
                        )
                        pure
                        opened
                assertReleased "global WSL2 wall" store $ \session -> do
                    observed <- hostWallOwnershipPresent session
                    either (refuse . T.unpack . protectedErrorMessage) pure observed
  where
    refuse = throwIO . HostTeardownRefusal
    pathPresent path = do
        observed <- tryIOError (getPermissions path)
        case observed of
            Right _ -> pure True
            Left failure
                | isDoesNotExistError failure -> pure False
                | otherwise -> throwIO failure
    assertReleased ::
        String ->
        ProtectedStore ->
        (forall session. ProtectedSession session -> IO Bool) ->
        IO ()
    assertReleased resource store observe = do
        entered <- tryProtectedEntry store (\session -> Right <$> observe session)
        case entered of
            Left failure -> refuse (inspectionRefusal failure)
            Right Nothing -> refuse ("test teardown: " ++ resource ++ " lifecycle operation remains active after project destroy")
            Right (Just True) -> refuse ("test teardown: " ++ resource ++ " ownership remains after project destroy")
            Right (Just False) -> pure ()
      where
        inspectionRefusal failure = "test teardown: cannot inspect " ++ resource ++ ": " ++ T.unpack (protectedErrorMessage failure)

{- | The per-case assertions against the live persistent stack @project up@ brought
up. Every case runs where the NodePort is published: the Direct host or the
provider guest, reached through the same lift (§ U). The assertion environment
also carries the run's durable root projected into that frame.
-}
demoAssert :: CaseEnv -> Case -> IO AssertionVerdict
demoAssert (CaseEnv phase cfg frame expectedMessage node durableRoot inNodePath row) c = case caseIdText (caseId c) of
    "pristine-bootstrap" -> assertReachable cfg frame node 30080 "/api/budget" "the in-cluster webservice"
    "web-build" -> assertReachable cfg frame node 30080 "/app.js" "the esbuild SPA bundle"
    "e2e-tabs" -> assertE2EInVM cfg frame node expectedMessage row durableRoot inNodePath
    "registry-persistence" -> assertRegistrySurvivesRestart cfg frame node
    "durable-readback" -> assertDurableReadback phase cfg frame node durableRoot inNodePath
    other -> pure (AssertionFail ("unknown demo case: " ++ T.unpack other))

{- | Reachability assertion: poll the endpoint from @frame@ (the VM frame, where
the NodePort lives) via the lifted 'reachLeaf' probe, passing when it answers.
-}
assertReachable :: HostConfig -> LiftContext -> String -> Int -> String -> String -> IO AssertionVerdict
assertReachable cfg frame node port path what = do
    let url = "http://" ++ node ++ ":" ++ show port ++ path
        unreachable cause = AssertionFail (what ++ " was not reachable at " ++ url ++ ": " ++ cause)
    reached <- waitClusterServiceReachable cfg frame url 12
    pure (either unreachable (const AssertionPass) reached)

{- | Poll a cluster service URL from @frame@ with a lifted @curl@ container. The
result is the rendered 'PollError' on failure, so a caller's verdict carries the
cause: a deterministic lift or container failure ('clusterServiceProbeResult')
ends the poll at once instead of reading as an unreachable service.
-}
waitClusterServiceReachable :: HostConfig -> LiftContext -> String -> Int -> IO (Either String ())
waitClusterServiceReachable cfg frame url attempts =
    case withAttempts reachPoll (fromIntegral (max 0 attempts)) of
        Left failure -> pure (Left (show failure))
        Right policy -> do
            outcome <- pollUntilReady policy url probe cfg
            pure (first renderPollError outcome)
  where
    probe hostCfg = clusterServiceProbeResult <$> liftLeaf hostCfg frame command
    command = RawCmd "docker" ["run", "--rm", "--network", "kind", "--entrypoint", "curl", demoProjectImage, "--fail", "--silent", "--show-error", url]

{- | Classify one lifted @docker run curl@ result. Exit 0 is ready. A lift error, or
a @docker run@ exit of 125 (the daemon refused), 126 (not invocable), or 127
(not found), cannot change on a retry and is 'Failed'; any other nonzero exit
(curl 7 is "connection refused") means the service has not answered yet.
-}
clusterServiceProbeResult :: Either String (ExitCode, String, String) -> ProbeResult ()
clusterServiceProbeResult result = case result of
    Right (ExitSuccess, _, _) -> ProbeReady ()
    Left err -> Failed (ProbeFailure "cluster service probe" ("could not run: " ++ err))
    Right (ExitFailure code, out, err)
        | code `elem` [125, 126, 127] -> Failed (ProbeFailure "cluster service probe" (dockerRunRefused code (err ++ out)))
        | otherwise -> NotReady ("cluster service endpoint has not answered (exit " ++ show code ++ ")")
  where
    dockerRunRefused code output = "docker run exited " ++ show code ++ ": " ++ take 1000 (dropWhile isSpace output)

{- | The @e2e-tabs@ case, closed through the routed contract and not through a process exit.

The client container runs the base image's Playwright from the Kind network against the run-scoped
control-plane target, for the variant's message. Before a browser starts the case refuses a service
that answers another variant's message, and a roster the runner's own listing or the service's own
served routes disagree with. After the run it reads the journal of the web pods and the marker the
service left, and every case the plan implies must close against them: the runner's exit code can
add a refusal and never removes one. A refusal is a case 'AssertionFail', not a crashed matrix.
-}
assertE2EInVM :: HostConfig -> LiftContext -> String -> T.Text -> T.Text -> FilePath -> FilePath -> IO AssertionVerdict
assertE2EInVM cfg frame node expectedMessage row durableRoot inNodePath = do
    expectation <- resolveAcceleratorE2E cfg frame node
    case expectation of
        Left failMsg -> pure (AssertionFail failMsg)
        Right mBackend -> do
            run <- T.take 16 . sha256HexBytes <$> getRandomBytes 24
            let inputs = E2EInputs node expectedMessage row run (maybe NoDaemonLane DaemonLane mBackend)
            closed <- runExceptT (closeE2E (liftLeaf cfg frame) inputs durableRoot inNodePath)
            mapM_ (mapM_ (putStrLn . renderReceipt)) closed
            pure (e2eVerdict closed)

-- | The verdict of one closure: a refusal fails the case with its text, and a closure that holds every receipt passes it.
e2eVerdict :: Either String [Receipt] -> AssertionVerdict
e2eVerdict = either AssertionFail (const AssertionPass)

{- | One run of the case: the deployment measured from the project image, the service's served message
and routes, the runner's listing admitted into a plan, the run, and the service's own record of it
closed against that plan. Every step that cannot continue refuses with its label and its output.
The leaf runner is a parameter, so the whole closure runs without a cluster.
-}
closeE2E :: (LiftLeaf -> IO (Either String (ExitCode, String, String))) -> E2EInputs -> FilePath -> FilePath -> ExceptT String IO [Receipt]
closeE2E runLeaf inputs durableRoot inNodePath = do
    digest <- succeeds "the project binary digest" (RawCmd "docker" ["run", "--rm", "--entrypoint", "sha256sum", demoProjectImage, "/usr/local/bin/hostbootstrap-demo"])
    deployment <- maybe (throwE ("e2e: not one sha256sum line for the project binary: " ++ digest)) pure (parseBinaryDigest digest)
    served <- succeeds "the served budget" budgetProbe
    either (throwE . show) pure (checkServedMessage (e2eMessage inputs) (utf8Bytes served))
    _ <- succeeds "the marker removal" (RawCmd "docker" ["exec", node, "rm", "-f", inNodePath Posix.</> "web" Posix.</> "marker"])
    routes <- decodeRoutes . utf8Bytes <$> succeeds "the served routes" (RawCmd "cat" [durableRoot Posix.</> "web" Posix.</> "routes.txt"])
    listing <- succeeds "the case listing" (client ListCases)
    discovery <- either (throwE . show) pure (decodeDiscovery (utf8Bytes listing))
    plan <- either (throwE . renderRefusals) pure (admitPlan (Identity (e2eRun inputs) deployment) inventory routes discovery)
    (code, out, err) <- leaf "the browser run" (client RunCases)
    report <- either (throwE . unreadableReport (err ++ out)) pure (decodeReport (exitCodeNumber code) (utf8Bytes out))
    logs <- succeeds "the service log" (RawCmd "docker" (webLogArgs node))
    let (journal, ignored) = splitServiceLog (utf8Bytes logs)
    liftIO (putStrLn ("e2e: the web pods' log held " ++ show ignored ++ " lines that are not journal lines"))
    hits <- either (throwE . show) pure (decodeJournal journal)
    (_, marker, _) <- leaf "the stored marker" (RawCmd "cat" [durableRoot Posix.</> "web" Posix.</> "marker"])
    either (throwE . renderRefusals) pure (closeRun plan report (Witness hits (storedWitness (BSC.pack durableMarker) (utf8Bytes marker) hits)))
  where
    node = e2eNode inputs
    inventory = rowInventory (e2eLane inputs) (e2eRow inputs) (T.pack (node ++ ":30080"))
    client mode = RawCmd "docker" (e2eRunnerArgs mode inputs)
    -- The same read the public route answers, with no run token, so no case can claim it.
    budgetProbe = RawCmd "docker" ["run", "--rm", "--network", "kind", "--entrypoint", "curl", demoProjectImage, "--silent", "--show-error", "--max-time", "10", "http://" ++ node ++ ":30080/api/budget"]
    leaf label command = ExceptT (first ((label ++ ": ") ++) <$> runLeaf command)
    succeeds label command = do
        (code, out, err) <- leaf label command
        case code of
            ExitSuccess -> pure out
            ExitFailure n -> throwE (stepFailure label n (err ++ out))

-- | A step that exited non-zero: its label, its exit code and the tail of its output.
stepFailure :: String -> Int -> String -> String
stepFailure label code output = label ++ " failed (exit " ++ show code ++ "):\n" ++ boundedDiagnostic output

-- | A runner report the contract could not read, with the tail of the output it came from.
unreadableReport :: String -> Refusal -> String
unreadableReport output refusal = show refusal ++ " in the runner's report:\n" ++ boundedDiagnostic output

-- | The tail of a subprocess's output, which is where its failure is.
boundedDiagnostic :: String -> String
boundedDiagnostic output =
    let meaningful = dropWhile isSpace output
     in if null meaningful
            then "(no subprocess output)"
            else reverse (take 4000 (reverse meaningful))

-- | Captured output as the bytes the routed contract decodes.
utf8Bytes :: String -> BS.ByteString
utf8Bytes = TextEncoding.encodeUtf8 . T.pack

exitCodeNumber :: ExitCode -> Int
exitCodeNumber ExitSuccess = 0
exitCodeNumber (ExitFailure n) = n

{- | The client container as one @docker run@ argument vector over the project image and the base
image's global module path: no shell, each value its own argument, so it is asserted by value.
-}
e2eRunnerArgs :: E2EMode -> E2EInputs -> [String]
e2eRunnerArgs = e2eClientArgs demoProjectImage baseNodeModulesPath

-- | Delete the registry pod inside the kind node so it restarts from the durable store.
registryRestartArgs :: String -> [String]
registryRestartArgs node = ["exec", node, "kubectl", "delete", "pod", "-l", "app=registry", "--wait=true"]

-- | Wait for the restarted registry Deployment to roll out again.
registryRolloutArgs :: String -> [String]
registryRolloutArgs node = ["exec", node, "kubectl", "rollout", "status", "deployment/registry", "--timeout=120s"]

-- | Read the UID of the registry pod, which a restart must change.
registryPodUidArgs :: String -> [String]
registryPodUidArgs node =
    ["exec", node, "kubectl", "get", "pod", "-l", "app=registry", "-o", "jsonpath={.items[0].metadata.uid}"]

{- | The registry's manifest URL for one reference (a tag or a digest) of the pushed image,
at the authority the persistence case dials.
-}
registryManifestUrl :: String -> String -> String
registryManifestUrl node reference = registryRepositoryUrl node ++ "/manifests/" ++ reference

-- | The registry's URL for the pushed image's repository, at the authority the persistence case dials.
registryRepositoryUrl :: String -> String
registryRepositoryUrl node = "http://" ++ authority ++ "/v2/" ++ demoImageRepository
  where
    authority = node ++ ":" ++ show registryNodePort

-- | The registry's tag-list URL for the pushed image.
registryTagsUrl :: String -> String
registryTagsUrl node = registryRepositoryUrl node ++ "/tags/list"

{- | One manifest request as a @docker run curl@ argument vector on the Kind network: a
@HEAD@ that dumps the headers (the status and @Docker-Content-Digest@) with every
manifest media type accepted, so the registry answers with the stored manifest for the
reference rather than converting it.
-}
registryManifestProbeArgs :: String -> [String]
registryManifestProbeArgs url =
    ["run", "--rm", "--network", "kind", "--entrypoint", "curl", demoProjectImage]
        ++ ["--silent", "--show-error", "--max-time", "10", "--head"]
        ++ ["--header", "Accept: " ++ intercalate ", " manifestMediaTypes, url]
  where
    manifestMediaTypes =
        [ "application/vnd.oci.image.index.v1+json"
        , "application/vnd.oci.image.manifest.v1+json"
        , "application/vnd.docker.distribution.manifest.list.v2+json"
        , "application/vnd.docker.distribution.manifest.v2+json"
        ]

-- | The tag list as one @docker run curl@ argument vector on the Kind network.
registryTagsProbeArgs :: String -> [String]
registryTagsProbeArgs url =
    ["run", "--rm", "--network", "kind", "--entrypoint", "curl", demoProjectImage]
        ++ ["--fail", "--silent", "--show-error", "--max-time", "10", url]

{- | The manifest digest a registry answered a manifest @HEAD@ with: the status must be
200 and the @Docker-Content-Digest@ header must carry a well-formed digest. Pure, so it
is unit-tested.
-}
registryManifestDigest :: String -> Either String String
registryManifestDigest headers = case responseStatus headers of
    Just 200 -> maybe (Left "the answer carried no well-formed Docker-Content-Digest header") Right digestHeader
    Just code -> Left ("the registry answered HTTP " ++ show code)
    Nothing -> Left "the answer carried no HTTP status line"
  where
    digestHeader =
        case [value | line <- lines headers, Just value <- [headerValue line], isSha256Digest value] of
            [] -> Nothing
            values -> Just (last values)
    headerValue line = case break (== ':') line of
        (name, ':' : value) | map toLower name == "docker-content-digest" -> Just (filter (not . isSpace) value)
        _ -> Nothing

{- | The tags a registry @tags/list@ body names, when it is the JSON object the API
promises. Pure, so it is unit-tested.
-}
registryTagList :: String -> Maybe [String]
registryTagList body = do
    value <- Aeson.decodeStrict (BSC.pack body)
    case value of
        Aeson.Object fields -> case KeyMap.lookup "tags" fields of
            Just (Aeson.Array tags) -> traverse tagName (Foldable.toList tags)
            _ -> Nothing
        _ -> Nothing
  where
    tagName (Aeson.String tag) = Just (T.unpack tag)
    tagName _ = Nothing

{- | What one pull of the pushed image by digest observed: the digest the tag resolved to
(the pushed one), the digest the registry served for a request by that digest, and the
tags the repository holds. Pure, so the decision is unit-tested.
-}
registryPullVerdict ::
    String ->
    Either String String ->
    Either String String ->
    Maybe [String] ->
    Either String String
registryPullVerdict moment tagged pulled tags = do
    pushed <- first (\cause -> moment ++ ": resolving tag " ++ demoImageTag ++ ": " ++ cause) tagged
    served <- first (\cause -> moment ++ ": pulling " ++ pushed ++ " by digest: " ++ cause) pulled
    if served /= pushed
        then Left (moment ++ ": pulling " ++ pushed ++ " by digest served " ++ served)
        else case tags of
            Just [onlyTag] | onlyTag == demoImageTag -> Right pushed
            Just names -> Left (unexpectedTags names)
            Nothing -> Left (moment ++ ": the tag list was unreadable")
  where
    unexpectedTags names = moment ++ ": the repository holds the tags " ++ show names ++ ", not exactly " ++ show demoImageTag

{- | The pulled digest before and after the registry restart must be the one digest: the
restarted registry serves the image that was pushed, not a different or recreated one.
-}
registryPullContinuity :: Either String String -> Either String String -> AssertionVerdict
registryPullContinuity before after = case (before, after) of
    (Left cause, _) -> AssertionFail ("registry-persistence: " ++ cause)
    (_, Left cause) -> AssertionFail ("registry-persistence: " ++ cause)
    (Right pushed, Right pulled)
        | pushed == pulled -> AssertionPass
        | otherwise ->
            AssertionFail
                ( "registry-persistence: the image pulled by digest after the restart ("
                    ++ pulled
                    ++ ") is not the one pulled before it ("
                    ++ pushed
                    ++ ")"
                )

{- | Resolve the accelerator e2e expectation for the detected substrate, folded
into the same VM frame the e2e runs in. A lane WITH a daemon backend must have a
daemon actually serving before the browser e2e asserts the real add result, so we
poll the ingress first — @/api/accelerator/add@ answers HTTP 200 only when a
connected daemon returns a success (503 otherwise, § AA / accelerator_daemon.md),
so a passing @curl -f@ probe is proof the whole daemon path (worker build →
WebSocket connect → CBOR round-trip) is live. Returns:

  * @Right Nothing@  — no accelerator lane on this substrate (windows-cpu): the
    e2e keeps the no-in-process-fallback "unavailable" assertion.
  * @Right (Just b)@ — a daemon is serving; the e2e asserts the real sum, the
    backend @b@, and a non-empty artifact hash (a fake in-process path cannot pass).
  * @Left msg@       — a lane exists but no daemon became ready in time: a real
    failure (the accelerator path is broken), surfaced as a case 'Fail'.

The host-resident daemon (Apple Silicon / Windows GPU) is started by the chain's
@accelerator-daemon@ post-handoff step during @project up@ (§ Y), so by the time the
harness runs @e2e-tabs@ it is already building/connecting; in-cluster daemon lanes
(Linux CPU/GPU) start their pod during @deploy-chart@.
-}
resolveAcceleratorE2E :: HostConfig -> LiftContext -> String -> IO (Either String (Maybe T.Text))
resolveAcceleratorE2E cfg frame node =
    case acceleratorBackendForSubstrate (hcSubstrate cfg) of
        Left _ -> pure (Right Nothing)
        Right backend -> do
            putStrLn "e2e: waiting for the accelerator daemon to build its worker and connect…"
            ready <- waitClusterServiceReachable cfg frame acceleratorProbeUrl acceleratorReadyAttempts
            let serving = Right (Just (backendName backend))
            pure (either neverServed (const serving) ready)
  where
    -- The add endpoint answers 200 only when a daemon computes the sum; the probe
    -- values match the SPA defaults the e2e submits (1.5 + 2.25 = 3.75).
    acceleratorProbeUrl = "http://" ++ node ++ ":30080/api/accelerator/add?requestId=e2e-probe&left=1.5&right=2.25"
    -- 60 × 5 s (reachPoll) ≈ 5 min ceiling — ample for ensure (a verified no-op when
    -- present) + the tiny worker build + the WebSocket connect.
    acceleratorReadyAttempts = 60
    neverServed cause = Left ("e2e: the accelerator daemon never served a result at " ++ acceleratorProbeUrl ++ ": " ++ cause)

{- | The @registry-persistence@ case — the S3-backing proof. Confirm the pushed
image's @tags/list@ is reachable (200) and record the registry pod's UID, delete
the pod and wait its rollout, then require a different UID and a reachable
@tags/list@ AGAIN. With the old ephemeral pod-filesystem storage the restarted
registry would be empty (@tags/list@ 404, which 'reachLeaf'\'s @curl -f@ reports as
unreachable); S3-backed, the new pod re-reads the blobs from the bucket and it
stays 200. A failed restart or an unchanged UID is a failure, not a pass on the
old pod. Reuses the VM-frame lift so the probe and the @kubectl@ restart both run
where the NodePort is published. @durable-readback@ runs after it on the same
stack, which is safe because this case waits for the new registry rollout before
returning and leaves a healthy registry pod.
-}
assertRegistrySurvivesRestart :: HostConfig -> LiftContext -> String -> IO AssertionVerdict
assertRegistrySurvivesRestart cfg frame node = do
    let tagsUrl = registryTagsUrl node
    before <- waitClusterServiceReachable cfg frame tagsUrl 6
    case before of
        Left cause -> pure (AssertionFail ("registry-persistence: pushed image not present before restart at " ++ tagsUrl ++ ": " ++ cause))
        Right () -> do
            pulledBefore <- pullPushedImage "before the restart"
            uidBefore <- readRegistryPodUid
            deleted <- liftLeaf cfg frame (RawCmd "docker" (registryRestartArgs node))
            restarted <- case deleted of
                Right (ExitSuccess, _, _) -> liftLeaf cfg frame (RawCmd "docker" (registryRolloutArgs node))
                other -> pure other
            uidAfter <- readRegistryPodUid
            reachable <- case restarted of
                Right (ExitSuccess, _, _) -> either (const False) (const True) <$> waitClusterServiceReachable cfg frame tagsUrl 24
                _ -> pure False
            case registryRestartVerdict restarted uidBefore uidAfter reachable of
                AssertionPass -> do
                    pulledAfter <- pullPushedImage "after the restart"
                    pure (registryPullContinuity pulledBefore pulledAfter)
                failed -> pure failed
  where
    -- Resolve the pushed tag to its digest, request the manifest by that digest, and read the
    -- tag list: the registry-protocol pull of the pushed image through the dialled authority.
    pullPushedImage moment = do
        tagged <- manifestDigestAt (registryManifestUrl node demoImageTag)
        pulled <- case tagged of
            Right digest -> manifestDigestAt (registryManifestUrl node digest)
            Left cause -> pure (Left cause)
        tagList <- liftLeaf cfg frame (RawCmd "docker" (registryTagsProbeArgs (registryTagsUrl node)))
        let tags = case tagList of
                Right (ExitSuccess, out, _) -> registryTagList out
                _ -> Nothing
        pure (registryPullVerdict moment tagged pulled tags)
    manifestDigestAt url = do
        result <- liftLeaf cfg frame (RawCmd "docker" (registryManifestProbeArgs url))
        pure $ case result of
            Right (ExitSuccess, out, _) -> registryManifestDigest out
            Right (ExitFailure code, out, err) -> Left (curlFailed code (err ++ out))
            Left err -> Left ("could not run: " ++ err)
      where
        curlFailed code output = "curl exited " ++ show code ++ ": " ++ take 500 (dropWhile isSpace output)
    readRegistryPodUid = do
        result <- liftLeaf cfg frame (RawCmd "docker" (registryPodUidArgs node))
        pure $ case result of
            Right (ExitSuccess, out, _) | uid <- filter (not . isSpace) out, not (null uid) -> Just uid
            _ -> Nothing

{- | The @registry-persistence@ decision over its four observations: the restart
result (the delete, then the rollout wait), the registry pod UID before and after
(Nothing when it could not be read), and whether @tags/list@ answered again. Only
a successful restart that replaced the pod with a new UID and kept the image
served passes; a failed restart carries its captured output.
-}
registryRestartVerdict ::
    Either String (ExitCode, String, String) ->
    Maybe String ->
    Maybe String ->
    Bool ->
    AssertionVerdict
registryRestartVerdict restart uidBefore uidAfter tagsReachable = case restart of
    Left err -> AssertionFail ("registry-persistence: the registry restart could not run: " ++ err)
    Right (ExitFailure code, out, err) -> AssertionFail (restartFailure code (err ++ out))
    Right (ExitSuccess, _, _) -> case (uidBefore, uidAfter) of
        (Just before, Just after)
            | before == after ->
                AssertionFail ("registry-persistence: the registry pod UID is unchanged (" ++ before ++ "), so no restart was observed")
            | tagsReachable -> AssertionPass
            | otherwise ->
                AssertionFail "registry-persistence: the pushed image was LOST after a registry pod restart (storage is not durable)"
        _ -> AssertionFail "registry-persistence: the registry pod UID could not be read before and after the restart"
  where
    restartFailure code output =
        "registry-persistence: the registry restart failed (exit " ++ show code ++ "):\n" ++ take 4000 (dropWhile isSpace output)

{- | Write and read the marker through the live service's plan-owned durable
root. The assertion remains lifecycle-free: it proves the configured case and
leaves the later same-run destroy/recreate acceptance cycle to the harness
engine that owns lifecycle interpretation.
-}
assertDurableReadback :: AssertionPhase -> HostConfig -> LiftContext -> String -> FilePath -> FilePath -> IO AssertionVerdict
assertDurableReadback phase cfg frame node durableRoot inNodePath = do
    let probes = durableReadbackProbes phase node durableRoot
    -- Each step is one argument vector run through the one interpreter; every
    -- comparison is done here in Haskell. Stop at the first failing step.
    posted <- runAll (durableMarkerWrite probes)
    case posted of
        Left failure -> failWithDiagnostics failure
        Right () -> do
            served <- liftLeaf cfg frame (durableMarkerRead probes)
            stored <- liftLeaf cfg frame (RawCmd "cat" [durableMarkerFile probes])
            case (served, stored) of
                (Right (ExitSuccess, servedOut, _), Right (ExitSuccess, storedOut, _))
                    | servedOut == durableMarker && storedOut == durableMarker -> pure AssertionPass
                    | otherwise -> failWithDiagnostics (markerMismatch servedOut storedOut)
                (Right (ExitFailure code, out, err), _) -> failWithDiagnostics (failedWithExit "service read" code (err ++ out))
                (_, Right (ExitFailure code, out, err)) -> failWithDiagnostics (failedWithExit "durable file read" code (err ++ out))
                (Left err, _) -> pure (AssertionFail ("durable-readback: " ++ err))
                (_, Left err) -> pure (AssertionFail ("durable-readback: " ++ err))
  where
    bounded = take 1000 . dropWhile isSpace
    failedWithExit action code output = action ++ " failed (exit " ++ show code ++ "): " ++ bounded output
    markerMismatch servedOut storedOut =
        "marker mismatch: the service answered " ++ show (take 200 servedOut) ++ " and the durable file held " ++ show (take 200 storedOut)
    runAll [] = pure (Right ())
    runAll (step : rest) = do
        result <- liftLeaf cfg frame step
        case result of
            Right (ExitSuccess, _, _) -> runAll rest
            Right (ExitFailure code, out, err) -> pure (Left (failedWithExit "write" code (err ++ out)))
            Left err -> pure (Left err)
    failWithDiagnostics failure = do
        collected <- mapM (\(label, probe) -> fmap ((,) label) (liftLeaf cfg frame probe)) (durableReadbackDiagnostics node durableRoot inNodePath)
        let render (label, result) = label ++ ": " ++ either id (\(_, out, err) -> bounded (out ++ err)) result
            diagnostics = unlines (map render collected)
        pure (AssertionFail ("durable-readback: " ++ failure ++ "\n" ++ diagnostics))

-- | The marker the durable readback writes before a restart and reads back after it.
durableMarker :: String
durableMarker = "hostbootstrap-destroy-up-v1"

-- | The argument vectors of the durable readback, by phase.
data DurableReadbackProbes = DurableReadbackProbes
    { durableMarkerWrite :: [LiftLeaf]
    -- ^ steps that run before the read (a POST of the marker, in the first phase only)
    , durableMarkerRead :: LiftLeaf
    -- ^ the GET through the live service
    , durableMarkerFile :: FilePath
    -- ^ the marker file under the plan-owned durable root
    }

durableReadbackProbes :: AssertionPhase -> String -> FilePath -> DurableReadbackProbes
durableReadbackProbes phase node durableRoot =
    DurableReadbackProbes
        { durableMarkerWrite = case phase of
            BeforeRestart -> [curl ["-X", "POST", url]]
            AfterRestart -> []
        , durableMarkerRead = curl [url]
        , durableMarkerFile = durableRoot Posix.</> "web" Posix.</> "marker"
        }
  where
    url = "http://" ++ node ++ ":30080/api/durable/marker"
    curl rest =
        RawCmd "docker" (["run", "--rm", "--network", "kind", "--entrypoint", "curl", demoProjectImage, "--fail", "--silent", "--show-error"] ++ rest)

-- | Best-effort diagnostics for a failed readback, one labelled argument vector each.
durableReadbackDiagnostics :: String -> FilePath -> FilePath -> [(String, LiftLeaf)]
durableReadbackDiagnostics node durableRoot inNodePath = durableRootProbes ++ kindNodeProbes
  where
    durableRootProbes =
        [ ("durable-root", RawCmd "readlink" ["-f", durableRoot])
        , ("durable-root-listing", RawCmd "ls" ["-ld", durableRoot, durableRoot Posix.</> "web"])
        , ("durable-marker", RawCmd "cat" [durableRoot Posix.</> "web" Posix.</> "marker"])
        ]
    kindNodeProbes =
        [ ("node-mount", RawCmd "docker" ["exec", node, "findmnt", "-T", inNodePath])
        , ("node-marker", RawCmd "docker" ["exec", node, "cat", inNodePath Posix.</> "web" Posix.</> "marker"])
        , ("pods", RawCmd "docker" ["exec", node, "kubectl", "get", "pods", "-o", "wide"])
        , ("pod-marker", RawCmd "docker" ["exec", node, "kubectl", "exec", "deployment/hostbootstrap-demo-web", "--", "cat", inNodePath Posix.</> "web" Posix.</> "marker"])
        ]

{- | The project image carries both the served demo app and the base image's
Playwright installation, so the e2e runner never pulls an external Playwright
image and stays native to the platform the project image was built for.
-}
demoProjectImage :: String
demoProjectImage = "hostbootstrap-demo:local"

{- | The base image installs Playwright globally. Node needs this search path
when a project-local spec imports @\@playwright/test@ without a local
@node_modules@ tree.
-}
baseNodeModulesPath :: String
baseNodeModulesPath = "/opt/build/node/global/lib/node_modules"

{- | The managed demo VM name is composed from the project identity. All
providers use the same name, and destructive teardown is guarded by the project
name prefix, so hostbootstrap-demo never targets a user's unrelated VM or WSL2
distro.
-}
demoManagedVMName :: String
demoManagedVMName = demoProject ++ "-vm"

demoVM :: IncusVM
demoVM = IncusVM demoManagedVMName "images:ubuntu/24.04"

demoLimaVM :: LimaVM
demoLimaVM = LimaVM demoManagedVMName

demoWsl2VM :: Wsl2VM
demoWsl2VM = Wsl2VM demoManagedVMName

{- | The name-prefix delete-guard for the demo's VM namespace; @vm down@ will
only destroy a VM/profile whose name starts with this.
-}
demoGuardPrefix :: String
demoGuardPrefix = demoProject

data WebRoleFields = WebRoleFields
    { servedMessage :: T.Text
    , webParameters :: WebServiceConfig
    }
    deriving (Eq, Show, Generic, FromDhall, ToDhall)

{- | The accelerator role's own parameters.

The role is a program over two acquired resources, so everything it needs is a field of its
wire and nothing is read from the process environment or detected at serve time (a handler
receives only its role's 'RoleParams' bundle, § AA): the source root the worker is built
under, the lane's substrate and architecture, the readiness file the connection marker is
written to, the optional shutdown file, and the web ingress endpoint it dials.  The deploy
step that knows them states them through an 'AcceleratorLaunch'; the projection below only
carries them.
-}
data AcceleratorRoleFields = AcceleratorRoleFields
    { acceleratorParameters :: AcceleratorServiceConfig
    , acceleratorSourceRoot :: T.Text
    , acceleratorSubstrateName :: T.Text
    , acceleratorArch :: T.Text
    , acceleratorReadyFile :: T.Text
    , acceleratorShutdownFile :: Maybe T.Text
    , acceleratorIngressEndpoint :: T.Text
    }
    deriving (Eq, Show, Generic, FromDhall, ToDhall)

{- | What a deploy step knows about one accelerator launch and the role's configuration does
not: the lane's substrate, the readiness file, the optional shutdown file, and the ingress
endpoint it resolved.
-}
data AcceleratorLaunch = AcceleratorLaunch
    { launchSubstrate :: Substrate
    , launchReadyFile :: FilePath
    , launchShutdownFile :: Maybe FilePath
    , launchIngressEndpoint :: String
    }
    deriving (Eq, Show)

{- | The demo's payload family.  A listener application is served on the socket the engine
acquired for its resource, over the accelerator hub the web role's backend shares between its
two listeners; a call and a work request carry no payload because the accelerator role's
peer session and worker warm-up are whole operations of their resources.
-}
data DemoServicePayloads

instance ServicePayloads DemoServicePayloads where
    type ListenApp DemoServicePayloads = AcceleratorHub -> Socket -> IO ()
    type CallRequest DemoServicePayloads = ()
    type CallReply DemoServicePayloads = ()
    type WorkRequest DemoServicePayloads = ()
    type WorkReply DemoServicePayloads = ()

-- | The web role's two listener resources, by the names its plan draft declares.
webPublicListener, webIngressListener :: T.Text
webPublicListener = "public-listener"
webIngressListener = "accelerator-ingress-listener"

-- | The accelerator role's two resources, by the names its plan draft declares.
acceleratorWorkerResource, acceleratorIngressResource :: T.Text
acceleratorWorkerResource = "worker"
acceleratorIngressResource = "ingress"

{- | The demo's service-handler registry (§ AA), with no accelerator launch: selecting the
accelerator role through it is a refusal, because its fields need facts only a deploy step
has.  The registry is what the runtime and the specification digest use; both read only its
codecs and role plan drafts.
-}
demoServices :: ServiceRegistry ProjectConfig
demoServices = demoServicesFor Nothing

{- | The demo's service-handler registry (§ AA). The validated leaf context
selects the closed role, and its definition projects only the explicit
role-owned parameters into the handler. The registry is parametric in the
whole 'ProjectConfig' family, so finalization may instantiate the same
definitions for Production or any exact Harness scope.

The accelerator launch is closed over by the accelerator projection alone, so the wire of
the web role and every codec and digest are the same whichever launch is given.
-}
demoServicesFor :: Maybe AcceleratorLaunch -> ServiceRegistry ProjectConfig
demoServicesFor launch =
    either (error . show) id $
        serviceRegistry
            [ serviceProgramBuilderDefinition
                (either (error . show) id (serviceId "web"))
                selectWeb
                -- The web role listens, and `durable-readback` writes through it
                -- to the host durable root, so it declares both. It does *not*
                -- declare process spawn: the accelerator is reached over the
                -- network, not forked by the web role.
                (WithEffect NetworkListenName (WithEffect DurableStoreName NoEffects))
                webRolePlanDraft
                (webRoleBackends . roleParamsValue)
                runWeb
            , serviceProgramBuilderDefinition
                (either (error . show) id (serviceId "accelerator"))
                selectAccelerator
                -- The daemon dials the web ingress and runs its own worker
                -- process. It binds no listener and reaches no durable root.
                (WithEffect NetworkConnectName (WithEffect ProcessSpawnName NoEffects))
                acceleratorRolePlanDraft
                (acceleratorRoleBackends . roleParamsValue)
                runAccelerator
            ]
  where
    selectWeb :: ProjectConfig scope -> Either String (Maybe WebRoleFields)
    selectWeb cfg =
        case Context.contextKind (context cfg) of
            Context.ClusterService -> do
                _ <- configuredServiceVariant cfg
                Right
                    ( Just
                        WebRoleFields
                            { servedMessage = message cfg
                            , webParameters = webServiceConfig cfg
                            }
                    )
            _ -> Right Nothing
    selectAccelerator :: ProjectConfig scope -> Either String (Maybe AcceleratorRoleFields)
    selectAccelerator cfg =
        case Context.contextKind (context cfg) of
            Context.Daemon -> do
                _ <- configuredServiceVariant cfg
                case launch of
                    Nothing -> Left "the accelerator role is projected only through a launch that names its substrate, readiness file, and ingress"
                    Just facts -> Right (Just (acceleratorFields facts))
            _ -> Right Nothing
      where
        acceleratorFields facts =
            AcceleratorRoleFields
                { acceleratorParameters = acceleratorServiceConfig cfg
                , acceleratorSourceRoot = Context.sourceRoot (context cfg)
                , acceleratorSubstrateName = T.pack (renderSubstrateName (substrateName (launchSubstrate facts)))
                , acceleratorArch = T.pack (renderArch (substrateArch (launchSubstrate facts)))
                , acceleratorReadyFile = T.pack (launchReadyFile facts)
                , acceleratorShutdownFile = T.pack <$> launchShutdownFile facts
                , acceleratorIngressEndpoint = T.pack (launchIngressEndpoint facts)
                }
    -- The marker file the @/api/durable/marker@ route reads and writes is a path the role engine's
    -- durable root minted; a core-executed durable write first creates the root, so the web
    -- application owns no durable location and creates no directory of its own.  The routes the
    -- application serves are written there before it reports ready, so a run can compare them with
    -- its roster.  Both listener applications are served on the sockets the engine acquired for the
    -- two resources, and the public one names the deployment it answers for.
    runWeb params =
        let fields = roleParamsValue params
         in withServiceDurableRoot $ \root ->
                let durable segments = either (error . show) id (serviceDurablePath root segments)
                    public = serveDeployed (durablePathValue (durable ["marker"])) (servedMessage fields)
                    announce = writeDurable (durable ["routes.txt"]) servedRoutesFile >> writeDurable (durable ["ready"]) "ready\n"
                 in announce
                        >> withReadyServiceHandles
                            ( \ready ->
                                serve
                                    [ (demoRequiredHandle ready webPublicListener, public)
                                    , (demoRequiredHandle ready webIngressListener, serveAcceleratorIngress)
                                    ]
                            )
    -- The worker answers one warm-up unit of work before the session dials its ingress, so a
    -- worker that cannot run fails the role before the daemon advertises a connection.
    runAccelerator _params =
        withReadyServiceHandles $ \ready ->
            work (demoRequiredHandle ready acceleratorWorkerResource) ()
                >> call (demoRequiredHandle ready acceleratorIngressResource) ()

{- | The deployment this process answers for: the SHA-256 of the executable it runs, the same digest
@sha256sum@ reports for that file in the project image. A pod running another binary names another
deployment, and none of its journal lines closes a case.
-}
deploymentLabel :: IO T.Text
deploymentLabel = getExecutablePath >>= measureBinaryDigest >>= either (die . buildErrorMessage) pure

-- | The public listener over the engine-minted marker path, answering for this process's own binary.
serveDeployed :: FilePath -> T.Text -> AcceleratorHub -> Socket -> IO ()
serveDeployed markerPath served hub sock = do
    label <- deploymentLabel
    serveWebWithConfig label markerPath served hub sock

-- | The routes the public application serves, one per line, as the file the supervisor compares with its roster.
servedRoutesFile :: BS.ByteString
servedRoutesFile = TextEncoding.encodeUtf8 (T.unlines demoServedRoutes)

-- | The web role's declared plan draft: its two listeners.
webRolePlanDraft :: RolePlanDraft
webRolePlanDraft = demoRolePlanDraft [webPublicListener, webIngressListener]

-- | The accelerator role's declared plan draft: its worker and its ingress peer, and no listener.
acceleratorRolePlanDraft :: RolePlanDraft
acceleratorRolePlanDraft = demoRolePlanDraft [acceleratorWorkerResource, acceleratorIngressResource]

demoRolePlanDraft :: [T.Text] -> RolePlanDraft
demoRolePlanDraft names = either (error . show) id (rolePlanDraft [either (error . show) id (mkRoleResourceRequest name False) | name <- names])

demoResourceBackend ::
    RolePlanDraft ->
    (RoleResourceRequest -> IO RoleAcquireOutcome) ->
    (RoleResourceRequest -> IO RoleProbeOutcome) ->
    (RoleResourceRequest -> IO RoleReleaseOutcome) ->
    ServiceResourceBackend
demoResourceBackend draft acquire probe release =
    ServiceResourceBackend
        { serviceRolePlanDraft = draft
        , servicePrerequisite = pure PrereqSatisfied
        , serviceAcquireResource = acquire
        , serviceProbeResource = probe
        , serviceReleaseResource = release
        }

demoRequiredHandle :: ReadyServiceHandles service -> T.Text -> AcquiredResource service
demoRequiredHandle ready name =
    fromMaybe (error ("demo service: Ready omitted the declared resource " ++ T.unpack name)) (lookupAcquiredResource ready name)

{- | The web role's backends, built once from its decoded fields: the acquire step binds the
two declared listeners and keeps them in one value shared with 'backendServe', which serves
each application on the socket acquired under its resource name.
-}
webRoleBackends :: WebRoleFields -> IO (ServiceResourceBackend, ServiceBackend DemoServicePayloads)
webRoleBackends fields = do
    hub <- newAcceleratorHub
    held <- newMVar ([] :: [(T.Text, Socket)])
    let WebServiceConfig publicRole ingressRole = webParameters fields
        portOf name
            | name == webPublicListener = Just (publicPortValue publicRole)
            | name == webIngressListener = Just (acceleratorPortValue ingressRole)
            | otherwise = Nothing
        acquire request = case portOf (roleResourceName request) of
            Nothing -> pure (AcquireFailed ("the web role declares no listener named " <> roleResourceName request))
            Just port -> do
                opened <- modifyMVar held (bindIfAbsent request port)
                let cannotBind failure = AcquireFailed ("cannot bind " <> roleResourceName request <> ": " <> failure)
                pure (either cannotBind (const Acquired) opened)
        bindIfAbsent request port sockets =
            case lookup (roleResourceName request) sockets of
                Just _ -> pure (sockets, Right ())
                Nothing -> do
                    bound <- tryIOError (bindListenerSocket port)
                    pure $ case bound of
                        Left failure -> (sockets, Left (T.pack (show failure)))
                        Right sock -> ((roleResourceName request, sock) : sockets, Right ())
        probe request = do
            sockets <- readMVar held
            pure $ case lookup (roleResourceName request) sockets of
                Just _ -> ProbeReadyNow
                Nothing -> ProbeNotReady ("no socket is bound for " <> roleResourceName request)
        release request = do
            closed <- modifyMVar held (closeIfHeld request)
            let cannotClose failure = ReleaseFailed ("cannot close " <> roleResourceName request <> ": " <> failure)
            pure (either cannotClose (const Released) closed)
        closeIfHeld request sockets =
            case lookup (roleResourceName request) sockets of
                Nothing -> pure (sockets, Right ())
                Just sock -> do
                    outcome <- tryIOError (close sock)
                    pure (filter ((/= roleResourceName request) . fst) sockets, either (Left . T.pack . show) Right outcome)
        serveAll apps = do
            sockets <- readMVar held
            case traverse (\(name, app) -> maybe (Left name) (Right . app hub) (lookup name sockets)) apps of
                Left name -> pure (Left ("no socket was acquired for " <> name))
                Right listeners -> do
                    outcome <- try (runLinkedListeners listeners)
                    case outcome of
                        Left failure
                            | isJust (fromException failure :: Maybe SomeAsyncException) -> throwIO failure
                            | otherwise -> pure (Left (T.pack (displayException (failure :: SomeException))))
                        Right () -> pure (Right ())
    pure
        ( demoResourceBackend webRolePlanDraft acquire probe release
        , ServiceBackend
            { backendServe = serveAll
            , backendCallDigest = \_ _ -> Nothing
            , backendWorkDigest = \_ _ -> Nothing
            , backendCall = \_ _ -> pure (Left "the web role declares no network-connect operation")
            , backendWork = \_ _ -> pure (Left "the web role declares no process operation")
            }
        )

-- The accelerator worker and the ingress endpoint are acquired from the decoded role's own
-- fields.  The supervisor the worker resource builds is the one the ingress session answers
-- with, and the session stops it when it ends.
acceleratorRoleBackends :: AcceleratorRoleFields -> IO (ServiceResourceBackend, ServiceBackend DemoServicePayloads)
acceleratorRoleBackends fields = do
    worker <- newMVar (Nothing :: Maybe WorkerSupervisor)
    endpointRef <- newMVar Nothing
    let readyFile = T.unpack (acceleratorReadyFile fields)
        substrateOf = do
            name <- parseSubstrateName (T.unpack (acceleratorSubstrateName fields))
            arch <- parseDockerArch (T.unpack (acceleratorArch fields))
            Right (Substrate name arch)
        acquire request
            | roleResourceName request == acceleratorWorkerResource = acquireWorker
            | roleResourceName request == acceleratorIngressResource = acquireIngress
            | otherwise = pure (AcquireFailed ("the accelerator role declares no resource named " <> roleResourceName request))
        acquireWorker = case substrateOf of
            Left failure -> pure (AcquireFailed (T.pack failure))
            Right sub -> do
                built <- try (acquireAcceleratorWorker sub (T.unpack (acceleratorSourceRoot fields)))
                case built of
                    Left failure
                        | isJust (fromException failure :: Maybe SomeAsyncException) -> throwIO failure
                        | otherwise -> pure (AcquireFailed (T.pack (displayException (failure :: SomeException))))
                    Right (Left refusal) -> pure (AcquireFailed refusal)
                    Right (Right supervisor) -> modifyMVar_ worker (const (pure (Just supervisor))) >> pure Acquired
        acquireIngress = case parseWebSocketEndpoint (T.unpack (acceleratorIngressEndpoint fields)) of
            Left refusal -> pure (AcquireFailed refusal)
            Right endpoint -> modifyMVar_ endpointRef (const (pure (Just endpoint))) >> pure Acquired
        probe request
            | roleResourceName request == acceleratorWorkerResource = held worker "worker"
            | roleResourceName request == acceleratorIngressResource = held endpointRef "ingress endpoint"
            | otherwise = pure (ProbeNotReady ("no resource named " <> roleResourceName request))
        held ref label = do
            present <- readMVar ref
            pure (maybe (ProbeNotReady ("the " <> label <> " is not acquired")) (const ProbeReadyNow) present)
        release request
            | roleResourceName request == acceleratorWorkerResource = modifyMVar worker stopHeldWorker
            | otherwise = modifyMVar_ endpointRef (const (pure Nothing)) >> pure Released
        stopHeldWorker current = do
            stopped <- maybe (pure (Right ())) (tryIOError . stopWorkerSupervisor) current
            pure (Nothing, either (\failure -> ReleaseFailed (T.pack (show failure))) (const Released) stopped)
        workOnce _ () = do
            supervisor <- readMVar worker
            case supervisor of
                Nothing -> pure (Left "the accelerator worker was not acquired")
                Just current -> do
                    answered <- tryIOError (workerAdd current (mkAcceleratorAddRequest "warm-up" 1 2))
                    pure (warmUpOutcome answered)
        warmUpOutcome answered = case answered of
            Right (Right 3) -> Right ()
            Right (Right other) -> Left ("the worker answered the warm-up with " <> T.pack (show other) <> ", not 3")
            Right (Left failure) -> Left ("the worker refused the warm-up: " <> failure)
            Left failure -> Left ("the worker could not run the warm-up: " <> T.pack (show failure))
        dial _ () = do
            supervisor <- readMVar worker
            endpoint <- readMVar endpointRef
            case (supervisor, endpoint) of
                (Just current, Just peer) -> do
                    runAcceleratorIngress
                        (acceleratorParameters fields)
                        (Just readyFile)
                        (T.unpack <$> acceleratorShutdownFile fields)
                        peer
                        current
                    pure (Right ())
                _ -> pure (Left "the accelerator worker or ingress was not acquired")
    pure
        ( demoResourceBackend acceleratorRolePlanDraft acquire probe release
        , ServiceBackend
            { backendServe = \_ -> pure (Left "the accelerator role declares no network-listen operation")
            , backendCallDigest = \_ _ -> Nothing
            , backendWorkDigest = \_ _ -> Nothing
            , backendCall = dial
            , backendWork = workOnce
            }
        )

-- ---------------------------------------------------------------------------
-- Metal-host orchestration helpers.
-- ---------------------------------------------------------------------------

{- | Detect the current frame's substrate and resolve its host tool
configuration. The demo binary runs this in every frame (metal, VM, and
container), so it resolves whichever host it currently executes on — not
only the metal orchestrator.
-}
resolveHostConfig :: IO HostConfig
resolveHostConfig = do
    detected <- detect
    either die buildHostConfig detected

{- | The demo's VM handles for every substrate: the per-provider VM identities
and the delete-guard prefix. It is pure, because the WSL2 wall no longer takes a
@.wslconfig@ pathname from its caller — the wall backend derives the current
user's one target itself.
-}
demoVMHandles :: VMHandles
demoVMHandles =
    VMHandles
        { vmhIncus = demoVM
        , vmhLima = demoLimaVM
        , vmhWsl2 = demoWsl2VM
        , vmhGuardPrefix = demoGuardPrefix
        }

{- | The one pure lift into the current substrate (Lima on Apple Silicon, Incus
on Linux, WSL2 on Windows), selected once and interpreted generically by the
lifecycle helpers below ('substrateExists' / 'runLaunch' / 'substrateWait' /
'stageSource' / 'demoProviderReverse'). Replaces the former hand-branched
@DemoVMProvider@ with the single pure 'SubstrateProvider' value, so per-substrate
knowledge lives in one place ('selectProviderKind').
-}
demoProvider :: HostConfig -> IO SubstrateProvider
demoProvider = pure . demoProviderForHost

demoProviderForHost :: HostConfig -> SubstrateProvider
demoProviderForHost cfg =
    selectProviderKind (providerKindForSubstrate (hcSubstrate cfg)) demoVMHandles

{- | The guest leaves that prove a share is the live host share: the mount is a
writable directory, and the guest copies the host's nonce file to the return
file, so the host reads its own nonce back through the guest. Each leaf is one
argument vector with no interpreter. Pure, so each is asserted by value.
-}
shareReadinessLeaves :: FilePath -> FilePath -> FilePath -> [[String]]
shareReadinessLeaves guestPath guestProbe guestReturn =
    [ ["test", "-d", guestPath]
    , ["test", "-w", guestPath]
    , ["cp", guestProbe, guestReturn]
    ]

{- | The provider's guest route for every command the share probe runs, so an
unroutable provider is refused before the poll starts. The route refuses an empty
command, so support is asked of the real commands.
-}
shareProbeRoutes :: SubstrateProvider -> FilePath -> FilePath -> FilePath -> Either String [(HostTool, [String])]
shareProbeRoutes provider guestPath guestProbe guestReturn =
    traverse
        (demoGuestArgv provider)
        (shareReadinessLeaves guestPath guestProbe guestReturn ++ [shareFilesystemArgs guestPath])

{- | Incus additionally requires the target itself to be an exact @virtiofs@
mountpoint: the leaf reports the filesystem type, and 'shareFilesystemVerdict'
compares it in Haskell.
-}
shareFilesystemArgs :: FilePath -> [String]
shareFilesystemArgs guestPath = ["findmnt", "-n", "-o", "FSTYPE", "--mountpoint", guestPath]

-- | Whether a share's reported filesystem is acceptable for the provider.
shareFilesystemVerdict :: ProviderKind -> String -> Bool
shareFilesystemVerdict ProviderIncus reported = words reported == ["virtiofs"]
shareFilesystemVerdict _ _ = True

{- | Prove the durable share is the /same writable directory/ on the host and in
the guest, then mint the 'Ready DurableShareMounted' witness the alias step requires
(development_plan_standards § CC/§ DD). The probe is a single trivial guest command
and is retried within the network poll budget so a not-yet-visible drvfs/disk mount
is tolerated rather than raced. A host-created nonce must be readable in the guest,
and the guest must write the same nonce back where the host can read it. Merely
finding a writable directory at the expected guest path is insufficient: an
unmounted WSL @/mnt/c@ directory or an underlying pre-virtiofs directory is
writable but disposable with the VM. Incus additionally requires the target itself to be
an exact @virtiofs@ mountpoint: the guest source tree can already contain a writable
directory at the same absolute path, and admitting that underlying directory would
let Docker retain non-durable bytes across the later mount transition.
Consumes the 'Ready NetworkReady' witness, so it cannot run before the network is up.
-}
awaitDurableShareMounted ::
    ObservedReady NetworkReady -> HostConfig -> SubstrateProvider -> HostPathShare -> IO (ObservedReady DurableShareMounted)
awaitDurableShareMounted _net cfg provider share =
    do
        nonce <- T.drop (T.length "sha256:") . sha256Bytes <$> getRandomBytes 24
        let probeName = ".hostbootstrap-share-host-" ++ T.unpack nonce
            returnName = ".hostbootstrap-share-guest-" ++ T.unpack nonce
            hostProbe = hpsHostPath share </> probeName
            hostReturn = hpsHostPath share </> returnName
            guestProbe = hpsGuestPath share Posix.</> probeName
            guestReturn = hpsGuestPath share Posix.</> returnName
            cleanup = mapM_ removeIfExists [hostProbe, hostReturn]
        TIO.writeFile hostProbe nonce
        ( case shareProbeRoutes provider (hpsGuestPath share) guestProbe guestReturn of
                Left refusal ->
                    throwIO
                        ( LifecycleFailure
                            ("vm up: durable-share guest probe is unsupported: " ++ show refusal)
                        )
                Right _ -> do
                    let leaves = shareReadinessLeaves (hpsGuestPath share) guestProbe guestReturn
                        refuseProbe e =
                            throwIO
                                ( LifecycleFailure
                                    (concat ["vm up: durable share identity/read-write probe failed in ", providerVmId provider, ": ", renderPollError e])
                                )
                    outcome <-
                        awaitObservedReady
                            networkPoll
                            ("vm up: durable share mounted in " ++ providerVmId provider)
                            (guestLeavesProbe provider leaves (shareFilesystemProbe provider (hpsGuestPath share)))
                            cfg
                    ready <- either refuseProbe pure outcome
                    returned <- tryIOError (TIO.readFile hostReturn)
                    case returned of
                        Right observed
                            | observed == nonce -> pure ready
                            | otherwise -> throwIO (LifecycleFailure "vm up: durable-share guest-to-host probe returned different bytes")
                        Left err -> throwIO (LifecycleFailure ("vm up: durable-share guest write was not visible on the host: " ++ show err))
            )
            `finally` cleanup

{- | Run every leaf through the provider's guest route in order, then the closing
check; the first leaf that does not exit zero is not ready.
-}
guestLeavesProbe :: SubstrateProvider -> [[String]] -> PollProbe () -> PollProbe ()
guestLeavesProbe provider leaves closing cfg = go leaves
  where
    go [] = closing cfg
    go (leaf : rest) = case demoGuestArgv provider leaf of
        Left refusal -> pure (Failed (ProbeFailure "guest probe" ("guest route is unsupported: " ++ refusal)))
        Right (tool, args) -> do
            result <- exitZeroProbe tool args cfg
            case result of
                ProbeReady () -> go rest
                other -> pure other

-- | The provider's filesystem check for a share, compared in Haskell.
shareFilesystemProbe :: SubstrateProvider -> FilePath -> PollProbe ()
shareFilesystemProbe provider guestPath cfg
    | providerKind provider /= ProviderIncus = pure (ProbeReady ())
    | otherwise = case demoGuestArgv provider (shareFilesystemArgs guestPath) of
        Left refusal -> pure (Failed (ProbeFailure "guest probe" ("guest route is unsupported: " ++ refusal)))
        Right (tool, args) -> do
            result <- runTool cfg tool args
            pure $ case result of
                Right (ExitSuccess, out, _)
                    | shareFilesystemVerdict (providerKind provider) out -> ProbeReady ()
                _ -> NotReady "the durable share is not a virtiofs mount"

{- | The provider's guest route for one argument vector: the host tool and the
arguments that run the command's executable and arguments in the guest, each
value its own argument. No caller hands the route interpreter text.
-}
demoGuestArgv :: SubstrateProvider -> [String] -> Either String (HostTool, [String])
demoGuestArgv provider command =
    case liftLayers (providerLiftContext provider) of
        [layer] ->
            maybe
                (Left "the selected provider lift is not a VM guest route")
                Right
                (vmShellArgs layer command)
        _ -> Left "the selected provider lift is not exactly one VM layer"

-- | Capture a guest command's stdout.
captureInVMStdout :: HostConfig -> SubstrateProvider -> [String] -> IO (Either String String)
captureInVMStdout cfg provider argv =
    case demoGuestArgv provider argv of
        Left refusal -> pure (Left ("guest command is unsupported: " ++ show refusal))
        Right (tool, args) -> do
            r <- runTool cfg tool args
            pure $ case r of
                Right (ExitSuccess, out, _) -> Right out
                Right (ExitFailure n, _, err) -> Left ("exit " ++ show n ++ ": " ++ err)
                Left err -> Left err

{- | Run a list of pure host effects, dying on the first failure (the launch /
staging path). The two wall effects acquire and release the current user's one
global @.wslconfig@ through the identity-owning host-wall backend.
-}
runEffects :: HostConfig -> [HostEffect] -> IO ()
runEffects cfg effects =
    interpretHostEffects demoEffectEnvironment FailFast cfg effects >>= dieOnEffectFailure

{- | Run teardown effects best-effort under one intent message: a missing or
already-stopped VM is not a failure for idempotent teardown.
-}
runEffectsBestEffort :: HostConfig -> String -> [HostEffect] -> IO ()
runEffectsBestEffort cfg intent effects =
    interpretHostEffects demoEffectEnvironment (BestEffort intent) cfg effects >>= dieOnEffectFailure

{- | The two seams the library's one effect interpreter cannot supply for itself.

The wall is acquired under the /demo's/ ownership identity, which no library
knows, and the transcript of a run belongs to whoever is reporting it. Every
other decision — how a tool is resolved, how a command is launched, and how a
failure is judged — is the interpreter's, once (§ KK).
-}
demoEffectEnvironment :: EffectEnvironment
demoEffectEnvironment =
    EffectEnvironment
        { effectAcquireGlobalWall = acquireDemoWslWall
        , effectReleaseGlobalWall = releaseDemoWslWall
        , effectEcho = putStr
        }

{- | A failed host-effect list surfaces a structured 'LifecycleFailure' carrying
its captured output (§ CC) rather than a message-less @die@: the common
interpreter carries the structured cause to the harness report card.
-}
dieOnEffectFailure :: Either EffectFailure () -> IO ()
dieOnEffectFailure = either (throwIO . LifecycleFailure . renderEffectFailure) pure

{- | The demo's identity for the one per-user global WSL2 wall.

The owner is the project, not the VM: the @.wslconfig@ is a single global file
shared by every distro, so two concurrent declarations must conflict rather than
overwrite one another.  The specification identity binds this owner to the exact
managed body, so @project down@ can only release the wall it applied.
-}
demoWallRequest :: [String] -> IO CurrentUserWallRequest
demoWallRequest body =
    case mkCurrentUserWallRequest
        (BSC.pack demoProject)
        "hostbootstrap-demo:wsl2-global-wall"
        "hostbootstrap-demo:wsl2-global-wall:reservation"
        "hostbootstrap-demo:wsl2-global-wall:receipt"
        (map BSC.pack body) of
        Left err ->
            throwIO
                ( LifecycleFailure
                    ("the global WSL2 wall declaration was refused: " ++ show err)
                )
        Right request -> pure request

{- | Acquire the global @.wslconfig@ wall. The backend journals the exact
original bytes (or their absence) before its first mutation, so a later release
restores the operator's file from a durable origin record rather than from a
backup copy whose mere existence used to stand in for ownership.
-}
acquireDemoWslWall :: [String] -> IO ()
acquireDemoWslWall body = do
    request <- demoWallRequest body
    outcome <- applyCurrentUserGlobalWall request
    case outcome of
        Left err ->
            throwIO
                ( LifecycleFailure
                    ("vm up: the global WSL2 wall was not acquired: " ++ show err)
                )
        Right applied -> putStrLn (acquiredWallMessage applied)

acquiredWallMessage :: AppliedWslConfigFile -> String
acquiredWallMessage applied =
    "vm up: acquired the global WSL2 wall (fence "
        ++ show (persistedFenceValue (appliedWslConfigRecord applied))
        ++ ")"

{- | Release the global @.wslconfig@ wall and restore the exact origin. A wall
this owner never held is reported and skipped; every other refusal — including a
foreign replacement of the managed file — propagates, because silently leaving
the shared utility VM cordoned is precisely the failure @project down@ exists to
prevent.
-}
releaseDemoWslWall :: [String] -> IO ()
releaseDemoWslWall body = do
    request <- demoWallRequest body
    outcome <- restoreCurrentUserGlobalWall request
    case outcome of
        Right () ->
            putStrLn "project down: released the global WSL2 wall and restored the original .wslconfig"
        Left HostWallNoActiveRecord ->
            putStrLn "project down: no global WSL2 wall was held by this project"
        Left err ->
            throwIO
                ( LifecycleFailure
                    ("project down: the global WSL2 wall was not released: " ++ show err)
                )

-- | Probe whether the provider frame exists; direct host is structurally present.
substrateExists :: HostConfig -> SubstrateProvider -> IO Bool
substrateExists cfg sp = foldExistsProbe (pure True) existsProbe (providerExistsProbe sp)
  where
    existsProbe tool args membership = do
        r <- runTool cfg tool args
        case r of
            Right result -> either die pure (providerExistenceDecision (providerVmId sp) membership result)
            Left err -> die ("provider existence probe failed for " ++ providerVmId sp ++ ": " ++ err)

{- | The member-list decision of one finished existence probe.

A zero exit lists the members. A non-zero exit is a refusal, except for the one
diagnostic that is not a failure: @wsl.exe@ on a host with WSL enabled but no
distribution installed exits non-zero reporting there are none, and that is the
empty member list, so the managed distribution is absent rather than the run
dead before it can install it.
-}
providerExistenceDecision :: String -> Membership -> (ExitCode, String, String) -> Either String Bool
providerExistenceDecision vmId membership result = case result of
    (ExitSuccess, out, _) -> Right (vmId `elem` membersOf membership out)
    (ExitFailure _, _, _)
        | EnsureWsl2.wslReportsNoInstalledDistributions result -> Right False
    (ExitFailure n, _, err) -> Left (probeFailure n err)
  where
    probeFailure n err = "provider existence probe failed for " ++ vmId ++ " (exit " ++ show n ++ "): " ++ err

{- | Poll the provider's readiness probe until the VM answers, bounded by @n@
two-second attempts (the substrate-generic peer of the former per-provider
@waitVMAgent@ / @waitLimaVM@ / @waitWsl2VM@).
-}
substrateWait :: HostConfig -> SubstrateProvider -> IO (ObservedReady VMReady)
substrateWait cfg sp = do
    outcome <- awaitObservedReady vmBootPoll label probe cfg
    either (const (die (label ++ " did not become ready"))) pure outcome
  where
    label = "vm up: " ++ providerVmId sp
    probe = foldWaitProbe (\_ -> pure (ProbeReady ())) exitZeroProbe (providerWaitProbe sp)

{- | Keep only the WALL effects of a launch effect list (the WSL2 @.wslconfig@
acquire/release) — used to re-apply the cordon on the idempotent reconcile path
without re-running the one-time @wsl --shutdown@/@--install@ tool effects. The
wall's own apply is idempotent: a second acquisition of the same owner and body
resumes the existing journalled receipt instead of taking a new one.
-}
wallEffectsOnly :: [HostEffect] -> [HostEffect]
wallEffectsOnly = filter isWallEffect

isWallEffect :: HostEffect -> Bool
isWallEffect (ApplyGlobalWslWall _) = True
isWallEffect (ReleaseGlobalWslWall _) = True
isWallEffect (RunHostCommand _) = False
isWallEffect (RunDirectHost _) = False

{- | The steps that bring an existing provider frame to started, in order: the
wall effects first, then the cordon reconcile (@Left ()@, present only where the
provider declares one), then the start effects. Reachability and @project up@'s
existing-instance path read the one order, so a destroy descent after
@project down@ runs inside the project's cordon exactly as a re-run does.
-}
existingFrameSteps :: [HostEffect] -> RebootReadyPlan -> [Either () HostEffect]
existingFrameSteps wall reboot =
    map Right wall
        ++ [Left () | isJust (rebootCordonReconcile reboot)]
        ++ map Right (rebootStartEffects reboot)

-- | Plan the steps that reopen the existing frame, planning the wall only where a cordon exists.
demoProviderReachSteps :: SubstrateProvider -> Context.ResourceEnvelope -> Either String [Either () HostEffect]
demoProviderReachSteps provider envelope = do
    reboot <- first show (planProviderRebootReady provider)
    wall <- case rebootCordonReconcile reboot of
        Nothing -> Right []
        Just _ -> wallEffectsOnly . provisionEffects <$> first show (planProviderProvision provider envelope Nothing)
    pure (existingFrameSteps wall reboot)

-- | Run the steps of 'existingFrameSteps': wall effects are fatal, start effects are best-effort under the intent.
runExistingFrameSteps :: HostConfig -> SubstrateProvider -> String -> [Either () HostEffect] -> IO ()
runExistingFrameSteps cfg provider intent = mapM_ $ \step -> case step of
    Left () -> applyReconcileCordon cfg provider
    Right effect
        | isWallEffect effect -> runEffects cfg [effect]
        | otherwise -> runEffectsBestEffort cfg intent [effect]

{- | The stop outcome once the post-stop running probe has been read: a frame
that still runs is not released.
-}
demoProviderStopOutcome :: String -> Bool -> Step.TeardownOutcome
demoProviderStopOutcome name stillRunning
    | stillRunning = Step.TeardownFailed ("provider reverse: " ++ name ++ " still runs after its stop")
    | otherwise = Step.TeardownReleased

-- | Whether a Lima instance listing reports the instance @Running@.
limaListReportsRunning :: String -> Bool
limaListReportsRunning = any (isInfixOf "\"status\":\"Running\"" . filter (not . isSpace)) . lines

-- | Observe whether the provider frame runs now: WSL2's running-member probe, Lima's instance status.
providerFrameRunning :: HostConfig -> SubstrateProvider -> IO (Either String Bool)
providerFrameRunning cfg provider = do
    reboot <- either (die . show) pure (planProviderRebootReady provider)
    case rebootCordonReconcile reboot of
        Just (probe, _) ->
            foldExistsProbe
                (pure (Right False))
                (\tool args membership -> runningVerdict (\out -> providerVmId provider `elem` membersOf membership out) <$> runTool cfg tool args)
                probe
        Nothing -> runningVerdict limaListReportsRunning <$> runTool cfg Lima (statusVMArgs (vmhLima demoVMHandles))
  where
    runningVerdict reportsRunning r = case r of
        Right (ExitSuccess, out, _) -> Right (reportsRunning out)
        Right (ExitFailure n, _, err) -> Left ("provider running probe failed (exit " ++ show n ++ "): " ++ err)
        Left err -> Left ("provider running probe failed: " ++ err)

{- | Disclose that applying the WSL2 @.wslconfig@ ceiling runs @wsl --shutdown@ — a
global cross-distro side-effect (the historical @0x80072746@ session-drop surface):
it briefly stops every running WSL2 distro, which then restart on next use.
-}
discloseWslShutdown :: IO ()
discloseWslShutdown =
    putStrLn
        "vm up: NOTE — applying the WSL2 .wslconfig ceiling runs `wsl --shutdown`, a GLOBAL cross-distro side-effect that briefly stops ALL running WSL2 distros (they restart on next use); the utility VM then restarts with the budget ceiling in effect."

{- | Wait for a real **network** condition inside the VM, not just the guest agent
answering (§ C): let cloud-init finish if present (Incus), then require DNS to
resolve the apt mirror, so the first in-VM @apt@/@ghcup@/@curl@ step of the
pristine bootstrap cannot race a not-yet-configured network. Bounded by @n@
three-second attempts.
-}
waitVMNetwork :: ObservedReady VMReady -> HostConfig -> SubstrateProvider -> IO (ObservedReady NetworkReady)
waitVMNetwork _vmReady cfg sp =
    case (demoGuestArgv sp networkCloudInitArgs, demoGuestArgv sp networkDnsArgs) of
        (Left refusal, _) -> unsupported refusal
        (_, Left refusal) -> unsupported refusal
        (Right (cloudTool, cloudArgs), Right (tool, args)) -> do
            let probe c = do
                    -- Letting cloud-init finish is best effort: a guest without
                    -- it refuses the command at once, and DNS is the verdict.
                    _ <- runTool c cloudTool cloudArgs
                    exitZeroProbe tool args c
            outcome <- awaitObservedReady networkPoll ("vm up: " ++ providerVmId sp ++ " network") probe cfg
            ready <- either refuseNetwork pure outcome
            putStrLn ("vm up: " ++ providerVmId sp ++ " network is up")
            pure ready
  where
    unsupported refusal =
        throwIO
            ( LifecycleFailure
                ("vm up: guest network readiness is unsupported: " ++ show refusal)
            )
    refuseNetwork e =
        throwIO
            ( LifecycleFailure
                (concat ["vm up: ", providerVmId sp, " network did not come up (DNS still unresolved): ", renderPollError e])
            )

-- | Wait, bounded, for cloud-init to finish where the guest has it.
networkCloudInitArgs :: [String]
networkCloudInitArgs = ["timeout", "90", "sudo", "cloud-init", "status", "--wait"]

-- | The network verdict: the apt mirror resolves.
networkDnsArgs :: [String]
networkDnsArgs = ["getent", "hosts", "archive.ubuntu.com"]

{- | Poll @docker info@ inside the VM until the daemon answers (§ C), bounded by
@n@ two-second attempts, after @systemctl enable --now docker@ + the socket ACL —
so build #3 does not race a socket/ACL that is not yet live. The retry lives in
Haskell (not an inline shell loop) so the probe stays the one argument vector
'dockerInfoArgs', whose output the probe discards in Haskell.
-}
dockerInfoArgs :: [String]
dockerInfoArgs = ["docker", "info"]

waitDockerReady :: HostConfig -> SubstrateProvider -> IO ()
waitDockerReady cfg provider =
    case demoGuestArgv provider dockerInfoArgs of
        Left refusal -> die ("waitDockerReady: guest Docker readiness is unsupported: " ++ show refusal)
        Right (tool, args) -> do
            let label = "pristine-bootstrap: docker daemon in " ++ providerVmId provider
            outcome <- awaitObservedReady dockerPoll label (exitZeroProbe tool args) cfg
            either
                (const (die (label ++ " did not become ready")))
                (const (pure ()))
                outcome
            putStrLn ("pristine-bootstrap: docker daemon ready in " ++ providerVmId provider)

{- | The operands of build #3's @docker build@, after the verb: the base arguments
without their verb and trailing context, then @--no-cache@, the secret arguments,
and the guest build context last. Every path is rooted at that guest context, so
no @cd@ precedes the build and no shell text is involved. Pure, so it is asserted
by value.
-}
projectImageBuildArgv :: FilePath -> [String] -> [String] -> [String]
projectImageBuildArgv guestBuildContext baseArgs secretArgs =
    drop 1 (init baseArgs) <> ["--no-cache"] <> secretArgs <> [guestBuildContext]

-- | The published-base pull as one argument vector.
publishedBasePullArgv :: String -> [String]
publishedBasePullArgv tag = ["docker", "pull", tag]

{- | Run one Docker operation in the provider's guest. An authenticated run goes
through the binary's typed credential-forwarding operation, which reads the
payload from stdin and exposes it to its Docker child only; an anonymous run is
the argument vector through the provider's guest route.
-}
dockerInGuest ::
    HostConfig ->
    SubstrateProvider ->
    Maybe RegistryAuth ->
    SelfRef ->
    RegistryDockerOperation ->
    [String] ->
    IO (Either String (ExitCode, String, String))
dockerInGuest cfg provider auth self operation argv = case auth of
    Just _ -> registryDockerInVM cfg auth self (providerLiftContext provider) operation
    Nothing -> case demoGuestArgv provider argv of
        Left refusal -> pure (Left ("guest Docker route is unsupported: " ++ refusal))
        Right (tool, args) -> runToolWithStdin cfg tool args ""

{- | Build #3 — the project container FROM the base — gated on the plan-indexed @Ready@ for the
plan's own Docker resource, which only the polling transition over a 'DockerDaemonProbe' mints,
so the build cannot run before the in-VM daemon answered and cannot consume another plan's or
resource's readiness. An authenticated host Docker Hub login is forwarded on @stdin@; otherwise
the base pulls anonymously.
-}
buildProjectImage :: Ready scope planId dockerId DockerResource DockerDaemonReady -> HostConfig -> SubstrateProvider -> Maybe RegistryAuth -> [String] -> IO ()
buildProjectImage _dockerReady cfg provider auth arguments = do
    case auth of
        Just _ ->
            putStrLn "pristine-bootstrap: build #3 — the project container FROM the base (authenticating with the forwarded Docker Hub credential)"
        Nothing ->
            putStrLn "pristine-bootstrap: build #3 — the project container FROM the base (anonymous pull)"
    self <- currentSelfRef (InVMSelfPath "/usr/local/bin/hostbootstrap-demo")
    result <- dockerInGuest cfg provider auth self (RegistryDockerBuild arguments) ("docker" : "build" : arguments)
    case result of
        Right (ExitSuccess, out, _) -> unless (null out) (putStr out)
        Right (ExitFailure code, out, diagnostic) -> do
            putStrLn ("pristine-bootstrap: build #3 FAILED (exit " ++ show code ++ "). Captured build output follows.")
            unless (null out) (putStr out)
            unless (null diagnostic) (putStr diagnostic)
            hFlush stdout
            die ("pristine-bootstrap: build #3 (project container) failed (exit " ++ show code ++ ")")
        Left refusal -> die ("pristine-bootstrap: build #3 could not run: " ++ refusal)

{- | The five paths the exported project image must carry, with the exact size the
two public keys must have. Each is observed by one @stat@, and the verdict is read
in Haskell.
-}
exportedProjectImagePaths :: [(FilePath, Maybe Integer)]
exportedProjectImagePaths =
    [ ("/usr/local/bin/hostbootstrap-demo", Nothing)
    , ("/usr/local/bin/hostbootstrap-demo.dhall", Nothing)
    , ("/usr/local/bin/hostbootstrap-demo.handoff.pub", Just 32)
    , ("/usr/local/bin/hostbootstrap-demo.activation.pub", Just 32)
    , ("/workspace/demo/web/public/app.js", Nothing)
    ]

{- | The @docker run@ argument vector that reports the size and name of every
exported path, with the image's entrypoint replaced by @stat@ itself rather than a
shell. Pure, so it is asserted by value.
-}
exportedProjectImageStatArgv :: String -> [String]
exportedProjectImageStatArgv image =
    ["run", "--rm", "--entrypoint", "stat", image, "--format=%s\t%n"] ++ map fst exportedProjectImagePaths

{- | The verdict over the @stat@ output: every path present and non-empty, and the
two public keys exactly 32 bytes. Each refusal names the failing path.
-}
exportedProjectImageVerdict :: String -> Either String ()
exportedProjectImageVerdict output = mapM_ check exportedProjectImagePaths
  where
    observed = [(drop 1 name, size) | line <- lines output, let (size, name) = break (== '\t') line]
    check (path, expected) = case [size | (name, size) <- observed, name == path] of
        [] -> Left ("the exported image lacks " ++ path)
        size : _ -> case reads size :: [(Integer, String)] of
            [(0, "")] -> Left ("the exported image carries an empty " ++ path)
            [(bytes, "")] -> case expected of
                Just required
                    | bytes /= required ->
                        Left (concat ["the exported image's ", path, " is ", show bytes, " bytes, expected ", show required])
                _ -> Right ()
            _ -> Left ("the exported image reports an unreadable size for " ++ path ++ ": " ++ show size)

-- | The @docker run@ argument vector of the image's own @--help@, whose output Haskell discards.
exportedProjectImageHelpArgv :: String -> [String]
exportedProjectImageHelpArgv image = ["run", "--rm", image, "--help"]

verifyVmProjectImage :: HostConfig -> SubstrateProvider -> IO ()
verifyVmProjectImage cfg provider = do
    stat <- captureInVMStdout cfg provider ("docker" : exportedProjectImageStatArgv demoProjectImage)
    either die pure (stat >>= first ("pristine-bootstrap: exported project image probe failed: " ++) . exportedProjectImageVerdict)
    runGuestSteps cfg provider [("docker" : exportedProjectImageHelpArgv demoProjectImage, "")]
    putStrLn "pristine-bootstrap: verified the exported project runtime, config, public keys, and web bundle"

-- | Where the archive probe writes the image export inside the guest, removed afterwards.
projectImageArchiveProbePath :: FilePath
projectImageArchiveProbePath = "/var/tmp/hostbootstrap-demo-image-probe.tar"

-- | The guest argument vectors of the archive probe: export the whole image, then remove the export.
projectImageArchiveProbeArgv :: String -> ([String], [String])
projectImageArchiveProbeArgv image =
    (["docker", "save", "--output", projectImageArchiveProbePath, image], ["rm", "-f", projectImageArchiveProbePath])

{- | Docker can report a successful WSL2 pull and build while a local overlay2
layer's recorded tar-split checksum no longer matches its file bytes. Running
the image proves the runtime but does not read every file in the base; a Kind
import or registry push will later export the whole image and fail. Export it to a
guest file here, before Kind exists, and remove the file, to make that failure
recoverable inside the pristine guest rather than inside a protected child handoff.
-}
probeVmProjectImageArchive :: HostConfig -> SubstrateProvider -> IO (Either String ())
probeVmProjectImageArchive cfg provider = do
    let (saveArgv, removeArgv) = projectImageArchiveProbeArgv demoProjectImage
    saved <- guestRun saveArgv
    removed <- guestRun removeArgv
    pure $ case saved of
        Right (ExitSuccess, _, _) -> case removed of
            Right (ExitSuccess, _, _) -> Right ()
            Right (ExitFailure n, out, err) -> Left (concat ["removing the image export failed (exit ", show n, "): ", out, err])
            Left failure -> Left ("removing the image export could not run: " ++ failure)
        Right (ExitFailure n, out, err) -> Left (concat ["docker save failed (exit ", show n, "): ", out, err])
        Left failure -> Left ("docker save could not run: " ++ failure)
  where
    guestRun argv = case demoGuestArgv provider argv of
        Left refusal -> pure (Left ("guest image-export route is unsupported: " ++ show refusal))
        Right (tool, args) -> runToolWithStdin cfg tool args ""

{- | Only a project-owned, pre-Kind WSL2 guest with no Docker containers may
discard its image cache. Do not remove volumes or touch an occupied daemon.
The next pull is pinned and checked again by 'resolvePublishedBaseInVM'.
-}
discardCorruptWslProjectImages :: HostConfig -> SubstrateProvider -> String -> IO ()
discardCorruptWslProjectImages cfg provider baseTag = do
    containers <- captureInVMStdout cfg provider ["docker", "ps", "-aq"] >>= either die pure
    unless (null (trimGuestOutput containers)) $
        throwIO (LifecycleFailure "the guest Docker daemon holds containers; refusing to discard its image cache")
    runInDemoVMEach cfg provider (discardCorruptImageCommands baseTag)

-- | The guest Docker commands that discard the project's image cache, each one argument vector.
discardCorruptImageCommands :: String -> [[String]]
discardCorruptImageCommands baseTag =
    [ ["docker", "image", "rm", "--force", demoProjectImage]
    , ["docker", "image", "rm", "--force", baseTag]
    , ["docker", "builder", "prune", "--all", "--force"]
    , ["docker", "image", "prune", "--all", "--force"]
    ]

verifyDirectProjectImage :: HostConfig -> IO ()
verifyDirectProjectImage cfg = do
    stat <- runTool cfg Docker (exportedProjectImageStatArgv demoProjectImage)
    case stat of
        Right (ExitSuccess, out, _) ->
            either (die . ("pristine-bootstrap: exported project image probe failed: " ++)) pure (exportedProjectImageVerdict out)
        Right (ExitFailure n, out, err) -> die ("pristine-bootstrap: exported project image probe failed (exit " ++ show n ++ "): " ++ out ++ err)
        Left failure -> die ("pristine-bootstrap: exported project image probe could not run: " ++ failure)
    runOrDieStdinQuiet cfg Docker (exportedProjectImageHelpArgv demoProjectImage) ""

vmRepoRoot :: FilePath
vmRepoRoot = "/root/hostbootstrap"

vmDemoRoot :: FilePath
vmDemoRoot = vmRepoRoot ++ "/demo"

{- | Where the project source lives inside the project container (the Dockerfile's
@COPY demo /workspace/demo@ + @WORKDIR@). The container-frame chain steps run
from here (for @./chart@); the minted container @<project>.dhall@ names it as
the @sourceRoot@.
-}
containerSourceRoot :: FilePath
containerSourceRoot = "/workspace/demo"

runInDemoVM :: HostConfig -> SubstrateProvider -> [String] -> IO ()
runInDemoVM cfg provider argv = runInDemoVMStdin cfg provider argv ""

{- | Like 'runInDemoVM', but pipe @stdin@ to the in-guest command — the channel a
forwarded Docker Hub credential or a config payload travels on (never @argv@).
-}
runInDemoVMStdin :: HostConfig -> SubstrateProvider -> [String] -> String -> IO ()
runInDemoVMStdin cfg provider argv input =
    case demoGuestArgv provider argv of
        Right (tool, args) -> runOrDieStdin cfg tool args input
        Left refusal -> die ("runInDemoVM: guest route is unsupported: " ++ show refusal)

{- | Run each guest command in order behind one proof the VM is ready; the first
non-zero exit stops the sequence.
-}
runInDemoVMEach :: HostConfig -> SubstrateProvider -> [[String]] -> IO ()
runInDemoVMEach cfg provider = mapM_ (runInDemoVM cfg provider)

{- | Run a resolved host tool, streaming its stdout and dying with the captured
stderr on a non-zero exit.
-}
runOrDie :: HostConfig -> HostTool -> [String] -> IO ()
runOrDie cfg tool args = runOrDieStdin cfg tool args ""

-- | Like 'runOrDie', but feed @stdin@ to the process.
runOrDieStdin :: HostConfig -> HostTool -> [String] -> String -> IO ()
runOrDieStdin = runOrDieStdinEchoing True

{- | Like 'runOrDieStdin', with the success output discarded in Haskell rather than
by a shell redirection.
-}
runOrDieStdinQuiet :: HostConfig -> HostTool -> [String] -> String -> IO ()
runOrDieStdinQuiet = runOrDieStdinEchoing False

runOrDieStdinEchoing :: Bool -> HostConfig -> HostTool -> [String] -> String -> IO ()
runOrDieStdinEchoing echo cfg tool args input = do
    result <- runToolWithStdin cfg tool args input
    case result of
        Right (ExitSuccess, out, _) -> when echo (unless (null out) (putStr out))
        -- A failed host-tool step surfaces a structured 'LifecycleFailure' carrying its
        -- captured output (§ CC) rather than a message-less @die@: the common
        -- interpreter carries the structured cause to the harness report card.
        Right (ExitFailure n, out, err) ->
            throwIO (LifecycleFailure (concat [toolCommandName tool, " ", unwords args, " failed (exit ", show n, ")\n", out, err]))
        Left err -> throwIO (LifecycleFailure err)

{- | Ensure the VM provider for this substrate (the chain's
@ensure-the-VM-provider@ metal step): a Lima VM on Apple Silicon, native Incus on
Linux. The IO behind the dissolved @vm ensure@ verb.
-}
runVmEnsure :: ProjectConfig configScope -> IO ()
runVmEnsure stepCfg = demoAction stepCfg Context.HostOrchestratorCommand [Context.HostTools] $ do
    cfg <- resolveHostConfig
    case () of
        _
            | isAppleSilicon (hcSubstrate cfg) -> do
                runEnsure EnsureLima.reconciler
                putStrLn "vm ensure: Apple Silicon uses a Lima VM (no Incus nested VM)"
            | substrateName (hcSubstrate cfg) == LinuxGpu ->
                putStrLn "provider ensure: Linux GPU uses the already-local direct host (no VM prerequisite)"
            | isLinux (hcSubstrate cfg) -> runEnsure Incus.reconciler
            | isWindows (hcSubstrate cfg) -> do
                runEnsure EnsureWsl2.reconciler
                putStrLn "vm ensure: Windows uses a WSL2 Ubuntu-24.04 distro"
            | otherwise -> die "vm ensure: unsupported substrate"

{- | The IO behind the dissolved @vm up@ verb: read the active context envelope, derive the VM sizing from
the one canonical parser, and launch the VM cordoned to it (cordon #1). The launch
is the substrate's pure provision effect list — a single sized argv on Apple
Silicon (Lima) and Linux (Incus); on Windows it begins by writing the global
@.wslconfig@ ceiling and @wsl --shutdown@ (the honest WSL2 wall, since WSL2 has no
per-distro @wsl --memory@/@--cpu@), then registers the distro with its VHDX cap.
-}
demoVmProviderDescription :: ProjectConfig configScope -> LiftContext -> FilePath -> Either String Step.ProviderProbeDescription
demoVmProviderDescription cfg providerContext root = do
    provider <- providerFromLift providerContext
    let configured = resources cfg
        cpuNatural = cpu configured
        durableRoot = profileDataPath (authoredProfile cfg) root
        IncusVM name image = demoVM
        memoryText = quantityText (memory configured)
        storageText = quantityText (storage configured)
    when (cpuNatural > fromIntegral (maxBound :: Word64)) (Left "CPU quantity exceeds Word64")
    share <- first show (planProviderShare provider durableRoot)
    let count = fromIntegral cpuNatural
        vm = T.pack (providerVmId provider)
    case providerKind provider of
        ProviderIncus -> Right (Step.IncusProviderProbe (T.pack name) (T.pack image) (T.pack demoGuardPrefix) (durableRoot </> ".provider-state") count memoryText storageText)
        ProviderLima -> Right (Step.LimaProviderProbe vm count memoryText storageText (hpsHostPath share) (hpsGuestPath share))
        ProviderWsl2 -> Right (Step.Wsl2ProviderProbe vm count memoryText storageText (hpsHostPath share) (hpsGuestPath share))
        _ -> Left "unsupported VM provider"

admitDemoVmProviderDescription :: ProjectConfig configScope -> LiftContext -> FilePath -> Maybe Step.ProviderProbeDescription -> Either String Step.ProviderProbeDescription
admitDemoVmProviderDescription cfg route root declared = do
    expected <- demoVmProviderDescription cfg route root
    if declared == Just expected
        then Right expected
        else Left "actual provider inputs differ from the admitted description"

-- The one share the backend uses: the profile's durable root under the canonical
-- project root, projected to the guest by the selected provider.
demoPlannedShare :: ProjectConfig configScope -> LiftContext -> FilePath -> Either String HostPathShare
demoPlannedShare cfg providerContext root = do
    provider <- providerFromLift providerContext
    first show (planProviderShare provider (profileDataPath (authoredProfile cfg) root))

{- | The copy-source node's share declaration. The root plan carries exactly the
host and guest paths of 'demoPlannedShare', and 'admitDemoShareDescription'
recomputes that share at execution and refuses any other declaration.
-}
demoShareProbeDescription :: ProjectConfig configScope -> LiftContext -> FilePath -> Either String Step.ShareProbeDescription
demoShareProbeDescription cfg providerContext root = do
    share <- demoPlannedShare cfg providerContext root
    Right (Step.ShareProbeDescription (hpsHostPath share) (hpsGuestPath share))

{- | The copy-source node's guest-alias declaration: the stable Docker-visible
alias path linked to the planned share's guest path, exactly the values the
alias backend reconciles. 'admitDemoAliasDescription' refuses any other.
-}
demoAliasProbeDescription :: ProjectConfig configScope -> LiftContext -> FilePath -> Either String Step.AliasProbeDescription
demoAliasProbeDescription cfg providerContext root = do
    share <- demoPlannedShare cfg providerContext root
    Right (Step.AliasProbeDescription (scopeGuestAliasTarget (demoAuthoredScopeProjection cfg)) (hpsGuestPath share))

admitDemoAliasDescription :: ProjectConfig configScope -> LiftContext -> FilePath -> Maybe Step.AliasProbeDescription -> Either String ()
admitDemoAliasDescription cfg route root declared = do
    expected <- demoAliasProbeDescription cfg route root
    if declared == Just expected
        then Right ()
        else Left "actual alias inputs differ from the admitted description"

admitDemoShareDescription :: ProjectConfig configScope -> LiftContext -> FilePath -> Maybe Step.ShareProbeDescription -> Either String HostPathShare
admitDemoShareDescription cfg route root declared = do
    share <- demoPlannedShare cfg route root
    if declared == Just (Step.ShareProbeDescription (hpsHostPath share) (hpsGuestPath share))
        then Right share
        else Left "actual share inputs differ from the admitted description"

runVmUp :: Maybe FilePath -> Maybe Step.ProviderProbeDescription -> ProjectConfig configScope -> StepExecution scope planId -> IO ()
runVmUp root declared stepCfg execution =
    demoConfigContext stepCfg Context.HostOrchestratorCommand [Context.HostTools] (\projectCfg _ctx -> bringUp projectCfg)
  where
    bringUp projectCfg = do
        cfg <- resolveHostConfig
        sp <- demoProvider cfg
        projectRoot <- maybe (die "VM provider plan: canonical root is absent") pure root
        expected <- either (die . ("VM provider plan: " ++)) pure (admitDemoVmProviderDescription projectCfg (providerLiftContext sp) projectRoot declared)
        scope <- stepScopeProjection projectCfg execution
        hostDurableRoot <- requireHostDurableRoot scope projectRoot >>= either die pure
        let lifecycleResources = resources projectCfg
            envelope = envelopeOfResources lifecycleResources
        durableShare <- either (die . show) pure (planProviderShare sp hostDurableRoot)
        preflightDemoLifecycleHost cfg lifecycleResources
        -- Idempotent reconcile-to-running (§ Y): if the VM already exists, ensure it
        -- is started rather than re-creating it (a create on an existing instance
        -- fails), so a re-run of `project up` reconciles a partially-built stack.
        case providerKind sp of
            ProviderIncus -> runExactVmProvider expected projectCfg cfg execution sp
            ProviderLima -> do
                refusePreexistingLimaVm cfg sp scope
                runExactVmProvider expected projectCfg cfg execution sp
            ProviderWsl2 -> do
                exists <- substrateExists cfg sp
                launch <- either (die . show) pure (planProviderProvision sp envelope (Just durableShare))
                unless exists discloseWslShutdown
                if exists
                    then reopenWsl2Frame cfg sp launch
                    else do
                        runEffects cfg (wallEffectsOnly (provisionEffects launch))
                        runOrDie cfg Wsl wslShutdownArgs
                runExactVmProvider expected projectCfg cfg execution sp
            ProviderDirectHost -> die "VM provider plan: Direct has no VM to provision"
        putStrLn ("vm up: " ++ providerVmId sp ++ " is up")
    refusePreexistingLimaVm cfg sp scope = do
        exists <- substrateExists cfg sp
        case clusterProfileRunKey (scopeClusterProfile scope) of
            Just _ ->
                when exists $
                    throwIO
                        ( SafetyRefusal
                            ( "managed VM appeared after provider ensure; refusing to reconcile pre-existing state: "
                                ++ providerVmId sp
                            )
                        )
            Nothing -> pure ()
    reopenWsl2Frame cfg sp launch = do
        reboot <- either (die . show) pure (planProviderRebootReady sp)
        runExistingFrameSteps
            cfg
            sp
            ("vm up: reopening " ++ providerVmId sp)
            (existingFrameSteps (wallEffectsOnly (provisionEffects launch)) reboot{rebootStartEffects = []})

runCopySource :: Maybe FilePath -> Maybe Step.ShareProbeDescription -> Maybe Step.AliasProbeDescription -> ProjectConfig configScope -> StepExecution scope planId -> IO ()
runCopySource root declared declaredAlias stepCfg execution =
    demoConfigContext stepCfg Context.HostOrchestratorCommand [Context.HostTools] (\projectCfg _ctx -> copySource projectCfg)
  where
    copySource projectCfg = do
        cfg <- resolveHostConfig
        sp <- demoProvider cfg
        projectRoot <- maybe (die "copy-source plan: canonical root is absent") pure root
        scope <- stepScopeProjection projectCfg execution
        _ <- requireHostDurableRoot scope projectRoot >>= either die pure
        durableShare <-
            either
                (die . ("copy-source plan: " ++))
                pure
                (admitDemoShareDescription projectCfg (providerLiftContext sp) projectRoot declared)
        either
            (die . ("copy-source plan: " ++))
            pure
            (admitDemoAliasDescription projectCfg (providerLiftContext sp) projectRoot declaredAlias)
        runExactVmShare projectCfg cfg execution durableShare
        -- Incus attaches the exact virtiofs share through a stop/start transaction.
        -- Re-establish the ephemeral placement witness only after that transaction
        -- (and after the equivalent settled share path on other VM providers), so
        -- the immediate-child context gate cannot observe a pre-reboot /run file.
        mintVmProviderWitness cfg sp
        putStrLn "copy-source: provider witness minted"

mintVmProviderWitness :: HostConfig -> SubstrateProvider -> IO ()
mintVmProviderWitness cfg provider = runGuestSteps cfg provider (vmProviderWitnessSteps (providerVmId provider))

{- | One guest command and the stdin it is fed. Every step is an argument vector
run through the provider's guest route, so no interpreter reads it.
-}
type GuestStep = ([String], String)

-- | Run guest steps in order, discarding each success output in Haskell.
runGuestSteps :: HostConfig -> SubstrateProvider -> [GuestStep] -> IO ()
runGuestSteps cfg provider = mapM_ $ \(argv, input) ->
    case demoGuestArgv provider argv of
        Right (tool, args) -> runOrDieStdinQuiet cfg tool args input
        Left refusal -> die ("guest step: the guest route is unsupported: " ++ show refusal)

{- | The steps that mint the VM-provider placement witness the in-VM @project up@
gate checks: the directory, then the provider's name written through @tee@ on
stdin (whose echo is discarded), with no redirection.
-}
vmProviderWitnessSteps :: String -> [GuestStep]
vmProviderWitnessSteps vmId =
    [ (["sudo", "mkdir", "-p", "/run/hostbootstrap"], "")
    , (["sudo", "tee", "/run/hostbootstrap/vm-provider"], vmId)
    ]

{- | The steps that deliver the narrowed VM config: the build directory, the
placement witness, then the config bytes written verbatim through @tee@ on stdin.
-}
vmConfigDeliverySteps :: String -> FilePath -> String -> [GuestStep]
vmConfigDeliverySteps vmId remotePath payload =
    (["mkdir", "-p", Posix.takeDirectory remotePath], "")
        : vmProviderWitnessSteps vmId
        ++ [(["tee", remotePath], payload)]

{- | The one generation a provider, its durable share and its guest alias report for
every incarnation.

The core admits a recreated provider, share or guest alias over its released record
only at the generation that record holds, and it mints the provider's owner claim and
the share's binding from that generation. The prepared gate's fence is not that
generation: it rotates whenever a later lifecycle command fences the permits an
earlier command left open, which @project down@ does, so a fence-valued generation
made the @project up@ after a @project down@ observe the retained VM at a generation
its owner claim does not carry, and the VM was refused as under another claim.
-}
providerFamilyGeneration :: Word64
providerFamilyGeneration = 1

runExactVmShare ::
    ProjectConfig configScope ->
    HostConfig ->
    StepExecution scope planId ->
    HostPathShare ->
    IO ()
runExactVmShare projectCfg cfg execution durableShare = do
    gate <- stepExecutionPreparedGate execution >>= maybe (failLifecycle "copy-source reconcile: the exact producer gate is absent") pure
    scope <- stepScopeProjection projectCfg execution
    self <- currentSelfRef (InVMSelfPath "/usr/local/bin/hostbootstrap-demo")
    sp <- demoProvider cfg
    let configured = resources projectCfg
        IncusVM name image = demoVM
        cpuNatural = cpu configured
        stateRoot = hpsHostPath durableShare </> ".provider-state"
        scopeCommitment = demoScopeCommitment scope
        route = "runtime://provider/demo-vm-readiness"
        now = preparedGateJournalVersion gate
        nonce = "copy-source-" <> T.pack (show now)
        memoryText = T.unpack (quantityText (memory configured))
        storageText = T.unpack (quantityText (storage configured))
        awaitShareMounted = do
            vmReady <- substrateWait cfg sp
            netReady <- waitVMNetwork vmReady cfg sp
            void (awaitDurableShareMounted netReady cfg sp durableShare)
    when (cpuNatural > fromIntegral (maxBound :: Word64)) (failLifecycle "copy-source reconcile: CPU quantity exceeds Word64")
    lifetime <- either (failLifecycle . ("copy-source reconcile: " ++)) pure (dependencyLifetime now)
    backendSpec <- case providerKind sp of
        ProviderIncus ->
            either (die . show) pure $
                mkIncusBackendSpec
                    name
                    image
                    demoGuardPrefix
                    cfg
                    stateRoot
                    (fromIntegral cpuNatural)
                    memoryText
                    storageText
        ProviderLima ->
            either (die . show) pure $
                mkLimaBackendSpec cfg sp (envelopeOfResources configured) durableShare
        ProviderWsl2 ->
            either (die . show) pure $
                mkWsl2BackendSpec cfg sp (envelopeOfResources configured) durableShare
        _ -> die "copy-source reconcile: the exact VM share backend is unavailable on this provider"
    shareSpec <- either (die . show) pure (mkProviderShareSpec (hpsHostPath durableShare) (hpsGuestPath durableShare))
    aliasSpec <- either (die . show) pure (mkGuestAliasSpec (scopeGuestAliasTarget scope) (hpsGuestPath durableShare))
    discovered <- discoverStrongProviderBackend cfg backendSpec $ \backend ->
        either (pure . Left) runUnlessRefused $
            withNodeResourceOfKind execution DurableShareResourceKind (stepExecutionOperationKey execution) $ \plannedShare ->
                let provisionShare shareHandle = do
                        opened <-
                            withFreshRunningProviderHandle
                                execution
                                scopeCommitment
                                (providerBackendBinding backend)
                                "core:deploy-vm"
                                route
                                now
                                nonce
                                ( \plannedProvider managedProvider reprobe ->
                                    withPreparedProviderShare execution plannedShare shareHandle managedProvider reprobe shareSpec gate $ \preparedShare -> do
                                        shareCall <- runProviderShareCall backend preparedShare
                                        let settleShare = case settleProviderShare Nothing preparedShare shareCall of
                                                Left failure -> pure (Left failure)
                                                Right settlement ->
                                                    withProviderShareSettlement
                                                        settlement
                                                        ( \managedShare _ -> do
                                                            awaitShareMounted
                                                            either (pure . Left) (reconcileAlias managedShare) (withProviderShareDependency backend preparedShare managedShare id)
                                                        )
                                                        (\_ _ _ _ -> failLifecycle "copy-source reconcile: the share remains foreign")
                                            reconcileAlias managedShare shareDependency =
                                                case withProviderBoundExec backend managedProvider (reconcileOnBoundProvider managedShare shareDependency) of
                                                    Left failure -> pure (Left failure)
                                                    Right discoverAction -> do
                                                        aliasResult <- discoverAction
                                                        case aliasResult of
                                                            Left providerFailure -> failLifecycle (show providerFailure)
                                                            Right _settledAlias -> carryAndRegisterShare managedShare
                                            reconcileOnBoundProvider managedShare shareDependency bound =
                                                discoverProvider managedProvider sp bound $ \capability ->
                                                    case discoverStrongAliasBackend cfg self capability of
                                                        Left failure -> pure (Left failure)
                                                        Right aliasBackend ->
                                                            reconcileNodeGuestAlias execution aliasBackend plannedProvider managedProvider plannedShare managedShare aliasSpec aliasGeneration shareDependency
                                            aliasGeneration = (providerFamilyGeneration, resourceHandleObservationVersion (preparedProviderShareHandle preparedShare))
                                            carryAndRegisterShare managedShare = do
                                                carried <- carryProviderShareSettlement execution managedShare "demo-provider-share-v1"
                                                case carried of
                                                    Left failure -> pure (Left failure)
                                                    Right () ->
                                                        void
                                                            <$> registerProviderShareDependencyPackage backend execution scopeCommitment gate preparedShare managedShare "runtime://provider-share/demo-vm-share-readiness" lifetime
                                        settleShare
                                )
                        runUnlessRefused opened >>= runUnlessRefused
                 in withNodeObservedResource execution plannedShare providerFamilyGeneration now provisionShare
    either (failLifecycle . show) (either (failLifecycle . show) pure) discovered
  where
    failLifecycle = throwIO . LifecycleFailure
    -- A refused stage ends the share reconcile with its refusal; an admitted one is the action to run next.
    runUnlessRefused refusedOrAction = case refusedOrAction of
        Left failure -> pure (Left failure)
        Right action -> action

demoProvisionPreflight ::
    (HostConfig -> Either String ProviderBackendSpec) ->
    Step.EffectPreflight
demoProvisionPreflight backendFor host (operation NonEmpty.:| projected) = do
    unless (null projected) (Left "the provider node has unexpected projected operations")
    spec <- first T.pack (backendFor host)
    first (T.pack . show) $
        withResolvedProviderBinding host spec $ \binding ->
            [(operation, "ReservationOutcomeUnknown", providerProvisionCallDigest binding)]

demoVmProvisionPreflight ::
    Maybe FilePath ->
    Maybe Step.ProviderProbeDescription ->
    ProjectConfig configScope ->
    Step.EffectPreflight
demoVmProvisionPreflight root declared cfg = demoProvisionPreflight $ \host -> do
    let provider = demoProviderForHost host
    projectRoot <- maybe (Left "VM provider plan: canonical root is absent") Right root
    description <- admitDemoVmProviderDescription cfg (providerLiftContext provider) projectRoot declared
    fst <$> demoVmBackendSpec description host provider

demoVmBackendSpec ::
    Step.ProviderProbeDescription ->
    HostConfig ->
    SubstrateProvider ->
    Either String (ProviderBackendSpec, T.Text)
demoVmBackendSpec description cfg provider = case description of
    Step.IncusProviderProbe name image guardPrefix stateRoot cpuCount memoryText storageText ->
        withAdapterVersion
            "demo-incus-provider-v1"
            (mkIncusBackendSpec (T.unpack name) (T.unpack image) (T.unpack guardPrefix) cfg stateRoot cpuCount (T.unpack memoryText) (T.unpack storageText))
    Step.LimaProviderProbe _ cpuCount memoryText storageText host guest ->
        let envelope = Context.ResourceEnvelope (fromIntegral cpuCount) memoryText storageText
         in withAdapterVersion
                "demo-lima-provider-v1"
                (mkLimaBackendSpec cfg provider envelope (HostPathShare host guest Nothing))
    Step.Wsl2ProviderProbe _ cpuCount memoryText storageText host guest ->
        let envelope = Context.ResourceEnvelope (fromIntegral cpuCount) memoryText storageText
         in withAdapterVersion
                "demo-wsl2-provider-v1"
                (mkWsl2BackendSpec cfg provider envelope (HostPathShare host guest Nothing))
    _ -> Left "VM provider reconcile: the exact VM backend is unavailable on this provider"
  where
    withAdapterVersion version admitted = (,version) <$> first show admitted

runExactVmProvider ::
    Step.ProviderProbeDescription ->
    ProjectConfig configScope ->
    HostConfig ->
    StepExecution scope planId ->
    SubstrateProvider ->
    IO ()
runExactVmProvider description projectCfg cfg execution provider = do
    gate <- stepExecutionPreparedGate execution >>= maybe (die "VM provider reconcile: the exact producer gate is absent") pure
    scope <- stepScopeProjection projectCfg execution
    let scopeCommitment = demoScopeCommitment scope
    (backendSpec, adapterVersion) <- either die pure (demoVmBackendSpec description cfg provider)
    putStrLn ("vm up: reconciling " ++ providerVmId provider ++ " through the exact provider settlement")
    discovered <- discoverStrongProviderBackend cfg backendSpec $ \backend ->
        let binding = providerBackendBinding backend
            admitted =
                withNodeResourceOfKind execution ProviderResourceKind (stepExecutionOperationKey execution) $ \planned ->
                    withNodeObservedResource execution planned providerFamilyGeneration (preparedGateJournalVersion gate) $ \observed ->
                        withPreparedProviderProvision execution binding planned observed gate $ \preparedProvision ->
                            let provision = runProviderProvisionCall backend preparedProvision
                                settle provisionCall = either (pure . Left) reached (settleProviderProvision Nothing preparedProvision provisionCall)
                                reached settlement = withProviderProvisionSettlement settlement ready (\_ _ _ _ -> die "VM provider reconcile: the VM remains foreign")
                                ready managed _ =
                                    withPreparedProviderReadinessSuccessor
                                        execution
                                        planned
                                        managed
                                        adapterVersion
                                        (runDemoProviderReadiness backend execution scopeCommitment adapterVersion "runtime://provider/demo-vm-readiness")
                             in provision >>= settle
         in either (pure . Left) id (join (join admitted))
    either (die . show) (either (die . show) pure) discovered

runDemoProviderReadiness ::
    StrongProviderBackend backendId ->
    StepExecution scope planId ->
    T.Text ->
    T.Text ->
    T.Text ->
    PreparedGate ->
    PreparedProviderReady scope planId backendId providerId Provisioned operationKey callDigest attempt journalVersion ->
    IO (Either ReconcileError ())
runDemoProviderReadiness backend execution scopeCommitment adapterVersion route gate prepared = do
    let now = preparedGateJournalVersion gate
    lifetime <- either (die . ("provider reconcile: " ++)) pure (dependencyLifetime now)
    readyCall <- runProviderReadyCall backend prepared
    case settleProviderReady prepared readyCall of
        Left failure -> pure (Left failure)
        Right advance -> do
            carried <- carryRunningProviderSettlement execution advance adapterVersion
            case carried of
                Left failure -> pure (Left failure)
                Right () ->
                    fmap void $
                        registerRunningProviderDependencyPackage backend execution scopeCommitment gate prepared advance route lifetime

{- | Shared metal-host floor/headroom gate for both VM-backed and direct Linux
GPU chains. The direct lane has no VM wall, but it still must not consume a
project budget that leaves no room for the host OS and image/cluster builds.

It runs before anything is acquired, so it raises a 'SafetyRefusal': a Harness
run then closes without running a reverse over resources it never had.
-}
preflightDemoLifecycleHost :: HostConfig -> Resources -> IO ()
preflightDemoLifecycleHost cfg lifecycleResources = do
    either refuse pure (requireDemoLifecycleResources lifecycleResources)
    resolvedCapacity <- resolveHostCapacity cfg
    preflightResources <-
        if isWindows (hcSubstrate cfg)
            then either refuse pure (withWsl2SwapStorage lifecycleResources)
            else pure lifecycleResources
    either refuse pure (resolvedCapacity >>= preflightHostBudget (envelopeOfResources preflightResources))
  where
    refuse = throwIO . SafetyRefusal

{- | Apply a substrate's reconcile-time cordon whose global file only takes effect
on a VM restart. No-op for Lima/Incus (their reconcile plan has no cordon: it
is baked into the VM at create and they never idle-stop). For WSL2: probe the
distro's running state; a RUNNING distro already booted with the cordon live, so
leave the live stack untouched (skip the global side-effect); a STOPPED distro is
safe to restart, so run the disclosed @wsl --shutdown@ — the subsequent
'substrateWait' then cold-boots the utility VM, which re-reads the merged
@[general] instanceIdleTimeout=21600000@ (the key that keeps the distro instance alive) +
@[wsl2] vmIdleTimeout=21600000@. This is what makes an idempotent @project up@ reconcile of a
crashed-run distro survive the idle-stop instead of losing the kind cluster.
-}
applyReconcileCordon :: HostConfig -> SubstrateProvider -> IO ()
applyReconcileCordon cfg sp = do
    reboot <- either (die . show) pure (planProviderRebootReady sp)
    case rebootCordonReconcile reboot of
        Nothing -> pure ()
        Just (probe, whenStopped) ->
            foldExistsProbe
                (throwIO (LifecycleFailure "vm up: direct host unexpectedly requested VM cordon reconciliation"))
                (cordonWhenStopped whenStopped)
                probe
  where
    cordonWhenStopped whenStopped tool args membership = do
        r <- runTool cfg tool args
        running <- case r of
            Right (ExitSuccess, out, _) -> pure (providerVmId sp `elem` membersOf membership out)
            Right (ExitFailure n, _, err) -> die ("vm up: reconcile-state probe failed (exit " ++ show n ++ "): " ++ err)
            Left err -> die ("vm up: reconcile-state probe failed: " ++ err)
        if running
            then putStrLn ("vm up: " ++ providerVmId sp ++ " is already running; its cordon is live — skipping the global `wsl --shutdown`")
            else do
                discloseWslShutdown
                putStrLn ("vm up: " ++ providerVmId sp ++ " is stopped; applying the .wslconfig cordon via `wsl --shutdown` so the utility VM re-reads it on the next boot")
                runEffects cfg whenStopped

requireDemoLifecycleResources :: Resources -> Either String ()
requireDemoLifecycleResources actualResources = do
    actual <- first renderQuantityError (budgetFromResources (envelopeOfResources actualResources))
    required <-
        first
            renderQuantityError
            (budgetFromResources (envelopeOfResources demoFullLifecycleResources))
    let shortages =
            concat
                [ shortage "cpu" show budgetCpu actual required
                , shortage "memory" showGiB budgetMemoryBytes actual required
                , shortage "storage" showGiB budgetStorageBytes actual required
                ]
    case shortages of
        [] -> Right ()
        _ ->
            Left $
                concat
                    [ "demo vm up: resource budget too small for full demo lifecycle: "
                    , intercalate ", " shortages
                    , "; regenerate the host config with `hostbootstrap run --project-root demo -- project init --cpu "
                    , show reqCpu
                    , " --memory "
                    , T.unpack (quantityText reqMem)
                    , " --storage "
                    , T.unpack (quantityText reqSto)
                    , " --ha-replicas 1 --force`"
                    ]
  where
    reqCpu = cpu demoFullLifecycleResources
    reqMem = memory demoFullLifecycleResources
    reqSto = storage demoFullLifecycleResources
    shortage label render field actual required
        | field actual < field required =
            [concat [label, " has ", render (field actual), ", needs at least ", render (field required)]]
        | otherwise = []
    showGiB bytes = show (gibibytes bytes) ++ "GiB"

{- | Run a mutating in-guest bootstrap step behind a proof the VM is ready (§ CC):
the 'Ready VMReady' witness is a required argument, so a step cannot be issued
before 'substrateWait' observed the guest answering. The step is a list of argument
vectors — retry and branching live in Haskell, not a shell — and a non-zero exit
surfaces legibly through 'runInDemoVM' → 'runOrDieStdin' (§ 10.8).
-}
guestStep :: ObservedReady VMReady -> HostConfig -> SubstrateProvider -> String -> [[String]] -> IO ()
guestStep _vmReady cfg provider label commands = do
    putStrLn ("pristine-bootstrap: " ++ label)
    runInDemoVMEach cfg provider commands

{- | Load the independently provisioned public half beside the root binary and
render it for the two installation crossings.  It is public material, but it
still travels independently of both Dhall and the signed handoff envelope.
-}
installedProjectVerificationKeyHex :: IO String
installedProjectVerificationKeyHex = do
    executable <- getExecutablePath
    loaded <- installedVerificationKey (executable ++ ".handoff.pub")
    key <- either (die . show) pure loaded
    pure (concatMap byteHex (BS.unpack (verificationKeyBytes key)))
  where
    byteHex byte = case showHex byte "" of
        [digit] -> ['0', digit]
        digits -> digits

{- | Run an action, converting a synchronous exception into a 'Left' and
rethrowing every asynchronous one, so a cancellation is never mistaken for a
probe failure.
-}
dependencyLifetime :: Word64 -> Either String Word64
dependencyLifetime now
    | now <= maxBound - 1024 = Right (now + 1024)
    | otherwise = Left "dependency lifetime overflows"

trySynchronous :: IO result -> IO (Either SomeException result)
trySynchronous action = do
    attempted <- try action
    case attempted of
        Left raised
            | Just asynchronous <- fromException raised -> throwIO (asynchronous :: SomeAsyncException)
        other -> pure other

installedActivationVerificationKeyHex :: IO String
installedActivationVerificationKeyHex = do
    executable <- getExecutablePath
    loaded <- try (BS.readFile (executable ++ ".activation.pub"))
    bytes <- case loaded of
        Left exception -> die (displayException (exception :: IOException))
        Right value -> pure value
    key <- either (die . activationErrorMessage) pure (activationVerificationKeyFromBytes bytes)
    pure (concatMap byteHex (BS.unpack (activationVerificationKeyBytes key)))
  where
    byteHex byte = case showHex byte "" of
        [digit] -> ['0', digit]
        digits -> digits

{- | Add the independently provisioned public key to build #3 without placing
it in the source tree or config.  Docker requires the context to remain the
final argv item, so the build argument is inserted immediately before it.
-}
dockerBuildArgsWithVerificationKey :: ProjectConfig scope -> String -> String -> String -> [String]
dockerBuildArgsWithVerificationKey cfg baseImage handoffKeyHex activationKeyHex =
    init baseArgs
        ++ [ "--build-arg"
           , "HANDOFF_VERIFICATION_KEY_HEX=" ++ handoffKeyHex
           , "--build-arg"
           , "ACTIVATION_VERIFICATION_KEY_HEX=" ++ activationKeyHex
           , last baseArgs
           ]
  where
    baseArgs = dockerBuildArgs cfg baseImage

{- | The image-build entrypoint always opens the jointly finalized Production
codec, even when a Harness-scoped lifecycle requested the build.  Bind the
grant to that exact runtime specification rather than to the enclosing
Harness plan's distinct codec label.
-}
demoImageBuildSpecDigest :: T.Text
demoImageBuildSpecDigest =
    withProductionProjectCodec @ProjectConfig @() $ \baseCodec ->
        withFinalizedServiceRegistry baseCodec demoServices $ \codec _registry ->
            projectCodecSpecDigest codec

{- | The config the image build mounts and the image bakes, from the requesting frame's.

A build input only: the in-image @check-code@ reads it with the runtime
Production codec, so a Harness-scoped parent's run profile does not travel into
it. Every runtime frame supplies its own config.
-}
demoImageBuildConfig :: ProjectConfig scope -> ProjectConfig scope
demoImageBuildConfig parentCfg =
    parentCfg
        { context = Context.imageBuildContainerContext (T.pack demoProject) "hostbootstrap-demo" "/workspace/demo"
        , dockerfile = "docker/Dockerfile"
        , runProfile = ProductionRun
        }

{- | The binding the build grant names, built from the measured digests. Both build
routes use it, so the specification digest the grant carries is the one runtime
specification 'demoImageBuildSpecDigest' names, never a per-route spelling.
-}
demoImageBuildBinding :: T.Text -> T.Text -> T.Text -> T.Text -> T.Text -> BuildBinding
demoImageBuildBinding configDigest buildId sourceDigest coordinatorDigest builderDigest =
    BuildBinding
        { buildProjectName = buildProjectNameFromText (T.pack demoProject)
        , buildSpecDigest = buildSpecDigestFromText demoImageBuildSpecDigest
        , buildConfigDigest = buildConfigDigestFromText configDigest
        , buildIdentifier = buildIdentifierFromText buildId
        , buildSourceDigest = buildSourceDigestFromText sourceDigest
        , buildCoordinatorDigest = coordinatorDigestFromText coordinatorDigest
        , buildBuilderDigest = builderDigestFromText builderDigest
        , buildFrameName = buildFrameNameFromText "image-build-container"
        }

{- | The one @docker build@ argument vector of the Direct derived-image build: the
base arguments with the builder named context, then one BuildKit secret per
@(secret id, source path)@, ahead of the build context.
-}
directImageBuildArgs :: ProjectConfig scope -> String -> String -> String -> FilePath -> [(String, FilePath)] -> [String]
directImageBuildArgs repoRootCfg pinnedBase handoffKeyHex activationKeyHex builderContext secrets =
    init baseArgs
        <> ["--no-cache", "--build-context", "hostbootstrap-builder=" <> builderContext]
        <> concatMap secretArguments secrets
        <> [last baseArgs]
  where
    baseArgs = dockerBuildArgsWithVerificationKey repoRootCfg pinnedBase handoffKeyHex activationKeyHex
    secretArguments (secretId, path) = ["--secret", "id=" <> secretId <> ",src=" <> path]

{- | Build the Direct derived image from a clean, exact copy of the Docker
context while delivering build authority only through BuildKit secrets.

The copied context removes the same generated/cache families as the root
@.dockerignore@, so the coordinator and the in-image verifier measure identical
@demo/@ bytes before any Cabal output exists.
-}
runAuthenticatedDirectImageBuild ::
    ProjectConfig scope ->
    HostConfig ->
    FilePath ->
    ProjectConfig scope ->
    String ->
    String ->
    String ->
    IO ()
runAuthenticatedDirectImageBuild parentCfg cfg repoRoot repoRootCfg pinnedBase handoffKeyHex activationKeyHex =
    withSystemTempDirectory "hostbootstrap-demo-build" stageAndBuild
  where
    stageAndBuild temporary = do
        let staged = temporary </> "context"
            secrets = temporary </> "secrets"
            builderContext = temporary </> "builder-context"
        createDirectory staged
        createDirectory secrets
        createDirectory builderContext
        stageBuildContext repoRoot staged
        executable <- getExecutablePath
        signing <- installedBuildSigningKey (executable <> ".build.key") >>= either (die . buildErrorMessage) pure
        coordinatorDigest <- measureBinaryDigest executable >>= either (die . buildErrorMessage) pure
        sourceDigest <- measureSourceDigest (staged </> "demo") >>= either (die . buildErrorMessage) pure
        nonce <- getRandomBytes 24
        let imageConfig = renderProjectConfig (demoImageBuildConfig parentCfg)
            configDigest = childConfigDigest (TextEncoding.encodeUtf8 (imageConfig <> "\n"))
            buildId = sha256Bytes nonce
            binding = demoImageBuildBinding configDigest buildId sourceDigest coordinatorDigest coordinatorDigest
            channelPath = secrets </> "channel"
            verificationPath = secrets </> "verification"
            coordinatorPath = secrets </> "coordinator"
            configPath = secrets </> "config"
        channel <-
            withBuildCoordinator signing (coordinatorDigestFromText coordinatorDigest) $ \coordinator -> do
                grant <- signBuildGrant coordinator binding >>= either (die . buildErrorMessage) pure
                pure (BuildChannel binding grant)
        BS.writeFile channelPath (renderBuildChannel channel)
        BS.writeFile verificationPath (buildVerificationKeyBytes (buildSigningVerificationKey signing))
        BSC.writeFile coordinatorPath (TextEncoding.encodeUtf8 coordinatorDigest)
        copyFile executable (builderContext </> "hostbootstrap-demo")
        BSC.writeFile configPath (TextEncoding.encodeUtf8 imageConfig)
        let args =
                directImageBuildArgs
                    repoRootCfg
                    pinnedBase
                    handoffKeyHex
                    activationKeyHex
                    builderContext
                    [ ("hostbootstrap-build-channel", channelPath)
                    , ("hostbootstrap-build-verification", verificationPath)
                    , ("hostbootstrap-build-coordinator", coordinatorPath)
                    , ("hostbootstrap-build-config", configPath)
                    ]
        withCurrentDirectory staged (runOrDie cfg Docker args)
        verifyDirectProjectImage cfg

withAuthenticatedVmBuildSecrets ::
    ProjectConfig scope ->
    HostConfig ->
    SubstrateProvider ->
    FilePath ->
    (FilePath -> [String] -> IO result) ->
    IO result
withAuthenticatedVmBuildSecrets parentCfg cfg provider repoRoot use =
    withSystemTempDirectory "hostbootstrap-demo-vm-build" stageAndUse
  where
    stageAndUse temporary = do
        let staged = temporary </> "context"
            secrets = temporary </> "secrets"
            contextArchive = temporary </> "context.tgz"
        createDirectory staged
        createDirectory secrets
        stageBuildContext repoRoot staged
        archiveResult <- withCurrentDirectory staged (runTool cfg Tar ["czf", contextArchive, "."])
        case archiveResult of
            Right (ExitSuccess, _, _) -> pure ()
            Right (ExitFailure n, _, err) -> die ("authenticated VM build: could not archive the exact build context (exit " <> show n <> "): " <> err)
            Left err -> die ("authenticated VM build: could not archive the exact build context: " <> err)
        executable <- getExecutablePath
        signing <- installedBuildSigningKey (executable <> ".build.key") >>= either (die . buildErrorMessage) pure
        coordinatorDigest <- measureBinaryDigest executable >>= either (die . buildErrorMessage) pure
        sourceDigest <- measureSourceDigest (staged </> "demo") >>= either (die . buildErrorMessage) pure
        remoteDigestRaw <- captureInVMStdout cfg provider ["sha256sum", "/usr/local/bin/hostbootstrap-demo"] >>= either die pure
        remoteDigestHex <- maybe (die "the VM builder digest probe returned no digest") pure (sha256sumDigest remoteDigestRaw)
        let remoteDigest = T.pack remoteDigestHex
        nonce <- getRandomBytes 24
        let imageConfig = renderProjectConfig (demoImageBuildConfig parentCfg)
            binding =
                demoImageBuildBinding
                    (childConfigDigest (TextEncoding.encodeUtf8 (imageConfig <> "\n")))
                    (sha256Bytes nonce)
                    sourceDigest
                    coordinatorDigest
                    remoteDigest
            localFiles =
                [ ("hostbootstrap-build-channel", secrets </> "channel", "/tmp/hostbootstrap-build-channel")
                , ("hostbootstrap-build-verification", secrets </> "verification", "/tmp/hostbootstrap-build-verification")
                , ("hostbootstrap-build-coordinator", secrets </> "coordinator", "/tmp/hostbootstrap-build-coordinator")
                , ("hostbootstrap-build-config", secrets </> "config", "/tmp/hostbootstrap-build-config")
                ]
        channel <-
            withBuildCoordinator signing (coordinatorDigestFromText coordinatorDigest) $ \coordinator -> do
                grant <- signBuildGrant coordinator binding >>= either (die . buildErrorMessage) pure
                pure (BuildChannel binding grant)
        BS.writeFile (secrets </> "channel") (renderBuildChannel channel)
        BS.writeFile (secrets </> "verification") (buildVerificationKeyBytes (buildSigningVerificationKey signing))
        BSC.writeFile (secrets </> "coordinator") (TextEncoding.encodeUtf8 coordinatorDigest)
        BSC.writeFile (secrets </> "config") (TextEncoding.encodeUtf8 imageConfig)
        withVmBuildGuest (vmBuildGuestFor cfg provider) localFiles contextArchive use

-- | The digest field of the first @sha256sum@ output line, read in Haskell.
sha256sumDigest :: String -> Maybe String
sha256sumDigest output = listToMaybe (lines output) >>= listToMaybe . words

{- | The guest-side operations of the VM build lane: how a local file is staged
toward the guest, how the staging is performed, and how a shell command runs in
the guest (as an argument vector). 'withVmBuildGuest' takes this record so every guest mutation and its
cleanup is observable without a VM.
-}
data VmBuildGuest = VmBuildGuest
    { vmBuildStage :: FilePath -> FilePath -> StagedFile
    , vmBuildPush :: StagedFile -> IO ()
    , vmBuildRun :: [String] -> IO ()
    }

vmBuildGuestFor :: HostConfig -> SubstrateProvider -> VmBuildGuest
vmBuildGuestFor cfg provider =
    VmBuildGuest
        { vmBuildStage = stageFileEffects (providerFileTransfer provider)
        , vmBuildPush = runEffects cfg . sfHostEffects
        , vmBuildRun = runInDemoVM cfg provider
        }

{- | Push the build's authority secret files, the context archive, the extracted
context, and the builder context into the guest, then run @use@.

The cleanup bracket opens before the first push, and each guest path is
recorded before its push begins, so a failed or partial push is still removed.
Every recorded path is removed on every exit path, and each removal runs on its
own: one failed @rm@ never skips the others. The failures are collected and
raised once all removals ran, or, when @use@ or a staging step already failed,
reported on stderr beside that original exception, which is the one re-raised.
-}
withVmBuildGuest ::
    VmBuildGuest ->
    [(String, FilePath, FilePath)] ->
    FilePath ->
    (FilePath -> [String] -> IO result) ->
    IO result
withVmBuildGuest guest secretFiles contextArchive use = do
    pending <- newIORef []
    let record command = modifyIORef' pending (command :)
    mask $ \restore -> do
        outcome <- try (restore (stagedBuild record))
        cleanUpGuest pending outcome
  where
    cleanUpGuest pending outcome = do
        commands <- reverse <$> readIORef pending
        failures <- concat <$> traverse removal commands
        case outcome of
            Right result
                | null failures -> pure result
                | otherwise -> die ("authenticated VM build: guest cleanup failed: " <> intercalate "; " failures)
            Left raised -> do
                unless (null failures) (hPutStrLn stderr ("authenticated VM build: guest cleanup also failed: " <> intercalate "; " failures))
                throwIO (raised :: SomeException)
    removal command = either (\raised -> [unwords command <> ": " <> displayException (raised :: SomeException)]) (const []) <$> try (vmBuildRun guest command)
    stagedBuild record = do
        stagedFiles <- traverse (stageSecret record) secretFiles
        let builderContext = "/tmp/hostbootstrap-builder-context"
            guestBuildContext = "/tmp/hostbootstrap-build-context"
            stagedContext = vmBuildStage guest contextArchive "/tmp/hostbootstrap-build-context.tgz"
            secretArgs =
                ["--build-context", "hostbootstrap-builder=" <> builderContext]
                    <> concatMap (\(secretId, guestPath) -> ["--secret", "id=" <> secretId <> ",src=" <> guestPath]) stagedFiles
        when (sfPushedTemp stagedContext) (record ["rm", "-f", sfGuestPath stagedContext])
        vmBuildPush guest stagedContext
        record ["rm", "-rf", guestBuildContext]
        mapM_ (vmBuildRun guest) (vmBuildContextCommands guestBuildContext (sfGuestPath stagedContext) (sfPushedTemp stagedContext))
        record ["rm", "-rf", builderContext]
        mapM_ (vmBuildRun guest) (vmBuilderContextCommands builderContext)
        use guestBuildContext secretArgs
    stageSecret record (secretId, localPath, guestTarget) = do
        let stagedFile = vmBuildStage guest localPath guestTarget
        when (sfPushedTemp stagedFile) (record ["rm", "-f", sfGuestPath stagedFile])
        vmBuildPush guest stagedFile
        pure (secretId, sfGuestPath stagedFile)

{- | The guest commands that extract the staged build-context archive into a fresh
directory, then remove the archive when it was pushed. One argument vector each.
-}
vmBuildContextCommands :: FilePath -> FilePath -> Bool -> [[String]]
vmBuildContextCommands buildContext archive pushed =
    [["rm", "-rf", buildContext], ["mkdir", "-p", buildContext], ["tar", "-xzf", archive, "-C", buildContext]]
        ++ [["rm", "-f", archive] | pushed]

-- | The guest commands that place the installed binary in the builder context.
vmBuilderContextCommands :: FilePath -> [[String]]
vmBuilderContextCommands builderContext =
    [ ["mkdir", "-p", builderContext]
    , ["install", "-m", "0755", "/usr/local/bin/hostbootstrap-demo", builderContext <> "/hostbootstrap-demo"]
    ]

resolvePublishedBaseInVM ::
    HostConfig ->
    SubstrateProvider ->
    Maybe RegistryAuth ->
    String ->
    IO String
resolvePublishedBaseInVM cfg provider mAuth tag = do
    self <- currentSelfRef (InVMSelfPath "/usr/local/bin/hostbootstrap-demo")
    let attempts = if providerKind provider == ProviderWsl2 then (3 :: Int) else 1
    pullWithRetry attempts (dockerInGuest cfg provider mAuth self (RegistryDockerPull tag) (publishedBasePullArgv tag))
    observed <-
        captureInVMStdout
            cfg
            provider
            ["docker", "image", "inspect", "--format", "{{range .RepoDigests}}{{println .}}{{end}}", tag]
            >>= either die pure
    either die pure (publishedReferenceFromInspect tag observed)
  where
    pullWithRetry remaining pull = do
        result <- pull
        case result of
            Right (ExitSuccess, out, _) -> unless (null out) (putStr out)
            Right (ExitFailure n, out, err) -> do
                putStrLn (concat ["published-base pull failed (exit ", show n, ", attempts remaining ", show (remaining - 1), "); captured output follows:"])
                unless (null out) (putStr out)
                unless (null err) (putStr err)
                hFlush stdout
                if remaining > 1
                    then pullWithRetry (remaining - 1) pull
                    else die ("published-base pull failed (exit " ++ show n ++ ")")
            Left e -> die ("published-base pull could not run: " ++ e)

{- | Stage one build context: the source trees (the core package, the quality
package it depends on, and the demo), the committed style contract beside them,
and the manifest of the audited sources beside the demo's, written after the
sources it records are copied. Both image build sites stage this one context.
-}
stageBuildContext :: FilePath -> FilePath -> IO ()
stageBuildContext repoRoot staged = do
    copyBuildTree (repoRoot </> "core" </> "hostbootstrap-core") (staged </> "core" </> "hostbootstrap-core")
    copyBuildTree (repoRoot </> "quality") (staged </> "quality")
    copyBuildTree (repoRoot </> "demo") (staged </> "demo")
    copyStyleContract repoRoot staged
    stageSourceManifest repoRoot staged

{- | Stage the repository's committed style contract beside the source
trees (the core package, the quality package it depends on, and the demo).

The build context is a staged copy, not the checkout, so a file the Dockerfile
copies has to be put there first. Without these two the in-image @check-code@
would run the formatter and the linter on whatever defaults their installed
versions hold, which is exactly the property the committed contract exists to
remove: the base image installs the current compatible tools, so a base rebuild
could otherwise change what passes with no repository change at all.
-}
copyStyleContract :: FilePath -> FilePath -> IO ()
copyStyleContract repoRoot staged =
    mapM_ stage ["fourmolu.yaml", ".hlint.yaml"]
  where
    stage name = do
        let from = repoRoot </> name
        present <- doesFileExist from
        unless present (die ("build-image: the committed style contract is missing: " ++ from))
        copyFile from (staged </> name)

{- | Stage the source manifest beside the demo's sources in the build context.

The context is a copy, and a copy carries no Git metadata, so the audit of the
checkout cannot run again inside the image. The manifest records the digest of
every authored input the audit accepted, and the image's own @check-code@
verifies the copied bytes against it: a build whose inputs differ from the
audited checkout is refused instead of built. It is written after the sources
are copied and before the authenticated source digest is measured, so that
digest covers it too.
-}
stageSourceManifest :: FilePath -> FilePath -> IO ()
stageSourceManifest repoRoot staged = do
    audited <- doesPathExist (repoRoot </> ".git")
    unless audited (die ("build-image: the source manifest needs Git metadata at " ++ repoRoot))
    cabalPath <- resolveCheckTool Cabal
    outcome <- captureQualityStep cabalPath (sourceInventoryStep repoRoot)
    run <- either (die . unstarted) pure outcome
    manifest <- either die pure (inventoryManifest run)
    BS.writeFile (staged </> "demo" </> manifestFileName) manifest
  where
    unstarted failure = "build-image: the source inventory could not run: " ++ renderRunFailure failure

{- | The manifest a finished source inventory printed, or why there is none: its
exit code and the start of what it reported on standard error.
-}
inventoryManifest :: CapturedRun -> Either String BS.ByteString
inventoryManifest run = case capturedExit run of
    ExitSuccess -> Right (TextEncoding.encodeUtf8 (T.pack (capturedStdout run)))
    ExitFailure code -> Left (failure code)
  where
    failure code = concat ["build-image: the source inventory failed (exit ", show code, "): ", reported]
    reported = take 1000 (dropWhile isSpace (capturedStderr run))

copyBuildTree :: FilePath -> FilePath -> IO ()
copyBuildTree sourcePath destination = do
    createDirectoryIfMissing True destination
    names <- listDirectory sourcePath
    mapM_ copyEntry names
  where
    copyEntry name
        | ignoredBuildEntry name = pure ()
        | otherwise = do
            let from = sourcePath </> name
                to = destination </> name
            directory <- doesDirectoryExist from
            file <- doesFileExist from
            if directory
                then copyBuildTree from to
                else when file (copyFile from to)

ignoredBuildEntry :: FilePath -> Bool
ignoredBuildEntry name =
    name
        `elem` [ ".git"
               , ".build"
               , ".data"
               , ".hostbootstrap"
               , ".spago"
               , ".coverage"
               , ".mypy_cache"
               , ".ruff_cache"
               , ".pytest_cache"
               , ".tox"
               , ".nox"
               , "dist-newstyle"
               , "node_modules"
               , "output"
               , "public"
               , "test-output"
               , "test-results"
               , "__pycache__"
               , "coverage"
               , "htmlcov"
               , "playwright-report"
               , "target"
               ]
        || any (`isSuffixOf` name) [".log", ".lock", ".pyc"]

{- | The IO behind the dissolved @vm pristine-bootstrap@ verb: the from-zero first-run flow inside the VM
(the project source is staged at @/root/hostbootstrap@; see the runbook).
Provision the documented Linux host prerequisites (pipx + the @ghcup@ toolchain
pinned to GHC 9.12.4), @pipx install@ the local hostbootstrap, then run
@hostbootstrap build@ — which asserts the host minimums, ensures the toolchain,
and builds the demo binary **host-native** in the VM (**build #2**), then
installs the built binary (no exec).
-}
runVmBootstrap :: ProjectConfig configScope -> StepExecution scope planId -> IO ()
runVmBootstrap stepCfg _execution = demoConfigContext stepCfg Context.HostOrchestratorCommand [Context.HostTools] bootstrapGuest
  where
    bootstrapGuest parentCfg ctx = do
        cfg <- resolveHostConfig
        provider <- demoProvider cfg
        executable <- getExecutablePath
        -- Re-homed from the dissolved @web bridge@ verb (§ P): the build-image step
        -- generates the PureScript bridge into the source tree, so the staged source
        -- (hence the build #3 docker context) carries it and the Dockerfile only runs
        -- @spago build@ + @esbuild@. The bridge is reflected from the Haskell API, so
        -- it cannot drift from the binary the same step builds.
        let bridgeDir = T.unpack (Context.sourceRoot ctx) </> "web" </> "src" </> "Generated"
        putStrLn ("build-image: generating the PureScript bridge into " ++ bridgeDir)
        createDirectoryIfMissing True bridgeDir
        writeBridge bridgeDir
        -- Re-observe the VM at this frame's start, then sequence every mutating in-guest step on
        -- that 'ObservedReady VMReady' observation: staging, config streaming, and each install/build
        -- step take it, so none is issued before the guest was observed answering. It is a
        -- non-authorizing observation (§ CC mints plan-indexed 'Ready' elsewhere).
        vmReady <- substrateWait cfg provider
        stageSource vmReady cfg provider
        streamVMConfig vmReady cfg provider parentCfg ctx
        bootstrapSourcePath <- either die pure (mkGuestPath vmRepoRoot)
        let bootstrapSourceRoot = mkGuestSourceRoot bootstrapSourcePath
        bootstrapProjectPath <- either die pure (mkGuestPath vmDemoRoot)
        let bootstrapProjectDir = mkGuestProjectDir bootstrapProjectPath
        bootstrapHomePath <- either die pure (mkGuestPath "/root/.ghcup")
        let bootstrapToolchainHome = mkGuestToolchainHome bootstrapHomePath
        bootstrapperPath <- either die pure (mkGuestPath "/root/.local/bin/hostbootstrap")
        let bootstrapperExe = mkGuestBootstrapperExe bootstrapperPath
        bootstrapBuiltPath <- either die pure (mkGuestPath (vmDemoRoot ++ "/.build/hostbootstrap-demo"))
        let bootstrapBuiltBinary = mkGuestBuiltBinary bootstrapBuiltPath
        bootstrapInstalledPath <- either die pure (mkGuestPath "/usr/local/bin/hostbootstrap-demo")
        let bootstrapInstalledBinary = mkGuestInstalledBinary bootstrapInstalledPath
        bootstrapTarget <-
            either die pure $
                mkGuestBootstrapTarget
                    bootstrapSourceRoot
                    bootstrapProjectDir
                    bootstrapToolchainHome
                    bootstrapperExe
                    bootstrapBuiltBinary
                    bootstrapInstalledBinary
                    (PinnedToolchain "9.12.4")
        bootstrapResult <- runGuestBootstrap cfg (providerLiftContext provider) bootstrapTarget
        bootstrap <- case bootstrapResult of
            Right outcomes -> pure outcomes
            Left err -> do
                putStrLn ("pristine-bootstrap: guest bootstrap FAILED: " ++ err)
                hFlush stdout
                die err
        mapM_ reportGuestBootstrap bootstrap
        let stagedHandoff = stageFileEffects (providerFileTransfer provider) (executable ++ ".handoff.pub") "/tmp/hostbootstrap-demo.handoff.pub"
            stagedActivation = stageFileEffects (providerFileTransfer provider) (executable ++ ".activation.pub") "/tmp/hostbootstrap-demo.activation.pub"
            stagedKeys = [stagedHandoff, stagedActivation]
            pushedKeys = [sfGuestPath staged | staged <- stagedKeys, sfPushedTemp staged]
            cleanupKeys = unless (null pushedKeys) (runInDemoVM cfg provider ("rm" : "-f" : pushedKeys))
        mapM_ (runEffects cfg . sfHostEffects) stagedKeys
        guestStep
            vmReady
            cfg
            provider
            "install the verification key and sibling vm-orchestrator-1 config beside the bootstrapped binary"
            (vmKeyInstallCommands (sfGuestPath stagedHandoff) (sfGuestPath stagedActivation))
            `finally` cleanupKeys
    reportGuestBootstrap outcome = case outcome of
        GuestStepSatisfied step -> putStrLn ("pristine-bootstrap: already satisfied — " ++ stepLabel step)
        GuestStepInstalled step -> putStrLn ("pristine-bootstrap: installed — " ++ stepLabel step)

{- | The plan's @core:ensure-docker@ node: install Docker in the VM (install and start the daemon) and
wait for it to answer. It is its own plan node and acquires the plan's managed Docker daemon: the daemon's
start is read before and after the install, and the settlement is carried to the image build. The node
re-observes the VM at its own start, because a plan node holds nothing the previous node computed.
-}
runVmDockerInstall :: StepExecution scope planId -> IO ()
runVmDockerInstall execution = do
    gate <- stepExecutionPreparedGate execution >>= maybe (die "ensure-docker: the exact producer gate is absent") pure
    cfg <- resolveHostConfig
    provider <- demoProvider cfg
    vmReady <- substrateWait cfg provider
    guestUser <- captureInVMStdout cfg provider ["id", "-un"] >>= either die (pure . trimGuestOutput)
    -- A guest with no Docker unit yet reads as inactive, which is no prior start.
    prior <-
        readDockerDaemon cfg provider
            >>= either
                die
                ( pure . \case
                    DockerDaemonActive started -> Just started
                    DockerDaemonInactive -> Nothing
                )
    let callDigest = "demo-docker-" <> T.pack (show (preparedGateJournalVersion gate))
    prepared <-
        either (die . show) id $
            withNodeResourceOfKind execution DockerResourceKind demoDockerResourceKey $ \docker ->
                withPreparedDockerDaemon execution docker prior callDigest gate $ \observed operation preconditions ->
                    let installDocker = do
                            guestStep
                                vmReady
                                cfg
                                provider
                                "install Docker in the VM (install + start the daemon) — prerequisite for build #3"
                                (installDockerCommands (providerKind provider) vmRepoRoot guestUser)
                            -- Poll `docker info` to Ready in Haskell (§ C) rather than assuming the
                            -- daemon/socket is instant. The retry lives here, NOT as an inline shell `for`
                            -- loop: a loop with a single-quoted `echo` mangles through the Windows
                            -- PowerShell→wsl→bash quoting path (the `'`→`''` escaping splits the line), so the
                            -- probe stays the one argument vector `dockerInfoArgs` — the same shape
                            -- `waitVMNetwork`/`substrateWait` use safely.
                            waitDockerReady cfg provider
                            when (providerKind provider == ProviderWsl2) $ do
                                imageStore <- captureInVMStdout cfg provider ["docker", "info", "--format", "{{.Driver}}"]
                                either die putStrLn (wsl2ImageStoreVerdict imageStore)
                            readDockerDaemon cfg provider >>= either die pure
                        settle after = case settleDockerDaemon observed operation preconditions prior after of
                            Left failure -> die (show failure)
                            Right settlement ->
                                withReconcileResult
                                    settlement
                                    (\managed receipt _ -> carryManagedResourceSettlement execution managed receipt dockerDaemonResourceAdapter >>= either (die . show) pure)
                                    (\_ _ -> die "ensure-docker: the Docker daemon remains foreign")
                     in installDocker >>= settle
    either (die . show) id prepared
    putStrLn "pristine-bootstrap: docker ready in the VM"

{- | The plan's @core:build-image@ node: build #3, the project image FROM the published base, in the VM.
The in-VM daemon is a resource of this node's plan prefix: the node resolves it, mints the plan-indexed
carried managed handle, and mints the 'Ready' by polling @docker info@ and the service's start through a
'DockerDaemonProbe' held against that handle. The build consumes that witness, so it can neither run before
the install node nor against another plan's or resource's daemon, and a daemon restarted since the install
is refused.
-}
runVmImageBuild :: ProjectConfig configScope -> StepExecution scope planId -> IO ()
runVmImageBuild stepCfg execution = demoConfigContext stepCfg Context.HostOrchestratorCommand [Context.HostTools] buildImageInVM
  where
    buildImageInVM parentCfg _ctx = do
        cfg <- resolveHostConfig
        provider <- demoProvider cfg
        verificationKeyHex <- installedProjectVerificationKeyHex
        activationVerificationKeyHex <- installedActivationVerificationKeyHex
        -- Discovered on the metal host (the only place the credential lives); forwarded
        -- into the VM only over stdin for the build #3 base-image pull. 'Nothing' when
        -- the host is not logged in, in which case the pull stays anonymous.
        mAuth <- discoverHostRegistryAuth
        let daemonLabel = "build-image: docker daemon in " ++ providerVmId provider
            notReady label failure = die (concat [label, " is not ready: ", show failure])
            admitted =
                withNodeResourceOfKind execution DockerResourceKind demoDockerResourceKey $ \docker ->
                    withCarriedManagedResourceOfKind execution docker $ \handle ->
                        withPlanProbe DockerDaemonProbe docker (dockerDaemonProbe provider handle) $ \probe ->
                            let adopt waited = do
                                    dockerReady <- either (notReady daemonLabel) pure waited
                                    buildVmProjectImage dockerReady parentCfg cfg provider mAuth verificationKeyHex activationVerificationKeyHex
                             in awaitManagedPlanReady dockerPoll daemonLabel handle probe cfg >>= adopt
        adopted <- either (die . show) id admitted
        either (die . show) id adopted

buildVmProjectImage ::
    Ready scope planId dockerId DockerResource DockerDaemonReady ->
    ProjectConfig configScope ->
    HostConfig ->
    SubstrateProvider ->
    Maybe RegistryAuth ->
    String ->
    String ->
    IO ()
buildVmProjectImage dockerReady parentCfg cfg provider mAuth verificationKeyHex activationVerificationKeyHex = do
    let repoRootCfg =
            parentCfg{dockerfile = "demo/" <> dockerfile parentCfg}
    pinnedBase <- resolvePublishedBaseInVM cfg provider mAuth (demoBaseImage cfg)
    cwd <- getCurrentDirectory
    withAuthenticatedVmBuildSecrets parentCfg cfg provider (repoRootOfProjectRoot cwd) $ \guestBuildContext secretArgs -> do
        let buildAndCheck remaining base = do
                let remoteConfig =
                        repoRootCfg{dockerfile = T.pack (guestBuildContext Posix.</> T.unpack (dockerfile repoRootCfg))}
                    baseArgs = dockerBuildArgsWithVerificationKey remoteConfig base verificationKeyHex activationVerificationKeyHex
                    buildArguments = projectImageBuildArgv guestBuildContext baseArgs secretArgs
                buildProjectImage dockerReady cfg provider mAuth buildArguments
                when (providerKind provider == ProviderWsl2) $ do
                    archive <- probeVmProjectImageArchive cfg provider
                    case archive of
                        Right () -> putStrLn "pristine-bootstrap: WSL2 project image archive integrity verified"
                        Left failure
                            | "file integrity checksum failed" `isInfixOf` map toLower failure && remaining > (1 :: Int) -> do
                                putStrLn (concat ["pristine-bootstrap: local Docker image integrity failed; clearing the unused image cache and rebuilding (attempts remaining ", show (remaining - 1), "): ", failure])
                                discardCorruptWslProjectImages cfg provider (demoBaseImage cfg)
                                repulled <- resolvePublishedBaseInVM cfg provider mAuth (demoBaseImage cfg)
                                buildAndCheck (remaining - 1) repulled
                            | otherwise -> die ("pristine-bootstrap: WSL2 project image archive integrity failed: " ++ failure)
        buildAndCheck (if providerKind provider == ProviderWsl2 then 3 else 1) pinnedBase
    verifyVmProjectImage cfg provider
    putStrLn "pristine-bootstrap: done (build #2 host-native + build #3 project image, in the VM)"

admitDemoDirectProviderDescription :: Substrate -> Maybe Step.ProviderProbeDescription -> Either String (FilePath, T.Text)
admitDemoDirectProviderDescription substrate declared = case declared of
    Just (Step.DirectProviderProbe root image)
        | image == T.pack (demoBaseImageFor substrate) -> Right (root, image)
    _ -> Left "target or image differs from the admitted description"

demoDirectProvisionPreflight :: Maybe Step.ProviderProbeDescription -> Step.EffectPreflight
demoDirectProvisionPreflight declared = demoProvisionPreflight $ \host -> do
    let substrate = hcSubstrate host
    requireDirectLinuxGpu substrate
    (root, image) <- admitDemoDirectProviderDescription substrate declared
    first show (mkDirectHostBackendSpec host root (T.unpack image))

-- | The Direct provider path exists only on the linux-gpu substrate.
requireDirectLinuxGpu :: Substrate -> Either String ()
requireDirectLinuxGpu substrate =
    unless (substrateName substrate == LinuxGpu) $
        Left "direct-linux-gpu-bootstrap: this path is only valid on the linux-gpu substrate"

runDirectProviderReservation :: Maybe Step.ProviderProbeDescription -> ProjectConfig configScope -> StepExecution scope planId -> IO ()
runDirectProviderReservation declared stepCfg execution = demoConfigContext stepCfg Context.HostOrchestratorCommand [Context.HostTools] reserveProvider
  where
    reserveProvider parentCfg _ctx = do
        initialCfg <- resolveHostConfig
        either die pure (requireDirectLinuxGpu (hcSubstrate initialCfg))
        (root, image) <-
            either (die . ("direct provider plan: " ++)) pure $
                admitDemoDirectProviderDescription (hcSubstrate initialCfg) declared
        preflightDemoLifecycleHost initialCfg (resources parentCfg)
        runEnsure EnsureDocker.reconciler
        cfgAfterDocker <- resolveHostConfig
        scope <- stepScopeProjection parentCfg execution
        _hostDurableRoot <- requireHostDurableRoot scope root >>= either die pure
        let directPlan = resolvePlanWithDriver demoProject root (scopeClusterProfile scope) NvkindDriver
        case clusterProfileRunKey (scopeClusterProfile scope) of
            Just _ -> do
                exists <- directClusterExists cfgAfterDocker directPlan
                when exists $
                    throwIO (SafetyRefusal "direct nvkind state appeared after Docker ensure; refusing to reconcile it before CUDA mutates Docker")
            Nothing -> pure ()
        let directProvider = selectProviderKind ProviderDirectHost demoVMHandles
            envelope = envelopeOfResources (resources parentCfg)
        provision <- either (die . show) pure (planProviderProvision directProvider envelope Nothing)
        wallReport <-
            maybe (die "direct provider did not report its unsupported walls") pure $
                renderDirectProviderWallDecision (provisionWallDecision provision)
        runExactDirectProvider parentCfg cfgAfterDocker execution root image
        putStrLn wallReport
        putStrLn "direct-linux-gpu-bootstrap: exact Direct provider reservation is ready"

-- | Explain the direct-host wall decision alongside the reservation it describes.
renderDirectProviderWallDecision :: ProviderWallDecision -> Maybe String
renderDirectProviderWallDecision ProviderWallsDelegated = Nothing
renderDirectProviderWallDecision (DirectHostWallsUnsupported envelope dimensions) =
    Just $
        "direct-linux-gpu-bootstrap: outer build and project container run uncapped for "
            ++ intercalate ", " (map dimensionName dimensions)
            ++ "; requested envelope: "
            ++ show envelope
  where
    dimensionName ProviderCpuWall = "CPU"
    dimensionName ProviderMemoryWall = "memory"
    dimensionName ProviderStorageWall = "storage"

runDirectHostBootstrap :: ProjectConfig configScope -> StepExecution scope planId -> IO ()
runDirectHostBootstrap stepCfg _execution = demoConfigContext stepCfg Context.HostOrchestratorCommand [Context.HostTools] buildProjectImageOnHost
  where
    buildProjectImageOnHost parentCfg ctx = do
        runEnsure EnsureCuda.reconciler
        cfg <- resolveHostConfig
        verificationKeyHex <- installedProjectVerificationKeyHex
        activationVerificationKeyHex <- installedActivationVerificationKeyHex
        absoluteRoot <- makeAbsolute (T.unpack (Context.sourceRoot ctx))
        -- The Docker build context is the repository root because the Dockerfile
        -- copies both demo/ and core/. @Context.sourceRoot@ may legitimately be the
        -- relative ".", so resolve it to an absolute path before deriving the repo
        -- root: @takeDirectory "."@ is "." (not the parent), which would otherwise
        -- run @docker build@ from the demo project dir and fail to resolve
        -- @demo/docker/Dockerfile@.
        let bridgeDir = T.unpack (Context.sourceRoot ctx) </> "web" </> "src" </> "Generated"
            repoRoot = repoRootOfProjectRoot absoluteRoot
            repoRootCfg = parentCfg{dockerfile = "demo/" <> dockerfile parentCfg}
        putStrLn ("build-image: generating the PureScript bridge into " ++ bridgeDir)
        createDirectoryIfMissing True bridgeDir
        writeBridge bridgeDir
        putStrLn "direct-linux-gpu-bootstrap: build the project container on the host for nvkind"
        -- Resolve the *published* base to its digest before building. The pull is
        -- what keeps a stale local image sharing the rolling tag out of the build,
        -- and the digest makes the reference explicit rather than tag-shaped. It is
        -- a within-run handoff and is never written anywhere (§ FF).
        pinnedBase <-
            either (die . ("direct-linux-gpu-bootstrap: " ++)) pure
                =<< resolvePublishedBase cfg (demoBaseImage cfg)
        putStrLn ("direct-linux-gpu-bootstrap: building FROM " ++ pinnedBase)
        runAuthenticatedDirectImageBuild parentCfg cfg repoRoot repoRootCfg pinnedBase verificationKeyHex activationVerificationKeyHex
        putStrLn "direct-linux-gpu-bootstrap: done (project image built on the host)"

runExactDirectProvider ::
    ProjectConfig configScope ->
    HostConfig ->
    StepExecution scope planId ->
    FilePath ->
    T.Text ->
    IO ()
runExactDirectProvider projectCfg cfg execution canonicalRoot image = do
    gate <- stepExecutionPreparedGate execution >>= maybe (die "Direct provider reconcile: the exact producer gate is absent") pure
    scope <- stepScopeProjection projectCfg execution
    let scopeCommitment = demoScopeCommitment scope
    backendSpec <- either (die . show) pure (mkDirectHostBackendSpec cfg canonicalRoot (T.unpack image))
    discovered <- discoverStrongProviderBackend cfg backendSpec $ \backend ->
        let binding = providerBackendBinding backend
            admitted =
                withNodeResourceOfKind execution ProviderResourceKind (stepExecutionOperationKey execution) $ \planned ->
                    withNodeObservedResource execution planned providerFamilyGeneration (preparedGateJournalVersion gate) $ \observed ->
                        withPreparedProviderProvision execution binding planned observed gate $ \preparedProvision ->
                            let provision = runProviderProvisionCall backend preparedProvision
                                settle provisionCall = either (pure . Left) reached (settleProviderProvision Nothing preparedProvision provisionCall)
                                reached settlement = withProviderProvisionSettlement settlement ready (\_ _ _ _ -> die "Direct provider reconcile: the reservation remains foreign")
                                ready managed _ =
                                    withPreparedProviderReadinessSuccessor
                                        execution
                                        planned
                                        managed
                                        "demo-direct-provider-v1"
                                        (runDemoProviderReadiness backend execution scopeCommitment "demo-direct-provider-v1" "runtime://provider/demo-direct-readiness")
                             in provision >>= settle
         in either (pure . Left) id (join (join admitted))
    either (die . show) (either (die . show) pure) discovered

{- | Stream the parent-derived VM-orchestrator config into the VM **in-place**
(§ X): render the narrowed VM projection and pipe it over the VM shell's @stdin@,
where in-VM argument vectors mint the @/run/hostbootstrap/vm-provider@ witness
and write the config to the VM's sibling @<project>.dhall@. No host-side
@.vm.dhall@ file and no file copy — only the narrowed projection crosses, on
@stdin@ only. The witness is still minted here on the metal side because the in-VM
@project up@ gate checks it before any step runs. Each step is one argument vector
with its own @stdin@, and the config bytes are written verbatim through @tee@.
-}
streamVMConfig ::
    ObservedReady VMReady ->
    HostConfig ->
    SubstrateProvider ->
    ProjectConfig configScope ->
    Context.BinaryContext ->
    IO ()
streamVMConfig _vmReady cfg provider parentCfg ctx = do
    let remotePath = vmDemoRoot ++ "/.build/hostbootstrap-demo.dhall"
        vmCfg =
            projectConfigFromContext
                parentCfg
                ( Context.deriveVMContextWithProvider
                    (providerTopologyKind (providerKind provider))
                    ctx
                    (T.pack vmDemoRoot)
                )
    runGuestSteps cfg provider (vmConfigDeliverySteps (providerVmId provider) remotePath (T.unpack (canonicalProjectConfigPayload vmCfg)))
    putStrLn ("pristine-bootstrap: streamed parent-derived VM config into " ++ providerVmId provider ++ ":" ++ remotePath)

{- | The published base tag the demo's project container builds @FROM@ — cpu /
the detected VM architecture. The base is pulled inside the VM by build #3.
-}
demoBaseImage :: HostConfig -> String
demoBaseImage = demoBaseImageFor . hcSubstrate

demoBaseImageFor :: Substrate -> String
demoBaseImageFor sub =
    "docker.io/tuee22/hostbootstrap:basecontainer-"
        ++ flavor
        ++ "-"
        ++ renderArch (substrateArch sub)
  where
    flavor
        | substrateName sub == LinuxGpu = "cuda"
        | otherwise = "cpu"

{- | The hostbootstrap monorepo root (holding @core/@ + @demo/@) given the project
home. The demo is nested one level under the repo, and the binary now always runs
with cwd = the project home (the Python launcher execs it with @cwd=project_root@),
so the repo root is that parent. Pure.
-}
repoRootOfProjectRoot :: FilePath -> FilePath
repoRootOfProjectRoot = takeDirectory

{- | Stage the project working tree into the VM at @/root/hostbootstrap@ — the
source @pipx install@ and the in-VM @hostbootstrap build@ build from. The host
working tree (uncommitted changes included) is tarred minus build/VCS
artifacts, pushed as a single file (@pushFileArgs@), and extracted in the VM.
Without this step the from-zero bootstrap has nothing to install — the runbook
documents the source as "staged at @/root/hostbootstrap@", and this is where
that staging happens. The binary runs with cwd = the project home (@demo/@), so the
repo root is 'repoRootOfProjectRoot' of the cwd (cwd-consistent, not cwd-fragile).
-}
stageSource :: ObservedReady VMReady -> HostConfig -> SubstrateProvider -> IO ()
stageSource vmReady cfg provider =
    withSystemTempDirectory "hostbootstrap-src" $ \stagingDirectory ->
        stageSourceTarball vmReady cfg provider (stagingDirectory </> "hostbootstrap-src.tgz")

{- | Whether a host @tar@ exit status fails the staging. Every nonzero exit is
fatal: host @tar@ is bsdtar on Windows and macOS, which reports a truncated or
unreadable tree as exit 1, and an archive missing entries is no source stage.
-}
tarExitIsFatal :: ExitCode -> Bool
tarExitIsFatal ExitSuccess = False
tarExitIsFatal (ExitFailure _) = True

{- | Tar the working tree into @tarball@ (inside the caller's fresh per-run
temporary directory, which is removed with it) and stage that archive into the VM.
-}
stageSourceTarball :: ObservedReady VMReady -> HostConfig -> SubstrateProvider -> FilePath -> IO ()
stageSourceTarball _vmReady cfg provider tarball = do
    cwd <- getCurrentDirectory
    let repoRoot = repoRootOfProjectRoot cwd
    putStrLn ("pristine-bootstrap: staging the project source into " ++ providerVmId provider ++ ":" ++ vmRepoRoot)
    tarResult <-
        runTool
            cfg
            Tar
            [ "czf"
            , tarball
            , "--exclude=.git"
            , "--exclude=dist-newstyle"
            , "--exclude=.build"
            , "--exclude=node_modules"
            , "--exclude=.test_data"
            , "--exclude=.data"
            , "--exclude=.hostbootstrap"
            , "--exclude=.role-bus"
            , "--exclude=.venv"
            , -- Transient host-side caches: never staged into the VM, and (being
              -- tool-created, sometimes with restrictive ACLs) a source of
              -- "Permission denied" stat errors that truncate the archive. Excluding
              -- them keeps the stage complete and reproducible (§ C).
              "--exclude=.pytest_cache"
            , "--exclude=.mypy_cache"
            , "--exclude=.ruff_cache"
            , "--exclude=__pycache__"
            , "--exclude=*.tgz"
            , "-C"
            , repoRoot
            , "."
            ]
    (tc, _, terr) <- either (die . ("pristine-bootstrap: source tar failed: " ++)) pure tarResult
    -- Every nonzero tar exit is fatal ('tarExitIsFatal'), written tarball or not.
    when (tarExitIsFatal tc) (die ("pristine-bootstrap: source tar failed: " ++ terr))
    -- The host-side staging tarball lives in the fresh per-run directory
    -- 'stageSource' created with 'withSystemTempDirectory', which removes it on
    -- every exit path, so a failed push or in-VM extract leaves nothing behind
    -- and concurrent runs never share a path.
    -- One staging path for every substrate: place the tarball where the guest can
    -- read it (a push to @/tmp@ on Lima/Incus; read in place via @/mnt@ on WSL2,
    -- which emits no host effect), then extract it, removing the temp only when one
    -- was pushed. The per-substrate difference is the pure 'stageFileEffects' plan.
    do
        let staged = stageFileEffects (providerFileTransfer provider) tarball "/tmp/hostbootstrap-src.tgz"
        runEffects cfg (sfHostEffects staged)
        runInDemoVMEach cfg provider (vmSourceExtractCommands vmRepoRoot (sfGuestPath staged) (sfPushedTemp staged))
        -- Guard against a truncated stage (a host-side tar that dropped
        -- entries, e.g. on an unreadable file): fail loudly here rather
        -- than letting `pipx install` fail later with a confusing
        -- "not installable" error (§ C).
        present <- captureInVMStdout cfg provider (vmSourceCompletenessArgs vmRepoRoot)
        either
            (const (die "pristine-bootstrap: staged source is truncated (pyproject.toml missing at repo root) — the host staging tar dropped entries"))
            (const (pure ()))
            present

{- | The guest commands that replace the repository root with the staged archive's
contents, then remove the archive when it was pushed. One argument vector each.
-}
vmSourceExtractCommands :: FilePath -> FilePath -> Bool -> [[String]]
vmSourceExtractCommands root archive pushed =
    [["rm", "-rf", root], ["mkdir", "-p", root], ["tar", "-xzf", archive, "-C", root]]
        ++ [["rm", "-f", archive] | pushed]

-- | The guest check that the staged root carries @pyproject.toml@, a truncated stage's first casualty.
vmSourceCompletenessArgs :: FilePath -> [String]
vmSourceCompletenessArgs root = ["test", "-f", root ++ "/pyproject.toml"]

{- | The host durable root a reverse callback acts on.  A callback holds no
canonical project root, so the process working directory is the frame's root, and
'requireHostDurableRoot' refuses unless it is the directory the plan's
configuration names.
-}
withAuthoredHostDurableRoot ::
    ProjectConfig configScope ->
    (FilePath -> IO TeardownOutcome) ->
    IO TeardownOutcome
withAuthoredHostDurableRoot projectCfg continue = do
    projectRoot <- makeAbsolute =<< getCurrentDirectory
    rooted <- requireHostDurableRoot (demoAuthoredScopeProjection projectCfg) projectRoot
    either (pure . Step.TeardownFailed) continue rooted

{- | Release the guest alias before deleting its provider frame.  A stop keeps
the identity and durable record in place; the next forward pass therefore
observes the same bound link after restart.  Destroy runs the shipped clause-4
transaction while the guest still exists, before the provider step deletes it.
-}
demoGuestAliasReverse ::
    ProjectConfig configScope ->
    HostConfig ->
    TeardownAction ->
    IO TeardownOutcome
demoGuestAliasReverse _projectCfg _cfg RetainResource =
    pure (Step.TeardownForeignRetained "the owned guest alias persists across provider stop/restart")
demoGuestAliasReverse projectCfg cfg _action = do
    provider <- demoProvider cfg
    present <- substrateExists cfg provider
    if not present
        then pure Step.TeardownReleased
        else withAuthoredHostDurableRoot projectCfg (releaseAlias provider)
  where
    authoredScope = demoAuthoredScopeProjection projectCfg
    releaseAlias provider hostDurableRoot = case first show (planProviderShare provider hostDurableRoot) of
        Left failure -> pure (Step.TeardownFailed failure)
        Right durableShare -> do
            restoreRunPermissions provider
            self <- currentSelfRef (InVMSelfPath "/usr/local/bin/hostbootstrap-demo")
            case mkGuestAliasSpec (scopeGuestAliasTarget authoredScope) (hpsGuestPath durableShare) of
                Left failure -> pure (Step.TeardownFailed (show failure))
                Right spec -> giveBackAlias provider self spec
    -- The Harness owns this exact per-run share and deletes it
    -- after the VM reverse has settled.  Container workloads
    -- can create root-owned descendants through virtiofs, so
    -- restore traversal/write permission while the authenticated
    -- guest alias still names that share.  Do not chmod the
    -- virtiofs mountpoint itself: Lima's mount denies that
    -- operation even though its descendants are mutable.
    -- Production durable state is deliberately never normalized
    -- this way, and symlinks are skipped rather than followed.
    restoreRunPermissions provider = case clusterProfileRunKey (authoredProfile projectCfg) of
        Just _ ->
            runInDemoVM
                cfg
                provider
                (guestShareRestoreCommand (scopeGuestAliasTarget authoredScope))
        Nothing -> pure ()
    giveBackAlias provider self spec = do
        outcome <-
            shipOwnedTransaction
                cfg
                self
                (providerLiftContext provider)
                (guestAliasOwnershipTransaction spec (ShipGiveBackSymbolicLink (guestAliasLinkTarget spec)))
        pure $ case outcome of
            Right ShippedObjectGivenBack -> Step.TeardownReleased
            other -> Step.TeardownFailed ("guest alias release refused: " <> show other)

{- | An absent provider cannot admit descent into unobserved guest children.
Keep their work outstanding instead of inventing terminal observations.
-}
demoProviderReachAdmission :: Bool -> Either TeardownOutcome ()
demoProviderReachAdmission True = Right ()
demoProviderReachAdmission False =
    Left (Step.TeardownFailed "provider reverse: managed provider frame is absent; retained children cannot be reached")

{- | The reverse effect of the demo's @deploy-vm@ step (§ W).

It is declared on that step with 'reversedBy', so the node that launched the VM
is the node that releases it: @down@ projects 'StopFrame' and /stops/ it (the
stop-without-delete capability), @destroy@ projects 'DeleteFrame' and /deletes/
it (guard-prefixed). The core drives the whole reverse projection deepest frame
first, so the VM is the last frame torn down. The project @.data@ root is
host-owned and merely shared through that VM, so deleting the frame removes the
guest mount/alias but not the durable target; the @.data@ step preserves on
reverse and never enters either projection at all (§ Y).

Reachability refuses an absent VM without starting or entering it; retained
child work remains outstanding. Stop and delete keep their idempotent behavior.
-}
demoProviderReverse ::
    ProjectConfig configScope ->
    HostConfig ->
    TeardownAction ->
    IO TeardownOutcome
demoProviderReverse projectCfg cfg action = do
    provider <- demoProvider cfg
    admission <-
        if action == ReachFrame
            then demoProviderReachAdmission <$> substrateExists cfg provider
            else pure (Right ())
    either pure (const (reversePresent provider)) admission
  where
    reversePresent provider = do
        let name = providerVmId provider
            -- Teardown consumes the same envelope the launch did, because a
            -- substrate whose wall is global must release exactly the wall
            -- it applied rather than any same-shaped one.
            envelope = envelopeOfResources (resources projectCfg)
        if providerKind provider == ProviderIncus
            then withAuthoredHostDurableRoot projectCfg (reverseIncus name)
            else case action of
                DeleteFrame -> deleteProvider provider name envelope
                -- The reachability step opens a frame a `down` stopped, so it is the
                -- one action here that must not fall through to the stop branch: a
                -- provider asked to become reachable and stopped instead leaves the
                -- destroy that follows unwinding nothing, which is the shape the
                -- worked demo's live gate caught on the Incus lane.
                ReachFrame -> reachProvider provider name envelope
                _ -> stopProvider provider name envelope
    reverseIncus name durableRoot = do
        let configured = resources projectCfg
            IncusVM instanceName image = demoVM
            cpuNatural = cpu configured
            stateRoot = durableRoot </> ".provider-state"
        if cpuNatural > fromIntegral (maxBound :: Word64)
            then pure (Step.TeardownFailed "provider reverse: CPU quantity exceeds Word64")
            else case mkIncusBackendSpec
                instanceName
                image
                demoGuardPrefix
                cfg
                stateRoot
                (fromIntegral cpuNatural)
                (T.unpack (quantityText (memory configured)))
                (T.unpack (quantityText (storage configured))) of
                Left failure -> pure (Step.TeardownFailed (show failure))
                Right backendSpec -> reconcileRetained name backendSpec
    reconcileRetained name backendSpec = do
        putStrLn
            ( case action of
                DeleteFrame -> "project destroy: deleting " ++ name ++ " through its retained ownership record"
                ReachFrame -> "project destroy: starting " ++ name ++ " so its retained children can be reached"
                _ -> "project down: stopping " ++ name ++ " through its retained ownership record"
            )
        reconciled <- discoverStrongProviderBackend cfg backendSpec $ \backend ->
            case action of
                DeleteFrame -> runRetainedProviderDelete backend
                ReachFrame -> runRetainedProviderReady backend
                _ -> runRetainedProviderStop backend
        pure $ case reconciled of
            Left failure -> Step.TeardownFailed (show failure)
            Right (Left failure) -> Step.TeardownFailed (show failure)
            Right (Right ()) -> Step.TeardownReleased
    deleteProvider provider name envelope = case planProviderDelete provider envelope of
        Left err -> pure (Step.TeardownFailed (show err))
        Right effs -> do
            runEffectsBestEffort cfg ("project destroy: deleting " ++ name) effs
            remaining <- substrateExists cfg provider
            pure $
                if remaining
                    then Step.TeardownFailed ("managed VM still exists after deletion: " ++ name)
                    else Step.TeardownReleased
    reachProvider provider name envelope = case demoProviderReachSteps provider envelope of
        Left err -> pure (Step.TeardownFailed err)
        Right steps -> do
            -- On WSL2 the wall is re-acquired and the cordon applied
            -- before the distribution starts, as a re-run of `project up`
            -- does, so this descent runs inside the project's cordon.
            runExistingFrameSteps
                cfg
                provider
                ("project destroy: starting " ++ name ++ " so its retained children can be reached")
                steps
            -- The same readiness probe the forward path waits on; it
            -- refuses rather than returning a guest that does not answer.
            _ <- substrateWait cfg provider
            pure Step.TeardownReleased
    stopProvider provider name envelope = case planProviderStop provider envelope of
        Left err -> pure (Step.TeardownFailed (show err))
        Right effs -> do
            runEffectsBestEffort cfg ("project down: stopping " ++ name) effs
            -- A stop is observed, not assumed: a frame that still runs
            -- is not released.
            running <- providerFrameRunning cfg provider
            pure (either Step.TeardownFailed (demoProviderStopOutcome name) running)

directDataRootAnnounce :: StepExecution scope planId -> IO ()
directDataRootAnnounce _ =
    putStrLn
        "direct-data-root: the Direct durable run root is released in this frame after the core-managed cluster release"

{- | The reverse effect of the Direct lane's @direct-data-root@ node.

The Direct @deploy-kind@ node declares no reverse of its own: its exposure and
retained nvkind cluster are released by the authenticated reverse child's
core-managed action in this frame. This node precedes it in the frame, so its
reverse runs afterwards and only restores removability of a Harness run's
root-created descendants, in place, through the admitted child-visible durable
bind. Production never touches its durable root.
-}
demoDirectDataRootReverse ::
    ClusterProfile ->
    FilePath ->
    HostConfig ->
    TeardownAction ->
    IO TeardownOutcome
demoDirectDataRootReverse profile root _cfg _action = case clusterProfileRunKey profile of
    Nothing -> pure Step.TeardownReleased
    Just _ -> do
        let durableRoot = dataPath (resolvePlanWithDriver demoProject root profile NvkindDriver)
        rootExists <- doesDirectoryExist durableRoot
        if not rootExists
            then pure Step.TeardownReleased
            else do
                restored <- runCaptured "/usr/bin/find" (directHarnessDataRootPermissionArgs durableRoot) ""
                pure (restorationOutcome restored)
  where
    restorationOutcome restored = case restored of
        Left failure -> Step.TeardownFailed ("Direct Harness data-root permission restoration: " ++ renderRunFailure failure)
        Right run -> case capturedExit run of
            ExitSuccess -> Step.TeardownReleased
            ExitFailure n -> Step.TeardownFailed (concat ["Direct Harness data-root permission restoration failed (exit ", show n, "): ", capturedStderr run])

{- | The reverse effect of the host-resident accelerator daemon's post-handoff
step: stop the daemon this frame started. It runs before the VM node in the
metal frame's reverse order, because the projection reverses the forward
sequence within a frame.
-}
demoHostAcceleratorReverse ::
    ProjectConfig configScope ->
    HostConfig ->
    TeardownAction ->
    IO TeardownOutcome
demoHostAcceleratorReverse projectCfg cfg _action = do
    stopHostAcceleratorDaemon cfg (context projectCfg)
    pure Step.TeardownReleased

{- | The in-guest command that restores traversal and write permission on a Harness run's
descendants through the guest alias. The trailing slash dereferences the owned alias for
traversal; @-mindepth 1@ keeps the mountpoint itself out of @chmod@'s argv (Lima's mount denies
that operation); symlinks are skipped, never followed. Pure, so it is asserted by value.
-}
guestShareRestoreCommand :: FilePath -> [String]
guestShareRestoreCommand alias =
    ["sudo", "find", alias ++ "/", "-mindepth", "1", "!", "-type", "l", "-exec", "chmod", "a+rwX", "--", "{}", "+"]

{- | The commands that install Docker in a pristine guest, as a pure function of the
provider, each one argument vector.
Only WSL2 installs @demo/docker/wsl2-daemon.json@ as @/etc/docker/daemon.json@ (the overlay2 image
store the WSL2 verdict requires) and restarts the daemon; every other provider keeps
@systemctl enable --now docker@. The socket ACL, granted to the guest user the caller
observed, is common to all.
-}
installDockerCommands :: ProviderKind -> FilePath -> String -> [[String]]
installDockerCommands kind repoRoot guestUser =
    [ aptGet ["update", "-qq"]
    , aptGet ["install", "-y", "-qq", "docker.io", "docker-buildx", "acl"]
    ]
        ++ daemon
        ++ [["sudo", "setfacl", "-m", "u:" ++ guestUser ++ ":rw", "/var/run/docker.sock"]]
  where
    -- @sudo env@ sets the variable for the one command, with no shell to export it.
    aptGet arguments = ["sudo", "env", "DEBIAN_FRONTEND=noninteractive", "apt-get"] ++ arguments
    daemon
        | kind == ProviderWsl2 =
            [ ["sudo", "install", "-d", "-m", "0755", "/etc/docker"]
            , ["sudo", "install", "-m", "0644", repoRoot ++ "/demo/docker/wsl2-daemon.json", "/etc/docker/daemon.json"]
            , ["sudo", "systemctl", "enable", "docker"]
            , ["sudo", "systemctl", "restart", "docker"]
            ]
        | otherwise = [["sudo", "systemctl", "enable", "--now", "docker"]]

-- | The guest commands that install the two public keys and the sibling config beside the bootstrapped binary.
vmKeyInstallCommands :: FilePath -> FilePath -> [[String]]
vmKeyInstallCommands handoffKey activationKey =
    [ ["sudo", "install", "-m", "0644", handoffKey, "/usr/local/bin/hostbootstrap-demo.handoff.pub"]
    , ["sudo", "install", "-m", "0644", activationKey, "/usr/local/bin/hostbootstrap-demo.activation.pub"]
    , ["sudo", "cp", vmRepoRoot ++ "/demo/.build/hostbootstrap-demo.dhall", "/usr/local/bin/hostbootstrap-demo.dhall"]
    ]

-- | A guest command's one-line output without its surrounding whitespace.
trimGuestOutput :: String -> String
trimGuestOutput = dropWhileEnd isSpace . dropWhile isSpace

{- | The WSL2 image-store verdict from the @docker info --format {{.Driver}}@ probe: the confirmation
line when the driver is exactly @overlay2@, otherwise the refusal, decided here in Haskell.
-}
wsl2ImageStoreVerdict :: (Show failure) => Either failure String -> Either String String
wsl2ImageStoreVerdict (Right driver)
    | words driver == ["overlay2"] = Right "pristine-bootstrap: WSL2 Docker image store is overlay2"
wsl2ImageStoreVerdict other = Left ("pristine-bootstrap: WSL2 Docker image store is not overlay2: " ++ show other)

{- | Exact arguments for restoring removability under one Direct Harness root.

The current project container already sees the admitted durable bind at this
child-visible path and runs as the owner of the root-created cluster state. It
therefore traverses only non-symlink descendants in place; it must not ask the
metal Docker daemon to reinterpret the child path as another bind source.
Production never calls this argument vector.
-}
directHarnessDataRootPermissionArgs :: FilePath -> [String]
directHarnessDataRootPermissionArgs durableRoot =
    [ durableRoot
    , "-mindepth"
    , "1"
    , "!"
    , "-type"
    , "l"
    , "-exec"
    , "chmod"
    , "a+rwX"
    , "--"
    , "{}"
    , "+"
    ]

{- | The authority @push-image@ dials, projected from the runtime-resolved
exposure. This cannot drift from the exact relay mapping inspected for the
registry Service.
-}
registryEndpoint :: RegistryPlan client store lifecycleScope planId clusterId service -> String
registryEndpoint = T.unpack . endpointAuthority . registryPlanEndpoint

-- | The container frame's topology id (the @vm-project-container-2@ witness).
containerRuntimeFrameId :: String
containerRuntimeFrameId = "vm-project-container-2"

-- | The Linux GPU direct container topology id: host -> project container.
directContainerRuntimeFrameId :: String
directContainerRuntimeFrameId = "vm-project-container-1"

{- | The project container the chain's container frame runs in: the demo image, with the
host Docker socket mounted (so kind nodes are siblings on the VM daemon) and
host networking. The authenticated lifecycle exchange delivers the narrowed
project-container config in-place; the plan-owned lift therefore carries no
stdin delivery or free-form Docker arguments. The process-route kernel adds
the fixed host-network, current-frame witness, and registry-auth environment
name after authenticating the child coordinate. The remaining mounts are the
Docker socket, the host-backed durable root, and (for VM-backed lanes) the
provider witness.
-}
data DemoDurableBind scope rootId
    = CanonicalHostDurable (CanonicalProjectRoot scope rootId) (CanonicalHostPath scope rootId)
    | ProviderGuestDurable
    | ProjectedDurable GuestDescriptorRoot ChildDurableSource

{- | The guest descriptor root that 'guestProfileDataPath' expands into the
projected durable mount's target. It is never the mount's source.
-}
newtype GuestDescriptorRoot = GuestDescriptorRoot FilePath

{- | The child-visible durable source a projected mount binds from. It is never
expanded through the profile's data segments.
-}
newtype ChildDurableSource = ChildDurableSource FilePath

demoDeployImage :: DemoScopeProjection -> DemoDurableBind scope rootId -> String -> Bool -> T.Text -> ContainerLift
demoDeployImage scope durableBind =
    demoDeployImageWithMount durableMount
  where
    profile = scopeClusterProfile scope
    durableMount =
        case durableBind of
            CanonicalHostDurable root hostPath -> canonicalHostMount root hostPath targetPath False
            ProviderGuestDurable -> Mount (T.pack (scopeGuestAliasTarget scope)) (T.pack targetPath) False
            ProjectedDurable (GuestDescriptorRoot descriptor) (ChildDurableSource childPath) -> Mount (T.pack childPath) (T.pack (guestProfileDataPath profile descriptor)) False
    targetPath = guestProfileDataPath profile containerSourceRoot

guestProfileDataPath :: ClusterProfile -> FilePath -> FilePath
guestProfileDataPath profile root = foldl (Posix.</>) root (profileDataSegments profile)

demoDeployImageWithMount :: Mount -> String -> Bool -> T.Text -> ContainerLift
demoDeployImageWithMount durableMount _currentFrameId directLinuxGpu payload =
    ContainerLift
        { clImage = "hostbootstrap-demo:local"
        , clPlacement = if directLinuxGpu then DirectHostContainer else ProviderGuestContainer
        , clMounts =
            [ Mount "/var/run/docker.sock" "/var/run/docker.sock" False
            , durableMount
            ]
                ++ [Mount "/run/hostbootstrap" "/run/hostbootstrap" True | not directLinuxGpu]
        , clExtraArgs = []
        , clRemoveAfter = True
        , clConfigDelivery =
            Just
                ( ConfigDelivery
                    "/usr/local/bin/hostbootstrap-demo.dhall"
                    payload
                )
        }
