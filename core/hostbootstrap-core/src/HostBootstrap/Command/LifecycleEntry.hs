{-# LANGUAGE GADTs #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}
{-# LANGUAGE ScopedTypeVariables #-}

{- | Package-private root lifecycle entries and fixed interpreters.

The public command facade exposes this type only abstractly. RootUpLifecycleEntry
retains the exact Up authority, Execute cursor, and catalog. RootDownLifecycleEntry
and RootDestroyLifecycleEntry retain their teardown cursor, command authority,
reauthorization action, and catalog. Child execution uses the storeless frame
executor and cannot inhabit these entries.
-}
module HostBootstrap.Command.LifecycleEntry (
    LifecycleEntry,
    lifecycleEntryFrameName,
    withRootProjectUpLifecycleEntry,
    withBoundProjectDestroyLifecycleEntry,
    withRootProjectReverseLifecycleEntry,
    withRootRecursiveHandoffRuntimeKernel,
    runRecoveredChildBatchLifecycleKernel,
    runProductionMigrationChildBatchLifecycleKernel,
    withPreparedRootReverseDescentKernel,
    withPreparedFailedUpReverseDescentKernel,
    withPreparedRootReverseFrameServiceKernel,
    withFailedUpUnwindAuthorityForEntryKernel,
    withFailedUpTeardownForestForEntryKernel,
    terminalizeRootReverseLifecycleEntryKernel,
    runRootProjectUpLifecycleEntry,
    runRootProjectReverseLifecycleEntry,
    runRootProjectReverseLifecycleEntryWithReach,
)
where

import Control.Concurrent.MVar (MVar, newMVar, readMVar)
import Control.Exception (SomeException, displayException, finally, fromException, mask, onException)
import Control.Exception.Safe (try)
import Control.Monad (join, unless)
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.Except (ExceptT (ExceptT), runExceptT, throwE)
import Crypto.Random (getRandomBytes)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Builder as Builder
import qualified Data.ByteString.Lazy as LazyByteString
import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef, writeIORef)
import Data.List (find)
import qualified Data.List.NonEmpty as NonEmpty
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64)
import HostBootstrap.Activation (
    ActivationError (..),
    ActivationGrant,
    ActivationManifest,
    ActivationSigningKey,
    activationErrorMessage,
    activationGrantSignature,
    activationManifestFromWire,
    activationSigningPolicy,
    selectActivationPlacementKernel,
    signActivationManifest,
    withActivationBroker,
 )
import HostBootstrap.Authority (
    CommandAuthority,
    ExecutePhase,
    InstalledProjectIdentity,
    LifecyclePhase (Execute, Prepare, Teardown),
    ProjectVerb (ProjectDestroy, ProjectDown, ProjectUp),
    RootInvocationAuthority,
    TeardownPhase,
    VerbDestroy,
    VerbDown,
    VerbUp,
    brokerEpochWord,
    commandAuthorityEpoch,
    commandAuthorityInvocation,
    commandAuthorityPhase,
    commandAuthorityVerb,
    invocationIdText,
    lifecyclePhaseName,
    projectVerbName,
    rootAuthorityEpoch,
 )
import qualified HostBootstrap.Authority as Authority
import HostBootstrap.Authority.FailedUp.Internal (
    FailedUpUnwindAuthority,
    failedUpUnwindCatalogIdentity,
    withFailedUpCleanupOperationsKernel,
    withFailedUpUnwindAuthorityKernel,
    withRootFailedUpUnwindAuthorityKernel,
 )
import HostBootstrap.Authority.Kernel (rootAuthorityStoreIdentity, validateAllocatedBrokerEpochKernel, validateReverseTargetEpochs, validateReverseTargetPlanEpoch)
import qualified HostBootstrap.Authority.Kernel as AuthorityKernel
import qualified HostBootstrap.Authority.ProjectPlan as ProjectAuthority
import HostBootstrap.Chain (
    runChainFromFrameWithDescentFailure,
 )
import HostBootstrap.Cluster.Shipped (
    ClusterObjectIdentity,
    ClusterObjectKind (ClusterDeployment, ClusterNamespace, ClusterStatefulSet),
    encodeShippedClusterObjectRequest,
    observeClusterObject,
    observeShippedClusterObjectAt,
 )
import HostBootstrap.Config.Class (ProjectCfg)
import HostBootstrap.Config.Schema (
    ValidatedConfig,
 )
import HostBootstrap.Config.Vocab (Harness, Production)
import qualified HostBootstrap.Context as Context
import HostBootstrap.Handoff (
    HandoffBindingInput (..),
    HandoffOffer,
    HandoffPayloadKind (NarrowedProjectConfig, RecoveryAdapterWire),
    HandoffScope,
    ProjectSigningKey,
    RecoveryChildPackage,
    RootBroker,
    childConfigDigest,
    eliminateLifecycleReport,
    frameWire,
    freshHandoffToken,
    handoffChildFrame,
    handoffErrorMessage,
    handoffOfferBinding,
    lifecycleObservationsFromWire,
    mkHandoffBinding,
    renderForwardFailedLifecycleReportWithObservations,
    renderHandoffBinding,
    renderHandoffBindingInput,
    renderLifecycleAcknowledgement,
    renderRecoveredFrameCompletedReportKernel,
    renderReverseCompletedLifecycleReport,
    renderReverseFailedLifecycleReport,
    requestedChildFrame,
    requestedParentFrame,
    rootBrokerRoute,
    takeHandoffFrame,
    withProductionMigrationReverseBrokerKernel,
    withRootBroker,
 )
import HostBootstrap.Handoff.Process (
    withCarriedProviderDependencyFromCarrierKernel,
    withPreparedReverseLifecycleChildProcess,
    withRecoveredFrameBatchChildProcessKernel,
 )
import HostBootstrap.Handoff.Process.Route (withForwardLifecycleProcessRouteKernel, withRecoveredFrameLifecycleProcessRouteKernel, withRecoveredProductionFrameLifecycleProcessRouteKernel)
import HostBootstrap.Handoff.Receiver (subtreeDependencyKeysKernel)
import HostBootstrap.Handoff.Relay (
    BrokerLink,
    PostOpenFamily (..),
    RelayError,
    persistRootedLifecycleCompletionKernel,
    publishRootedLifecycleReportKernel,
    relayErrorMessage,
    rootFailedUpReverseBrokerLink,
    rootForwardBrokerLink,
    rootRecoveredFrameBrokerLinkKernel,
    rootReverseBrokerLink,
    withRootedOpenedResponseKernel,
    withRootedPostOpenResponseKernel,
    withRootedPreparedResponseKernel,
 )
import qualified HostBootstrap.Handoff.Rooted as RootedWire
import HostBootstrap.Handoff.Runtime (
    RecursiveHandoffRuntime,
    rootRecursiveHandoffRuntimeKernel,
 )
import HostBootstrap.Handoff.TerminalReport (
    withFailedForwardRootedTerminalReportKernel,
    withForwardRootedTerminalReportKernel,
 )
import HostBootstrap.Handoff.Transaction (withFrameChildTransaction)
import HostBootstrap.Harness (
    SafetyRefusal (SafetyRefusal),
    safetyRefusalMarker,
 )
import HostBootstrap.HostConfig (HostConfig)
import HostBootstrap.Lifecycle.Context (
    ValidatedLifecycleContext,
    lifecycleContextErrorMessage,
    withValidatedLifecycleContext,
 )
import HostBootstrap.Lifecycle.Context.Internal (
    withValidatedRootLifecycleContext,
 )
import HostBootstrap.Lifecycle.Execution.Internal (
    newStepRuntime,
    replaceStepRuntimeActivationSigningService,
 )
import HostBootstrap.Lifecycle.Mode (
    AcquisitionJournal,
    BoundRunLease,
    LifecycleCursor,
    ModeError (..),
    ProductionMigrationReverseSigning,
    RecoveredFrameTarget,
    RecoveredResourceRequest,
    RecoveredRunContext,
    VerifiedPlanSnapshot,
    acquisitionJournalRecordVersion,
    authorizeProductionDestroy,
    lifecycleCursorFrame,
    lifecycleCursorRecordVersion,
    lifecycleErrorMessage,
    modeErrorMessage,
    planSnapshotProjectName,
    planSnapshotStoreIdentity,
    projectModeLeaseEpoch,
    readRootReverseOutcomeKernel,
    recordRootReachSessionKernel,
    recordRootReverseSessionKernel,
    recoveredChildMaterialParts,
    recoveredProductionProfileEpoch,
    recoveredRequestOperation,
    recoveredRequestPredecessor,
    recoveredRequestRecordKey,
    recoveredRequestSuccessor,
    recoveredRunDestroyRoot,
    terminalizeExistingBoundReverseRootKernel,
    withAcquisitionJournal,
    withAcquisitionJournalPhase,
    withCurrentLifecycleCursor,
    withExecuteLifecycleCursor,
    withProductionMigrationReverseSigning,
    withRecoveredChildMaterialKernel,
    withRecoveredFrameBatchBindingKernel,
    withRecoveredProductionChildMaterialKernel,
    withRecoveredProductionFrameBatchBindingKernel,
    withRecoveredProductionLifecycleProfile,
    withRecoveredRunBroker,
    withTeardownLifecycleCursor,
 )
import HostBootstrap.Lifecycle.Plan (
    CanonicalPlanSnapshot,
    PlanError (PlanResourceBindingMismatch, PlanResourceKindMismatch),
    RootProbeFamily (RootDurableShareProbe),
    RootProbeIdentity,
    acquisitionJournalAdmissionKernel,
    canonicalPlanClusterHostedKernel,
    canonicalPlanNodeOperationsKernel,
    canonicalPlanSnapshotDigest,
    existingBoundSnapshotAdmissionKernel,
    plannedRecoveryObserverKernel,
    plannedRootAliasProbeIdentitiesKernel,
    plannedRootProbeIdentitiesKernel,
    plannedStepStepKernel,
    projectPlanCanonicalSnapshotKernel,
    projectPlanProfileEpochKernel,
    projectPlanProfileNameKernel,
    projectPlanProfileProjectNameKernel,
    projectPlanProfileStoreIdentityKernel,
    rootAliasShareProbeIdentityKernel,
    rootProbeIdentityCoordinatesKernel,
    rootProbeIdentityFamilyKernel,
    rootShareProviderProbeIdentityKernel,
    withRootClusterObjectProbeDescriptionKernel,
    withRootProviderProbeDescriptionKernel,
 )
import HostBootstrap.Lifecycle.Prepared (PreparedGate, preparedGateFence, preparedGateOperation, preparedGatePlan, preparedGateSession)
import HostBootstrap.Lifecycle.Prepared.Internal (
    GateCallDigest (GateCallDigest),
    GateOperationKey (GateOperationKey),
    GateUnknownPhase (GateUnknownPhase),
    PreparedNodeGrant,
    readEffectProposalsKernel,
 )
import HostBootstrap.Lifecycle.ResourceRecord (releaseResourceMembersKernel, resourceRecordReleasedKernel)
import HostBootstrap.Lifecycle.Rooted (
    RecoveredFrameJournalSelection,
    RootedFrameSession,
    RootedOperationJournal,
    RootedResourceObservation,
    cancelUnattachedRootedFrameSessionKernel,
    closeRootedOperationJournalKernel,
    newForwardRootedOperationJournalKernel,
    newRootedOperationJournalKernel,
    observeRootedClusterObjectKernel,
    observeRootedProviderGenerationInEntryKernel,
    observeRootedResourceInEntryKernel,
    preflightLegacyRootedRetryCatalogKernel,
    prepareRootedOperationJournalKernel,
    releaseHostedResourceRecordsKernel,
    retainRootedResourceObservationsKernel,
    rootedProbeRecordReleasedKernel,
    rootedSettlementSessionTokenKernel,
    selectRootedProbeObservationsKernel,
    settleRootedOperationJournalRetainingKernel,
    settleRootedReverseOperationJournalKernel,
    settleRootedReverseResourceJournalKernel,
    validateRootedProbePrerequisiteInEntryKernel,
    withAdvancedRootedFrameSessionKernel,
    withRecoveredDirectFrameSessionKernel,
    withRecoveredProductionDirectFrameSessionKernel,
    withRootOpenedDirectFrameSessionKernel,
    withRootOpenedFrameSessionKernel,
    withRootedFrameSessionKernel,
    withRootedPreparedResourcePredecessorKernel,
 )
import HostBootstrap.Lifecycle.Rooted.Node (
    RootedCleanupLease,
    releaseRootedCleanupLeaseKernel,
    withJournalPreparedRootedEffectNodeGrantKernel,
    withJournalPreparedRootedEffectSuccessorGrantKernel,
    withJournalPreparedRootedNodeGrantKernel,
    withRecoveredRootedFrameJournalKernel,
    withRootedCleanupLeaseForPredecessorKernel,
    withRootedFrameJournalKernel,
    withSettledRootedNodeKernel,
 )
import HostBootstrap.Lifecycle.Rooted.Receipt (
    withRootedReceiptConfirmationKernel,
    withRootedTerminalReportKernel,
 )
import HostBootstrap.Lifecycle.RootedPlan (
    ChildFrameId (ChildFrameId),
    RootedPlanCatalog,
    admittedActivationPlacementsKernel,
    rootedPlanCatalogChildRoutesKernel,
    rootedPlanCatalogManifestKernel,
    rootedPlanCatalogManifestMatchesKernel,
    rootedPlanCatalogRecordIdentityKernel,
    rootedPlanCatalogRecoverySnapshotsKernel,
    withRootedPlanCatalogEntriesContinuationKernel,
    withRootedPlanCatalogEntriesKernel,
    withRootedPlanCatalogForAcquisitionKernel,
    withRootedPlanCatalogKernel,
 )
import HostBootstrap.Lifecycle.Session (
    IntentOrigin (NoHistory),
    ProjectPermit,
    RecoveryVerdict (RecoveryVerdictAbsent, RecoveryVerdictForeign, RecoveryVerdictInconclusive, RecoveryVerdictPresent),
    SessionError (SessionPreparedGateMismatch),
    UnresolvedOperation,
    VerifiedAllSessionsClosed,
    acknowledgeOutcome,
    admitCurrentBroker,
    closeOperationSession,
    describeUnresolvedRefusal,
    establishInitialFence,
    fenceOldPermits,
    findUnresolvedSessionOperations,
    interpretRecordedSessions,
    manifestSessionIsOpen,
    manifestSessions,
    openOperationSession,
    openProjectJournal,
    recordRecoveryObservation,
    recordRootOperationOutcome,
    registerOperationIntent,
    sessionErrorMessage,
    unresolvedOperationAttempt,
    unresolvedOperationFields,
    verifyAllSessionsClosed,
    verifyNoUnknownSessionOperations,
    verifySessionManifest,
    withLifecyclePrepareEntry,
    withLifecycleTeardownPrepareEntry,
    withOperationAdvance,
    withPreparedGate,
    withReverseRootTargetLifecycleCursorKernel,
 )
import HostBootstrap.Lift (
    LiftContext,
    LiftLayer (ViaContainer),
    SelfRef,
    liftLayers,
    selfRefInVMPath,
 )
import HostBootstrap.Lift.Context (IncusVM (IncusVM), LimaVM (LimaVM), Wsl2VM (Wsl2VM))
import HostBootstrap.ProjectPlan (
    ProjectPlan,
    forward,
    operationKeyText,
    plannedStepDependencyOperations,
    plannedStepFrameId,
    plannedStepOperationKey,
    plannedStepProjectedOperationKeys,
    projectPlanProjectName,
    renderSnapshot,
    stablePlanSnapshotConfigDigest,
    stablePlanSnapshotDigest,
    stablePlanSnapshotRoot,
    stablePlanSnapshotSpecDigest,
    topology,
    topologyDescentEdges,
 )
import HostBootstrap.ProjectPlan.Construct (
    FinalizedProjectSpec,
    withRecoveredProductionProjectPlan,
    withRecoveredProductionProjectPlanInputs,
 )
import HostBootstrap.ProjectPlan.Frame (CurrentFrame, ProjectFrame, ValidatedContext)
import HostBootstrap.ProjectPlan.Handoff.Internal (
    withCatalogForwardHandoffKernel,
    withCatalogForwardProcessInputsKernel,
 )
import HostBootstrap.ProjectPlan.Snapshot (
    BoundPlanSnapshot,
    PlanDigestBinding,
    SnapshotError (..),
    withReauthorizedBoundPlanSnapshotKernel,
 )
import HostBootstrap.ProjectRoot (
    CanonicalProjectRoot,
    canonicalProjectRootPath,
 )
import HostBootstrap.Protected (
    Expectation (ExpectAbsent),
    ProtectedError (ProtectedVersionMismatch),
    ProtectedRecord (protectedRecordBytes, protectedRecordVersion),
    ProtectedSession,
    ProtectedStore,
    RecordKey,
    compareAndSwapProtectedRecord,
    mkRecordKey,
    mkRecordName,
    protectedErrorMessage,
    protectedStoreIdentity,
    protectedStoreIdentityText,
    readProtectedRecord,
    recordVersionWord,
    withProtectedEntry,
 )
import HostBootstrap.Reconcile (ReconcileError)
import HostBootstrap.Reconcile.ProviderStart.Internal (ProviderStartProjectionAuthority (ProviderStartProjectionAuthority))
import HostBootstrap.Registry (discoverHostRegistryAuth)
import HostBootstrap.Step (
    BoundRecoveryObservation,
    ProviderProbeDescription (Wsl2ProviderProbe),
    RecoveryObservation (RecoveryEffectAbsent, RecoveryEffectForeign, RecoveryEffectPresent, RecoveryInconclusive),
    RecoveryObserver,
    Step,
    TeardownAction (DeleteCluster, DeleteFrame, ReachFrame, ReleaseResource, StopFrame),
    boundRecoveryObservationResult,
    observeStepRecovery,
    recoveryObserverIdentity,
    recoveryObserverRevision,
 )
import qualified HostBootstrap.Step as ClusterObjectStep
import HostBootstrap.Substrate.Provider (
    ProviderKind (ProviderIncus, ProviderLima, ProviderWsl2),
    VMHandles (VMHandles),
    providerLiftContext,
    selectProviderKind,
 )
import HostBootstrap.Substrate.Provider.Alias (observeRootedAlias)
import HostBootstrap.Substrate.Provider.Backend (
    RetainedProviderGeneration (RetainedProviderGeneration),
    StrongProviderBackend,
    discoverStrongProviderBackend,
    observePlannedRootShare,
    rootedAliasTarget,
    rootedProviderBackendSpec,
    runRetainedWsl2ProviderDelete,
    runRetainedWsl2ProviderReach,
    runRetainedWsl2ProviderStop,
 )
import HostBootstrap.Teardown (
    DescentWork,
    LocalWork,
    PreDescentStep,
    SubtreeSettled,
    TeardownError (TeardownReverseDescentRefused),
    TeardownForest,
    TeardownOutcome (TeardownFailed, TeardownForeignRetained, TeardownRefused, TeardownReleased),
    attemptPreDescentStep,
    completedForestTerminalObservations,
    descentWorkChildFrame,
    driveTeardownForest,
    eliminateTeardownProgress,
    eliminateTeardownWork,
    failedUpTeardownPlanKernel,
    localWorkAction,
    localWorkKey,
    nestedPreDescentRefusal,
    nextTeardownWork,
    openTeardownForest,
    preDescentStepFrame,
    preDescentStepJournalKey,
    preDescentStepKey,
    renderTeardownObservations,
    runPreDescentReachability,
    settleDescentWork,
    subtreeSettledTerminalObservations,
    teardownErrorMessage,
    teardownForestFailures,
    teardownPlan,
    teardownPlanFrameId,
    teardownPlanVerbName,
    validateRootSubtreeSettled,
    verifyDestroySettled,
    verifySubtreeSettled,
    withTeardownAuthorization,
 )
import HostBootstrap.Teardown.Internal (
    ReverseDescent,
    decideReverseRequestKernel,
    renderPreparedReverseTerminalOriginKernel,
    withPreparedReverseAdmissionsKernel,
    withPreparedReverseDescentKernel,
    withPreparedReverseForestKernel,
    withRehydratedSettledReverseDescentKernel,
    withReverseDescentLiftContextKernel,
    withReverseDescentProcessInputsKernel,
 )
import HostBootstrap.Wsl2.GlobalWall.Windows (reacquireCurrentUserWslProviderWall)
import System.IO (hPutStrLn, stderr)

{- | The exact root lifecycle leaf consumed by the fixed root interpreters.

Up carries an Execute cursor; Down and Destroy carry Teardown cursors and
their retained reauthorization actions.

The specification/configuration indices remain existential inside the package;
the five identities shared with consumers are all nominal.
-}
data LifecycleEntry scope planId frame brokerGeneration verb where
    RootUpLifecycleEntry ::
        (ProjectCfg cfg) =>
        RootInvocationAuthority scope brokerGeneration VerbUp ->
        ProjectVerb VerbUp ->
        ProjectPlan scope specDigest planId configId cfg ->
        ValidatedLifecycleContext scope specDigest planId configId frame ->
        AcquisitionJournal scope planId brokerGeneration ->
        LifecycleCursor scope planId frame brokerGeneration VerbUp ExecutePhase ->
        CommandAuthority scope planId frame brokerGeneration VerbUp ExecutePhase ->
        RootedPlanCatalog scope planId brokerGeneration catalogId ->
        LifecycleEntry scope planId frame brokerGeneration VerbUp
    RootDownLifecycleEntry ::
        RootInvocationAuthority scope brokerGeneration VerbDown ->
        ProjectVerb VerbDown ->
        ProjectPlan scope specDigest planId configId cfg ->
        ValidatedLifecycleContext scope specDigest planId configId frame ->
        AcquisitionJournal scope planId brokerGeneration ->
        LifecycleCursor scope planId frame brokerGeneration VerbDown TeardownPhase ->
        CommandAuthority scope planId frame brokerGeneration VerbDown TeardownPhase ->
        IO
            ( Either
                Authority.AuthorityError
                (CommandAuthority scope planId frame brokerGeneration VerbDown TeardownPhase)
            ) ->
        RootedPlanCatalog scope planId brokerGeneration catalogId ->
        LifecycleEntry scope planId frame brokerGeneration VerbDown
    RootDestroyLifecycleEntry ::
        RootInvocationAuthority scope brokerGeneration VerbDestroy ->
        ProjectVerb VerbDestroy ->
        ProjectPlan scope specDigest planId configId cfg ->
        ValidatedLifecycleContext scope specDigest planId configId frame ->
        AcquisitionJournal scope planId brokerGeneration ->
        LifecycleCursor scope planId frame brokerGeneration VerbDestroy TeardownPhase ->
        CommandAuthority scope planId frame brokerGeneration VerbDestroy TeardownPhase ->
        IO
            ( Either
                Authority.AuthorityError
                (CommandAuthority scope planId frame brokerGeneration VerbDestroy TeardownPhase)
            ) ->
        RootedPlanCatalog scope planId brokerGeneration catalogId ->
        LifecycleEntry scope planId frame brokerGeneration VerbDestroy

type role LifecycleEntry nominal nominal nominal nominal nominal

-- | Descriptive frame name; this grants no cursor or frame authority.
lifecycleEntryFrameName :: LifecycleEntry scope planId frame broker verb -> Text
lifecycleEntryFrameName (RootUpLifecycleEntry _ _ _ _ _ cursor _ _) =
    lifecycleCursorFrame cursor
lifecycleEntryFrameName (RootDownLifecycleEntry _ _ _ _ _ cursor _ _ _) =
    lifecycleCursorFrame cursor
lifecycleEntryFrameName (RootDestroyLifecycleEntry _ _ _ _ _ cursor _ _ _) =
    lifecycleCursorFrame cursor

{- | Admit or exactly resume one root @project up@ entry.

Root refinement happens before a journal or cursor can be opened.  Prepare is
normalized to Execute, an existing Execute row resumes at the reservation
gate, and an existing Teardown row means the exact invocation already ran and
therefore returns without a second entry.

The journal has already revalidated the live global lease, protected
snapshot, and plan digest by the time the recursive catalog is admitted, so
the catalog's own bounded canonical manifest is compare-and-swapped and
strictly re-read against that same live evidence.  Only a convergent manifest
reaches the reservation, and the exact catalog is what the entry retains.
-}
withRootProjectUpLifecycleEntry ::
    (ProjectCfg cfg) =>
    FinalizedProjectSpec scope specDigest cfg ->
    RootInvocationAuthority scope brokerGeneration VerbUp ->
    ProjectVerb VerbUp ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    BoundPlanSnapshot scope specDigest planDigest planId ->
    PlanDigestBinding scope specDigest planDigest planId ->
    BoundRunLease scope specDigest planDigest brokerGeneration ->
    ProjectPlan scope specDigest planId configId cfg ->
    ValidatedLifecycleContext scope specDigest planId configId frame ->
    InstalledProjectIdentity projectId ->
    (LifecycleEntry scope planId frame brokerGeneration VerbUp -> IO (Either String ())) ->
    IO (Either String ())
withRootProjectUpLifecycleEntry
    finalized
    rootAuthority
    verb
    verified
    bound
    binding
    lease
    plan
    lifecycleContext
    project
    use =
        case withValidatedRootLifecycleContext
            lifecycleContext
            ( \root store current frame _validated ->
                case validateRootBoundary
                    (canonicalProjectRootPath root)
                    (protectedStoreIdentityText (protectedStoreIdentity store)) of
                    Left failure -> pure (Left failure)
                    Right () -> openJournal store current frame
            ) of
            Left failure -> pure (Left (lifecycleContextErrorMessage failure))
            Right admitted -> admitted
      where
        validateRootBoundary observedRoot observedStore
            | observedRoot /= stablePlanSnapshotRoot (renderSnapshot plan) =
                Left "lifecycle entry: canonical root does not match the retained plan"
            | observedStore /= planSnapshotStoreIdentity verified =
                Left "lifecycle entry: protected store does not match the verified snapshot"
            | observedStore /= rootAuthorityStoreIdentity rootAuthority =
                Left "lifecycle entry: protected store does not match the root authority"
            | projectPlanProjectName plan /= planSnapshotProjectName verified =
                Left "lifecycle entry: project does not match the verified snapshot"
            | otherwise = Right ()
        openJournal store current frame = do
            opened <-
                withAcquisitionJournal
                    rootAuthority
                    lease
                    bound
                    binding
                    plan
                    ( \journal -> do
                        cursored <-
                            withCurrentLifecycleCursor journal frame verb $ \phase cursor ->
                                case phase of
                                    Authority.Prepare -> do
                                        advanced <-
                                            withExecuteLifecycleCursor
                                                cursor
                                                (mint store current journal)
                                        pure (either (Left . lifecycleErrorMessage) id advanced)
                                    Authority.Execute -> mint store current journal cursor
                                    Authority.Teardown -> pure (Right ())
                        pure (either (Left . lifecycleErrorMessage) id cursored)
                    )
            pure (either (Left . lifecycleErrorMessage) id opened)

        mint store current journal executeCursor = do
            cataloged <-
                withRootedPlanCatalogForAcquisitionKernel
                    journal
                    finalized
                    rootAuthority
                    plan
                    current
                    lifecycleContext
                    ( \catalog -> do
                        settled <- settleRootedPlanCatalog store catalog
                        case settled of
                            Left failure -> pure (Left (Text.pack failure))
                            Right () -> do
                                reserved <-
                                    ProjectAuthority.authorizeRootProject
                                        rootAuthority
                                        verb
                                        verified
                                        bound
                                        binding
                                        lease
                                        plan
                                        journal
                                        executeCursor
                                        lifecycleContext
                                        project
                                case reserved of
                                    Left failure ->
                                        pure (Left (Authority.authorityErrorMessage failure))
                                    Right authority ->
                                        either (Left . Text.pack) Right
                                            <$> use
                                                ( RootUpLifecycleEntry
                                                    rootAuthority
                                                    verb
                                                    plan
                                                    lifecycleContext
                                                    journal
                                                    executeCursor
                                                    authority
                                                    catalog
                                                )
                    )
            pure (either (Left . Text.unpack) Right cataloged)

{- | Seal a destroy-only root entry from one exact bound plan whose broker
generation has already been advanced by its scope owner.

The caller retains the verified snapshot, bound snapshot, digest binding,
plan, and lifecycle context from the live invocation.  No plan is rebuilt and
the returned entry can only drive the authenticated reverse-child protocol.
-}
withBoundProjectDestroyLifecycleEntry ::
    forall scope specDigest cfg brokerGeneration planDigest planId configId frame projectId.
    (ProjectCfg cfg) =>
    FinalizedProjectSpec scope specDigest cfg ->
    RootInvocationAuthority scope brokerGeneration VerbDestroy ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    BoundPlanSnapshot scope specDigest planDigest planId ->
    PlanDigestBinding scope specDigest planDigest planId ->
    BoundRunLease scope specDigest planDigest brokerGeneration ->
    ProjectPlan scope specDigest planId configId cfg ->
    ValidatedLifecycleContext scope specDigest planId configId frame ->
    InstalledProjectIdentity projectId ->
    ( LifecycleEntry scope planId frame brokerGeneration VerbDestroy ->
      CurrentFrame scope planId frame ->
      IO (Either String ())
    ) ->
    IO (Either String ())
withBoundProjectDestroyLifecycleEntry finalized rootAuthority verified bound binding lease plan lifecycleContext project use =
    case withValidatedRootLifecycleContext lifecycleContext admit of
        Left failure -> pure (Left (lifecycleContextErrorMessage failure))
        Right action -> action
  where
    admit ::
        forall rootId.
        CanonicalProjectRoot scope rootId ->
        ProtectedStore ->
        CurrentFrame scope planId frame ->
        ProjectFrame scope specDigest planId configId frame ->
        ValidatedContext scope planId frame ->
        IO (Either String ())
    admit root store current frame _validated
        | canonicalProjectRootPath root /= stablePlanSnapshotRoot (renderSnapshot plan) =
            pure (Left "lifecycle entry: canonical root does not match the retained destroy plan")
        | protectedStoreIdentityText (protectedStoreIdentity store) /= planSnapshotStoreIdentity verified =
            pure (Left "lifecycle entry: protected store does not match the retained destroy snapshot")
        | otherwise = do
            opened <-
                withAcquisitionJournal
                    rootAuthority
                    lease
                    bound
                    binding
                    plan
                    ( \journal -> do
                        cursored <-
                            withReverseRootTargetLifecycleCursorKernel
                                acquisitionJournalAdmissionKernel
                                journal
                                frame
                                ProjectDestroy
                                ( \teardownCursor -> do
                                    let reauthorize =
                                            ProjectAuthority.authorizeRootProject
                                                rootAuthority
                                                ProjectDestroy
                                                verified
                                                bound
                                                binding
                                                lease
                                                plan
                                                journal
                                                teardownCursor
                                                lifecycleContext
                                                project
                                    reserved <- reauthorize
                                    case reserved of
                                        Left failure ->
                                            pure (Left (Text.unpack (Authority.authorityErrorMessage failure)))
                                        Right authority ->
                                            sealReverseRootEntry
                                                finalized
                                                ProjectDestroy
                                                rootAuthority
                                                plan
                                                current
                                                lifecycleContext
                                                journal
                                                teardownCursor
                                                authority
                                                reauthorize
                                                ( \entry -> case entry of
                                                    RootDestroyLifecycleEntry _ _ _ _ _ _ _ _ catalog -> do
                                                        settled <- settleRootedPlanCatalog store catalog
                                                        either (pure . Left) (\() -> use entry current) settled
                                                )
                                )
                        pure (either (Left . lifecycleErrorMessage) id cursored)
                    )
            pure (either (Left . lifecycleErrorMessage) id opened)

{- | Compare-and-swap and strictly re-read one recursive catalog manifest.

An absent record is written exactly once; an exact retry and a
compare-and-swap loser both converge on the record already present, because
the decision comes from the strict readback rather than from who won the
swap.  Any other durable bytes under this project, profile, and broker epoch
are a refusal, and no lifecycle effect has run when it is returned.
-}
settleRootedPlanCatalog ::
    ProtectedStore ->
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
    IO (Either String ())
settleRootedPlanCatalog store catalog =
    case ( rootedPlanCatalogManifestKernel catalog
         , mkRecordName (rootedPlanCatalogRecordIdentityKernel catalog) >>= mkRecordKey
         ) of
        (Left failure, _) -> pure (Left ("lifecycle entry: " ++ Text.unpack failure))
        (_, Left failure) -> pure (Left (storeFailure failure))
        (Right manifest, Right key) -> do
            entered <-
                withProtectedEntry store $ \session -> do
                    settled <- runExceptT $ do
                        mapM_ (ExceptT . settleSnapshot session) (rootedPlanCatalogRecoverySnapshotsKernel catalog)
                        ExceptT (settleOnce session key manifest verifyManifest)
                    settled `seq` pure (Right settled)
            pure (either (Left . storeFailure) id entered)
  where
    storeFailure failure =
        "lifecycle entry: " ++ Text.unpack (protectedErrorMessage failure)

    settleSnapshot :: ProtectedSession session -> (Text, ByteString.ByteString) -> IO (Either String ())
    settleSnapshot session (address, expected) = case mkRecordKey address of
        Left failure -> pure (Left (storeFailure failure))
        Right key -> settleOnce session key expected (verifySnapshot expected)

    verifySnapshot expected record
        | recordVersionWord (protectedRecordVersion record) == 1
        , protectedRecordBytes record == expected =
            Right ()
        | otherwise = Left "lifecycle entry: the child's retained recovery snapshot differs"

    settleOnce :: ProtectedSession session -> RecordKey -> ByteString.ByteString -> (ProtectedRecord -> Either String ()) -> IO (Either String ())
    settleOnce session key manifest verifyStored = do
        observed <- readProtectedRecord session key
        case observed of
            Left failure -> pure (Left (storeFailure failure))
            Right (Just record) -> pure (verifyStored record)
            Right Nothing -> do
                written <- compareAndSwapProtectedRecord session key ExpectAbsent manifest
                case written of
                    Left ProtectedVersionMismatch{} -> readbackSuccess
                    Left failure -> pure (Left (storeFailure failure))
                    Right _ -> readbackSuccess
              where
                readbackSuccess = do
                    latest <- readProtectedRecord session key
                    pure $ case latest of
                        Left failure -> Left (storeFailure failure)
                        Right Nothing ->
                            Left "lifecycle entry: the recursive catalog manifest did not persist"
                        Right (Just record) -> verifyStored record

    verifyManifest record
        | recordVersionWord (protectedRecordVersion record) /= 1 =
            Left "lifecycle entry: the durable recursive catalog manifest is not its only version"
        | otherwise =
            either
                (Left . ("lifecycle entry: " ++) . Text.unpack)
                Right
                ( rootedPlanCatalogManifestMatchesKernel
                    catalog
                    (protectedRecordBytes record)
                )

{- | Reauthorize and seal exactly one root Down or Destroy entry.

This hidden producer owns the only valid admission token for the Snapshot
facade.  Its source reconstruction is confined to the absent-only callback;
the sibling target callback rebuilds and seals authority solely from the
committed target package while the facade retains run liveness.
-}
withRootProjectReverseLifecycleEntry ::
    (ProjectCfg cfg) =>
    ProtectedStore ->
    HostConfig ->
    SelfRef ->
    InstalledProjectIdentity projectId ->
    CanonicalProjectRoot (Production projectId) rootId ->
    FinalizedProjectSpec (Production projectId) candidateSpecDigest cfg ->
    ValidatedConfig
        (Production projectId)
        candidateSpecDigest
        configId
        (cfg (Production projectId)) ->
    Context.BinaryContext ->
    ProjectVerb verb ->
    ( forall targetBroker targetPlanId targetFrame.
      LifecycleEntry
        (Production projectId)
        targetPlanId
        targetFrame
        targetBroker
        verb ->
      ( SubtreeSettled
            (Production projectId)
            targetPlanId
            targetFrame
            verb ->
        IO (Either String ())
      ) ->
      IO (Either String ())
    ) ->
    IO (Either String ())
withRootProjectReverseLifecycleEntry
    store
    hostConfig
    selfRef
    project
    root
    finalizedSpec
    candidateConfig
    binaryContext
    verb
    use = do
        admitted <-
            withReauthorizedBoundPlanSnapshotKernel
                existingBoundSnapshotAdmissionKernel
                store
                project
                verb
                ( \sourceRoot sourceMode sourceLease sourceVerified sourceBound sourceBinding sourceRecovery continue ->
                    either
                        (pure . Left . SnapshotVerificationError)
                        id
                        ( withRecoveredProductionLifecycleProfile
                            sourceRoot
                            sourceMode
                            sourceLease
                            sourceVerified
                            sourceBound
                            sourceBinding
                            sourceRecovery
                            ( \sourceProfile ->
                                either
                                    sourcePlanFailure
                                    id
                                    ( withRecoveredProductionProjectPlanInputs
                                        sourceProfile
                                        root
                                        finalizedSpec
                                        candidateConfig
                                        ( \_sourceSpec sourceConfig sourceDrafts ->
                                            either
                                                sourcePlanFailure
                                                id
                                                ( withRecoveredProductionProjectPlan
                                                    sourceProfile
                                                    root
                                                    sourceVerified
                                                    sourceBound
                                                    sourceBinding
                                                    sourceConfig
                                                    sourceDrafts
                                                    ( \sourcePlan -> do
                                                        admittedContext <-
                                                            withValidatedLifecycleContext
                                                                root
                                                                store
                                                                sourcePlan
                                                                binaryContext
                                                                ( \lifecycleContext ->
                                                                    case withValidatedRootLifecycleContext
                                                                        lifecycleContext
                                                                        ( \_ _ _ frame _ -> do
                                                                            opened <-
                                                                                withAcquisitionJournal
                                                                                    sourceRoot
                                                                                    sourceLease
                                                                                    sourceBound
                                                                                    sourceBinding
                                                                                    sourcePlan
                                                                                    ( \journal -> do
                                                                                        withAcquisitionJournalPhase journal $ \seedPhase ->
                                                                                            case seedPhase of
                                                                                                Prepare -> do
                                                                                                    current <-
                                                                                                        withCurrentLifecycleCursor
                                                                                                            journal
                                                                                                            frame
                                                                                                            ProjectUp
                                                                                                            ( \phase cursor ->
                                                                                                                case phase of
                                                                                                                    Prepare -> sourcePhaseFailure "prepare"
                                                                                                                    Execute -> do
                                                                                                                        transitioned <-
                                                                                                                            withTeardownLifecycleCursor
                                                                                                                                cursor
                                                                                                                                (continue sourcePlan lifecycleContext journal)
                                                                                                                        pure (either sourceSessionFailure id transitioned)
                                                                                                                    Teardown ->
                                                                                                                        continue
                                                                                                                            sourcePlan
                                                                                                                            lifecycleContext
                                                                                                                            journal
                                                                                                                            cursor
                                                                                                            )
                                                                                                    pure (either sourceSessionFailure id current)
                                                                                                Execute -> sourceSeedFailure "execute"
                                                                                                Teardown -> sourceSeedFailure "teardown"
                                                                                    )
                                                                            pure (either sourceSessionFailure id opened)
                                                                        ) of
                                                                        Left failure -> pure (sourceContextFailure failure)
                                                                        Right action -> action
                                                                )
                                                        pure (either sourceContextFailure id admittedContext)
                                                    )
                                                )
                                        )
                                    )
                            )
                        )
                )
                ( \targetVerb targetRoot targetMode targetLease targetVerified targetBound targetBinding targetProfile ->
                    case validateReverseTargetEpochs
                        (brokerEpochWord (rootAuthorityEpoch targetRoot))
                        (brokerEpochWord (projectModeLeaseEpoch targetMode))
                        (recoveredProductionProfileEpoch targetProfile) of
                        Left failure -> pure (Left failure)
                        Right targetEpoch ->
                            either
                                (pure . planFailure)
                                id
                                ( withRecoveredProductionProjectPlanInputs
                                    targetProfile
                                    root
                                    finalizedSpec
                                    candidateConfig
                                    ( \targetSpec targetConfig targetDrafts ->
                                        either
                                            (pure . planFailure)
                                            id
                                            ( withRecoveredProductionProjectPlan
                                                targetProfile
                                                root
                                                targetVerified
                                                targetBound
                                                targetBinding
                                                targetConfig
                                                targetDrafts
                                                ( \targetPlan ->
                                                    case validateReverseTargetPlanEpoch targetEpoch (projectPlanProfileEpochKernel targetPlan) of
                                                        Left failure -> pure (Left failure)
                                                        Right () -> do
                                                            admittedContext <-
                                                                withValidatedLifecycleContext
                                                                    root
                                                                    store
                                                                    targetPlan
                                                                    binaryContext
                                                                    ( \lifecycleContext ->
                                                                        case withValidatedRootLifecycleContext
                                                                            lifecycleContext
                                                                            ( \_ _ targetCurrent frame _ -> do
                                                                                opened <-
                                                                                    withAcquisitionJournal
                                                                                        targetRoot
                                                                                        targetLease
                                                                                        targetBound
                                                                                        targetBinding
                                                                                        targetPlan
                                                                                        ( \journal -> do
                                                                                            cursor <-
                                                                                                withReverseRootTargetLifecycleCursorKernel
                                                                                                    acquisitionJournalAdmissionKernel
                                                                                                    journal
                                                                                                    frame
                                                                                                    targetVerb
                                                                                                    ( \teardownCursor -> do
                                                                                                        let reauthorize =
                                                                                                                ProjectAuthority.authorizeRootProject
                                                                                                                    targetRoot
                                                                                                                    targetVerb
                                                                                                                    targetVerified
                                                                                                                    targetBound
                                                                                                                    targetBinding
                                                                                                                    targetLease
                                                                                                                    targetPlan
                                                                                                                    journal
                                                                                                                    teardownCursor
                                                                                                                    lifecycleContext
                                                                                                                    project
                                                                                                        reserved <- reauthorize
                                                                                                        case reserved of
                                                                                                            Left failure ->
                                                                                                                pure
                                                                                                                    ( Left
                                                                                                                        ( Text.unpack
                                                                                                                            (Authority.authorityErrorMessage failure)
                                                                                                                        )
                                                                                                                    )
                                                                                                            Right authority ->
                                                                                                                sealReverseRootEntry
                                                                                                                    targetSpec
                                                                                                                    targetVerb
                                                                                                                    targetRoot
                                                                                                                    targetPlan
                                                                                                                    targetCurrent
                                                                                                                    lifecycleContext
                                                                                                                    journal
                                                                                                                    teardownCursor
                                                                                                                    authority
                                                                                                                    reauthorize
                                                                                                                    ( \entry ->
                                                                                                                        withRecoveredReverseEntrySessions hostConfig selfRef store entry $ use entry $ \settled -> do
                                                                                                                            checked <- withProtectedEntry store $ \session ->
                                                                                                                                Right
                                                                                                                                    <$> verifyAllSessionsClosed
                                                                                                                                        session
                                                                                                                                        (stablePlanSnapshotDigest (renderSnapshot targetPlan))
                                                                                                                            case checked of
                                                                                                                                Left failure -> pure (Left (Text.unpack (protectedErrorMessage failure)))
                                                                                                                                Right (Left failure) -> pure (Left (sessionErrorMessage failure))
                                                                                                                                Right (Right sessions) ->
                                                                                                                                    terminalizeRootReverseLifecycleEntryKernel
                                                                                                                                        store
                                                                                                                                        project
                                                                                                                                        targetLease
                                                                                                                                        sessions
                                                                                                                                        settled
                                                                                                                                        entry
                                                                                                                    )
                                                                                                    )
                                                                                            pure (either (Left . lifecycleErrorMessage) id cursor)
                                                                                        )
                                                                                pure (either (Left . lifecycleErrorMessage) id opened)
                                                                            ) of
                                                                            Left failure ->
                                                                                pure (Left (lifecycleContextErrorMessage failure))
                                                                            Right action -> action
                                                                    )
                                                            pure
                                                                ( either
                                                                    (Left . lifecycleContextErrorMessage)
                                                                    id
                                                                    admittedContext
                                                                )
                                                )
                                            )
                                    )
                                )
                )
        pure $ case admitted of
            Left SnapshotReverseRootTerminal -> Right ()
            Left (SnapshotVerificationError failure) -> Left ("lifecycle entry: " <> Text.unpack (modeErrorMessage failure))
            Left failure -> Left ("lifecycle entry: " <> show failure)
            Right result -> result
      where
        sourcePlanFailure =
            pure . sourceMismatch "reverse-root source plan" "exact recovered plan" . Text.pack . show

        sourceContextFailure =
            sourceMismatch "reverse-root source context" "valid root lifecycle context"
                . Text.pack
                . lifecycleContextErrorMessage
        sourceSessionFailure = Left . SnapshotVerificationError . ModeSessionFailure
        sourcePhaseFailure :: Text -> IO (Either SnapshotError value)
        sourcePhaseFailure = pure . sourceMismatch "reverse-root source phase" "teardown"
        sourceSeedFailure :: Text -> IO (Either SnapshotError value)
        sourceSeedFailure = pure . sourceMismatch "reverse-root source acquisition seed" "prepare"
        sourceMismatch field expected observed =
            Left (SnapshotVerificationError (ModeEvidenceMismatch field expected observed))

        planFailure failure =
            Left ("lifecycle entry: recovered target plan refused: " <> show failure)

{- | Install the root arm of the recursive-handoff runtime from a sealed entry.

The entry is the admitted root environment: its own invocation authority and
closed verb are what the runtime's identity is derived from, so no caller
selects a project, generation, verb, or key. A child entry has no root arm to
install — its runtime comes from the authenticated parent edge it was admitted
through, and is keyless by construction.

The broker and its matching scope evidence supply the installed verification
identity and the descriptive tag. Neither is retained: what escapes is a value
that can say who this frame is and that it is the one allowed to sign, and
nothing that lets it sign.
-}
withRootRecursiveHandoffRuntimeKernel ::
    LifecycleEntry scope planId frame brokerGeneration verb ->
    RootBroker scope brokerGeneration verb ->
    HandoffScope scope ->
    (RecursiveHandoffRuntime scope brokerGeneration verb -> IO (Either Text ())) ->
    IO (Either Text ())
withRootRecursiveHandoffRuntimeKernel entry broker scope use = case entry of
    RootUpLifecycleEntry root verb _ _ _ _ _ _ -> install root verb
    RootDownLifecycleEntry root verb _ _ _ _ _ _ _ -> install root verb
    RootDestroyLifecycleEntry root verb _ _ _ _ _ _ _ -> install root verb
  where
    install root verb =
        case rootRecursiveHandoffRuntimeKernel broker scope (rootBrokerRoute broker) root verb of
            Left failure -> pure (Left failure)
            Right runtime -> use runtime

{- | Admit the recursive catalog one reverse root entry stands on, then seal
that entry.

Construction is the same recursion the forward entry admits: the recovered
finalized specification, root invocation authority, recovered plan, its own
retained current frame, and the root-resident lifecycle context.  The reverse
entry retains the exact result so a prepared descent takes its canonical child
configuration from an admitted edge. Harness Destroy persists its admitted
manifest before opening a child journal. Only Down and Destroy have a reverse.
-}
sealReverseRootEntry ::
    (ProjectCfg cfg) =>
    FinalizedProjectSpec scope specDigest cfg ->
    ProjectVerb verb ->
    RootInvocationAuthority scope brokerGeneration verb ->
    ProjectPlan scope specDigest planId configId cfg ->
    CurrentFrame scope planId frame ->
    ValidatedLifecycleContext scope specDigest planId configId frame ->
    AcquisitionJournal scope planId brokerGeneration ->
    LifecycleCursor scope planId frame brokerGeneration verb TeardownPhase ->
    CommandAuthority scope planId frame brokerGeneration verb TeardownPhase ->
    IO
        ( Either
            Authority.AuthorityError
            (CommandAuthority scope planId frame brokerGeneration verb TeardownPhase)
        ) ->
    (LifecycleEntry scope planId frame brokerGeneration verb -> IO (Either String ())) ->
    IO (Either String ())
sealReverseRootEntry
    finalized
    verb
    root
    plan
    current
    lifecycleContext
    journal
    cursor
    authority
    reauthorize
    use =
        case verb of
            ProjectUp -> pure (Left "lifecycle entry: reverse target refuses Up")
            ProjectDown ->
                withReverseRootCatalog finalized root plan current lifecycleContext $ \catalog ->
                    use
                        ( RootDownLifecycleEntry
                            root
                            verb
                            plan
                            lifecycleContext
                            journal
                            cursor
                            authority
                            reauthorize
                            catalog
                        )
            ProjectDestroy ->
                withReverseRootCatalog finalized root plan current lifecycleContext $ \catalog ->
                    use
                        ( RootDestroyLifecycleEntry
                            root
                            verb
                            plan
                            lifecycleContext
                            journal
                            cursor
                            authority
                            reauthorize
                            catalog
                        )

{- | Admit the exact recursive catalog for one reverse root frame.

The producer is the same recursion the forward entry admits; only its fixed
result is rewrapped so the reverse entry's own @Either String ()@ escapes.
-}
withReverseRootCatalog ::
    (ProjectCfg cfg) =>
    FinalizedProjectSpec scope specDigest cfg ->
    RootInvocationAuthority scope brokerGeneration verb ->
    ProjectPlan scope specDigest planId configId cfg ->
    CurrentFrame scope planId frame ->
    ValidatedLifecycleContext scope specDigest planId configId frame ->
    ( forall catalogId.
      RootedPlanCatalog scope planId brokerGeneration catalogId ->
      IO (Either String ())
    ) ->
    IO (Either String ())
withReverseRootCatalog finalized root plan current lifecycleContext use = do
    cataloged <-
        withRootedPlanCatalogKernel
            finalized
            root
            plan
            current
            lifecycleContext
            (fmap (either (Left . Text.pack) Right) . use)
    pure (either (Left . Text.unpack) Right cataloged)

-- Called only inside the Production reverse entry's held run-liveness extent,
-- before its callback can open a new rooted frame journal.
withRecoveredReverseEntrySessions ::
    forall scope planId frame brokerGeneration verb.
    HostConfig ->
    SelfRef ->
    ProtectedStore ->
    LifecycleEntry scope planId frame brokerGeneration verb ->
    IO (Either String ()) ->
    IO (Either String ())
withRecoveredReverseEntrySessions hostConfig selfRef store entry continue = case entry of
    RootUpLifecycleEntry{} -> pure (Left "lifecycle entry: reverse recovery refuses Up")
    RootDownLifecycleEntry root _ plan _ _ _ _ _ catalog -> recover root plan catalog
    RootDestroyLifecycleEntry root _ plan _ _ _ _ _ catalog -> recover root plan catalog
  where
    recover ::
        forall targetVerb catalogId specDigest configId cfg.
        RootInvocationAuthority scope brokerGeneration targetVerb ->
        ProjectPlan scope specDigest planId configId cfg ->
        RootedPlanCatalog scope planId brokerGeneration catalogId ->
        IO (Either String ())
    recover root plan catalog = do
        let digests =
                stablePlanSnapshotDigest (renderSnapshot plan)
                    : withRootedPlanCatalogEntriesKernel
                        catalog
                        ( \childPlan _ _ _ _ _ _ _ _ _ _ ->
                            stablePlanSnapshotDigest (renderSnapshot childPlan)
                        )
        result <- runExceptT $ do
            earlier <- ExceptT $
                fmap (either (Left . protectedErrorMessage) Right) $
                    withProtectedEntry store $ \protected ->
                        Right <$> preflightLegacyRootedRetryCatalogKernel protected root catalog
            ExceptT (pure earlier)
            observed <- lift (observeUnresolvedRecovery root plan catalog)
            ExceptT (preflightPlans root observed digests)
            mapM_ (ExceptT . recoverPlan root) digests
        case result of
            Left failure -> pure (Left (Text.unpack failure))
            Right () -> continue

    -- Before the preflight, ask each unresolved operation's declared observer,
    -- in that operation's own frame, whether its effect landed. The root frame's
    -- observer runs here; a descended frame's runs as a shipped act along the
    -- catalog's own route under the catalog's canonical child config. Only an
    -- answer admitted against the row's exact version and attempt is kept; a
    -- lost, malformed or foreign answer leaves the operation unresolved.
    observeUnresolvedRecovery ::
        forall targetVerb catalogId specDigest configId cfg.
        RootInvocationAuthority scope brokerGeneration targetVerb ->
        ProjectPlan scope specDigest planId configId cfg ->
        RootedPlanCatalog scope planId brokerGeneration catalogId ->
        IO [((Text, Text), Text)]
    observeUnresolvedRecovery root plan catalog = do
        local <- observePlan root plan (lifecycleEntryFrameName entry) observeLocally
        -- A descended frame is reached along its composed route from the root
        -- frame, through every frame above it, not along its one parent edge.
        shipped <- case rootedPlanCatalogChildRoutesKernel catalog of
            Left _ -> pure []
            Right routes ->
                sequence
                    ( withRootedPlanCatalogEntriesKernel catalog $ \childPlan _ _ _ child@(ChildFrameId childName) _ _ payload _ _ _ ->
                        case lookup child routes of
                            Just route -> observePlan root childPlan childName (observeShipped childPlan route payload)
                            Nothing -> pure []
                    )
        pure (local <> concat shipped)

    observePlan ::
        forall targetVerb planSpec planIdentity planConfig planCfg.
        RootInvocationAuthority scope brokerGeneration targetVerb ->
        ProjectPlan scope planSpec planIdentity planConfig planCfg ->
        Text ->
        (Text -> Text -> Step -> RecoveryObserver -> Word64 -> Word64 -> IO (Either Text RootedWire.RootedRecoveryResult)) ->
        IO [((Text, Text), Text)]
    observePlan root targetPlan frameName observeOne = do
        let digest = stablePlanSnapshotDigest (renderSnapshot targetPlan)
        rows <- unresolvedRows root digest
        answers <- traverse (observeRow root targetPlan frameName observeOne digest) rows
        pure (concat answers)

    observeRow ::
        forall targetVerb planSpec planIdentity planConfig planCfg.
        RootInvocationAuthority scope brokerGeneration targetVerb ->
        ProjectPlan scope planSpec planIdentity planConfig planCfg ->
        Text ->
        (Text -> Text -> Step -> RecoveryObserver -> Word64 -> Word64 -> IO (Either Text RootedWire.RootedRecoveryResult)) ->
        Text ->
        UnresolvedOperation ->
        IO [((Text, Text), Text)]
    observeRow root targetPlan frameName observeOne digest row = do
        let (_, _, operation, _, version, _) = unresolvedOperationFields row
        case (plannedRecoveryObserverKernel targetPlan operation, unresolvedOperationAttempt row) of
            (Just (stepFrameName, step, observer), Just attempt)
                | stepFrameName == frameName && version > 0 && attempt > 0 -> do
                    answered <- observeOne frameName operation step observer version attempt
                    case answered of
                        Left _ -> pure []
                        Right answer -> do
                            -- Settle under a fresh protected entry and the current broker;
                            -- the settlement rechecks the exact row the answer was about.
                            settled <- settleObserved root row attempt answer
                            pure $ case settled of
                                Right () -> []
                                Left failure -> [((digest, operation), describeRecoveryResult answer <> " (" <> failure <> ")")]
            _ -> pure []

    unresolvedRows :: forall targetVerb. RootInvocationAuthority scope brokerGeneration targetVerb -> Text -> IO [UnresolvedOperation]
    unresolvedRows root digest = do
        entered <- withProtectedEntry store $ \session -> do
            epoch <- validateAllocatedBrokerEpochKernel session (rootAuthorityEpoch root)
            case epoch of
                Left _ -> pure (Right [])
                Right _ -> Right . either (const []) id <$> findUnresolvedSessionOperations session digest
        pure (either (const []) id entered)

    settleObserved ::
        forall targetVerb.
        RootInvocationAuthority scope brokerGeneration targetVerb ->
        UnresolvedOperation ->
        Word64 ->
        RootedWire.RootedRecoveryResult ->
        IO (Either Text ())
    settleObserved root row attempt answer = do
        entered <- withProtectedEntry store $ \session -> do
            epoch <- validateAllocatedBrokerEpochKernel session (rootAuthorityEpoch root)
            case epoch of
                Left failure -> pure (Right (Left (Authority.authorityErrorMessage failure)))
                Right () ->
                    Right . either (Left . Text.pack . sessionErrorMessage) Right
                        <$> recordRecoveryObservation session row attempt (recoveryVerdict answer)
        pure (either (Left . protectedErrorMessage) id entered)

    recoveryVerdict answer = case answer of
        RootedWire.RootedRecoveryAbsent -> RecoveryVerdictAbsent
        RootedWire.RootedRecoveryPresent identity -> RecoveryVerdictPresent identity
        RootedWire.RootedRecoveryForeign identity -> RecoveryVerdictForeign identity
        RootedWire.RootedRecoveryInconclusive reason -> RecoveryVerdictInconclusive reason

    observeLocally _frame operation step observer version attempt = do
        attemptedObservation <- try (observeStepRecovery step) :: IO (Either SomeException (Maybe BoundRecoveryObservation))
        pure $ case attemptedObservation of
            Right (Just bound) ->
                RootedWire.admitRootedRecoveryObservationKernel
                    operation
                    version
                    attempt
                    (recoveryObserverIdentity observer)
                    (recoveryObserverRevision observer)
                    ( RootedWire.RootedRecoveryObservation
                        operation
                        version
                        attempt
                        (recoveryObserverIdentity observer)
                        (recoveryObserverRevision observer)
                        (rootedRecoveryResult (boundRecoveryObservationResult bound))
                    )
            Right Nothing -> Left "the step declares no recovery observer"
            Left failure -> Left (Text.pack (displayException failure))

    observeShipped ::
        forall planSpec planIdentity planConfig planCfg.
        ProjectPlan scope planSpec planIdentity planConfig planCfg ->
        LiftContext ->
        ByteString.ByteString ->
        Text ->
        Text ->
        Step ->
        RecoveryObserver ->
        Word64 ->
        Word64 ->
        IO (Either Text RootedWire.RootedRecoveryResult)
    observeShipped childPlan route payload frameName operation _step observer version attempt = do
        let request =
                RootedWire.RecoveryObservationRequest
                    (projectPlanProfileNameKernel childPlan)
                    (projectPlanProfileEpochKernel childPlan)
                    (projectPlanProfileProjectNameKernel childPlan)
                    (projectPlanProfileStoreIdentityKernel childPlan)
                    (stablePlanSnapshotDigest (renderSnapshot childPlan))
                    frameName
                    operation
                    version
                    attempt
                    (recoveryObserverIdentity observer)
                    (recoveryObserverRevision observer)
                    payload
        case RootedWire.renderRecoveryObservationRequestKernel request of
            Left failure -> pure (Left failure)
            Right wire -> do
                crossed <- try (withFrameChildTransaction hostConfig selfRef route wire) :: IO (Either SomeException (Either Text ByteString.ByteString))
                pure $ case crossed of
                    Left failure -> Left (Text.pack (displayException failure))
                    Right (Left failure) -> Left failure
                    Right (Right answer) ->
                        RootedWire.readRootedRecoveryObservationKernel answer
                            >>= RootedWire.admitRootedRecoveryObservationKernel operation version attempt (recoveryObserverIdentity observer) (recoveryObserverRevision observer)

    rootedRecoveryResult result = case result of
        RecoveryEffectAbsent -> RootedWire.RootedRecoveryAbsent
        RecoveryEffectPresent identity -> RootedWire.RootedRecoveryPresent identity
        RecoveryEffectForeign identity -> RootedWire.RootedRecoveryForeign identity
        RecoveryInconclusive reason -> RootedWire.RootedRecoveryInconclusive reason

    describeRecoveryResult answer = case answer of
        RootedWire.RootedRecoveryAbsent -> "its effect absent"
        RootedWire.RootedRecoveryPresent identity -> "its effect present as " <> identity
        RootedWire.RootedRecoveryForeign identity -> "a foreign effect " <> identity
        RootedWire.RootedRecoveryInconclusive reason -> "no conclusion: " <> reason

    -- Check the whole recursive catalog before fencing any one frame. A later
    -- unknown child must not leave earlier frames partially recovered.
    preflightPlans :: forall targetVerb. RootInvocationAuthority scope brokerGeneration targetVerb -> [((Text, Text), Text)] -> [Text] -> IO (Either Text ())
    preflightPlans root observed digests = do
        entered <- withProtectedEntry store $ \session -> do
            outcome <- runExceptT $ do
                ExceptT $
                    fmap (either (Left . Authority.authorityErrorMessage) Right) $
                        validateAllocatedBrokerEpochKernel session (rootAuthorityEpoch root)
                mapM_ (\digest -> ExceptT (fmap (either (Left . Text.pack . describeUnresolvedRefusal digest observed) Right) (verifyNoUnknownSessionOperations session digest))) digests
            pure (Right outcome)
        pure $ either (Left . protectedErrorMessage) id entered

    recoverPlan :: forall targetVerb. RootInvocationAuthority scope brokerGeneration targetVerb -> Text -> IO (Either Text ())
    recoverPlan root digest = do
        entered <- withProtectedEntry store $ \session -> do
            outcome <- runExceptT $ do
                ExceptT $
                    fmap (either (Left . Authority.authorityErrorMessage) Right) $
                        validateAllocatedBrokerEpochKernel session (rootAuthorityEpoch root)
                manifest <-
                    ExceptT $
                        fmap (either (Left . Text.pack . sessionErrorMessage) Right) $
                            verifySessionManifest session digest
                if any manifestSessionIsOpen (manifestSessions manifest)
                    then do
                        permit <-
                            ExceptT $
                                fmap (either (Left . Text.pack . sessionErrorMessage) Right) $
                                    openProjectJournal session digest
                        fenced <-
                            ExceptT $
                                fmap (either (Left . Text.pack . sessionErrorMessage) Right) $
                                    fenceOldPermits session permit
                        (interpreted, _) <-
                            ExceptT $
                                fmap (either (Left . Text.pack . sessionErrorMessage) Right) $
                                    interpretRecordedSessions session (rootAuthorityEpoch root) manifest fenced permit
                        _ <-
                            ExceptT $
                                fmap (either (Left . Text.pack . sessionErrorMessage) Right) $
                                    admitCurrentBroker session (rootAuthorityEpoch root) manifest fenced interpreted
                        pure ()
                    else pure ()
            pure (Right outcome)
        pure $ either (Left . protectedErrorMessage) id entered

{- | Prepare a descent only from a sealed root Down or Destroy entry.

The original work is returned unchanged on refusal. The entry's exact replay
action remains inseparable from its retained Teardown authority.
-}
withPreparedRootReverseDescentKernel ::
    forall scope planId rootFrame brokerGeneration verb parentFrame childFrame result.
    LifecycleEntry scope planId rootFrame brokerGeneration verb ->
    DescentWork scope planId parentFrame childFrame verb ->
    ( forall descentId.
      ReverseDescent () scope planId parentFrame childFrame brokerGeneration verb descentId ->
      IO result
    ) ->
    IO (Either (TeardownError, DescentWork scope planId parentFrame childFrame verb) result)
withPreparedRootReverseDescentKernel entry descent use =
    case entry of
        RootUpLifecycleEntry{} -> refused
        RootDownLifecycleEntry root verb plan lifecycleContext journal cursor authority reauthorize catalog ->
            prepare root verb plan catalog lifecycleContext journal cursor authority reauthorize descent use
        RootDestroyLifecycleEntry root verb plan lifecycleContext journal cursor authority reauthorize catalog ->
            prepare root verb plan catalog lifecycleContext journal cursor authority reauthorize descent use
  where
    prepare ::
        RootInvocationAuthority admittedScope admittedBroker admittedVerb ->
        ProjectVerb admittedVerb ->
        ProjectPlan admittedScope specDigest admittedPlanId configId admittedCfg ->
        RootedPlanCatalog admittedScope admittedPlanId admittedBroker catalogId ->
        ValidatedLifecycleContext admittedScope specDigest admittedPlanId configId admittedRootFrame ->
        AcquisitionJournal admittedScope admittedPlanId admittedBroker ->
        LifecycleCursor admittedScope admittedPlanId admittedRootFrame admittedBroker admittedVerb TeardownPhase ->
        CommandAuthority admittedScope admittedPlanId admittedRootFrame admittedBroker admittedVerb TeardownPhase ->
        IO
            ( Either
                Authority.AuthorityError
                (CommandAuthority admittedScope admittedPlanId admittedRootFrame admittedBroker admittedVerb TeardownPhase)
            ) ->
        DescentWork admittedScope admittedPlanId admittedParent admittedChild admittedVerb ->
        ( forall descentId.
          ReverseDescent
            ()
            admittedScope
            admittedPlanId
            admittedParent
            admittedChild
            admittedBroker
            admittedVerb
            descentId ->
          IO admittedResult
        ) ->
        IO
            ( Either
                (TeardownError, DescentWork admittedScope admittedPlanId admittedParent admittedChild admittedVerb)
                admittedResult
            )
    prepare root verb plan catalog lifecycleContext journal cursor authority reauthorize work deliver =
        withPreparedReverseDescentKernel
            acquisitionJournalAdmissionKernel
            root
            verb
            plan
            catalog
            lifecycleContext
            journal
            cursor
            authority
            reauthorize
            work
            deliver
    refused :: IO (Either (TeardownError, DescentWork scope planId parentFrame childFrame verb) result)
    refused =
        pure
            ( Left
                ( TeardownReverseDescentRefused "only a root Down or Destroy entry can prepare descent"
                , descent
                )
            )

{- | Prepare one failed-Up cleanup descent without entering a reverse
lifecycle phase. The narrow failure authority is required at this wrapper;
the retained Up cursor and command remain at Execute throughout preparation.
-}
withPreparedFailedUpReverseDescentKernel ::
    LifecycleEntry scope planId rootFrame brokerGeneration VerbUp ->
    FailedUpUnwindAuthority scope planId brokerGeneration catalogId ->
    DescentWork scope planId parentFrame childFrame VerbUp ->
    ( forall descentId.
      ReverseDescent () scope planId parentFrame childFrame brokerGeneration VerbUp descentId ->
      IO result
    ) ->
    IO (Either (TeardownError, DescentWork scope planId parentFrame childFrame VerbUp) result)
withPreparedFailedUpReverseDescentKernel entry failedAuthority descent use =
    case entry of
        RootUpLifecycleEntry root verb plan lifecycleContext journal cursor authority catalog
            | failedUpUnwindCatalogIdentity failedAuthority /= rootedPlanCatalogRecordIdentityKernel catalog ->
                pure (Left (TeardownReverseDescentRefused "the failure authority names another catalog", descent))
            | otherwise ->
                withPreparedReverseDescentKernel
                    acquisitionJournalAdmissionKernel
                    root
                    verb
                    plan
                    catalog
                    lifecycleContext
                    journal
                    cursor
                    authority
                    (reauthorizeFailedUp root plan lifecycleContext authority)
                    descent
                    use

-- Re-read the exact one-shot Execute reservation without trying to reserve it again.
reauthorizeFailedUp ::
    RootInvocationAuthority scope brokerGeneration VerbUp ->
    ProjectPlan scope specDigest planId configId cfg ->
    ValidatedLifecycleContext scope specDigest planId configId frame ->
    CommandAuthority scope planId frame brokerGeneration VerbUp ExecutePhase ->
    IO (Either Authority.AuthorityError (CommandAuthority scope planId frame brokerGeneration VerbUp ExecutePhase))
reauthorizeFailedUp root plan lifecycleContext authority =
    case withValidatedRootLifecycleContext lifecycleContext (\_ store _ _ _ -> check store) of
        Left failure -> pure (Left (Authority.AuthorityMalformedBinding (Text.pack (lifecycleContextErrorMessage failure))))
        Right action -> action
  where
    identity =
        AuthorityKernel.reservationIdentity
            (AuthorityKernel.CommandProjectName (Authority.rootAuthorityProjectName root))
            (AuthorityKernel.CommandStoreIdentity (rootAuthorityStoreIdentity root))
            (AuthorityKernel.CommandPlanDigest (stablePlanSnapshotDigest (renderSnapshot plan)))
            (AuthorityKernel.CommandFrameName (AuthorityKernel.commandAuthorityFrame authority))
            (rootAuthorityEpoch root)
            ProjectUp
            Execute
    check store = case AuthorityKernel.invocationKey identity of
        Left failure -> pure (Left failure)
        Right key -> do
            observed <- withProtectedEntry store (\session -> readProtectedRecord session key)
            pure $ case observed of
                Left failure -> Left (Authority.AuthorityStoreFailure failure)
                Right (Just record)
                    | protectedRecordBytes record == identity
                    , recordVersionWord (protectedRecordVersion record) == 1 ->
                        Right authority
                Right _ -> Left (Authority.AuthorityReservationConflict (invocationIdText (commandAuthorityInvocation authority)))

{- | Derive failed-Up cleanup authority only from a sealed root Up entry.

The catalog identity remains existential under the continuation. A child entry
or a reverse root cannot be reinterpreted as failed forward authority.
-}
withFailedUpUnwindAuthorityForEntryKernel ::
    LifecycleEntry scope planId rootFrame brokerGeneration VerbUp ->
    RootedFrameSession scope planId brokerGeneration sessionCatalogId failedFrame sessionId VerbUp ->
    ByteString.ByteString ->
    ByteString.ByteString ->
    [Text] ->
    [Text] ->
    ( forall catalogId.
      FailedUpUnwindAuthority scope planId brokerGeneration catalogId ->
      result
    ) ->
    Either Text result
withFailedUpUnwindAuthorityForEntryKernel entry failed report binding reached unresolved use =
    case entry of
        RootUpLifecycleEntry root _ _ _ _ _ _ catalog ->
            withFailedUpUnwindAuthorityKernel root catalog failed report binding reached unresolved use

{- | Open only the failed-Up cleanup forest authorized for this sealed root
entry. The forest retains VerbUp and therefore cannot enter Destroy closure.
-}
withFailedUpTeardownForestForEntryKernel ::
    LifecycleEntry scope planId rootFrame brokerGeneration VerbUp ->
    FailedUpUnwindAuthority scope planId brokerGeneration catalogId ->
    (TeardownForest scope planId rootFrame VerbUp -> result) ->
    Either Text result
withFailedUpTeardownForestForEntryKernel entry authority use =
    case entry of
        RootUpLifecycleEntry _ _ plan lifecycleContext _ _ _ catalog
            | failedUpUnwindCatalogIdentity authority /= rootedPlanCatalogRecordIdentityKernel catalog ->
                Left "the failure authority names another catalog"
            | otherwise ->
                case withValidatedRootLifecycleContext lifecycleContext $ \_ _ current _ _ ->
                    withFailedUpCleanupOperationsKernel authority $ \operations -> do
                        projection <- failedUpTeardownPlanKernel plan current operations
                        forest <- openTeardownForest projection
                        pure (use forest) of
                    Left failure -> Left (Text.pack (lifecycleContextErrorMessage failure))
                    Right result -> either (Left . Text.pack . teardownErrorMessage) Right result

{- | Interpret exactly one admitted root @project up@ leaf.

The retained lifecycle context supplies the only store. Chain success advances
the cursor to Teardown. A controlled failure or unexpected exception remains
at Execute and is recovered by the reverse entry's exact Execute-to-Teardown
bridge.
-}
runRootProjectUpLifecycleEntry ::
    HostConfig ->
    SelfRef ->
    HandoffScope scope ->
    IO (Either String ProjectSigningKey) ->
    IO (Either String ActivationSigningKey) ->
    (PreparedGate -> LocalWork scope planId frame VerbUp -> IO TeardownOutcome) ->
    LifecycleEntry scope planId frame brokerGeneration VerbUp ->
    IO (Either String ())
runRootProjectUpLifecycleEntry
    cfg
    self
    scope
    loadSigningKey
    loadActivationSigningKey
    runFailedLocal
    entry@(RootUpLifecycleEntry rootAuthority verb plan lifecycleContext journal cursor authority catalog) =
        case withValidatedRootLifecycleContext
            lifecycleContext
            (\_root store _current _frame _validated -> run store) of
            Left failure -> pure (Left (lifecycleContextErrorMessage failure))
            Right interpreted -> interpreted
      where
        run store = do
            attempted <-
                try (runRootForwardCoordinator cfg self scope loadSigningKey loadActivationSigningKey runFailedLocal entry rootAuthority verb store plan catalog journal authority cursor) ::
                    IO (Either SomeException (Either (String, [Text], [Text]) ()))
            case attempted of
                -- A failed Up retains its consumed Execute reservation.  That
                -- makes a same-verb replay refuse, while the reverse entry's
                -- exact Execute-to-Teardown bridge remains the only continuation.
                Right (Left (failure, _reached, _unresolved)) -> pure (Left failure)
                Left exception ->
                    pure $ case fromException exception of
                        Just (SafetyRefusal reason) ->
                            Left (safetyRefusalMarker ++ " " ++ reason)
                        Nothing -> Left (displayException exception)
                Right (Right ()) -> do
                    transitioned <-
                        withTeardownLifecycleCursor cursor (const (pure ()))
                    pure (either (Left . lifecycleErrorMessage) Right transitioned)

{- | Drive one sealed root Down or Destroy entry through the shared rooted
reverse protocol. Root-local work is supplied only as already classified
'LocalWork'; every descent is prepared from the same root command, launched
through its exact catalog edge, and rejoins only as 'SubtreeSettled'.
-}
runRootProjectReverseLifecycleEntry ::
    forall scope planId rootFrame brokerGeneration verb.
    HostConfig ->
    SelfRef ->
    HandoffScope scope ->
    IO (Either String ProjectSigningKey) ->
    LifecycleEntry scope planId rootFrame brokerGeneration verb ->
    (forall specDigest configId cfg. ProjectPlan scope specDigest planId configId cfg -> PreparedGate -> LocalWork scope planId rootFrame verb -> IO TeardownOutcome) ->
    (SubtreeSettled scope planId rootFrame verb -> IO (Either String ())) ->
    IO (Either String ())
runRootProjectReverseLifecycleEntry = runRootProjectReverseLifecycleEntryWithReach (\_ _ -> Nothing)

{- | An owning adapter may request a prepared reachability call. The driver
opens it only at the root forest's pre-descent offer and journals it separately
from the provider's later release.
-}
runRootProjectReverseLifecycleEntryWithReach ::
    forall scope planId rootFrame brokerGeneration verb.
    (forall specDigest configId cfg. ProjectPlan scope specDigest planId configId cfg -> PreDescentStep scope planId rootFrame verb -> Maybe (PreparedGate -> IO TeardownOutcome)) ->
    HostConfig ->
    SelfRef ->
    HandoffScope scope ->
    IO (Either String ProjectSigningKey) ->
    LifecycleEntry scope planId rootFrame brokerGeneration verb ->
    (forall specDigest configId cfg. ProjectPlan scope specDigest planId configId cfg -> PreparedGate -> LocalWork scope planId rootFrame verb -> IO TeardownOutcome) ->
    (SubtreeSettled scope planId rootFrame verb -> IO (Either String ())) ->
    IO (Either String ())
runRootProjectReverseLifecycleEntryWithReach prepareReach cfg self scope loadSigningKey entry runLocal terminalize =
    case entry of
        RootDownLifecycleEntry root verb plan lifecycleContext _ cursor _ reauthorize catalog ->
            run root verb plan lifecycleContext cursor reauthorize catalog
        RootDestroyLifecycleEntry root verb plan lifecycleContext _ cursor _ reauthorize catalog ->
            run root verb plan lifecycleContext cursor reauthorize catalog
        RootUpLifecycleEntry{} -> refused "root Up"
  where
    run ::
        forall specDigest configId cfg catalogId.
        RootInvocationAuthority scope brokerGeneration verb ->
        ProjectVerb verb ->
        ProjectPlan scope specDigest planId configId cfg ->
        ValidatedLifecycleContext scope specDigest planId configId rootFrame ->
        LifecycleCursor scope planId rootFrame brokerGeneration verb TeardownPhase ->
        IO (Either Authority.AuthorityError (CommandAuthority scope planId rootFrame brokerGeneration verb TeardownPhase)) ->
        RootedPlanCatalog scope planId brokerGeneration catalogId ->
        IO (Either String ())
    run root verb plan lifecycleContext cursor reauthorize catalog =
        case withValidatedRootLifecycleContext lifecycleContext $ \_ store current _ _ -> do
            signing <- loadSigningKey
            case signing of
                Left failure -> pure (Left (Text.pack failure))
                Right signingKey -> do
                    brokered <- withRootBroker scope store signingKey root $ \broker ->
                        withRootRecursiveHandoffRuntimeKernel entry broker scope $ \runtime -> do
                            let projection = teardownPlan plan current verb
                            case openTeardownForest projection of
                                Left failure -> pure (Left (Text.pack (teardownErrorMessage failure)))
                                Right forest -> do
                                    descentFailures <- newIORef []
                                    driven <-
                                        driveTeardownForest
                                            forest
                                            ( \pre -> do
                                                outcome <- runReach store pre
                                                case outcome of
                                                    TeardownFailed detail ->
                                                        modifyIORef' descentFailures (<> [preDescentStepKey pre <> ": " <> Text.pack detail])
                                                    _ -> pure ()
                                                pure outcome
                                            )
                                            ( \_ local -> do
                                                outcome <- runPreparedRootLocal store local
                                                case outcome of
                                                    TeardownFailed detail ->
                                                        modifyIORef'
                                                            descentFailures
                                                            (<> [localWorkKey local <> ": " <> Text.pack detail])
                                                    _ -> pure ()
                                                pure outcome
                                            )
                                            ( \_ descent -> do
                                                outcome <- launch store broker runtime descent
                                                case outcome of
                                                    Left failure -> modifyIORef' descentFailures (<> [failure])
                                                    Right _ -> pure ()
                                                pure outcome
                                            )
                                            (\_ _ -> pure ())
                                    case driven of
                                        Left outstanding -> do
                                            failures <- readIORef descentFailures
                                            pure (Left ("reverse lifecycle left unsettled work: " <> Text.intercalate ", " outstanding <> if null failures then "" else "; " <> Text.intercalate "; " failures))
                                        Right completed -> case verifySubtreeSettled projection completed of
                                            Left failure -> pure (Left (Text.pack (teardownErrorMessage failure)))
                                            Right settled -> fmap (either (Left . Text.pack) Right) (terminalize settled)
                    pure $ case brokered of
                        Left failure -> Left (Text.pack (handoffErrorMessage failure))
                        Right result -> result of
            Left failure -> pure (Left (lifecycleContextErrorMessage failure))
            Right action -> fmap (either (Left . Text.unpack) Right) action
      where
        runReach :: ProtectedStore -> PreDescentStep scope planId rootFrame verb -> IO TeardownOutcome
        runReach store pre = case prepareRootWslProviderReach cfg store plan pre of
            Just perform -> journalReach store pre perform
            Nothing -> case prepareReach plan pre of
                Nothing -> runPreDescentReachability cfg pre
                Just perform -> journalReach store pre perform

        journalReach :: ProtectedStore -> PreDescentStep scope planId rootFrame verb -> (PreparedGate -> IO TeardownOutcome) -> IO TeardownOutcome
        journalReach store pre perform = do
            admitted <- reauthorize
            case admitted of
                Left failure -> pure (TeardownFailed (Text.unpack (Authority.authorityErrorMessage failure)))
                Right authority ->
                    runPreparedRootJournal
                        store
                        root
                        plan
                        (\protected -> withLifecycleTeardownPrepareEntry protected authority cursor (lifecycleCursorFrame cursor))
                        (\protected sessionName -> recordRootReachSessionKernel protected root plan authority cursor pre sessionName)
                        (lifecycleCursorFrame cursor)
                        (preDescentStepJournalKey pre)
                        ReachFrame
                        perform

        runPreparedRootLocal :: ProtectedStore -> LocalWork scope planId rootFrame verb -> IO TeardownOutcome
        runPreparedRootLocal store local = do
            admitted <- reauthorize
            case admitted of
                Left failure -> pure (TeardownFailed (Text.unpack (Authority.authorityErrorMessage failure)))
                Right authority -> do
                    prior <- withProtectedEntry store $ \protected ->
                        Right <$> readRootReverseOutcomeKernel protected root plan authority cursor local
                    case prior of
                        Left failure -> pure (TeardownFailed (Text.unpack (protectedErrorMessage failure)))
                        Right (Left failure) -> pure (TeardownFailed (sessionErrorMessage failure))
                        Right (Right (Just ("released", _))) -> pure TeardownReleased
                        Right (Right (Just ("foreign", detail))) -> pure (TeardownForeignRetained (Text.unpack detail))
                        Right (Right (Just ("refused", detail))) -> pure (TeardownRefused (Text.unpack detail))
                        Right (Right (Just _)) -> pure (TeardownFailed "recorded root outcome is invalid")
                        Right (Right Nothing) ->
                            runPreparedRootJournal
                                store
                                root
                                plan
                                (\protected -> withLifecycleTeardownPrepareEntry protected authority cursor (lifecycleCursorFrame cursor))
                                (\protected sessionName -> recordRootReverseSessionKernel protected root plan authority cursor local sessionName)
                                (lifecycleCursorFrame cursor)
                                (localWorkKey local)
                                (localWorkAction local)
                                ( maybe
                                    (\gate -> runLocal plan gate local)
                                    id
                                    (prepareRootWslProviderRelease cfg store plan (lifecycleCursorFrame cursor) (localWorkKey local) (localWorkAction local))
                                )

        launch ::
            forall parentFrame childFrame.
            ProtectedStore ->
            RootBroker scope brokerGeneration verb ->
            RecursiveHandoffRuntime scope brokerGeneration verb ->
            DescentWork scope planId parentFrame childFrame verb ->
            IO (Either Text (SubtreeSettled scope planId childFrame verb))
        launch store broker runtime descent = do
            settledRef <- newIORef Nothing
            prepared <- withPreparedRootReverseDescentKernel entry descent $ \reverseDescent -> do
                rehydrated <-
                    withRehydratedSettledReverseDescentKernel
                        reverseDescent
                        (\settled -> writeIORef settledRef (Just settled) >> pure (Right ()))
                case rehydrated of
                    Left (failure, _) -> pure (Left (Text.pack (teardownErrorMessage failure)))
                    Right (Left failure) -> pure (Left failure)
                    Right (Right True) -> pure (Right ())
                    Right (Right False) ->
                        withRootOpenedDirectFrameSessionKernel
                            runtime
                            catalog
                            store
                            verb
                            (descentWorkChildFrame descent)
                            ( \session -> do
                                served <-
                                    withPreparedRootReverseFrameServiceKernel
                                        store
                                        (brokerEpochWord (rootAuthorityEpoch root))
                                        runtime
                                        root
                                        catalog
                                        broker
                                        reverseDescent
                                        session
                                        nestedPreDescentRefusal
                                        (launch store broker runtime)
                                        (\settled -> writeIORef settledRef (Just settled) >> pure (Right ()))
                                        (canonicalPlanClusterHostedKernel (projectPlanCanonicalSnapshotKernel plan))
                                        ( \retainOffer service ->
                                            withPreparedReverseAdmissionsKernel reverseDescent $ \admitEdge admitRecovery -> do
                                                linked <- rootReverseBrokerLink broker scope admitEdge admitRecovery retainOffer service
                                                case linked of
                                                    Left failure -> pure (Left (Text.pack (relayErrorMessage failure)))
                                                    Right link ->
                                                        withReverseDescentLiftContextKernel reverseDescent $ \liftContext ->
                                                            withPreparedReverseLifecycleChildProcess
                                                                cfg
                                                                link
                                                                1
                                                                (targetBinaryFor self liftContext)
                                                                reverseDescent
                                        )
                                pure $ case served of
                                    Left failure -> Left (Text.pack (teardownErrorMessage failure))
                                    Right result -> result
                            )
            case prepared of
                Left (failure, _) -> pure (Left (Text.pack (teardownErrorMessage failure)))
                Right (Left failure) -> pure (Left failure)
                Right (Right ()) -> do
                    settled <- readIORef settledRef
                    pure $ maybe (Left "reverse child returned without verified subtree settlement") Right settled

    refused owner = pure (Left ("reverse lifecycle: " ++ owner ++ " is not a root reverse entry"))

prepareRootWslProviderReach ::
    HostConfig ->
    ProtectedStore ->
    ProjectPlan scope specDigest planId configId cfg ->
    PreDescentStep scope planId frame verb ->
    Maybe (PreparedGate -> IO TeardownOutcome)
prepareRootWslProviderReach cfg store plan step =
    prepareRootWslProvider cfg store plan (preDescentStepFrame step) (preDescentStepKey step) (preDescentStepJournalKey step) False $
        \backend generation gate ->
            runRetainedWsl2ProviderReach
                ProviderStartProjectionAuthority
                backend
                generation
                step
                gate
                (reacquireCurrentUserWslProviderWall ProviderStartProjectionAuthority)

prepareRootWslProviderRelease ::
    HostConfig ->
    ProtectedStore ->
    ProjectPlan scope specDigest planId configId cfg ->
    Text ->
    Text ->
    TeardownAction ->
    Maybe (PreparedGate -> IO TeardownOutcome)
prepareRootWslProviderRelease cfg store plan frame operation action = case action of
    StopFrame -> prepareRootWslProvider cfg store plan frame operation operation False (runRetainedWsl2ProviderStop ProviderStartProjectionAuthority)
    DeleteFrame -> prepareRootWslProvider cfg store plan frame operation operation True (runRetainedWsl2ProviderDelete ProviderStartProjectionAuthority)
    _ -> Nothing

{- | Select the WSL row from the admitted root plan. The protected resource
record supplies the generation and the new journal gate authorizes the effect.
-}
prepareRootWslProvider ::
    HostConfig ->
    ProtectedStore ->
    ProjectPlan scope specDigest planId configId cfg ->
    Text ->
    Text ->
    Text ->
    Bool ->
    (forall backendId. StrongProviderBackend backendId -> RetainedProviderGeneration -> PreparedGate -> IO (Either ReconcileError ())) ->
    Maybe (PreparedGate -> IO TeardownOutcome)
prepareRootWslProvider cfg store plan frame operation journalKey deleting transact = do
    node <- find matches (forward plan)
    (identity, description) <- either (const Nothing) Just $ do
        (identity, _) <- plannedRootProbeIdentitiesKernel plan node operation
        description <- withRootProviderProbeDescriptionKernel plan identity id
        pure (identity, description)
    case description of
        Wsl2ProviderProbe{} -> Just (runWsl identity description)
        _ -> Nothing
  where
    matches node = plannedStepFrameId node == frame && Text.pack (operationKeyText (plannedStepOperationKey node)) == operation
    runWsl identity description gate = do
        let (digest, recordFrame, resource, _) = rootProbeIdentityCoordinatesKernel identity
        result <- runExceptT $ do
            unless
                ( preparedGatePlan gate == digest
                    && preparedGateOperation gate == journalKey
                    && preparedGateFence gate > 0
                    && not (Text.null (preparedGateSession gate))
                )
                (throwE "the prepared root operation names another retained WSL provider call")
            observed <- lift $ withProtectedEntry store $ \protected ->
                Right
                    <$> runExceptT
                        ( do
                            row <- ExceptT (observeRootedResourceInEntryKernel protected recordFrame digest resource)
                            if deleting && rootedProbeRecordReleasedKernel identity row
                                then pure Nothing
                                else Just <$> ExceptT (observeRootedProviderGenerationInEntryKernel protected identity row)
                        )
            generation <- either (throwE . protectedErrorMessage) (either throwE pure) observed
            case generation of
                Nothing -> pure ()
                Just current -> do
                    backendSpec <- either (throwE . Text.pack . show) pure (rootedProviderBackendSpec cfg description)
                    resolved <- lift $ discoverStrongProviderBackend cfg backendSpec $ \backend ->
                        transact backend (RetainedProviderGeneration digest resource current) gate
                    either (throwE . Text.pack . show) pure (join resolved)
        pure (either (TeardownFailed . Text.unpack) (const TeardownReleased) result)

-- | A container uses its image entry point; a VM needs the installed binary path.
targetBinaryFor :: SelfRef -> LiftContext -> Text
targetBinaryFor self context = case reverse (liftLayers context) of
    ViaContainer _ : _ -> Text.empty
    _ -> Text.pack (selfRefInVMPath self)

-- | Prepare, run, and settle one projected operation under its live root entry.
runPreparedRootJournal ::
    forall scope planId brokerGeneration verb specDigest configId cfg.
    ProtectedStore ->
    RootInvocationAuthority scope brokerGeneration verb ->
    ProjectPlan scope specDigest planId configId cfg ->
    (forall protected result. ProtectedSession protected -> IO (Either SessionError result) -> IO (Either SessionError result)) ->
    (forall protected. ProtectedSession protected -> Text -> IO (Either SessionError ())) ->
    -- | The root frame whose node this is.
    Text ->
    Text ->
    TeardownAction ->
    (PreparedGate -> IO TeardownOutcome) ->
    IO TeardownOutcome
runPreparedRootJournal store root plan validate recordSession frame operation action perform = do
    nonce <- getRandomBytes 32
    let sessionName = "root-reverse-" <> childConfigDigest nonce
    opened <- withProtectedEntry store $ \protected ->
        Right
            <$> validate
                protected
                ( runExceptT $ do
                    ExceptT (recordSession protected sessionName)
                    initial <- ExceptT (openProjectJournal protected digest) :: ExceptT SessionError IO (ProjectPermit scope planId)
                    fence <- ExceptT (establishInitialFence protected initial 1)
                    (session, afterOpen) <- ExceptT (openOperationSession protected (rootAuthorityEpoch root) digest sessionName initial)
                    afterIntent <- ExceptT (registerOperationIntent protected session operation NoHistory afterOpen)
                    (gate, afterPrepare) <- ExceptT (withPreparedGate protected session (rootAuthorityEpoch root) fence operation "EffectOutcomeUnknown" afterIntent (\prepared permit -> pure (Right (prepared, permit))))
                    pure (session, gate, afterPrepare)
                )
    case opened of
        Left failure -> pure (TeardownFailed (Text.unpack (protectedErrorMessage failure)))
        Right (Left failure) -> pure (TeardownFailed (sessionErrorMessage failure))
        Right (Right (session, gate, permit)) -> do
            outcome <- perform gate
            settled <- withProtectedEntry store $ \protected ->
                Right
                    <$> validate
                        protected
                        ( do
                            let (kind, detail) = rootOutcomeDetail outcome
                            -- Releases go first: a retry skips the ones already published.
                            recorded <-
                                releaseDeletedRecords protected outcome >>= \case
                                    Left failure -> pure (Left (SessionPreparedGateMismatch failure))
                                    Right () -> recordRootOperationOutcome protected session gate permit kind detail
                            case recorded of
                                Left failure -> pure (Left failure)
                                Right () -> do
                                    acknowledged <- acknowledgeOutcome protected session gate (rootOutcomePhase outcome) () permit
                                    case acknowledged of
                                        Left failure -> pure (Left failure)
                                        Right advance -> withOperationAdvance advance $ \() next ->
                                            (() <$) <$> closeOperationSession protected session next
                        )
            pure $ case settled of
                Left failure -> TeardownFailed (Text.unpack (protectedErrorMessage failure))
                Right (Left failure) -> TeardownFailed (sessionErrorMessage failure)
                Right (Right ()) -> outcome
  where
    digest = stablePlanSnapshotDigest (renderSnapshot plan)
    -- A reverse that stops or retains its object leaves the record owned.
    releaseDeletedRecords :: ProtectedSession session -> TeardownOutcome -> IO (Either Text ())
    releaseDeletedRecords protected TeardownReleased
        | action `elem` [DeleteFrame, DeleteCluster, ReleaseResource] =
            case canonicalPlanNodeOperationsKernel (projectPlanCanonicalSnapshotKernel plan) frame operation of
                Left failure -> pure (Left failure)
                Right members -> releaseResourceMembersKernel protected digest frame members
    releaseDeletedRecords _ _ = pure (Right ())
    rootOutcomePhase TeardownReleased = "Released"
    rootOutcomePhase (TeardownForeignRetained _) = "ObservedForeign"
    rootOutcomePhase (TeardownRefused _) = "StepObservedTerminal"
    rootOutcomePhase (TeardownFailed _) = "StepObservedTerminal"
    rootOutcomeDetail TeardownReleased = ("released", "")
    rootOutcomeDetail (TeardownForeignRetained detail) = ("foreign", Text.pack detail)
    rootOutcomeDetail (TeardownRefused detail) = ("refused", Text.pack detail)
    rootOutcomeDetail (TeardownFailed detail) = ("failed", Text.pack detail)

{- | Run the root frame and every declared forward child under one live root.

All child sessions are opened from catalog evidence before the root Chain is
entered. Their closures erase the existential session indices while retaining
the exact session values, so dispatch can select only the canonical requester
path and never reconstruct a session from request bytes.
-}
runRootForwardCoordinator ::
    forall scope specDigest planId configId cfg frame brokerGeneration catalogId.
    (ProjectCfg cfg) =>
    HostConfig ->
    SelfRef ->
    HandoffScope scope ->
    IO (Either String ProjectSigningKey) ->
    IO (Either String ActivationSigningKey) ->
    (PreparedGate -> LocalWork scope planId frame VerbUp -> IO TeardownOutcome) ->
    LifecycleEntry scope planId frame brokerGeneration VerbUp ->
    RootInvocationAuthority scope brokerGeneration VerbUp ->
    ProjectVerb VerbUp ->
    ProtectedStore ->
    ProjectPlan scope specDigest planId configId cfg ->
    RootedPlanCatalog scope planId brokerGeneration catalogId ->
    AcquisitionJournal scope planId brokerGeneration ->
    CommandAuthority scope planId frame brokerGeneration VerbUp ExecutePhase ->
    LifecycleCursor scope planId frame brokerGeneration VerbUp ExecutePhase ->
    IO (Either (String, [Text], [Text]) ())
runRootForwardCoordinator cfg self scope loadSigningKey loadActivationSigningKey runFailedLocal entry rootAuthority verb store plan catalog journal authority cursor
    | null catalogEntries = do
        driven <-
            runChainFromFrameWithDescentFailure
                cfg
                self
                store
                plan
                authority
                cursor
                (\_ _ _ _ -> pure (Left "project up: no admitted catalog edge can descend"))
        case driven of
            Right () -> pure (Right ())
            Left failure@(detail, reached, unresolved) -> do
                loaded <- loadSigningKey
                case loaded of
                    Left signingFailure -> pure (Left (detail ++ "; cleanup: " ++ signingFailure, reached, unresolved))
                    Right signingKey -> do
                        cleanup <- withRootBroker scope store signingKey rootAuthority $ \broker ->
                            withRootRecursiveHandoffRuntimeKernel entry broker scope $ \runtime ->
                                runRootFailedUpUnwind broker runtime reached reached unresolved (Text.pack detail)
                        pure $ case cleanup of
                            Left brokerFailure -> Left (detail ++ "; cleanup: " ++ handoffErrorMessage brokerFailure, reached, unresolved)
                            Right (Left unwindFailure) -> Left (detail ++ "; cleanup: " ++ Text.unpack unwindFailure, reached, unresolved)
                            Right (Right ()) -> Left failure
    | otherwise = do
        loaded <- loadSigningKey
        activationLoaded <- loadActivationSigningKey
        case (loaded, activationLoaded) of
            (Left failure, _) -> pure (Left ("project up: " ++ failure, [], []))
            (_, Left failure) -> pure (Left ("project up: " ++ failure, [], []))
            (Right signingKey, Right activationSigningKey) -> do
                coordinatorFailureRef <- newIORef Nothing
                retainedResources <- newMVar []
                let rootResourceGate = do
                        share <- either (Left . Text.pack . show) (const (Right ())) <$> observePlannedRootShare cfg store plan
                        either (pure . Left) (const (observePlannedRootAliases cfg self store plan)) share
                    -- The frame through which the root reaches its plan's cluster
                    -- comes only from the root plan's own admitted share provider.
                    clusterRoute = rootedClusterRoute plan
                    rootReaches = rootReachesClusterFrame plan
                    nodeResourceGate :: forall childScope childSpec childPlanId childConfigId childCfg. ProjectPlan childScope childSpec childPlanId childConfigId childCfg -> [Text] -> IO (Either Text ())
                    nodeResourceGate childPlan dependencies = do
                        gated <- rootResourceGate
                        case (gated, clusterRoute) of
                            (Left failure, _) -> pure (Left failure)
                            (Right (), Left failure) -> pure (Left failure)
                            (Right (), Right route) -> observeDependedClusterObjects cfg self store route rootReaches childPlan dependencies
                brokered <- withRootBroker scope store signingKey rootAuthority $ \broker ->
                    withRootRecursiveHandoffRuntimeKernel entry broker scope $ \runtime ->
                        withRootedPlanCatalogEntriesContinuationKernel
                            catalog
                            []
                            ( \childPlan _binding _current _parent (ChildFrameId child) _raw _route _payload _configDigest _payloadDigest _keys services continue ->
                                withRootOpenedFrameSessionKernel runtime catalog store verb child $ \session -> do
                                    openingSessionRef <- newIORef session
                                    sessionRef <- newIORef session
                                    journalRef <- newIORef Nothing
                                    nodeRef <- newIORef 0
                                    descendedRef <- newIORef 0
                                    offerRef <- newIORef Nothing
                                    terminalRef <- newIORef Nothing
                                    observationFailureRef <- newIORef Nothing
                                    observationsRef <- newIORef []
                                    let cancelIfUnused = do
                                            offered <- readIORef offerRef
                                            case offered of
                                                Just _ -> pure (Right ())
                                                Nothing -> do
                                                    retainedSession <- readIORef sessionRef
                                                    cancelUnattachedRootedFrameSessionKernel store retainedSession
                                        admitFailedUnwind ::
                                            [Text] ->
                                            [Text] ->
                                            IO (Either (Maybe Text) ())
                                        admitFailedUnwind reached unresolved = do
                                            retainedSession <- readIORef sessionRef
                                            retainedOffer <- readIORef offerRef
                                            retainedTerminal <- readIORef terminalRef
                                            case (retainedOffer, retainedTerminal) of
                                                (Just offer, Just (report, _completion)) -> do
                                                    let notFailed _ _ _ _ _ = False
                                                        isFailed _ _ _ _ _ = True
                                                    case eliminateLifecycleReport report notFailed notFailed isFailed notFailed notFailed notFailed of
                                                        Left failure -> pure (Left (Just (Text.pack (handoffErrorMessage failure))))
                                                        Right False -> pure (Left Nothing)
                                                        Right True -> do
                                                            outcome <- case renderLifecycleAcknowledgement report of
                                                                Left failure -> pure (Left (Text.pack (handoffErrorMessage failure)))
                                                                Right acknowledgement -> do
                                                                    persisted <- persistRootedLifecycleCompletionKernel store report acknowledgement
                                                                    case persisted of
                                                                        Left failure -> pure (Left failure)
                                                                        Right () ->
                                                                            case withFailedUpUnwindAuthorityForEntryKernel
                                                                                entry
                                                                                retainedSession
                                                                                report
                                                                                (renderHandoffBinding (handoffOfferBinding offer))
                                                                                reached
                                                                                unresolved
                                                                                ( \failedAuthority ->
                                                                                    withFailedUpTeardownForestForEntryKernel
                                                                                        entry
                                                                                        failedAuthority
                                                                                        (runFailedUpUnwind broker runtime failedAuthority)
                                                                                ) of
                                                                                Left failure -> pure (Left failure)
                                                                                Right admitted ->
                                                                                    case admitted of
                                                                                        Left failure -> pure (Left failure)
                                                                                        Right action -> action
                                                            pure (either (Left . Just) Right outcome)
                                                _ -> pure (Left Nothing)
                                    withRootedFrameSessionKernel session $ \_ _ _ _ _ path _ _ _ _ ->
                                        continue
                                            ( ( path
                                              , child
                                              , cancelIfUnused
                                              , offerRef
                                              , observationsRef
                                              , serveForwardFrame store (nodeResourceGate childPlan) generation runtime rootAuthority authority cursor catalog broker childPlan child retainedResources openingSessionRef sessionRef journalRef nodeRef descendedRef offerRef terminalRef observationFailureRef observationsRef
                                              , admitFailedUnwind
                                              )
                                                : services
                                            )
                            )
                            $ \services -> do
                                linked <- rootForwardBrokerLink broker scope (signActivation activationSigningKey) admitEdge (retainOffer services) (dispatch services)
                                case linked of
                                    Left failure -> do
                                        cancelled <- cancelUnusedFrameSessions services
                                        let detail = Text.pack (relayErrorMessage failure)
                                        pure $ Left $ case cancelled of
                                            Right () -> detail
                                            Left cancellationFailure -> detail <> "; cleanup: " <> cancellationFailure
                                    Right link -> do
                                        driven <-
                                            runChainFromFrameWithDescentFailure
                                                cfg
                                                self
                                                store
                                                plan
                                                authority
                                                cursor
                                                (launchChild activationSigningKey link)
                                        case driven of
                                            Right () -> pure (Right ())
                                            Left failure@(detail, reached, unresolved) -> do
                                                writeIORef coordinatorFailureRef (Just failure)
                                                unusedCancelled <- cancelUnusedFrameSessions services
                                                observedRows <-
                                                    mapM
                                                        (\(_path, _child, _cancel, _offer, observations, _service, _admit) -> readIORef observations)
                                                        services
                                                let childReached =
                                                        [ operation
                                                        | rows <- reverse observedRows
                                                        , (operation, _, _) <- rows
                                                        , not ("descent/" `Text.isPrefixOf` operation)
                                                        ]
                                                    frozenReached = reached <> filter (`notElem` reached) childReached
                                                    frozenUnresolved = unresolved <> filter (`notElem` unresolved) childReached
                                                case unusedCancelled of
                                                    Left cancellationFailure -> pure (Left (Text.pack detail <> "; cleanup: " <> cancellationFailure))
                                                    Right () -> do
                                                        joined <-
                                                            admitFirstFailedFrame
                                                                services
                                                                frozenReached
                                                                frozenUnresolved
                                                        let finishRootUnwind = do
                                                                rootJoined <- runRootFailedUpUnwind broker runtime reached frozenReached frozenUnresolved (Text.pack detail)
                                                                pure $ case rootJoined of
                                                                    Right () -> Left (Text.pack detail)
                                                                    Left unwindFailure -> Left (Text.pack detail <> "; cleanup: " <> unwindFailure)
                                                        case joined of
                                                            Right () -> pure (Left (Text.pack detail))
                                                            Left Nothing -> finishRootUnwind
                                                            Left (Just unwindFailure) -> pure (Left (Text.pack detail <> "; cleanup: " <> unwindFailure))
                case brokered of
                    Left failure -> pure (Left ("project up: " ++ handoffErrorMessage failure, [], []))
                    Right (Right ()) -> pure (Right ())
                    Right (Left failure) -> do
                        retained <- readIORef coordinatorFailureRef
                        pure $ case retained of
                            Just (detail, reached, unresolved)
                                | Text.pack detail == failure -> Left (detail, reached, unresolved)
                                | otherwise -> Left (Text.unpack failure, reached, unresolved)
                            _ -> Left (Text.unpack failure, [], [])
  where
    signActivation :: ActivationSigningKey -> ActivationManifest -> IO (Either ActivationError ActivationGrant)
    signActivation signingKey manifest =
        case selectActivationPlacementKernel admittedActivationPlacements manifest of
            Left failure -> pure (Left failure)
            Right () -> case activationSigningPolicy [manifest] of
                Left failure -> pure (Left failure)
                Right policy -> withActivationBroker signingKey rootAuthority policy (\broker -> signActivationManifest broker manifest)

    admittedActivationPlacements = admittedActivationPlacementsKernel catalog
    generation = brokerEpochWord (rootAuthorityEpoch rootAuthority)
    catalogEntries = withRootedPlanCatalogEntriesKernel catalog (\_ _ _ _ _ _ _ _ _ _ _ -> ())

    dispatch services path request =
        case [service | (expected, _child, _cancel, _offer, _observations, service, _admit) <- services, expected == path] of
            [service] -> service path request
            [] -> pure (Right (Left ("rooted-path", "no admitted frame session names this requester path")))
            _ -> pure (Right (Left ("rooted-path", "more than one frame session names this requester path")))

    retainOffer services offer =
        case [ref | (_path, child, _cancel, ref, _observations, _service, _admit) <- services, child == offeredChild] of
            [ref] -> do
                present <- readIORef ref
                let binding = renderHandoffBinding (handoffOfferBinding offer)
                case present of
                    Nothing -> writeIORef ref (Just offer) >> pure (Right ())
                    Just existing
                        | renderHandoffBinding (handoffOfferBinding existing) == binding -> pure (Right ())
                        | otherwise -> pure (Left "the admitted child already retains another handoff offer")
            [] -> pure (Left "no rooted frame session names the opened child edge")
            _ -> pure (Left "more than one rooted frame session names the opened child edge")
      where
        offeredChild = handoffChildFrame (handoffOfferBinding offer)

    cancelUnusedFrameSessions [] = pure (Right ())
    cancelUnusedFrameSessions ((_path, _child, cancel, _offer, _observations, _service, _admit) : rest) = do
        cancelled <- cancel
        case cancelled of
            Left failure -> pure (Left failure)
            Right () -> cancelUnusedFrameSessions rest

    admitFirstFailedFrame [] _ _ = pure (Left Nothing)
    admitFirstFailedFrame ((_path, _child, _cancel, _offer, _observations, _service, admit) : rest) reached unresolved = do
        attempted <- admit reached unresolved
        case attempted of
            Right () -> pure (Right ())
            Left Nothing -> admitFirstFailedFrame rest reached unresolved
            Left (Just failure) -> pure (Left (Just failure))

    admitEdge input =
        withCatalogForwardHandoffKernel catalog (requestedParentFrame input) (requestedChildFrame input) $ \package ->
            withCatalogForwardProcessInputsKernel package $ \_ expected _ ->
                pure
                    ( if renderHandoffBindingInput expected == renderHandoffBindingInput input
                        then Right ()
                        else Left "the requested forward edge differs from its catalog package"
                    )

    launchChild signingKey link carrier parent child descent = do
        credential <- discoverHostRegistryAuth
        activationRuntime <- newStepRuntime carrier
        replaceStepRuntimeActivationSigningService activationRuntime $ \manifestWire ->
            case activationManifestFromWire manifestWire of
                Left failure -> pure (Left (Text.pack (activationErrorMessage failure)))
                Right manifest -> do
                    signed <- signActivation signingKey manifest
                    pure (either (Left . Text.pack . activationErrorMessage) (Right . activationGrantSignature) signed)
        fmap (either (Left . Text.unpack) Right) $
            withCatalogForwardHandoffKernel catalog parent child $ \package ->
                withCatalogForwardProcessInputsKernel package $ \_ input payload ->
                    withForwardLifecycleProcessRouteKernel package verb (targetBinaryFor self descent) credential $ \route ->
                        withCarriedProviderDependencyFromCarrierKernel cfg link route 1 input payload carrier (childSubtreeDependencyKeys plan child)

    runFailedUpUnwind ::
        forall failedCatalogId.
        RootBroker scope brokerGeneration VerbUp ->
        RecursiveHandoffRuntime scope brokerGeneration VerbUp ->
        FailedUpUnwindAuthority scope planId brokerGeneration failedCatalogId ->
        TeardownForest scope planId frame VerbUp ->
        IO (Either Text ())
    runFailedUpUnwind broker runtime failedAuthority forest = do
        reachabilityFailures <- newIORef []
        driven <-
            driveTeardownForest
                forest
                ( \pre -> do
                    outcome <- runPreDescentReachability cfg pre
                    case outcome of
                        TeardownFailed detail -> modifyIORef' reachabilityFailures (<> [preDescentStepKey pre <> ": " <> Text.pack detail])
                        _ -> pure ()
                    pure outcome
                )
                ( \_ local ->
                    runPreparedRootJournal
                        store
                        rootAuthority
                        plan
                        (\protected -> withLifecyclePrepareEntry protected authority cursor (lifecycleCursorFrame cursor))
                        (\_ _ -> pure (Right ()))
                        (lifecycleCursorFrame cursor)
                        (localWorkKey local)
                        (localWorkAction local)
                        ( maybe
                            (\gate -> runFailedLocal gate local)
                            id
                            (prepareRootWslProviderRelease cfg store plan (lifecycleCursorFrame cursor) (localWorkKey local) (localWorkAction local))
                        )
                )
                (\_ descent -> launchFailed broker runtime failedAuthority descent)
                ( \key outcome -> case outcome of
                    TeardownFailed detail -> hPutStrLn stderr ("failed-Up cleanup " <> Text.unpack key <> ": " <> detail)
                    _ -> pure ()
                )
        case driven of
            Left outstanding -> do
                details <- readIORef reachabilityFailures
                let failure :: Text
                    failure =
                        "failed-Up unwind left unsettled work: "
                            <> Text.intercalate ", " outstanding
                            <> if null details then "" else "; " <> Text.intercalate "; " details
                published <- publishFailedUnwindReport broker outstanding failure
                pure (either Left (const (Left failure)) published)
            Right completed -> publishCompletedUnwindReport broker completed

    publishFailedUnwindReport broker outstanding detail = do
        token <- freshHandoffToken
        let snapshot = renderSnapshot plan
            rootFrame = lifecycleEntryFrameName entry
            adapterDigest = childConfigDigest (TextEncoding.encodeUtf8 (Text.intercalate "\n" outstanding))
            input =
                HandoffBindingInput
                    { requestedSpecDigest = stablePlanSnapshotSpecDigest snapshot
                    , requestedPayloadKind = RecoveryAdapterWire
                    , requestedPlanRevision = stablePlanSnapshotDigest snapshot
                    , requestedParentLineage = []
                    , requestedParentFrame = rootFrame
                    , requestedChildFrame = rootFrame
                    , requestedChildConfigDigest = adapterDigest
                    , requestedPhase = "teardown"
                    }
        case mkHandoffBinding broker input token of
            Left failure -> pure (Left (Text.pack (handoffErrorMessage failure)))
            Right binding ->
                case renderTeardownObservations [(operation, TeardownFailed (Text.unpack detail)) | operation <- outstanding] of
                    Left failure -> pure (Left (Text.pack (teardownErrorMessage failure)))
                    Right observations ->
                        case renderReverseFailedLifecycleReport (renderHandoffBinding binding) observations detail of
                            Left failure -> pure (Left (Text.pack (handoffErrorMessage failure)))
                            Right report -> publishRootedLifecycleReportKernel store report

    publishCompletedUnwindReport broker completed = do
        token <- freshHandoffToken
        let snapshot = renderSnapshot plan
            rootFrame = lifecycleEntryFrameName entry
            rows =
                [ (Text.pack (operationKeyText operation), outcome)
                | (operation, outcome) <- completedForestTerminalObservations completed
                ]
        case renderTeardownObservations rows of
            Left failure -> pure (Left (Text.pack (teardownErrorMessage failure)))
            Right observations -> do
                let adapterDigest = childConfigDigest observations
                    input =
                        HandoffBindingInput
                            { requestedSpecDigest = stablePlanSnapshotSpecDigest snapshot
                            , requestedPayloadKind = RecoveryAdapterWire
                            , requestedPlanRevision = stablePlanSnapshotDigest snapshot
                            , requestedParentLineage = []
                            , requestedParentFrame = rootFrame
                            , requestedChildFrame = rootFrame
                            , requestedChildConfigDigest = adapterDigest
                            , requestedPhase = "teardown"
                            }
                case mkHandoffBinding broker input token of
                    Left failure -> pure (Left (Text.pack (handoffErrorMessage failure)))
                    Right binding -> do
                        let bindingBytes = renderHandoffBinding binding
                            word = TextEncoding.encodeUtf8 . Text.pack . show
                            origin =
                                ByteString.concat . map frameWire $
                                    [ "child-recovery-terminal-origin-v1"
                                    , "1"
                                    , bindingBytes
                                    , TextEncoding.encodeUtf8 (stablePlanSnapshotDigest snapshot)
                                    , TextEncoding.encodeUtf8 (stablePlanSnapshotDigest snapshot)
                                    , TextEncoding.encodeUtf8 (invocationIdText (commandAuthorityInvocation authority))
                                    , word (acquisitionJournalRecordVersion journal)
                                    , word (lifecycleCursorRecordVersion cursor)
                                    , TextEncoding.encodeUtf8 rootFrame
                                    , word (brokerEpochWord (commandAuthorityEpoch authority))
                                    , "up"
                                    , TextEncoding.encodeUtf8 (projectVerbName (commandAuthorityVerb authority))
                                    , TextEncoding.encodeUtf8 (lifecyclePhaseName (commandAuthorityPhase authority))
                                    , TextEncoding.encodeUtf8 rootFrame
                                    , "up"
                                    , TextEncoding.encodeUtf8 adapterDigest
                                    ]
                        case renderReverseCompletedLifecycleReport origin observations of
                            Left failure -> pure (Left (Text.pack (handoffErrorMessage failure)))
                            Right report -> do
                                published <- publishRootedLifecycleReportKernel store report
                                pure (() <$ published)

    runRootFailedUpUnwind broker runtime rootReached reached unresolved detail
        | null reached = pure (Right ())
        | null rootReached = pure (Left "the failed root operation is absent")
        | otherwise = do
            token <- freshHandoffToken
            let snapshot = renderSnapshot plan
                rootFrame = lifecycleEntryFrameName entry
                input =
                    HandoffBindingInput
                        { requestedSpecDigest = stablePlanSnapshotSpecDigest snapshot
                        , requestedPayloadKind = NarrowedProjectConfig
                        , requestedPlanRevision = stablePlanSnapshotDigest snapshot
                        , requestedParentLineage = []
                        , requestedParentFrame = rootFrame
                        , requestedChildFrame = rootFrame
                        , requestedChildConfigDigest = stablePlanSnapshotConfigDigest snapshot
                        , requestedPhase = "execute"
                        }
                rows =
                    [ (operation, if Just operation == failedOperation then "failed" else "succeeded", if Just operation == failedOperation then detail else "none")
                    | operation <- reached
                    ]
                failedOperation = case reverse rootReached of
                    operation : _ -> Just operation
                    [] -> Nothing
            case mkHandoffBinding broker input token of
                Left failure -> pure (Left (Text.pack (handoffErrorMessage failure)))
                Right binding ->
                    let bindingBytes = renderHandoffBinding binding
                     in case renderForwardFailedLifecycleReportWithObservations bindingBytes rows detail of
                            Left failure -> pure (Left (Text.pack (handoffErrorMessage failure)))
                            Right report -> do
                                published <- publishRootedLifecycleReportKernel store report
                                case published of
                                    Left failure -> pure (Left failure)
                                    Right () ->
                                        case withRootFailedUpUnwindAuthorityKernel
                                            rootAuthority
                                            catalog
                                            report
                                            bindingBytes
                                            rootFrame
                                            reached
                                            unresolved
                                            ( \failedAuthority ->
                                                withFailedUpTeardownForestForEntryKernel
                                                    entry
                                                    failedAuthority
                                                    (runFailedUpUnwind broker runtime failedAuthority)
                                            ) of
                                            Left failure -> pure (Left failure)
                                            Right admitted -> case admitted of
                                                Left failure -> pure (Left failure)
                                                Right action -> action

    launchFailed ::
        forall failedCatalogId parentFrame childFrame.
        RootBroker scope brokerGeneration VerbUp ->
        RecursiveHandoffRuntime scope brokerGeneration VerbUp ->
        FailedUpUnwindAuthority scope planId brokerGeneration failedCatalogId ->
        DescentWork scope planId parentFrame childFrame VerbUp ->
        IO (Either Text (SubtreeSettled scope planId childFrame VerbUp))
    launchFailed broker runtime failedAuthority descent = do
        settledRef <- newIORef Nothing
        prepared <- withPreparedFailedUpReverseDescentKernel entry failedAuthority descent $ \reverseDescent ->
            withRootOpenedDirectFrameSessionKernel
                runtime
                catalog
                store
                verb
                (descentWorkChildFrame descent)
                ( \session -> do
                    served <-
                        withPreparedRootReverseFrameServiceKernel
                            store
                            generation
                            runtime
                            rootAuthority
                            catalog
                            broker
                            reverseDescent
                            session
                            nestedPreDescentRefusal
                            (launchFailed broker runtime failedAuthority)
                            (\settled -> writeIORef settledRef (Just settled) >> pure (Right ()))
                            (canonicalPlanClusterHostedKernel (projectPlanCanonicalSnapshotKernel plan))
                            ( \retain service ->
                                withPreparedReverseAdmissionsKernel reverseDescent $ \admitPreparedEdge admitRecovery -> do
                                    linked <- rootFailedUpReverseBrokerLink broker scope admitPreparedEdge admitRecovery retain service
                                    case linked of
                                        Left failure -> pure (Left (Text.pack (relayErrorMessage failure)))
                                        Right link ->
                                            withReverseDescentLiftContextKernel reverseDescent $ \liftContext ->
                                                withPreparedReverseLifecycleChildProcess
                                                    cfg
                                                    link
                                                    1
                                                    (targetBinaryFor self liftContext)
                                                    reverseDescent
                            )
                    pure $ case served of
                        Left failure -> Left (Text.pack (teardownErrorMessage failure))
                        Right result -> result
                )
        case prepared of
            Left (failure, _) -> pure (Left (Text.pack (teardownErrorMessage failure)))
            Right (Left failure) -> pure (Left failure)
            Right (Right ()) -> do
                settled <- readIORef settledRef
                pure (maybe (Left "failed-Up child returned without verified subtree settlement") Right settled)

serveForwardFrame ::
    forall scope rootPlanId rootFrame brokerGeneration catalogId frame sessionId specDigest planId configId cfg.
    ProtectedStore ->
    ([Text] -> IO (Either Text ())) ->
    Word64 ->
    RecursiveHandoffRuntime scope brokerGeneration VerbUp ->
    RootInvocationAuthority scope brokerGeneration VerbUp ->
    CommandAuthority scope rootPlanId rootFrame brokerGeneration VerbUp ExecutePhase ->
    LifecycleCursor scope rootPlanId rootFrame brokerGeneration VerbUp ExecutePhase ->
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
    RootBroker scope brokerGeneration VerbUp ->
    ProjectPlan scope specDigest planId configId cfg ->
    Text ->
    MVar [RootedResourceObservation] ->
    IORef (RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId VerbUp) ->
    IORef (RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId VerbUp) ->
    IORef (Maybe (RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId VerbUp)) ->
    IORef Int ->
    IORef Int ->
    IORef (Maybe (HandoffOffer scope brokerGeneration)) ->
    IORef (Maybe (ByteString.ByteString, Text)) ->
    IORef (Maybe Text) ->
    IORef [(Text, Text, Text)] ->
    [Text] ->
    ByteString.ByteString ->
    IO (Either RelayError (Either (ByteString.ByteString, ByteString.ByteString) ByteString.ByteString))
serveForwardFrame store nodeResourceGate _generation runtime rootAuthority authority cursor catalog broker childPlan child retainedResources openingSessionRef sessionRef journalRef nodeRef descendedRef offerRef terminalRef failureRef observationsRef path request = do
    captured <- newIORef Nothing
    let release signed = writeIORef captured (Just signed) >> pure (Right ())
        finish action = do
            outcome <- action release
            case outcome of
                Left failure -> pure (Right (Left ("rooted-refused", TextEncoding.encodeUtf8 failure)))
                Right () -> do
                    signed <- readIORef captured
                    pure $ case signed of
                        Nothing -> Right (Left ("rooted-refused", "the root produced no response"))
                        Just bytes -> Right (Right bytes)
        settle session node nodeProjections observation after =
            case forwardObservationFailure observation of
                Left failure -> refused session (TextEncoding.encodeUtf8 failure)
                Right observedFailure ->
                    finish $ \releaseSigned ->
                        withRootedPostOpenResponseKernel
                            broker
                            session
                            Settled
                            request
                            (TextEncoding.encodeUtf8 (childConfigDigest observation))
                            $ \signed ->
                                withSettledRootedNodeKernel runtime session store node request signed (\_ _ -> pure (Right ())) $ \_ -> do
                                    settled <- case nodeProjections of
                                        Nothing -> pure (Right ())
                                        Just projections -> do
                                            retained <- readIORef journalRef
                                            case retained of
                                                Nothing -> pure (Left "the frame has no retained operation journal")
                                                Just journal -> settleRootedOperationJournalRetainingKernel retainedResources journal child node projections observation
                                    case settled of
                                        Left failure -> pure (Left failure)
                                        Right () -> do
                                            after
                                            case observedFailure of
                                                Just detail -> do
                                                    writeIORef failureRef (Just detail)
                                                    modifyIORef' observationsRef (<> [(node, "failed", detail)])
                                                Nothing -> modifyIORef' observationsRef (<> [(node, "succeeded", "none")])
                                            advanceRootedSession sessionRef session request signed (releaseSigned signed)
        closeJournal = do
            retained <- readIORef journalRef
            case retained of
                Nothing -> pure (Left "the frame has no retained operation journal")
                Just journal -> closeRootedOperationJournalKernel journal
        childFrames = forwardFrameDescents childPlan child
        refused session detail =
            finish $ \releaseSigned ->
                withRootedPostOpenResponseKernel broker session Refused request detail $ \signed ->
                    advanceRootedSession sessionRef session request signed (releaseSigned signed)
    case forwardRequestView request of
        Left failure -> pure (Right (Left ("rooted-request", TextEncoding.encodeUtf8 failure)))
        Right ("open", _) -> do
            session <- readIORef openingSessionRef
            finish $ \releaseSigned ->
                withRootedOpenedResponseKernel runtime broker session store path request $ \attached signed -> do
                    retained <- readIORef journalRef
                    opened <- case retained of
                        Just _ -> pure (Right ())
                        Nothing -> withRootedFrameJournalKernel runtime rootAuthority attached catalog store $ \operationSession fence permit -> do
                            journal <- newForwardRootedOperationJournalKernel attached store (rootAuthorityEpoch rootAuthority) operationSession fence permit authority cursor
                            writeIORef journalRef (Just journal)
                            pure (Right ())
                    case opened of
                        Left failure -> pure (Left failure)
                        Right () -> do
                            case retained of
                                Nothing -> writeIORef sessionRef attached
                                Just _ -> pure ()
                            releaseSigned signed
        Right ("next", proposal) -> do
            session <- readIORef sessionRef
            index <- readIORef nodeRef
            descended <- readIORef descendedRef
            case drop index (forwardFrameNodes childPlan child) of
                ((node, dependencies, projections) : _) -> do
                    retained <- readIORef journalRef
                    case retained of
                        Nothing -> finish (\_ -> pure (Left "the frame has no retained operation journal"))
                        Just journal -> do
                            -- The root reobserves its own plan's durable share and guest alias
                            -- before every child grant, and each in-cluster object the granted node
                            -- depends on; no child data selects or vouches for any of them.
                            gated <- nodeResourceGate dependencies
                            retainedNow <- readMVar retainedResources
                            selected <- rootedNodePrerequisites store childPlan node dependencies retainedNow
                            -- A refusal before preparation publishes no Unknown row. The root closes
                            -- the frame's operation session and answers with its signed refusal, so
                            -- the frame fails in order and failed-Up cleanup can open its own session.
                            let refuseClosed detail = do
                                    closed <- closeRootedOperationJournalKernel journal
                                    refused session (TextEncoding.encodeUtf8 (detail <> either ("; the operation session did not close: " <>) (const "") closed))
                            case (gated, selected) of
                                (Left failure, _) -> refuseClosed ("root resource observation: " <> failure)
                                (_, Left failure) -> refuseClosed ("root prerequisite selection: " <> failure)
                                (Right (), Right (prerequisites, observations)) ->
                                    finish $ \releaseSigned ->
                                        withAdmittedForwardProposal session path request proposal $ \effects -> do
                                            let localDigest = stablePlanSnapshotDigest (renderSnapshot childPlan)
                                                signGrant :: forall nodeId. PreparedNodeGrant scope rootPlanId brokerGeneration catalogId frame sessionId nodeId VerbUp -> IO (Either Text ())
                                                signGrant grant =
                                                    withRootedPreparedResponseKernel broker session request grant $ \signed ->
                                                        advanceRootedSession sessionRef session request signed (releaseSigned signed)
                                            -- Recheck the retained and current rows in the entry that publishes Unknown.
                                            case effects of
                                                Nothing -> withJournalPreparedRootedNodeGrantKernel runtime session journal localDigest node dependencies projections prerequisites observations Nothing signGrant
                                                Just coordinates -> withJournalPreparedRootedEffectNodeGrantKernel runtime session journal localDigest node dependencies projections prerequisites observations coordinates signGrant
                []
                    | Just _ <- proposal ->
                        finish (const (pure (Left "forward effect proposal: the frame has no next node")))
                [] -> case drop descended childFrames of
                    nextChild : _ ->
                        finish $ \releaseSigned ->
                            withRootedPostOpenResponseKernel broker session Descend request (TextEncoding.encodeUtf8 nextChild) $ \signed ->
                                advanceRootedSession sessionRef session request signed (releaseSigned signed)
                    _ ->
                        finish $ \releaseSigned ->
                            withRootedPostOpenResponseKernel broker session Refused request "no node remains; the frame must close" $ \signed ->
                                advanceRootedSession sessionRef session request signed (releaseSigned signed)
        Right ("continue-effect", Just _) -> do
            session <- readIORef sessionRef
            index <- readIORef nodeRef
            currentJournal <- readIORef journalRef
            finish $ \releaseSigned ->
                case (drop index (forwardFrameNodes childPlan child), currentJournal) of
                    ((node, dependencies, projections) : _, Just journal) ->
                        withJournalPreparedRootedEffectSuccessorGrantKernel
                            runtime
                            session
                            journal
                            (stablePlanSnapshotDigest (renderSnapshot childPlan))
                            node
                            dependencies
                            projections
                            path
                            request
                            $ \grant ->
                                withRootedPreparedResponseKernel broker session request grant $ \signed ->
                                    advanceRootedSession sessionRef session request signed (releaseSigned signed)
                    _ -> pure (Left "the frame has no current operation journal for the successor")
        Right ("settle", Just observation) -> do
            session <- readIORef sessionRef
            index <- readIORef nodeRef
            case drop index (forwardFrameNodes childPlan child) of
                ((node, _, projections) : _) ->
                    case RootedWire.readRootedNodeObservationForPlanKernel child node projections observation of
                        Left failure -> pure (Right (Left ("rooted-settle", TextEncoding.encodeUtf8 failure)))
                        Right _ -> settle session node (Just projections) observation (modifyIORef' nodeRef (+ 1))
                [] -> pure (Right (Left ("rooted-settle", "no prepared node occupies this ordinal")))
        Right ("descend-result", Just observation) -> do
            session <- readIORef sessionRef
            descended <- readIORef descendedRef
            admitted <- withRootedFrameSessionKernel session $ \_ _ _ _ _ _ _ stage _ _ ->
                pure $ if stage == "descend" then Right () else Left "the frame has no outstanding descent"
            case (admitted, drop descended childFrames) of
                (Right (), nextChild : _) -> case takeHandoffFrame observation of
                    Right ("hostbootstrap/forward-descent-result/v1", _) ->
                        settle session ("descent/" <> nextChild) Nothing observation (modifyIORef' descendedRef (+ 1))
                    _ -> refused session "the forward descent observation domain is invalid"
                _ -> refused session "the frame has no outstanding descent"
        Right ("close", _) -> do
            session <- readIORef sessionRef
            index <- readIORef nodeRef
            descended <- readIORef descendedRef
            offered <- readIORef offerRef
            failed <- readIORef failureRef
            if failed == Nothing && (index /= length (forwardFrameNodes childPlan child) || descended /= length childFrames)
                then refused session "the frame requested completion before its exact work settled"
                else case offered of
                    Nothing -> refused session "the frame requested completion before its admitted offer was retained"
                    Just offer ->
                        finish $ \releaseSigned ->
                            let publish report =
                                    withRootedPostOpenResponseKernel broker session FrameComplete request report $ \signed ->
                                        withRootedTerminalReportKernel
                                            runtime
                                            session
                                            request
                                            signed
                                            ( \body -> do
                                                closed <- closeJournal
                                                case closed of
                                                    Left failure -> pure (Left failure)
                                                    Right () -> publishRootedLifecycleReportKernel store body
                                            )
                                            $ \published completion -> do
                                                writeIORef terminalRef (Just (published, completion))
                                                advanceRootedSession sessionRef session request signed (releaseSigned signed)
                             in case failed of
                                    Nothing ->
                                        withRootedForwardReportOrigin session offer $ \origin ->
                                            withForwardRootedTerminalReportKernel session catalog origin publish
                                    Just detail ->
                                        readIORef observationsRef >>= \observations ->
                                            withFailedForwardRootedTerminalReportKernel
                                                session
                                                (renderHandoffBinding (handoffOfferBinding offer))
                                                observations
                                                detail
                                                publish
        Right ("receipt", _) -> do
            session <- readIORef sessionRef
            offered <- readIORef offerRef
            terminal <- readIORef terminalRef
            case (offered, terminal) of
                (Just _offer, Just (_report, completion)) ->
                    finish $ \releaseSigned ->
                        withRootedPostOpenResponseKernel
                            broker
                            session
                            ReceiptRecorded
                            request
                            (TextEncoding.encodeUtf8 completion)
                            $ \signedReceipt ->
                                withRootedReceiptConfirmationKernel
                                    runtime
                                    session
                                    request
                                    completion
                                    signedReceipt
                                    ( case renderLifecycleAcknowledgement _report of
                                        Left failure -> pure (Left (Text.pack (handoffErrorMessage failure)))
                                        Right acknowledgement ->
                                            persistRootedLifecycleCompletionKernel store _report acknowledgement
                                    )
                                    $ \_ ->
                                        advanceRootedSession sessionRef session request signedReceipt (releaseSigned signedReceipt)
                _ -> pure (Right (Left ("rooted-receipt", "no FrameComplete has been issued for this session")))
        Right _ -> pure (Right (Left ("rooted-request", "the rooted request body is missing")))

forwardObservationFailure :: ByteString.ByteString -> Either Text (Maybe Text)
forwardObservationFailure raw
    | Right (RootedWire.RootedNodeObservation _ succeeded detail _) <- RootedWire.readRootedNodeObservationKernel raw =
        Right (if succeeded then Nothing else Just detail)
    | otherwise = do
        (domain, afterDomain) <- takeFrame "observation domain" raw
        (statusOrOperation, afterSecond) <- takeFrame "observation operation or status" afterDomain
        case domain of
            "hostbootstrap/forward-node-observation/v1" -> do
                (status, afterStatus) <- takeFrame "observation status" afterSecond
                (detailBytes, trailing) <- takeFrame "observation detail" afterStatus
                requireEmpty trailing
                classify status detailBytes
            "hostbootstrap/forward-descent-result/v1" -> do
                case statusOrOperation of
                    "succeeded" -> requireEmpty afterSecond >> pure Nothing
                    "failed" -> do
                        (detailBytes, trailing) <- takeFrame "descent failure detail" afterSecond
                        requireEmpty trailing
                        classify statusOrOperation detailBytes
                    _ -> Left "the forward descent observation status is unknown"
            _ -> Left "the forward observation domain is unknown"
  where
    takeFrame field bytes =
        case takeHandoffFrame bytes of
            Left failure -> Left (field <> ": " <> Text.pack (handoffErrorMessage failure))
            Right value -> Right value
    requireEmpty trailing
        | ByteString.null trailing = Right ()
        | otherwise = Left "the forward observation has trailing fields"
    classify "succeeded" _ = Right Nothing
    classify "failed" detailBytes =
        case TextEncoding.decodeUtf8' detailBytes of
            Left _ -> Left "the forward failure detail is not UTF-8"
            Right detail
                | Text.null detail -> Left "the forward failure detail is empty"
                | otherwise -> Right (Just detail)
    classify _ _ = Left "the forward observation status is unknown"

-- | Serve one catalog-selected batch using the existing rooted journal transitions.
runRecoveredChildBatchLifecycleKernel ::
    forall projectId runId planId brokerGeneration.
    HostConfig ->
    ProtectedStore ->
    ProjectSigningKey ->
    Text ->
    RecoveredRunContext projectId runId brokerGeneration ->
    RecoveredFrameTarget (Harness projectId runId) planId brokerGeneration ->
    NonEmpty.NonEmpty (RecoveredResourceRequest (Harness projectId runId) planId brokerGeneration) ->
    (Text -> ByteString.ByteString -> IO (Either Text ())) ->
    IO (Either Text ())
runRecoveredChildBatchLifecycleKernel host store key executable context target batch publishRelease = do
    brokered <- withRecoveredRunBroker context key $ \scope broker ->
        case rootRecursiveHandoffRuntimeKernel broker scope (rootBrokerRoute broker) root ProjectDestroy of
            Left failure -> pure (Left failure)
            Right runtime -> withRecoveredChildMaterialKernel store context target $ \material ->
                recoveredChildMaterialParts material $ \_ frame _ childPlan _ ->
                    case withRecoveredFrameBatchBindingKernel broker target childPlan batch $ \input package _ ->
                        withRecoveredFrameLifecycleProcessRouteKernel material input executable $ \route ->
                            withRecoveredDirectFrameSessionKernel runtime context target store $ \selection opened ->
                                serveRecoveredChildBatch store root runtime scope broker frame childPlan input package batch publishRelease selection opened $
                                    \link -> withRecoveredFrameBatchChildProcessKernel host link route 1 input package of
                        Left failure -> pure (Left (Text.pack (handoffErrorMessage failure)))
                        Right action -> action
    pure (either Left id brokered)
  where
    root = recoveredRunDestroyRoot context

runProductionMigrationChildBatchLifecycleKernel ::
    HostConfig ->
    ProtectedStore ->
    ProjectSigningKey ->
    Text ->
    RootInvocationAuthority (Production projectId) brokerGeneration verb ->
    ProductionMigrationReverseSigning projectId brokerGeneration verb ->
    CanonicalPlanSnapshot ->
    RecoveredFrameTarget (Production projectId) planId brokerGeneration ->
    NonEmpty.NonEmpty (RecoveredResourceRequest (Production projectId) planId brokerGeneration) ->
    (Text -> ByteString.ByteString -> IO (Either Text ())) ->
    IO (Either Text ())
runProductionMigrationChildBatchLifecycleKernel host store key executable root signing snapshot target batch publishRelease = do
    brokered <- withProductionMigrationReverseSigning signing $ \migration ->
        withProductionMigrationReverseBrokerKernel migration store key $ \scope broker ->
            case rootRecursiveHandoffRuntimeKernel broker scope (rootBrokerRoute broker) root verb of
                Left failure -> pure (Left failure)
                Right runtime -> withRecoveredProductionChildMaterialKernel store root snapshot target $ \material ->
                    recoveredChildMaterialParts material $ \_ frame _ childPlan _ ->
                        case withRecoveredProductionFrameBatchBindingKernel broker target childPlan batch $ \input package _ ->
                            withRecoveredProductionFrameLifecycleProcessRouteKernel verb material input executable $ \route ->
                                withRecoveredProductionDirectFrameSessionKernel runtime root snapshot target store $ \selection opened ->
                                    serveRecoveredChildBatch store root runtime scope broker frame childPlan input package batch publishRelease selection opened $
                                        \link -> withRecoveredFrameBatchChildProcessKernel host link route 1 input package of
                            Left failure -> pure (Left (Text.pack (handoffErrorMessage failure)))
                            Right action -> action
    pure (either Left (either (Left . Text.pack . handoffErrorMessage) id) brokered)
  where
    verb = Authority.rootAuthorityVerb root

serveRecoveredChildBatch ::
    forall scope rootPlanId brokerGeneration verb catalogId frame sessionId.
    ProtectedStore ->
    RootInvocationAuthority scope brokerGeneration verb ->
    RecursiveHandoffRuntime scope brokerGeneration verb ->
    HandoffScope scope ->
    RootBroker scope brokerGeneration verb ->
    Text ->
    CanonicalPlanSnapshot ->
    HandoffBindingInput ->
    RecoveryChildPackage ->
    NonEmpty.NonEmpty (RecoveredResourceRequest scope rootPlanId brokerGeneration) ->
    (Text -> ByteString.ByteString -> IO (Either Text ())) ->
    RecoveredFrameJournalSelection scope rootPlanId brokerGeneration catalogId frame sessionId ->
    RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    (BrokerLink scope brokerGeneration -> IO (Maybe ByteString.ByteString) -> IO (Either Text ())) ->
    IO (Either Text ())
serveRecoveredChildBatch store root runtime scope broker frame childPlan input package batch publishRelease selection opened launch = do
    sessionRef <- newIORef opened
    remaining <- newIORef members
    journalRef <- newIORef Nothing
    leaseRef <- newIORef Nothing
    offerRef <- newIORef Nothing
    terminalRef <- newIORef Nothing
    confirmedRef <- newIORef Nothing
    let attach attached = withRecoveredRootedFrameJournalKernel runtime root attached selection store $ \operationSession fence permit -> do
            journal <- newRootedOperationJournalKernel attached store (rootAuthorityEpoch root) operationSession fence permit
            writeIORef journalRef (Just journal)
            pure (Right ())
        serve = serveBatch attach frame (canonicalPlanSnapshotDigest childPlan) sessionRef remaining journalRef leaseRef offerRef terminalRef confirmedRef
        retain offer = writeIORef offerRef (Just offer) >> pure (Right ())
        exchange = do
            linked <- rootRecoveredFrameBrokerLinkKernel broker scope input package retain serve
            case linked of
                Left failure -> pure (Left (Text.pack (relayErrorMessage failure)))
                Right link -> launch link (readIORef confirmedRef)
    exchange `finally` (releaseLease leaseRef >> pure ())
  where
    members = NonEmpty.toList batch

    releaseLease ::
        IORef (Maybe (RootedCleanupLease scope rootPlanId brokerGeneration catalogId frame sessionId verb)) ->
        IO (Either Text ())
    releaseLease ref = mask $ \_ -> do
        retained <- atomicModifyIORef' ref (\current -> (Nothing, current))
        maybe (pure (Right ())) releaseRootedCleanupLeaseKernel retained

    serveBatch ::
        (RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb -> IO (Either Text ())) ->
        Text ->
        Text ->
        IORef (RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb) ->
        IORef [RecoveredResourceRequest scope rootPlanId brokerGeneration] ->
        IORef (Maybe (RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb)) ->
        IORef (Maybe (RootedCleanupLease scope rootPlanId brokerGeneration catalogId frame sessionId verb)) ->
        IORef (Maybe (HandoffOffer scope brokerGeneration)) ->
        IORef (Maybe (ByteString.ByteString, Text)) ->
        IORef (Maybe ByteString.ByteString) ->
        [Text] ->
        ByteString.ByteString ->
        IO (Either RelayError (Either (ByteString.ByteString, ByteString.ByteString) ByteString.ByteString))
    serveBatch attach frameName physicalPlan sessionRef remaining journalRef leaseRef offerRef terminalRef confirmedRef path request = do
        session <- readIORef sessionRef
        leased <- readIORef leaseRef
        upcoming <- readIORef remaining
        response <- newIORef Nothing
        let output signed = writeIORef response (Just signed) >> pure (Right ())
            advance signed next = advanceRootedSession sessionRef session request signed (next >> output signed)
            reply family body operation = withRootedPostOpenResponseKernel broker session family request body (\signed -> operation signed (advance signed (pure ())))
            journalAction action = do
                observed <- readIORef journalRef
                maybe (pure (Left "the recovered frame has no operation journal")) action observed
            handleOpen = withRootedOpenedResponseKernel runtime broker session store path request $ \attached signed -> do
                observed <- readIORef journalRef
                initialized <- maybe (attach attached) (const (pure (Right ()))) observed
                case initialized of
                    Left failure -> pure (Left failure)
                    Right () -> writeIORef sessionRef attached >> output signed
            handleNext member = do
                checked <- checkMemberRequest session request False
                case checked of
                    Left failure -> pure (Left failure)
                    Right () -> journalAction $ \journal -> do
                        let operation = recoveredRequestOperation member
                            expected = Just (recoveredRequestPredecessor member)
                        prepared <- prepareRootedOperationJournalKernel journal [operation]
                        case prepared of
                            Left failure -> pure (Left failure)
                            Right _ -> withJournalPreparedRootedNodeGrantKernel runtime session journal physicalPlan operation [] [] [] [] (Just expected) $ \grant ->
                                withRootedPreparedResponseKernel broker session request grant $ \signed ->
                                    withRootedCleanupLeaseForPredecessorKernel journal session operation expected $ \lease ->
                                        mask $ \_ -> writeIORef leaseRef (Just lease) >> advance signed (pure ())
            handleSettle member rest observation = do
                checked <- checkMemberRequest session request True
                case checked >> checkSettlement frameName member observation of
                    Left failure -> pure (Left failure)
                    Right () -> reply Settled (TextEncoding.encodeUtf8 (childConfigDigest observation)) $ \signed next ->
                        journalAction $ \journal -> do
                            released <- releaseLease leaseRef
                            case released of
                                Left failure -> pure (Left failure)
                                Right () ->
                                    withSettledRootedNodeKernel
                                        runtime
                                        session
                                        store
                                        (recoveredRequestOperation member)
                                        request
                                        signed
                                        ( \address checkpoint ->
                                            settleRootedReverseResourceJournalKernel
                                                journal
                                                session
                                                (Just (address, checkpoint))
                                                (recoveredRequestOperation member)
                                                TeardownReleased
                                                (recoveredRequestPredecessor member)
                                                (recoveredRequestSuccessor member)
                                        )
                                        ( \_ -> do
                                            published <- publishRelease (recoveredRequestRecordKey member) (recoveredRequestSuccessor member)
                                            case published of
                                                Left failure -> pure (Left failure)
                                                Right () -> writeIORef remaining rest >> next
                                        )
            handleClose = do
                offered <- readIORef offerRef
                case (offered, rootedSettlementSessionTokenKernel session) of
                    (Just offer, Just token) -> case renderRecoveredFrameCompletedReportKernel offer token (map recoveredRequestOperation members) of
                        Left failure -> pure (Left (Text.pack (handoffErrorMessage failure)))
                        Right report -> reply FrameComplete report $ \signed next ->
                            withRootedTerminalReportKernel
                                runtime
                                session
                                request
                                signed
                                ( \body -> journalAction $ \journal -> do
                                    closed <- closeRootedOperationJournalKernel journal
                                    either (pure . Left) (const (publishRootedLifecycleReportKernel store body)) closed
                                )
                                (\body digest -> writeIORef terminalRef (Just (body, digest)) >> next)
                    _ -> pure (Left "the recovered frame has no retained offer and attachment")
            handleReceipt = do
                terminal <- readIORef terminalRef
                case terminal of
                    Nothing -> pure (Left "the recovered frame has no published terminal report")
                    Just (report, digest) -> reply ReceiptRecorded (TextEncoding.encodeUtf8 digest) $ \signed next ->
                        withRootedReceiptConfirmationKernel
                            runtime
                            session
                            request
                            digest
                            signed
                            ( case renderLifecycleAcknowledgement report of
                                Left failure -> pure (Left (Text.pack (handoffErrorMessage failure)))
                                Right acknowledgement -> persistRootedLifecycleCompletionKernel store report acknowledgement
                            )
                            (\_ -> writeIORef confirmedRef (Just report) >> next)
        accepted <- case (leased, upcoming, forwardRequestView request) of
            (Nothing, _, Right ("open", Nothing)) -> handleOpen
            (Nothing, member : _, Right ("next", Nothing)) -> handleNext member
            (Just _, member : rest, Right ("settle", Just observation)) -> handleSettle member rest observation
            (Nothing, [], Right ("close", Nothing)) -> handleClose
            (Nothing, [], Right ("receipt", Nothing)) -> handleReceipt
            _ -> pure (Left "the recovered frame request is outside its current batch position")
        case accepted of
            Left failure -> refuseBatch failure
            Right () -> do
                signed <- readIORef response
                maybe (refuseBatch "the root did not produce a response") (pure . Right . Right) signed

    refuseBatch detail = pure (Right (Left ("recovered-frame-refused", TextEncoding.encodeUtf8 detail)))

    checkMemberRequest ::
        RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
        ByteString.ByteString ->
        Bool ->
        IO (Either Text ())
    checkMemberRequest session request settles =
        withRootedFrameSessionKernel session $ \attached _ _ _ _ path token stage ordinal predecessor -> pure $ do
            decoded <- RootedWire.rootedLifecycleRequestFromWireKernel request
            let exact p t st o prior =
                    if attached && (p, t, st, o, Just prior) == (path, token, stage, ordinal, predecessor)
                        then Right ()
                        else Left "the recovered request names another journal position"
                wrong = Left "the recovered request has the wrong family"
            RootedWire.withRootedLifecycleRequestKernel
                decoded
                (const wrong)
                (\p t st o _ prior -> if not settles && stage `elem` ["open", "settled"] then exact p t st o prior else wrong)
                (\p t st o _ prior _ -> if settles && stage == "prepared" then exact p t st o prior else wrong)
                (\_ _ _ _ _ _ _ -> wrong)
                (\_ _ _ _ _ _ -> wrong)
                (\_ _ _ _ _ _ -> wrong)

    checkSettlement frameName member wire = do
        let operation = recoveredRequestOperation member
        RootedWire.RootedReverseObservation _ observation resources <- RootedWire.readRootedReverseObservationForPlanKernel frameName operation [operation] wire
        rows <- either (Left . Text.pack . handoffErrorMessage) Right (lifecycleObservationsFromWire observation)
        case (rows, resources) of
            ([(named, "released", "none")], [RootedWire.RootedReverseResource observedFrame observedOperation before after])
                | named == operation
                , (observedFrame, observedOperation, before, after)
                    == (frameName, operation, recoveredRequestPredecessor member, recoveredRequestSuccessor member) ->
                    Right ()
            _ -> Left "the recovered release differs from the prepared resource transition"

{- | Serve one exact prepared reverse descent through the rooted frame
protocol. The root consumes pre-descent reachability itself; the child sees
only local prepared work or an already completed deeper descent. Every state
advance is retained under the prepared descent's nominal child index.
-}
withPreparedRootReverseFrameServiceKernel ::
    forall scope planId parentFrame childFrame brokerGeneration verb descentId catalogId sessionFrame sessionId result.
    ProtectedStore ->
    Word64 ->
    RecursiveHandoffRuntime scope brokerGeneration verb ->
    RootInvocationAuthority scope brokerGeneration verb ->
    RootedPlanCatalog scope planId brokerGeneration catalogId ->
    RootBroker scope brokerGeneration verb ->
    ReverseDescent () scope planId parentFrame childFrame brokerGeneration verb descentId ->
    RootedFrameSession scope planId brokerGeneration catalogId sessionFrame sessionId verb ->
    (PreDescentStep scope planId childFrame verb -> IO TeardownOutcome) ->
    ( forall grandchildFrame.
      DescentWork scope planId childFrame grandchildFrame verb ->
      IO (Either Text (SubtreeSettled scope planId grandchildFrame verb))
    ) ->
    (SubtreeSettled scope planId childFrame verb -> IO (Either Text ())) ->
    -- | The operations of a frame hosted by the named released operation.
    (Text -> Text -> Either Text [Text]) ->
    ( (HandoffOffer scope brokerGeneration -> IO (Either Text ())) ->
      ([Text] -> ByteString.ByteString -> IO (Either RelayError (Either (ByteString.ByteString, ByteString.ByteString) ByteString.ByteString))) ->
      IO result
    ) ->
    IO (Either TeardownError result)
withPreparedRootReverseFrameServiceKernel store _generation runtime rootAuthority catalog broker prepared opened runPre descend complete hostedBy use =
    case withPreparedReverseForestKernel prepared (,) of
        Left failure -> pure (Left failure)
        Right (projection, forest) -> do
            localPlanDigestRef <- newIORef Nothing
            inputs <-
                withReverseDescentProcessInputsKernel prepared $ \_package _route bindingInput _verb ->
                    writeIORef localPlanDigestRef (Just (requestedPlanRevision bindingInput)) >> pure (Right ())
            localPlanDigest <- case inputs of
                Left failure -> pure (Left failure)
                Right () -> maybe (Left "the prepared reverse descent carries no local plan digest") Right <$> readIORef localPlanDigestRef
            case localPlanDigest of
                Left failure -> pure (Left (TeardownReverseDescentRefused failure))
                Right exactLocalPlanDigest -> openService projection forest exactLocalPlanDigest
  where
    openService projection forest exactLocalPlanDigest = do
        sessionRef <- newIORef opened
        journalRef <- newIORef Nothing
        forestRef <- newIORef forest
        preparedRef <- newIORef Nothing
        offerRef <- newIORef Nothing
        descentRef <- newIORef Nothing
        terminalRef <- newIORef Nothing
        cleanupLeaseRef <- newIORef Nothing
        (Right <$> use (retain projection forestRef offerRef) (serve exactLocalPlanDigest sessionRef journalRef cleanupLeaseRef forestRef preparedRef offerRef descentRef terminalRef projection))
            `finally` (releaseCleanupLease cleanupLeaseRef >> pure ())

    releaseCleanupLease ref = mask $ \_ -> do
        retained <- atomicModifyIORef' ref (\current -> (Nothing, current))
        maybe (pure (Right ())) (releaseRootedCleanupLeaseKernel . fst) retained

    checkCleanupSettlement session request =
        withRootedFrameSessionKernel session $ \attached _ _ _ _ path token stage ordinal predecessor ->
            pure $ do
                if attached then Right () else Left "rooted cleanup lease: frame is not attached"
                decoded <- RootedWire.rootedLifecycleRequestFromWireKernel request
                RootedWire.withRootedLifecycleRequestKernel
                    decoded
                    (const outside)
                    (\_ _ _ _ _ _ -> outside)
                    ( \p t st o _ prior _ ->
                        if p == path && t == token && st == stage && o == ordinal && Just prior == predecessor
                            then Right ()
                            else Left "rooted cleanup lease: settlement has foreign coordinates"
                    )
                    (\_ _ _ _ _ _ _ -> outside)
                    (\_ _ _ _ _ _ -> outside)
                    (\_ _ _ _ _ _ -> outside)
      where
        outside = Left "rooted cleanup lease: only the current settlement releases the lock"

    retain projection forestRef offerRef offer
        | handoffChildFrame (handoffOfferBinding offer) /= teardownPlanFrameId projection =
            pure (Left "the reverse offer names another child frame")
        | otherwise = do
            present <- readIORef offerRef
            forest <- readIORef forestRef
            let binding = renderHandoffBinding (handoffOfferBinding offer)
                existing = renderHandoffBinding . handoffOfferBinding <$> present
            case decideReverseRequestKernel (teardownPlanFrameId projection) forest Nothing Nothing existing False (Left binding) of
                Left failure -> pure (Left failure)
                Right _ -> case present of
                    Nothing -> writeIORef offerRef (Just offer) >> pure (Right ())
                    Just _ -> pure (Right ())

    serve exactLocalPlanDigest sessionRef journalRef cleanupLeaseRef forestRef preparedRef offerRef descentRef terminalRef projection path request = do
        captured <- newIORef Nothing
        let release signed = writeIORef captured (Just signed) >> pure (Right ())
            finish action = do
                outcome <- action release
                case outcome of
                    Left failure -> refusedWire "rooted-refused" failure
                    Right () -> do
                        signed <- readIORef captured
                        pure $ case signed of
                            Nothing -> Right (Left ("rooted-refused", "the root produced no response"))
                            Just bytes -> Right (Right bytes)
            respond session family body after =
                finish $ \releaseSigned ->
                    withRootedPostOpenResponseKernel broker session family request body $ \signed -> do
                        after
                        advanceRootedSession sessionRef session request signed (releaseSigned signed)
            prepare session node =
                finish $ \releaseSigned -> do
                    retained <- readIORef journalRef
                    case retained of
                        Nothing -> pure (Left "the frame has no retained operation journal")
                        Just journal -> do
                            gateResult <- prepareRootedOperationJournalKernel journal [node]
                            case gateResult of
                                Left failure -> pure (Left failure)
                                Right _ -> withRootedPreparedResourcePredecessorKernel journal session node $ \predecessor ->
                                    withJournalPreparedRootedNodeGrantKernel runtime session journal exactLocalPlanDigest node [] [] [] [] (Just predecessor) $ \grant ->
                                        withRootedPreparedResponseKernel broker session request grant $ \signed ->
                                            advanceRootedSession sessionRef session request signed $
                                                if node /= "core:deploy-kind" && predecessor == Nothing
                                                    then writeIORef preparedRef (Just node) >> releaseSigned signed
                                                    else withRootedCleanupLeaseForPredecessorKernel journal session node predecessor $ \lease -> mask $ \restore -> do
                                                        writeIORef cleanupLeaseRef (Just (lease, predecessor))
                                                        restore (writeIORef preparedRef (Just node) >> releaseSigned signed) `onException` (releaseCleanupLease cleanupLeaseRef >> pure ())
        held <- readIORef cleanupLeaseRef
        let requestView = case (held, forwardRequestView request) of
                (Just _, Right ("settle", Just body)) -> Right ("settle", Just body)
                (Just _, _) -> Left "rooted cleanup lease: only settlement may follow prepared cleanup"
                (Nothing, Right ("next", Just _)) -> Left "reverse lifecycle requests cannot carry a forward effect proposal"
                (Nothing, Right ("continue-effect", _)) -> Left "reverse lifecycle requests cannot continue a forward effect"
                (Nothing, view) -> view
        case requestView of
            Left failure -> refusedWire "rooted-request" failure
            Right ("open", _) -> do
                session <- readIORef sessionRef
                finish $ \releaseSigned ->
                    withRootedOpenedResponseKernel runtime broker session store path request $ \attached signed -> do
                        retained <- readIORef journalRef
                        openedJournal <- case retained of
                            Just _ -> pure (Right ())
                            Nothing -> withRootedFrameJournalKernel runtime rootAuthority attached catalog store $ \operationSession fence permit -> do
                                journal <- newRootedOperationJournalKernel attached store (rootAuthorityEpoch rootAuthority) operationSession fence permit
                                writeIORef journalRef (Just journal)
                                pure (Right ())
                        case openedJournal of
                            Left failure -> pure (Left failure)
                            Right () -> do
                                writeIORef sessionRef attached
                                releaseSigned signed
            Right ("next", _) -> do
                session <- readIORef sessionRef
                forest <- readIORef forestRef
                let decision = do
                        decoded <- RootedWire.rootedLifecycleRequestFromWireKernel request
                        decideReverseRequestKernel (teardownPlanFrameId projection) forest Nothing Nothing Nothing False (Right decoded)
                case decision of
                    Left failure -> refusedResponseWith respond session failure
                    Right _ -> answerNext respond prepare forestRef descentRef session forest
            Right ("settle", Just observation) -> do
                session <- readIORef sessionRef
                forest <- readIORef forestRef
                preparedNode <- readIORef preparedRef
                let decision = do
                        decoded <- RootedWire.rootedLifecycleRequestFromWireKernel request
                        result <- decideReverseRequestKernel (teardownPlanFrameId projection) forest preparedNode Nothing Nothing False (Right decoded)
                        maybe (Left "the rooted settlement produced no successor") Right result
                case decision of
                    Left failure -> refusedWire "rooted-settle" failure
                    Right (node, outcome, resources, successor) -> case releaseEvidence (teardownPlanVerbName projection == "destroy") (held >>= snd) outcome resources of
                        Left failure -> refusedWire "rooted-settle" failure
                        Right evidence ->
                            finish $ \releaseSigned ->
                                withRootedPostOpenResponseKernel broker session Settled request (TextEncoding.encodeUtf8 (childConfigDigest observation)) $ \signed -> do
                                    checked <- checkCleanupSettlement session request
                                    case checked of
                                        Left failure -> pure (Left failure)
                                        Right () -> do
                                            released <- releaseCleanupLease cleanupLeaseRef
                                            case released of
                                                Left failure -> pure (Left failure)
                                                Right () -> withSettledRootedNodeKernel
                                                    runtime
                                                    session
                                                    store
                                                    node
                                                    request
                                                    signed
                                                    ( \settlementKey settlementRow -> do
                                                        retained <- readIORef journalRef
                                                        case retained of
                                                            Nothing -> pure (Left "the frame has no retained operation journal")
                                                            Just journal -> case evidence of
                                                                Nothing -> settleRootedReverseOperationJournalKernel journal node outcome
                                                                Just (previous, next) -> do
                                                                    -- Hosted records go first: a retry skips the ones already released.
                                                                    carried <- case hostedBy (childFrameName projection) node of
                                                                        Left failure -> pure (Left failure)
                                                                        Right hosted -> releaseHostedResourceRecordsKernel journal session node hosted
                                                                    case carried of
                                                                        Left failure -> pure (Left failure)
                                                                        Right () -> settleRootedReverseResourceJournalKernel journal session (Just (settlementKey, settlementRow)) node outcome previous next
                                                    )
                                                    $ \_ -> mask $ \_ ->
                                                        advanceRootedSession sessionRef session request signed $ do
                                                            writeIORef forestRef successor
                                                            writeIORef preparedRef Nothing
                                                            releaseSigned signed
            Right ("descend-result", Just observation) -> do
                session <- readIORef sessionRef
                pending <- readIORef descentRef
                forest <- readIORef forestRef
                let decision = do
                        decoded <- RootedWire.rootedLifecycleRequestFromWireKernel request
                        decideReverseRequestKernel (teardownPlanFrameId projection) forest Nothing (fst <$> pending) Nothing False (Right decoded)
                case decision of
                    Left failure -> refusedWire "rooted-descent" failure
                    Right _ -> case pending of
                        Nothing -> refusedWire "rooted-descent" "no completed descent awaits this result"
                        Just (_, successor) ->
                            finish $ \releaseSigned ->
                                withRootedPostOpenResponseKernel broker session Settled request (TextEncoding.encodeUtf8 (childConfigDigest observation)) $ \signed ->
                                    withSettledRootedNodeKernel runtime session store ("descent/" <> childFrameName projection) request signed (\_ _ -> pure (Right ())) $ \_ -> do
                                        writeIORef forestRef successor
                                        writeIORef descentRef Nothing
                                        advanceRootedSession sessionRef session request signed (releaseSigned signed)
            Right ("close", _) -> do
                session <- readIORef sessionRef
                forest <- readIORef forestRef
                offered <- readIORef offerRef
                case completedProof projection forest of
                    Left failure -> refusedResponseWith respond session failure
                    Right settled -> case do
                        decoded <- RootedWire.rootedLifecycleRequestFromWireKernel request
                        decideReverseRequestKernel (teardownPlanFrameId projection) forest Nothing Nothing (renderHandoffBinding . handoffOfferBinding <$> offered) False (Right decoded) of
                        Left failure -> refusedResponseWith respond session failure
                        Right _ -> case offered of
                            Nothing -> refusedResponseWith respond session "the frame requested completion before its admitted offer was retained"
                            Just offer -> case reverseReport prepared offer settled of
                                Left failure -> refusedResponseWith respond session failure
                                Right report ->
                                    finish $ \releaseSigned ->
                                        withRootedPostOpenResponseKernel broker session FrameComplete request report $ \signed ->
                                            withRootedTerminalReportKernel
                                                runtime
                                                session
                                                request
                                                signed
                                                ( \body -> do
                                                    retained <- readIORef journalRef
                                                    case retained of
                                                        Nothing -> pure (Left "the frame has no retained operation journal")
                                                        Just journal -> do
                                                            closed <- closeRootedOperationJournalKernel journal
                                                            case closed of
                                                                Left failure -> pure (Left failure)
                                                                Right () -> publishRootedLifecycleReportKernel store body
                                                )
                                                $ \published completion -> do
                                                    writeIORef terminalRef (Just (published, completion, settled))
                                                    advanceRootedSession sessionRef session request signed (releaseSigned signed)
            Right ("receipt", _) -> do
                session <- readIORef sessionRef
                terminal <- readIORef terminalRef
                forest <- readIORef forestRef
                let decision = do
                        decoded <- RootedWire.rootedLifecycleRequestFromWireKernel request
                        decideReverseRequestKernel (teardownPlanFrameId projection) forest Nothing Nothing Nothing (maybe False (const True) terminal) (Right decoded)
                case decision of
                    Left failure -> refusedWire "rooted-receipt" failure
                    Right _ -> case terminal of
                        Nothing -> refusedWire "rooted-receipt" "no FrameComplete has been issued for this session"
                        Just (report, completion, settled) ->
                            finish $ \releaseSigned ->
                                withRootedPostOpenResponseKernel
                                    broker
                                    session
                                    ReceiptRecorded
                                    request
                                    (TextEncoding.encodeUtf8 completion)
                                    $ \signed ->
                                        withRootedReceiptConfirmationKernel
                                            runtime
                                            session
                                            request
                                            completion
                                            signed
                                            ( case renderLifecycleAcknowledgement report of
                                                Left failure -> pure (Left (Text.pack (handoffErrorMessage failure)))
                                                Right acknowledgement -> do
                                                    received <- persistRootedLifecycleCompletionKernel store report acknowledgement
                                                    case received of
                                                        Left failure -> pure (Left failure)
                                                        Right () -> complete settled
                                            )
                                            $ \_ ->
                                                advanceRootedSession sessionRef session request signed (releaseSigned signed)
            Right _ -> refusedWire "rooted-request" "the rooted request body is missing"

    answerNext respond prepare forestRef descentRef session forest =
        eliminateTeardownProgress
            (nextTeardownWork forest)
            (const (refusedResponseWith respond session "the frame is complete; CloseFrame is required"))
            ( \point ->
                withTeardownAuthorization
                    point
                    ( \pre -> do
                        outcome <- runPre pre
                        let successor = attemptPreDescentStep pre outcome
                        writeIORef forestRef successor
                        case outcome of
                            TeardownFailed detail -> refusedResponseWith respond session (Text.pack detail)
                            _ -> answerNext respond prepare forestRef descentRef session successor
                    )
                    ( \_ teardownWork ->
                        eliminateTeardownWork
                            teardownWork
                            ( \local ->
                                case lookup (localWorkKey local) (teardownForestFailures forest) of
                                    Just detail -> refusedResponseWith respond session detail
                                    Nothing -> prepare session (localWorkKey local)
                            )
                            ( \descentWork -> do
                                child <- descend descentWork
                                case child of
                                    Left failure -> refusedResponseWith respond session failure
                                    Right settled -> case settleDescentWork descentWork settled of
                                        Left failure -> refusedResponseWith respond session (Text.pack (teardownErrorMessage failure))
                                        Right successor -> case renderSettled settled of
                                            Left failure -> refusedResponseWith respond session failure
                                            Right observations -> do
                                                writeIORef descentRef (Just (observations, successor))
                                                respond session Descend (framedText (descentWorkChildFrame descentWork) <> framedBytes observations) (pure ())
                            )
                    )
            )

    releaseEvidence destroying predecessor outcome resources =
        case (outcome, predecessor, resources) of
            (TeardownReleased, Just expected, [RootedWire.RootedReverseResource _ _ previous successor])
                | previous == expected -> Right (Just (previous, successor))
            -- A record an earlier @down@ released has no transition left.
            (TeardownReleased, Just expected, []) | destroying, resourceRecordReleasedKernel expected -> Right Nothing
            (TeardownReleased, Just _, _) -> Left "the released resource differs from its prepared predecessor"
            (_, _, []) -> Right Nothing
            _ -> Left "the resource transition does not match the prepared release"

    completedProof projection forest =
        eliminateTeardownProgress
            (nextTeardownWork forest)
            (either (Left . Text.pack . teardownErrorMessage) Right . verifySubtreeSettled projection)
            (const (Left "the frame requested completion before its exact work settled"))

    reverseReport descent offer settled = do
        origin <-
            renderPreparedReverseTerminalOriginKernel
                descent
                (renderHandoffBinding (handoffOfferBinding offer))
        observations <- renderSettled settled
        either
            (Left . Text.pack . handoffErrorMessage)
            Right
            (renderReverseCompletedLifecycleReport origin observations)

    renderSettled settled =
        either
            (Left . Text.pack . teardownErrorMessage)
            Right
            ( renderTeardownObservations
                [(Text.pack (operationKeyText key), outcome) | (key, outcome) <- subtreeSettledTerminalObservations settled]
            )

    childFrameName = teardownPlanFrameId
    framedText = framedBytes . TextEncoding.encodeUtf8
    framedBytes bytes =
        LazyByteString.toStrict . Builder.toLazyByteString $
            Builder.word64BE (fromIntegral (ByteString.length bytes)) <> Builder.byteString bytes
    refusedResponseWith respond session detail = respond session Refused (TextEncoding.encodeUtf8 detail) (pure ())
    refusedWire family detail = pure (Right (Left (TextEncoding.encodeUtf8 family, TextEncoding.encodeUtf8 detail)))

withRootedForwardReportOrigin ::
    RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId VerbUp ->
    HandoffOffer scope brokerGeneration ->
    (ByteString.ByteString -> IO (Either Text ())) ->
    IO (Either Text ())
withRootedForwardReportOrigin session offer use =
    withRootedFrameSessionKernel session $ \_ _ _ _ _ _ token _ _ _ ->
        use
            ( LazyByteString.toStrict . Builder.toLazyByteString . foldMap framed $
                [ "forward-terminal-origin-v1"
                , renderHandoffBinding (handoffOfferBinding offer)
                , TextEncoding.encodeUtf8 token
                , "1"
                , "2"
                , "3"
                , "up"
                , "execute"
                , "teardown"
                ]
            )
  where
    framed bytes = Builder.word64BE (fromIntegral (ByteString.length bytes)) <> Builder.byteString bytes

advanceRootedSession ::
    IORef (RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb) ->
    RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    ByteString.ByteString ->
    ByteString.ByteString ->
    IO (Either Text ()) ->
    IO (Either Text ())
advanceRootedSession ref session request signed next =
    withAdvancedRootedFrameSessionKernel session request signed $ \advanced ->
        writeIORef ref advanced >> next

forwardFrameNodes :: ProjectPlan scope specDigest planId configId cfg -> Text -> [(Text, [Text], [Text])]
forwardFrameNodes childPlan child =
    [ ( Text.pack (operationKeyText (plannedStepOperationKey planned))
      , [Text.pack (operationKeyText dependency) | (dependency, _) <- plannedStepDependencyOperations planned]
      , map (Text.pack . operationKeyText) (plannedStepProjectedOperationKeys planned)
      )
    | planned <- NonEmpty.toList (forward childPlan)
    , plannedStepFrameId planned == child
    ]

{- | The dependency keys of every node placed in the named child frame or below it,
which are the only provider packages a descent into that child may carry.
-}
childSubtreeDependencyKeys :: ProjectPlan scope specDigest planId configId cfg -> Text -> [Text]
childSubtreeDependencyKeys plan =
    subtreeDependencyKeysKernel
        [(parent, child) | (parent, child, _) <- topologyDescentEdges (topology plan)]
        [ (plannedStepFrameId planned, [Text.pack (operationKeyText dependency) | (dependency, _) <- plannedStepDependencyOperations planned])
        | planned <- NonEmpty.toList (forward plan)
        ]

forwardFrameDescents :: ProjectPlan scope specDigest planId configId cfg -> Text -> [Text]
forwardFrameDescents plan frame = [child | (parent, child, _) <- topologyDescentEdges (topology plan), parent == frame]

forwardRequestView :: ByteString.ByteString -> Either Text (Text, Maybe ByteString.ByteString)
forwardRequestView request = do
    decoded <- RootedWire.rootedLifecycleRequestFromWireKernel request
    RootedWire.withRootedLifecycleRequestKernel
        decoded
        (const (Right ("open", Nothing)))
        (\_ _ _ _ _ _ -> Right ("next", RootedWire.rootedNextNodeEffectProposalKernel decoded))
        ( \_ _ _ _ _ _ body -> do
            successor <- RootedWire.readRootedEffectSuccessorBodyKernel body
            let family = case successor of Nothing -> "settle"; Just _ -> "continue-effect"
            Right (family, Just body)
        )
        (\_ _ _ _ _ _ body -> Right ("descend-result", Just body))
        (\_ _ _ _ _ _ -> Right ("close", Nothing))
        (\_ _ _ _ _ _ -> Right ("receipt", Nothing))

withAdmittedForwardProposal ::
    RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId VerbUp ->
    [Text] ->
    ByteString.ByteString ->
    Maybe ByteString.ByteString ->
    (Maybe [(Text, Text, Text)] -> IO (Either Text ())) ->
    IO (Either Text ())
withAdmittedForwardProposal _ _ _ Nothing use = use Nothing
withAdmittedForwardProposal session envelope raw (Just proposal) use =
    withRootedFrameSessionKernel session $ \attached _ _ _ _ path token stage ordinal predecessor ->
        case admitted attached path token stage ordinal predecessor of
            Left failure -> pure (Left failure)
            Right effects -> use (Just effects)
  where
    admitted attached path token stage ordinal predecessor = do
        decoded <- RootedWire.rootedLifecycleRequestFromWireKernel raw
        RootedWire.withRootedLifecycleRequestKernel
            decoded
            (const outside)
            ( \p s st o _ prior ->
                if attached
                    && envelope == path
                    && p == path
                    && s == token
                    && st == stage
                    && o == ordinal
                    && Just prior == predecessor
                    && stage `elem` ["open", "settled"]
                    && ordinal < maxBound
                    then Right ()
                    else Left "forward effect proposal: the request is outside the current next-node position"
            )
            (\_ _ _ _ _ _ _ -> outside)
            (\_ _ _ _ _ _ _ -> outside)
            (\_ _ _ _ _ _ -> outside)
            (\_ _ _ _ _ _ -> outside)
        if RootedWire.rootedNextNodeEffectProposalKernel decoded == Just proposal
            then Right ()
            else Left "forward effect proposal: the proposal differs from the request"
        effects <- readEffectProposalsKernel proposal
        pure [(operation, phase, digest) | (GateOperationKey operation, GateUnknownPhase phase, GateCallDigest digest) <- effects]
    outside = Left "forward effect proposal: expected a next-node request"

{- | Terminalize only a sealed root reverse entry. The entry supplies the exact
plan/current-frame pair; destroy is promoted to its unique-root proof here,
before the durable Mode kernel can mutate the retained intent.
-}
terminalizeRootReverseLifecycleEntryKernel ::
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    BoundRunLease (Production projectId) specDigest planDigest brokerGeneration ->
    VerifiedAllSessionsClosed (Production projectId) planId ->
    SubtreeSettled (Production projectId) planId frame verb ->
    LifecycleEntry (Production projectId) planId frame brokerGeneration verb ->
    IO (Either String ())
terminalizeRootReverseLifecycleEntryKernel store project lease sessions settled entry =
    case entry of
        RootDownLifecycleEntry _ verb plan lifecycleContext _ _ _ _ _ ->
            validateRoot lifecycleContext $ \current ->
                case validateRootSubtreeSettled plan current settled of
                    Left failure -> pure (Left (show failure))
                    Right () -> terminalize verb Nothing
        RootDestroyLifecycleEntry root verb plan lifecycleContext _ _ _ _ _ ->
            validateRoot lifecycleContext $ \current ->
                case validateRootSubtreeSettled plan current settled of
                    Left failure -> pure (Left (show failure))
                    Right () -> case verifyDestroySettled plan current settled of
                        Left failure -> pure (Left (show failure))
                        Right destroy ->
                            case authorizeProductionDestroy root lease sessions destroy of
                                Left failure -> pure (Left (Text.unpack (modeErrorMessage failure)))
                                Right closure ->
                                    terminalize verb (Just closure)
        RootUpLifecycleEntry{} -> refused "root Up"
  where
    validateRoot context use =
        case withValidatedRootLifecycleContext context $ \_ _ current _ _ -> use current of
            Left failure -> pure (Left (lifecycleContextErrorMessage failure))
            Right result -> result
    terminalize verb proof =
        either (Left . Text.unpack . modeErrorMessage) Right
            <$> terminalizeExistingBoundReverseRootKernel store project verb lease sessions settled proof
    refused owner = pure (Left ("reverse terminalization: " ++ owner ++ " is not a root reverse entry"))

-- End reverse terminalization kernel ------------------------------------------

{- | Observe each guest alias the root plan itself declares.

The alias and share records are read from the protected store at this call
and the target is built from the admitted plan alone; a plan that declares no
alias probe observes nothing.
-}

{- | The exact plan-derived prerequisites of one granted node and the rows they
recheck against.

The admitted plan alone selects them: each direct dependency that is a plan
resource, and the node itself when it is one; no child data adds, omits or
reorders an identity. Each identity uses the root's retained observation from
an earlier settlement, or else the current record, read here. A resource with no
record at all carries no root evidence to recheck and is left to its node's own
readiness probe. So is the node's own released record, which a destroy leaves and
which only a strictly newer generation may replace at settlement. Any other
recorded one must still be the current, unreleased row, which
is checked here so an ordinary refusal leaves the operation journal closable,
and again in the entry that publishes Unknown.
-}
rootedNodePrerequisites ::
    ProtectedStore ->
    ProjectPlan scope specDigest planId configId cfg ->
    Text ->
    [Text] ->
    [RootedResourceObservation] ->
    IO (Either Text ([RootProbeIdentity], [RootedResourceObservation]))
rootedNodePrerequisites store childPlan node dependencies retained =
    case (,) <$> fmap concat (traverse identityOf dependencies) <*> identityOf node of
        Left failure -> pure (Left failure)
        Right (required, target) -> do
            let unretained = [identity | identity <- required ++ target, either (const True) (const False) (selectRootedProbeObservationsKernel store [identity] retained)]
            entered <- withProtectedEntry store $ \protected -> do
                rows <- traverse (\identity -> (,) identity <$> current protected identity) unretained
                let released = [identity | (identity, Right row) <- rows, identity `notElem` required, rootedProbeRecordReleasedKernel identity row]
                    absent = released ++ [identity | (identity, Left _) <- rows]
                    selected = filter (`notElem` absent) (required ++ target)
                    observations = retainRootedResourceObservationsKernel [row | (identity, Right row) <- rows, identity `notElem` released] retained
                case selectRootedProbeObservationsKernel store selected observations of
                    Left failure -> pure (Right (Left failure))
                    Right chosen -> do
                        checked <- traverse (uncurry (validateRootedProbePrerequisiteInEntryKernel protected)) (zip selected chosen)
                        pure (Right (sequence_ checked >> Right (selected, observations)))
            pure $ case entered of
                Left failure -> Left (protectedErrorMessage failure)
                Right outcome -> outcome
  where
    identityOf key = case [planned | planned <- NonEmpty.toList (forward childPlan), Text.pack (operationKeyText (plannedStepOperationKey planned)) == key] of
        [planned] -> case plannedRootProbeIdentitiesKernel childPlan planned key of
            Right (identity, _) -> Right [identity]
            Left (PlanResourceKindMismatch _ "managed resource") -> Right []
            -- A chart step without a chart declaration is not a plan resource.
            Left (PlanResourceBindingMismatch "chart workload declaration count" _ _) -> Right []
            Left failure -> Left (Text.pack (show failure))
        _ -> Left ("the node is not exactly one admitted plan node: " <> key)
    current protected identity =
        let (digest, frame, operation, _) = rootProbeIdentityCoordinatesKernel identity
         in observeRootedResourceInEntryKernel protected frame digest operation

{- | The frame through which the root reaches its plan's cluster: the guest of
the root plan's own admitted share provider, or the root's own frame when the
plan has no guest provider.
-}
rootedClusterRoute :: ProjectPlan scope specDigest planId configId cfg -> Either Text (Maybe LiftContext)
rootedClusterRoute plan =
    case [ identity
         | node <- NonEmpty.toList (forward plan)
         , Right (identity, _) <- [plannedRootProbeIdentitiesKernel plan node (Text.pack (operationKeyText (plannedStepOperationKey node)))]
         , rootProbeIdentityFamilyKernel identity == RootDurableShareProbe
         ] of
        [] -> Right Nothing
        [share] -> do
            provider <- shown (rootShareProviderProbeIdentityKernel plan share)
            description <- shown (withRootProviderProbeDescriptionKernel plan provider id)
            Right $ case description of
                ClusterObjectStep.DirectProviderProbe{} -> Nothing
                ClusterObjectStep.IncusProviderProbe name image _ _ _ _ _ -> guest ProviderIncus (IncusVM (Text.unpack name) (Text.unpack image)) name
                ClusterObjectStep.LimaProviderProbe name _ _ _ _ _ -> guest ProviderLima (IncusVM (Text.unpack name) "unused") name
                ClusterObjectStep.Wsl2ProviderProbe name _ _ _ _ _ -> guest ProviderWsl2 (IncusVM (Text.unpack name) "unused") name
        _ -> Left "rooted cluster route: the admitted plan declares more than one durable share"
  where
    shown = either (Left . ("rooted cluster route: " <>) . Text.pack . show) Right
    guest kind incus name =
        let vm = Text.unpack name
         in Just (providerLiftContext (selectProviderKind kind (VMHandles incus (LimaVM vm) (Wsl2VM vm) "hostbootstrap")))

{- | Whether the root can read a cluster object declared in a frame. A Direct
host descends only into a container, whose paths the root cannot name, so on a
plan with an admitted Direct provider the root reads objects of its own frame
only. A declaration in the container still names the object for the reverse that
runs there.
-}
rootReachesClusterFrame :: ProjectPlan scope specDigest planId configId cfg -> Text -> Bool
rootReachesClusterFrame plan frame = not (any direct nodes) || frame == plannedStepFrameId (NonEmpty.head (forward plan))
  where
    nodes = NonEmpty.toList (forward plan)
    direct node = not (null [() | ClusterObjectStep.DirectProviderProbe{} <- ClusterObjectStep.stepProviderProbeDescriptions (plannedStepStepKernel node)])

{- | Observe, at the root, each plan-owned cluster, object store, registry and
chart workload the granted node depends on. The object is read through the plan-derived route only: shipped to the
provider guest that holds the cluster, or read in the root's own frame. The
cluster and the registry have managed records, which must be current around the
query; the object store and the chart workload have none, so the cluster's own
answer for the declared object is the whole observation. A
workload behind a guest frame must declare its object; an undeclared one in the
root's own frame crosses no boundary and is left to the node's own readiness
probe, as is a declared one in a frame the root cannot reach.
-}
observeDependedClusterObjects ::
    HostConfig ->
    SelfRef ->
    ProtectedStore ->
    Maybe LiftContext ->
    (Text -> Bool) ->
    ProjectPlan scope specDigest planId configId cfg ->
    [Text] ->
    IO (Either Text ())
observeDependedClusterObjects cfg self store route rootReaches childPlan dependencies =
    runExceptT (mapM_ observeOne targets)
  where
    -- The nodes that acquire a managed record for their declared object.
    recorded = ["core:deploy-kind", "project:deploy-registry"]
    targets =
        [ (node, key)
        | node <- NonEmpty.toList (forward childPlan)
        , let key = Text.pack (operationKeyText (plannedStepOperationKey node))
        , key `elem` ["core:deploy-kind", "project:deploy-object-store", "project:deploy-registry", "core:deploy-chart"]
        , key `elem` dependencies
        ]
    observeOne (node, key) = do
        (identity, _) <- either (throwE . Text.pack . show) pure (plannedRootProbeIdentitiesKernel childPlan node key)
        case (withRootClusterObjectProbeDescriptionKernel childPlan identity id, route) of
            (Left _, Nothing) -> pure ()
            (Left failure, Just _) ->
                throwE ("rooted cluster object observation: the workload behind the guest frame declares no object: " <> Text.pack (show failure))
            (Right description, _)
                | not (rootReaches (plannedStepFrameId node)) -> pure ()
                | key `elem` recorded -> do
                    observed <- lift (observeRootedClusterObjectKernel store childPlan identity (observeDeclaredClusterObject cfg self route))
                    either throwE (const (pure ())) observed
                | otherwise -> do
                    observed <- lift (observeDeclaredClusterObject cfg self route description)
                    either (throwE . ("rooted cluster object observation: the cluster did not report the declared object: " <>)) (const (pure ())) observed

-- | The one native query for a declared object, through the closed route.
observeDeclaredClusterObject ::
    HostConfig -> SelfRef -> Maybe LiftContext -> ClusterObjectStep.ClusterObjectProbeDescription -> IO (Either Text ClusterObjectIdentity)
observeDeclaredClusterObject cfg self route (ClusterObjectStep.ClusterObjectProbeDescription state cluster namespace kindName name) =
    case kind of
        Nothing -> pure (Left ("the declared object kind is not closed: " <> kindName))
        Just objectKind -> case route of
            Nothing -> observeClusterObject cfg state (Text.unpack cluster) namespace objectKind name
            Just context -> case encodeShippedClusterObjectRequest state (Text.unpack cluster) namespace objectKind name of
                Left failure -> pure (Left failure)
                Right request -> observeShippedClusterObjectAt cfg self context request
  where
    kind = case kindName of
        "deployment" -> Just ClusterDeployment
        "statefulset" -> Just ClusterStatefulSet
        "namespace" -> Just ClusterNamespace
        _ -> Nothing

observePlannedRootAliases ::
    HostConfig -> SelfRef -> ProtectedStore -> ProjectPlan scope specDigest planId configId cfg -> IO (Either Text ())
observePlannedRootAliases cfg self store plan = case plannedRootAliasProbeIdentitiesKernel plan of
    Left failure -> pure (Left (Text.pack (show failure)))
    Right identities -> runExceptT (mapM_ observeOne identities)
  where
    observeOne identity = do
        share <- either (throwE . Text.pack . show) pure (rootAliasShareProbeIdentityKernel plan identity)
        entered <- lift (withProtectedEntry store (\protected -> Right . sequence <$> traverse (current protected) [identity, share]))
        rows <- case entered of
            Left failure -> throwE (protectedErrorMessage failure)
            Right (Left failure) -> throwE failure
            Right (Right rows) -> pure rows
        target <- either (throwE . Text.pack . show) pure (rootedAliasTarget store plan identity rows)
        observed <- lift (observeRootedAlias cfg self store target)
        either (throwE . Text.pack . show) (const (pure ())) observed
    current protected identity =
        let (digest, frame, operation, _) = rootProbeIdentityCoordinatesKernel identity
         in observeRootedResourceInEntryKernel protected frame digest operation
