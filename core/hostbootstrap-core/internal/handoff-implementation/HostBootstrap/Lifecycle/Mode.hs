{-# LANGUAGE ExistentialQuantification #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE KindSignatures #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}
{-# LANGUAGE ScopedTypeVariables #-}

{- | Project-wide lifecycle mode, run leases, and the lifecycle-profile openers
(§ EE and the lifecycle-modes-and-run-leases phase).

A project is in exactly one mode at a time — Production or one Harness run — and
that exclusion is a single protected record both openers contend on.  Production
retains its mode across @down@; a Harness run releases its mode only after
terminal close.  Neither profile can slip between a precondition check and
ownership, because the check is re-run inside the same compare-and-swap that
takes the mode.

The run lease is the second half. An opener records an 'UnboundRunLease' before
it has a plan; only after the plan snapshot is persisted and verified can the
fresh-only 'bindRunLease' produce the 'BoundRunLease' that every later effect
requires. Existing Production admission is read-only and is exposed only by
@withBoundPlanSnapshot@ in "HostBootstrap.ProjectPlan.Snapshot"; abandoned
Harness leases are classified by the sweep. A crash therefore always leaves a
durable, classifiable lease rather than an opaque lock directory:

* an unbound incomplete lease can be closed by the sweep once
  'verifyUnboundLeaseHasNoEffects' proves it recorded no effect;
* a bound incomplete lease is reopened through 'withAbandonedHarnessRun', which
  rechecks it, reads back its snapshot, classifies its durable invocation record,
  and yields @destroy@-only recovery and close authority on a fresh broker
  generation. A new run is not allocated until every old lease closes.

That is the direct replacement for the bare @createDirectory@ ownership claim
whose crash left @.test_data@ and @.test_data.hostbootstrap-run-owner@ behind
with no way to tell a dead predecessor from a live one.

This module is also the public plan-bound lifecycle facade. It exposes the
opaque 'AcquisitionJournal' and 'LifecycleCursor', current-phase discovery, and
the two legal cursor successors. "HostBootstrap.Lifecycle.Session" owns their
protected keys, canonical codecs, exact-source checks, and compare-and-swap
implementation; callers do not assemble those durable bindings here.
-}
module HostBootstrap.Lifecycle.Mode (
    -- * Run identity
    RunId,
    runIdText,

    -- * Modes
    ProductionMode,
    HarnessMode,
    ProjectModeLease,
    projectModeLeaseName,
    projectModeLeaseEpoch,
    ActiveProjectMode,
    activeProjectModeEpoch,
    productionActiveMode,
    harnessActiveMode,

    -- * Plan snapshots
    VerifiedPlanSnapshot,
    planSnapshotRunText,
    planSnapshotProjectName,
    planSnapshotStoreIdentity,
    planSnapshotRevision,
    planSnapshotSpecDigest,
    planSnapshotPlanDigest,
    planSnapshotConfigDigest,
    planSnapshotCanonicalBytes,
    VerifiedResourceRecordSet,
    recordSetDigest,
    withVerifiedResourceRecordSet,
    PlanSnapshotView,
    planSnapshotViewRevision,
    planSnapshotViewSpecDigest,
    planSnapshotViewPlanDigest,
    planSnapshotViewConfigDigest,
    planSnapshotViewCanonicalBytes,
    inspectPlanSnapshot,
    persistCanonicalPlanSnapshot,
    verifyPlanSnapshot,
    verifyIndexedPlanSnapshot,
    validateFreshPlanSnapshotEvidence,
    validateRestartedPlanSnapshotEvidence,
    persistAndVerifyIndexedPlanSnapshotKernel,

    -- * Run leases
    UnboundRunLease,
    unboundRunLeaseRunText,
    BoundRunLease,
    boundRunLeaseRunText,
    RunIdentity,
    boundRunLeaseIdentity,
    boundRunLeaseSpecDigest,
    boundRunLeasePlanDigest,
    AcquisitionJournal,
    acquisitionJournalStableScope,
    acquisitionJournalSnapshotDigest,
    acquisitionJournalRunLease,
    acquisitionJournalBrokerGeneration,
    acquisitionJournalRecordVersion,
    acquisitionJournalRootVerb,
    withAcquisitionJournalPhase,
    withAcquisitionJournal,
    validateBoundRunLeaseAcquisitionJournal,
    LifecycleCursor,
    lifecycleCursorFrame,
    lifecycleCursorRecordVersion,
    lifecycleCursorVerb,
    lifecycleCursorPhase,
    lifecycleCursorMatchesCommandAuthority,
    validateCurrentLifecycleCursor,
    withLifecyclePrepareEntry,
    withLifecycleCursor,
    withCurrentLifecycleCursor,
    withExecuteLifecycleCursor,
    withTeardownLifecycleCursor,
    NormalActiveRecovery,
    normalActiveRecoveryRunText,
    bindRunLease,
    bindRunLeaseWithPlanRecovery,
    LeaseConflict,
    leaseConflictMessage,

    -- * Bound-invocation recovery
    BoundInvocationRecovery,
    boundInvocationRecoveryRunText,
    boundInvocationRecoveryRevisionKind,
    withBoundPlanSnapshotKernel,
    withFreshExistingBoundReverseRootKernel,
    withResumedExistingBoundReverseRootKernel,
    terminalizeExistingBoundReverseRootKernel,
    recordRootReverseSessionKernel,
    recordRootReachSessionKernel,
    readRootReverseOutcomeKernel,
    OpenRevisionRecovery,
    openRevisionRecoveryRunText,
    OpenRevisionKind (..),
    openRevisionKind,
    HarnessBoundRecovery (..),
    InvocationCloseKey,
    mkInvocationCloseKey,
    invocationCloseKeyText,
    recordProductionInvocationAcknowledgment,
    readRecordedOpenRevisionKind,

    -- * Lifecycle profiles
    LifecycleProfile,
    lifecycleProfileName,
    lifecycleProfileEpoch,
    lifecycleProfileProjectName,
    lifecycleProfileStoreIdentity,
    lifecycleProfileRetainedPlanDigest,
    withProductionLifecycleProfile,
    withHarnessLifecycleProfile,
    RecoveredProductionLifecycleProfile,
    recoveredProductionProfileRunText,
    recoveredProductionProfileProjectName,
    recoveredProductionProfileStoreIdentity,
    recoveredProductionProfileRevision,
    recoveredProductionProfileSpecDigest,
    recoveredProductionProfilePlanDigest,
    recoveredProductionProfileConfigDigest,
    recoveredProductionProfileCanonicalBytes,
    recoveredProductionProfileEpoch,
    recoveredProductionProfileRevisionKind,
    withRecoveredProductionLifecycleProfile,

    -- * Plan migration
    StableMigrationKey,
    stableMigrationKeyText,
    ProspectivePlanSnapshot,
    prospectiveSnapshotKey,
    prospectiveSnapshotSpecDigest,
    prospectiveSnapshotPlanDigest,
    prospectiveSnapshotConfigDigest,
    prospectiveSnapshotCanonicalBytes,
    ProjectUpMigrationProfile,
    migrationProfileRun,
    migrationProfileOldSpecDigest,
    migrationProfileOldPlanDigest,
    migrationProfileEpoch,
    withProjectUpMigrationProfile,
    recoveredProjectUpCandidateDiffers,
    withActivatedRecoveredProductionMigration,
    withResumedProductionMigrationUp,
    validateProductionMigrationReverseRoute,
    withPreparedProductionMigrationReverse,
    ProductionMigrationReverseSigning,
    withProductionMigrationReverseSigning,
    settleEmptyProductionMigrationReverseKernel,
    settleLocalProductionMigrationReverseKernel,
    withProspectiveMigrationPlan,
    withCompletedMigrationPlan,
    CompletedMigrationRecoveryProfile,
    FrozenMigrationRunLease,
    frozenMigrationKey,
    frozenMigrationRecordSetDigest,
    frozenMigrationRun,
    withPlanMigration,
    withDurableFrozenMigration,
    withRecoveredMigrationPlanSnapshot,
    withFrozenMigrationResourceSet,
    RecoveredProjectFrame,
    recoveredFrameName,
    recoveredFrameParent,
    recoveredFrameAdapter,
    withRecoveredProjectFrames,
    withMigratedRecoveredProjectFrames,
    withRecoveredChildProjectionBinding,
    decodeRecoveryAdapterWire,
    isRecoveryAdapterWire,
    RecoveredResourceExecutor,
    RecoveredFrameTarget,
    RecoveredResourceRequest,
    recoveredRequestOperation,
    recoveredRequestRecordKey,
    recoveredRequestPredecessor,
    recoveredRequestSuccessor,
    RecoveredRunContext,
    withRecoveredRunBroker,
    recoveredRunDestroyRoot,
    recoveredRunSnapshot,
    recoveredRunId,
    withRecoveredFrameBatchBindingKernel,
    withRecoveredProductionFrameBatchBindingKernel,
    withVerifiedRecoveredFrameWorkKernel,
    RecoveredChildMaterial,
    withRecoveredChildMaterialKernel,
    withRecoveredProductionChildMaterialKernel,
    recoveredChildMaterialParts,
    RecoveredResourceRelease,
    RecoveredForestSettled,
    recoveredForestFrameOrder,
    recoveredForestOwnedCount,
    recoveredForestReleasedCount,
    recoveredForestPlanDigest,
    driveRecoveredForest,
    settleAbandonedHarnessResources,
    runLocalRecoveredRootReleaseKernel,
    withRecoveredFrameTarget,
    recoveredFrameTargetName,
    recordRecoveredResourceReleased,
    withRehydratedSnapshotResourceSet,
    withRehydratedAbandonedHarnessResourceSet,
    verifyAbandonedHarnessRunHasNoResourcesAcquired,
    verifyAbandonedHarnessSessionsClosed,
    recoveredDestroySettledClosure,
    foldRecoveredFrameResources,
    cancelIncompletePlanMigrationForTeardown,
    PlanMigrationBarrier,
    migrationBarrierKey,
    migrationBarrierOldPlanDigest,
    migrationBarrierNewPlanDigest,
    migrationBarrierRecordSetDigest,
    commitMigrationActivation,
    activateMigratedPlan,
    activateMigratedPlanConfigless,
    withCompletedMigrationRecovery,

    -- * Composite root brackets
    ProductionRoot,
    productionRootAuthority,
    productionRootModeLease,
    productionRootUnboundLease,
    withProductionRoot,
    HarnessRoot,
    harnessRootAuthority,
    harnessRootHarnessAuthority,
    harnessRootRunId,
    harnessRootModeLease,
    harnessRootUnboundLease,
    withHarnessRoot,
    withFreshHarnessDestroyInvocation,
    withFreshHarnessInvocationFrom,

    -- * Harness safety preconditions
    HarnessPreconditions,
    harnessPreconditions,
    HarnessPreconditionFailure (..),

    -- * Production invocation close
    ProductionInvocationCompleted,
    productionInvocationCompletedRun,
    completeProductionInvocation,
    ProductionInvocationClose (..),
    ProductionInvocationClosed,
    productionInvocationClosedRun,
    closeCompletedProductionInvocation,

    -- * Harness terminal close
    HarnessCloseOrigin (..),
    HarnessCloseRoot,
    currentHarnessCloseRoot,
    harnessCloseRootRun,
    harnessCloseRootOrigin,
    HarnessCloseAuthorization,
    harnessCloseEpoch,
    harnessCloseRun,
    harnessCloseOrigin,
    authorizeHarnessClose,
    resumeHarnessClose,
    ClosedHarnessProject,
    closedHarnessProjectRun,
    finalizeHarnessClose,

    -- * Closure
    ProjectClosureEvidence,
    projectClosureEvidenceKind,
    verifyNoProjectResourcesAcquired,
    verifyBoundRunHasNoProjectResourcesAcquired,
    destroySettledClosure,
    verifyUnboundLeaseHasNoEffects,
    VerifiedUnboundLeaseHasNoEffects,
    ProductionClosureAuthorization,
    authorizeProductionDestroy,
    authorizeProductionPreEffect,
    releaseProductionMode,
    closeHarnessRun,

    -- * Abandoned-run recovery
    VerifiedIncompleteRunLease,
    incompleteRunLeaseRunText,
    incompleteRunLeaseKind,
    IncompleteLeaseKind (..),
    ClosedAbandonedHarnessRuns,
    closedAbandonedHarnessRunsCount,
    recoverAbandonedHarnessRuns,
    AbandonedHarnessRun,
    abandonedHarnessRunId,
    abandonedHarnessSnapshot,
    abandonedHarnessBoundLease,
    abandonedHarnessModeLease,
    abandonedHarnessDestroyRoot,
    abandonedHarnessRecovery,
    abandonedHarnessCloseRoot,
    abandonedHarnessBroker,
    abandonedHarnessAdmission,
    withAbandonedHarnessRun,
    withAbandonedHarnessRecoveryBroker,

    -- * Failures
    ModeError (..),
    modeErrorMessage,
    LifecycleError,
    lifecycleErrorMessage,
) where

import Control.Exception (mask, onException)
import Control.Monad (foldM, void)
import qualified Crypto.Hash as Hash
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Builder as Builder
import qualified Data.ByteString.Lazy as LazyByteString
import Data.Char (isAlphaNum, isAscii)
import Data.Kind (Type)
import Data.List (nub, sort)
import Data.List.NonEmpty (NonEmpty)
import qualified Data.Map.Strict as Map
import Data.Maybe (catMaybes, fromMaybe, isNothing)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64)
import GHC.Clock (getMonotonicTimeNSec)
import HostBootstrap.Authority (
    AuthorityError (..),
    BrokerEpoch,
    InstalledProjectIdentity,
    ProjectVerb (ProjectDestroy, ProjectDown, ProjectUp),
    RootInvocationAuthority,
    RootScopeAuthority,
    TeardownPhase,
    VerbDestroy,
    VerbDown,
    VerbUp,
    authorityErrorMessage,
    brokerEpochWord,
    installedProjectName,
    projectVerbName,
    rootAuthorityEpoch,
    rootAuthorityProjectName,
    rootAuthorityVerb,
 )
import HostBootstrap.Authority.Kernel (
    CommandAuthority,
    RootScopeWitness (HarnessRootScope, ProductionRootScope),
    VerifiedOsPrincipal,
    rootAuthorityStoreIdentity,
    rootScopeEpochWord,
    rootScopeProjectName,
    rootScopeStoreIdentity,
    validateAllocatedBrokerEpochKernel,
    verifyOsPrincipal,
    withExistingVerifiedRootInvocationKernel,
    withFreshBrokerEpochKernel,
    withReifiedAllocatedBrokerEpochKernel,
    withVerifiedRootInvocationKernel,
 )
import HostBootstrap.Config.Authority.Internal (
    HarnessAuthority,
    harnessRunName,
    mintHarnessAuthority,
 )
import HostBootstrap.Config.Class (ProjectCodec, projectCodecSpecDigest)
import HostBootstrap.Config.Schema (
    ValidatedConfig,
    VerifiedConfigWire,
    validatedConfigDigest,
    verifiedConfigDigest,
 )
import HostBootstrap.Config.Vocab (Harness, Production)
import HostBootstrap.Handoff (HandoffScope, ProjectSigningKey, RootBroker, frameWire, handoffErrorMessage, takeHandoffFrame, withAbandonedHarnessDestroyBrokerKernel)
import HostBootstrap.Handoff.Internal (AbandonedHarnessHandoffScope (AbandonedHarnessHandoffScope), ProductionMigrationHandoffScope (ProductionMigrationHandoffScope))
import HostBootstrap.Lifecycle.Closure (
    ProductionCloseKind (PreEffectRefusalClose, SettledDestroyClose),
 )
import HostBootstrap.Lifecycle.Context (
    ValidatedLifecycleContext,
    lifecycleContextErrorMessage,
 )
import HostBootstrap.Lifecycle.Context.Internal (
    withValidatedRootLifecycleContext,
 )
import HostBootstrap.Lifecycle.Plan (
    BoundPlanSnapshot,
    CanonicalPlanSnapshot,
    ExistingBoundSnapshotAdmission,
    IndexedPlanSnapshot,
    PlanDigestBinding,
    PlanDraft,
    ProjectPlan,
    acquisitionJournalAdmissionKernel,
    admitPersistedCanonicalPlanSnapshotKernel,
    boundPlanSnapshotBytesKernel,
    canonicalPlanRecoveryEdgesKernel,
    canonicalPlanRecoveryFramesKernel,
    canonicalPlanResourceMembersKernel,
    canonicalPlanSnapshotBytes,
    canonicalPlanSnapshotConfigDigest,
    canonicalPlanSnapshotDigest,
    canonicalPlanSnapshotRoot,
    canonicalPlanSnapshotSpecDigest,
    consumeAcquisitionJournalAdmissionKernel,
    consumeExistingBoundSnapshotAdmissionKernel,
    indexedPlanSnapshotCanonicalKernel,
    mintBoundPlanSnapshotKernel,
    planDigestBindingDigestKernel,
    projectPlanCanonicalSnapshotKernel,
    projectPlanIndexedSnapshotKernel,
    projectPlanMatchesRecordedDigestKernel,
    projectPlanProfileEpochKernel,
    projectPlanProfileNameKernel,
    projectPlanProfileProjectNameKernel,
    projectPlanProfileStoreIdentityKernel,
    withCompletedMigrationProjectPlanKernel,
    withPersistedBoundPlanSnapshotKernel,
    withProspectiveProjectPlanKernel,
 )
import HostBootstrap.Lifecycle.Prepared (PreparedGate, preparedGateFence)
import HostBootstrap.Lifecycle.Prepared.Internal (GateSupersessionGeneration (GateSupersessionGeneration), bindPreparedGateBrokerKernel)
import HostBootstrap.Lifecycle.Recovery (
    RecoveredChildMaterial,
    RecoveredForestDriveKernel (RecoveredForestDriveKernel),
    RecoveredForestSettled,
    RecoveredFrameTarget,
    RecoveredProjectFrame,
    RecoveredResourceExecutor,
    RecoveredResourceRelease,
    RecoveredResourceRequest,
    RecoveredRunContext (RecoveredRunContext, recoveredRunDestroyRoot, recoveredRunId, recoveredRunSnapshot, withRecoveredRunBroker),
    decodeRecoveryAdapterWire,
    driveMigratedRecoveredForestByFrameKernel,
    driveRecoveredForestByFrameKernel,
    driveRecoveredForestKernel,
    foldRecoveredFrameResources,
    isRecoveryAdapterWire,
    nativeProviderRecoveryGroupKernel,
    recoveredChildMaterialParts,
    recoveredForestFrameOrder,
    recoveredForestOwnedCount,
    recoveredForestPlanDigest,
    recoveredForestReleasedCount,
    recoveredFrameAdapter,
    recoveredFrameName,
    recoveredFrameParent,
    recoveredFrameTargetName,
    recoveredReleaseCoordinates,
    recoveredRequestAdapter,
    recoveredRequestOperation,
    recoveredRequestPredecessor,
    recoveredRequestRecordKey,
    recoveredRequestRevision,
    recoveredRequestSuccessor,
    runRecoveredFrameExecutor,
    verifyRecoveredProductionChildRoutesInEntryKernel,
    withMigratedRecoveredProjectFramesKernel,
    withRecoveredChildMaterialKernel,
    withRecoveredChildProjectionBinding,
    withRecoveredFrameBatchBindingKernel,
    withRecoveredFrameTarget,
    withRecoveredProductionChildMaterialKernel,
    withRecoveredProductionFrameBatchBindingKernel,
    withRecoveredProjectFramesKernel,
    withVerifiedRecoveredFrameRequestsKernel,
    withVerifiedRecoveredFrameWorkKernel,
 )
import HostBootstrap.Lifecycle.ResourceRecord (
    AbandonedRootedRelease (..),
    VerifiedResourceRecordSet,
    commitRecoveredResourceReleaseKernel,
    persistAbandonedRootedReleaseKernel,
    prepareRecoveredResourceReleaseKernel,
    recordSetDigestKernel,
    recoveredOwnedReleaseTransitionKernel,
    recoveredResourceOwnershipAddressesKernel,
    rehydratedHandleFrameKernel,
    rehydratedHandleOperationKernel,
    resourceRecordKeyKernel,
    resourceRecordPrefixKernel,
    verifyAbandonedHarnessRecordSetKernel,
    verifyExactResourceRecordBundleKernel,
    verifyRecoveredResourceReleaseKernel,
    verifyRecoveredResourceSetOriginKernel,
    verifyResourceRecordSetKernel,
    withVerifiedResourceRecordBundleKernel,
 )
import HostBootstrap.Lifecycle.ReverseRootIntent (
    ReverseRootIntent (..),
    decodeReverseRootIntent,
    encodeReverseRootIntent,
    reverseRootPhaseVersion,
 )
import HostBootstrap.Lifecycle.Rooted (preflightLegacyRootedReleaseCheckpointKernel, readAbandonedRootedReleaseCheckpointKernel, readMigrationChildReleaseCheckpointKernel)
import HostBootstrap.Lifecycle.RootedPlan (rebaseRecordedRootedPlanCatalogKernel, recordedRootedPlanCatalogFramesKernel)
import HostBootstrap.Lifecycle.Session (
    AcquisitionBindingCoordinates (..),
    AcquisitionJournal,
    CurrentBrokerSessionAdmission,
    IntentOrigin (NoHistory),
    LifecycleCursor,
    LifecycleError,
    ProjectJournalState (ClosedProject, ClosingProject, OpenProject),
    ProjectPermit,
    RecoveredSessionGenerations,
    RehydratedOwnershipReceipt,
    RehydratedResourceHandle,
    RehydratedResourceSet,
    SessionError (..),
    SessionId,
    VerifiedAllSessionsClosed,
    VerifiedSessionManifest,
    acknowledgeOutcome,
    acquisitionJournalBrokerGeneration,
    acquisitionJournalRecordVersion,
    acquisitionJournalRootVerb,
    acquisitionJournalRunLease,
    acquisitionJournalSnapshotDigest,
    acquisitionJournalStableScope,
    admissionBrokerGeneration,
    admissionPlanDigest,
    admitCurrentBroker,
    allSessionsClosedCount,
    allSessionsClosedPlanDigest,
    beginClosingAfterSessionsKernel,
    closeOperationSession,
    establishInitialFence,
    fenceEpochWord,
    fenceOldPermits,
    findUnresolvedSessionOperations,
    foldRehydratedResourceSet,
    interpretRecordedSessions,
    lifecycleCursorFrame,
    lifecycleCursorMatchesCommandAuthority,
    lifecycleCursorPhase,
    lifecycleCursorRecordVersion,
    lifecycleCursorVerb,
    lifecycleErrorMessage,
    manifestSessionGeneration,
    manifestSessionId,
    manifestSessionIsOpen,
    manifestSessionOperations,
    manifestSessions,
    openAcquisitionJournalKernel,
    openMigratedAcquisitionJournalKernel,
    openOperationSession,
    openProjectJournal,
    prepareMigrationRootReleaseKernel,
    productionProjectCloseTargetKernel,
    publishLegacyRootReleaseKernel,
    publishRecoveredSessionGenerationsKernel,
    publishRootedSettlementRowKernel,
    readAbandonedRootedReleaseCoordinatesKernel,
    readCommittedResourceDispositions,
    readManifestOperationPhase,
    readPotentialResourceAcquisitions,
    readProjectJournalState,
    readRootOperationOutcome,
    reconcileAbandonedRootedReleaseKernel,
    registerOperationIntent,
    reopenClosedHarnessJournalKernel,
    reopenClosedProductionJournalKernel,
    sessionErrorMessage,
    sessionIdText,
    settleHarnessClosingJournalKernel,
    sourceSessionCommitment,
    sourceSessionCommitmentFromManifestKernel,
    unresolvedOperationFields,
    validateAcquisitionJournalBindingKernel,
    validateCurrentLifecycleCursor,
    verifyAllSessionsClosed,
    verifyClosingProjectEpochKernel,
    verifyNoUnknownSessionOperations,
    verifySessionManifest,
    verifySourceSessionGenerations,
    withAcquisitionJournalPhase,
    withCurrentLifecycleCursor,
    withExecuteLifecycleCursor,
    withLifecycleCursor,
    withLifecyclePrepareEntry,
    withLifecycleTeardownPrepareEntry,
    withOperationAdvance,
    withPreparedGate,
    withRehydratedResourceSet,
    withReverseRootSourceRecordsKernel,
    withTeardownLifecycleCursor,
    withVerifiedRecoveredSessionGenerationsKernel,
 )
import qualified HostBootstrap.Lifecycle.Transaction as Transaction
import HostBootstrap.ProjectPlan (
    renderSnapshot,
    stablePlanSnapshotRoot,
 )
import HostBootstrap.ProjectPlan.Frame (projectFrameId)
import HostBootstrap.ProjectRoot (canonicalProjectRootPath)
import HostBootstrap.Protected (
    Expectation (ExpectAbsent, ExpectVersion),
    ProtectedError,
    ProtectedRecord (protectedRecordBytes, protectedRecordVersion),
    ProtectedSession,
    ProtectedStore,
    RecordKey,
    RecordVersion,
    compareAndDeleteProtectedRecord,
    compareAndSwapProtectedRecord,
    listProtectedRecords,
    mkRecordKey,
    mkRecordName,
    protectedErrorMessage,
    protectedStoreIdentity,
    protectedStoreIdentityText,
    readProtectedRecord,
    recordKeyText,
    recordNameIdentity,
    recordTupleSeparator,
    recordVersionWord,
    sessionStoreIdentity,
    withProtectedEntry,
 )
import HostBootstrap.Teardown (
    DestroySettled,
    LocalWork,
    PreDescentStep,
    SubtreeSettled,
    destroySettledPlanDigest,
    localWorkKey,
    preDescentStepFrame,
    preDescentStepJournalKey,
    subtreeSettledOpeningFrame,
    subtreeSettledPlanDigest,
    subtreeSettledVerbName,
 )
import System.Directory (doesFileExist)
import System.FilePath ((<.>), (</>))

-- Run identity -----------------------------------------------------------------

-- | Stable durable key material. This never crosses the public boundary.
newtype RunKey = RunKey Text
    deriving (Eq, Ord)

instance Show RunKey where
    show (RunKey value) = "RunKey " <> show value

{- | A generative Harness run identifier. Its constructor and parser are
private; the only public operation is the non-authorizing text projection.
-}
type role RunId nominal

newtype RunId (runId :: Type) = RunId RunKey

instance Show (RunId runId) where
    show run = "RunId " <> show (runIdText run)

runIdText :: RunId runId -> Text
runIdText (RunId (RunKey value)) = value

runKeyText :: RunKey -> Text
runKeyText (RunKey value) = value

parseRunKey :: Text -> Either ModeError RunKey
parseRunKey raw
    | Text.null raw = Left (ModeInvalidIdentity "a run id must not be empty")
    | Text.length raw > 48 = Left (ModeInvalidIdentity "a run id must be at most 48 characters")
    | not (Text.all legal raw) =
        Left (ModeInvalidIdentity ("a run id may contain only ASCII alphanumerics and '-': " <> raw))
    | otherwise = Right (RunKey raw)
  where
    legal character = isAscii character && (isAlphaNum character || character == '-')

withFreshRunId :: (forall runId. RunId runId -> IO result) -> IO result
withFreshRunId use = do
    stamp <- getMonotonicTimeNSec
    use (RunId (RunKey (Text.pack ("run-" <> showHexWord stamp))))

{- | Reify durable Harness key material behind a fresh local phantom. This is
package-private and is used only by abandoned-run recovery; it never accepts
caller text and never returns the generative witness outside the rank-2
continuation.
-}
withReifiedRunId :: RunKey -> (forall runId. RunId runId -> result) -> result
withReifiedRunId run use = use (RunId run)

showHexWord :: Word64 -> String
showHexWord value = go value ""
  where
    go remaining acc
        | remaining < 16 = digit remaining : acc
        | otherwise = go (remaining `div` 16) (digit (remaining `mod` 16) : acc)
    digit d
        | d < 10 = toEnum (fromEnum '0' + fromIntegral d)
        | otherwise = toEnum (fromEnum 'a' + fromIntegral d - 10)

-- Modes -------------------------------------------------------------------------

-- | Public opaque type tag for the Production branch.
data ProductionMode

-- | Public opaque type tag for one exact generative Harness run.
type role HarnessMode nominal

data HarnessMode runId

-- | Private stable representation persisted in the mode record.
data ModeWire
    = WireProduction
    | WireHarness RunKey
    deriving (Eq, Show)

modeWireName :: ModeWire -> Text
modeWireName WireProduction = "production"
modeWireName (WireHarness run) = "harness:" <> runKeyText run

-- | Private lifecycle identity shared by a lease and its verified snapshot.
type role RunIdentity nominal

data RunIdentity scope where
    ProductionRunIdentity :: RunKey -> RunIdentity (Production projectId)
    HarnessRunIdentity :: RunId runId -> RunIdentity (Harness projectId runId)

runIdentityKey :: RunIdentity scope -> RunKey
runIdentityKey (ProductionRunIdentity run) = run
runIdentityKey (HarnessRunIdentity (RunId run)) = run

runIdentityText :: RunIdentity scope -> Text
runIdentityText = runKeyText . runIdentityKey

runIdentityMode :: RunIdentity scope -> ModeWire
runIdentityMode (ProductionRunIdentity _) = WireProduction
runIdentityMode (HarnessRunIdentity (RunId run)) = WireHarness run

{- | The held project-wide mode lease. The mode index is nominal and its
constructor is private: only a successful protected mode transition can mint
one.
-}
type role ProjectModeLease nominal nominal nominal

data ProjectModeLease projectId mode brokerGeneration
    = ProjectModeLease ModeWire Text Text (BrokerEpoch brokerGeneration)

instance Show (ProjectModeLease projectId mode brokerGeneration) where
    show (ProjectModeLease mode _project _store epoch) =
        "ProjectModeLease " <> Text.unpack (modeWireName mode) <> " " <> show epoch

projectModeLeaseName :: ProjectModeLease projectId mode brokerGeneration -> Text
projectModeLeaseName (ProjectModeLease mode _ _ _) = modeWireName mode

projectModeLeaseEpoch ::
    ProjectModeLease projectId mode brokerGeneration -> BrokerEpoch brokerGeneration
projectModeLeaseEpoch (ProjectModeLease _ _ _ epoch) = epoch

{- | Scope-narrowed active-mode evidence. The constructor is private and the
two functions below are its only producers.
-}
type role ActiveProjectMode nominal nominal

data ActiveProjectMode scope brokerGeneration
    = ActiveProjectMode ModeWire Text Text (BrokerEpoch brokerGeneration)

instance Show (ActiveProjectMode scope brokerGeneration) where
    show (ActiveProjectMode mode _project _store epoch) =
        "ActiveProjectMode " <> Text.unpack (modeWireName mode) <> " " <> show epoch

activeProjectModeEpoch ::
    ActiveProjectMode scope brokerGeneration -> BrokerEpoch brokerGeneration
activeProjectModeEpoch (ActiveProjectMode _ _ _ epoch) = epoch

productionActiveMode ::
    ProjectModeLease projectId ProductionMode brokerGeneration ->
    ActiveProjectMode (Production projectId) brokerGeneration
productionActiveMode (ProjectModeLease mode project store epoch) =
    ActiveProjectMode mode project store epoch

harnessActiveMode ::
    ProjectModeLease projectId (HarnessMode runId) brokerGeneration ->
    ActiveProjectMode (Harness projectId runId) brokerGeneration
harnessActiveMode (ProjectModeLease mode project store epoch) =
    ActiveProjectMode mode project store epoch

-- Plan snapshots -----------------------------------------------------------------

-- | Config identity and stable plan bytes are retained or absent together.
data CanonicalMaterial = CanonicalMaterial
    { canonicalMaterialConfigDigest :: Text
    , canonicalMaterialBytes :: ByteString
    }

{- | A plan snapshot that was read back out of the protected store.

Its constructor is private and its two digest indices are bound by
'verifyPlanSnapshot'\'s rank-2 continuation, so a caller cannot pair a lease with
digests it merely believes are current. This is the value 'bindRunLease'
consumes, which is how "the lease is bound to a persisted, verified snapshot"
becomes a type-level fact instead of a comment.

The canonical branch carries the exact non-secret stable plan bytes and config
digest needed by configless teardown or recovery as one optional unit. Framed
digest-only records expose 'Nothing' through both canonical accessors; indexed
admission requires the exact canonical bytes and digests of an admitted plan.
-}
type role VerifiedPlanSnapshot nominal nominal nominal

data VerifiedPlanSnapshot scope (specDigest :: Type) (planDigest :: Type)
    = VerifiedPlanSnapshot
        RunKey
        Text
        Text
        Word64
        Text
        Text
        (Maybe CanonicalMaterial)

instance Show (VerifiedPlanSnapshot scope specDigest planDigest) where
    show (VerifiedPlanSnapshot run _project _store revision spec plan material) =
        "VerifiedPlanSnapshot "
            <> show (runKeyText run)
            <> " "
            <> show revision
            <> " "
            <> show spec
            <> " "
            <> show plan
            <> maybe
                " <digest-only>"
                (\canonical -> " <canonical> <" <> show (ByteString.length (canonicalMaterialBytes canonical)) <> " bytes>")
                material

planSnapshotRunText :: VerifiedPlanSnapshot scope specDigest planDigest -> Text
planSnapshotRunText = runKeyText . planSnapshotRunKey

planSnapshotRunKey :: VerifiedPlanSnapshot scope specDigest planDigest -> RunKey
planSnapshotRunKey (VerifiedPlanSnapshot run _ _ _ _ _ _) = run

-- | The installed project retained by the protected snapshot read.
planSnapshotProjectName :: VerifiedPlanSnapshot scope specDigest planDigest -> Text
planSnapshotProjectName (VerifiedPlanSnapshot _ project _ _ _ _ _) = project

-- | The durable protected-store identity retained by the snapshot read.
planSnapshotStoreIdentity :: VerifiedPlanSnapshot scope specDigest planDigest -> Text
planSnapshotStoreIdentity (VerifiedPlanSnapshot _ _ storeIdentity _ _ _ _) = storeIdentity

-- | The active plan revision. Positive by construction.
planSnapshotRevision :: VerifiedPlanSnapshot scope specDigest planDigest -> Word64
planSnapshotRevision (VerifiedPlanSnapshot _ _ _ revision _ _ _) = revision

planSnapshotSpecDigest :: VerifiedPlanSnapshot scope specDigest planDigest -> Text
planSnapshotSpecDigest (VerifiedPlanSnapshot _ _ _ _ spec _ _) = spec

planSnapshotPlanDigest :: VerifiedPlanSnapshot scope specDigest planDigest -> Text
planSnapshotPlanDigest (VerifiedPlanSnapshot _ _ _ _ _ plan _) = plan

-- | The exact admitted config digest, present only on a canonical snapshot.
planSnapshotConfigDigest :: VerifiedPlanSnapshot scope specDigest planDigest -> Maybe Text
planSnapshotConfigDigest (VerifiedPlanSnapshot _ _ _ _ _ _ material) =
    canonicalMaterialConfigDigest <$> material

-- | The exact stable plan bytes, present only on a canonical snapshot.
planSnapshotCanonicalBytes :: VerifiedPlanSnapshot scope specDigest planDigest -> Maybe ByteString
planSnapshotCanonicalBytes (VerifiedPlanSnapshot _ _ _ _ _ _ material) =
    canonicalMaterialBytes <$> material

recordSetDigest :: VerifiedResourceRecordSet scope planId -> Text
recordSetDigest = recordSetDigestKernel

{- | Fold the protected store's complete resource namespace for the exact
bound snapshot.  Membership comes only from decoding that snapshot; callers
cannot supply or filter the expected list or the observed records.
-}
withVerifiedResourceRecordSet ::
    ProtectedSession session ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    BoundPlanSnapshot scope specDigest planDigest planId ->
    (VerifiedResourceRecordSet scope planId -> result) ->
    IO (Either ModeError result)
withVerifiedResourceRecordSet session snapshot bound consume =
    case resourceMembershipSnapshot session snapshot of
        Left failure -> pure (Left failure)
        Right canonical
            | canonicalPlanSnapshotBytes canonical /= boundPlanSnapshotBytesKernel bound ->
                pure (Left (ModeSnapshotMismatch "resource record snapshot bytes" "different bound snapshot"))
            | otherwise -> verifySnapshotResourceRecordSet session canonical bound consume

-- The migration profile retains this exact snapshot so the freeze boundary can
-- derive membership itself instead of accepting a caller-selected set.
withVerifiedResourceRecordSetFromSnapshot ::
    ProtectedSession session ->
    Word64 ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    (forall planId. VerifiedResourceRecordSet scope planId -> result) ->
    IO (Either ModeError result)
withVerifiedResourceRecordSetFromSnapshot session generation snapshot consume =
    case resourceMembershipSnapshot session snapshot of
        Left failure -> pure (Left failure)
        Right canonical ->
            withModeResult (productionSnapshotChildPlans session generation snapshot canonical) $ \childPlans ->
                withPersistedBoundPlanSnapshotKernel canonical $ \bound _ ->
                    verifySnapshotResourceRecordSetAtPlans session canonical bound childPlans consume

{- | Use the completed source catalog's exact physical child plans for a
migration. Legacy stores without a catalog still prove the whole set
against the original snapshot's resource addresses.
-}
productionSnapshotChildPlans ::
    ProtectedSession session ->
    Word64 ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    CanonicalPlanSnapshot ->
    IO (Either ModeError (Map.Map Text Text))
productionSnapshotChildPlans session generation snapshot canonical =
    productionSnapshotChildPlansAt session generation snapshot canonical "catalog" ""

productionSnapshotChildPlansAt ::
    ProtectedSession session ->
    Word64 ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    CanonicalPlanSnapshot ->
    Text ->
    Text ->
    IO (Either ModeError (Map.Map Text Text))
productionSnapshotChildPlansAt session generation snapshot canonical namespace suffix =
    withRecordKey catalogKey $ \key -> do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right Nothing -> Right Map.empty
            Right (Just row)
                | recordVersionWord (protectedRecordVersion row) == 1 ->
                    either (Left . ModeMalformedRecord) Right (readPhysicalPlans (protectedRecordBytes row))
                | otherwise -> Left (ModeMalformedRecord "the Production migration source catalog version differs")
  where
    project = planSnapshotProjectName snapshot
    store = planSnapshotStoreIdentity snapshot
    catalogKey =
        either (Left . ModeStoreFailure) Right $
            mkRecordName (namespace <> "/" <> project <> "/production/" <> showWord generation <> suffix) >>= mkRecordKey

    readPhysicalPlans bytes = do
        frames <- canonicalPlanRecoveryFramesKernel canonical
        edges <- canonicalPlanRecoveryEdgesKernel canonical
        case frames of
            (root, _, _, _) : _ -> do
                entries <-
                    recordedRootedPlanCatalogFramesKernel
                        project
                        "production"
                        generation
                        store
                        (planSnapshotSpecDigest snapshot)
                        (planSnapshotPlanDigest snapshot)
                        root
                        bytes
                let plans = [(child, physical) | (child, physical, _ : _) <- entries]
                    retainedEdges =
                        [(parent, child) | (child, _, path@(_ : _)) <- entries, let parent = parentFrame root path]
                if sort retainedEdges == sort edges && length (nub (map fst plans)) == length plans
                    then Right (Map.fromList plans)
                    else Left "the Production migration source catalog differs from the recorded topology"
            [] -> Left "the Production migration source snapshot has no root frame"

    parentFrame root path = case reverse path of
        _ : parent : _ -> parent
        _ -> root

checkMigrationSourcePlans ::
    (Text -> IO (Either ModeError ())) -> [Text] -> IO (Either ModeError ())
checkMigrationSourcePlans check = foldM step (Right ())
  where
    step previous plan = withModeResult (pure previous) (const (check plan))

preflightMigrationSourcePlans ::
    ProtectedSession session -> [Text] -> IO (Either ModeError ())
preflightMigrationSourcePlans session =
    checkMigrationSourcePlans (fmap (either (Left . ModeSessionFailure) Right) . verifyNoUnknownSessionOperations session)

resourceMembershipSnapshot ::
    ProtectedSession session ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    Either ModeError CanonicalPlanSnapshot
resourceMembershipSnapshot session snapshot
    | planSnapshotStoreIdentity snapshot /= protectedStoreIdentityText (sessionStoreIdentity session) =
        Left (ModeSnapshotMismatch "resource record store" "another protected store")
    | otherwise = case (planSnapshotConfigDigest snapshot, planSnapshotCanonicalBytes snapshot) of
        (Just configDigest, Just canonicalBytes) ->
            either (Left . ModeMalformedRecord . ("plan snapshot: " <>)) Right $
                admitPersistedCanonicalPlanSnapshotKernel
                    (planSnapshotSpecDigest snapshot)
                    (planSnapshotPlanDigest snapshot)
                    (Just configDigest)
                    (Just canonicalBytes)
        _ -> Left (ModeMalformedRecord "plan snapshot is digest-only; resource membership needs a canonical snapshot")

-- The indexed witness fixes the set's local plan identity.
verifySnapshotResourceRecordSet ::
    ProtectedSession session ->
    CanonicalPlanSnapshot ->
    BoundPlanSnapshot scope specDigest planDigest planId ->
    (VerifiedResourceRecordSet scope planId -> result) ->
    IO (Either ModeError result)
verifySnapshotResourceRecordSet session canonical bound consume =
    verifySnapshotResourceRecordSetAtPlans session canonical bound Map.empty consume

verifySnapshotResourceRecordSetAtPlans ::
    ProtectedSession session ->
    CanonicalPlanSnapshot ->
    BoundPlanSnapshot scope specDigest planDigest planId ->
    Map.Map Text Text ->
    (VerifiedResourceRecordSet scope planId -> result) ->
    IO (Either ModeError result)
verifySnapshotResourceRecordSetAtPlans = verifySnapshotResources CompleteSnapshotResources

data SnapshotResourceExtent = CompleteSnapshotResources | RecoveredHarnessPrefix

verifySnapshotResources ::
    SnapshotResourceExtent ->
    ProtectedSession session ->
    CanonicalPlanSnapshot ->
    BoundPlanSnapshot scope specDigest planDigest planId ->
    Map.Map Text Text ->
    (VerifiedResourceRecordSet scope planId -> result) ->
    IO (Either ModeError result)
verifySnapshotResources extent session canonical bound childPlans consume = do
    listed <- listProtectedRecords session
    case listed of
        Left failure -> pure (Left (ModeStoreFailure failure))
        Right keys -> do
            perPlan <- traverse (readPlan keys) (nub (canonicalPlanSnapshotDigest canonical : Map.elems childPlans))
            case sequence perPlan >>= verifyAll of
                Left failure -> pure (Left failure)
                Right (verified, publications) -> fmap (consume verified <$) (publishAll publications)
  where
    verifyAll checked = do
        let (observations, dispositions, histories) = unzip3 checked
            (observed, publications) = unzip (concat observations)
            committed = Map.unions dispositions
            storeIdentity = protectedStoreIdentityText (sessionStoreIdentity session)
        verified <-
            either (Left . ModeMalformedRecord . ("resource record set: " <>)) Right $
                case extent of
                    CompleteSnapshotResources -> verifyResourceRecordSetKernel bound canonical storeIdentity childPlans observed committed
                    RecoveredHarnessPrefix -> verifyAbandonedHarnessRecordSetKernel bound canonical storeIdentity childPlans observed committed (Map.fromList histories)
        pure (verified, catMaybes publications)
    publishAll [] = pure (Right ())
    publishAll (write : pending) =
        withModeResult (fmap (either (Left . releaseFailure) Right) write) $ \() -> publishAll pending
    releaseFailure = ModeMalformedRecord . ("resource recovery release: " <>)
    readPlan keys owner = case resourceRecordPrefixKernel owner of
        Left failure -> pure (Left (ModeMalformedRecord ("resource record prefix: " <> failure)))
        Right prefix -> do
            let matching = filter (Text.isPrefixOf prefix . recordKeyText) keys
            records <- traverse (readOne owner) matching
            case sequence records of
                Left failure -> pure (Left failure)
                Right observed -> do
                    dispositions <- if null observed then pure (Right mempty) else readCommittedResourceDispositions session owner
                    operations <- case extent of
                        CompleteSnapshotResources -> pure (Right [])
                        RecoveredHarnessPrefix -> readPotentialResourceAcquisitions session owner
                    pure $ do
                        committed <- either (Left . ModeSessionFailure) Right dispositions
                        recorded <- either (Left . ModeSessionFailure) Right operations
                        pure (observed, Map.mapKeysMonotonic (\operation -> (owner, operation)) committed, (owner, recorded))
    readOne owner key = do
        observed <- readProtectedRecord session key
        case observed of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right Nothing -> pure (Left (ModeMalformedRecord ("resource record disappeared: " <> recordKeyText key)))
            Right (Just record) -> do
                prepared <- prepareRecoveredResourceReleaseKernel session owner key record
                pure $ case prepared of
                    Left failure -> Left (releaseFailure failure)
                    Right ((bytes, released), publish) -> Right ((recordKeyText key, bytes, released), publish)

data PlanSnapshotRecord = PlanSnapshotRecord
    { snapshotRecordRevision :: Word64
    , snapshotRecordSpecDigest :: Text
    , snapshotRecordPlanDigest :: Text
    , snapshotRecordCanonicalMaterial :: Maybe CanonicalMaterial
    }

snapshotRecordConfigDigest :: PlanSnapshotRecord -> Maybe Text
snapshotRecordConfigDigest = fmap canonicalMaterialConfigDigest . snapshotRecordCanonicalMaterial

snapshotRecordCanonicalBytes :: PlanSnapshotRecord -> Maybe ByteString
snapshotRecordCanonicalBytes = fmap canonicalMaterialBytes . snapshotRecordCanonicalMaterial

{- | A non-authorizing read-only view of durable snapshot bytes. Unlike
'VerifiedPlanSnapshot', this value carries no lifecycle scope or digest
indices and cannot be used to bind a lease. It exists for diagnostics and
tests that need to inspect a stable run name without reconstructing a
generative 'RunId'.
-}
data PlanSnapshotView = PlanSnapshotView Word64 Text Text (Maybe Text) (Maybe ByteString)
    deriving (Eq, Show)

planSnapshotViewRevision :: PlanSnapshotView -> Word64
planSnapshotViewRevision (PlanSnapshotView revision _ _ _ _) = revision

planSnapshotViewSpecDigest :: PlanSnapshotView -> Text
planSnapshotViewSpecDigest (PlanSnapshotView _ spec _ _ _) = spec

planSnapshotViewPlanDigest :: PlanSnapshotView -> Text
planSnapshotViewPlanDigest (PlanSnapshotView _ _ plan _ _) = plan

planSnapshotViewConfigDigest :: PlanSnapshotView -> Maybe Text
planSnapshotViewConfigDigest (PlanSnapshotView _ _ _ config _) = config

planSnapshotViewCanonicalBytes :: PlanSnapshotView -> Maybe ByteString
planSnapshotViewCanonicalBytes (PlanSnapshotView _ _ _ _ bytes) = bytes

{- | Inspect a snapshot by stable run text without minting run or lifecycle
authority. The text is validated with the private wire parser and used only to
locate and decode the immutable record.
-}
inspectPlanSnapshot ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    Text ->
    IO (Either ModeError PlanSnapshotView)
inspectPlanSnapshot session project rawRun = case parseRunKey rawRun of
    Left failure -> pure (Left failure)
    Right run -> withRecordKey (snapshotKeyForRunKey project run) $ \key -> do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right Nothing -> Left (ModeSnapshotMissing rawRun)
            Right (Just record) -> case decodePlanSnapshotRecord (protectedRecordBytes record) of
                Nothing -> Left (ModeMalformedRecord (recordKeyText key))
                Just snapshot ->
                    Right
                        ( PlanSnapshotView
                            (snapshotRecordRevision snapshot)
                            (snapshotRecordSpecDigest snapshot)
                            (snapshotRecordPlanDigest snapshot)
                            (snapshotRecordConfigDigest snapshot)
                            (snapshotRecordCanonicalBytes snapshot)
                        )

snapshotRecordVersion :: Word64
snapshotRecordVersion = 1

-- | The first active revision written by fresh project-plan admission.
initialPlanSnapshotRevision :: Word64
initialPlanSnapshotRevision = 1

snapshotRecordMagic :: ByteString
snapshotRecordMagic = "HOSTBOOTSTRAP-SNAPSHOT"

-- Decoder and persistence ceilings are part of the wire contract. In
-- particular, an attacker-controlled 64-bit frame length is rejected before
-- it reaches 'ByteString.splitAt' or text decoding.
maxSnapshotRecordBytes :: Int
maxSnapshotRecordBytes = 32 * 1024 * 1024

maxSnapshotTextBytes :: Int
maxSnapshotTextBytes = 1024 * 1024

maxCanonicalPlanBytes :: Int
maxCanonicalPlanBytes = 16 * 1024 * 1024

{- | Persist the exact canonical plan bytes together with their revision and
spec/config/plan digests. Every identity is derived from the opaque canonical
snapshot rather than accepted as an independently supplied string.
-}
persistCanonicalPlanSnapshot ::
    UnboundRunLease scope brokerGeneration ->
    Word64 ->
    CanonicalPlanSnapshot ->
    IO (Either ModeError ())
persistCanonicalPlanSnapshot unbound revision snapshot =
    case canonicalSnapshotRecord revision snapshot of
        Left failure -> pure (Left failure)
        Right proposed ->
            withUnboundLeaseEntry unbound $ \session ->
                persistSnapshotRecordAt
                    session
                    (leaseLocationSnapshotKey (unboundRunLeaseLocation unbound))
                    proposed

canonicalSnapshotRecord ::
    Word64 ->
    CanonicalPlanSnapshot ->
    Either ModeError PlanSnapshotRecord
canonicalSnapshotRecord revision snapshot
    | revision == 0 =
        Left (ModeInvalidIdentity "a plan revision must be positive")
    | Text.null spec || Text.null config || Text.null plan || ByteString.null canonicalBytes =
        Left (ModeInvalidIdentity "a canonical plan snapshot needs non-empty identities and bytes")
    | any (not . snapshotTextWithinBound) [spec, config, plan] =
        Left (ModeInvalidIdentity "a canonical plan snapshot identity exceeds the wire bound")
    | ByteString.length canonicalBytes > maxCanonicalPlanBytes =
        Left (ModeInvalidIdentity "a canonical plan snapshot exceeds the wire bound")
    | otherwise = Right (PlanSnapshotRecord revision spec plan (Just (CanonicalMaterial config canonicalBytes)))
  where
    spec = canonicalPlanSnapshotSpecDigest snapshot
    config = canonicalPlanSnapshotConfigDigest snapshot
    plan = canonicalPlanSnapshotDigest snapshot
    canonicalBytes = canonicalPlanSnapshotBytes snapshot

persistSnapshotRecordAt ::
    ProtectedSession session ->
    RecordKey ->
    PlanSnapshotRecord ->
    IO (Either ModeError ())
persistSnapshotRecordAt session key proposed = do
    let payload = encodePlanSnapshotRecord proposed
    observed <- readProtectedRecord session key
    case observed of
        Left failure -> pure (Left (ModeStoreFailure failure))
        Right (Just existing) -> pure (checkExistingSnapshot key proposed payload existing)
        Right Nothing -> do
            written <-
                compareAndSwapProtectedRecord
                    session
                    key
                    ExpectAbsent
                    payload
            case written of
                Right _ -> pure (Right ())
                Left failure -> do
                    -- A competing identical creator is still the same
                    -- idempotent snapshot. A different winner is immutable
                    -- substitution, while a vanished/failed write retains
                    -- the protected-store error that caused this CAS to lose.
                    raced <- readProtectedRecord session key
                    pure $ case raced of
                        Left readFailure -> Left (ModeStoreFailure readFailure)
                        Right (Just existing) ->
                            checkExistingSnapshot key proposed payload existing
                        Right Nothing -> Left (ModeStoreFailure failure)
  where
    checkExistingSnapshot existingKey candidate payload existing
        | protectedRecordBytes existing == payload = Right ()
        | otherwise = case decodePlanSnapshotRecord (protectedRecordBytes existing) of
            Just recorded ->
                Left
                    ( ModeSnapshotMismatch
                        (snapshotDescription candidate)
                        (snapshotDescription recorded)
                    )
            _ -> Left (ModeMalformedRecord (recordKeyText existingKey))

snapshotDescription :: PlanSnapshotRecord -> Text
snapshotDescription record =
    "revision "
        <> showWord (snapshotRecordRevision record)
        <> ", spec "
        <> snapshotRecordSpecDigest record
        <> ", plan "
        <> snapshotRecordPlanDigest record
        <> maybe "" (", config " <>) (snapshotRecordConfigDigest record)

{- | Read a run\'s persisted plan snapshot back and bind its digests. A missing
snapshot is refused rather than defaulted: without one there is nothing a lease
could legitimately be bound to.
-}
verifyPlanSnapshot ::
    UnboundRunLease scope brokerGeneration ->
    ( forall (specDigest :: Type) (planDigest :: Type).
      VerifiedPlanSnapshot scope specDigest planDigest ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
verifyPlanSnapshot unbound use = do
    loaded <-
        withUnboundLeaseEntry unbound $ \session ->
            readVerifiedPlanSnapshotAt
                session
                (leaseLocationSnapshotKey location)
                (unboundRunLeaseIdentity unbound)
                (leaseLocationProjectName location)
                (leaseLocationStoreIdentity location)
    case loaded of
        Left failure -> pure (Left failure)
        Right (SomeVerifiedPlanSnapshot snapshot) -> use snapshot
  where
    location = unboundRunLeaseLocation unbound

{- | Restricted same-package verification for an exact indexed project plan.

Unlike 'verifyPlanSnapshot', this seam preserves the specification identity
already carried by the private 'IndexedPlanSnapshot' and quantifies only the
stable @planDigest@ read from the protected record.  The indexed input has no
public producer or projection, so downstream clients cannot invoke this
refinement independently of an admitted 'ProjectPlan'.

All stable material must agree exactly: specification digest, configuration
digest, canonical bytes, and the content-derived plan digest.  Only then is the
verified value reconstructed under the indexed snapshot's existing
@specDigest@ phantom.
-}
verifyIndexedPlanSnapshot ::
    UnboundRunLease scope brokerGeneration ->
    IndexedPlanSnapshot scope specDigest planId configId ->
    ( forall (planDigest :: Type).
      VerifiedPlanSnapshot scope specDigest planDigest ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
verifyIndexedPlanSnapshot unbound indexed use = do
    loaded <-
        withUnboundLeaseEntry unbound $ \session ->
            readVerifiedPlanSnapshotAt
                session
                (leaseLocationSnapshotKey location)
                (unboundRunLeaseIdentity unbound)
                (leaseLocationProjectName location)
                (leaseLocationStoreIdentity location)
    case loaded of
        Left failure -> pure (Left failure)
        Right (SomeVerifiedPlanSnapshot observed) ->
            case refineVerifiedPlanSnapshot indexed observed of
                Left failure -> pure (Left failure)
                Right verified -> use verified
  where
    location = unboundRunLeaseLocation unbound

{- | Check all retained admission origins before the fresh snapshot protocol
can enter the protected store.

The plan is deliberately not broker-indexed, so its project, store, profile,
and epoch are retained in the hidden plan kernel and compared here.  The
root/lease checks remain explicit as a fail-closed runtime backstop to their
shared nominal indices.
-}
validateFreshPlanSnapshotEvidence ::
    RootInvocationAuthority scope brokerGeneration VerbUp ->
    UnboundRunLease scope brokerGeneration ->
    ProjectPlan scope specDigest planId configId cfg ->
    Either ModeError ()
validateFreshPlanSnapshotEvidence root unbound plan = do
    match "root project" leaseProject (rootAuthorityProjectName root)
    match "root store" leaseStore (rootAuthorityStoreIdentity root)
    matchWord
        "root epoch"
        retainedEpochWord
        (brokerEpochWord (rootAuthorityEpoch root))
    match "plan profile" leaseProfile (projectPlanProfileNameKernel plan)
    matchWord "plan epoch" retainedEpochWord (projectPlanProfileEpochKernel plan)
    match "plan project" leaseProject (projectPlanProfileProjectNameKernel plan)
    match "plan store" leaseStore (projectPlanProfileStoreIdentityKernel plan)
  where
    location = unboundRunLeaseLocation unbound
    leaseProject = leaseLocationProjectName location
    leaseStore = leaseLocationStoreIdentity location
    retainedEpochWord = brokerEpochWord (unboundRunLeaseEpoch unbound)
    leaseProfile = modeWireName (runIdentityMode (unboundRunLeaseIdentity unbound))
    match subject expected observed
        | expected == observed = Right ()
        | otherwise = Left (ModeEvidenceMismatch subject expected observed)
    matchWord subject expected observed =
        match subject (showWord expected) (showWord observed)

-- | Check the retained lease's origins and epoch before rebinding a plan.
validateRestartedPlanSnapshotEvidence ::
    RootInvocationAuthority scope brokerGeneration verb ->
    BoundRunLease scope specDigest planDigest brokerGeneration ->
    ProjectPlan scope specDigest planId configId cfg ->
    Either ModeError ()
validateRestartedPlanSnapshotEvidence root bound plan = do
    match "root project" (leaseLocationProjectName location) (rootAuthorityProjectName root)
    match "root store" (leaseLocationStoreIdentity location) (rootAuthorityStoreIdentity root)
    match "root epoch" (showWord epoch) (showWord (brokerEpochWord (rootAuthorityEpoch root)))
    match "plan profile" (modeWireName (runIdentityMode (boundRunLeaseIdentity bound))) (projectPlanProfileNameKernel plan)
    match "plan epoch" (showWord epoch) (showWord (projectPlanProfileEpochKernel plan))
    match "plan project" (leaseLocationProjectName location) (projectPlanProfileProjectNameKernel plan)
    match "plan store" (leaseLocationStoreIdentity location) (projectPlanProfileStoreIdentityKernel plan)
  where
    location = boundRunLeaseLocation bound
    epoch = brokerEpochWord (boundRunLeaseEpoch bound)
    match subject expected observed
        | expected == observed = Right ()
        | otherwise = Left (ModeEvidenceMismatch subject expected observed)

data SomeRefinedPlanSnapshot scope specDigest
    = forall planDigest.
        SomeRefinedPlanSnapshot
        (VerifiedPlanSnapshot scope specDigest planDigest)

readRefinedIndexedPlanSnapshotAt ::
    ProtectedSession session ->
    UnboundRunLease scope brokerGeneration ->
    IndexedPlanSnapshot scope specDigest planId configId ->
    IO (Either ModeError (SomeRefinedPlanSnapshot scope specDigest))
readRefinedIndexedPlanSnapshotAt session unbound indexed = do
    observed <-
        readVerifiedPlanSnapshotAt
            session
            (leaseLocationSnapshotKey location)
            (unboundRunLeaseIdentity unbound)
            (leaseLocationProjectName location)
            (leaseLocationStoreIdentity location)
    pure $ case observed of
        Left failure -> Left failure
        Right (SomeVerifiedPlanSnapshot snapshot) ->
            SomeRefinedPlanSnapshot <$> refineVerifiedPlanSnapshot indexed snapshot
  where
    location = unboundRunLeaseLocation unbound

{- | Persist and authoritatively read back one exact indexed plan snapshot in
one protected entry.

The retained unbound lease is revalidated before the immutable write.  The
continuation runs only after the protected entry has closed, so later lease or
journal work cannot re-enter the store while its lock is held.
-}
persistAndVerifyIndexedPlanSnapshotKernel ::
    UnboundRunLease scope brokerGeneration ->
    IndexedPlanSnapshot scope specDigest planId configId ->
    ( forall (planDigest :: Type).
      VerifiedPlanSnapshot scope specDigest planDigest ->
      IO result
    ) ->
    IO (Either ModeError result)
persistAndVerifyIndexedPlanSnapshotKernel unbound indexed use = do
    loaded <-
        withUnboundLeaseEntry unbound $ \session -> do
            retained <- readRetainedUnboundLeaseAt session unbound
            case retained of
                Left failure -> pure (Left failure)
                Right _ ->
                    case canonicalSnapshotRecord
                        initialPlanSnapshotRevision
                        (indexedPlanSnapshotCanonicalKernel indexed) of
                        Left failure -> pure (Left failure)
                        Right proposed -> do
                            persisted <-
                                persistSnapshotRecordAt
                                    session
                                    (leaseLocationSnapshotKey (unboundRunLeaseLocation unbound))
                                    proposed
                            case persisted of
                                Left failure -> pure (Left failure)
                                Right () ->
                                    readRefinedIndexedPlanSnapshotAt session unbound indexed
    case loaded of
        Left failure -> pure (Left failure)
        Right (SomeRefinedPlanSnapshot snapshot) -> Right <$> use snapshot

refineVerifiedPlanSnapshot ::
    IndexedPlanSnapshot scope specDigest planId configId ->
    VerifiedPlanSnapshot scope observedSpecDigest planDigest ->
    Either ModeError (VerifiedPlanSnapshot scope specDigest planDigest)
refineVerifiedPlanSnapshot indexed observed
    | planSnapshotSpecDigest observed /= expectedSpec =
        mismatch expectedSpec (planSnapshotSpecDigest observed)
    | planSnapshotConfigDigest observed /= Just expectedConfig =
        mismatch
            expectedConfig
            (maybe "<absent>" id (planSnapshotConfigDigest observed))
    | planSnapshotCanonicalBytes observed /= Just expectedBytes =
        mismatch
            "the indexed plan's exact canonical bytes"
            ( case planSnapshotCanonicalBytes observed of
                Nothing -> "<absent>"
                Just _ -> "different canonical bytes"
            )
    | planSnapshotPlanDigest observed /= expectedPlan =
        mismatch expectedPlan (planSnapshotPlanDigest observed)
    | otherwise = Right (reindexSpec observed)
  where
    canonical = indexedPlanSnapshotCanonicalKernel indexed
    expectedSpec = canonicalPlanSnapshotSpecDigest canonical
    expectedConfig = canonicalPlanSnapshotConfigDigest canonical
    expectedBytes = canonicalPlanSnapshotBytes canonical
    expectedPlan = canonicalPlanSnapshotDigest canonical
    mismatch expected actual = Left (ModeSnapshotMismatch expected actual)
    reindexSpec
        (VerifiedPlanSnapshot run project store revision _ plan material) =
            VerifiedPlanSnapshot
                run
                project
                store
                revision
                expectedSpec
                plan
                material

data SomeVerifiedPlanSnapshot scope
    = forall specDigest planDigest.
        SomeVerifiedPlanSnapshot (VerifiedPlanSnapshot scope specDigest planDigest)

readVerifiedPlanSnapshotAt ::
    ProtectedSession session ->
    RecordKey ->
    RunIdentity scope ->
    Text ->
    Text ->
    IO (Either ModeError (SomeVerifiedPlanSnapshot scope))
readVerifiedPlanSnapshotAt session key run projectName storeIdentity = do
    observed <- readProtectedRecord session key
    pure $ case observed of
        Left failure -> Left (ModeStoreFailure failure)
        Right Nothing -> Left (ModeSnapshotMissing (runIdentityText run))
        Right (Just record) -> case decodePlanSnapshotRecord (protectedRecordBytes record) of
            Just snapshot ->
                Right
                    ( SomeVerifiedPlanSnapshot
                        ( VerifiedPlanSnapshot
                            (runIdentityKey run)
                            projectName
                            storeIdentity
                            (snapshotRecordRevision snapshot)
                            (snapshotRecordSpecDigest snapshot)
                            (snapshotRecordPlanDigest snapshot)
                            (snapshotRecordCanonicalMaterial snapshot)
                        )
                    )
            Nothing -> Left (ModeMalformedRecord (recordKeyText key))

verifyPlanSnapshotInSession ::
    ProtectedSession session ->
    RecordKey ->
    RunIdentity scope ->
    Text ->
    Text ->
    ( forall (specDigest :: Type) (planDigest :: Type).
      VerifiedPlanSnapshot scope specDigest planDigest ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
verifyPlanSnapshotInSession session key run projectName storeIdentity use = do
    loaded <- readVerifiedPlanSnapshotAt session key run projectName storeIdentity
    case loaded of
        Left failure -> pure (Left failure)
        Right (SomeVerifiedPlanSnapshot snapshot) -> use snapshot

encodePlanSnapshotRecord :: PlanSnapshotRecord -> ByteString
encodePlanSnapshotRecord record =
    LazyByteString.toStrict
        ( Builder.toLazyByteString
            ( Builder.byteString snapshotRecordMagic
                <> Builder.word64BE snapshotRecordVersion
                <> Builder.word64BE (snapshotRecordRevision record)
                <> encodeSnapshotText (snapshotRecordSpecDigest record)
                <> encodeSnapshotText (snapshotRecordPlanDigest record)
                <> case snapshotRecordCanonicalMaterial record of
                    Nothing -> Builder.word8 0
                    Just canonical ->
                        Builder.word8 1
                            <> encodeSnapshotText (canonicalMaterialConfigDigest canonical)
                            <> encodeSnapshotBytes (canonicalMaterialBytes canonical)
            )
        )

decodePlanSnapshotRecord :: ByteString -> Maybe PlanSnapshotRecord
decodePlanSnapshotRecord payload
    | ByteString.length payload > maxSnapshotRecordBytes = Nothing
    | otherwise =
        decodeCanonicalSnapshotRecord payload

decodeCanonicalSnapshotRecord :: ByteString -> Maybe PlanSnapshotRecord
decodeCanonicalSnapshotRecord payload = do
    remainingAfterMagic <- ByteString.stripPrefix snapshotRecordMagic payload
    (version, afterVersion) <- takeSnapshotWord remainingAfterMagic
    if version /= snapshotRecordVersion then Nothing else pure ()
    (revision, afterRevision) <- takeSnapshotWord afterVersion
    (spec, afterSpec) <- takeSnapshotText afterRevision
    (plan, afterPlan) <- takeSnapshotText afterSpec
    (canonicalTag, afterTag) <- ByteString.uncons afterPlan
    (material, trailing) <-
        case canonicalTag of
            0 -> pure (Nothing, afterTag)
            1 -> do
                (configDigest, afterConfig) <- takeSnapshotText afterTag
                (bytes, afterBytes) <- takeSnapshotBytesBounded maxCanonicalPlanBytes afterConfig
                pure (Just (CanonicalMaterial configDigest bytes), afterBytes)
            _ -> Nothing
    if revision == 0
        || Text.null spec
        || Text.null plan
        || maybe
            False
            (\canonical -> Text.null (canonicalMaterialConfigDigest canonical) || ByteString.null (canonicalMaterialBytes canonical))
            material
        || not (ByteString.null trailing)
        then Nothing
        else
            Just
                (PlanSnapshotRecord revision spec plan material)

encodeSnapshotText :: Text -> Builder.Builder
encodeSnapshotText = encodeSnapshotBytes . TextEncoding.encodeUtf8

encodeSnapshotBytes :: ByteString -> Builder.Builder
encodeSnapshotBytes bytes =
    Builder.word64BE (fromIntegral (ByteString.length bytes))
        <> Builder.byteString bytes

takeSnapshotText :: ByteString -> Maybe (Text, ByteString)
takeSnapshotText input = do
    (bytes, remaining) <- takeSnapshotBytesBounded maxSnapshotTextBytes input
    value <- either (const Nothing) Just (TextEncoding.decodeUtf8' bytes)
    pure (value, remaining)

takeSnapshotBytesBounded :: Int -> ByteString -> Maybe (ByteString, ByteString)
takeSnapshotBytesBounded limit input = do
    (rawLength, remaining) <- takeSnapshotWord input
    if rawLength > fromIntegral limit
        then Nothing
        else do
            let requested = fromIntegral rawLength
                (value, trailing) = ByteString.splitAt requested remaining
            if ByteString.length value == requested
                then Just (value, trailing)
                else Nothing

takeSnapshotWord :: ByteString -> Maybe (Word64, ByteString)
takeSnapshotWord input =
    let (rawWord, remaining) = ByteString.splitAt 8 input
     in if ByteString.length rawWord /= 8
            then Nothing
            else
                Just
                    ( ByteString.foldl' (\value byte -> value * 256 + fromIntegral byte) 0 rawWord
                    , remaining
                    )

snapshotTextWithinBound :: Text -> Bool
snapshotTextWithinBound =
    (<= maxSnapshotTextBytes) . ByteString.length . TextEncoding.encodeUtf8

-- Run leases ---------------------------------------------------------------------

-- | Protected record locations retained by one run's lease capabilities.
data LeaseLocation = LeaseLocation
    { leaseLocationStore :: ProtectedStore
    , leaseLocationProjectName :: Text
    , leaseLocationStoreIdentity :: Text
    , leaseLocationLeaseKey :: RecordKey
    , leaseLocationSnapshotKey :: RecordKey
    , leaseLocationInvocationKey :: RecordKey
    , leaseLocationMigrationKey :: RecordKey
    , leaseLocationProfileKey :: RecordKey
    }

{- | A recorded run lease that is not yet bound to a plan snapshot. A snapshot
may already have been persisted. This lease authorizes no effect; its only
powers are to be bound or to be closed by the sweep after proving it recorded
none.
-}
type role UnboundRunLease nominal nominal

data UnboundRunLease scope brokerGeneration
    = UnboundRunLease
        (RunIdentity scope)
        LeaseLocation
        (BrokerEpoch brokerGeneration)
        Word64

instance Show (UnboundRunLease scope brokerGeneration) where
    show (UnboundRunLease run _ epoch _) =
        "UnboundRunLease " <> Text.unpack (runIdentityText run) <> " " <> show epoch

unboundRunLeaseRunText :: UnboundRunLease scope brokerGeneration -> Text
unboundRunLeaseRunText (UnboundRunLease run _ _ _) = runIdentityText run

unboundRunLeaseIdentity :: UnboundRunLease scope brokerGeneration -> RunIdentity scope
unboundRunLeaseIdentity (UnboundRunLease run _ _ _) = run

unboundRunLeaseLocation :: UnboundRunLease scope brokerGeneration -> LeaseLocation
unboundRunLeaseLocation (UnboundRunLease _ location _ _) = location

unboundRunLeaseEpoch ::
    UnboundRunLease scope brokerGeneration -> BrokerEpoch brokerGeneration
unboundRunLeaseEpoch (UnboundRunLease _ _ epoch _) = epoch

unboundRunLeaseRecordVersion :: UnboundRunLease scope brokerGeneration -> Word64
unboundRunLeaseRecordVersion (UnboundRunLease _ _ _ version) = version

withUnboundLeaseEntry ::
    UnboundRunLease scope brokerGeneration ->
    (forall session. ProtectedSession session -> IO (Either ModeError result)) ->
    IO (Either ModeError result)
withUnboundLeaseEntry unbound action = do
    entered <- withProtectedEntry (leaseLocationStore location) $ \session -> do
        clear <- refuseReverseRootIntentForName session (leaseLocationProjectName location)
        case clear of
            Left failure -> pure (Right (Left failure))
            Right () -> Right <$> action session
    pure $ case entered of
        Left failure -> Left (ModeStoreFailure failure)
        Right result -> result
  where
    location = unboundRunLeaseLocation unbound

-- | The admission path that produced a bound lease.
data BindingOrigin = FreshBinding | ExistingBinding | MigratedBinding | ActivatedMigrationBinding
    deriving (Eq)

{- | A lease bound to one verified plan snapshot. Every prepared operation
requires it, so an effect cannot precede the snapshot it claims to belong to.
-}
type role BoundRunLease nominal nominal nominal nominal

data BoundRunLease scope specDigest planDigest brokerGeneration
    = BoundRunLease
        (RunIdentity scope)
        LeaseLocation
        Text
        Text
        (BrokerEpoch brokerGeneration)
        RecordVersion
        BindingOrigin

instance Show (BoundRunLease scope specDigest planDigest brokerGeneration) where
    show (BoundRunLease run _ spec plan epoch _ _) =
        "BoundRunLease "
            <> Text.unpack (runIdentityText run)
            <> " "
            <> show spec
            <> " "
            <> show plan
            <> " "
            <> show (brokerEpochWord epoch)

boundRunLeaseRunText :: BoundRunLease scope specDigest planDigest brokerGeneration -> Text
boundRunLeaseRunText (BoundRunLease run _ _ _ _ _ _) = runIdentityText run

boundRunLeaseIdentity ::
    BoundRunLease scope specDigest planDigest brokerGeneration -> RunIdentity scope
boundRunLeaseIdentity (BoundRunLease run _ _ _ _ _ _) = run

harnessBoundRunId ::
    BoundRunLease (Harness projectId runId) specDigest planDigest brokerGeneration ->
    RunId runId
harnessBoundRunId bound = case boundRunLeaseIdentity bound of
    HarnessRunIdentity run -> run

boundRunLeaseLocation ::
    BoundRunLease scope specDigest planDigest brokerGeneration ->
    LeaseLocation
boundRunLeaseLocation (BoundRunLease _ location _ _ _ _ _) = location

boundRunLeaseSpecDigest ::
    BoundRunLease scope specDigest planDigest brokerGeneration -> Text
boundRunLeaseSpecDigest (BoundRunLease _ _ spec _ _ _ _) = spec

boundRunLeasePlanDigest ::
    BoundRunLease scope specDigest planDigest brokerGeneration -> Text
boundRunLeasePlanDigest (BoundRunLease _ _ _ plan _ _ _) = plan

boundRunLeaseEpoch ::
    BoundRunLease scope specDigest planDigest brokerGeneration ->
    BrokerEpoch brokerGeneration
boundRunLeaseEpoch (BoundRunLease _ _ _ _ epoch _ _) = epoch

boundRunLeaseRecordVersion ::
    BoundRunLease scope specDigest planDigest brokerGeneration -> RecordVersion
boundRunLeaseRecordVersion (BoundRunLease _ _ _ _ _ version _) = version

{- | The sole public plan-bound acquisition-journal opener.

The hidden witness is forced before any store access. All in-memory evidence is
compared first. One entry in the store retained by the opaque bound lease then
revalidates the live project mode/epoch, exact bound-lease record key/version
and bytes, and protected canonical snapshot. Only after every comparison does
Session open or resume the dedicated acquisition record. The caller callback is
invoked after that protected entry has closed.
-}
withAcquisitionJournal ::
    forall scope brokerGeneration verb specDigest planDigest planId configId cfg result.
    RootInvocationAuthority scope brokerGeneration verb ->
    BoundRunLease scope specDigest planDigest brokerGeneration ->
    BoundPlanSnapshot scope specDigest planDigest planId ->
    PlanDigestBinding scope specDigest planDigest planId ->
    ProjectPlan scope specDigest planId configId cfg ->
    (AcquisitionJournal scope planId brokerGeneration -> IO result) ->
    IO (Either LifecycleError result)
withAcquisitionJournal root bound boundSnapshot binding plan use =
    case consumeAcquisitionJournalAdmissionKernel admission of
        () ->
            case validateRetainedEvidence of
                Left failure -> pure (Left failure)
                Right () -> do
                    entered <-
                        withProtectedEntry store $ \session -> do
                            admitted <- validateLiveEvidence session
                            pure (Right admitted)
                    case entered of
                        Left failure -> pure (Left (SessionStoreFailure failure))
                        Right (Left failure) -> pure (Left failure)
                        Right (Right journal) -> Right <$> use journal
  where
    admission = acquisitionJournalAdmissionKernel
    runIdentity = boundRunLeaseIdentity bound
    location = boundRunLeaseLocation bound
    store = leaseLocationStore location
    project = leaseLocationProjectName location
    storeIdentity = leaseLocationStoreIdentity location
    run = boundRunLeaseRunText bound
    specDigest = boundRunLeaseSpecDigest bound
    planDigest = boundRunLeasePlanDigest bound
    epoch = boundRunLeaseEpoch bound
    epochWord = brokerEpochWord epoch
    leaseKey = leaseLocationLeaseKey location
    leaseVersion = boundRunLeaseRecordVersion bound
    BoundRunLease _ _ _ _ _ _ bindingOrigin = bound
    profileName = projectPlanProfileNameKernel plan
    expectedProfileName = modeWireName (runIdentityMode runIdentity)
    indexed = projectPlanIndexedSnapshotKernel plan
    canonical = indexedPlanSnapshotCanonicalKernel indexed
    canonicalSpec = canonicalPlanSnapshotSpecDigest canonical
    canonicalPlan = canonicalPlanSnapshotDigest canonical
    canonicalConfig = canonicalPlanSnapshotConfigDigest canonical
    canonicalBytes = canonicalPlanSnapshotBytes canonical
    rootVerb = projectVerbName (rootAuthorityVerb root)
    coordinates = boundLeaseAcquisitionBindingCoordinates (rootAuthorityVerb root) bound

    validateRetainedEvidence = do
        requirePositive "broker epoch" epochWord
        requirePositive "lease record version" (recordVersionWord leaseVersion)
        requireText "root project" project (rootAuthorityProjectName root)
        requireText "root store" storeIdentity (rootAuthorityStoreIdentity root)
        requireWord "root broker epoch" epochWord (brokerEpochWord (rootAuthorityEpoch root))
        requireText "plan project" project (projectPlanProfileProjectNameKernel plan)
        requireText "plan store" storeIdentity (projectPlanProfileStoreIdentityKernel plan)
        requireWord "plan broker epoch" epochWord (projectPlanProfileEpochKernel plan)
        requireText "plan stable scope" expectedProfileName profileName
        requireText "plan specification digest" specDigest canonicalSpec
        requireText "plan digest" planDigest canonicalPlan
        requireText "digest binding" planDigest (planDigestBindingDigestKernel binding)
        requireBytes "bound snapshot bytes" canonicalBytes (boundPlanSnapshotBytesKernel boundSnapshot)
        requireNonempty "run" run
        requireNonempty "root verb" rootVerb

    validateLiveEvidence ::
        forall session.
        ProtectedSession session ->
        IO (Either LifecycleError (AcquisitionJournal scope planId brokerGeneration))
    validateLiveEvidence session = do
        liveResult <- validateLiveBinding session
        case liveResult of
            Left failure -> pure (Left failure)
            Right () -> openAcquisition session

    openAcquisition ::
        forall session.
        ProtectedSession session ->
        IO (Either LifecycleError (AcquisitionJournal scope planId brokerGeneration))
    openAcquisition session
        | bindingOrigin == ActivatedMigrationBinding =
            openMigratedAcquisitionJournalKernel admission store session validateLiveBinding coordinates
        | FreshBinding <- bindingOrigin
        , HarnessRunIdentity _ <- runIdentity
        , ProjectUp <- rootAuthorityVerb root = do
            reopened <- reopenClosedHarnessJournalKernel admission session planDigest
            case reopened of
                Left failure -> pure (Left failure)
                Right () -> openAcquisitionJournalKernel admission store session validateLiveBinding coordinates
        | otherwise =
            openAcquisitionJournalKernel admission store session validateLiveBinding coordinates

    validateLiveBinding ::
        forall session.
        ProtectedSession session ->
        IO (Either LifecycleError ())
    validateLiveBinding session = do
        modeResult <- validateLiveMode session
        case modeResult of
            Left failure -> pure (Left failure)
            Right () -> do
                allocated <- validateAllocatedBrokerEpochKernel session epoch
                case allocated of
                    Left failure -> pure (Left (SessionAuthorityFailure failure))
                    Right () -> do
                        leaseResult <- validateLiveLease session
                        case leaseResult of
                            Left failure -> pure (Left failure)
                            Right Nothing -> validateLiveSnapshot session
                            Right (Just migration) -> validateLiveMigration session migration

    validateLiveMode :: forall session. ProtectedSession session -> IO (Either LifecycleError ())
    validateLiveMode session =
        case modeKeyForName project of
            Left failure -> pure (Left (modeFailure "mode record key" failure))
            Right key -> do
                observed <- readProtectedRecord session key
                pure $ case observed of
                    Left failure -> Left (SessionStoreFailure failure)
                    Right Nothing ->
                        Left (SessionAcquisitionBindingMismatch "live mode" expectedProfileName "absent")
                    Right (Just record) -> case decodeMode (protectedRecordBytes record) of
                        Nothing -> Left (SessionRecordCorrupt "project mode")
                        Just (liveMode, liveEpoch) -> do
                            requireText "live mode" expectedProfileName (modeWireName liveMode)
                            requireWord "live mode broker epoch" epochWord liveEpoch

    validateLiveLease :: forall session. ProtectedSession session -> IO (Either LifecycleError (Maybe StableMigrationKey))
    validateLiveLease session = do
        observed <- readProtectedRecord session leaseKey
        pure $ case observed of
            Left failure -> Left (SessionStoreFailure failure)
            Right Nothing ->
                Left (SessionAcquisitionBindingMismatch "live lease record" (recordKeyText leaseKey) "absent")
            Right (Just record) ->
                case decodeLease (protectedRecordBytes record) of
                    Just (LeaseBound liveEpoch liveSpec livePlan) -> do
                        checkLease record liveEpoch liveSpec livePlan (LeaseBound epochWord specDigest planDigest)
                        Right Nothing
                    Just held@(LeaseMigrated liveEpoch key _ _ oldPlan liveSpec livePlan)
                        | bindingOrigin == ActivatedMigrationBinding && expectedProfileName == "production" -> do
                            checkLease record liveEpoch liveSpec livePlan held
                            requireText "migration stable key" ("production." <> oldPlan <> "." <> planDigest) key
                            Right (Just (StableMigrationKey key))
                    Just other ->
                        Left
                            ( SessionAcquisitionBindingMismatch
                                "live lease state"
                                "bound"
                                (leaseStateName other)
                            )
                    Nothing -> Left (SessionRecordCorrupt "run lease")

    checkLease record liveEpoch liveSpec livePlan expected = do
        requireWord "live lease record version" (recordVersionWord leaseVersion) (recordVersionWord (protectedRecordVersion record))
        requireWord "live lease broker epoch" epochWord liveEpoch
        requireText "live lease specification digest" specDigest liveSpec
        requireText "live lease plan digest" planDigest livePlan
        requireBytes "live lease bytes" (encodeLease expected) (protectedRecordBytes record)

    validateLiveMigration :: forall session. ProtectedSession session -> StableMigrationKey -> IO (Either LifecycleError ())
    validateLiveMigration session key = do
        revision <- readProtectedRecord session (leaseLocationMigrationKey location)
        observed <- readProspectiveSnapshotForName session project key
        pure $ do
            marker <- either (Left . SessionStoreFailure) Right revision
            requireMaybeBytes "completed migration" (encodeRevisionKind (CompletedMigration (stableMigrationKeyText key))) (protectedRecordBytes <$> marker)
            (spec, planDigestValue, config, bytes) <- either (Left . modeFailure "ranked migration snapshot") Right observed
            requireText "migrated snapshot specification digest" specDigest spec
            requireText "migrated snapshot plan digest" planDigest planDigestValue
            requireText "migrated snapshot configuration digest" canonicalConfig config
            requireBytes "migrated snapshot canonical bytes" canonicalBytes bytes

    validateLiveSnapshot :: forall session. ProtectedSession session -> IO (Either LifecycleError ())
    validateLiveSnapshot session = do
        observed <-
            readVerifiedPlanSnapshotAt
                session
                (leaseLocationSnapshotKey location)
                runIdentity
                project
                storeIdentity
        pure $ case observed of
            Left failure -> Left (modeFailure "protected snapshot" failure)
            Right (SomeVerifiedPlanSnapshot snapshot) -> do
                requireText "live snapshot specification digest" specDigest (planSnapshotSpecDigest snapshot)
                requireText "live snapshot plan digest" planDigest (planSnapshotPlanDigest snapshot)
                requireMaybeText
                    "live snapshot configuration digest"
                    canonicalConfig
                    (planSnapshotConfigDigest snapshot)
                requireMaybeBytes
                    "live snapshot canonical bytes"
                    canonicalBytes
                    (planSnapshotCanonicalBytes snapshot)

    requireNonempty field value
        | Text.null value = Left (SessionAcquisitionBindingInvalid field)
        | otherwise = Right ()
    requirePositive field value
        | value == 0 = Left (SessionAcquisitionBindingInvalid field)
        | otherwise = Right ()
    requireText field expected observed
        | expected == observed = Right ()
        | otherwise = Left (SessionAcquisitionBindingMismatch field expected observed)
    requireWord field expected observed =
        requireText field (showWord expected) (showWord observed)
    requireBytes field expected observed
        | expected == observed = Right ()
        | otherwise = Left (SessionAcquisitionBindingMismatch field "exact bytes" "different bytes")
    requireMaybeText field expected observed = case observed of
        Just actual -> requireText field expected actual
        Nothing -> Left (SessionAcquisitionBindingMismatch field expected "absent")
    requireMaybeBytes field expected observed = case observed of
        Just actual -> requireBytes field expected actual
        Nothing -> Left (SessionAcquisitionBindingMismatch field "exact bytes" "absent")
    modeFailure field failure = case failure of
        ModeStoreFailure storeFailure -> SessionStoreFailure storeFailure
        _ ->
            SessionAcquisitionBindingMismatch
                field
                "valid retained evidence"
                (modeErrorMessage failure)

{- | Purely prove that a later authority gate was given the exact bound lease
and expected root verb retained by an acquisition journal.

The public lease projections intentionally omit its store, project, record
key/version, and broker evidence.  Keeping this comparison beside the opaque
'BoundRunLease' representation lets the specialized authority facade reject a
hostile phantom substitution without exposing those members individually.
The caller supplies its independently admitted verb; a lease alone carries no
root verb.
-}
validateBoundRunLeaseAcquisitionJournal ::
    ProjectVerb verb ->
    BoundRunLease scope specDigest planDigest brokerGeneration ->
    AcquisitionJournal scope planId brokerGeneration ->
    Either LifecycleError ()
validateBoundRunLeaseAcquisitionJournal verb bound journal =
    validateAcquisitionJournalBindingKernel journal (boundLeaseAcquisitionBindingCoordinates verb bound)

boundLeaseAcquisitionBindingCoordinates ::
    ProjectVerb verb ->
    BoundRunLease scope specDigest planDigest brokerGeneration ->
    AcquisitionBindingCoordinates
boundLeaseAcquisitionBindingCoordinates verb bound =
    AcquisitionBindingCoordinates
        { acquisitionBindingStableScope = modeWireName (runIdentityMode (boundRunLeaseIdentity bound))
        , acquisitionBindingProject = leaseLocationProjectName location
        , acquisitionBindingStore = leaseLocationStoreIdentity location
        , acquisitionBindingSnapshotDigest = boundRunLeasePlanDigest bound
        , acquisitionBindingLeaseRecord = recordKeyText (leaseLocationLeaseKey location)
        , acquisitionBindingLeaseVersion = recordVersionWord (boundRunLeaseRecordVersion bound)
        , acquisitionBindingRun = boundRunLeaseRunText bound
        , acquisitionBindingSpecDigest = boundRunLeaseSpecDigest bound
        , acquisitionBindingLeasePlanDigest = boundRunLeasePlanDigest bound
        , acquisitionBindingBrokerEpoch = brokerEpochWord (boundRunLeaseEpoch bound)
        , acquisitionBindingRootVerb = projectVerbName verb
        }
  where
    location = boundRunLeaseLocation bound

{- | Proof that one exact plan binding was fresh, so no recovery is owed.

The constructor is private and all five indices are nominal.  In particular,
generic lease binding cannot invent the local @planId@; only the fresh
project-plan snapshot leaf can supply the hidden matching digest binding.
-}
type role NormalActiveRecovery nominal nominal nominal nominal nominal

data NormalActiveRecovery scope specDigest planDigest planId brokerGeneration
    = NormalActiveRecovery
        (RunIdentity scope)
        Text
        Text
        (BrokerEpoch brokerGeneration)

instance Show (NormalActiveRecovery scope specDigest planDigest planId brokerGeneration) where
    show (NormalActiveRecovery run spec plan epoch) =
        "NormalActiveRecovery "
            <> Text.unpack (runIdentityText run)
            <> " "
            <> show spec
            <> " "
            <> show plan
            <> " "
            <> show epoch

normalActiveRecoveryRunText ::
    NormalActiveRecovery scope specDigest planDigest planId brokerGeneration ->
    Text
normalActiveRecoveryRunText (NormalActiveRecovery run _ _ _) = runIdentityText run

newtype LeaseConflict = LeaseConflict ModeError
    deriving (Eq, Show)

leaseConflictMessage :: LeaseConflict -> Text
leaseConflictMessage (LeaseConflict failure) = modeErrorMessage failure

{- | Bind a lease to the exact verified plan snapshot, in one protected
compare-and-swap over the recorded lease.

The writer 'persistCanonicalPlanSnapshot' derives the snapshot's digests from
an opaque canonical plan. 'VerifiedPlanSnapshot' retains the exact protected
readback, rather than independently supplied digest text. Indexed admission
joins its canonical bytes and digests to the admitted plan; the successor lease
record can classify an abandoned run without a config.

This fresh transition accepts only the exact retained unbound record version.
An already-bound lease is a 'LeaseConflict' and yields no authority; recovery
must enter through the separate existing-bound admission, which cannot mint
'NormalActiveRecovery'.
-}
bindRunLease ::
    UnboundRunLease scope brokerGeneration ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    (BoundRunLease scope specDigest planDigest brokerGeneration -> IO result) ->
    IO (Either LeaseConflict result)
bindRunLease unbound snapshot use =
    do
        bound <- bindFreshRunLease unbound snapshot
        case bound of
            Left failure -> pure (Left (LeaseConflict failure))
            Right lease -> Right <$> use lease

{- | Fresh-only binding for the exact locally admitted plan identity.

The private indexed snapshot makes this seam unavailable to external callers;
the opaque digest binding then pins @planId@ and @planDigest@ to that same
snapshot.  A failed or already-completed lease CAS yields no normal-active
evidence.
-}
bindRunLeaseWithPlanRecovery ::
    UnboundRunLease scope brokerGeneration ->
    IndexedPlanSnapshot scope specDigest planId configId ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    PlanDigestBinding scope specDigest planDigest planId ->
    ( BoundRunLease scope specDigest planDigest brokerGeneration ->
      NormalActiveRecovery scope specDigest planDigest planId brokerGeneration ->
      IO result
    ) ->
    IO (Either LeaseConflict result)
bindRunLeaseWithPlanRecovery unbound indexed snapshot binding use =
    case refineVerifiedPlanSnapshot indexed snapshot of
        Left failure -> pure (Left (LeaseConflict failure))
        Right exact
            | planDigestBindingDigestKernel binding /= planSnapshotPlanDigest exact ->
                pure
                    ( Left
                        ( LeaseConflict
                            ( ModeSnapshotMismatch
                                (planSnapshotPlanDigest exact)
                                (planDigestBindingDigestKernel binding)
                            )
                        )
                    )
            | otherwise -> do
                bound <- bindFreshRunLease unbound exact
                case bound of
                    Left failure -> pure (Left (LeaseConflict failure))
                    Right lease ->
                        Right
                            <$> use
                                lease
                                ( NormalActiveRecovery
                                    (unboundRunLeaseIdentity unbound)
                                    (planSnapshotSpecDigest exact)
                                    (planSnapshotPlanDigest exact)
                                    (unboundRunLeaseEpoch unbound)
                                )

bindFreshRunLease ::
    UnboundRunLease scope brokerGeneration ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    IO (Either ModeError (BoundRunLease scope specDigest planDigest brokerGeneration))
bindFreshRunLease unbound snapshot =
    case validateLeaseSnapshot unbound snapshot of
        Left failure -> pure (Left failure)
        Right () -> withUnboundLeaseEntry unbound $ \session -> do
            let location = unboundRunLeaseLocation unbound
                run = unboundRunLeaseIdentity unbound
                epoch = unboundRunLeaseEpoch unbound
                specDigest = planSnapshotSpecDigest snapshot
                planDigest = planSnapshotPlanDigest snapshot
            retained <- readRetainedUnboundLeaseAt session unbound
            case retained of
                Left failure -> pure (Left failure)
                Right record -> do
                    written <-
                        compareAndSwapProtectedRecord
                            session
                            (leaseLocationLeaseKey location)
                            (ExpectVersion (protectedRecordVersion record))
                            ( encodeLease
                                ( LeaseBound
                                    (brokerEpochWord epoch)
                                    specDigest
                                    planDigest
                                )
                            )
                    pure $ case written of
                        Left failure -> Left (ModeStoreFailure failure)
                        Right version ->
                            Right
                                (BoundRunLease run location specDigest planDigest epoch version FreshBinding)

readRetainedUnboundLeaseAt ::
    ProtectedSession session ->
    UnboundRunLease scope brokerGeneration ->
    IO (Either ModeError ProtectedRecord)
readRetainedUnboundLeaseAt session unbound = do
    observed <- readProtectedRecord session (leaseLocationLeaseKey location)
    pure $ case observed of
        Left failure -> Left (ModeStoreFailure failure)
        Right Nothing -> Left (ModeLeaseMissing (runIdentityText run))
        Right (Just record) -> case decodeLease (protectedRecordBytes record) of
            Just (LeaseUnbound recordedEpoch)
                | recordedEpoch /= brokerEpochWord epoch ->
                    Left (ModeEpochMismatch recordedEpoch (brokerEpochWord epoch))
                | recordVersionWord (protectedRecordVersion record)
                    /= unboundRunLeaseRecordVersion unbound ->
                    Left
                        ( ModeLeaseNotBindable
                            (runIdentityText run)
                            "the retained unbound lease version is stale"
                        )
                | otherwise -> Right record
            Just other ->
                Left (ModeLeaseNotBindable (runIdentityText run) (leaseStateName other))
            Nothing ->
                Left (ModeMalformedRecord (recordKeyText (leaseLocationLeaseKey location)))
  where
    location = unboundRunLeaseLocation unbound
    run = unboundRunLeaseIdentity unbound
    epoch = unboundRunLeaseEpoch unbound

validateLeaseSnapshot ::
    UnboundRunLease scope brokerGeneration ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    Either ModeError ()
validateLeaseSnapshot unbound snapshot
    | runIdentityKey (unboundRunLeaseIdentity unbound) /= planSnapshotRunKey snapshot = mismatch runName snapshotRun
    | leaseLocationProjectName location /= planSnapshotProjectName snapshot =
        mismatch (leaseLocationProjectName location) (planSnapshotProjectName snapshot)
    | leaseLocationStoreIdentity location /= planSnapshotStoreIdentity snapshot =
        mismatch (leaseLocationStoreIdentity location) (planSnapshotStoreIdentity snapshot)
    | otherwise = Right ()
  where
    location = unboundRunLeaseLocation unbound
    runName = unboundRunLeaseRunText unbound
    snapshotRun = planSnapshotRunText snapshot
    mismatch expected observed = Left (ModeSnapshotMismatch expected observed)

-- Bound-invocation recovery -------------------------------------------------------

{- | The stable, idempotent key a terminal Production acknowledgment was
recorded under. Recovery may only /resume/ this exact key; it cannot invent a
new close.
-}
newtype InvocationCloseKey = InvocationCloseKey Text
    deriving (Eq, Ord)

instance Show InvocationCloseKey where
    show (InvocationCloseKey value) = "InvocationCloseKey " <> show value

{- | The only constructor. The key must be stable and record-safe: a caller
derives it from the run and verb it closes, and an empty or separator-bearing
value is refused so a key can never shift the meaning of the fields after it.
-}
mkInvocationCloseKey :: Text -> Either ModeError InvocationCloseKey
mkInvocationCloseKey raw
    | Text.null raw =
        Left (ModeInvalidIdentity "an invocation close key must not be empty")
    | Text.length raw > 64 =
        Left (ModeInvalidIdentity "an invocation close key must be at most 64 characters")
    | not (Text.all legal raw) =
        Left
            ( ModeInvalidIdentity
                ("an invocation close key may contain only alphanumerics, '-' and '.': " <> raw)
            )
    | otherwise = Right (InvocationCloseKey raw)
  where
    legal character = isAscii character && (isAlphaNum character || character == '-' || character == '.')

invocationCloseKeyText :: InvocationCloseKey -> Text
invocationCloseKeyText (InvocationCloseKey value) = value

{- | What the durable invocation record says about a bound lease that did not
settle. This is the /whole/ closed set of dispositions: there is no "unknown"
default, because an absent record is itself the definite Open observation.
-}
data InvocationDisposition
    = -- | No terminal record: the invocation was still operating.
      InvocationOpen
    | {- | An ordinary Production @up@\/@down@ recorded its terminal
      acknowledgment and did not finish closing its lease.
      -}
      InvocationAcknowledged InvocationCloseKey
    | -- | A Harness run persisted its Closing epoch and did not finish.
      InvocationClosing Word64
    deriving (Eq, Show)

{- | Package-private scope-only observation used while classifying an abandoned
Harness invocation that reached a plan. Its constructor is private and its
sole producer starts from a sweep-verified bound lease, so a caller cannot
claim recovery authority for a run that never bound one.

The value itself authorizes nothing. Harness classification refuses a
Production terminal acknowledgment rather than treating it as a Harness
revision.
-}
type role ObservedBoundInvocationRecovery nominal

data ObservedBoundInvocationRecovery scope
    = ObservedBoundInvocationRecovery (RunIdentity scope) Text Text InvocationDisposition

instance Show (ObservedBoundInvocationRecovery scope) where
    show (ObservedBoundInvocationRecovery run spec plan disposition) =
        "ObservedBoundInvocationRecovery "
            <> Text.unpack (runIdentityText run)
            <> " "
            <> show spec
            <> " "
            <> show plan
            <> " "
            <> show disposition

{- | An exact existing-bound Production admission.

All five parameters are nominal.  The hidden representation retains the run,
project and protected-store origin, both stable digests, exact recorded broker
generation, and the already classified durable Open revision.  It carries no
journal, cursor, migration policy, replay, or effect authority.
-}
type role BoundInvocationRecovery nominal nominal nominal nominal nominal

data BoundInvocationRecovery scope specDigest planDigest planId brokerGeneration
    = BoundInvocationRecovery
        (RunIdentity scope)
        Text
        Text
        Text
        Text
        (BrokerEpoch brokerGeneration)
        OpenRevisionKind

instance
    Show
        ( BoundInvocationRecovery
            scope
            specDigest
            planDigest
            planId
            brokerGeneration
        )
    where
    show (BoundInvocationRecovery run project _store spec plan epoch kind) =
        "BoundInvocationRecovery "
            <> Text.unpack (runIdentityText run)
            <> " "
            <> show project
            <> " "
            <> show spec
            <> " "
            <> show plan
            <> " "
            <> show epoch
            <> " "
            <> show kind

boundInvocationRecoveryRunText ::
    BoundInvocationRecovery scope specDigest planDigest planId brokerGeneration ->
    Text
boundInvocationRecoveryRunText (BoundInvocationRecovery run _ _ _ _ _ _) = runIdentityText run

boundInvocationRecoveryRevisionKind ::
    BoundInvocationRecovery scope specDigest planDigest planId brokerGeneration ->
    OpenRevisionKind
boundInvocationRecoveryRevisionKind (BoundInvocationRecovery _ _ _ _ _ _ kind) = kind

-- Existing-bound reverse-root reauthorization ---------------------------------

{- | The Open branch: the invocation was still operating, so its /revision/ has
to be recovered. Its constructor is private, and it is reached only after the
terminal dispositions have been ruled out.
-}
type role OpenRevisionRecovery nominal

data OpenRevisionRecovery scope
    = OpenRevisionRecovery (RunIdentity scope) Text Text OpenRevisionKind

instance Show (OpenRevisionRecovery scope) where
    show (OpenRevisionRecovery run spec plan kind) =
        "OpenRevisionRecovery "
            <> Text.unpack (runIdentityText run)
            <> " "
            <> show spec
            <> " "
            <> show plan
            <> " "
            <> show kind

openRevisionRecoveryRunText :: OpenRevisionRecovery scope -> Text
openRevisionRecoveryRunText (OpenRevisionRecovery run _ _ _) = runIdentityText run

{- | Which revision recovery the Open branch selects (§ EE). A recorded
migration key distinguishes a staging that never activated from one whose
activation compare-and-swap already committed, so a restart resumes the correct
side of that barrier instead of guessing from the current config.
-}
data OpenRevisionKind
    = NormalRevision
    | IncompleteMigration Text
    | CompletedMigration Text
    deriving (Eq, Show)

openRevisionKind :: OpenRevisionRecovery scope -> OpenRevisionKind
openRevisionKind (OpenRevisionRecovery _ _ _ kind) = kind

data ExistingBoundSnapshotObservation projectId
    = ExistingBoundSnapshotTerminal InvocationCloseKey
    | forall brokerGeneration specDigest planDigest.
        ExistingBoundSnapshotOpen
        (RootInvocationAuthority (Production projectId) brokerGeneration VerbUp)
        (ProjectModeLease projectId ProductionMode brokerGeneration)
        (BoundRunLease (Production projectId) specDigest planDigest brokerGeneration)
        (VerifiedPlanSnapshot (Production projectId) specDigest planDigest)
        CanonicalPlanSnapshot
        OpenRevisionKind

{- | Package-gated kernel for the sole public existing-Production snapshot
admission in "HostBootstrap.ProjectPlan.Snapshot".

The hidden admission witness is forced before store access.  One protected
entry then reads and cross-checks the existing Production mode, exact allocated
broker generation, authority binding, bound lease, canonical snapshot, and
invocation disposition.  It performs no protected mutation.  Both user
callbacks run only after that entry has closed; only Open reaches the hidden
rank-2 local-plan binder.
-}
withBoundPlanSnapshotKernel ::
    ExistingBoundSnapshotAdmission ->
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    (InvocationCloseKey -> IO result) ->
    ( forall
        (brokerGeneration :: Type)
        (specDigest :: Type)
        (planDigest :: Type)
        (planId :: Type).
      RootInvocationAuthority (Production projectId) brokerGeneration VerbUp ->
      ProjectModeLease projectId ProductionMode brokerGeneration ->
      BoundRunLease (Production projectId) specDigest planDigest brokerGeneration ->
      VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
      BoundPlanSnapshot (Production projectId) specDigest planDigest planId ->
      PlanDigestBinding (Production projectId) specDigest planDigest planId ->
      BoundInvocationRecovery
        (Production projectId)
        specDigest
        planDigest
        planId
        brokerGeneration ->
      IO result
    ) ->
    IO (Either ModeError result)
withBoundPlanSnapshotKernel admission store project terminal useOpen =
    case consumeExistingBoundSnapshotAdmissionKernel admission of
        () ->
            case makeLeaseLocation store project productionRunKey of
                Left failure -> pure (Left failure)
                Right location -> do
                    prepared <-
                        runProtected store $ \session -> do
                            clear <- refuseReverseRootIntent session project
                            case clear of
                                Left failure -> pure (Left failure)
                                Right () -> withRecordKey (reverseRootIntentKey project) $ \key -> do
                                    retained <- readProtectedRecord session key
                                    case retained of
                                        Left failure -> pure (Left (ModeStoreFailure failure))
                                        Right Nothing -> prepareExistingBoundSnapshotAt session location project
                                        Right (Just _) ->
                                            withModeResult (readRetiredProductionMigration session project location) $ \retired ->
                                                case retired of
                                                    Just _ -> pure (Left (ModeLeaseNotBindable "production" "unbound"))
                                                    Nothing -> do
                                                        mode <- currentMode session project
                                                        case mode of
                                                            Left failure -> pure (Left failure)
                                                            Right Nothing -> prepareExistingBoundSnapshotAt session location project
                                                            Right (Just _) -> pure (Left ModeReverseRootInProgress)
                    case prepared of
                        Left failure -> pure (Left failure)
                        Right (ExistingBoundSnapshotTerminal key) -> Right <$> terminal key
                        Right
                            ( ExistingBoundSnapshotOpen
                                    root
                                    modeLease
                                    boundLease
                                    verified
                                    canonical
                                    revisionKind
                                ) ->
                                Right
                                    <$> withPersistedBoundPlanSnapshotKernel
                                        canonical
                                        ( \boundSnapshot binding ->
                                            useOpen
                                                root
                                                modeLease
                                                boundLease
                                                verified
                                                boundSnapshot
                                                binding
                                                ( BoundInvocationRecovery
                                                    (ProductionRunIdentity productionRunKey)
                                                    (rootAuthorityProjectName root)
                                                    (rootAuthorityStoreIdentity root)
                                                    (planSnapshotSpecDigest verified)
                                                    (planSnapshotPlanDigest verified)
                                                    (rootAuthorityEpoch root)
                                                    revisionKind
                                                )
                                        )

prepareExistingBoundSnapshotAt ::
    ProtectedSession session ->
    LeaseLocation ->
    InstalledProjectIdentity projectId ->
    IO (Either ModeError (ExistingBoundSnapshotObservation projectId))
prepareExistingBoundSnapshotAt session location project = do
    observedMode <- readExistingProductionModeEpochAt session project
    case observedMode of
        Left failure -> pure (Left failure)
        Right recordedEpoch ->
            withRecordedEpoch session project recordedEpoch $ \epoch -> do
                operator <- verifyOsPrincipal session
                case operator of
                    Left failure -> pure (Left (ModeAuthorityFailure failure))
                    Right authorized ->
                        withExistingVerifiedRoot
                            ProductionRootScope
                            session
                            project
                            authorized
                            epoch
                            ProjectUp
                            $ \root -> do
                                let modeLease =
                                        ProjectModeLease
                                            WireProduction
                                            (installedProjectName project)
                                            (protectedStoreIdentityText (sessionStoreIdentity session))
                                            epoch
                                withExistingProductionBoundSnapshotAt
                                    session
                                    location
                                    epoch
                                    $ \boundLease verified canonical disposition ->
                                        case disposition of
                                            InvocationAcknowledged key ->
                                                pure
                                                    ( Right
                                                        (ExistingBoundSnapshotTerminal key)
                                                    )
                                            InvocationClosing closingEpoch ->
                                                pure
                                                    ( Left
                                                        ( ModeWrongRecoveryScope
                                                            "production"
                                                            ( "harness closing epoch "
                                                                <> showWord closingEpoch
                                                            )
                                                        )
                                                    )
                                            InvocationOpen -> do
                                                revision <-
                                                    readOpenRevisionKindForKey
                                                        session
                                                        project
                                                        productionRunKey
                                                pure
                                                    ( fmap
                                                        ( ExistingBoundSnapshotOpen
                                                            root
                                                            modeLease
                                                            boundLease
                                                            verified
                                                            canonical
                                                        )
                                                        revision
                                                    )

readExistingProductionModeEpochAt ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    IO (Either ModeError Word64)
readExistingProductionModeEpochAt session project =
    withRecordKey (modeKey project) $ \key -> do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right Nothing -> Left (ModeWrongMode "production" "absent")
            Right (Just record) -> case decodeMode (protectedRecordBytes record) of
                Nothing -> Left (ModeMalformedRecord (recordKeyText key))
                Just (WireProduction, epoch)
                    | epoch == 0 -> Left (ModeMalformedRecord (recordKeyText key))
                    | otherwise -> Right epoch
                Just (other, _) -> Left (ModeWrongMode "production" (modeWireName other))

withExistingProductionBoundSnapshotAt ::
    ProtectedSession session ->
    LeaseLocation ->
    BrokerEpoch brokerGeneration ->
    ( forall (specDigest :: Type) (planDigest :: Type).
      BoundRunLease (Production projectId) specDigest planDigest brokerGeneration ->
      VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
      CanonicalPlanSnapshot ->
      InvocationDisposition ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withExistingProductionBoundSnapshotAt session location epoch use = do
    let leaseKey = leaseLocationLeaseKey location
        run = ProductionRunIdentity productionRunKey
    observedLease <- readProtectedRecord session leaseKey
    case observedLease of
        Left failure -> pure (Left (ModeStoreFailure failure))
        Right Nothing -> pure (Left (ModeLeaseMissing (runIdentityText run)))
        Right (Just leaseRecord) -> case decodeLease (protectedRecordBytes leaseRecord) of
            Nothing -> pure (Left (ModeMalformedRecord (recordKeyText leaseKey)))
            Just (LeaseBound recordedEpoch recordedSpec recordedPlan)
                | recordedEpoch == 0 ->
                    pure (Left (ModeMalformedRecord (recordKeyText leaseKey)))
                | Text.null recordedSpec || Text.null recordedPlan ->
                    pure (Left (ModeMalformedRecord (recordKeyText leaseKey)))
                | recordedEpoch /= brokerEpochWord epoch ->
                    pure (Left (ModeEpochMismatch recordedEpoch (brokerEpochWord epoch)))
                | otherwise -> do
                    observedSnapshot <-
                        readVerifiedPlanSnapshotAt
                            session
                            (leaseLocationSnapshotKey location)
                            run
                            (leaseLocationProjectName location)
                            (leaseLocationStoreIdentity location)
                    case observedSnapshot of
                        Left failure -> pure (Left failure)
                        Right (SomeVerifiedPlanSnapshot verified)
                            | recordedSpec /= planSnapshotSpecDigest verified ->
                                pure
                                    ( Left
                                        ( ModeSnapshotMismatch
                                            recordedSpec
                                            (planSnapshotSpecDigest verified)
                                        )
                                    )
                            | recordedPlan /= planSnapshotPlanDigest verified ->
                                pure
                                    ( Left
                                        ( ModeSnapshotMismatch
                                            recordedPlan
                                            (planSnapshotPlanDigest verified)
                                        )
                                    )
                            | otherwise ->
                                case admitPersistedCanonicalPlanSnapshotKernel
                                    (planSnapshotSpecDigest verified)
                                    (planSnapshotPlanDigest verified)
                                    (planSnapshotConfigDigest verified)
                                    (planSnapshotCanonicalBytes verified) of
                                    Left reason ->
                                        pure
                                            ( Left
                                                ( ModeMalformedCanonicalSnapshot
                                                    ( recordKeyText
                                                        (leaseLocationSnapshotKey location)
                                                    )
                                                    reason
                                                )
                                            )
                                    Right canonical -> do
                                        disposition <-
                                            readInvocationDispositionAt
                                                session
                                                (leaseLocationInvocationKey location)
                                        case disposition of
                                            Left failure -> pure (Left failure)
                                            Right recorded ->
                                                use
                                                    ( BoundRunLease
                                                        run
                                                        location
                                                        (planSnapshotSpecDigest verified)
                                                        (planSnapshotPlanDigest verified)
                                                        epoch
                                                        (protectedRecordVersion leaseRecord)
                                                        ExistingBinding
                                                    )
                                                    verified
                                                    canonical
                                                    recorded
            Just other ->
                pure
                    ( Left
                        ( ModeLeaseNotBindable
                            (runIdentityText run)
                            (leaseStateName other)
                        )
                    )

-- Reverse-root transition kernels ----------------------------------------------

{- | Publish the sole fresh Pending intent from an exact existing-bound source,
then enter the same resume/redo engine used after a crash.
-}
withFreshExistingBoundReverseRootKernel ::
    forall
        projectId
        sourceBrokerGeneration
        sourceSpecDigest
        sourcePlanDigest
        sourcePlanId
        configId
        cfg
        frame
        verb
        result.
    ExistingBoundSnapshotAdmission ->
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    ProjectVerb verb ->
    RootInvocationAuthority (Production projectId) sourceBrokerGeneration VerbUp ->
    ProjectModeLease projectId ProductionMode sourceBrokerGeneration ->
    BoundRunLease
        (Production projectId)
        sourceSpecDigest
        sourcePlanDigest
        sourceBrokerGeneration ->
    VerifiedPlanSnapshot (Production projectId) sourceSpecDigest sourcePlanDigest ->
    BoundPlanSnapshot
        (Production projectId)
        sourceSpecDigest
        sourcePlanDigest
        sourcePlanId ->
    PlanDigestBinding
        (Production projectId)
        sourceSpecDigest
        sourcePlanDigest
        sourcePlanId ->
    BoundInvocationRecovery
        (Production projectId)
        sourceSpecDigest
        sourcePlanDigest
        sourcePlanId
        sourceBrokerGeneration ->
    ProjectPlan
        (Production projectId)
        sourceSpecDigest
        sourcePlanId
        configId
        cfg ->
    ValidatedLifecycleContext
        (Production projectId)
        sourceSpecDigest
        sourcePlanId
        configId
        frame ->
    AcquisitionJournal (Production projectId) sourcePlanId sourceBrokerGeneration ->
    LifecycleCursor
        (Production projectId)
        sourcePlanId
        frame
        sourceBrokerGeneration
        VerbUp
        TeardownPhase ->
    ( forall targetBrokerGeneration targetSpecDigest targetPlanDigest targetPlanId.
      ProjectVerb verb ->
      RootInvocationAuthority (Production projectId) targetBrokerGeneration verb ->
      ProjectModeLease projectId ProductionMode targetBrokerGeneration ->
      BoundRunLease
        (Production projectId)
        targetSpecDigest
        targetPlanDigest
        targetBrokerGeneration ->
      VerifiedPlanSnapshot (Production projectId) targetSpecDigest targetPlanDigest ->
      BoundPlanSnapshot
        (Production projectId)
        targetSpecDigest
        targetPlanDigest
        targetPlanId ->
      PlanDigestBinding
        (Production projectId)
        targetSpecDigest
        targetPlanDigest
        targetPlanId ->
      RecoveredProductionLifecycleProfile
        projectId
        targetSpecDigest
        targetPlanDigest
        targetPlanId
        targetBrokerGeneration ->
      IO result
    ) ->
    IO (Either ModeError result)
{-# OPAQUE withFreshExistingBoundReverseRootKernel #-}
withFreshExistingBoundReverseRootKernel admission =
    case consumeExistingBoundSnapshotAdmissionKernel admission of
        () ->
            \store
             project
             verb
             sourceRoot
             sourceMode
             sourceBound
             sourceVerified
             sourceBoundSnapshot
             sourceBinding
             sourceRecovery
             sourcePlan
             lifecycleContext
             sourceJournal
             sourceCursor
             use ->
                    let start encodePending =
                            withExistingBoundReverseRootTransition
                                store
                                project
                                verb
                                ( \session location intentKey ->
                                    admitFresh session location intentKey encodePending
                                )
                                use

                        admitFresh ::
                            forall session.
                            ProtectedSession session ->
                            LeaseLocation ->
                            RecordKey ->
                            ( ( Text
                              , Text
                              , Text
                              , Word64
                              , Text
                              , Text
                              , Text
                              , ByteString
                              , Word64
                              , RecordKey
                              , Word64
                              , ByteString
                              , RecordKey
                              , Word64
                              , ByteString
                              , Text
                              , Word64
                              , Word64
                              , ByteString
                              , Word64
                              , ByteString
                              ) ->
                              ByteString
                            ) ->
                            IO (Either ModeError ProtectedRecord)
                        admitFresh session location intentKey encodePending =
                            case validateRecoveredProductionLifecycleProfile
                                sourceRoot
                                sourceMode
                                sourceBound
                                sourceVerified
                                sourceBoundSnapshot
                                sourceBinding
                                sourceRecovery of
                                Left failure -> pure (Left failure)
                                Right profile ->
                                    case recoveredProductionProfileRevisionKind profile of
                                        NormalRevision ->
                                            admitRootContext profile
                                        other ->
                                            mismatchIO
                                                "source revision"
                                                "normal revision"
                                                (revisionName other)
                          where
                            admitRootContext profile =
                                case withValidatedRootLifecycleContext lifecycleContext $
                                    \root
                                     contextStore
                                     _current
                                     rootFrame
                                     _validated ->
                                            ( Text.pack (canonicalProjectRootPath root)
                                            , protectedStoreIdentityText (protectedStoreIdentity contextStore)
                                            , projectFrameId rootFrame
                                            ) of
                                    Left failure ->
                                        mismatchIO
                                            "root lifecycle context"
                                            "valid root"
                                            (Text.pack (lifecycleContextErrorMessage failure))
                                    Right (contextRoot, contextStoreIdentity, rootFrameName) ->
                                        case validateRetained
                                            profile
                                            contextRoot
                                            contextStoreIdentity
                                            rootFrameName of
                                            Left failure -> pure (Left failure)
                                            Right () ->
                                                case validateBoundRunLeaseAcquisitionJournal (rootAuthorityVerb sourceRoot) sourceBound sourceJournal of
                                                    Left failure -> pure (Left (ModeSessionFailure failure))
                                                    Right () ->
                                                        case withReverseRootSourceRecordsKernel
                                                            acquisitionJournalAdmissionKernel
                                                            sourceJournal
                                                            sourceCursor
                                                            (,,,,,) of
                                                            Left failure -> pure (Left (ModeSessionFailure failure))
                                                            Right sourceRecords ->
                                                                validateLiveSource profile rootFrameName sourceRecords

                            validateRetained profile contextRoot contextStoreIdentity rootFrameName = do
                                let RecoveredProductionLifecycleProfile
                                        _
                                        projectName
                                        storeIdentity
                                        _
                                        specDigest
                                        planDigest
                                        configDigest
                                        canonicalBytes
                                        sourceEpoch
                                        _ = profile
                                    planCanonical = projectPlanCanonicalSnapshotKernel sourcePlan
                                requireText "installed project" (installedProjectName project) projectName
                                requireText
                                    "input store"
                                    (protectedStoreIdentityText (protectedStoreIdentity store))
                                    storeIdentity
                                requireText "context store" storeIdentity contextStoreIdentity
                                requireText
                                    "context root"
                                    (Text.pack (stablePlanSnapshotRoot (renderSnapshot sourcePlan)))
                                    contextRoot
                                requireText "context frame" rootFrameName (lifecycleCursorFrame sourceCursor)
                                requireText
                                    "plan profile"
                                    "production"
                                    (projectPlanProfileNameKernel sourcePlan)
                                requireText
                                    "plan project"
                                    projectName
                                    (projectPlanProfileProjectNameKernel sourcePlan)
                                requireText
                                    "plan store"
                                    storeIdentity
                                    (projectPlanProfileStoreIdentityKernel sourcePlan)
                                requireWord
                                    "plan broker generation"
                                    (brokerEpochWord sourceEpoch)
                                    (projectPlanProfileEpochKernel sourcePlan)
                                requireText
                                    "plan specification"
                                    specDigest
                                    (canonicalPlanSnapshotSpecDigest planCanonical)
                                requireText
                                    "plan configuration"
                                    configDigest
                                    (canonicalPlanSnapshotConfigDigest planCanonical)
                                requireText
                                    "plan digest"
                                    planDigest
                                    (canonicalPlanSnapshotDigest planCanonical)
                                requireBytes
                                    "plan canonical bytes"
                                    canonicalBytes
                                    (canonicalPlanSnapshotBytes planCanonical)

                            validateLiveSource profile rootFrameName sourceRecords = do
                                let projectName = recoveredProductionProfileProjectName profile
                                    storeIdentity = recoveredProductionProfileStoreIdentity profile
                                    ( acquisitionKey
                                        , acquisitionVersion
                                        , acquisitionBytes
                                        , cursorKey
                                        , cursorVersion
                                        , cursorBytes
                                        ) = sourceRecords
                                cursorCurrent <- validateCurrentLifecycleCursor session sourceCursor
                                case cursorCurrent of
                                    Left failure -> pure (Left (ModeSessionFailure failure))
                                    Right () -> do
                                        acquisitionCurrent <-
                                            exactSourceRecord
                                                acquisitionKey
                                                acquisitionVersion
                                                acquisitionBytes
                                        cursorCurrentRecord <-
                                            exactSourceRecord
                                                cursorKey
                                                cursorVersion
                                                cursorBytes
                                        modeCurrent <- requiredRecord (modeKey project)
                                        leaseCurrent <-
                                            requiredRecord
                                                (Right (leaseLocationLeaseKey location))
                                        snapshotCurrent <-
                                            readVerifiedPlanSnapshotAt
                                                session
                                                (leaseLocationSnapshotKey location)
                                                (ProductionRunIdentity productionRunKey)
                                                projectName
                                                storeIdentity
                                        dispositionCurrent <-
                                            readInvocationDispositionAt
                                                session
                                                (leaseLocationInvocationKey location)
                                        revisionCurrent <-
                                            readOpenRevisionKindForKey
                                                session
                                                project
                                                productionRunKey
                                        case validateLiveRows
                                            acquisitionCurrent
                                            cursorCurrentRecord
                                            modeCurrent
                                            leaseCurrent
                                            snapshotCurrent
                                            dispositionCurrent
                                            revisionCurrent
                                            profile of
                                            Left failure -> pure (Left failure)
                                            Right (modeRecord, leaseRecord) -> do
                                                operator <- verifyOsPrincipal session
                                                case operator of
                                                    Left failure -> pure (Left (ModeAuthorityFailure failure))
                                                    Right authorized ->
                                                        withExistingVerifiedRoot
                                                            ProductionRootScope
                                                            session
                                                            project
                                                            authorized
                                                            (projectModeLeaseEpoch sourceMode)
                                                            ProjectUp
                                                            $ \_verifiedRoot -> do
                                                                sourceGenerations <-
                                                                    verifySourceSessionGenerations
                                                                        session
                                                                        (recoveredProductionProfilePlanDigest profile)
                                                                        (brokerEpochWord (projectModeLeaseEpoch sourceMode))
                                                                recovered <- case sourceGenerations of
                                                                    Left failure -> pure (Left (ModeSessionFailure failure))
                                                                    Right () ->
                                                                        settleAndAdmit
                                                                            session
                                                                            (projectModeLeaseEpoch sourceMode)
                                                                            (recoveredProductionProfilePlanDigest profile)
                                                                closed <- case recovered of
                                                                    Left failure -> pure (Left failure)
                                                                    Right _ ->
                                                                        fmap (either (Left . ModeSessionFailure) Right) $
                                                                            verifyAllSessionsClosed
                                                                                session
                                                                                (recoveredProductionProfilePlanDigest profile)
                                                                case closed of
                                                                    Left failure ->
                                                                        pure (Left failure)
                                                                    Right proof
                                                                        | allSessionsClosedPlanDigest proof
                                                                            /= recoveredProductionProfilePlanDigest profile ->
                                                                            mismatchIO
                                                                                "closed-session plan"
                                                                                (recoveredProductionProfilePlanDigest profile)
                                                                                (allSessionsClosedPlanDigest proof)
                                                                        | otherwise ->
                                                                            publishPending
                                                                                profile
                                                                                rootFrameName
                                                                                sourceRecords
                                                                                proof
                                                                                modeRecord
                                                                                leaseRecord

                            validateLiveRows
                                acquisitionCurrent
                                cursorCurrent
                                modeCurrent
                                leaseCurrent
                                snapshotCurrent
                                dispositionCurrent
                                revisionCurrent
                                profile = do
                                    let RecoveredProductionLifecycleProfile
                                            _
                                            _
                                            _
                                            revision
                                            specDigest
                                            planDigest
                                            configDigest
                                            canonicalBytes
                                            sourceEpoch
                                            _ = profile
                                        sourceEpochWord = brokerEpochWord sourceEpoch
                                    _ <- acquisitionCurrent
                                    _ <- cursorCurrent
                                    modeRecord <- modeCurrent
                                    leaseRecord <- leaseCurrent
                                    requireWord "mode broker generation" sourceEpochWord
                                        =<< modeEpoch modeRecord
                                    requireBytes
                                        "mode bytes"
                                        (encodeMode WireProduction sourceEpochWord)
                                        (protectedRecordBytes modeRecord)
                                    requireBelowMax
                                        "mode record version"
                                        (recordVersionWord (protectedRecordVersion modeRecord))
                                    requireWord
                                        "lease record version"
                                        (recordVersionWord (boundRunLeaseRecordVersion sourceBound))
                                        (recordVersionWord (protectedRecordVersion leaseRecord))
                                    requireBytes
                                        "lease bytes"
                                        (encodeLease (LeaseBound sourceEpochWord specDigest planDigest))
                                        (protectedRecordBytes leaseRecord)
                                    requireBelowMax
                                        "lease record version"
                                        (recordVersionWord (protectedRecordVersion leaseRecord))
                                    case snapshotCurrent of
                                        Left failure -> Left failure
                                        Right (SomeVerifiedPlanSnapshot observed) -> do
                                            requireWord
                                                "snapshot revision"
                                                revision
                                                (planSnapshotRevision observed)
                                            requireText
                                                "snapshot specification"
                                                specDigest
                                                (planSnapshotSpecDigest observed)
                                            requireText
                                                "snapshot plan"
                                                planDigest
                                                (planSnapshotPlanDigest observed)
                                            requireText
                                                "snapshot configuration"
                                                configDigest
                                                (maybe "absent" id (planSnapshotConfigDigest observed))
                                            requireBytes
                                                "snapshot canonical bytes"
                                                canonicalBytes
                                                (maybe ByteString.empty id (planSnapshotCanonicalBytes observed))
                                    case dispositionCurrent of
                                        Left failure -> Left failure
                                        Right InvocationOpen -> Right ()
                                        Right other -> mismatch "source invocation" "open" (dispositionName other)
                                    case revisionCurrent of
                                        Left failure -> Left failure
                                        Right NormalRevision -> Right ()
                                        Right other -> mismatch "source revision" "normal revision" (revisionName other)
                                    Right (modeRecord, leaseRecord)
                                  where
                                    modeEpoch record = case decodeMode (protectedRecordBytes record) of
                                        Just (WireProduction, epoch) -> Right epoch
                                        Just (other, _) ->
                                            Left (ModeWrongMode "production" (modeWireName other))
                                        Nothing -> Left (ModeMalformedRecord "reverse-root source mode")

                            publishPending profile rootFrameName sourceRecords proof modeRecord leaseRecord = do
                                let RecoveredProductionLifecycleProfile
                                        _
                                        projectName
                                        storeIdentity
                                        revision
                                        specDigest
                                        planDigest
                                        configDigest
                                        canonicalBytes
                                        sourceEpoch
                                        _ = profile
                                    ( acquisitionKey
                                        , acquisitionVersion
                                        , acquisitionBytes
                                        , cursorKey
                                        , cursorVersion
                                        , cursorBytes
                                        ) = sourceRecords
                                    common =
                                        ( projectName
                                        , storeIdentity
                                        , runKeyText productionRunKey
                                        , revision
                                        , specDigest
                                        , configDigest
                                        , planDigest
                                        , canonicalBytes
                                        , brokerEpochWord sourceEpoch
                                        , acquisitionKey
                                        , recordVersionWord acquisitionVersion
                                        , acquisitionBytes
                                        , cursorKey
                                        , recordVersionWord cursorVersion
                                        , cursorBytes
                                        , rootFrameName
                                        , fromIntegral (allSessionsClosedCount proof)
                                        , recordVersionWord (protectedRecordVersion modeRecord)
                                        , protectedRecordBytes modeRecord
                                        , recordVersionWord (protectedRecordVersion leaseRecord)
                                        , protectedRecordBytes leaseRecord
                                        )
                                    pendingBytes = encodePending common
                                committedSource <-
                                    recordRootSourceCommitment
                                        session
                                        projectName
                                        storeIdentity
                                        planDigest
                                        (brokerEpochWord sourceEpoch)
                                        (fromIntegral (allSessionsClosedCount proof))
                                case committedSource of
                                    Left failure -> pure (Left failure)
                                    Right () -> publishAbsent pendingBytes

                            publishAbsent pendingBytes = do
                                written <- compareAndSwapProtectedRecord session intentKey ExpectAbsent pendingBytes
                                case written of
                                    Left failure -> pure (Left (ModeStoreFailure failure))
                                    Right version
                                        | recordVersionWord version /= 1 ->
                                            mismatchIO
                                                "pending intent version"
                                                "1"
                                                (showWord (recordVersionWord version))
                                        | otherwise -> do
                                            observed <- readProtectedRecord session intentKey
                                            pure $ case observed of
                                                Left failure -> Left (ModeStoreFailure failure)
                                                Right (Just record)
                                                    | recordVersionWord (protectedRecordVersion record) == 1
                                                    , protectedRecordBytes record == pendingBytes ->
                                                        Right record
                                                Right _ ->
                                                    mismatch
                                                        "pending intent readback"
                                                        "exact version/bytes"
                                                        "different"

                            exactSourceRecord key version bytes = do
                                observed <- readProtectedRecord session key
                                pure $ case observed of
                                    Left failure -> Left (ModeStoreFailure failure)
                                    Right (Just record)
                                        | protectedRecordVersion record == version
                                        , protectedRecordBytes record == bytes ->
                                            Right ()
                                    Right _ ->
                                        mismatch "source record" "exact version/bytes" "different"

                            requiredRecord keyResult = withRecordKey keyResult $ \key -> do
                                observed <- readProtectedRecord session key
                                pure $ case observed of
                                    Left failure -> Left (ModeStoreFailure failure)
                                    Right Nothing -> mismatch "source record" "present" "absent"
                                    Right (Just record) -> Right record

                            requireText subject expected observed
                                | expected == observed = Right ()
                                | otherwise = mismatch subject expected observed
                            requireWord subject expected observed =
                                requireText subject (showWord expected) (showWord observed)
                            requireBytes subject expected observed
                                | expected == observed = Right ()
                                | otherwise = mismatch subject "exact bytes" "different bytes"
                            requireBelowMax subject observed
                                | observed < maxBound = Right ()
                                | otherwise = mismatch subject "below maxBound" "maxBound"
                            mismatch subject expected observed =
                                Left (ModeEvidenceMismatch subject expected observed)
                            mismatchIO subject expected observed =
                                pure (mismatch subject expected observed)
                            dispositionName InvocationOpen = "open"
                            dispositionName (InvocationAcknowledged _) = "acknowledged"
                            dispositionName (InvocationClosing _) = "closing"
                            revisionName NormalRevision = "normal revision"
                            revisionName (IncompleteMigration _) = "incomplete migration"
                            revisionName (CompletedMigration _) = "completed migration"
                     in case verb of
                            ProjectUp -> pure (Left (ModeWrongRecoveryScope "reverse root" "up"))
                            ProjectDown ->
                                start (encodeReverseRootIntent . ReverseRootDownPending)
                            ProjectDestroy ->
                                start (encodeReverseRootIntent . ReverseRootDestroyPending)

{- | Terminalize one exact committed reverse root after the complete subtree and
all frame sessions have independently settled. Down retains a version-three
terminal row and accepts only its exact retry. Destroy passes its closure to
'releaseProductionMode', which finalizes its terminal row at version three or six.
-}
terminalizeExistingBoundReverseRootKernel ::
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    ProjectVerb verb ->
    BoundRunLease (Production projectId) specDigest planDigest brokerGeneration ->
    VerifiedAllSessionsClosed (Production projectId) planId ->
    SubtreeSettled (Production projectId) planId frame verb ->
    Maybe (ProductionClosureAuthorization projectId brokerGeneration) ->
    IO (Either ModeError ())
terminalizeExistingBoundReverseRootKernel store project verb bound sessions settled closure =
    case validateEvidence of
        Left failure -> pure (Left failure)
        Right () | Just authorization <- closure -> runProtected store $ \session -> releaseProductionMode session project authorization
        Right () -> case reverseRootIntentKey project of
            Left failure -> pure (Left failure)
            Right intentKey -> runProtected store $ \session -> do
                observed <- readProtectedRecord session intentKey
                case observed of
                    Left failure -> pure (Left (ModeStoreFailure failure))
                    Right Nothing -> mismatchIO "reverse-root intent" "committed or terminal" "absent"
                    Right (Just record) -> case decodeReverseRootIntent verb (protectedRecordBytes record) of
                        Just (ReverseRootDownCommitted common target modeVersion modeBytes leaseVersion leaseBytes) ->
                            finish
                                session
                                intentKey
                                record
                                common
                                target
                                modeVersion
                                modeBytes
                                leaseVersion
                                leaseBytes
                                (encodeReverseRootIntent (ReverseRootDownTerminal common target modeVersion modeBytes leaseVersion leaseBytes))
                        Just (ReverseRootDownTerminal common target modeVersion modeBytes leaseVersion leaseBytes) ->
                            retry session intentKey record common target modeVersion modeBytes leaseVersion leaseBytes
                        Just ReverseRootDownPending{} -> mismatchIO "reverse-root intent state" "committed" "pending"
                        Just _ -> mismatchIO "reverse-root intent state" "committed Down or terminal Down" "different"
                        Nothing -> pure (Left (ModeMalformedRecord (recordKeyText intentKey)))
  where
    validateEvidence = do
        requireText "settled verb" (projectVerbName verb) (subtreeSettledVerbName settled)
        requireText "settled plan" (boundRunLeasePlanDigest bound) (subtreeSettledPlanDigest settled)
        requireText "closed-session plan" (boundRunLeasePlanDigest bound) (allSessionsClosedPlanDigest sessions)
        case (verb, closure) of
            (ProjectDown, Nothing) -> Right ()
            (ProjectDown, Just _) -> mismatch "down destroy closure" "absent" "present"
            (ProjectDestroy, Just (SettledProductionClosure root exact closed proof)) -> do
                _ <- authorizeProductionDestroy root exact closed proof
                requireText "destroy closure plan" (boundRunLeasePlanDigest bound) (boundRunLeasePlanDigest exact)
                requireWord "destroy closure epoch" (brokerEpochWord (boundRunLeaseEpoch bound)) (brokerEpochWord (boundRunLeaseEpoch exact))
                requireWord "destroy closure lease version" (recordVersionWord (boundRunLeaseRecordVersion bound)) (recordVersionWord (boundRunLeaseRecordVersion exact))
            (ProjectDestroy, Just PreEffectProductionClosure{}) -> mismatch "destroy closure" "settled" "pre-effect"
            (ProjectDestroy, Nothing) -> mismatch "destroy-settled closure" "present" "absent"
            (ProjectUp, _) -> Left (ModeWrongRecoveryScope "reverse terminal" "up")

    finish ::
        forall session.
        ProtectedSession session ->
        RecordKey ->
        ProtectedRecord ->
        ( Text
        , Text
        , Text
        , Word64
        , Text
        , Text
        , Text
        , ByteString
        , Word64
        , RecordKey
        , Word64
        , ByteString
        , RecordKey
        , Word64
        , ByteString
        , Text
        , Word64
        , Word64
        , ByteString
        , Word64
        , ByteString
        ) ->
        Word64 ->
        Word64 ->
        ByteString ->
        Word64 ->
        ByteString ->
        ByteString ->
        IO (Either ModeError ())
    finish session intentKey record common target modeVersion modeBytes leaseVersion leaseBytes bytes
        | recordVersionWord (protectedRecordVersion record) /= 2 =
            mismatchIO "committed intent version" "2" (showWord (recordVersionWord (protectedRecordVersion record)))
        | otherwise = do
            live <- validateLive session common target modeVersion modeBytes leaseVersion leaseBytes
            case live of
                Left failure -> pure (Left failure)
                Right () -> do
                    written <-
                        compareAndSwapProtectedRecord
                            session
                            intentKey
                            (ExpectVersion (protectedRecordVersion record))
                            bytes
                    case written of
                        Left failure -> pure (Left (ModeStoreFailure failure))
                        Right version
                            | recordVersionWord version == 3 -> do
                                exactTerminal session intentKey bytes
                            | otherwise -> mismatchIO "terminal intent version" "3" (showWord (recordVersionWord version))

    retry ::
        forall session.
        ProtectedSession session ->
        RecordKey ->
        ProtectedRecord ->
        ( Text
        , Text
        , Text
        , Word64
        , Text
        , Text
        , Text
        , ByteString
        , Word64
        , RecordKey
        , Word64
        , ByteString
        , RecordKey
        , Word64
        , ByteString
        , Text
        , Word64
        , Word64
        , ByteString
        , Word64
        , ByteString
        ) ->
        Word64 ->
        Word64 ->
        ByteString ->
        Word64 ->
        ByteString ->
        IO (Either ModeError ())
    retry session intentKey record common target modeVersion modeBytes leaseVersion leaseBytes = do
        live <- validateLive session common target modeVersion modeBytes leaseVersion leaseBytes
        case live of
            Left failure -> pure (Left failure)
            Right ()
                | recordVersionWord (protectedRecordVersion record) == 3 ->
                    exactTerminal session intentKey (protectedRecordBytes record)
                | otherwise -> mismatchIO "terminal intent version" "3" (showWord (recordVersionWord (protectedRecordVersion record)))

    validateLive ::
        forall session.
        ProtectedSession session ->
        ( Text
        , Text
        , Text
        , Word64
        , Text
        , Text
        , Text
        , ByteString
        , Word64
        , RecordKey
        , Word64
        , ByteString
        , RecordKey
        , Word64
        , ByteString
        , Text
        , Word64
        , Word64
        , ByteString
        , Word64
        , ByteString
        ) ->
        Word64 ->
        Word64 ->
        ByteString ->
        Word64 ->
        ByteString ->
        IO (Either ModeError ())
    validateLive session common target modeVersion modeBytes leaseVersion leaseBytes = do
        modeRead <- withRecordKey (modeKey project) $ \key -> readExact session key modeVersion modeBytes
        leaseRead <-
            readExact
                session
                (leaseLocationLeaseKey (boundRunLeaseLocation bound))
                leaseVersion
                leaseBytes
        pure $ do
            _ <- modeRead
            _ <- leaseRead
            let (intentProject, intentStore, _, _, _, _, intentPlan, _, _, _, _, _, _, _, _, rootFrame, _, _, _, _, _) = common
            requireText "intent project" (installedProjectName project) intentProject
            requireText "intent store" (protectedStoreIdentityText (protectedStoreIdentity store)) intentStore
            requireText "intent plan" (boundRunLeasePlanDigest bound) intentPlan
            requireText "settled frame" rootFrame (subtreeSettledOpeningFrame settled)
            requireWord "intent broker generation" (brokerEpochWord (boundRunLeaseEpoch bound)) target
            requireWord "lease record version" (recordVersionWord (boundRunLeaseRecordVersion bound)) leaseVersion

    exactTerminal :: forall session. ProtectedSession session -> RecordKey -> ByteString -> IO (Either ModeError ())
    exactTerminal session intentKey bytes = do
        observed <- readExact session intentKey 3 bytes
        pure (() <$ observed)
    readExact :: forall session. ProtectedSession session -> RecordKey -> Word64 -> ByteString -> IO (Either ModeError ProtectedRecord)
    readExact session key version bytes = do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right (Just record)
                | recordVersionWord (protectedRecordVersion record) == version
                , protectedRecordBytes record == bytes ->
                    Right record
            Right _ -> mismatch (recordKeyText key) "exact version/bytes" "different"
    requireText subject expected observed
        | expected == observed = Right ()
        | otherwise = mismatch subject expected observed
    requireWord subject expected observed = requireText subject (showWord expected) (showWord observed)
    mismatch subject expected observed = Left (ModeEvidenceMismatch subject expected observed)
    mismatchIO subject expected observed = pure (mismatch subject expected observed)

{- | Resume only the exact same-verb Pending or Committed intent.  There is no
absent branch: selection belongs to the later Snapshot facade.
-}
withResumedExistingBoundReverseRootKernel ::
    ExistingBoundSnapshotAdmission ->
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    ProjectVerb verb ->
    ( forall targetBrokerGeneration targetSpecDigest targetPlanDigest targetPlanId.
      ProjectVerb verb ->
      RootInvocationAuthority (Production projectId) targetBrokerGeneration verb ->
      ProjectModeLease projectId ProductionMode targetBrokerGeneration ->
      BoundRunLease
        (Production projectId)
        targetSpecDigest
        targetPlanDigest
        targetBrokerGeneration ->
      VerifiedPlanSnapshot (Production projectId) targetSpecDigest targetPlanDigest ->
      BoundPlanSnapshot
        (Production projectId)
        targetSpecDigest
        targetPlanDigest
        targetPlanId ->
      PlanDigestBinding
        (Production projectId)
        targetSpecDigest
        targetPlanDigest
        targetPlanId ->
      RecoveredProductionLifecycleProfile
        projectId
        targetSpecDigest
        targetPlanDigest
        targetPlanId
        targetBrokerGeneration ->
      IO result
    ) ->
    IO (Either ModeError result)
{-# OPAQUE withResumedExistingBoundReverseRootKernel #-}
withResumedExistingBoundReverseRootKernel admission =
    case consumeExistingBoundSnapshotAdmissionKernel admission of
        () -> \store project verb use ->
            withExistingBoundReverseRootTransition
                store
                project
                verb
                (\_ _ _ -> pure (Left ModeReverseRootInProgress))
                use

withExistingBoundReverseRootTransition ::
    forall projectId verb result.
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    ProjectVerb verb ->
    (forall session. ProtectedSession session -> LeaseLocation -> RecordKey -> IO (Either ModeError ProtectedRecord)) ->
    ( forall targetBrokerGeneration targetSpecDigest targetPlanDigest targetPlanId.
      ProjectVerb verb ->
      RootInvocationAuthority (Production projectId) targetBrokerGeneration verb ->
      ProjectModeLease projectId ProductionMode targetBrokerGeneration ->
      BoundRunLease
        (Production projectId)
        targetSpecDigest
        targetPlanDigest
        targetBrokerGeneration ->
      VerifiedPlanSnapshot (Production projectId) targetSpecDigest targetPlanDigest ->
      BoundPlanSnapshot
        (Production projectId)
        targetSpecDigest
        targetPlanDigest
        targetPlanId ->
      PlanDigestBinding
        (Production projectId)
        targetSpecDigest
        targetPlanDigest
        targetPlanId ->
      RecoveredProductionLifecycleProfile
        projectId
        targetSpecDigest
        targetPlanDigest
        targetPlanId
        targetBrokerGeneration ->
      IO result
    ) ->
    IO (Either ModeError result)
withExistingBoundReverseRootTransition store project verb admit use = case verb of
    ProjectUp -> pure (Left (ModeWrongRecoveryScope "reverse root" "up"))
    ProjectDown -> transition
    ProjectDestroy -> transition
  where
    transition = case (makeLeaseLocation store project productionRunKey, reverseRootIntentKey project) of
        (Left failure, _) -> pure (Left failure)
        (_, Left failure) -> pure (Left failure)
        (Right location, Right intentKey) -> do
            prepared <- runProtected store $ \session -> do
                observed <- readProtectedRecord session intentKey
                case observed of
                    Left failure -> pure (Left (ModeStoreFailure failure))
                    Right current -> do
                        record <- maybe (admit session location intentKey) (pure . Right) current
                        case record of
                            Left failure -> pure (Left failure)
                            Right retained -> case decodeReverseRootIntent verb (protectedRecordBytes retained) of
                                Just intent -> drive session location intentKey retained intent
                                Nothing -> case (verb, decodeDown (protectedRecordBytes retained)) of
                                    (ProjectDestroy, Just down@ReverseRootDownTerminal{}) ->
                                        promoteDown session location intentKey retained down
                                    _ -> case oppositeIntent (protectedRecordBytes retained) of
                                        Just True -> pure (Left ModeReverseRootTerminal)
                                        Just False -> pure (Left ModeReverseRootInProgress)
                                        Nothing -> pure (Left (ModeMalformedRecord (recordKeyText intentKey)))
            case prepared of
                Left failure -> pure (Left failure)
                Right deliver -> Right <$> deliver

    -- A settled Destroy is a terminal outcome for a following Down; every
    -- other decodable opposite row is still in flight.
    oppositeIntent bytes = case verb of
        ProjectDown -> case decodeReverseRootIntent ProjectDestroy bytes of
            Just ReverseRootDestroyTerminal{} -> Just True
            Just _ -> Just False
            Nothing -> Nothing
        ProjectDestroy -> False <$ decodeReverseRootIntent ProjectDown bytes
        ProjectUp -> Nothing

    decodeDown :: forall sourceBrokerGeneration. ByteString -> Maybe (ReverseRootIntent projectId sourceBrokerGeneration VerbDown)
    decodeDown = decodeReverseRootIntent ProjectDown

    -- A terminal Down is the durable authority for one following Destroy.
    -- Keep its original acquisition/cursor evidence and compare-and-swap the
    -- same row, so interruption cannot lose the predecessor receipt.
    promoteDown ::
        forall session sourceBrokerGeneration.
        ProtectedSession session ->
        LeaseLocation ->
        RecordKey ->
        ProtectedRecord ->
        ReverseRootIntent projectId sourceBrokerGeneration VerbDown ->
        IO (Either ModeError (IO result))
    promoteDown session location intentKey retained down = case down of
        ReverseRootDownTerminal common target modeVersion modeBytes leaseVersion leaseBytes
            | recordVersionWord (protectedRecordVersion retained) == 3 -> do
                let ( projectName
                        , storeIdentity
                        , run
                        , revision
                        , spec
                        , config
                        , plan
                        , canonical
                        , source
                        , acquisitionKey
                        , acquisitionVersion
                        , acquisitionBytes
                        , cursorKey
                        , cursorVersion
                        , cursorBytes
                        , rootFrame
                        , sourceSessions
                        , _
                        , _
                        , _
                        , _
                        ) = common
                closed <- verifyAllSessionsClosed session plan
                case closed of
                    Left failure -> pure (Left (ModeSessionFailure failure))
                    Right _proof -> do
                        let nextCommon =
                                ( projectName
                                , storeIdentity
                                , run
                                , revision
                                , spec
                                , config
                                , plan
                                , canonical
                                , source
                                , acquisitionKey
                                , acquisitionVersion
                                , acquisitionBytes
                                , cursorKey
                                , cursorVersion
                                , cursorBytes
                                , rootFrame
                                , sourceSessions
                                , modeVersion
                                , modeBytes
                                , leaseVersion
                                , leaseBytes
                                )
                        validateCommon session location nextCommon [(target, "down")] Nothing $ \_ _ _ -> do
                            modeRead <- withRecordKey (modeKey project) $ \key ->
                                exactWordRecord session key modeVersion modeBytes
                            leaseRead <- exactWordRecord session (leaseLocationLeaseKey location) leaseVersion leaseBytes
                            case do
                                _ <- modeRead
                                _ <- leaseRead
                                requireBytes "terminal Down mode" (encodeMode WireProduction target) modeBytes
                                requireBytes "terminal Down lease" (encodeLease (LeaseBound target spec plan)) leaseBytes
                                if target > source then Right () else mismatch "terminal Down epoch" "greater than source" (showWord target) of
                                Left failure -> pure (Left failure)
                                Right () | ProjectDown <- verb -> pure (Left ModeReverseRootTerminal)
                                Right () | ProjectDestroy <- verb -> do
                                    let pending = ReverseRootDestroyPending nextCommon
                                        bytes = encodeReverseRootIntent pending
                                    written <-
                                        compareAndSwapProtectedRecord
                                            session
                                            intentKey
                                            (ExpectVersion (protectedRecordVersion retained))
                                            bytes
                                    case written of
                                        Left failure -> pure (Left (ModeStoreFailure failure))
                                        Right version
                                            | recordVersionWord version == 4 -> do
                                                readback <- exactWordRecord session intentKey 4 bytes
                                                either (pure . Left) (\record -> drive session location intentKey record pending) readback
                                            | otherwise -> mismatchIO "following Destroy Pending version" "4" (showWord (recordVersionWord version))
                                Right () -> pure (Left (ModeWrongRecoveryScope "reverse root" "up"))
        _ -> pure (Left ModeReverseRootInProgress)

    drive ::
        forall session sourceBrokerGeneration.
        ProtectedSession session ->
        LeaseLocation ->
        RecordKey ->
        ProtectedRecord ->
        ReverseRootIntent projectId sourceBrokerGeneration verb ->
        IO (Either ModeError (IO result))
    drive session location intentKey intentRecord intent = case intent of
        ReverseRootDownPending common ->
            commitPending common $ \target modeVersion modeBytes leaseVersion leaseBytes ->
                encodeReverseRootIntent
                    (ReverseRootDownCommitted common target modeVersion modeBytes leaseVersion leaseBytes)
        ReverseRootDestroyPending common ->
            commitPending common $ \target modeVersion modeBytes leaseVersion leaseBytes ->
                encodeReverseRootIntent
                    (ReverseRootDestroyCommitted common target modeVersion modeBytes leaseVersion leaseBytes)
        ReverseRootDownCommitted common target modeVersion modeBytes leaseVersion leaseBytes ->
            finishCommitted common target modeVersion modeBytes leaseVersion leaseBytes intentRecord
        ReverseRootDestroyCommitted common target modeVersion modeBytes leaseVersion leaseBytes ->
            finishCommitted common target modeVersion modeBytes leaseVersion leaseBytes intentRecord
        down@ReverseRootDownTerminal{} -> promoteDown session location intentKey intentRecord down
        ReverseRootDestroyTerminal common target modeVersion modeBytes leaseVersion leaseBytes ->
            terminalDestroy common target modeVersion modeBytes leaseVersion leaseBytes
      where
        terminalDestroy ::
            ( Text
            , Text
            , Text
            , Word64
            , Text
            , Text
            , Text
            , ByteString
            , Word64
            , RecordKey
            , Word64
            , ByteString
            , RecordKey
            , Word64
            , ByteString
            , Text
            , Word64
            , Word64
            , ByteString
            , Word64
            , ByteString
            ) ->
            Word64 ->
            Word64 ->
            ByteString ->
            Word64 ->
            ByteString ->
            IO (Either ModeError (IO result))
        terminalDestroy common target modeVersion modeBytes leaseVersion leaseBytes
            | not (reverseRootPhaseVersion ProjectDestroy 3 (recordVersionWord (protectedRecordVersion intentRecord))) =
                mismatchIO "terminal Destroy version" "3 or 6" (showWord (recordVersionWord (protectedRecordVersion intentRecord)))
            | leaseVersion == maxBound = mismatchIO "terminal lease version" "below maxBound" "maxBound"
            | otherwise = do
                let (projectName, storeIdentity, run, revision, spec, config, plan, canonical, source, acquisitionKey, acquisitionVersion, acquisitionBytes, cursorKey, cursorVersion, cursorBytes, rootFrame, sourceSessions, _, oldModeBytes, _, _) = common
                closed <- verifyAllSessionsClosed session plan
                case closed of
                    Left failure -> pure (Left (ModeSessionFailure failure))
                    Right _proof -> do
                        let terminalCommon = (projectName, storeIdentity, run, revision, spec, config, plan, canonical, source, acquisitionKey, acquisitionVersion, acquisitionBytes, cursorKey, cursorVersion, cursorBytes, rootFrame, sourceSessions, modeVersion, modeBytes, leaseVersion, leaseBytes)
                        validateCommon session location terminalCommon ((target, "destroy") : reversePriorTargets ProjectDestroy source oldModeBytes) Nothing $ \_ _ _ -> do
                            lease <- exactWordRecord session (leaseLocationLeaseKey location) (leaseVersion + 1) (encodeLease (LeaseClosed target))
                            mode <- currentMode session project
                            journal <- readProjectJournalState session plan
                            pure $ do
                                _ <- lease
                                held <- mode
                                state <- either (Left . ModeSessionFailure) Right journal
                                if isNothing held && state == ClosedProject && target > source
                                    then Left ModeReverseRootTerminal
                                    else mismatch "terminal Production closure" "Closed journal, closed lease and absent mode" "different"

        commitPending common encodeCommitted
            | not (reverseRootPhaseVersion verb 1 pendingVersion) =
                mismatchIO
                    "pending intent version"
                    "the verb's Pending version"
                    (showWord pendingVersion)
            | oldModeVersion == maxBound =
                mismatchIO "mode record version" "below maxBound" "maxBound"
            | oldLeaseVersion == maxBound =
                mismatchIO "lease record version" "below maxBound" "maxBound"
            | otherwise = validateCommon session location common (reversePriorTargets verb source oldModeBytes) Nothing $ \_ _ _ -> do
                oldMode <- withRecordKey (modeKey project) $ \key ->
                    exactWordRecord session key oldModeVersion oldModeBytes
                oldLease <-
                    exactWordRecord
                        session
                        (leaseLocationLeaseKey location)
                        oldLeaseVersion
                        oldLeaseBytes
                case (oldMode, oldLease) of
                    (Right _, Right _) -> do
                        allocated <- withFreshBrokerEpochKernel session project $ \epoch ->
                            pure (Right (commitAllocated epoch))
                        case allocated of
                            Left failure -> pure (Left (ModeAuthorityFailure failure))
                            Right continue -> continue
                    (Left failure, _) -> pure (Left failure)
                    (_, Left failure) -> pure (Left failure)
          where
            pendingVersion = recordVersionWord (protectedRecordVersion intentRecord)
            ( _
                , _
                , _
                , _
                , spec
                , _
                , plan
                , _
                , source
                , _
                , _
                , _
                , _
                , _
                , _
                , _
                , _
                , oldModeVersion
                , oldModeBytes
                , oldLeaseVersion
                , oldLeaseBytes
                ) = common

            commitAllocated ::
                forall targetBrokerGeneration.
                BrokerEpoch targetBrokerGeneration ->
                IO (Either ModeError (IO result))
            commitAllocated epoch
                | target <= source =
                    mismatchIO "reverse-root broker successor" "greater than source" (showWord target)
                | otherwise = do
                    written <-
                        compareAndSwapProtectedRecord
                            session
                            intentKey
                            (ExpectVersion (protectedRecordVersion intentRecord))
                            bytes
                    case written of
                        Left failure -> pure (Left (ModeStoreFailure failure))
                        Right version
                            | recordVersionWord version == pendingVersion + 1 -> do
                                readback <- exactWordRecord session intentKey (pendingVersion + 1) bytes
                                case readback of
                                    Left failure -> pure (Left failure)
                                    Right committedRecord ->
                                        finishCommitted
                                            common
                                            target
                                            nextModeVersion
                                            nextModeBytes
                                            nextLeaseVersion
                                            nextLeaseBytes
                                            committedRecord
                            | otherwise ->
                                mismatchIO
                                    "committed intent version"
                                    (showWord (pendingVersion + 1))
                                    (showWord (recordVersionWord version))
              where
                target = brokerEpochWord epoch
                nextModeVersion = oldModeVersion + 1
                nextLeaseVersion = oldLeaseVersion + 1
                nextModeBytes = encodeMode WireProduction target
                nextLeaseBytes = encodeLease (LeaseBound target spec plan)
                bytes =
                    encodeCommitted
                        target
                        nextModeVersion
                        nextModeBytes
                        nextLeaseVersion
                        nextLeaseBytes

        finishCommitted
            common
            target
            nextModeVersion
            nextModeBytes
            nextLeaseVersion
            nextLeaseBytes
            retainedIntent
                | not (reverseRootPhaseVersion verb 2 (recordVersionWord (protectedRecordVersion retainedIntent))) =
                    mismatchIO
                        "committed intent version"
                        "the verb's Committed version"
                        (showWord (recordVersionWord (protectedRecordVersion retainedIntent)))
                | oldModeVersion == maxBound || nextModeVersion /= oldModeVersion + 1 =
                    mismatchIO "committed mode successor" "old version + 1" (showWord nextModeVersion)
                | oldLeaseVersion == maxBound || nextLeaseVersion /= oldLeaseVersion + 1 =
                    mismatchIO "committed lease successor" "old version + 1" (showWord nextLeaseVersion)
                | nextModeBytes /= encodeMode WireProduction target =
                    mismatchIO "committed mode bytes" "derived target mode" "different"
                | nextLeaseBytes /= encodeLease (LeaseBound target spec plan) =
                    mismatchIO "committed lease bytes" "derived target lease" "different"
                | target <= source =
                    mismatchIO "committed broker generation" "greater than source" (showWord target)
                | any ((>= target) . fst) (reversePriorTargets verb source oldModeBytes) =
                    mismatchIO "committed broker generation" "greater than the preceding Down" (showWord target)
                | otherwise = validateCommon session location common ((target, projectVerbName verb) : reversePriorTargets verb source oldModeBytes) (Just target) $ \verified canonical hasOpen -> do
                    reified <- withReifiedAllocatedBrokerEpochKernel session project target $ \epoch ->
                        pure (Right (converge verified canonical epoch hasOpen))
                    case reified of
                        Left failure -> pure (Left (ModeAuthorityFailure failure))
                        Right continue -> continue
              where
                ( _
                    , _
                    , _
                    , _
                    , spec
                    , config
                    , plan
                    , canonicalBytes
                    , source
                    , _
                    , _
                    , _
                    , _
                    , _
                    , _
                    , _
                    , _
                    , oldModeVersion
                    , oldModeBytes
                    , oldLeaseVersion
                    , oldLeaseBytes
                    ) = common

                converge ::
                    forall targetSpecDigest targetPlanDigest targetBrokerGeneration.
                    VerifiedPlanSnapshot
                        (Production projectId)
                        targetSpecDigest
                        targetPlanDigest ->
                    CanonicalPlanSnapshot ->
                    BrokerEpoch targetBrokerGeneration ->
                    Bool ->
                    IO (Either ModeError (IO result))
                converge verified canonical epoch hasOpen = do
                    suffix <-
                        readSuffix
                            session
                            location
                            oldModeVersion
                            oldModeBytes
                            oldLeaseVersion
                            oldLeaseBytes
                            nextModeVersion
                            nextModeBytes
                            nextLeaseVersion
                            nextLeaseBytes
                    case suffix of
                        Left failure -> pure (Left failure)
                        Right (modeDone, leaseDone, _, _)
                            | hasOpen && not (modeDone && leaseDone) ->
                                mismatchIO "open reverse session" "committed mode and lease" "incomplete suffix"
                        Right (False, False, modeRecord, leaseRecord) -> do
                            modeWritten <-
                                writeSuffix
                                    session
                                    (modeKey project)
                                    modeRecord
                                    nextModeVersion
                                    nextModeBytes
                            case modeWritten of
                                Left failure -> pure (Left failure)
                                Right () -> do
                                    leaseWritten <-
                                        writeSuffix
                                            session
                                            (Right (leaseLocationLeaseKey location))
                                            leaseRecord
                                            nextLeaseVersion
                                            nextLeaseBytes
                                    case leaseWritten of
                                        Left failure -> pure (Left failure)
                                        Right () -> deliver verified canonical epoch hasOpen
                        Right (True, False, _, leaseRecord) -> do
                            leaseWritten <-
                                writeSuffix
                                    session
                                    (Right (leaseLocationLeaseKey location))
                                    leaseRecord
                                    nextLeaseVersion
                                    nextLeaseBytes
                            case leaseWritten of
                                Left failure -> pure (Left failure)
                                Right () -> deliver verified canonical epoch hasOpen
                        Right (True, True, _, _) -> deliver verified canonical epoch hasOpen
                        Right (False, True, _, _) ->
                            mismatchIO "reverse-root suffix" "mode before lease" "old mode/new lease"

                deliver ::
                    forall targetSpecDigest targetPlanDigest targetBrokerGeneration.
                    VerifiedPlanSnapshot
                        (Production projectId)
                        targetSpecDigest
                        targetPlanDigest ->
                    CanonicalPlanSnapshot ->
                    BrokerEpoch targetBrokerGeneration ->
                    Bool ->
                    IO (Either ModeError (IO result))
                deliver verified canonical epoch hasOpen = do
                    intentRead <-
                        exactWordRecord
                            session
                            intentKey
                            (recordVersionWord (protectedRecordVersion retainedIntent))
                            (protectedRecordBytes retainedIntent)
                    modeRead <- withRecordKey (modeKey project) $ \key ->
                        exactWordRecord session key nextModeVersion nextModeBytes
                    leaseRead <-
                        exactWordRecord
                            session
                            (leaseLocationLeaseKey location)
                            nextLeaseVersion
                            nextLeaseBytes
                    case (intentRead, modeRead, leaseRead) of
                        (Right _, Right _, Right leaseRecord) -> do
                            operator <- verifyOsPrincipal session
                            case operator of
                                Left failure -> pure (Left (ModeAuthorityFailure failure))
                                Right authorized -> do
                                    let allowed = (target, projectVerbName verb) : reversePriorTargets verb source oldModeBytes
                                    recovered <-
                                        withVerifiedReverseSessionReceipts session projectName storeIdentity plan source sourceSessions allowed $ \manifest attributed ->
                                            withModeResult (verifyRootOutcomeRecovery session plan target manifest) $ \legacyReleases ->
                                                withModeResult (fmap (either (Left . ModeSessionFailure) Right) (publishRecoveredSessionGenerationsKernel session attributed)) $ \() ->
                                                    withModeResult (publishLegacyReleases session plan legacyReleases) $ \() ->
                                                        if hasOpen
                                                            then withModeResult (settleAndAdmit session epoch plan) $ \_ -> do
                                                                receipts <- verifyReverseSessionReceipts session projectName storeIdentity plan source sourceSessions allowed
                                                                closed <- verifyAllSessionsClosed session plan
                                                                pure $ receipts >> either (Left . ModeSessionFailure) (const (Right ())) closed
                                                            else pure (Right ())
                                    case recovered of
                                        Left failure -> pure (Left failure)
                                        Right () -> withExistingVerifiedRoot
                                            ProductionRootScope
                                            session
                                            project
                                            authorized
                                            epoch
                                            verb
                                            $ \root ->
                                                withModeResult
                                                    (recordRootSourceCommitment session projectName storeIdentity plan source sourceSessions)
                                                    $ \() -> withModeResult (retainedDownStillApplies session verified canonical) $ \settledDown -> case settledDown of
                                                        True -> finishRetainedDown session
                                                        False ->
                                                            pure
                                                                ( Right
                                                                    ( withPersistedBoundPlanSnapshotKernel canonical $ \bound binding ->
                                                                        use
                                                                            verb
                                                                            root
                                                                            (ProjectModeLease WireProduction projectName storeIdentity epoch)
                                                                            ( BoundRunLease
                                                                                (ProductionRunIdentity productionRunKey)
                                                                                location
                                                                                spec
                                                                                plan
                                                                                epoch
                                                                                (protectedRecordVersion leaseRecord)
                                                                                ExistingBinding
                                                                            )
                                                                            verified
                                                                            bound
                                                                            binding
                                                                            ( RecoveredProductionLifecycleProfile
                                                                                (ProductionRunIdentity productionRunKey)
                                                                                projectName
                                                                                storeIdentity
                                                                                revision
                                                                                spec
                                                                                plan
                                                                                config
                                                                                canonicalBytes
                                                                                epoch
                                                                                NormalRevision
                                                                            )
                                                                    )
                                                                )
                        (Left failure, _, _) -> pure (Left failure)
                        (_, Left failure, _) -> pure (Left failure)
                        (_, _, Left failure) -> pure (Left failure)
                  where
                    (projectName, storeIdentity, _, revision, _, _, _, _, _, _, _, _, _, _, _, _, sourceSessions, _, _, _, _) = common
                    retainedDownStillApplies protected snapshot sourceSnapshot = case verb of
                        ProjectDown -> verifyRetainedDownForRefusedUp protected project source snapshot sourceSnapshot
                        _ -> pure (Right False)
                    finishRetainedDown protected = case verb of
                        ProjectDown -> do
                            let terminal = ReverseRootDownTerminal common target nextModeVersion nextModeBytes nextLeaseVersion nextLeaseBytes
                            written <- compareAndSwapProtectedRecord protected intentKey (ExpectVersion (protectedRecordVersion retainedIntent)) (encodeReverseRootIntent terminal)
                            pure (either (Left . ModeStoreFailure) (const (Left ModeReverseRootTerminal)) written)
                        _ -> pure (Left (ModeWrongRecoveryScope "retained Down" (projectVerbName verb)))

    validateCommon ::
        forall session answer.
        ProtectedSession session ->
        LeaseLocation ->
        ( Text
        , Text
        , Text
        , Word64
        , Text
        , Text
        , Text
        , ByteString
        , Word64
        , RecordKey
        , Word64
        , ByteString
        , RecordKey
        , Word64
        , ByteString
        , Text
        , Word64
        , Word64
        , ByteString
        , Word64
        , ByteString
        ) ->
        [(Word64, Text)] ->
        Maybe Word64 ->
        ( forall sourceSpecDigest sourcePlanDigest.
          VerifiedPlanSnapshot
            (Production projectId)
            sourceSpecDigest
            sourcePlanDigest ->
          CanonicalPlanSnapshot ->
          Bool ->
          IO (Either ModeError answer)
        ) ->
        IO (Either ModeError answer)
    validateCommon session location common allowedTargets recoverTarget useCommon = do
        disposition <- readInvocationDispositionAt session (leaseLocationInvocationKey location)
        revisionKind <- readOpenRevisionKindForKey session project productionRunKey
        sourceAcquisition <- exactWordRecord session acquisitionKey acquisitionVersion acquisitionBytes
        sourceCursor <- exactWordRecord session cursorKey cursorVersion cursorBytes
        snapshot <-
            readVerifiedPlanSnapshotAt
                session
                (leaseLocationSnapshotKey location)
                (ProductionRunIdentity productionRunKey)
                projectName
                storeIdentity
        case (disposition, revisionKind, sourceAcquisition, sourceCursor, snapshot) of
            ( Right InvocationOpen
                , Right NormalRevision
                , Right _
                , Right _
                , Right (SomeVerifiedPlanSnapshot verified)
                ) -> case do
                    requireText "intent project" (installedProjectName project) projectName
                    requireText
                        "intent store"
                        (protectedStoreIdentityText (protectedStoreIdentity store))
                        storeIdentity
                    requireText "intent run" (runKeyText productionRunKey) run
                    requireWord "snapshot revision" revision (planSnapshotRevision verified)
                    requireText "snapshot specification" spec (planSnapshotSpecDigest verified)
                    requireText "snapshot plan" plan (planSnapshotPlanDigest verified)
                    requireText
                        "snapshot configuration"
                        config
                        (maybe "absent" id (planSnapshotConfigDigest verified))
                    requireBytes
                        "snapshot canonical bytes"
                        canonicalBytes
                        (maybe ByteString.empty id (planSnapshotCanonicalBytes verified))
                    either
                        (const (mismatch "canonical snapshot" "valid" "malformed"))
                        Right
                        ( admitPersistedCanonicalPlanSnapshotKernel
                            spec
                            plan
                            (Just config)
                            (Just canonicalBytes)
                        ) of
                    Left failure -> pure (Left failure)
                    Right canonical ->
                        withVerifiedReverseSessionReceipts session projectName storeIdentity plan source sessions allowedTargets $ \manifest _ -> do
                            let open = filter manifestSessionIsOpen (manifestSessions manifest)
                            if null open
                                then do
                                    closed <- verifyAllSessionsClosed session plan
                                    case closed of
                                        Left failure -> pure (Left (ModeSessionFailure failure))
                                        Right sessionProof -> case requireText "closed-session plan" plan (allSessionsClosedPlanDigest sessionProof) of
                                            Left failure -> pure (Left failure)
                                            Right () -> useCommon verified canonical False
                                else case recoverTarget of
                                    Just target
                                        | all ((== Just target) . manifestSessionGeneration) open ->
                                            useCommon verified canonical True
                                    _ -> mismatchIO "open reverse session" "the committed target generation" "different or uncommitted"
            (Left failure, _, _, _, _) -> pure (Left failure)
            (_, Left failure, _, _, _) -> pure (Left failure)
            (_, _, Left failure, _, _) -> pure (Left failure)
            (_, _, _, Left failure, _) -> pure (Left failure)
            (_, _, _, _, Left failure) -> pure (Left failure)
            (Right InvocationOpen, Right other, _, _, _) ->
                mismatchIO "source revision" "normal revision" (revisionName other)
            (Right other, _, _, _, _) ->
                mismatchIO "source invocation" "open" (dispositionName other)
      where
        ( projectName
            , storeIdentity
            , run
            , revision
            , spec
            , config
            , plan
            , canonicalBytes
            , source
            , acquisitionKey
            , acquisitionVersion
            , acquisitionBytes
            , cursorKey
            , cursorVersion
            , cursorBytes
            , _
            , sessions
            , _
            , _
            , _
            , _
            ) = common

    readSuffix ::
        forall session.
        ProtectedSession session ->
        LeaseLocation ->
        Word64 ->
        ByteString ->
        Word64 ->
        ByteString ->
        Word64 ->
        ByteString ->
        Word64 ->
        ByteString ->
        IO (Either ModeError (Bool, Bool, ProtectedRecord, ProtectedRecord))
    readSuffix
        session
        location
        oldModeVersion
        oldModeBytes
        oldLeaseVersion
        oldLeaseBytes
        nextModeVersion
        nextModeBytes
        nextLeaseVersion
        nextLeaseBytes = do
            modeRecord <- requiredRecord session (modeKey project)
            leaseRecord <- requiredRecord session (Right (leaseLocationLeaseKey location))
            pure $ do
                observedMode <- modeRecord
                observedLease <- leaseRecord
                modeNew <- classify "mode" observedMode oldModeVersion oldModeBytes nextModeVersion nextModeBytes
                leaseNew <- classify "lease" observedLease oldLeaseVersion oldLeaseBytes nextLeaseVersion nextLeaseBytes
                Right (modeNew, leaseNew, observedMode, observedLease)
          where
            classify subject record oldVersion oldBytes newVersion newBytes
                | version == oldVersion && bytes == oldBytes = Right False
                | version == newVersion && bytes == newBytes = Right True
                | otherwise = mismatch ("reverse-root " <> subject) "exact old or new row" "different"
              where
                version = recordVersionWord (protectedRecordVersion record)
                bytes = protectedRecordBytes record

    writeSuffix session keyResult oldRecord expectedVersion bytes = withRecordKey keyResult $ \key -> do
        written <-
            compareAndSwapProtectedRecord
                session
                key
                (ExpectVersion (protectedRecordVersion oldRecord))
                bytes
        pure $ case written of
            Left failure -> Left (ModeStoreFailure failure)
            Right version
                | recordVersionWord version == expectedVersion -> Right ()
                | otherwise -> Left (ModeEvidenceMismatch "suffix version" (showWord expectedVersion) (showWord (recordVersionWord version)))

    exactWordRecord session key expectedVersion expectedBytes = do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right (Just record)
                | recordVersionWord (protectedRecordVersion record) == expectedVersion
                , protectedRecordBytes record == expectedBytes ->
                    Right record
            Right _ -> Left (ModeEvidenceMismatch "durable record" "exact version/bytes" (recordKeyText key))

    requiredRecord session keyResult = withRecordKey keyResult $ \key -> do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right Nothing -> Left (ModeEvidenceMismatch "durable record" "present" (recordKeyText key))
            Right (Just record) -> Right record

    requireText subject expected observed
        | expected == observed = Right ()
        | otherwise = mismatch subject expected observed
    requireWord subject expected observed = requireText subject (showWord expected) (showWord observed)
    requireBytes subject expected observed
        | expected == observed = Right ()
        | otherwise = mismatch subject "exact bytes" "different bytes"
    mismatch subject expected observed = Left (ModeEvidenceMismatch subject expected observed)
    mismatchIO subject expected observed = pure (mismatch subject expected observed)
    dispositionName InvocationOpen = "open"
    dispositionName (InvocationAcknowledged _) = "acknowledged"
    dispositionName (InvocationClosing _) = "closing"
    revisionName NormalRevision = "normal revision"
    revisionName (IncompleteMigration _) = "incomplete migration"
    revisionName (CompletedMigration _) = "completed migration"

-- End reverse-root transition kernels ------------------------------------------

{- | The Harness eliminator. It distinguishes an exact persisted Closing epoch
from Open before the Open branch selects its revision recovery.
-}
data HarnessBoundRecovery projectId runId
    = HarnessPersistedClosing Word64
    | HarnessOpenRevisionRecovery (OpenRevisionRecovery (Harness projectId runId))
    deriving (Show)

type role HarnessBoundRecovery nominal nominal

eliminateHarnessBoundRecovery ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    ObservedBoundInvocationRecovery (Harness projectId runId) ->
    IO (Either ModeError (HarnessBoundRecovery projectId runId))
eliminateHarnessBoundRecovery session project (ObservedBoundInvocationRecovery run spec plan disposition) =
    case disposition of
        InvocationClosing epoch -> pure (Right (HarnessPersistedClosing epoch))
        InvocationAcknowledged key ->
            pure
                ( Left
                    ( ModeWrongRecoveryScope
                        "harness"
                        ("production terminal acknowledgment " <> invocationCloseKeyText key)
                    )
                )
        InvocationOpen -> do
            kind <- readOpenRevisionKindForKey session project (runIdentityKey run)
            pure (fmap (HarnessOpenRevisionRecovery . OpenRevisionRecovery run spec plan) kind)

classifyHarnessBoundRunFor ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunId runId ->
    IncompleteLeaseKind ->
    (HarnessBoundRecovery projectId runId -> IO (Either ModeError result)) ->
    IO (Either ModeError result)
classifyHarnessBoundRunFor session project run kind use =
    withOrdinaryProjectAdmission session project $
        case kind of
            IncompleteUnbound ->
                pure (Left (ModeLeaseNotBindable (runIdText run) "unbound"))
            IncompleteBound spec plan -> do
                disposition <-
                    readInvocationDispositionForKey
                        session
                        project
                        (runIdentityKey (HarnessRunIdentity run))
                case disposition of
                    Left failure -> pure (Left failure)
                    Right recorded -> do
                        eliminated <-
                            eliminateHarnessBoundRecovery
                                session
                                project
                                (ObservedBoundInvocationRecovery (HarnessRunIdentity run) spec plan recorded)
                        case eliminated of
                            Left failure -> pure (Left failure)
                            Right recovery -> use recovery

{- | Record an ordinary Production invocation's terminal acknowledgment under a
stable, idempotent close key, /before/ the lease close it authorizes. A crash
between the two therefore leaves the acknowledgment visible, which is exactly
what lets bound recovery resume the same close instead of reopening work.
-}
recordProductionInvocationAcknowledgment ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    BoundRunLease (Production projectId) specDigest planDigest brokerGeneration ->
    InvocationCloseKey ->
    IO (Either ModeError ())
recordProductionInvocationAcknowledgment session project bound key =
    writeInvocationDispositionForKey
        session
        project
        (runIdentityKey (boundRunLeaseIdentity bound))
        (InvocationAcknowledged key)

{- | Record which side of the migration activation barrier a revision is on, so
the Open branch's classification is a durable observation rather than an
inference from the current config.
-}
recordOpenRevisionMigrationForKey ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunKey ->
    OpenRevisionKind ->
    IO (Either ModeError ())
recordOpenRevisionMigrationForKey session project run kind =
    withOrdinaryProjectAdmission session project $
        writeOpenRevisionMigrationAt session project run kind

writeOpenRevisionMigrationAt ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunKey ->
    OpenRevisionKind ->
    IO (Either ModeError ())
writeOpenRevisionMigrationAt session project run kind =
    withRecordKey (migrationKeyForRunKey project run) $ \key -> do
        observed <- readProtectedRecord session key
        case observed of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right existing -> do
                let expectation =
                        maybe ExpectAbsent (ExpectVersion . protectedRecordVersion) existing
                written <-
                    compareAndSwapProtectedRecord
                        session
                        key
                        expectation
                        (encodeRevisionKind kind)
                pure (either (Left . ModeStoreFailure) (const (Right ())) written)

readInvocationDispositionForKey ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunKey ->
    IO (Either ModeError InvocationDisposition)
readInvocationDispositionForKey session project run =
    withRecordKey (invocationKeyForRunKey project run) (readInvocationDispositionAt session)

readInvocationDispositionAt ::
    ProtectedSession session ->
    RecordKey ->
    IO (Either ModeError InvocationDisposition)
readInvocationDispositionAt session key = do
    observed <- readProtectedRecord session key
    pure $ case observed of
        Left failure -> Left (ModeStoreFailure failure)
        Right Nothing -> Right InvocationOpen
        Right (Just record) ->
            maybe
                (Left (ModeMalformedRecord (recordKeyText key)))
                Right
                (decodeDisposition (protectedRecordBytes record))

writeInvocationDispositionForKey ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunKey ->
    InvocationDisposition ->
    IO (Either ModeError ())
writeInvocationDispositionForKey session project run disposition =
    withOrdinaryProjectAdmission session project $
        withRecordKey (invocationKeyForRunKey project run) $ \key -> do
            observed <- readProtectedRecord session key
            case observed of
                Left failure -> pure (Left (ModeStoreFailure failure))
                Right existing ->
                    -- Terminal dispositions are write-once: only Open (or an
                    -- absent record) may advance, and rewriting the identical
                    -- value is an idempotent success.
                    case existing of
                        Just record -> case decodeDisposition (protectedRecordBytes record) of
                            Nothing -> pure (Left (ModeMalformedRecord (recordKeyText key)))
                            Just InvocationOpen -> write key (ExpectVersion (protectedRecordVersion record))
                            Just recorded
                                | recorded == disposition -> pure (Right ())
                                | otherwise ->
                                    pure
                                        ( Left
                                            ( ModeEvidenceMismatch
                                                "terminal invocation disposition"
                                                (Text.pack (show recorded))
                                                (Text.pack (show disposition))
                                            )
                                        )
                        Nothing -> write key ExpectAbsent
  where
    write key expectation = do
        written <-
            compareAndSwapProtectedRecord
                session
                key
                expectation
                (encodeDisposition disposition)
        pure (either (Left . ModeStoreFailure) (const (Right ())) written)

{- | Read the recorded migration side of the activation barrier for a run.

The classification itself is internal — it is reached through the two bound
eliminators — but the recorded kind is an ordinary durable observation, and the
migration protocol's own callers need to be able to assert on it.
-}
readRecordedOpenRevisionKind ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    BoundRunLease scope specDigest planDigest brokerGeneration ->
    IO (Either ModeError OpenRevisionKind)
readRecordedOpenRevisionKind session project bound =
    withOrdinaryProjectAdmission session project $
        readOpenRevisionKindForKey
            session
            project
            (runIdentityKey (boundRunLeaseIdentity bound))

readOpenRevisionKindForKey ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunKey ->
    IO (Either ModeError OpenRevisionKind)
readOpenRevisionKindForKey session project run =
    withRecordKey (migrationKeyForRunKey project run) $ \key -> do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right Nothing -> Right NormalRevision
            Right (Just record) ->
                maybe
                    (Left (ModeMalformedRecord (recordKeyText key)))
                    Right
                    (decodeRevisionKind (protectedRecordBytes record))

-- Lifecycle profiles ----------------------------------------------------------------

{- | The scope-indexed lifecycle profile plan construction consumes. Only the
openers below mint one, and only from the exact active mode plus a still-unbound
lease; a caller cannot choose a scope and then look for evidence.
-}
type role LifecycleProfile nominal

data LifecycleProfile scope
    = LifecycleProfile ModeWire Text Text Word64 (Maybe Text)

instance Show (LifecycleProfile scope) where
    show (LifecycleProfile mode _project _store epoch _) =
        "LifecycleProfile " <> Text.unpack (modeWireName mode) <> " " <> show epoch

lifecycleProfileName :: LifecycleProfile scope -> Text
lifecycleProfileName (LifecycleProfile mode _ _ _ _) = modeWireName mode

lifecycleProfileEpoch :: LifecycleProfile scope -> Word64
lifecycleProfileEpoch (LifecycleProfile _ _ _ epoch _) = epoch

-- | The installed project whose protected profile slot was consumed.
lifecycleProfileProjectName :: LifecycleProfile scope -> Text
lifecycleProfileProjectName (LifecycleProfile _ project _ _ _) = project

-- | The durable protected-store identity that owned the consumed slot.
lifecycleProfileStoreIdentity :: LifecycleProfile scope -> Text
lifecycleProfileStoreIdentity (LifecycleProfile _ _ storeIdentity _ _) = storeIdentity

-- | The snapshot selected for this Production lease, if one already exists.
lifecycleProfileRetainedPlanDigest :: LifecycleProfile scope -> Maybe Text
lifecycleProfileRetainedPlanDigest (LifecycleProfile _ _ _ _ retainedDigest) = retainedDigest

{- | Open the fresh Production profile. It requires the exact Production mode
lease and the still-unbound run lease minted under the same broker generation.
-}
withProductionLifecycleProfile ::
    RootScopeAuthority (Production projectId) ->
    ActiveProjectMode (Production projectId) brokerGeneration ->
    UnboundRunLease (Production projectId) brokerGeneration ->
    (LifecycleProfile (Production projectId) -> result) ->
    IO (Either AuthorityError result)
withProductionLifecycleProfile root active unbound use = do
    opened <- consumeLifecycleProfileSlot root WireProduction active unbound
    pure (fmap use opened)

{- | Open the fresh Harness profile for one run. A 'TestComponent' is given only
this opener, so there is no route from harness code to a Production profile.
-}
withHarnessLifecycleProfile ::
    RootScopeAuthority (Harness projectId runId) ->
    HarnessAuthority projectId runId ->
    RunId runId ->
    ActiveProjectMode (Harness projectId runId) brokerGeneration ->
    UnboundRunLease (Harness projectId runId) brokerGeneration ->
    (LifecycleProfile (Harness projectId runId) -> result) ->
    IO (Either AuthorityError result)
withHarnessLifecycleProfile root authority run active unbound use
    | harnessRunName authority /= runIdText run =
        pure
            ( Left
                ( AuthorityMalformedBinding
                    "the Harness authority and generative run witness disagree"
                )
            )
    | runIdText run /= unboundRunLeaseRunText unbound =
        pure
            ( Left
                ( AuthorityMalformedBinding
                    "the Harness run witness and unbound lease disagree"
                )
            )
    | otherwise = do
        opened <- consumeLifecycleProfileSlot root (WireHarness (runIdentityKey (HarnessRunIdentity run))) active unbound
        pure (fmap use opened)

{- | The exact recovered Production profile named by one already-admitted Open
invocation.

All five indices are nominal and the constructor is hidden.  The retained
runtime identity is deliberately complete enough for the later recovered-plan
builder to compare rather than infer: Production run, project and protected
store origin, positive snapshot revision, specification/configuration/plan
digests, exact canonical bytes, broker epoch, and the already classified Open
revision kind.  The profile itself opens no journal and grants no effect
authority.
-}
type role RecoveredProductionLifecycleProfile nominal nominal nominal nominal nominal

data RecoveredProductionLifecycleProfile projectId specDigest planDigest planId brokerGeneration
    = RecoveredProductionLifecycleProfile
        (RunIdentity (Production projectId))
        Text
        Text
        Word64
        Text
        Text
        Text
        ByteString
        (BrokerEpoch brokerGeneration)
        OpenRevisionKind

instance
    Show
        ( RecoveredProductionLifecycleProfile
            projectId
            specDigest
            planDigest
            planId
            brokerGeneration
        )
    where
    show
        ( RecoveredProductionLifecycleProfile
                run
                project
                _store
                revision
                spec
                plan
                _config
                canonicalBytes
                epoch
                revisionKind
            ) =
            "RecoveredProductionLifecycleProfile "
                <> show (runIdentityText run)
                <> " "
                <> show project
                <> " "
                <> show revision
                <> " "
                <> show spec
                <> " "
                <> show plan
                <> " <"
                <> show (ByteString.length canonicalBytes)
                <> " canonical bytes> "
                <> show epoch
                <> " "
                <> show revisionKind

recoveredProductionProfileRunText ::
    RecoveredProductionLifecycleProfile
        projectId
        specDigest
        planDigest
        planId
        brokerGeneration ->
    Text
recoveredProductionProfileRunText
    (RecoveredProductionLifecycleProfile run _ _ _ _ _ _ _ _ _) = runIdentityText run

recoveredProductionProfileProjectName ::
    RecoveredProductionLifecycleProfile
        projectId
        specDigest
        planDigest
        planId
        brokerGeneration ->
    Text
recoveredProductionProfileProjectName
    (RecoveredProductionLifecycleProfile _ project _ _ _ _ _ _ _ _) = project

recoveredProductionProfileStoreIdentity ::
    RecoveredProductionLifecycleProfile
        projectId
        specDigest
        planDigest
        planId
        brokerGeneration ->
    Text
recoveredProductionProfileStoreIdentity
    (RecoveredProductionLifecycleProfile _ _ storeIdentity _ _ _ _ _ _ _) = storeIdentity

recoveredProductionProfileRevision ::
    RecoveredProductionLifecycleProfile
        projectId
        specDigest
        planDigest
        planId
        brokerGeneration ->
    Word64
recoveredProductionProfileRevision
    (RecoveredProductionLifecycleProfile _ _ _ revision _ _ _ _ _ _) = revision

recoveredProductionProfileSpecDigest ::
    RecoveredProductionLifecycleProfile
        projectId
        specDigest
        planDigest
        planId
        brokerGeneration ->
    Text
recoveredProductionProfileSpecDigest
    (RecoveredProductionLifecycleProfile _ _ _ _ spec _ _ _ _ _) = spec

recoveredProductionProfilePlanDigest ::
    RecoveredProductionLifecycleProfile
        projectId
        specDigest
        planDigest
        planId
        brokerGeneration ->
    Text
recoveredProductionProfilePlanDigest
    (RecoveredProductionLifecycleProfile _ _ _ _ _ plan _ _ _ _) = plan

recoveredProductionProfileConfigDigest ::
    RecoveredProductionLifecycleProfile
        projectId
        specDigest
        planDigest
        planId
        brokerGeneration ->
    Text
recoveredProductionProfileConfigDigest
    (RecoveredProductionLifecycleProfile _ _ _ _ _ _ config _ _ _) = config

recoveredProductionProfileCanonicalBytes ::
    RecoveredProductionLifecycleProfile
        projectId
        specDigest
        planDigest
        planId
        brokerGeneration ->
    ByteString
recoveredProductionProfileCanonicalBytes
    (RecoveredProductionLifecycleProfile _ _ _ _ _ _ _ canonicalBytes _ _) = canonicalBytes

recoveredProductionProfileEpoch ::
    RecoveredProductionLifecycleProfile
        projectId
        specDigest
        planDigest
        planId
        brokerGeneration ->
    Word64
recoveredProductionProfileEpoch
    (RecoveredProductionLifecycleProfile _ _ _ _ _ _ _ _ epoch _) = brokerEpochWord epoch

recoveredProductionProfileRevisionKind ::
    RecoveredProductionLifecycleProfile
        projectId
        specDigest
        planDigest
        planId
        brokerGeneration ->
    OpenRevisionKind
recoveredProductionProfileRevisionKind
    (RecoveredProductionLifecycleProfile _ _ _ _ _ _ _ _ _ revisionKind) = revisionKind

{- | Refine the seven values yielded together by the Open branch of
@withBoundPlanSnapshot@ into their one recovered Production profile.

This is a pure runtime cross-check, not another protected transition.  The
admission-generated @planId@ is fixed by the bound snapshot, digest binding,
and recovery evidence in the argument types; this function has no
local-identity quantifier and cannot mint or select a replacement.  Success
yields only the opaque profile to the continuation.
-}
withRecoveredProductionLifecycleProfile ::
    RootInvocationAuthority (Production projectId) brokerGeneration VerbUp ->
    ProjectModeLease projectId ProductionMode brokerGeneration ->
    BoundRunLease (Production projectId) specDigest planDigest brokerGeneration ->
    VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
    BoundPlanSnapshot (Production projectId) specDigest planDigest planId ->
    PlanDigestBinding (Production projectId) specDigest planDigest planId ->
    BoundInvocationRecovery
        (Production projectId)
        specDigest
        planDigest
        planId
        brokerGeneration ->
    ( RecoveredProductionLifecycleProfile
        projectId
        specDigest
        planDigest
        planId
        brokerGeneration ->
      result
    ) ->
    Either ModeError result
withRecoveredProductionLifecycleProfile
    root
    modeLease
    boundLease
    verifiedSnapshot
    boundSnapshot
    digestBinding
    recovery
    use = do
        profile <-
            validateRecoveredProductionLifecycleProfile
                root
                modeLease
                boundLease
                verifiedSnapshot
                boundSnapshot
                digestBinding
                recovery
        Right (use profile)

validateRecoveredProductionLifecycleProfile ::
    RootInvocationAuthority (Production projectId) brokerGeneration VerbUp ->
    ProjectModeLease projectId ProductionMode brokerGeneration ->
    BoundRunLease (Production projectId) specDigest planDigest brokerGeneration ->
    VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
    BoundPlanSnapshot (Production projectId) specDigest planDigest planId ->
    PlanDigestBinding (Production projectId) specDigest planDigest planId ->
    BoundInvocationRecovery
        (Production projectId)
        specDigest
        planDigest
        planId
        brokerGeneration ->
    Either
        ModeError
        ( RecoveredProductionLifecycleProfile
            projectId
            specDigest
            planDigest
            planId
            brokerGeneration
        )
validateRecoveredProductionLifecycleProfile
    root
    modeLease
    boundLease
    verifiedSnapshot
    boundSnapshot
    digestBinding
    recovery = do
        requireVerb (rootAuthorityVerb root)
        requireMode modeWire
        requirePositiveEpoch retainedLeaseEpoch
        requireEpoch retainedLeaseEpoch (rootAuthorityEpoch root)
        requireEpoch retainedLeaseEpoch modeEpoch
        requireEpoch retainedLeaseEpoch recoveryEpoch
        requireRun "lease run" productionRunKey leaseRun
        requireNonempty "project identity" leaseProject
        requireNonempty "protected-store identity" leaseStore
        requireNonempty "specification digest" leaseSpec
        requireNonempty "plan digest" leasePlan
        requireText "root project" leaseProject (rootAuthorityProjectName root)
        requireText "mode project" leaseProject modeProject
        requireText "snapshot project" leaseProject (planSnapshotProjectName verifiedSnapshot)
        requireText "recovery project" leaseProject recoveryProject
        requireText "root store" leaseStore (rootAuthorityStoreIdentity root)
        requireText "mode store" leaseStore modeStore
        requireText "snapshot store" leaseStore (planSnapshotStoreIdentity verifiedSnapshot)
        requireText "recovery store" leaseStore recoveryStore
        requireRun "snapshot run" leaseRun (planSnapshotRunKey verifiedSnapshot)
        requireRun "recovery run" leaseRun recoveryRun
        requireText "snapshot specification" leaseSpec (planSnapshotSpecDigest verifiedSnapshot)
        requireText "recovery specification" leaseSpec recoverySpec
        requireText "snapshot plan" leasePlan (planSnapshotPlanDigest verifiedSnapshot)
        requireText "digest binding" leasePlan (planDigestBindingDigestKernel digestBinding)
        requireText "recovery plan" leasePlan recoveryPlan
        requireBindingOrigin bindingOrigin
        configDigest <-
            maybe
                (evidenceMismatch "canonical configuration" "present" "absent")
                Right
                (planSnapshotConfigDigest verifiedSnapshot)
        canonicalBytes <-
            maybe
                (evidenceMismatch "canonical bytes" "present" "absent")
                Right
                (planSnapshotCanonicalBytes verifiedSnapshot)
        requireNonempty "canonical configuration" configDigest
        requireNonemptyBytes canonicalBytes
        requireCanonicalBytes canonicalBytes (boundPlanSnapshotBytesKernel boundSnapshot)
        if snapshotRevision == 0
            then evidenceMismatch "snapshot revision" "positive" "zero"
            else
                Right
                    ( RecoveredProductionLifecycleProfile
                        leaseRunIdentity
                        leaseProject
                        leaseStore
                        snapshotRevision
                        leaseSpec
                        leasePlan
                        configDigest
                        canonicalBytes
                        retainedLeaseEpoch
                        revisionKind
                    )
      where
        ProjectModeLease modeWire modeProject modeStore modeEpoch = modeLease
        BoundRunLease leaseRunIdentity location leaseSpec leasePlan retainedLeaseEpoch _leaseVersion bindingOrigin =
            boundLease
        BoundInvocationRecovery
            recoveryRunIdentity
            recoveryProject
            recoveryStore
            recoverySpec
            recoveryPlan
            recoveryEpoch
            revisionKind = recovery
        leaseRun = runIdentityKey leaseRunIdentity
        recoveryRun = runIdentityKey recoveryRunIdentity
        leaseProject = leaseLocationProjectName location
        leaseStore = leaseLocationStoreIdentity location
        snapshotRevision = planSnapshotRevision verifiedSnapshot

        evidenceMismatch subject expected observed =
            Left (ModeEvidenceMismatch subject expected observed)

        requireText subject expected observed
            | expected == observed = Right ()
            | otherwise = evidenceMismatch subject expected observed

        requireRun subject expected observed =
            requireText subject (runKeyText expected) (runKeyText observed)

        requireMode observed
            | observed == WireProduction = Right ()
            | otherwise =
                Left (ModeWrongMode "production" (modeWireName observed))

        requireVerb :: ProjectVerb VerbUp -> Either ModeError ()
        requireVerb ProjectUp = Right ()

        requireEpoch expected observed
            | brokerEpochWord expected == brokerEpochWord observed = Right ()
            | otherwise =
                Left
                    ( ModeEpochMismatch
                        (brokerEpochWord expected)
                        (brokerEpochWord observed)
                    )

        requirePositiveEpoch epoch
            | brokerEpochWord epoch > 0 = Right ()
            | otherwise = evidenceMismatch "broker generation" "positive" "zero"

        requireBindingOrigin origin =
            case origin of
                ExistingBinding -> Right ()
                FreshBinding -> evidenceMismatch "lease binding origin" "existing" "fresh"
                MigratedBinding -> evidenceMismatch "lease binding origin" "existing" "migrated"
                ActivatedMigrationBinding -> evidenceMismatch "lease binding origin" "existing" "activated migration"

        requireNonempty subject value
            | Text.null value = evidenceMismatch subject "nonempty" "empty"
            | otherwise = Right ()

        requireNonemptyBytes bytes
            | ByteString.null bytes = evidenceMismatch "canonical bytes" "nonempty" "empty"
            | otherwise = Right ()

        requireCanonicalBytes expected observed
            | expected == observed = Right ()
            | otherwise = evidenceMismatch "canonical bytes" "exact verified bytes" "different bytes"

consumeLifecycleProfileSlot ::
    forall scope brokerGeneration.
    RootScopeAuthority scope ->
    ModeWire ->
    ActiveProjectMode scope brokerGeneration ->
    UnboundRunLease scope brokerGeneration ->
    IO (Either AuthorityError (LifecycleProfile scope))
consumeLifecycleProfileSlot root expectedMode active unbound =
    case validateLifecycleProfileEvidence root expectedMode active unbound of
        Left failure -> pure (Left failure)
        Right () -> do
            entered <-
                withProtectedEntry (leaseLocationStore location) $ \session -> do
                    clear <- withModeResult (recoverProductionClosures session) (const (refuseReverseRootIntentForName session projectName))
                    case clear of
                        Left (ModeStoreFailure failure) ->
                            pure (Right (Left (AuthorityStoreFailure failure)))
                        Left failure ->
                            pure
                                ( Right
                                    ( Left
                                        ( AuthorityMalformedBinding
                                            ("ordinary lifecycle admission is unavailable: " <> modeErrorMessage failure)
                                        )
                                    )
                                )
                        Right () -> do
                            consumed <- consumeProfileRecord session
                            pure (Right consumed)
            pure $ case entered of
                Left failure -> Left (AuthorityStoreFailure failure)
                Right result -> result
  where
    location = unboundRunLeaseLocation unbound
    projectName = leaseLocationProjectName location
    storeIdentity = leaseLocationStoreIdentity location
    expectedEpoch = brokerEpochWord (unboundRunLeaseEpoch unbound)
    expectedLeaseVersion = unboundRunLeaseRecordVersion unbound
    key = leaseLocationProfileKey location
    invocationName =
        "lifecycle-profile:"
            <> leaseLocationProjectName location
            <> ":"
            <> unboundRunLeaseRunText unbound

    consumeProfileRecord ::
        forall session.
        ProtectedSession session ->
        IO (Either AuthorityError (LifecycleProfile scope))
    consumeProfileRecord session = do
        observed <- readProtectedRecord session (leaseLocationLeaseKey location)
        case observed of
            Left failure -> pure (Left (AuthorityStoreFailure failure))
            Right Nothing ->
                pure (Left (AuthorityMalformedBinding "the lifecycle profile lease is missing"))
            Right (Just record) -> case decodeLease (protectedRecordBytes record) of
                Nothing ->
                    pure (Left (AuthorityMalformedBinding "the lifecycle profile lease is malformed"))
                Just LeaseUnbound{}
                    | recordVersionWord (protectedRecordVersion record) /= expectedLeaseVersion ->
                        pure
                            ( Left
                                ( AuthorityMalformedBinding
                                    "the lifecycle profile lease record version does not match the unbound lease"
                                )
                            )
                    | otherwise -> consumeAvailableProfileRecord session
                Just state ->
                    pure
                        ( Left
                            ( AuthorityMalformedBinding
                                ("the lifecycle profile lease is " <> leaseStateName state <> ", not unbound")
                            )
                        )

    consumeAvailableProfileRecord ::
        forall session.
        ProtectedSession session ->
        IO (Either AuthorityError (LifecycleProfile scope))
    consumeAvailableProfileRecord session = do
        observed <- readProtectedRecord session key
        case observed of
            Left failure -> pure (Left (AuthorityStoreFailure failure))
            Right Nothing ->
                pure (Left (AuthorityMalformedBinding "the lifecycle profile slot is missing"))
            Right (Just record) -> case decodeProfileSlot (protectedRecordBytes record) of
                Nothing ->
                    pure (Left (AuthorityMalformedBinding "the lifecycle profile slot is malformed"))
                Just (ProfileAvailable epoch leaseVersion)
                    | epoch /= expectedEpoch || leaseVersion /= expectedLeaseVersion ->
                        pure
                            ( Left
                                ( AuthorityMalformedBinding
                                    "the lifecycle profile slot does not match the lease epoch and version"
                                )
                            )
                    | otherwise -> do
                        retained <- readRetainedPlanDigest session
                        case retained of
                            Left failure -> pure (Left failure)
                            Right digest -> do
                                written <-
                                    compareAndSwapProtectedRecord
                                        session
                                        key
                                        (ExpectVersion (protectedRecordVersion record))
                                        (encodeProfileSlot (ProfileConsumed epoch leaseVersion))
                                case written of
                                    Right _ -> pure (Right (LifecycleProfile expectedMode projectName storeIdentity epoch digest))
                                    Left failure -> do
                                        raced <- readProtectedRecord session key
                                        pure $ case raced of
                                            Right (Just latest)
                                                | Just (ProfileConsumed racedEpoch racedVersion) <-
                                                    decodeProfileSlot (protectedRecordBytes latest)
                                                , racedEpoch == epoch
                                                , racedVersion == leaseVersion ->
                                                    Left (AuthorityInvocationConsumed invocationName)
                                            Left readFailure -> Left (AuthorityStoreFailure readFailure)
                                            _ -> Left (AuthorityStoreFailure failure)
                Just (ProfileConsumed epoch leaseVersion)
                    | epoch == expectedEpoch && leaseVersion == expectedLeaseVersion ->
                        pure (Left (AuthorityInvocationConsumed invocationName))
                    | otherwise ->
                        pure
                            ( Left
                                ( AuthorityMalformedBinding
                                    "the consumed lifecycle profile slot belongs to another lease epoch or version"
                                )
                            )

    readRetainedPlanDigest :: ProtectedSession session -> IO (Either AuthorityError (Maybe Text))
    readRetainedPlanDigest session
        | expectedMode /= WireProduction = pure (Right Nothing)
        | otherwise = do
            observed <-
                readVerifiedPlanSnapshotAt
                    session
                    (leaseLocationSnapshotKey location)
                    (unboundRunLeaseIdentity unbound)
                    projectName
                    storeIdentity
            pure $ case observed of
                Right (SomeVerifiedPlanSnapshot snapshot) -> Right (Just (planSnapshotPlanDigest snapshot))
                Left ModeSnapshotMissing{} -> Right Nothing
                Left (ModeStoreFailure failure) -> Left (AuthorityStoreFailure failure)
                Left failure -> Left (AuthorityMalformedBinding (modeErrorMessage failure))

validateLifecycleProfileEvidence ::
    RootScopeAuthority scope ->
    ModeWire ->
    ActiveProjectMode scope brokerGeneration ->
    UnboundRunLease scope brokerGeneration ->
    Either AuthorityError ()
validateLifecycleProfileEvidence root expectedMode (ActiveProjectMode activeMode activeProject activeStore activeEpoch) unbound
    | rootScopeProjectName root /= projectName = mismatch "root scope project"
    | activeProject /= projectName = mismatch "active mode project"
    | rootScopeStoreIdentity root /= storeIdentity =
        Left (AuthorityWrongStore storeIdentity (rootScopeStoreIdentity root))
    | activeStore /= storeIdentity = Left (AuthorityWrongStore storeIdentity activeStore)
    | rootScopeEpochWord root /= expectedEpoch = mismatch "root scope epoch"
    | brokerEpochWord activeEpoch /= expectedEpoch = mismatch "active mode epoch"
    | activeMode /= expectedMode = mismatch "active mode tag"
    | runIdentityMode (unboundRunLeaseIdentity unbound) /= expectedMode = mismatch "lease mode tag"
    | otherwise = Right ()
  where
    location = unboundRunLeaseLocation unbound
    projectName = leaseLocationProjectName location
    storeIdentity = leaseLocationStoreIdentity location
    expectedEpoch = brokerEpochWord (unboundRunLeaseEpoch unbound)
    mismatch subject =
        Left (AuthorityMalformedBinding (subject <> " does not match the lifecycle profile slot"))

data ProfileSlot
    = ProfileAvailable Word64 Word64
    | ProfileConsumed Word64 Word64

encodeProfileSlot :: ProfileSlot -> ByteString
encodeProfileSlot slot = case slot of
    ProfileAvailable epoch leaseVersion ->
        encodeFields ["available", showWord epoch, showWord leaseVersion]
    ProfileConsumed epoch leaseVersion ->
        encodeFields ["consumed", showWord epoch, showWord leaseVersion]

decodeProfileSlot :: ByteString -> Maybe ProfileSlot
decodeProfileSlot raw = case decodeFields raw of
    ["available", epoch, leaseVersion] ->
        ProfileAvailable <$> readWord epoch <*> readWord leaseVersion
    ["consumed", epoch, leaseVersion] ->
        ProfileConsumed <$> readWord epoch <*> readWord leaseVersion
    _ -> Nothing

-- Plan migration --------------------------------------------------------------------

{- | The stable key one migration is named by, for its whole life.

Everything a migration persists hangs off this key, and every later step reads
the key back rather than recomputing a digest from the current config. That is
what § EE means by "Both paths first load and verify the exact prospective
snapshot named by the durable @stableMigrationKey@, never a digest inferred from
current config": an operator who edits the config between the freeze and the
activation must not thereby change which candidate is activated.
-}
newtype StableMigrationKey = StableMigrationKey Text
    deriving (Eq, Ord)

instance Show StableMigrationKey where
    show (StableMigrationKey value) = "StableMigrationKey " <> show value

stableMigrationKeyText :: StableMigrationKey -> Text
stableMigrationKeyText (StableMigrationKey value) = value

{- | The pure, non-authorizing snapshot of a migration candidate.

It is deliberately /not/ a 'VerifiedPlanSnapshot': a candidate authorizes
nothing. No prepared operation, no lease binding, and no effect can be reached
from one — § EE's "prospective, frozen, and staged records authorize no effect".
It exists so the freeze has something exact to persist and the activation has
something exact to compare against.
-}
data ProspectivePlanSnapshot projectId newSpecDigest newPlanDigest
    = ProspectivePlanSnapshot StableMigrationKey Text Text Text ByteString

type role ProspectivePlanSnapshot nominal nominal nominal

instance Show (ProspectivePlanSnapshot projectId newSpecDigest newPlanDigest) where
    show (ProspectivePlanSnapshot key spec plan _ _) =
        "ProspectivePlanSnapshot " <> show key <> " " <> show spec <> " " <> show plan

prospectiveSnapshotKey ::
    ProspectivePlanSnapshot projectId newSpecDigest newPlanDigest -> StableMigrationKey
prospectiveSnapshotKey (ProspectivePlanSnapshot key _ _ _ _) = key

prospectiveSnapshotSpecDigest ::
    ProspectivePlanSnapshot projectId newSpecDigest newPlanDigest -> Text
prospectiveSnapshotSpecDigest (ProspectivePlanSnapshot _ spec _ _ _) = spec

prospectiveSnapshotPlanDigest ::
    ProspectivePlanSnapshot projectId newSpecDigest newPlanDigest -> Text
prospectiveSnapshotPlanDigest (ProspectivePlanSnapshot _ _ plan _ _) = plan

prospectiveSnapshotConfigDigest ::
    ProspectivePlanSnapshot projectId newSpecDigest newPlanDigest -> Text
prospectiveSnapshotConfigDigest (ProspectivePlanSnapshot _ _ _ config _) = config

prospectiveSnapshotCanonicalBytes ::
    ProspectivePlanSnapshot projectId newSpecDigest newPlanDigest -> ByteString
prospectiveSnapshotCanonicalBytes (ProspectivePlanSnapshot _ _ _ _ bytes) = bytes

{- | The migration profile: the sole route from a live Production @up@ to a
revision carry.

§ EE names 'withProjectUpMigrationProfile' as its sole producer, and every input
is revalidated rather than trusted:

* the root must be the exact Production @ProjectUp@ authority. A @down@ or
  @destroy@ root cannot migrate a revision;
* the mode lease must currently hold Production under the same broker
  generation;
* the old bound lease and the verified snapshot must name the same run and
  agree on both digests;
* the bound lease must carry the 'FreshBinding' origin. An existing or migrated
  lease cannot start another migration through this profile.

It carries no plan. § EE: "Compatible revision carry first uses the sole
'withProjectUpMigrationProfile' producer to revalidate ... without a new plan."
-}
data ProjectUpMigrationProfile projectId oldSpecDigest oldPlanDigest brokerGeneration
    = ProjectUpMigrationProfile
        (RunIdentity (Production projectId))
        LeaseLocation
        Text
        Text
        (BrokerEpoch brokerGeneration)
        (VerifiedPlanSnapshot (Production projectId) oldSpecDigest oldPlanDigest)

type role ProjectUpMigrationProfile nominal nominal nominal nominal

instance
    Show
        (ProjectUpMigrationProfile projectId oldSpecDigest oldPlanDigest brokerGeneration)
    where
    show (ProjectUpMigrationProfile run _ spec plan epoch _) =
        "ProjectUpMigrationProfile "
            <> show (runIdentityText run)
            <> " "
            <> show spec
            <> " "
            <> show plan
            <> " "
            <> show epoch

migrationProfileRun ::
    ProjectUpMigrationProfile projectId oldSpecDigest oldPlanDigest brokerGeneration -> Text
migrationProfileRun (ProjectUpMigrationProfile run _ _ _ _ _) = runIdentityText run

migrationProfileRunIdentity ::
    ProjectUpMigrationProfile projectId oldSpecDigest oldPlanDigest brokerGeneration ->
    RunIdentity (Production projectId)
migrationProfileRunIdentity (ProjectUpMigrationProfile run _ _ _ _ _) = run

migrationProfileLocation ::
    ProjectUpMigrationProfile projectId oldSpecDigest oldPlanDigest brokerGeneration ->
    LeaseLocation
migrationProfileLocation (ProjectUpMigrationProfile _ location _ _ _ _) = location

migrationProfileOldSpecDigest ::
    ProjectUpMigrationProfile projectId oldSpecDigest oldPlanDigest brokerGeneration -> Text
migrationProfileOldSpecDigest (ProjectUpMigrationProfile _ _ spec _ _ _) = spec

migrationProfileOldPlanDigest ::
    ProjectUpMigrationProfile projectId oldSpecDigest oldPlanDigest brokerGeneration -> Text
migrationProfileOldPlanDigest (ProjectUpMigrationProfile _ _ _ plan _ _) = plan

migrationProfileEpoch ::
    ProjectUpMigrationProfile projectId oldSpecDigest oldPlanDigest brokerGeneration -> Word64
migrationProfileEpoch (ProjectUpMigrationProfile _ _ _ _ epoch _) = brokerEpochWord epoch

migrationProfileBrokerEpoch ::
    ProjectUpMigrationProfile projectId oldSpecDigest oldPlanDigest brokerGeneration ->
    BrokerEpoch brokerGeneration
migrationProfileBrokerEpoch (ProjectUpMigrationProfile _ _ _ _ epoch _) = epoch

migrationProfileSnapshot ::
    ProjectUpMigrationProfile projectId oldSpecDigest oldPlanDigest brokerGeneration ->
    VerifiedPlanSnapshot (Production projectId) oldSpecDigest oldPlanDigest
migrationProfileSnapshot (ProjectUpMigrationProfile _ _ _ _ _ snapshot) = snapshot

-- | Mint the migration profile, or refuse. See 'ProjectUpMigrationProfile'.
withProjectUpMigrationProfile ::
    RootInvocationAuthority (Production projectId) brokerGeneration VerbUp ->
    ProjectModeLease projectId ProductionMode brokerGeneration ->
    BoundRunLease (Production projectId) oldSpecDigest oldPlanDigest brokerGeneration ->
    VerifiedPlanSnapshot (Production projectId) oldSpecDigest oldPlanDigest ->
    Either
        ModeError
        (ProjectUpMigrationProfile projectId oldSpecDigest oldPlanDigest brokerGeneration)
withProjectUpMigrationProfile root modeLease bound snapshot
    | brokerEpochWord (rootAuthorityEpoch root)
        /= brokerEpochWord (projectModeLeaseEpoch modeLease) =
        Left
            ( ModeEpochMismatch
                (brokerEpochWord (projectModeLeaseEpoch modeLease))
                (brokerEpochWord (rootAuthorityEpoch root))
            )
    | run /= planSnapshotRunKey snapshot =
        Left
            ( ModeSnapshotMismatch
                (runKeyText run)
                (planSnapshotRunText snapshot)
            )
    | bindingOrigin /= FreshBinding =
        Left
            ( ModeSnapshotMismatch
                "fresh lease binding"
                "recovered or migrated lease binding"
            )
    | boundRunLeaseSpecDigest bound /= planSnapshotSpecDigest snapshot =
        Left
            ( ModeSnapshotMismatch
                (boundRunLeaseSpecDigest bound)
                (planSnapshotSpecDigest snapshot)
            )
    | boundRunLeasePlanDigest bound /= planSnapshotPlanDigest snapshot =
        Left
            ( ModeSnapshotMismatch
                (boundRunLeasePlanDigest bound)
                (planSnapshotPlanDigest snapshot)
            )
    | otherwise =
        Right
            ( ProjectUpMigrationProfile
                (boundRunLeaseIdentity bound)
                location
                (planSnapshotSpecDigest snapshot)
                (planSnapshotPlanDigest snapshot)
                (rootAuthorityEpoch root)
                snapshot
            )
  where
    BoundRunLease _ location _ _ _ _ bindingOrigin = bound
    run = runIdentityKey (boundRunLeaseIdentity bound)

{- | Compare the candidate's canonical plan with the exact existing revision.
A same-plan invocation never writes a prospective record.
-}
recoveredProjectUpCandidateDiffers ::
    RecoveredProductionLifecycleProfile projectId oldSpecDigest oldPlanDigest oldPlanId brokerGeneration ->
    ValidatedConfig (Production projectId) newSpecDigest configId (cfg (Production projectId)) ->
    NonEmpty (PlanDraft (Production projectId) newSpecDigest (cfg (Production projectId))) ->
    Either ModeError Bool
recoveredProjectUpCandidateDiffers
    (RecoveredProductionLifecycleProfile _ project store _ _ oldPlan _ _ epoch revision)
    config
    drafts
        | revision /= NormalRevision = Left (ModeWrongRecoveryScope "normal revision" (openRevisionKindName revision))
        | otherwise =
            either (Left . ModeInvalidIdentity . Text.pack . show) Right $
                withProspectiveProjectPlanKernel "production" (brokerEpochWord epoch) project store config drafts $
                    \candidate _ _ -> not (projectPlanMatchesRecordedDigestKernel oldPlan candidate)

{- | A previously verified active Production revision can originate one migration
under the same allocated root. Leave the protected entry before running the
activated candidate.
-}
withActivatedRecoveredProductionMigration ::
    forall projectId oldSpecDigest oldPlanDigest oldPlanId brokerGeneration newSpecDigest configDigest configId cfg result.
    InstalledProjectIdentity projectId ->
    RecoveredProductionLifecycleProfile projectId oldSpecDigest oldPlanDigest oldPlanId brokerGeneration ->
    BoundRunLease (Production projectId) oldSpecDigest oldPlanDigest brokerGeneration ->
    VerifiedPlanSnapshot (Production projectId) oldSpecDigest oldPlanDigest ->
    ProjectCodec (Production projectId) newSpecDigest cfg ->
    VerifiedConfigWire (Production projectId) configDigest configId ->
    ValidatedConfig (Production projectId) newSpecDigest configId (cfg (Production projectId)) ->
    NonEmpty (PlanDraft (Production projectId) newSpecDigest (cfg (Production projectId))) ->
    ( forall newPlanDigest newPlanId.
      VerifiedPlanSnapshot (Production projectId) newSpecDigest newPlanDigest ->
      BoundPlanSnapshot (Production projectId) newSpecDigest newPlanDigest newPlanId ->
      PlanDigestBinding (Production projectId) newSpecDigest newPlanDigest newPlanId ->
      BoundRunLease (Production projectId) newSpecDigest newPlanDigest brokerGeneration ->
      CurrentBrokerSessionAdmission (Production projectId) newPlanDigest brokerGeneration ->
      ProjectPlan (Production projectId) newSpecDigest newPlanId configId cfg ->
      IO result
    ) ->
    IO (Either ModeError result)
withActivatedRecoveredProductionMigration project recovered oldBound snapshot codec wire config drafts use =
    case profile of
        Left failure -> pure (Left failure)
        Right proved -> do
            staged <- runProtected (leaseLocationStore location) $ \session ->
                withModeResult (fmap (either (Left . ModeAuthorityFailure) Right) (validateAllocatedBrokerEpochKernel session epoch)) $ \() ->
                    withModeResult (pure (resourceMembershipSnapshot session snapshot)) $ \canonical ->
                        withModeResult (productionSnapshotChildPlans session (brokerEpochWord epoch) snapshot canonical) $ \children ->
                            withModeResult (preflightMigrationSourcePlans session (nub (sourcePlan : Map.elems children))) $ \() ->
                                withProspectiveMigrationPlan session project proved oldBound codec wire config drafts $ \plan binding candidate ->
                                    withModeResult (pure (compatibleMigrationCandidate snapshot plan)) $ \() ->
                                        withModeResult (withPlanMigration session project proved candidate) $ \frozen ->
                                            withModeResult (commitMigrationActivation session project frozen epoch) $ \(bound, committed) ->
                                                withCompletedMigrationRecovery session project bound $ \_ barrier verified _ resources ->
                                                    if (migrationBarrierKey committed, migrationBarrierRecordSetDigest committed)
                                                        /= (migrationBarrierKey barrier, migrationBarrierRecordSetDigest barrier)
                                                        then pure (Left (ModeSnapshotMismatch "the new migration barrier" "a different retained barrier"))
                                                        else withModeResult (activateMigratedPlan session barrier bound epoch plan binding resources) $ \admitted -> do
                                                            let local = mintBoundPlanSnapshotKernel (projectPlanIndexedSnapshotKernel plan) binding
                                                            pure (Right (use verified local binding (activatedMigrationLease bound) admitted plan))
            either (pure . Left) (fmap Right) staged
  where
    RecoveredProductionLifecycleProfile run name store revision spec sourcePlan configDigest bytes epoch kind = recovered
    BoundRunLease _ location _ _ boundEpoch _ bindingOrigin = oldBound
    coordinates = (name, store, spec, sourcePlan, runIdentityText run, brokerEpochWord epoch)
    boundCoordinates =
        ( leaseLocationProjectName location
        , leaseLocationStoreIdentity location
        , boundRunLeaseSpecDigest oldBound
        , boundRunLeasePlanDigest oldBound
        , boundRunLeaseRunText oldBound
        , brokerEpochWord boundEpoch
        )
    snapshotCoordinates =
        ( planSnapshotProjectName snapshot
        , planSnapshotStoreIdentity snapshot
        , planSnapshotSpecDigest snapshot
        , planSnapshotPlanDigest snapshot
        , planSnapshotRunText snapshot
        , brokerEpochWord epoch
        )
    profile
        | installedProjectName project /= name || coordinates /= boundCoordinates || coordinates /= snapshotCoordinates =
            Left (ModeSnapshotMismatch "the recovered Production origin" "different mode, store, broker, or bound snapshot")
        | bindingOrigin /= ExistingBinding || kind /= NormalRevision =
            Left (ModeWrongRecoveryScope "normal existing Production revision" (openRevisionKindName kind))
        | (planSnapshotRevision snapshot, planSnapshotConfigDigest snapshot, planSnapshotCanonicalBytes snapshot)
            /= (revision, Just configDigest, Just bytes) =
            Left (ModeSnapshotMismatch "the exact recovered source snapshot" "different revision, configuration, or bytes")
        | otherwise = Right (ProjectUpMigrationProfile run location spec sourcePlan epoch snapshot)

{- | Open an interrupted Production migration before the ordinary bound
snapshot opener. The protected entry performs the durable transition and
leaves before the admitted candidate can execute.
-}
withResumedProductionMigrationUp ::
    forall projectId specDigest configDigest configId cfg result.
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    ProjectCodec (Production projectId) specDigest cfg ->
    VerifiedConfigWire (Production projectId) configDigest configId ->
    ValidatedConfig (Production projectId) specDigest configId (cfg (Production projectId)) ->
    Either ModeError (NonEmpty (PlanDraft (Production projectId) specDigest (cfg (Production projectId)))) ->
    ( forall brokerGeneration planDigest planId.
      RootInvocationAuthority (Production projectId) brokerGeneration VerbUp ->
      BoundRunLease (Production projectId) specDigest planDigest brokerGeneration ->
      VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
      BoundPlanSnapshot (Production projectId) specDigest planDigest planId ->
      PlanDigestBinding (Production projectId) specDigest planDigest planId ->
      ProjectPlan (Production projectId) specDigest planId configId cfg ->
      IO result
    ) ->
    IO (Either ModeError (Maybe result))
withResumedProductionMigrationUp store project codec wire config candidateDrafts use =
    case makeLeaseLocation store project productionRunKey of
        Left failure -> pure (Left failure)
        Right location -> do
            opened <- runProtected store $ \session ->
                withOrdinaryProjectAdmission session project $
                    withModeResult (readRetiredProductionMigration session project location) $ \retired ->
                        case retired of
                            Just _ -> pure (Right Nothing)
                            Nothing -> withModeResult (readOpenRevisionKindForKey session project productionRunKey) $ \revision ->
                                case revision of
                                    NormalRevision -> pure (Right Nothing)
                                    IncompleteMigration key ->
                                        withModeResult (pure candidateDrafts) $ \drafts ->
                                            withModeResult (readInvocationDispositionAt session (leaseLocationInvocationKey location)) $ \disposition ->
                                                if isOpen disposition
                                                    then fmap (fmap Just) (resumeIncomplete session location key drafts)
                                                    else refuseInvocation
                                    CompletedMigration key ->
                                        withModeResult (pure candidateDrafts) $ \drafts ->
                                            withModeResult (readInvocationDispositionAt session (leaseLocationInvocationKey location)) $ \disposition ->
                                                if isOpen disposition
                                                    then withModeResult (readExistingProductionModeEpochAt session project) $ \generation ->
                                                        withRecordedEpoch session project generation $ \epoch ->
                                                            fmap (fmap Just) $
                                                                withRecoveryRoot session epoch $ \root ->
                                                                    resumeCompleted session root epoch drafts location key
                                                    else refuseInvocation
            either (pure . Left) (fmap Right . sequenceA) opened
  where
    productionRun = ProductionRunIdentity productionRunKey
    checkedSpec = projectCodecSpecDigest codec
    isOpen InvocationOpen = True
    isOpen _ = False
    refuseInvocation = pure (Left (ModeWrongRecoveryScope "open Production migration" "terminal invocation"))

    withRecoveryRoot ::
        ProtectedSession session ->
        BrokerEpoch brokerGeneration ->
        (RootInvocationAuthority (Production projectId) brokerGeneration VerbUp -> IO (Either ModeError value)) ->
        IO (Either ModeError value)
    withRecoveryRoot session epoch resume =
        withModeResult (readExistingProductionModeEpochAt session project) $ \generation ->
            if generation /= brokerEpochWord epoch
                then pure (Left (ModeEpochMismatch generation (brokerEpochWord epoch)))
                else withModeResult (fmap (either (Left . ModeAuthorityFailure) Right) (verifyOsPrincipal session)) $ \principal ->
                    withExistingVerifiedRoot ProductionRootScope session project principal epoch ProjectUp resume

    resumeIncomplete ::
        ProtectedSession session ->
        LeaseLocation ->
        Text ->
        NonEmpty (PlanDraft (Production projectId) specDigest (cfg (Production projectId))) ->
        IO (Either ModeError (IO result))
    resumeIncomplete session location retainedKey drafts = do
        observed <- readProtectedRecord session (leaseLocationLeaseKey location)
        case observed of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right Nothing -> pure (Left (ModeLeaseMissing (runIdentityText productionRun)))
            Right (Just record) -> case decodeLease (protectedRecordBytes record) of
                Just LeaseFrozen{} ->
                    withDurableFrozenMigration store session project productionRun $ \frozen epoch ->
                        withRecoveryRoot session epoch $ \root ->
                            resumeFrozen session root epoch drafts frozen
                Just (LeaseBound generation oldSpec oldPlan) ->
                    withRecordedEpoch session project generation $ \epoch ->
                        withRecoveryRoot session epoch $ \root ->
                            verifyPlanSnapshotInSession
                                session
                                (leaseLocationSnapshotKey location)
                                productionRun
                                (installedProjectName project)
                                (leaseLocationStoreIdentity location)
                                $ \source ->
                                    if (planSnapshotSpecDigest source, planSnapshotPlanDigest source) /= (oldSpec, oldPlan)
                                        then pure (Left (ModeSnapshotMismatch "the pre-freeze source revision" "different bound snapshot"))
                                        else do
                                            let profile = ProjectUpMigrationProfile productionRun location oldSpec oldPlan epoch source
                                            resumeStaged session root epoch profile source retainedKey drafts
                Just other -> pure (Left (ModeLeaseNotBindable (runIdentityText productionRun) (leaseStateName other)))
                Nothing -> pure (Left (ModeMalformedRecord (recordKeyText (leaseLocationLeaseKey location))))

    -- Read the already named candidate before re-entering the freeze. An edited
    -- configuration must not allocate a prospective row for a different key.
    resumeStaged ::
        ProtectedSession session ->
        RootInvocationAuthority (Production projectId) brokerGeneration VerbUp ->
        BrokerEpoch brokerGeneration ->
        ProjectUpMigrationProfile projectId oldSpec oldPlan brokerGeneration ->
        VerifiedPlanSnapshot (Production projectId) oldSpec oldPlan ->
        Text ->
        NonEmpty (PlanDraft (Production projectId) specDigest (cfg (Production projectId))) ->
        IO (Either ModeError (IO result))
    resumeStaged session root epoch profile source retainedKey drafts =
        case withProspectiveProjectPlanKernel
            "production"
            (brokerEpochWord epoch)
            (installedProjectName project)
            (rootAuthorityStoreIdentity root)
            config
            drafts
            verify of
            Left failure -> pure (Left (ModeInvalidIdentity (Text.pack (show failure))))
            Right action -> action
      where
        verify ::
            forall candidatePlanDigest candidatePlanId.
            ProjectPlan (Production projectId) specDigest candidatePlanId configId cfg ->
            PlanDigestBinding (Production projectId) specDigest candidatePlanDigest candidatePlanId ->
            CanonicalPlanSnapshot ->
            IO (Either ModeError (IO result))
        verify candidate _ snapshot = do
            let spec = canonicalPlanSnapshotSpecDigest snapshot
                plan = canonicalPlanSnapshotDigest snapshot
                configDigest = canonicalPlanSnapshotConfigDigest snapshot
                bytes = canonicalPlanSnapshotBytes snapshot
                key = stableMigrationKeyFor profile plan
            if stableMigrationKeyText key /= retainedKey
                then pure (Left (ModeSnapshotMismatch retainedKey (stableMigrationKeyText key)))
                else
                    if checkedSpec /= spec || verifiedConfigDigest wire /= configDigest
                        then pure (Left (ModeSnapshotMismatch "the pre-freeze candidate configuration" "different specification or configuration"))
                        else withModeResult (readProspectiveSnapshot session project key) $ \stored ->
                            if stored /= (spec, plan, configDigest, bytes)
                                then pure (Left (ModeSnapshotMismatch "the exact pre-freeze candidate" "different retained bytes"))
                                else withModeResult (pure (compatibleMigrationCandidate source candidate)) $ \() ->
                                    withModeResult (withPlanMigration session project profile (ProspectivePlanSnapshot key spec plan configDigest bytes)) $
                                        resumeFrozen session root epoch drafts

    resumeFrozen ::
        ProtectedSession session ->
        RootInvocationAuthority (Production projectId) brokerGeneration VerbUp ->
        BrokerEpoch brokerGeneration ->
        NonEmpty (PlanDraft (Production projectId) specDigest (cfg (Production projectId))) ->
        FrozenMigrationRunLease projectId oldSpec oldPlan retainedSpec newPlan brokerGeneration ->
        IO (Either ModeError (IO result))
    resumeFrozen session root epoch drafts (FrozenMigrationRunLease run location key digest oldSpec oldPlan spec plan generation)
        | checkedSpec /= spec = pure (Left (ModeSnapshotMismatch spec checkedSpec))
        | otherwise =
            withRecoveredMigrationPlanSnapshot session project frozen codec wire config drafts $ \candidate binding ->
                withModeResult (commitMigrationActivation session project frozen epoch) $ \(candidateLease, _) ->
                    withCompletedMigrationRecovery session project candidateLease $ \_ barrier verified _ resources ->
                        activate session root epoch candidateLease verified candidate binding barrier resources
      where
        frozen = FrozenMigrationRunLease run location key digest oldSpec oldPlan spec plan generation

    resumeCompleted ::
        ProtectedSession session ->
        RootInvocationAuthority (Production projectId) brokerGeneration VerbUp ->
        BrokerEpoch brokerGeneration ->
        NonEmpty (PlanDraft (Production projectId) specDigest (cfg (Production projectId))) ->
        LeaseLocation ->
        Text ->
        IO (Either ModeError (IO result))
    resumeCompleted session root epoch drafts location key = do
        observed <- readProtectedRecord session (leaseLocationLeaseKey location)
        case observed of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right Nothing -> pure (Left (ModeLeaseMissing (runIdentityText productionRun)))
            Right (Just record) -> case decodeLease (protectedRecordBytes record) of
                Just (LeaseMigrated generation retained _ _ _ spec plan)
                    | retained /= key -> pure (Left (ModeSnapshotMismatch key retained))
                    | generation /= brokerEpochWord epoch -> pure (Left (ModeEpochMismatch generation (brokerEpochWord epoch)))
                    | spec /= checkedSpec -> pure (Left (ModeSnapshotMismatch spec checkedSpec))
                    | otherwise -> do
                        let bound = BoundRunLease productionRun location spec plan epoch (protectedRecordVersion record) MigratedBinding
                        withCompletedMigrationRecovery session project bound $ \profile barrier verified _ resources ->
                            withCompletedMigrationPlan session project profile bound codec wire config drafts $ \_ candidate binding ->
                                activate session root epoch bound verified candidate binding barrier resources
                _ -> pure (Left (ModeMalformedRecord (recordKeyText (leaseLocationLeaseKey location))))

    activate ::
        ProtectedSession session ->
        RootInvocationAuthority (Production projectId) brokerGeneration VerbUp ->
        BrokerEpoch brokerGeneration ->
        BoundRunLease (Production projectId) specDigest planDigest brokerGeneration ->
        VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
        ProjectPlan (Production projectId) specDigest planId configId cfg ->
        PlanDigestBinding (Production projectId) specDigest planDigest planId ->
        PlanMigrationBarrier projectId oldPlanDigest planDigest ->
        RehydratedResourceSet (Production projectId) oldPlanId brokerGeneration ->
        IO (Either ModeError (IO result))
    activate session root epoch bound verified candidate binding barrier resources =
        withModeResult (activateMigratedPlan session barrier bound epoch candidate binding resources) $ \admitted ->
            if admissionPlanDigest admitted /= boundRunLeasePlanDigest bound
                || admissionBrokerGeneration admitted /= brokerEpochWord epoch
                then pure (Left (ModeSnapshotMismatch "the activated migration admission" "another broker or candidate"))
                else do
                    let local = mintBoundPlanSnapshotKernel (projectPlanIndexedSnapshotKernel candidate) binding
                    pure (Right (use root (activatedMigrationLease bound) verified local binding candidate))

{- | The exact pending reverse intent is rechecked before the project key
can sign one Production resource batch.
-}
type role ProductionMigrationReverseSigning nominal nominal nominal

newtype ProductionMigrationReverseSigning projectId brokerGeneration verb = ProductionMigrationReverseSigning
    { withProductionMigrationReverseSigning ::
        forall signed.
        (ProductionMigrationHandoffScope projectId brokerGeneration verb -> IO signed) ->
        IO (Either Text signed)
    }

{- | Check the reported frame and native reverse adapters against the retained plan
before the reverse entry prepares any operation.
-}
validateProductionMigrationReverseRoute :: ProjectVerb verb -> Maybe Text -> CanonicalPlanSnapshot -> Either ModeError ()
validateProductionMigrationReverseRoute verb reportedFrame snapshot = do
    frames <- either (Left . ModeMalformedRecord) Right (canonicalPlanRecoveryFramesKernel snapshot)
    retainedRoot <- case frames of
        (rootFrame, _, _, _) : _
            | maybe True (== rootFrame) reportedFrame -> Right rootFrame
        _ -> Left (ModeWrongRecoveryScope "the recorded root frame" "another execution frame")
    members <- either (Left . ModeMalformedRecord) Right (canonicalPlanResourceMembersKernel snapshot)
    group <- either (Left . ModeMalformedRecord) Right (nativeProviderRecoveryGroupKernel snapshot)
    let native = maybe [] (\(frame, companions) -> map (\operation -> (frame, operation)) ("core:deploy-vm" : companions)) group
    mapM_ (requireAdapter retainedRoot frames) (filter (`notElem` native) members)
  where
    requireAdapter retainedRoot frames (frame, operation) =
        case [(adapter, revision) | (owner, current : _, adapter, revision) <- frames, owner == frame, current == operation] of
            [("core-managed", 1)] | operation == "core:deploy-kind" -> Right ()
            [("project-managed", 1)]
                | operation == "core:deploy-vm"
                , frame == retainedRoot || projectVerbName verb == "destroy" ->
                    Right ()
                -- Only a child recovery batch holds a registry adapter.
                | operation == "project:deploy-registry"
                , frame /= retainedRoot ->
                    Right ()
            _ -> Left (ModeOwnershipUnresolved "production" "the retained migration requires an unrecognized reverse adapter")

{- | Resolve the migration barrier for a reverse invocation using its exact
persisted snapshots. The canonical root is checked before changing the lease
or admitting sessions. The caller still owns reverse execution.
-}
withPreparedProductionMigrationReverse ::
    forall projectId verb result.
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    ProjectVerb verb ->
    FilePath ->
    (CanonicalPlanSnapshot -> Either ModeError ()) ->
    IO result ->
    ( forall brokerGeneration specDigest planDigest sourceSpecDigest sourcePlanDigest sourcePlanId.
      RootInvocationAuthority (Production projectId) brokerGeneration verb ->
      BoundRunLease (Production projectId) specDigest planDigest brokerGeneration ->
      VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
      CurrentBrokerSessionAdmission (Production projectId) planDigest brokerGeneration ->
      VerifiedPlanSnapshot (Production projectId) sourceSpecDigest sourcePlanDigest ->
      RehydratedResourceSet (Production projectId) sourcePlanId brokerGeneration ->
      ProductionMigrationReverseSigning projectId brokerGeneration verb ->
      (RecoveredForestSettled (Production projectId) sourcePlanId brokerGeneration -> IO (Either ModeError ())) ->
      IO result
    ) ->
    IO (Either ModeError (Maybe result))
withPreparedProductionMigrationReverse store project verb rootPath checkAdapters whenSettled use =
    case verb of
        ProjectUp -> pure (Left (ModeWrongRecoveryScope "down-or-destroy" "up"))
        _ -> case makeLeaseLocation store project productionRunKey of
            Left failure -> pure (Left failure)
            Right location -> do
                prepared <- runProtected store $ \session ->
                    withModeResult (readSavedIntent session) $ \saved ->
                        withModeResult (readOpenRevisionKindForKey session project productionRunKey) $ \revision ->
                            case (saved, revision) of
                                (Nothing, NormalRevision) -> pure (Right Nothing)
                                (Nothing, _) ->
                                    withOrdinaryProjectAdmission session project (replayOpen session location revision)
                                (Just prior, _) | followsDown prior ->
                                    withModeResult (validateTerminal session location prior revision) $ \() ->
                                        let renewed = prior{migrationReversePhase = MigrationReversePending, migrationReverseVerb = "destroy"}
                                         in case revision of
                                                NormalRevision -> fmap (fmap Just) (resumeCanceled session location renewed)
                                                _ -> replayOpen session location revision
                                (Just prior, _)
                                    | migrationReversePhase prior == MigrationReverseSettled ->
                                        fmap (fmap (const (Just whenSettled))) (validateTerminal session location prior revision)
                                (Just prior, NormalRevision)
                                    | migrationReverseOrigin prior == InterruptedBeforeActivation ->
                                        fmap (fmap Just) (resumeCanceled session location prior)
                                (Just prior, IncompleteMigration key)
                                    | migrationReverseOrigin prior == InterruptedBeforeActivation && migrationReverseKey prior == key ->
                                        replayOpen session location revision
                                (Just prior, CompletedMigration key)
                                    | migrationReverseOrigin prior == InterruptedAfterActivation && migrationReverseKey prior == key ->
                                        replayOpen session location revision
                                _ -> pure (Left (ModeSnapshotMismatch "migration reverse revision" "different retained origin"))
                either (pure . Left) (fmap Right . sequenceA) prepared
  where
    productionRun = ProductionRunIdentity productionRunKey

    readSavedIntent :: ProtectedSession session -> IO (Either ModeError (Maybe MigrationReverseIntent))
    readSavedIntent session =
        withRecordKey (reverseRootIntentKey project) $ \key -> do
            observed <- readProtectedRecord session key
            pure $ case observed of
                Left failure -> Left (ModeStoreFailure failure)
                Right (Just record) | Just saved <- decodeMigrationReverseIntent record -> do
                    requireProductionBinding "migration reverse project" (installedProjectName project) (migrationReverseProject saved)
                    requireProductionBinding "migration reverse store" (protectedStoreIdentityText (sessionStoreIdentity session)) (migrationReverseStore saved)
                    if followsDown saved
                        then Right ()
                        else requireProductionBinding "migration reverse verb" (projectVerbName verb) (migrationReverseVerb saved)
                    Right (Just saved)
                Right _ -> Right Nothing

    followsDown prior =
        migrationReversePhase prior == MigrationReverseSettled
            && migrationReverseVerb prior == "down"
            && projectVerbName verb == "destroy"

    replayOpen :: ProtectedSession session -> LeaseLocation -> OpenRevisionKind -> IO (Either ModeError (Maybe (IO result)))
    replayOpen session location revision =
        withModeResult (readInvocationDispositionAt session (leaseLocationInvocationKey location)) $ \disposition ->
            case disposition of
                InvocationOpen -> fmap (fmap Just) (replay session location revision)
                _ -> pure (Left (ModeWrongRecoveryScope "open Production migration" "terminal invocation"))

    resumeCanceled :: ProtectedSession session -> LeaseLocation -> MigrationReverseIntent -> IO (Either ModeError (IO result))
    resumeCanceled session location prior =
        withRecordedEpoch session project (migrationReverseBroker prior) $ \epoch ->
            withReverseRoot session epoch $ \root ->
                withExistingProductionBoundSnapshotAt session location epoch $ \bound verified canonical disposition ->
                    if canonicalPlanSnapshotRoot canonical /= rootPath
                        || boundRunLeasePlanDigest bound /= migrationReverseSource prior
                        || disposition /= InvocationOpen
                        then pure (Left (ModeSnapshotMismatch "the restored migration reverse" "different bound root or revision"))
                        else withModeResult (pure (checkAdapters canonical)) $ \() ->
                            withModeResult (replayMigrationSourceReleases session epoch verified canonical prior) $ \() ->
                                withVerifiedSource session epoch verified $ \resources ->
                                    withModeResult (pure (verifyMigrationReverseResources prior resources)) $ \() ->
                                        withModeResult (reserveMigrationReverseIntent session project prior) $ \() ->
                                            withModeResult (settleAndAdmit session epoch (migrationReverseSource prior)) $ \admitted ->
                                                deliverPrepared root bound verified admitted verified resources prior

    validateTerminal :: ProtectedSession session -> LeaseLocation -> MigrationReverseIntent -> OpenRevisionKind -> IO (Either ModeError ())
    validateTerminal session location prior revision =
        withModeResult (terminalPlan session location prior revision) $ \plan -> do
            current <- currentModeWithEpoch session project
            lease <- readProtectedRecord session (leaseLocationLeaseKey location)
            projectState <- readProjectJournalState session plan
            pure $ do
                mode <- current
                retained <- either (Left . ModeStoreFailure) Right lease >>= maybe (Left (ModeLeaseMissing "migration reverse")) Right
                state <- either (Left . ModeSessionFailure) Right projectState
                let generation = migrationReverseBroker prior
                    openLease = case (migrationReverseOrigin prior, decodeLease (protectedRecordBytes retained)) of
                        (InterruptedBeforeActivation, Just (LeaseBound epoch _ observed)) -> epoch == generation && observed == plan
                        (InterruptedAfterActivation, Just (LeaseMigrated epoch key digest _ source _ observed)) ->
                            (epoch, key, digest, source, observed) == (generation, migrationReverseKey prior, migrationReverseResourceSet prior, migrationReverseSource prior, plan)
                        _ -> False
                case migrationReverseVerb prior of
                    "down" | mode == Just (WireProduction, generation) && openLease -> Right ()
                    "destroy"
                        | isNothing mode
                            && state == ClosedProject
                            && decodeLease (protectedRecordBytes retained) == Just (LeaseClosed generation) ->
                            Right ()
                    _ -> Left (ModeSnapshotMismatch "settled migration reverse" "different terminal lease, mode, or journal")

    terminalPlan :: ProtectedSession session -> LeaseLocation -> MigrationReverseIntent -> OpenRevisionKind -> IO (Either ModeError Text)
    terminalPlan session location prior revision =
        verifyPlanSnapshotInSession
            session
            (leaseLocationSnapshotKey location)
            productionRun
            (installedProjectName project)
            (leaseLocationStoreIdentity location)
            $ \source ->
                withModeResult (pure (checkReverseSnapshot (planSnapshotSpecDigest source) (migrationReverseSource prior) source)) $ \_ ->
                    case (migrationReverseOrigin prior, revision) of
                        (InterruptedBeforeActivation, NormalRevision) -> pure (Right (migrationReverseSource prior))
                        (InterruptedAfterActivation, CompletedMigration key) | key == migrationReverseKey prior ->
                            withModeResult (readProspectiveSnapshot session project (StableMigrationKey key)) $ \(spec, plan, config, bytes) ->
                                withModeResult (pure (either (Left . ModeMalformedRecord) Right (admitPersistedCanonicalPlanSnapshotKernel spec plan (Just config) (Just bytes)))) $ \canonical ->
                                    if canonicalPlanSnapshotRoot canonical == rootPath && plan == migrationReverseCandidate prior
                                        then pure (Right plan)
                                        else pure (Left (ModeSnapshotMismatch "settled migration candidate" "different archived root or revision"))
                        _ -> pure (Left (ModeSnapshotMismatch "settled migration revision" "different recorded origin"))

    replay :: ProtectedSession session -> LeaseLocation -> OpenRevisionKind -> IO (Either ModeError (IO result))
    replay session location revision = case revision of
        IncompleteMigration key -> do
            observed <- readProtectedRecord session (leaseLocationLeaseKey location)
            case observed of
                Left failure -> pure (Left (ModeStoreFailure failure))
                Right Nothing -> pure (Left (ModeLeaseMissing (runIdentityText productionRun)))
                Right (Just record) -> case decodeLease (protectedRecordBytes record) of
                    Just LeaseFrozen{} ->
                        withDurableFrozenMigrationWhileAdmitted store session project productionRun $ \frozen epoch ->
                            withReverseRoot session epoch $ \root ->
                                resolveFrozen session location root epoch frozen
                    Just (LeaseBound generation oldSpec oldPlan) ->
                        withRecordedEpoch session project generation $ \epoch ->
                            withReverseRoot session epoch $ \root ->
                                resolveStaged session location root epoch record oldSpec oldPlan key
                    Just other -> pure (Left (ModeLeaseNotBindable (runIdentityText productionRun) (leaseStateName other)))
                    Nothing -> pure (Left (ModeMalformedRecord (recordKeyText (leaseLocationLeaseKey location))))
        CompletedMigration key ->
            withModeResult (readExistingProductionModeEpochAt session project) $ \generation ->
                withRecordedEpoch session project generation $ \epoch ->
                    withReverseRoot session epoch $ \root ->
                        resolveCompleted session location root epoch key
        NormalRevision -> pure (Left (ModeWrongRecoveryScope "interrupted migration" "normal revision"))

    withReverseRoot ::
        ProtectedSession session ->
        BrokerEpoch brokerGeneration ->
        (RootInvocationAuthority (Production projectId) brokerGeneration verb -> IO (Either ModeError value)) ->
        IO (Either ModeError value)
    withReverseRoot session epoch resume =
        withModeResult (readExistingProductionModeEpochAt session project) $ \current ->
            if current /= brokerEpochWord epoch
                then pure (Left (ModeEpochMismatch current (brokerEpochWord epoch)))
                else withModeResult (fmap (either (Left . ModeAuthorityFailure) Right) (verifyOsPrincipal session)) $ \principal ->
                    withExistingVerifiedRoot ProductionRootScope session project principal epoch verb resume

    resolveStaged ::
        ProtectedSession session ->
        LeaseLocation ->
        RootInvocationAuthority (Production projectId) brokerGeneration verb ->
        BrokerEpoch brokerGeneration ->
        ProtectedRecord ->
        Text ->
        Text ->
        Text ->
        IO (Either ModeError (IO result))
    resolveStaged session location root epoch record oldSpec oldPlan retainedKey =
        verifyPlanSnapshotInSession
            session
            (leaseLocationSnapshotKey location)
            productionRun
            (installedProjectName project)
            (leaseLocationStoreIdentity location)
            $ \verified ->
                withModeResult (pure (checkReverseSnapshot oldSpec oldPlan verified >>= checkAdapters)) $ \() ->
                    withModeResult (readProspectiveSnapshot session project (StableMigrationKey retainedKey)) $ \(_, candidatePlan, _, _) ->
                        let profile = ProjectUpMigrationProfile productionRun location oldSpec oldPlan epoch verified
                         in if retainedKey /= stableMigrationKeyText (stableMigrationKeyFor profile candidatePlan)
                                then pure (Left (ModeSnapshotMismatch "the pre-freeze migration key" "a different retained candidate"))
                                else withVerifiedSource session epoch verified $ \resources ->
                                    withModeResult (chooseIntent session root InterruptedBeforeActivation retainedKey oldPlan candidatePlan resources) $ \intent ->
                                        withModeResult (reserveMigrationReverseIntent session project intent) $ \() ->
                                            withModeResult (writeOpenRevisionMigrationAt session project productionRunKey NormalRevision) $ \() ->
                                                withModeResult (settleAndAdmit session epoch oldPlan) $ \admitted ->
                                                    let bound = BoundRunLease productionRun location oldSpec oldPlan epoch (protectedRecordVersion record) ExistingBinding
                                                     in deliverPrepared root bound verified admitted verified resources intent

    resolveFrozen ::
        ProtectedSession session ->
        LeaseLocation ->
        RootInvocationAuthority (Production projectId) brokerGeneration verb ->
        BrokerEpoch brokerGeneration ->
        FrozenMigrationRunLease projectId oldSpec oldPlan newSpec newPlan brokerGeneration ->
        IO (Either ModeError (IO result))
    resolveFrozen session location root epoch frozen@(FrozenMigrationRunLease _ _ key _ oldSpec oldPlan _ candidatePlan _) =
        verifyPlanSnapshotInSession
            session
            (leaseLocationSnapshotKey location)
            productionRun
            (installedProjectName project)
            (leaseLocationStoreIdentity location)
            $ \observed ->
                withModeResult (pure (checkReverseSnapshot oldSpec oldPlan observed >>= checkAdapters)) $ \() ->
                    withVerifiedSource session epoch observed $ \resources ->
                        withModeResult (chooseIntent session root InterruptedBeforeActivation (stableMigrationKeyText key) oldPlan candidatePlan resources) $ \intent ->
                            withModeResult (reserveMigrationReverseIntent session project intent) $ \() ->
                                withModeResult (cancelIncompleteMigrationUsing id verb epoch session project frozen) $ \bound ->
                                    withModeResult (settleAndAdmit session epoch oldPlan) $ \admitted ->
                                        let verified = reindexVerifiedSnapshotForBound bound observed
                                         in deliverPrepared root bound verified admitted observed resources intent

    resolveCompleted ::
        ProtectedSession session ->
        LeaseLocation ->
        RootInvocationAuthority (Production projectId) brokerGeneration verb ->
        BrokerEpoch brokerGeneration ->
        Text ->
        IO (Either ModeError (IO result))
    resolveCompleted session location root epoch key = do
        observed <- readProtectedRecord session (leaseLocationLeaseKey location)
        case observed of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right Nothing -> pure (Left (ModeLeaseMissing (runIdentityText productionRun)))
            Right (Just record) -> case decodeLease (protectedRecordBytes record) of
                Just (LeaseMigrated recordedEpoch retained _ _ oldPlan spec plan)
                    | retained /= key -> pure (Left (ModeSnapshotMismatch key retained))
                    | recordedEpoch /= brokerEpochWord epoch -> pure (Left (ModeEpochMismatch recordedEpoch (brokerEpochWord epoch)))
                    | otherwise -> do
                        let bound = BoundRunLease productionRun location spec plan epoch (protectedRecordVersion record) MigratedBinding
                        withModeResult (readSavedIntent session) $ \saved ->
                            withModeResult (replaySavedSource session location epoch saved) $ \() ->
                                withCompletedMigrationRecoveryWhileAdmitted saved session project bound $ \_ barrier verified superseded resources ->
                                    withModeResult (pure (checkReverseSnapshot spec plan verified)) $ \candidate ->
                                        withModeResult (pure (checkReverseSnapshot (planSnapshotSpecDigest superseded) oldPlan superseded)) $ \source ->
                                            withModeResult (pure (checkAdapters source >> checkAdapters candidate)) $ \() ->
                                                withModeResult (productionSnapshotChildPlansAt session recordedEpoch verified candidate "catalog-migration" ("/" <> plan)) $ \candidateChildren ->
                                                    withModeResult (preflightMigrationSourcePlans session (nub (plan : Map.elems candidateChildren))) $ \() ->
                                                        withModeResult (verifyRetainedSourceSessions session recordedEpoch superseded source) $ \() ->
                                                            withModeResult (chooseIntent session root InterruptedAfterActivation retained oldPlan plan resources) $ \intent ->
                                                                withModeResult (reserveMigrationReverseIntent session project intent) $ \() ->
                                                                    withModeResult (activateMigratedPlanConfiglessWhileAdmitted saved session barrier bound epoch resources) $ \admitted ->
                                                                        deliverPrepared root (activatedMigrationLease bound) verified admitted superseded resources intent
                _ -> pure (Left (ModeMalformedRecord (recordKeyText (leaseLocationLeaseKey location))))

    checkReverseSnapshot ::
        Text -> Text -> VerifiedPlanSnapshot (Production projectId) specDigest planDigest -> Either ModeError CanonicalPlanSnapshot
    checkReverseSnapshot spec plan verified = do
        canonical <- recoveryCanonicalSnapshot verified
        if canonicalPlanSnapshotRoot canonical == rootPath
            && (planSnapshotSpecDigest verified, planSnapshotPlanDigest verified) == (spec, plan)
            then Right canonical
            else Left (ModeSnapshotMismatch "the recorded Production migration root and revision" "different canonical root or revision")

    reindexVerifiedSnapshotForBound ::
        BoundRunLease (Production projectId) specDigest planDigest brokerGeneration ->
        VerifiedPlanSnapshot (Production projectId) observedSpec observedPlan ->
        VerifiedPlanSnapshot (Production projectId) specDigest planDigest
    reindexVerifiedSnapshotForBound _ (VerifiedPlanSnapshot run projectName storeId version spec plan material) =
        VerifiedPlanSnapshot run projectName storeId version spec plan material

    verifyRetainedSourceSessions ::
        ProtectedSession session ->
        Word64 ->
        VerifiedPlanSnapshot (Production projectId) sourceSpec sourcePlan ->
        CanonicalPlanSnapshot ->
        IO (Either ModeError ())
    verifyRetainedSourceSessions session generation source canonical =
        withModeResult (verifyNativeProviderResourceGroup session canonical) $ \() ->
            withModeResult (productionSnapshotChildPlans session generation source canonical) $ \children ->
                withModeResult (verifyRetainedSourceRoutes session generation canonical children) $ \() ->
                    preflightMigrationSourcePlans session (nub (planSnapshotPlanDigest source : Map.elems children))

    verifyRetainedSourceRoutes :: ProtectedSession session -> Word64 -> CanonicalPlanSnapshot -> Map.Map Text Text -> IO (Either ModeError ())
    verifyRetainedSourceRoutes session generation canonical children =
        fmap (either (Left . ModeMalformedRecord) Right) $
            verifyRecoveredProductionChildRoutesInEntryKernel session (installedProjectName project) generation canonical children

    replaySavedSource ::
        ProtectedSession session ->
        LeaseLocation ->
        BrokerEpoch brokerGeneration ->
        Maybe MigrationReverseIntent ->
        IO (Either ModeError ())
    replaySavedSource _ _ _ Nothing = pure (Right ())
    replaySavedSource session location epoch (Just prior) =
        verifyPlanSnapshotInSession
            session
            (leaseLocationSnapshotKey location)
            productionRun
            (installedProjectName project)
            (leaseLocationStoreIdentity location)
            $ \source ->
                withModeResult (pure (checkReverseSnapshot (planSnapshotSpecDigest source) (migrationReverseSource prior) source)) $ \canonical ->
                    withModeResult (pure (checkAdapters canonical)) $ \() ->
                        replayMigrationSourceReleases session epoch source canonical prior

    replayMigrationSourceReleases ::
        ProtectedSession session ->
        BrokerEpoch brokerGeneration ->
        VerifiedPlanSnapshot (Production projectId) sourceSpec sourcePlan ->
        CanonicalPlanSnapshot ->
        MigrationReverseIntent ->
        IO (Either ModeError ())
    replayMigrationSourceReleases session epoch source canonical prior
        | generation /= migrationReverseBroker prior =
            pure (Left (ModeEpochMismatch (migrationReverseBroker prior) generation))
        | otherwise =
            withModeResult (productionSnapshotChildPlans session generation source canonical) $ \children ->
                withModeResult (verifyRetainedSourceRoutes session generation canonical children) $ \() ->
                    withModeResult (prepareMigrationRootReleaseCheckpoints session projectName epoch canonical) $ \rootActions -> do
                        prepared <- traverse checkChild (Map.toList children)
                        case sequence prepared of
                            Left failure -> pure (Left failure)
                            Right childActions ->
                                withModeResult (applyMigrationReleaseCheckpoints (concat childActions <> rootActions)) $ \() ->
                                    checkMigrationSourcePlans closeRecoveredChild (nub (Map.elems children))
      where
        generation = brokerEpochWord epoch
        projectName = installedProjectName project
        lineage = planSnapshotPlanDigest source
        catalog = "catalog/" <> projectName <> "/production/" <> showWord generation
        checkChild (frame, physical) =
            prepareMigrationReleaseCheckpoints session epoch physical $
                readMigrationChildReleaseCheckpointKernel session lineage catalog physical frame (migrationReverseVerb prior)
        closeRecoveredChild physical = do
            closed <- verifyAllSessionsClosed session physical
            case closed of
                Right _ -> pure (Right ())
                Left SessionStillOpen{} -> settleRevision session epoch physical
                Left failure -> pure (Left (ModeSessionFailure failure))

    withVerifiedSource ::
        ProtectedSession session ->
        BrokerEpoch brokerGeneration ->
        VerifiedPlanSnapshot (Production projectId) sourceSpec sourcePlan ->
        (forall sourcePlanId. RehydratedResourceSet (Production projectId) sourcePlanId brokerGeneration -> IO (Either ModeError value)) ->
        IO (Either ModeError value)
    withVerifiedSource session epoch source continue =
        withModeResult (pure (recoveryCanonicalSnapshot source)) $ \canonical ->
            withModeResult (verifyRetainedSourceSessions session (brokerEpochWord epoch) source canonical) $ \() ->
                withModeResult
                    ( withVerifiedResourceRecordSetFromSnapshot session (brokerEpochWord epoch) source $ \set -> do
                        rehydrated <- withRehydratedResourceSet session epoch set continue
                        either (pure . Left . ModeSessionFailure) id rehydrated
                    )
                    id

    chooseIntent ::
        ProtectedSession session ->
        RootInvocationAuthority (Production projectId) brokerGeneration verb ->
        MigrationReverseOrigin ->
        Text ->
        Text ->
        Text ->
        RehydratedResourceSet (Production projectId) sourcePlanId brokerGeneration ->
        IO (Either ModeError MigrationReverseIntent)
    chooseIntent session root origin key source candidate resources =
        withModeResult (readSavedIntent session) $ \retained -> pure $ case retained of
            Just prior -> do
                requireProductionBinding "migration reverse key" key (migrationReverseKey prior)
                requireProductionBinding "migration reverse source" source (migrationReverseSource prior)
                requireProductionBinding "migration reverse candidate" candidate (migrationReverseCandidate prior)
                requireProductionBinding "migration reverse broker" (showWord (brokerEpochWord (rootAuthorityEpoch root))) (showWord (migrationReverseBroker prior))
                if migrationReverseOrigin prior == origin
                    then Right ()
                    else Left (ModeSnapshotMismatch "migration reverse barrier" "different retained origin")
                verifyMigrationReverseResources prior resources
                Right prior{migrationReversePhase = MigrationReversePending, migrationReverseVerb = projectVerbName verb}
            Nothing -> do
                owners <- either (Left . ModeMalformedRecord) Right (recoveredResourceOwnershipAddressesKernel resources)
                Right $
                    MigrationReverseIntent
                        MigrationReversePending
                        origin
                        (projectVerbName verb)
                        (installedProjectName project)
                        (rootAuthorityStoreIdentity root)
                        (brokerEpochWord (rootAuthorityEpoch root))
                        key
                        source
                        candidate
                        (fst (foldRehydratedResourceSet resources () (\() _ _ -> ()) (\() _ -> ())))
                        owners

    deliverPrepared ::
        RootInvocationAuthority (Production projectId) brokerGeneration verb ->
        BoundRunLease (Production projectId) selectedSpec selectedPlan brokerGeneration ->
        VerifiedPlanSnapshot (Production projectId) selectedSpec selectedPlan ->
        CurrentBrokerSessionAdmission (Production projectId) selectedPlan brokerGeneration ->
        VerifiedPlanSnapshot (Production projectId) sourceSpec sourcePlan ->
        RehydratedResourceSet (Production projectId) sourcePlanId brokerGeneration ->
        MigrationReverseIntent ->
        IO (Either ModeError (IO result))
    deliverPrepared root selected verified admitted source resources intent =
        pure
            ( Right
                ( use root selected verified admitted source resources (signingFor root intent) $ \forest ->
                    runProtected store $ \protected -> finishMigrationReverseIntent protected project root selected verified source intent forest
                )
            )

    signingFor ::
        RootInvocationAuthority (Production projectId) brokerGeneration verb ->
        MigrationReverseIntent ->
        ProductionMigrationReverseSigning projectId brokerGeneration verb
    signingFor root intent = ProductionMigrationReverseSigning $ \useScope -> do
        current <- runProtected store $ \session ->
            withModeResult (fmap (either (Left . ModeAuthorityFailure) Right) (validateAllocatedBrokerEpochKernel session (rootAuthorityEpoch root))) $ \() ->
                withModeResult (readSavedIntent session) $ \saved ->
                    pure $ if saved == Just intent then Right () else Left ModeReverseRootInProgress
        case current of
            Left failure -> pure (Left (modeErrorMessage failure))
            Right () -> Right <$> useScope (ProductionMigrationHandoffScope project root)

{- | Settle a verified migration whose physical source has no owned work.
The forest still proves every declared frame and the selected plan.
-}
settleEmptyProductionMigrationReverseKernel ::
    VerifiedPlanSnapshot (Production projectId) selectedSpec selectedPlan ->
    VerifiedPlanSnapshot (Production projectId) sourceSpec sourcePlan ->
    RehydratedResourceSet (Production projectId) sourcePlanId brokerGeneration ->
    (RecoveredForestSettled (Production projectId) sourcePlanId brokerGeneration -> IO (Either ModeError ())) ->
    IO (Either ModeError ())
settleEmptyProductionMigrationReverseKernel selected source resources finish =
    case (,) <$> recoveryCanonicalSnapshot selected <*> recoveryCanonicalSnapshot source of
        Left failure -> pure (Left failure)
        Right (candidate, superseded) -> do
            forest <- driveMigratedRecoveredForestByFrameKernel candidate superseded resources $
                \_ _ -> pure (Left "the migration reverse still has owned work")
            case forest of
                Left failure -> pure (Left (ModeOwnershipUnresolved (planSnapshotRunText source) failure))
                Right settled -> finish settled

{- | Drive root work in the migrated forest using the original physical
records. Down releases Kind clusters and keeps the ownership of stopped
providers. Destroy releases both types through the recovered checkpoint.
-}
settleLocalProductionMigrationReverseKernel ::
    ProtectedStore ->
    RootInvocationAuthority (Production projectId) brokerGeneration verb ->
    VerifiedPlanSnapshot (Production projectId) selectedSpec selectedPlan ->
    VerifiedPlanSnapshot (Production projectId) sourceSpec sourcePlan ->
    RehydratedResourceSet (Production projectId) sourcePlanId brokerGeneration ->
    (CanonicalPlanSnapshot -> Text -> Text -> Text -> Word64 -> PreparedGate -> ByteString -> IO (Either Text ())) ->
    (CanonicalPlanSnapshot -> Text -> PreparedGate -> ByteString -> IO (Either Text ())) ->
    ( CanonicalPlanSnapshot ->
      RecoveredFrameTarget (Production projectId) sourcePlanId brokerGeneration ->
      NonEmpty (RecoveredResourceRequest (Production projectId) sourcePlanId brokerGeneration) ->
      (Text -> ByteString -> IO (Either Text ())) ->
      IO (Either Text ())
    ) ->
    (RecoveredForestSettled (Production projectId) sourcePlanId brokerGeneration -> IO (Either ModeError ())) ->
    IO (Either ModeError ())
settleLocalProductionMigrationReverseKernel store root selected source resources releaseNative stopNative executeChild finish =
    case (,) <$> recoveryCanonicalSnapshot selected <*> recoveryCanonicalSnapshot source of
        Left failure -> pure (Left failure)
        Right (candidate, superseded) -> do
            settled <-
                driveMigratedRecoveredForestByFrameKernel candidate superseded resources $ \target batch ->
                    withVerifiedRecoveredFrameRequestsKernel
                        (rootAuthorityEpoch root)
                        (canonicalPlanSnapshotDigest superseded)
                        (executeFrame superseded)
                        ( case rootAuthorityVerb root of
                            ProjectDown -> Just (confirmStopped superseded)
                            _ -> Nothing
                        )
                        target
                        batch
                        (fmap (either (Left . modeErrorMessage) Right) . recordRecoveredResourceReleased store)
            case settled of
                Left failure -> pure (Left (ModeOwnershipUnresolved (planSnapshotRunText source) failure))
                Right forest -> finish forest
  where
    executeFrame snapshot target batch acknowledge =
        withRecoveredFrameTarget
            target
            (const (foldM (runRequest snapshot acknowledge) (Right ()) batch))
            (\_ _ -> executeChild snapshot target batch acknowledge)

    runRequest snapshot acknowledge prior request =
        case prior of
            Left failure -> pure (Left failure)
            Right () -> do
                let operation = recoveredRequestOperation request
                    down = rootAuthorityVerbName == "down"
                    adapter = recoveredRequestAdapter request
                    nativeProvider = adapter == "native-provider"
                    companion = nativeProvider && operation /= "core:deploy-vm"
                    -- The native group authorizes the same checked provider executor.
                    providerAdapter = if nativeProvider then "project-managed" else adapter
                observed <-
                    case (down, companion) of
                        (True, True) -> pure (Right (recoveredRequestPredecessor request))
                        (True, False) | operation == "core:deploy-vm" ->
                            runLocalMigrationProviderStop store root snapshot request $ \gate frame predecessor ->
                                stopNative snapshot frame gate predecessor
                        _ -> runLocalSnapshotResourceRelease store root snapshot "production" request $ \session gate frame predecessor ->
                            if companion
                                then fmap (either (Left . modeErrorMessage) Right) (verifyNativeProviderRelease session snapshot frame operation predecessor)
                                else releaseNative snapshot frame operation providerAdapter (recoveredRequestRevision request) gate predecessor
                either (pure . Left) (acknowledge (recoveredRequestRecordKey request)) observed

    rootAuthorityVerbName = projectVerbName (rootAuthorityVerb root)

    confirmStopped snapshot request =
        fmap (either (Left . modeErrorMessage) Right) $ runProtected store $ \session ->
            withModeResult (pure (either (Left . ModeMalformedRecord) Right (localRecoveryRootFrame snapshot))) $ \frame ->
                verifyMigrationRetainedResource
                    session
                    root
                    snapshot
                    frame
                    (recoveredRequestOperation request)
                    (recoveredRequestPredecessor request)

activatedMigrationLease ::
    BoundRunLease scope specDigest planDigest brokerGeneration ->
    BoundRunLease scope specDigest planDigest brokerGeneration
activatedMigrationLease (BoundRunLease run location spec plan epoch version _) =
    BoundRunLease run location spec plan epoch version ActivatedMigrationBinding

compatibleMigrationCandidate ::
    VerifiedPlanSnapshot scope oldSpec oldPlan ->
    ProjectPlan scope newSpec newPlanId configId cfg ->
    Either ModeError ()
compatibleMigrationCandidate source candidate = do
    old <- recoveryCanonicalSnapshot source
    oldMembers <- either (Left . ModeMalformedRecord) Right (canonicalPlanResourceMembersKernel old)
    newMembers <- either (Left . ModeMalformedRecord) Right (canonicalPlanResourceMembersKernel (projectPlanCanonicalSnapshotKernel candidate))
    if oldMembers == newMembers
        then Right ()
        else Left (ModeSnapshotMismatch "the source plan's resource membership" "different candidate membership")

{- | Build one migration candidate and persist it under a fresh stable key,
before anything is frozen.

This is the pre-freeze half, and its whole point is that a crash here is
harmless. § EE: "failed/unknown persistence leaves admission unchanged, and a
pre-freeze crash leaves only a non-authorizing unreferenced record." Nothing
about the live revision changes; the store simply gains a candidate record
nobody references.

The candidate is persisted and then __authoritatively read back__ before the
continuation sees it, so what the freeze will later act on is bytes the store
actually holds rather than bytes this process believes it wrote.

A migration to the same plan digest is refused. Carrying a revision forward onto
itself has no meaning, and admitting it would let a caller freeze the live
revision against a candidate that cannot supersede it.

The rank-2 continuation binds fresh @newSpecDigest@\/@newPlanDigest@ indices, so
the candidate cannot be confused with the old revision's.
-}
withProspectiveMigrationPlan ::
    forall session projectId oldSpecDigest oldPlanDigest brokerGeneration newSpecDigest configDigest configId cfg result.
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    ProjectUpMigrationProfile projectId oldSpecDigest oldPlanDigest brokerGeneration ->
    BoundRunLease (Production projectId) oldSpecDigest oldPlanDigest brokerGeneration ->
    ProjectCodec (Production projectId) newSpecDigest cfg ->
    VerifiedConfigWire (Production projectId) configDigest configId ->
    ValidatedConfig (Production projectId) newSpecDigest configId (cfg (Production projectId)) ->
    NonEmpty (PlanDraft (Production projectId) newSpecDigest (cfg (Production projectId))) ->
    ( forall newPlanDigest newPlanId.
      ProjectPlan (Production projectId) newSpecDigest newPlanId configId cfg ->
      PlanDigestBinding (Production projectId) newSpecDigest newPlanDigest newPlanId ->
      ProspectivePlanSnapshot projectId newSpecDigest newPlanDigest ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withProspectiveMigrationPlan session project profile oldBound _codec wire config drafts use =
    withOrdinaryProjectAdmission session project $ do
        if boundRunLeasePlanDigest oldBound /= migrationProfileOldPlanDigest profile
            || boundRunLeaseSpecDigest oldBound /= migrationProfileOldSpecDigest profile
            || runIdentityText (boundRunLeaseIdentity oldBound) /= migrationProfileRun profile
            then pure (Left (ModeSnapshotMismatch (migrationProfileOldPlanDigest profile) (boundRunLeasePlanDigest oldBound)))
            else case withProspectiveProjectPlanKernel
                "production"
                (migrationProfileEpoch profile)
                (installedProjectName project)
                (leaseLocationStoreIdentity (migrationProfileLocation profile))
                config
                drafts
                persistCandidate of
                Left failure -> pure (Left (ModeInvalidIdentity (Text.pack (show failure))))
                Right action -> action
  where
    persistCandidate ::
        forall newPlanDigest newPlanId.
        ProjectPlan (Production projectId) newSpecDigest newPlanId configId cfg ->
        PlanDigestBinding (Production projectId) newSpecDigest newPlanDigest newPlanId ->
        CanonicalPlanSnapshot ->
        IO (Either ModeError result)
    persistCandidate candidate binding snapshot
        | verifiedConfigDigest wire /= canonicalPlanSnapshotConfigDigest snapshot =
            pure (Left (ModeSnapshotMismatch (verifiedConfigDigest wire) (canonicalPlanSnapshotConfigDigest snapshot)))
        | validatedConfigDigest config /= canonicalPlanSnapshotConfigDigest snapshot =
            pure (Left (ModeSnapshotMismatch (validatedConfigDigest config) (canonicalPlanSnapshotConfigDigest snapshot)))
        | canonicalPlanSnapshotDigest snapshot == migrationProfileOldPlanDigest profile =
            pure
                ( Left
                    ( ModeSnapshotMismatch
                        (migrationProfileOldPlanDigest profile)
                        (canonicalPlanSnapshotDigest snapshot)
                    )
                )
        | otherwise = withRecordKey (prospectiveKey project key) $ \recordKey -> do
            observed <- readProtectedRecord session recordKey
            case observed of
                Left failure -> pure (Left (ModeStoreFailure failure))
                Right (Just existing)
                    | protectedRecordBytes existing /= encoded ->
                        pure (Left (ModeSnapshotMismatch "byte-identical prospective snapshot" "conflicting persisted candidate"))
                    | otherwise -> readBackAndContinue recordKey
                Right Nothing -> do
                    written <-
                        compareAndSwapProtectedRecord
                            session
                            recordKey
                            ExpectAbsent
                            encoded
                    case written of
                        Left failure -> pure (Left (ModeStoreFailure failure))
                        Right _ -> readBackAndContinue recordKey
      where
        key = stableMigrationKeyFor profile (canonicalPlanSnapshotDigest snapshot)
        encoded = encodeProspectiveSnapshot snapshot
        readBackAndContinue _recordKey = do
            -- The continuation sees only bytes authoritatively read from the
            -- protected record, never the process-local candidate alone.
            readBack <- readProspectiveSnapshot session project key
            case readBack of
                Left failure -> pure (Left failure)
                Right (spec, plan, configDigest, bytes)
                    | spec /= canonicalPlanSnapshotSpecDigest snapshot -> pure (Left (ModeSnapshotMismatch (canonicalPlanSnapshotSpecDigest snapshot) spec))
                    | plan /= canonicalPlanSnapshotDigest snapshot -> pure (Left (ModeSnapshotMismatch (canonicalPlanSnapshotDigest snapshot) plan))
                    | configDigest /= canonicalPlanSnapshotConfigDigest snapshot -> pure (Left (ModeSnapshotMismatch (canonicalPlanSnapshotConfigDigest snapshot) configDigest))
                    | bytes /= canonicalPlanSnapshotBytes snapshot -> pure (Left (ModeSnapshotMismatch "prospective canonical bytes" "different bytes"))
                    | otherwise -> use candidate binding (ProspectivePlanSnapshot key spec plan configDigest bytes)

{- | The stable key a migration is named by: the old plan digest, the candidate's
plan digest, and the run.

It is a pure function of the three, so a retried migration of the same candidate
resumes the same key rather than proposing a second one — which is what makes
the whole protocol idempotent under a crash.
-}
stableMigrationKeyFor ::
    ProjectUpMigrationProfile projectId oldSpecDigest oldPlanDigest brokerGeneration ->
    Text ->
    StableMigrationKey
stableMigrationKeyFor profile newPlan =
    StableMigrationKey
        ( migrationProfileRun profile
            <> "."
            <> migrationProfileOldPlanDigest profile
            <> "."
            <> newPlan
        )

readProspectiveSnapshot ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    StableMigrationKey ->
    IO (Either ModeError (Text, Text, Text, ByteString))
readProspectiveSnapshot session project = readProspectiveSnapshotForName session (installedProjectName project)

readProspectiveSnapshotForName ::
    ProtectedSession session -> Text -> StableMigrationKey -> IO (Either ModeError (Text, Text, Text, ByteString))
readProspectiveSnapshotForName session project key =
    withRecordKey (prospectiveKeyForName project key) $ \recordKey -> do
        observed <- readProtectedRecord session recordKey
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right Nothing -> Left (ModeSnapshotMissing (stableMigrationKeyText key))
            Right (Just record) ->
                maybe
                    (Left (ModeMalformedRecord (recordKeyText recordKey)))
                    Right
                    (decodeProspectiveSnapshot (protectedRecordBytes record))

prospectiveSnapshotMagic :: ByteString
prospectiveSnapshotMagic = "hostbootstrap/prospective-plan\NUL"

prospectiveSnapshotVersion :: Word64
prospectiveSnapshotVersion = 1

encodeProspectiveSnapshot :: CanonicalPlanSnapshot -> ByteString
encodeProspectiveSnapshot snapshot =
    LazyByteString.toStrict . Builder.toLazyByteString $
        Builder.byteString prospectiveSnapshotMagic
            <> Builder.word64BE prospectiveSnapshotVersion
            <> encodeSnapshotText (canonicalPlanSnapshotSpecDigest snapshot)
            <> encodeSnapshotText (canonicalPlanSnapshotDigest snapshot)
            <> encodeSnapshotText (canonicalPlanSnapshotConfigDigest snapshot)
            <> encodeSnapshotBytes (canonicalPlanSnapshotBytes snapshot)

decodeProspectiveSnapshot :: ByteString -> Maybe (Text, Text, Text, ByteString)
decodeProspectiveSnapshot raw = do
    afterMagic <- ByteString.stripPrefix prospectiveSnapshotMagic raw
    (version, afterVersion) <- takeSnapshotWord afterMagic
    if version == prospectiveSnapshotVersion then pure () else Nothing
    (spec, afterSpec) <- takeSnapshotText afterVersion
    (plan, afterPlan) <- takeSnapshotText afterSpec
    (config, afterConfig) <- takeSnapshotText afterPlan
    (bytes, trailing) <- takeSnapshotBytesBounded maxCanonicalPlanBytes afterConfig
    if any Text.null [spec, plan, config] || ByteString.null bytes || not (ByteString.null trailing)
        then Nothing
        else do
            snapshot <- either (const Nothing) Just (admitPersistedCanonicalPlanSnapshotKernel spec plan (Just config) (Just bytes))
            if encodeProspectiveSnapshot snapshot == raw
                then Just (spec, plan, config, bytes)
                else Nothing

{- | The old revision's lease, frozen under one stable migration key.

Freezing is what makes old- and new-bound authority unable to coexist (§ EE):
the lease record is no longer @bound@, so 'bindRunLease' refuses it and no
prepared operation can be issued against the old revision. The only thing that
can consume this capability is the activation compare-and-swap, and consuming it
is what produces the new bound lease.
-}
data
    FrozenMigrationRunLease
        projectId
        oldSpecDigest
        oldPlanDigest
        newSpecDigest
        newPlanDigest
        brokerGeneration
    = FrozenMigrationRunLease
        (RunIdentity (Production projectId))
        LeaseLocation
        StableMigrationKey
        Text
        Text
        Text
        Text
        Text
        Word64

type role FrozenMigrationRunLease nominal nominal nominal nominal nominal nominal

instance
    Show
        ( FrozenMigrationRunLease
            projectId
            oldSpecDigest
            oldPlanDigest
            newSpecDigest
            newPlanDigest
            brokerGeneration
        )
    where
    show (FrozenMigrationRunLease run _ key setDigest oldSpec oldPlan newSpec newPlan epoch) =
        "FrozenMigrationRunLease "
            <> show (runIdentityText run)
            <> " "
            <> show key
            <> " "
            <> show setDigest
            <> " "
            <> show oldSpec
            <> " "
            <> show oldPlan
            <> " -> "
            <> show newSpec
            <> " "
            <> show newPlan
            <> " "
            <> show epoch

frozenMigrationKey ::
    FrozenMigrationRunLease
        projectId
        oldSpecDigest
        oldPlanDigest
        newSpecDigest
        newPlanDigest
        brokerGeneration ->
    StableMigrationKey
frozenMigrationKey (FrozenMigrationRunLease _ _ key _ _ _ _ _ _) = key

-- | Digest of the exact old resource-record set staged at the freeze.
frozenMigrationRecordSetDigest ::
    FrozenMigrationRunLease projectId oldSpecDigest oldPlanDigest newSpecDigest newPlanDigest brokerGeneration -> Text
frozenMigrationRecordSetDigest (FrozenMigrationRunLease _ _ _ digest _ _ _ _ _) = digest

frozenMigrationRun ::
    FrozenMigrationRunLease
        projectId
        oldSpecDigest
        oldPlanDigest
        newSpecDigest
        newPlanDigest
        brokerGeneration ->
    Text
frozenMigrationRun (FrozenMigrationRunLease run _ _ _ _ _ _ _ _) = runIdentityText run

{- | Freeze the old revision against a persisted candidate.

The order is § EE's, and each step is durable before the one after it can be
observed:

1. derive the key from the profile and candidate digest, read the exact
   candidate, and verify the current lease, revision, and resource set;
2. settle the old revision's sessions and fence any remaining authority;
3. record the migration as an __incomplete__ revision on the run, which is
   the durable observation the recovery classifier later reads. Recording it
   before the freeze is what makes the window recoverable: a crash between here
   and the freeze leaves a run whose recorded kind says the barrier was not
   crossed, and 'resolveBoundRun' discards the staging;
4. only then compare-and-swap the lease from @bound@ to @frozen@. That is
   the point at which old-revision preparation stops: the lease is no longer
   bindable and no new prepared operation can be issued under it.

Freezing an already-frozen lease under the same key is idempotent and returns
the same capability, so a retried migration converges rather than refusing.
-}
withPlanMigration ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    ProjectUpMigrationProfile projectId oldSpecDigest oldPlanDigest brokerGeneration ->
    ProspectivePlanSnapshot projectId newSpecDigest newPlanDigest ->
    IO
        ( Either
            ModeError
            ( FrozenMigrationRunLease
                projectId
                oldSpecDigest
                oldPlanDigest
                newSpecDigest
                newPlanDigest
                brokerGeneration
            )
        )
withPlanMigration session project profile candidate
    | stableMigrationKeyText key /= stableMigrationKeyText expectedKey =
        pure (Left (ModeSnapshotMismatch (stableMigrationKeyText expectedKey) (stableMigrationKeyText key)))
    | otherwise =
        withOrdinaryProjectAdmission session project $
            withModeResult (readProspectiveSnapshot session project expectedKey) verifyCandidate
  where
    key = prospectiveSnapshotKey candidate
    expectedKey = stableMigrationKeyFor profile (prospectiveSnapshotPlanDigest candidate)
    keyText = stableMigrationKeyText key
    run = migrationProfileRunIdentity profile
    location = migrationProfileLocation profile
    oldSpec = migrationProfileOldSpecDigest profile
    oldPlan = migrationProfileOldPlanDigest profile
    epoch = migrationProfileEpoch profile

    verifyCandidate (spec, plan, config, bytes)
        | spec /= prospectiveSnapshotSpecDigest candidate =
            pure (Left (ModeSnapshotMismatch (prospectiveSnapshotSpecDigest candidate) spec))
        | plan /= prospectiveSnapshotPlanDigest candidate =
            pure (Left (ModeSnapshotMismatch (prospectiveSnapshotPlanDigest candidate) plan))
        | config /= prospectiveSnapshotConfigDigest candidate =
            pure (Left (ModeSnapshotMismatch (prospectiveSnapshotConfigDigest candidate) config))
        | bytes /= prospectiveSnapshotCanonicalBytes candidate =
            pure (Left (ModeSnapshotMismatch "prospective canonical bytes" "different bytes"))
        | otherwise = freezeCandidate spec plan

    freezeCandidate newSpec newPlan =
        withModeResult (readMigrationFreezeOrigin session profile key newSpec newPlan) $ \origin ->
            withModeResult (readOpenRevisionKindForKey session project (runIdentityKey run)) $ \revision ->
                case (origin, revision) of
                    (FreezeBound _, NormalRevision) -> verifySet origin revision newSpec newPlan
                    (_, IncompleteMigration recorded)
                        | recorded == keyText -> verifySet origin revision newSpec newPlan
                        | otherwise -> pure (Left (ModeSnapshotMismatch keyText recorded))
                    _ -> pure (Left (ModeWrongRecoveryScope "migration freeze origin" (openRevisionKindName revision)))

    verifySet origin revision newSpec newPlan =
        withModeResult
            (pure (resourceMembershipSnapshot session (migrationProfileSnapshot profile)))
            $ \canonical ->
                withModeResult (productionSnapshotChildPlans session epoch (migrationProfileSnapshot profile) canonical) $ \children ->
                    let plans = nub (oldPlan : Map.elems children)
                     in withModeResult (preflightMigrationSourcePlans session plans) $ \() ->
                            withModeResult
                                ( withPersistedBoundPlanSnapshotKernel canonical $ \bound _ ->
                                    verifySnapshotResourceRecordSetAtPlans session canonical bound children recordSetDigest
                                )
                                $ \setDigest ->
                                    finishFreeze plans origin revision newSpec newPlan setDigest

    finishFreeze plans origin revision newSpec newPlan setDigest =
        let frozen = FrozenMigrationRunLease run location key setDigest oldSpec oldPlan newSpec newPlan epoch
         in case origin of
                FreezeAlreadyFrozen recorded
                    | recorded /= setDigest -> pure (Left (ModeSnapshotMismatch setDigest recorded))
                    | otherwise ->
                        fmap (fmap (const frozen)) $
                            checkMigrationSourcePlans
                                (fmap (either (Left . ModeSessionFailure) (const (Right ()))) . verifyAllSessionsClosed session)
                                plans
                FreezeBound current ->
                    withModeResult (checkMigrationSourcePlans (settleRevision session (migrationProfileBrokerEpoch profile)) plans) $ \() ->
                        withModeResult (recordRevision revision) $ \() -> do
                            written <-
                                compareAndSwapProtectedRecord
                                    session
                                    (leaseLocationLeaseKey location)
                                    (ExpectVersion (protectedRecordVersion current))
                                    (encodeLease (LeaseFrozen epoch keyText setDigest oldSpec oldPlan newSpec newPlan))
                            pure (either (Left . ModeStoreFailure) (const (Right frozen)) written)

    recordRevision NormalRevision =
        recordOpenRevisionMigrationForKey session project (runIdentityKey run) (IncompleteMigration keyText)
    recordRevision _ = pure (Right ())

{- | Mint the frozen-migration capability from durable state alone, for an
invocation that never ran 'withPlanMigration'.

Under one ordinary project admission it reads the run's lease, which must be
@frozen@, and requires the recorded revision kind to be an incomplete migration
naming that lease's stable key. It then reifies the lease's recorded epoch, which
only the currently allocated generation satisfies, so a caller opens the frozen
migration before it allocates a fresh epoch. Any other lease state refuses with
'ModeLeaseNotBindable', and any other revision kind refuses with the scope error
'withRecoveredMigrationPlanSnapshot' uses; both leave the store unchanged.
-}
withDurableFrozenMigration ::
    ProtectedStore ->
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunIdentity (Production projectId) ->
    ( forall oldSpecDigest oldPlanDigest newSpecDigest newPlanDigest brokerGeneration.
      FrozenMigrationRunLease projectId oldSpecDigest oldPlanDigest newSpecDigest newPlanDigest brokerGeneration ->
      BrokerEpoch brokerGeneration ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withDurableFrozenMigration store session project run use =
    withOrdinaryProjectAdmission session project $
        withDurableFrozenMigrationWhileAdmitted store session project run use

withDurableFrozenMigrationWhileAdmitted ::
    ProtectedStore ->
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunIdentity (Production projectId) ->
    ( forall oldSpecDigest oldPlanDigest newSpecDigest newPlanDigest brokerGeneration.
      FrozenMigrationRunLease projectId oldSpecDigest oldPlanDigest newSpecDigest newPlanDigest brokerGeneration ->
      BrokerEpoch brokerGeneration ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withDurableFrozenMigrationWhileAdmitted store session project run use =
    case makeLeaseLocation store project (runIdentityKey run) of
        Left failure -> pure (Left failure)
        Right location -> do
            observed <- readProtectedRecord session (leaseLocationLeaseKey location)
            case observed of
                Left failure -> pure (Left (ModeStoreFailure failure))
                Right Nothing -> pure (Left (ModeLeaseMissing (runIdentityText run)))
                Right (Just record) -> case decodeLease (protectedRecordBytes record) of
                    Nothing -> pure (Left (ModeMalformedRecord (recordKeyText (leaseLocationLeaseKey location))))
                    Just (LeaseFrozen epoch key setDigest oldSpec oldPlan newSpec newPlan) -> do
                        revision <- readOpenRevisionKindForKey session project (runIdentityKey run)
                        case revision of
                            Left failure -> pure (Left failure)
                            Right (IncompleteMigration recorded)
                                | recorded == key ->
                                    withRecordedEpoch session project epoch $ \brokerEpoch ->
                                        use
                                            (FrozenMigrationRunLease run location (StableMigrationKey key) setDigest oldSpec oldPlan newSpec newPlan epoch)
                                            brokerEpoch
                                | otherwise -> pure (Left (ModeSnapshotMismatch key recorded))
                            Right other ->
                                pure (Left (ModeWrongRecoveryScope "incomplete-migration" (openRevisionKindName other)))
                    Just other -> pure (Left (ModeLeaseNotBindable (runIdentityText run) (leaseStateName other)))

data MigrationFreezeOrigin
    = FreezeBound ProtectedRecord
    | FreezeAlreadyFrozen Text

readMigrationFreezeOrigin ::
    ProtectedSession session ->
    ProjectUpMigrationProfile projectId oldSpecDigest oldPlanDigest brokerGeneration ->
    StableMigrationKey ->
    Text ->
    Text ->
    IO (Either ModeError MigrationFreezeOrigin)
readMigrationFreezeOrigin session profile key newSpec newPlan = do
    observed <- readProtectedRecord session recordKey
    pure $ case observed of
        Left failure -> Left (ModeStoreFailure failure)
        Right Nothing -> Left (ModeLeaseMissing (runIdentityText run))
        Right (Just record) -> case decodeLease (protectedRecordBytes record) of
            Nothing -> Left (ModeMalformedRecord (recordKeyText recordKey))
            Just (LeaseBound epoch spec plan) -> do
                verifyOld epoch spec plan
                Right (FreezeBound record)
            Just (LeaseFrozen epoch recordedKey setDigest spec plan recordedSpec recordedPlan) -> do
                verifyOld epoch spec plan
                matches (stableMigrationKeyText key) recordedKey
                matches newSpec recordedSpec
                matches newPlan recordedPlan
                Right (FreezeAlreadyFrozen setDigest)
            Just other -> Left (ModeLeaseNotBindable (runIdentityText run) (leaseStateName other))
  where
    run = migrationProfileRunIdentity profile
    recordKey = leaseLocationLeaseKey (migrationProfileLocation profile)
    verifyOld epoch spec plan
        | epoch /= migrationProfileEpoch profile = Left (ModeEpochMismatch (migrationProfileEpoch profile) epoch)
        | otherwise = do
            matches (migrationProfileOldSpecDigest profile) spec
            matches (migrationProfileOldPlanDigest profile) plan
    matches expected actual
        | actual == expected = Right ()
        | otherwise = Left (ModeSnapshotMismatch expected actual)

{- | Reconstruct the exact candidate while the old lease remains frozen.

The frozen capability is never trusted by itself: the durable revision kind,
lease tuple, prospective bytes, and exact-set digest are all reread under the
same protected project entry.  The continuation receives only a freshly
indexed plan and binding and therefore gains no session or preparation
authority before the commit barrier.
-}
withRecoveredMigrationPlanSnapshot ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    FrozenMigrationRunLease projectId oldSpecDigest oldPlanDigest newSpecDigest newPlanDigest brokerGeneration ->
    ProjectCodec (Production projectId) newSpecDigest cfg ->
    VerifiedConfigWire (Production projectId) configDigest configId ->
    ValidatedConfig (Production projectId) newSpecDigest configId (cfg (Production projectId)) ->
    NonEmpty (PlanDraft (Production projectId) newSpecDigest (cfg (Production projectId))) ->
    ( forall planId.
      ProjectPlan (Production projectId) newSpecDigest planId configId cfg ->
      PlanDigestBinding (Production projectId) newSpecDigest newPlanDigest planId ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withRecoveredMigrationPlanSnapshot session project frozen _codec wire config drafts use
    | leaseLocationStoreIdentity location /= protectedStoreIdentityText (sessionStoreIdentity session) =
        pure (Left (ModeSnapshotMismatch "frozen migration store" "different protected store"))
    | otherwise = withOrdinaryProjectAdmission session project $
        withModeResult (readOpenRevisionKindForKey session project (runIdentityKey run)) $ \revision ->
            case validateIncompleteMigrationKey key revision of
                Left failure -> pure (Left failure)
                Right () -> verifyLease
  where
    FrozenMigrationRunLease run location key setDigest oldSpec oldPlan newSpec newPlan epoch = frozen

    verifyLease = do
        observed <- readProtectedRecord session (leaseLocationLeaseKey location)
        case observed of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right Nothing -> pure (Left (ModeLeaseMissing (runIdentityText run)))
            Right (Just leaseRecord)
                | decodeLease (protectedRecordBytes leaseRecord)
                    /= Just (LeaseFrozen epoch (stableMigrationKeyText key) setDigest oldSpec oldPlan newSpec newPlan) ->
                    pure (Left (ModeSnapshotMismatch "frozen migration lease" "different durable lease"))
                | otherwise -> withModeResult (readProspectiveSnapshot session project key) verifyCandidate

    verifyCandidate (observedSpec, observedPlan, configDigest, bytes)
        | (observedSpec, observedPlan) /= (newSpec, newPlan) =
            pure (Left (ModeSnapshotMismatch "recovered migration candidate" "changed prospective snapshot"))
        | verifiedConfigDigest wire /= configDigest =
            pure (Left (ModeSnapshotMismatch configDigest (verifiedConfigDigest wire)))
        | otherwise = withModeResult readSetDigest $ \observedSetDigest ->
            if observedSetDigest /= setDigest
                then pure (Left (ModeSnapshotMismatch setDigest observedSetDigest))
                else case withCompletedMigrationProjectPlanKernel
                    "production"
                    epoch
                    (installedProjectName project)
                    (protectedStoreIdentityText (sessionStoreIdentity session))
                    newPlan
                    configDigest
                    bytes
                    config
                    drafts
                    use of
                    Left failure -> pure (Left (ModeInvalidIdentity (Text.pack (show failure))))
                    Right action -> action

    readSetDigest =
        verifyPlanSnapshotInSession
            session
            (leaseLocationSnapshotKey location)
            run
            (installedProjectName project)
            (protectedStoreIdentityText (sessionStoreIdentity session))
            $ \snapshot ->
                if (planSnapshotSpecDigest snapshot, planSnapshotPlanDigest snapshot) /= (oldSpec, oldPlan)
                    then pure (Left (ModeSnapshotMismatch "frozen old snapshot" "different snapshot"))
                    else withVerifiedResourceRecordSetFromSnapshot session epoch snapshot recordSetDigest

validateIncompleteMigrationKey :: StableMigrationKey -> OpenRevisionKind -> Either ModeError ()
validateIncompleteMigrationKey key revision = case revision of
    IncompleteMigration recorded
        | recorded == stableMigrationKeyText key -> Right ()
        | otherwise -> Left (ModeSnapshotMismatch (stableMigrationKeyText key) recorded)
    _ -> Left (ModeWrongRecoveryScope "incomplete-migration" (openRevisionKindName revision))

{- | Rehydrate the complete old set carried by a frozen migration, after
recomputing and matching its durable digest.
-}
withFrozenMigrationResourceSet ::
    ProtectedSession session ->
    FrozenMigrationRunLease projectId oldSpecDigest oldPlanDigest newSpecDigest newPlanDigest brokerGeneration ->
    BrokerEpoch brokerGeneration ->
    (forall oldPlanId. RehydratedResourceSet (Production projectId) oldPlanId brokerGeneration -> IO (Either ModeError result)) ->
    IO (Either ModeError result)
withFrozenMigrationResourceSet session frozen epoch consume =
    verifyPlanSnapshotInSession
        session
        (leaseLocationSnapshotKey location)
        run
        (leaseLocationProjectName location)
        (leaseLocationStoreIdentity location)
        $ \snapshot ->
            if (planSnapshotSpecDigest snapshot, planSnapshotPlanDigest snapshot) /= (oldSpec, oldPlan)
                then pure (Left (ModeSnapshotMismatch "frozen resource snapshot" "different snapshot"))
                else do
                    exact <- withVerifiedResourceRecordSetFromSnapshot session (brokerEpochWord epoch) snapshot $ \set ->
                        if recordSetDigest set /= expectedDigest
                            then pure (Left (ModeSnapshotMismatch expectedDigest (recordSetDigest set)))
                            else do
                                rebound <- withRehydratedResourceSet session epoch set consume
                                either (pure . Left . ModeSessionFailure) id rebound
                    either (pure . Left) id exact
  where
    FrozenMigrationRunLease run location _key expectedDigest oldSpec oldPlan _newSpec _newPlan _ = frozen

withRecoveredProjectFrames ::
    VerifiedPlanSnapshot scope specDigest planDigest ->
    RehydratedResourceSet scope planId brokerGeneration ->
    (forall frame. RecoveredProjectFrame scope planId brokerGeneration frame -> result -> result) ->
    result ->
    Either ModeError result
withRecoveredProjectFrames snapshot resources consume initial = do
    canonical <- recoveryCanonicalSnapshot snapshot
    either (Left . ModeMalformedRecord . ("recovery frame: " <>)) Right $
        withRecoveredProjectFramesKernel canonical resources consume initial

withMigratedRecoveredProjectFrames ::
    VerifiedPlanSnapshot scope candidateSpecDigest candidatePlanDigest ->
    VerifiedPlanSnapshot scope oldSpecDigest oldPlanDigest ->
    RehydratedResourceSet scope oldPlanId brokerGeneration ->
    (forall frame. RecoveredProjectFrame scope oldPlanId brokerGeneration frame -> result -> result) ->
    result ->
    Either ModeError result
withMigratedRecoveredProjectFrames candidate superseded resources consume initial = do
    candidateCanonical <- recoveryCanonicalSnapshot candidate
    supersededCanonical <- recoveryCanonicalSnapshot superseded
    either (Left . ModeMalformedRecord . ("migrated recovery frame: " <>)) Right $
        withMigratedRecoveredProjectFramesKernel candidateCanonical supersededCanonical resources consume initial

recoveryCanonicalSnapshot ::
    VerifiedPlanSnapshot scope specDigest planDigest ->
    Either ModeError CanonicalPlanSnapshot
recoveryCanonicalSnapshot snapshot = do
    config <- maybe (Left (ModeSnapshotMissing (planSnapshotRunText snapshot))) Right (planSnapshotConfigDigest snapshot)
    bytes <- maybe (Left (ModeSnapshotMissing (planSnapshotRunText snapshot))) Right (planSnapshotCanonicalBytes snapshot)
    either (Left . ModeMalformedRecord . ("recovery snapshot: " <>)) Right $
        admitPersistedCanonicalPlanSnapshotKernel
            (planSnapshotSpecDigest snapshot)
            (planSnapshotPlanDigest snapshot)
            (Just config)
            (Just bytes)

driveRecoveredForest ::
    RecoveredForestDriveKernel ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    RehydratedResourceSet scope planId brokerGeneration ->
    ( forall id.
      Text ->
      Text ->
      Word64 ->
      RehydratedResourceHandle scope planId id brokerGeneration ->
      RehydratedOwnershipReceipt scope planId id brokerGeneration ->
      IO (Either Text ())
    ) ->
    IO (Either ModeError (RecoveredForestSettled scope planId brokerGeneration))
driveRecoveredForest RecoveredForestDriveKernel snapshot resources runOwned =
    case recoveryCanonicalSnapshot snapshot of
        Left failure -> pure (Left failure)
        Right canonical ->
            fmap (either (Left . ModeOwnershipUnresolved (planSnapshotRunText snapshot)) Right) $
                driveRecoveredForestKernel canonical resources (runOwned . recoveredFrameTargetName)

settleAbandonedHarnessResources ::
    forall projectId runId specDigest planDigest planId brokerGeneration recoveredPlanId.
    ProtectedStore ->
    AbandonedHarnessRun projectId runId specDigest planDigest planId brokerGeneration ->
    RecoveredResourceExecutor ->
    RehydratedResourceSet (Harness projectId runId) recoveredPlanId brokerGeneration ->
    IO (Either ModeError (RecoveredForestSettled (Harness projectId runId) recoveredPlanId brokerGeneration))
settleAbandonedHarnessResources store reopened executor resources =
    case recoveryCanonicalSnapshot snapshot of
        Left failure -> pure (Left failure)
        Right canonical ->
            fmap (either (Left . ModeOwnershipUnresolved runId) Right) $
                driveRecoveredForestByFrameKernel canonical resources $ \target members -> do
                    current <- runProtected store $ \session ->
                        fmap (either (Left . ModeAuthorityFailure) Right) (validateAllocatedBrokerEpochKernel session (rootAuthorityEpoch root))
                    case current of
                        Left failure -> pure (Left (modeErrorMessage failure))
                        Right () ->
                            runRecoveredFrameExecutor executor (RecoveredRunContext runId canonical root borrowBroker) target members $
                                fmap (either (Left . modeErrorMessage) Right) . recordRecoveredResourceReleased store
  where
    snapshot = abandonedHarnessSnapshot reopened
    runId = planSnapshotRunText snapshot
    root = abandonedHarnessDestroyRoot reopened
    borrowBroker ::
        ProjectSigningKey ->
        (HandoffScope (Harness projectId runId) -> RootBroker (Harness projectId runId) brokerGeneration VerbDestroy -> IO result) ->
        IO (Either Text result)
    borrowBroker signing use =
        fmap (either (Left . modeErrorMessage) Right) (withAbandonedHarnessRecoveryBroker store signing reopened use)

{- | Hold the exact root record and operation permit across one native release.
A durable checkpoint records the observation before the resource CAS and ACK.
-}
runLocalRecoveredRootReleaseKernel ::
    ProtectedStore ->
    RecoveredRunContext projectId runId brokerGeneration ->
    RecoveredResourceRequest (Harness projectId runId) planId brokerGeneration ->
    (PreparedGate -> Text -> ByteString -> IO (Either Text ())) ->
    IO (Either Text ByteString)
runLocalRecoveredRootReleaseKernel store context request release =
    runLocalSnapshotResourceRelease
        store
        (recoveredRunDestroyRoot context)
        (recoveredRunSnapshot context)
        (recoveredRunId context)
        request
        (const release)

runLocalSnapshotResourceRelease ::
    ProtectedStore ->
    RootInvocationAuthority scope brokerGeneration verb ->
    CanonicalPlanSnapshot ->
    Text ->
    RecoveredResourceRequest scope planId brokerGeneration ->
    (forall session. ProtectedSession session -> PreparedGate -> Text -> ByteString -> IO (Either Text ())) ->
    IO (Either Text ByteString)
runLocalSnapshotResourceRelease store root snapshot run request release =
    fmap (either (Left . modeErrorMessage) Right) $ runProtected store $ \session ->
        withModeResult (pure coordinates) $ \(frame, key) ->
            withModeResult (fmap (either (Left . ModeAuthorityFailure) Right) (validateAllocatedBrokerEpochKernel session epoch)) $ \() ->
                withModeResult (sessionResult (openProjectJournal session plan)) $ \start ->
                    withModeResult (sessionResult (establishInitialFence session start 1)) $ \fence ->
                        let sessionName = localReleaseSessionName project run storeIdentity plan generation (fenceEpochWord fence) operation
                         in withModeResult (sessionResult (openOperationSession session epoch plan sessionName start)) $ \(operationSession, opened) ->
                                withModeResult (sessionResult (registerOperationIntent session operationSession operation NoHistory opened)) $ \intent ->
                                    sessionResult $ withPreparedGate session operationSession epoch fence operation "EffectOutcomeUnknown" intent $ \gate prepared -> do
                                        current <- readProtectedRecord session key
                                        case current of
                                            Left failure -> pure (Left (SessionStoreFailure failure))
                                            Right (Just row) | protectedRecordBytes row == predecessor -> do
                                                let cleanupGate = bindPreparedGateBrokerKernel (GateSupersessionGeneration generation) gate
                                                observed <- release session cleanupGate frame predecessor
                                                case observed of
                                                    Left failure -> pure (Left (SessionRecordCorrupt failure))
                                                    Right () -> do
                                                        let proof = AbandonedRootedRelease plan sessionName operation generation (preparedGateFence gate) frame predecessor successor
                                                        checkpoint <- publishLocalRecoveryCheckpoint session project run storeIdentity proof
                                                        case checkpoint of
                                                            Left failure -> pure (Left failure)
                                                            Right () -> do
                                                                persisted <- persistAbandonedRootedReleaseKernel session proof
                                                                case persisted of
                                                                    Left failure -> pure (Left (SessionRecordCorrupt failure))
                                                                    Right () -> do
                                                                        acknowledged <- acknowledgeOutcome session operationSession gate "Released" () prepared
                                                                        case acknowledged of
                                                                            Left failure -> pure (Left failure)
                                                                            Right advanced -> withOperationAdvance advanced $ \() permit ->
                                                                                fmap (successor <$) (closeOperationSession session operationSession permit)
                                            _ -> pure (Left (SessionRecordCorrupt "the recovered root resource predecessor changed"))
  where
    project = rootAuthorityProjectName root
    storeIdentity = rootAuthorityStoreIdentity root
    epoch = rootAuthorityEpoch root
    generation = brokerEpochWord epoch
    plan = canonicalPlanSnapshotDigest snapshot
    operation = recoveredRequestOperation request
    predecessor = recoveredRequestPredecessor request
    successor = recoveredRequestSuccessor request

    coordinates = either (Left . ModeMalformedRecord) Right $ do
        if protectedStoreIdentityText (protectedStoreIdentity store) == storeIdentity
            then Right ()
            else Left "the recovered root release names another protected store"
        frame <- localRecoveryRootFrame snapshot
        key <- resourceRecordKeyKernel plan frame operation
        if key == recoveredRequestRecordKey request then Right () else Left "the recovered release names another physical root record"
        verifyRecoveredResourceReleaseKernel plan frame operation predecessor successor
        checked <- either (Left . protectedErrorMessage) Right (mkRecordKey key)
        Right (frame, checked)

    sessionResult action = fmap (either (Left . ModeSessionFailure) Right) action

{- | The stop journal is bound to the original resource bytes. Its terminal
operation records a verified stop while the resource row remains Owned.
-}
runLocalMigrationProviderStop ::
    ProtectedStore ->
    RootInvocationAuthority (Production projectId) brokerGeneration verb ->
    CanonicalPlanSnapshot ->
    RecoveredResourceRequest (Production projectId) planId brokerGeneration ->
    (PreparedGate -> Text -> ByteString -> IO (Either Text ())) ->
    IO (Either Text ByteString)
runLocalMigrationProviderStop store root snapshot request stop =
    fmap (either (Left . modeErrorMessage) Right) $ runProtected store $ \session ->
        withModeResult (pure coordinates) $ \(frame, key) ->
            withModeResult (fmap (either (Left . ModeAuthorityFailure) Right) (validateAllocatedBrokerEpochKernel session epoch)) $ \() ->
                withModeResult (readExactMigrationStop session root plan frame operation predecessor) $ \recorded -> case recorded of
                    Just False -> pure (Right predecessor)
                    Just True -> fmap (predecessor <$) (settleRevision session epoch plan)
                    Nothing -> callStop session frame key
  where
    epoch = rootAuthorityEpoch root
    generation = brokerEpochWord epoch
    plan = canonicalPlanSnapshotDigest snapshot
    operation = recoveredRequestOperation request
    predecessor = recoveredRequestPredecessor request
    coordinates = either (Left . ModeMalformedRecord) Right $ do
        if operation == "core:deploy-vm" && recoveredRequestAdapter request `elem` ["project-managed", "native-provider"] && recoveredRequestRevision request == 1
            then Right ()
            else Left "the retained stop does not name the Production provider"
        frame <- localRecoveryRootFrame snapshot
        address <- resourceRecordKeyKernel plan frame operation
        if address == recoveredRequestRecordKey request
            then (,) frame <$> either (Left . protectedErrorMessage) Right (mkRecordKey address)
            else Left "the retained stop names a different physical resource"

    callStop :: ProtectedSession session -> Text -> RecordKey -> IO (Either ModeError ByteString)
    callStop session frame key = do
        current <- readProtectedRecord session key
        case current of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right (Just row) | protectedRecordBytes row == predecessor ->
                withModeResult (sessionResult (openProjectJournal session plan)) $ \start ->
                    withModeResult (sessionResult (establishInitialFence session start 1)) $ \fence ->
                        withModeResult (sessionResult (openOperationSession session epoch plan (migrationStopSessionName root plan frame operation predecessor <> fenceSuffix (fenceEpochWord fence)) start)) $ \(operationSession, opened) ->
                            withModeResult (sessionResult (registerOperationIntent session operationSession operation NoHistory opened)) $ \intent ->
                                sessionResult $ withPreparedGate session operationSession epoch fence operation "EffectOutcomeUnknown" intent $ \gate prepared -> do
                                    let guarded = bindPreparedGateBrokerKernel (GateSupersessionGeneration generation) gate
                                    result <- stop guarded frame predecessor
                                    case result of
                                        Left failure -> pure (Left (SessionRecordCorrupt failure))
                                        Right () -> do
                                            acknowledged <- acknowledgeOutcome session operationSession gate "Committed" () prepared
                                            case acknowledged of
                                                Left failure -> pure (Left failure)
                                                Right advanced -> withOperationAdvance advanced $ \() permit ->
                                                    fmap (predecessor <$) (closeOperationSession session operationSession permit)
            _ -> pure (Left (ModeSnapshotMismatch "the retained provider resource" "its exact predecessor changed"))

    sessionResult action = fmap (either (Left . ModeSessionFailure) Right) action

migrationStopSessionName ::
    RootInvocationAuthority (Production projectId) brokerGeneration verb -> Text -> Text -> Text -> ByteString -> Text
migrationStopSessionName root plan frame operation predecessor =
    localRecoverySessionName
        (rootAuthorityProjectName root)
        "production-down"
        (rootAuthorityStoreIdentity root)
        plan
        (brokerEpochWord (rootAuthorityEpoch root))
        (frame <> ":" <> operation <> ":" <> checkpointDigest predecessor)

readExactMigrationStop ::
    ProtectedSession session ->
    RootInvocationAuthority (Production projectId) brokerGeneration verb ->
    Text ->
    Text ->
    Text ->
    ByteString ->
    IO (Either ModeError (Maybe Bool))
readExactMigrationStop session root plan frame operation predecessor =
    withModeResult (sessionResult (verifySessionManifest session plan)) $ \manifest -> do
        observed <- traverse observe (filter matches (manifestSessions manifest))
        pure $ do
            committed <- catMaybes <$> sequence observed
            case committed of
                [] -> Right Nothing
                [open] -> Right (Just open)
                _ -> Left (ModeOwnershipUnresolved "production" "more than one session claims the retained provider stop")
  where
    name = migrationStopSessionName root plan frame operation predecessor
    generation = brokerEpochWord (rootAuthorityEpoch root)
    refused = pure (Left (ModeOwnershipUnresolved "production" "the retained provider stop has no exact committed operation"))
    sessionResult action = fmap (either (Left . ModeSessionFailure) Right) action

    matches member =
        let sid = sessionIdText (manifestSessionId member)
         in sid == name || case Text.stripPrefix (name <> "-f") sid >>= readWord of
                Just fence -> fence > 0 && sid == name <> fenceSuffix fence
                Nothing -> False

    observe member
        | manifestSessionGeneration member /= Just generation = refused
        | [owned] <- manifestSessionOperations member
        , owned == operation =
            withModeResult (sessionResult (readManifestOperationPhase session plan (manifestSessionId member) operation)) $ \phase ->
                case phase of
                    Just "Committed" -> pure (Right (Just (manifestSessionIsOpen member)))
                    Just "RecoveryAbandoned" | not (manifestSessionIsOpen member) -> pure (Right Nothing)
                    _ -> refused
        | null (manifestSessionOperations member), not (manifestSessionIsOpen member) = pure (Right Nothing)
        | otherwise = refused

verifyMigrationStopClosed ::
    ProtectedSession session ->
    RootInvocationAuthority (Production projectId) brokerGeneration verb ->
    Text ->
    Text ->
    Text ->
    ByteString ->
    IO (Either ModeError ())
verifyMigrationStopClosed session root plan frame operation predecessor
    | operation /= "core:deploy-vm" =
        pure (Left (ModeOwnershipUnresolved "production" "the migration reverse still has an owned release member"))
    | otherwise =
        withModeResult (readExactMigrationStop session root plan frame operation predecessor) $ \recorded ->
            pure $ case recorded of
                Just False -> Right ()
                _ -> Left (ModeOwnershipUnresolved "production" "the retained provider stop has no closed session")

readNativeProviderResource :: ProtectedSession session -> Text -> Text -> Text -> IO (Either ModeError (ByteString, (Word64, Bool)))
readNativeProviderResource session plan frame operation =
    withModeResult (pure coordinate) $ \key -> do
        observed <- readProtectedRecord session key
        pure $ do
            record <- either (Left . ModeStoreFailure) Right observed >>= maybe (Left (ModeOwnershipUnresolved "production" ("missing native provider resource " <> operation))) Right
            let bytes = protectedRecordBytes record
            disposition <- nativeProviderResourceDisposition plan frame operation bytes
            Right (bytes, disposition)
  where
    coordinate = do
        key <- either (Left . ModeMalformedRecord) Right (resourceRecordKeyKernel plan frame operation)
        either (Left . ModeStoreFailure) Right (mkRecordKey key)

nativeProviderResourceDisposition :: Text -> Text -> Text -> ByteString -> Either ModeError (Word64, Bool)
nativeProviderResourceDisposition plan frame operation predecessor = do
    record <- either (Left . ModeMalformedRecord) Right (verifyExactResourceRecordBundleKernel plan frame operation predecessor)
    Right (withVerifiedResourceRecordBundleKernel record (\_ generation _ -> (generation, True)) (\_ generation _ _ _ _ _ -> (generation, False)))

-- | Preflight the exact provider generation before a group can execute any reverse work.
verifyNativeProviderResourceGroup :: ProtectedSession session -> CanonicalPlanSnapshot -> IO (Either ModeError ())
verifyNativeProviderResourceGroup session snapshot =
    withModeResult (pure group) verify
  where
    group = either (Left . ModeMalformedRecord) Right (nativeProviderRecoveryGroupKernel snapshot)
    plan = canonicalPlanSnapshotDigest snapshot
    verify (Just (frame, companions@(_ : _))) =
        withModeResult (readNativeProviderResource session plan frame "core:deploy-vm") $ \(_, (generation, _)) -> do
            members <- traverse (readNativeProviderResource session plan frame) companions
            pure $ do
                rows <- sequence members
                if all ((== generation) . fst . snd) rows
                    then Right ()
                    else Left nativeProviderGenerationMismatch
    verify _ = pure (Right ())

nativeProviderGenerationMismatch :: ModeError
nativeProviderGenerationMismatch = ModeOwnershipUnresolved "production" "a dependent resource belongs to another provider generation"

withNativeProviderCompanion ::
    ProtectedSession session -> CanonicalPlanSnapshot -> Text -> Text -> ByteString -> (ByteString -> Bool -> IO (Either ModeError ())) -> IO (Either ModeError ())
withNativeProviderCompanion session snapshot frame operation predecessor use =
    withModeResult (pure (either (Left . ModeMalformedRecord) Right (nativeProviderRecoveryGroupKernel snapshot))) $ \group ->
        case group of
            Just (root, companions)
                | frame == root
                , operation `elem` companions ->
                    withModeResult (pure (nativeProviderResourceDisposition plan frame operation predecessor)) $ \(generation, owned) ->
                        withModeResult (readNativeProviderResource session plan frame "core:deploy-vm") $ \(provider, (providerGeneration, providerOwned)) ->
                            if owned && generation == providerGeneration
                                then use provider providerOwned
                                else pure (Left nativeProviderGenerationMismatch)
            _ -> pure (Left (ModeOwnershipUnresolved "production" "the resource is outside the native provider group"))
  where
    plan = canonicalPlanSnapshotDigest snapshot

verifyNativeProviderRelease :: ProtectedSession session -> CanonicalPlanSnapshot -> Text -> Text -> ByteString -> IO (Either ModeError ())
verifyNativeProviderRelease session snapshot frame operation predecessor =
    withNativeProviderCompanion session snapshot frame operation predecessor $ \_provider owned ->
        pure $
            if owned
                then Left (ModeOwnershipUnresolved "production" "the native provider release has not settled")
                else Right ()

verifyMigrationRetainedResource ::
    ProtectedSession session -> RootInvocationAuthority (Production projectId) brokerGeneration verb -> CanonicalPlanSnapshot -> Text -> Text -> ByteString -> IO (Either ModeError ())
verifyMigrationRetainedResource session root snapshot frame operation predecessor
    | operation == "core:deploy-vm" = verifyMigrationStopClosed session root plan frame operation predecessor
    | otherwise =
        withNativeProviderCompanion session snapshot frame operation predecessor $ \provider owned ->
            if owned
                then verifyMigrationStopClosed session root plan frame "core:deploy-vm" provider
                else pure (Left (ModeOwnershipUnresolved "production" "the retained provider has been released"))
  where
    plan = canonicalPlanSnapshotDigest snapshot

localRecoveryRootFrame :: CanonicalPlanSnapshot -> Either Text Text
localRecoveryRootFrame snapshot = do
    frames <- canonicalPlanRecoveryFramesKernel snapshot
    case frames of
        (frame, _, _, _) : _ -> Right frame
        _ -> Left "the recovered plan contains no root frame"

localRecoverySessionName :: Text -> Text -> Text -> Text -> Word64 -> Text -> Text
localRecoverySessionName project run store plan epoch operation =
    "recovered-root-" <> checkpointDigest (localCheckpointIdentity project run store plan epoch operation)

localReleaseSessionName :: Text -> Text -> Text -> Text -> Word64 -> Word64 -> Text -> Text
localReleaseSessionName project run store plan generation fence operation
    | run == "production" = stable <> fenceSuffix fence
    | otherwise = stable
  where
    stable = localRecoverySessionName project run store plan generation operation

fenceSuffix :: Word64 -> Text
fenceSuffix fence = "-f" <> showWord fence

localCheckpointIdentity :: Text -> Text -> Text -> Text -> Word64 -> Text -> ByteString
localCheckpointIdentity project run store plan epoch operation =
    ByteString.concat (map (frameWire . TextEncoding.encodeUtf8) ["hostbootstrap/recovered-root-session/1", project, run, store, plan, showWord epoch, operation])

checkpointDigest :: ByteString -> Text
checkpointDigest bytes = Text.pack (show (Hash.hash bytes :: Hash.Digest Hash.SHA256))

localRecoveryCheckpointAddress :: Text -> Text -> Text -> Text -> Word64 -> Word64 -> Text -> Either SessionError (RecordKey, ByteString)
localRecoveryCheckpointAddress project run store plan generation fence operation = do
    let header = localCheckpointIdentity project run store plan generation operation <> frameWire (TextEncoding.encodeUtf8 (showWord fence))
    key <- either (Left . SessionStoreFailure) Right (mkRecordKey ("recovered-root-release." <> checkpointDigest header))
    Right (key, header)

publishLocalRecoveryCheckpoint :: ProtectedSession session -> Text -> Text -> Text -> AbandonedRootedRelease session -> IO (Either SessionError ())
publishLocalRecoveryCheckpoint session project run store proof =
    case localRecoveryCheckpointAddress project run store (abandonedReleasePlan proof) (abandonedReleaseGeneration proof) (abandonedReleaseFence proof) (abandonedReleaseOperation proof) of
        Left failure -> pure (Left failure)
        Right (key, header) -> do
            let expected = header <> frameWire (TextEncoding.encodeUtf8 (abandonedReleaseFrame proof)) <> frameWire (abandonedReleasePredecessor proof) <> frameWire (abandonedReleaseSuccessor proof)
            observed <- publishRootedSettlementRowKernel session key expected
            pure $ do
                (version, bytes) <- observed
                if recordVersionWord version == 1 && bytes == expected
                    then Right ()
                    else Left (SessionRecordCorrupt "the root release checkpoint readback differs")

recoverLocalRootReleaseCheckpoints ::
    ProtectedSession session ->
    Text ->
    Text ->
    BrokerEpoch brokerGeneration ->
    CanonicalPlanSnapshot ->
    IO (Either ModeError ())
recoverLocalRootReleaseCheckpoints session project run epoch snapshot =
    case localRecoveryRootFrame snapshot of
        Left failure -> pure (Left (ModeMalformedRecord failure))
        Right frame -> withModeResult (fmap (either (Left . ModeSessionFailure) Right) (findUnresolvedSessionOperations session plan)) $ \rows ->
            foldM (recover frame) (Right ()) rows
  where
    plan = canonicalPlanSnapshotDigest snapshot

    recover _ (Left failure) _ = pure (Left failure)
    recover frame (Right ()) row = do
        let (_, sid, operation, _, _, _) = unresolvedOperationFields row
        settled <- reconcileAbandonedRootedReleaseKernel session epoch row (readSnapshotLocalReleaseCheckpoint session project run plan frame sid operation)
        pure (either (Left . ModeSessionFailure) Right settled)

prepareMigrationRootReleaseCheckpoints ::
    ProtectedSession session ->
    Text ->
    BrokerEpoch brokerGeneration ->
    CanonicalPlanSnapshot ->
    IO (Either ModeError [IO (Either ModeError ())])
prepareMigrationRootReleaseCheckpoints session project epoch snapshot =
    withModeResult (pure (either (Left . ModeMalformedRecord) Right (localRecoveryRootFrame snapshot))) $ \frame ->
        prepareMigrationReleaseCheckpoints session epoch plan (readSnapshotLocalReleaseCheckpoint session project "production" plan frame)
  where
    plan = canonicalPlanSnapshotDigest snapshot

prepareMigrationReleaseCheckpoints ::
    ProtectedSession session ->
    BrokerEpoch brokerGeneration ->
    Text ->
    (SessionId -> Text -> Word64 -> Word64 -> IO (Either SessionError (Maybe (AbandonedRootedRelease session)))) ->
    IO (Either ModeError [IO (Either ModeError ())])
prepareMigrationReleaseCheckpoints session epoch plan readCheckpoint =
    withModeResult (fmap (either (Left . ModeSessionFailure) Right) (findUnresolvedSessionOperations session plan)) $ \rows ->
        fmap sequence (traverse preflight rows)
  where
    preflight row = do
        let (_, sid, operation, _, _, _) = unresolvedOperationFields row
        prepared <- prepareMigrationRootReleaseKernel session epoch row (readCheckpoint sid operation)
        pure $ case prepared of
            Left failure -> Left (ModeSessionFailure failure)
            Right Nothing -> Left (ModeOwnershipUnresolved "production" ("the unresolved migration operation has no exact checkpoint: " <> operation))
            Right (Just action) -> Right (fmap (either (Left . ModeSessionFailure) Right) action)

applyMigrationReleaseCheckpoints :: [IO (Either ModeError ())] -> IO (Either ModeError ())
applyMigrationReleaseCheckpoints = foldM (\previous action -> withModeResult (pure previous) (const action)) (Right ())

readSnapshotLocalReleaseCheckpoint ::
    ProtectedSession session ->
    Text ->
    Text ->
    Text ->
    Text ->
    SessionId ->
    Text ->
    Word64 ->
    Word64 ->
    IO (Either SessionError (Maybe (AbandonedRootedRelease session)))
readSnapshotLocalReleaseCheckpoint session project run plan frame sid operation generation fence
    | sessionIdText sid /= localReleaseSessionName project run store plan generation fence operation
    , sessionIdText sid /= localRecoverySessionName project run store plan generation operation =
        pure (Right Nothing)
    | otherwise = case localRecoveryCheckpointAddress project run store plan generation fence operation of
        Left failure -> pure (Left failure)
        Right (key, header) -> do
            observed <- readProtectedRecord session key
            pure $ case observed of
                Left failure -> Left (SessionStoreFailure failure)
                Right Nothing -> Right Nothing
                Right (Just record) -> do
                    (before, after) <- readLocalCheckpoint header record
                    Right (Just (AbandonedRootedRelease plan (sessionIdText sid) operation generation fence frame before after))
  where
    store = protectedStoreIdentityText (sessionStoreIdentity session)

    readLocalCheckpoint header record = either (Left . SessionRecordCorrupt) Right $ do
        if recordVersionWord (protectedRecordVersion record) == 1 then Right () else Left "the root release checkpoint version differs"
        body <- maybe (Left "the root release checkpoint has foreign coordinates") Right (ByteString.stripPrefix header (protectedRecordBytes record))
        (named, remainder) <- takeField body
        (before, successor) <- takeField remainder
        (after, trailing) <- takeField successor
        if named == TextEncoding.encodeUtf8 frame && ByteString.null trailing
            then Right (before, after)
            else Left "the root release checkpoint names another frame or has trailing fields"
    takeField = either (Left . Text.pack . handoffErrorMessage) Right . takeHandoffFrame

recordRecoveredResourceReleased ::
    ProtectedStore ->
    RecoveredResourceRelease scope planId id brokerGeneration ->
    IO (Either ModeError ())
recordRecoveredResourceReleased store settlement =
    case mkRecordKey rawKey of
        Left failure -> pure (Left (ModeStoreFailure failure))
        Right key -> runProtected store $ \session ->
            withModeResult (fmap (either (Left . ModeAuthorityFailure) Right) (validateAllocatedBrokerEpochKernel session epoch)) $ \() -> do
                observed <- readProtectedRecord session key
                case observed of
                    Left failure -> pure (Left (ModeStoreFailure failure))
                    Right Nothing -> pure (Left (ModeSnapshotMissing rawKey))
                    Right (Just record)
                        | protectedRecordBytes record `notElem` [ownedBytes, releasedBytes] ->
                            pure (Left (ModeSnapshotMismatch "owned recovery resource record" "different record"))
                        | otherwise -> do
                            recorded <- commitRecoveredResourceReleaseKernel session key releasedBytes
                            case recorded of
                                Left failure -> pure (Left (ModeMalformedRecord ("resource recovery release: " <> failure)))
                                Right () | protectedRecordBytes record == releasedBytes -> pure (Right ())
                                Right () -> do
                                    replaced <- compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion record)) releasedBytes
                                    pure (either (Left . ModeStoreFailure) (const (Right ())) replaced)
  where
    (epoch, rawKey, ownedBytes, releasedBytes) = recoveredReleaseCoordinates settlement

recoveredDestroySettledClosure ::
    BoundRunLease scope specDigest planDigest brokerGeneration ->
    VerifiedAllSessionsClosed scope planId ->
    RecoveredForestSettled scope planId brokerGeneration ->
    Either ModeError (ProjectClosureEvidence scope)
recoveredDestroySettledClosure lease sessions settled
    | allSessionsClosedPlanDigest sessions /= bound =
        Left (ModeSnapshotMismatch bound (allSessionsClosedPlanDigest sessions))
    | recoveredForestPlanDigest settled /= bound =
        Left (ModeSnapshotMismatch bound (recoveredForestPlanDigest settled))
    | null (recoveredForestFrameOrder settled) =
        Left (ModeClosureMismatch "non-empty recovered destroy forest" "empty forest")
    | otherwise = Right (ProjectClosureEvidence SettledDestroyClose (Just (brokerEpochWord (boundRunLeaseEpoch lease), boundRunLeaseRecordVersion lease)))
  where
    bound = boundRunLeasePlanDigest lease

withRehydratedSnapshotResourceSet ::
    ProtectedStore ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    BrokerEpoch brokerGeneration ->
    CurrentBrokerSessionAdmission scope planId brokerGeneration ->
    (forall recoveredPlanId. RehydratedResourceSet scope recoveredPlanId brokerGeneration -> IO (Either ModeError result)) ->
    IO (Either ModeError result)
withRehydratedSnapshotResourceSet store snapshot epoch admission =
    withRehydratedSnapshotResourceSetAtPlans CompleteSnapshotResources store snapshot epoch admission Map.empty

withRehydratedAbandonedHarnessResourceSet ::
    ProtectedStore ->
    AbandonedHarnessRun projectId runId specDigest planDigest planId brokerGeneration ->
    ( forall recoveredPlanId.
      RehydratedResourceSet (Harness projectId runId) recoveredPlanId brokerGeneration ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withRehydratedAbandonedHarnessResourceSet store reopened use =
    case abandonedHarnessAdmission reopened of
        Nothing -> pure (Left (ModeWrongRecoveryScope "open Harness resource recovery" "persisted closing"))
        Just admission ->
            withRehydratedSnapshotResourceSetAtPlans
                RecoveredHarnessPrefix
                store
                (abandonedHarnessSnapshot reopened)
                (abandonedHarnessBroker reopened)
                admission
                (abandonedHarnessChildPlans reopened)
                use

withRehydratedSnapshotResourceSetAtPlans ::
    SnapshotResourceExtent ->
    ProtectedStore ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    BrokerEpoch brokerGeneration ->
    CurrentBrokerSessionAdmission scope planId brokerGeneration ->
    Map.Map Text Text ->
    (forall recoveredPlanId. RehydratedResourceSet scope recoveredPlanId brokerGeneration -> IO (Either ModeError result)) ->
    IO (Either ModeError result)
withRehydratedSnapshotResourceSetAtPlans extent store snapshot epoch admission childPlans use
    | admissionPlanDigest admission /= planSnapshotPlanDigest snapshot =
        pure (Left (ModeSnapshotMismatch (planSnapshotPlanDigest snapshot) (admissionPlanDigest admission)))
    | admissionBrokerGeneration admission /= brokerEpochWord epoch =
        pure (Left (ModeEvidenceMismatch "resource recovery broker" (showWord (brokerEpochWord epoch)) (showWord (admissionBrokerGeneration admission))))
    | otherwise = do
        prepared <- runProtected store $ \session ->
            withModeResult (fmap (either (Left . ModeAuthorityFailure) Right) (validateAllocatedBrokerEpochKernel session epoch)) $ \() ->
                case resourceMembershipSnapshot session snapshot of
                    Left failure -> pure (Left failure)
                    Right canonical -> withPersistedBoundPlanSnapshotKernel canonical $ \bound _ -> do
                        exact <- verifySnapshotResources extent session canonical bound childPlans $ \set ->
                            fmap (either (Left . ModeSessionFailure) Right) (withRehydratedResourceSet session epoch set use)
                        either (pure . Left) id exact
        case prepared of
            Left failure -> pure (Left failure)
            Right action -> action

{- | Cancel an incomplete migration for a typed down/destroy invocation.

The old binding is restored first.  A retry also accepts that exact restored
binding and repairs the revision kind, while every differing lease remains
untouched.
-}
cancelIncompletePlanMigrationForTeardown ::
    ProjectVerb verb ->
    BrokerEpoch brokerGeneration ->
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    FrozenMigrationRunLease projectId oldSpecDigest oldPlanDigest newSpecDigest newPlanDigest brokerGeneration ->
    IO (Either ModeError (BoundRunLease (Production projectId) oldSpecDigest oldPlanDigest brokerGeneration))
cancelIncompletePlanMigrationForTeardown verb recoveryEpoch session project frozen =
    cancelIncompleteMigrationUsing (withOrdinaryProjectAdmission session project) verb recoveryEpoch session project frozen

cancelIncompleteMigrationUsing ::
    ( IO (Either ModeError (BoundRunLease (Production projectId) oldSpecDigest oldPlanDigest brokerGeneration)) ->
      IO (Either ModeError (BoundRunLease (Production projectId) oldSpecDigest oldPlanDigest brokerGeneration))
    ) ->
    ProjectVerb verb ->
    BrokerEpoch brokerGeneration ->
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    FrozenMigrationRunLease projectId oldSpecDigest oldPlanDigest newSpecDigest newPlanDigest brokerGeneration ->
    IO (Either ModeError (BoundRunLease (Production projectId) oldSpecDigest oldPlanDigest brokerGeneration))
cancelIncompleteMigrationUsing admit verb recoveryEpoch session project frozen
    | not isTeardown = pure (Left (ModeWrongRecoveryScope "down-or-destroy" "up"))
    | brokerEpochWord recoveryEpoch /= epoch =
        pure (Left (ModeEpochMismatch epoch (brokerEpochWord recoveryEpoch)))
    | leaseLocationProjectName location /= installedProjectName project =
        pure (Left (ModeSnapshotMismatch (installedProjectName project) (leaseLocationProjectName location)))
    | leaseLocationStoreIdentity location /= protectedStoreIdentityText (sessionStoreIdentity session) =
        pure (Left (ModeSnapshotMismatch "frozen migration store" "different protected store"))
    | otherwise = admit $
        withModeResult (readOpenRevisionKindForKey session project (runIdentityKey run)) $ \revision ->
            case revision of
                NormalRevision -> readLease verifyRestored
                _ -> case validateIncompleteMigrationKey key revision of
                    Left failure -> pure (Left failure)
                    Right () -> readLease restore
  where
    FrozenMigrationRunLease run location key setDigest oldSpec oldPlan newSpec newPlan epoch = frozen
    recordKey = leaseLocationLeaseKey location
    oldBinding = LeaseBound epoch oldSpec oldPlan
    frozenBinding = LeaseFrozen epoch (stableMigrationKeyText key) setDigest oldSpec oldPlan newSpec newPlan
    isTeardown = case verb of
        ProjectUp -> False
        ProjectDown -> True
        ProjectDestroy -> True

    readLease use = do
        observed <- readProtectedRecord session recordKey
        case observed of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right Nothing -> pure (Left (ModeLeaseMissing (runIdentityText run)))
            Right (Just record) ->
                case decodeLease (protectedRecordBytes record) of
                    Nothing -> pure (Left (ModeMalformedRecord (recordKeyText recordKey)))
                    Just state -> use record state

    verifyRestored record state
        | state == oldBinding = pure (Right (restoredLease (protectedRecordVersion record)))
        | otherwise = pure (Left (ModeWrongRecoveryScope "incomplete-migration" (openRevisionKindName NormalRevision)))

    restore record state
        | state == oldBinding = finish (protectedRecordVersion record)
        | state == frozenBinding = do
            written <-
                compareAndSwapProtectedRecord
                    session
                    recordKey
                    (ExpectVersion (protectedRecordVersion record))
                    (encodeLease oldBinding)
            either (pure . Left . ModeStoreFailure) finish written
        | otherwise = pure (Left (ModeSnapshotMismatch "frozen migration lease" "different durable lease"))

    restoredLease leaseVersion = BoundRunLease run location oldSpec oldPlan recoveryEpoch leaseVersion ExistingBinding
    finish leaseVersion = do
        recorded <- writeOpenRevisionMigrationAt session project (runIdentityKey run) NormalRevision
        pure (restoredLease leaseVersion <$ recorded)

{- | The activation barrier: proof that the lineage switch committed.

It is indexed by /both/ plan digests, so a barrier minted for one migration
cannot authorize another's activation. Its constructor is private and
'commitMigrationActivation' and 'withCompletedMigrationRecovery' produce it.
-}
data PlanMigrationBarrier projectId oldPlanDigest newPlanDigest
    = PlanMigrationBarrier StableMigrationKey RunKey Text Text Text

type role PlanMigrationBarrier nominal nominal nominal

instance Show (PlanMigrationBarrier projectId oldPlanDigest newPlanDigest) where
    show (PlanMigrationBarrier key run setDigest old new) =
        "PlanMigrationBarrier "
            <> show key
            <> " "
            <> show run
            <> " "
            <> show setDigest
            <> " "
            <> show old
            <> " -> "
            <> show new

migrationBarrierKey ::
    PlanMigrationBarrier projectId oldPlanDigest newPlanDigest -> StableMigrationKey
migrationBarrierKey (PlanMigrationBarrier key _ _ _ _) = key

migrationBarrierRecordSetDigest :: PlanMigrationBarrier projectId oldPlanDigest newPlanDigest -> Text
migrationBarrierRecordSetDigest (PlanMigrationBarrier _ _ digest _ _) = digest

migrationBarrierOldPlanDigest ::
    PlanMigrationBarrier projectId oldPlanDigest newPlanDigest -> Text
migrationBarrierOldPlanDigest (PlanMigrationBarrier _ _ _ old _) = old

migrationBarrierNewPlanDigest ::
    PlanMigrationBarrier projectId oldPlanDigest newPlanDigest -> Text
migrationBarrierNewPlanDigest (PlanMigrationBarrier _ _ _ _ new) = new

{- | Commit the migrated lease and completed revision in one redo transaction.

The descriptor pins the exact frozen lease and incomplete revision, including
their versions and bytes. Production admission finishes any applying descriptor
before classifying either record. Retry returns the same barrier from the exact
completed pair. An exact lease-only commit written by an older binary can still
be repaired by retrying with its frozen capability.
-}
commitMigrationActivation ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    FrozenMigrationRunLease
        projectId
        oldSpecDigest
        oldPlanDigest
        newSpecDigest
        newPlanDigest
        brokerGeneration ->
    BrokerEpoch brokerGeneration ->
    IO
        ( Either
            ModeError
            ( BoundRunLease (Production projectId) newSpecDigest newPlanDigest brokerGeneration
            , PlanMigrationBarrier projectId oldPlanDigest newPlanDigest
            )
        )
commitMigrationActivation session project frozen epoch =
    withOrdinaryProjectAdmission session project $
        withModeResult (pure validateOrigin) $ \() ->
            withRecordKey (migrationKeyForRunKey project runKey) $ \revisionKey ->
                withModeResult (readRequired revisionKey) $ \revision ->
                    withModeResult (readRequired leaseKey) $ \lease ->
                        case (decodeRevisionKind (protectedRecordBytes revision), decodeLease (protectedRecordBytes lease)) of
                            (Nothing, _) -> pure (Left (ModeMalformedRecord (recordKeyText revisionKey)))
                            (_, Nothing) -> pure (Left (ModeMalformedRecord (recordKeyText leaseKey)))
                            (Just kind, Just state)
                                | state == frozenState && kind == incomplete ->
                                    withModeResult validateCommit $ \() -> publish revisionKey revision lease
                                | state == migratedState && kind == completed ->
                                    withModeResult validateCommit $ \() -> pure (Right (issued (protectedRecordVersion lease)))
                                | state == migratedState && kind == incomplete ->
                                    -- Older binaries could publish these two records separately.
                                    withModeResult validateCommit $ \() ->
                                        fmap (issued (protectedRecordVersion lease) <$) $
                                            recordOpenRevisionMigrationForKey session project runKey completed
                                | kind /= incomplete && kind /= completed ->
                                    pure (Left (ModeWrongRecoveryScope "migration commit" (openRevisionKindName kind)))
                                | otherwise ->
                                    pure (Left (ModeSnapshotMismatch "migration commit lease" "different durable lease"))
  where
    FrozenMigrationRunLease run location key setDigest oldSpec oldPlan newSpec newPlan frozenEpoch = frozen
    runKey = runIdentityKey run
    leaseKey = leaseLocationLeaseKey location
    keyText = stableMigrationKeyText key
    incomplete = IncompleteMigration keyText
    completed = CompletedMigration keyText
    frozenState = LeaseFrozen frozenEpoch keyText setDigest oldSpec oldPlan newSpec newPlan
    migratedState = LeaseMigrated frozenEpoch keyText setDigest oldSpec oldPlan newSpec newPlan
    validateOrigin
        | leaseLocationProjectName location /= installedProjectName project =
            Left (ModeSnapshotMismatch (leaseLocationProjectName location) (installedProjectName project))
        | leaseLocationStoreIdentity location /= protectedStoreIdentityText (sessionStoreIdentity session) =
            Left (ModeSnapshotMismatch "frozen migration store" "different protected store")
        | brokerEpochWord epoch /= frozenEpoch = Left (ModeEpochMismatch frozenEpoch (brokerEpochWord epoch))
        | otherwise = Right ()

    validateCommit = do
        allocated <- validateAllocatedBrokerEpochKernel session epoch
        case allocated of
            Left failure -> pure (Left (ModeAuthorityFailure failure))
            Right () -> validateFrozenCommitState session project frozen

    readRequired recordKey = do
        observed <- readProtectedRecord session recordKey
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right Nothing | recordKey == leaseKey -> Left (ModeLeaseMissing (runIdentityText run))
            Right Nothing -> Left (ModeWrongRecoveryScope "migration commit" "normal revision")
            Right (Just record) -> Right record

    publish revisionKey revision lease = do
        coordinator <- Transaction.ensureTransactionCoordinator session oldPlan
        case coordinator of
            Left failure -> pure (Left (ModeSessionFailure (SessionRecordCorrupt (Transaction.transactionErrorMessage failure))))
            Right permit ->
                withModeResult
                    ( runProductionModeTransaction
                        session
                        oldPlan
                        permit
                        Transaction.TxnCommitProductionMigration
                        [ Transaction.productionLeaseTransactionTarget leaseKey lease (encodeLease migratedState)
                        , Transaction.productionMigrationRevisionTransactionTarget revisionKey revision (encodeRevisionKind completed)
                        ]
                    )
                    $ \() -> fmap (fmap (issued . protectedRecordVersion)) (readRequired leaseKey)

    issued leaseVersion =
        ( BoundRunLease run location newSpec newPlan epoch leaseVersion MigratedBinding
        , PlanMigrationBarrier key runKey setDigest oldPlan newPlan
        )

validateFrozenCommitState ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    FrozenMigrationRunLease projectId oldSpecDigest oldPlanDigest newSpecDigest newPlanDigest brokerGeneration ->
    IO (Either ModeError ())
validateFrozenCommitState session project frozen = do
    candidate <- readProspectiveSnapshot session project key
    case candidate of
        Left failure -> pure (Left failure)
        Right (spec, plan, _config, _bytes)
            | (spec, plan) /= (newSpec, newPlan) ->
                pure (Left (ModeSnapshotMismatch (newSpec <> "/" <> newPlan) (spec <> "/" <> plan)))
            | otherwise -> withModeResult readSetDigest $ \observedDigest ->
                pure $
                    if observedDigest == setDigest
                        then Right ()
                        else Left (ModeSnapshotMismatch setDigest observedDigest)
  where
    FrozenMigrationRunLease run location key setDigest oldSpec oldPlan newSpec newPlan epoch = frozen
    readSetDigest = verifyPlanSnapshotInSession
        session
        (leaseLocationSnapshotKey location)
        run
        (installedProjectName project)
        (protectedStoreIdentityText (sessionStoreIdentity session))
        $ \snapshot ->
            if (planSnapshotSpecDigest snapshot, planSnapshotPlanDigest snapshot) /= (oldSpec, oldPlan)
                then pure (Left (ModeSnapshotMismatch "commit old snapshot" "different snapshot"))
                else withVerifiedResourceRecordSetFromSnapshot session epoch snapshot recordSetDigest

{- | Activate the migrated plan: the last gate before the new revision may open
a session.

§ EE: "'activateMigratedPlan' must consume that barrier, the exact new-bound
lease\/active revision, local plan\/binding, and complete set before exposing a
journal or preparation authority. It rechecks that no old session remains Open
and jointly yields the new revision's 'CurrentBrokerSessionAdmission'."

So it takes the barrier and the new lease, checks they name the same candidate,
and then — the load-bearing recheck — runs the recorded-session interpreter over
the __old__ revision's plan digest. An old session still Open is exactly the
state that must not be able to reach the new revision's admission, and the
interpreter is what both proves and settles it. The admission it returns is the
new revision's, minted from the new plan's own complete sets.
-}
activateMigratedPlan ::
    ProtectedSession session ->
    PlanMigrationBarrier projectId oldPlanDigest newPlanDigest ->
    BoundRunLease scope newSpecDigest newPlanDigest brokerGeneration ->
    BrokerEpoch brokerGeneration ->
    ProjectPlan scope newSpecDigest newPlanId configId cfg ->
    PlanDigestBinding scope newSpecDigest newPlanDigest newPlanId ->
    RehydratedResourceSet scope oldPlanId brokerGeneration ->
    IO (Either ModeError (CurrentBrokerSessionAdmission scope newPlanDigest brokerGeneration))
activateMigratedPlan session barrier bound epoch plan binding rehydrated =
    if canonicalPlanSnapshotDigest (projectPlanCanonicalSnapshotKernel plan)
        /= migrationBarrierNewPlanDigest barrier
        then pure (Left (ModeSnapshotMismatch (migrationBarrierNewPlanDigest barrier) (canonicalPlanSnapshotDigest (projectPlanCanonicalSnapshotKernel plan))))
        else
            if planDigestBindingDigestKernel binding /= migrationBarrierNewPlanDigest barrier
                then pure (Left (ModeSnapshotMismatch (migrationBarrierNewPlanDigest barrier) (planDigestBindingDigestKernel binding)))
                else activateMigratedPlanConfigless session barrier bound epoch rehydrated

activateMigratedPlanConfigless ::
    ProtectedSession session ->
    PlanMigrationBarrier projectId oldPlanDigest newPlanDigest ->
    BoundRunLease scope newSpecDigest newPlanDigest brokerGeneration ->
    BrokerEpoch brokerGeneration ->
    RehydratedResourceSet scope oldPlanId brokerGeneration ->
    IO (Either ModeError (CurrentBrokerSessionAdmission scope newPlanDigest brokerGeneration))
activateMigratedPlanConfigless session barrier bound epoch rehydrated =
    withOrdinaryProjectAdmissionForName session (leaseLocationProjectName (boundRunLeaseLocation bound)) $
        activateMigratedPlanConfiglessWhileAdmitted Nothing session barrier bound epoch rehydrated

activateMigratedPlanConfiglessWhileAdmitted ::
    Maybe MigrationReverseIntent ->
    ProtectedSession session ->
    PlanMigrationBarrier projectId oldPlanDigest newPlanDigest ->
    BoundRunLease scope newSpecDigest newPlanDigest brokerGeneration ->
    BrokerEpoch brokerGeneration ->
    RehydratedResourceSet scope oldPlanId brokerGeneration ->
    IO (Either ModeError (CurrentBrokerSessionAdmission scope newPlanDigest brokerGeneration))
activateMigratedPlanConfiglessWhileAdmitted saved session barrier bound epoch rehydrated =
    proceed
  where
    proceed
        | boundRunLeasePlanDigest bound /= migrationBarrierNewPlanDigest barrier =
            pure
                ( Left
                    ( ModeSnapshotMismatch
                        (migrationBarrierNewPlanDigest barrier)
                        (boundRunLeasePlanDigest bound)
                    )
                )
        | brokerEpochWord (boundRunLeaseEpoch bound) /= brokerEpochWord epoch =
            pure (Left (ModeEpochMismatch (brokerEpochWord (boundRunLeaseEpoch bound)) (brokerEpochWord epoch)))
        | Left failure <- verifyMigrationBarrierResources saved (migrationBarrierRecordSetDigest barrier) rehydrated =
            pure (Left failure)
        | otherwise = do
            -- Settle the old revision's sessions first. Until this succeeds there
            -- is no admission for the new revision at all.
            oldSettled <- settleRevision session epoch (migrationBarrierOldPlanDigest barrier)
            case oldSettled of
                Left failure -> pure (Left failure)
                Right () -> settleAndAdmit session epoch (migrationBarrierNewPlanDigest barrier)

{- | Drive one revision's recorded sessions to Closed, discarding the admission.

Used for the __old__ revision at freeze and activation: what matters is that nothing
of it is still Open, not that it can be admitted. The admission it necessarily
produces on the way is dropped rather than returned, so there is no value a
caller could present as the old revision's authority.
-}
settleRevision ::
    ProtectedSession session ->
    BrokerEpoch brokerGeneration ->
    Text ->
    IO (Either ModeError ())
settleRevision session epoch planDigest = do
    admitted <- settleAndAdmit session epoch planDigest
    pure (fmap discard admitted)
  where
    -- The indices are irrelevant here precisely because the value is dropped;
    -- naming them keeps the ambiguity from leaking into the caller.
    discard ::
        CurrentBrokerSessionAdmission (Production ()) () brokerGeneration -> ()
    discard _ = ()

{- | The fence → manifest → interpret → admit chain over one plan digest.

It is the same chain 'withAbandonedHarnessRun' runs, factored out because the
activation transition needs it for two different revisions.
-}
settleAndAdmit ::
    forall session scope planId brokerGeneration.
    ProtectedSession session ->
    BrokerEpoch brokerGeneration ->
    Text ->
    IO (Either ModeError (CurrentBrokerSessionAdmission scope planId brokerGeneration))
settleAndAdmit session epoch planDigest = do
    preflight <- verifyNoUnknownSessionOperations session planDigest
    case preflight of
        Left failure -> pure (Left (ModeSessionFailure failure))
        Right () -> do
            journalForFence <- openProjectJournal session planDigest
            fenced <- case journalForFence of
                Left failure -> pure (Left failure)
                Right permit -> fenceOldPermits session permit
            case fenced of
                Left failure -> pure (Left (ModeSessionFailure failure))
                Right fencedPermits -> do
                    manifested <- verifySessionManifest session planDigest
                    case manifested of
                        Left failure -> pure (Left (ModeSessionFailure failure))
                        Right manifest -> do
                            journal <- openProjectJournal session planDigest
                            case journal of
                                Left failure -> pure (Left (ModeSessionFailure failure))
                                Right (permit :: ProjectPermit scope planId) -> do
                                    driven <-
                                        interpretRecordedSessions session epoch manifest fencedPermits permit
                                    case driven of
                                        Left failure -> pure (Left (ModeSessionFailure failure))
                                        Right (interpreted, _spent) -> do
                                            admitted <-
                                                admitCurrentBroker session epoch manifest fencedPermits interpreted
                                            pure (either (Left . ModeSessionFailure) Right admitted)

data CompletedMigrationRecoveryProfile projectId newSpecDigest newPlanDigest brokerGeneration
    = CompletedMigrationRecoveryProfile StableMigrationKey Text Text Text Text Text ByteString Word64

type role CompletedMigrationRecoveryProfile nominal nominal nominal nominal

{- | Reconstruct the configful local plan named by a completed migration.
The stable key and candidate bytes come exclusively from protected recovery
state; caller config and drafts are admitted only when they reproduce those
exact bytes.
-}
withCompletedMigrationPlan ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    CompletedMigrationRecoveryProfile projectId newSpecDigest newPlanDigest brokerGeneration ->
    BoundRunLease (Production projectId) newSpecDigest newPlanDigest brokerGeneration ->
    ProjectCodec (Production projectId) newSpecDigest cfg ->
    VerifiedConfigWire (Production projectId) configDigest configId ->
    ValidatedConfig (Production projectId) newSpecDigest configId (cfg (Production projectId)) ->
    NonEmpty (PlanDraft (Production projectId) newSpecDigest (cfg (Production projectId))) ->
    ( forall oldPlanDigest planId.
      PlanMigrationBarrier projectId oldPlanDigest newPlanDigest ->
      ProjectPlan (Production projectId) newSpecDigest planId configId cfg ->
      PlanDigestBinding (Production projectId) newSpecDigest newPlanDigest planId ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withCompletedMigrationPlan session project recovered bound _codec wire config drafts use =
    withCompletedMigrationRecovery session project bound $ \current barrier _candidateSnapshot _oldSnapshot _rehydrated -> do
        let CompletedMigrationRecoveryProfile key profileProject profileStore spec plan configDigest bytes epoch = recovered
            CompletedMigrationRecoveryProfile currentKey currentProject currentStore currentSpec currentPlan currentConfig currentBytes currentEpoch = current
            suppliedKey = stableMigrationKeyText key
            committedKey = stableMigrationKeyText (migrationBarrierKey barrier)
        loaded <-
            if suppliedKey == committedKey
                then readProspectiveSnapshot session project (migrationBarrierKey barrier)
                else pure (Left (ModeSnapshotMismatch suppliedKey committedKey))
        case loaded of
            Left failure -> pure (Left failure)
            Right (observedSpec, observedPlan, observedConfig, observedBytes)
                | profileProject /= installedProjectName project || profileStore /= protectedStoreIdentityText (sessionStoreIdentity session) ->
                    pure (Left (ModeSnapshotMismatch "completed recovery origin" "different project or store"))
                | (spec, plan, configDigest, bytes) /= (observedSpec, observedPlan, observedConfig, observedBytes) ->
                    pure (Left (ModeSnapshotMismatch "completed recovery candidate" "changed prospective snapshot"))
                | verifiedConfigDigest wire /= configDigest ->
                    pure (Left (ModeSnapshotMismatch configDigest (verifiedConfigDigest wire)))
                | (stableMigrationKeyText currentKey, currentProject, currentStore, currentSpec, currentPlan, currentConfig, currentBytes, currentEpoch)
                    /= (stableMigrationKeyText key, profileProject, profileStore, spec, plan, configDigest, bytes, epoch) ->
                    pure (Left (ModeSnapshotMismatch "completed recovery profile" "different recovery opening"))
                | otherwise ->
                    case withCompletedMigrationProjectPlanKernel
                        "production"
                        epoch
                        profileProject
                        profileStore
                        plan
                        configDigest
                        bytes
                        config
                        drafts
                        (\candidate binding -> use barrier candidate binding) of
                        Left failure -> pure (Left (ModeInvalidIdentity (Text.pack (show failure))))
                        Right action -> action

{- | The configless post-CAS recovery path.

§ EE: "A post-CAS restart selects completed recovery ... 'withCompletedMigrationRecovery'
uses the same non-secret protected snapshot data for configless teardown."

It is reachable only from a run whose recorded kind is 'CompletedMigration', and
it loads the candidate back under the durable stable key named by that record —
never a digest inferred from the current config, which may have been edited or
removed. What it yields is the barrier, so the caller can drive the activation
through with the destroy-only authority a recovery holds; it yields no profile,
no plan, and no route to @up@.

Only @oldPlanDigest@ is bound generatively, and the asymmetry is deliberate. The
superseded revision is the one recovery can name from /nothing but/ the durable
key, so nothing the caller holds may be substituted for it. The new revision is
the caller's own bound lease — it is what recovery is activating /towards/ — so
its index is the caller's, and 'activateMigratedPlan' still compares the two
digests at the term level before admitting anything.
-}
withCompletedMigrationRecovery ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    BoundRunLease
        scope
        newSpecDigest
        newPlanDigest
        brokerGeneration ->
    ( forall oldSpecDigest oldPlanDigest oldPlanId.
      CompletedMigrationRecoveryProfile projectId newSpecDigest newPlanDigest brokerGeneration ->
      PlanMigrationBarrier projectId oldPlanDigest newPlanDigest ->
      VerifiedPlanSnapshot scope newSpecDigest newPlanDigest ->
      VerifiedPlanSnapshot scope oldSpecDigest oldPlanDigest ->
      RehydratedResourceSet scope oldPlanId brokerGeneration ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withCompletedMigrationRecovery session project bound use =
    withOrdinaryProjectAdmission session project $
        withCompletedMigrationRecoveryWhileAdmitted Nothing session project bound use

withCompletedMigrationRecoveryWhileAdmitted ::
    Maybe MigrationReverseIntent ->
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    BoundRunLease
        scope
        newSpecDigest
        newPlanDigest
        brokerGeneration ->
    ( forall oldSpecDigest oldPlanDigest oldPlanId.
      CompletedMigrationRecoveryProfile projectId newSpecDigest newPlanDigest brokerGeneration ->
      PlanMigrationBarrier projectId oldPlanDigest newPlanDigest ->
      VerifiedPlanSnapshot scope newSpecDigest newPlanDigest ->
      VerifiedPlanSnapshot scope oldSpecDigest oldPlanDigest ->
      RehydratedResourceSet scope oldPlanId brokerGeneration ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withCompletedMigrationRecoveryWhileAdmitted saved session project bound use = do
    if leaseLocationProjectName location /= installedProjectName project
        then
            pure
                ( Left
                    ( ModeSnapshotMismatch
                        (leaseLocationProjectName location)
                        (installedProjectName project)
                    )
                )
        else
            if leaseLocationStoreIdentity location /= observedStoreIdentity
                then
                    pure
                        ( Left
                            ( ModeSnapshotMismatch
                                (leaseLocationStoreIdentity location)
                                observedStoreIdentity
                            )
                        )
                else do
                    kind <- readOpenRevisionKindForKey session project runKey
                    case kind of
                        Left failure -> pure (Left failure)
                        Right (CompletedMigration key) ->
                            withRecordKey (leaseKeyForRunKey project runKey) $ \recordKey -> do
                                observed <- readProtectedRecord session recordKey
                                case observed of
                                    Left failure -> pure (Left (ModeStoreFailure failure))
                                    Right Nothing ->
                                        pure (Left (ModeLeaseMissing (runKeyText runKey)))
                                    Right (Just record) ->
                                        case decodeLease (protectedRecordBytes record) of
                                            Nothing ->
                                                pure
                                                    ( Left
                                                        (ModeMalformedRecord (recordKeyText recordKey))
                                                    )
                                            -- The lease is bound to the candidate, so the old plan
                                            -- digest is recovered from the stable key rather than from
                                            -- any config.
                                            Just (LeaseMigrated _ recordedKey _ _ _ _ _)
                                                | recordedKey /= key -> pure (Left (ModeSnapshotMismatch key recordedKey))
                                            Just leaseState
                                                | Just (recordedEpoch, _, _, _) <- completedLeaseView leaseState
                                                , brokerEpochWord (boundRunLeaseEpoch bound) /= recordedEpoch ->
                                                    pure (Left (ModeSnapshotMismatch (showWord recordedEpoch) (showWord (brokerEpochWord (boundRunLeaseEpoch bound)))))
                                                | Just (_, recordedSpec, recordedPlan, _) <- completedLeaseView leaseState
                                                , (boundRunLeaseSpecDigest bound, boundRunLeasePlanDigest bound) /= (recordedSpec, recordedPlan) ->
                                                    pure
                                                        ( Left
                                                            ( ModeSnapshotMismatch
                                                                (recordedSpec <> "/" <> recordedPlan)
                                                                (boundRunLeaseSpecDigest bound <> "/" <> boundRunLeasePlanDigest bound)
                                                            )
                                                        )
                                                | Just (recordedEpoch, recordedSpec, recordedPlan, recordedBarrierDigest) <- completedLeaseView leaseState ->
                                                    case oldPlanFromStableKey key of
                                                        Nothing -> pure (Left (ModeMalformedRecord key))
                                                        Just oldPlan -> do
                                                            let stableKey = StableMigrationKey key
                                                            candidate <- readProspectiveSnapshot session project stableKey
                                                            case candidate of
                                                                Left failure -> pure (Left failure)
                                                                Right (spec, plan, config, bytes)
                                                                    | (spec, plan) /= (recordedSpec, recordedPlan) ->
                                                                        pure (Left (ModeSnapshotMismatch (recordedSpec <> "/" <> recordedPlan) (spec <> "/" <> plan)))
                                                                    | otherwise ->
                                                                        verifyPlanSnapshotInSession
                                                                            session
                                                                            (leaseLocationSnapshotKey location)
                                                                            (boundRunLeaseIdentity bound)
                                                                            (installedProjectName project)
                                                                            observedStoreIdentity
                                                                            $ \oldSnapshot ->
                                                                                if planSnapshotPlanDigest oldSnapshot /= oldPlan
                                                                                    then pure (Left (ModeSnapshotMismatch oldPlan (planSnapshotPlanDigest oldSnapshot)))
                                                                                    else do
                                                                                        exact <- withVerifiedResourceRecordSetFromSnapshot session recordedEpoch oldSnapshot $ \set -> do
                                                                                            let digest = maybe (recordSetDigest set) id recordedBarrierDigest
                                                                                            rebound <-
                                                                                                withRehydratedResourceSet session (boundRunLeaseEpoch bound) set $ \resources ->
                                                                                                    withModeResult (pure (verifyMigrationBarrierResources saved digest resources)) $ \() ->
                                                                                                        use
                                                                                                            (CompletedMigrationRecoveryProfile stableKey (installedProjectName project) observedStoreIdentity spec plan config bytes recordedEpoch)
                                                                                                            (PlanMigrationBarrier stableKey runKey digest oldPlan recordedPlan)
                                                                                                            (VerifiedPlanSnapshot runKey (installedProjectName project) observedStoreIdentity (planSnapshotRevision oldSnapshot) spec plan (Just (CanonicalMaterial config bytes)))
                                                                                                            oldSnapshot
                                                                                                            resources
                                                                                            either (pure . Left . ModeSessionFailure) id rebound
                                                                                        either (pure . Left) id exact
                                            Just other ->
                                                pure
                                                    ( Left
                                                        ( ModeLeaseNotBindable
                                                            (runKeyText runKey)
                                                            (leaseStateName other)
                                                        )
                                                    )
                        Right other ->
                            pure
                                ( Left
                                    ( ModeWrongRecoveryScope
                                        "completed-migration"
                                        (openRevisionKindName other)
                                    )
                                )
  where
    location = boundRunLeaseLocation bound
    runKey = runIdentityKey (boundRunLeaseIdentity bound)
    observedStoreIdentity = protectedStoreIdentityText (sessionStoreIdentity session)
    completedLeaseView (LeaseBound epoch spec plan) = Just (epoch, spec, plan, Nothing)
    completedLeaseView (LeaseMigrated epoch _key digest _oldSpec _oldPlan spec plan) =
        Just (epoch, spec, plan, Just digest)
    completedLeaseView _ = Nothing

-- | The old plan digest a stable migration key names: @\<run\>.\<old\>.\<new\>@.
oldPlanFromStableKey :: Text -> Maybe Text
oldPlanFromStableKey raw = case Text.splitOn "." raw of
    [_run, old, _new] | not (Text.null old) -> Just old
    _ -> Nothing

openRevisionKindName :: OpenRevisionKind -> Text
openRevisionKindName kind = case kind of
    NormalRevision -> "normal revision"
    IncompleteMigration key -> "incomplete migration " <> key
    CompletedMigration key -> "completed migration " <> key

prospectiveKey :: InstalledProjectIdentity projectId -> StableMigrationKey -> Either ModeError RecordKey
prospectiveKey project = prospectiveKeyForName (installedProjectName project)

prospectiveKeyForName :: Text -> StableMigrationKey -> Either ModeError RecordKey
prospectiveKeyForName project key = do
    name <- either (Left . ModeStoreFailure) Right (mkRecordName ("migration:" <> stableMigrationKeyDigest key))
    storeKey
        ( "prospective."
            <> project
            <> "."
            <> name
        )

stableMigrationKeyDigest :: StableMigrationKey -> Text
stableMigrationKeyDigest =
    Text.pack
        . show
        . (Hash.hash :: ByteString -> Hash.Digest Hash.SHA256)
        . TextEncoding.encodeUtf8
        . stableMigrationKeyText

-- Composite root brackets --------------------------------------------------------------

{- | Everything the Production bracket established: the the operator-root-and-command-authority phase root authority,
the held project-wide mode, and the recorded unbound lease.
-}
data ProductionRoot projectId brokerGeneration verb = ProductionRoot
    { productionRootAuthority ::
        RootInvocationAuthority (Production projectId) brokerGeneration verb
    , productionRootModeLease :: ProjectModeLease projectId ProductionMode brokerGeneration
    , productionRootUnboundLease :: UnboundRunLease (Production projectId) brokerGeneration
    }

type role ProductionRoot nominal nominal nominal

{- | The composite Production root bracket: it runs the the operator-root-and-command-authority phase verifier
*inside* the protected mode transaction, so no intermediate state is exposed and
a Harness opener cannot interleave.

Production mode is acquired if absent and **retained** if already held by this
project — that is what makes @down@ keep the exclusion — and it is refused when a
harness run holds the mode.
-}
withProductionRoot ::
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    ProjectVerb verb ->
    ( forall (brokerGeneration :: Type).
      ProductionRoot projectId brokerGeneration verb ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withProductionRoot store project verb use = mask $ \restore -> do
    -- The transaction runs under the exclusive entry and then releases it: the
    -- entry protects the mode/lease decision, not the whole lifecycle run.
    let rearmClosed = case verb of ProjectUp -> True; ProjectDown -> False; ProjectDestroy -> False
    prepared <-
        runProtected store $ \session -> do
            withOrdinaryProjectAdmission session project $ do
                operator <- verifyOsPrincipal session
                case operator of
                    Left failure -> pure (Left (ModeAuthorityFailure failure))
                    Right authorized ->
                        withModeResult (preflightProductionRoot store session project rearmClosed) $ \() ->
                            withFreshEpoch session project $ \epoch ->
                                withVerifiedRoot
                                    ProductionRootScope
                                    session
                                    project
                                    authorized
                                    epoch
                                    verb
                                    $ \root -> do
                                        acquired <- acquireProductionMode session project epoch
                                        case acquired of
                                            Left failure -> pure (Left failure)
                                            Right modeLease -> do
                                                recorded <-
                                                    recordUnboundLease
                                                        store
                                                        session
                                                        project
                                                        (ProductionRunIdentity productionRunKey)
                                                        epoch
                                                        rearmClosed
                                                case recorded of
                                                    Left failure -> pure (Left failure)
                                                    Right unbound ->
                                                        pure
                                                            ( Right
                                                                ( SomeProductionRoot
                                                                    (ProductionRoot root modeLease unbound)
                                                                )
                                                            )
    case prepared of
        Left failure -> pure (Left failure)
        Right (SomeProductionRoot root) -> do
            let closeUnbound :: IO (Either ModeError ())
                closeUnbound = do
                    authorized <- authorizeProductionPreEffect root
                    case authorized of
                        Left failure -> pure (Left failure)
                        Right closure ->
                            runProtected store (\session -> releaseProductionMode session project closure)
            result <- restore (use root) `onException` closeUnbound
            case result of
                Left original -> do
                    -- A failed pre-effect release leaves Production mode held, so
                    -- it is reported together with the failure that caused it.
                    closed <- closeUnbound
                    pure $ case closed of
                        Right () -> Left original
                        Left releaseFailure ->
                            Left
                                ( ModeEvidenceMismatch
                                    "Production pre-effect release after a failed invocation"
                                    (Text.pack (show original))
                                    (Text.pack (show releaseFailure))
                                )
                Right _ -> pure result

{- | A production root whose broker generation index is hidden, so the
transaction that mints it can complete before the continuation runs.
-}
data SomeProductionRoot projectId verb
    = forall brokerGeneration. SomeProductionRoot (ProductionRoot projectId brokerGeneration verb)

{- | Production's lease name. Production has one logical invocation lease per
broker generation rather than a generated run identity.
-}
productionRunKey :: RunKey
productionRunKey = RunKey "production"

{- | Is this the reserved Production invocation lease rather than a harness run?

'withFreshRunId' only ever mints @run-\<hex\>@, so the reserved name cannot collide
with a generated run identity, and the distinction is structural rather than a
naming convention two call sites could disagree about.
-}
isProductionRunKey :: RunKey -> Bool
isProductionRunKey = (== productionRunKey)

-- | Everything the Harness bracket established for one fresh run.
data HarnessRoot projectId runId brokerGeneration verb = HarnessRoot
    { harnessRootAuthority ::
        RootInvocationAuthority (Harness projectId runId) brokerGeneration verb
    , harnessRootHarnessAuthority :: HarnessAuthority projectId runId
    , harnessRootRunId :: RunId runId
    , harnessRootModeLease :: ProjectModeLease projectId (HarnessMode runId) brokerGeneration
    , harnessRootUnboundLease ::
        UnboundRunLease (Harness projectId runId) brokerGeneration
    }

type role HarnessRoot nominal nominal nominal nominal

{- | The composite Harness root bracket.

In order, inside one exclusive entry: recover every abandoned run, re-check the
safety preconditions, and only then compare-and-swap the project-wide mode to
this run.  Because the recheck happens in the same protected entry as the
acquisition, a Production opener cannot slip between the check and ownership.
The generative @runId@ index is bound by the rank-2 continuation, so a value
from one run cannot be presented in another.
-}
withHarnessRoot ::
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    ProjectVerb verb ->
    HarnessPreconditions ->
    ClosedAbandonedHarnessRuns projectId ->
    ( forall (runId :: Type) (brokerGeneration :: Type).
      HarnessRoot projectId runId brokerGeneration verb ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withHarnessRoot store project verb preconditions swept use = do
    prepared <-
        runProtected store $ \session -> do
            withOrdinaryProjectAdmission session project $ do
                operator <- verifyOsPrincipal session
                case operator of
                    Left failure -> pure (Left (ModeAuthorityFailure failure))
                    Right authorized -> do
                        -- Re-run the preconditions inside the same entry that takes
                        -- the mode, so nothing can slip between check and ownership.
                        rechecked <- harnessPreconditionProbe preconditions
                        case rechecked of
                            Left obstacle -> pure (Left (ModeHarnessRefused obstacle))
                            Right () -> do
                                stillSwept <- sweptSetStillEmpty session project swept
                                case stillSwept of
                                    Left failure -> pure (Left failure)
                                    Right () -> do
                                        withFreshRunId $ \run ->
                                            withFreshEpoch session project $ \epoch ->
                                                withVerifiedRoot
                                                    HarnessRootScope
                                                    session
                                                    project
                                                    authorized
                                                    epoch
                                                    verb
                                                    $ \root -> do
                                                        acquired <- acquireHarnessMode session project run epoch
                                                        case acquired of
                                                            Left failure -> pure (Left failure)
                                                            Right modeLease -> do
                                                                recorded <-
                                                                    recordUnboundLease
                                                                        store
                                                                        session
                                                                        project
                                                                        (HarnessRunIdentity run)
                                                                        epoch
                                                                        False
                                                                case recorded of
                                                                    Left failure -> pure (Left failure)
                                                                    Right unbound ->
                                                                        pure
                                                                            ( Right
                                                                                ( SomeHarnessRoot
                                                                                    ( HarnessRoot
                                                                                        root
                                                                                        (mintHarnessAuthority (runIdText run))
                                                                                        run
                                                                                        modeLease
                                                                                        unbound
                                                                                    )
                                                                                )
                                                                            )
    case prepared of
        Left failure -> pure (Left failure)
        Right (SomeHarnessRoot root) -> use root

-- | A harness root whose run and broker generation indices are hidden.
data SomeHarnessRoot projectId verb
    = forall runId brokerGeneration.
        SomeHarnessRoot (HarnessRoot projectId runId brokerGeneration verb)

-- Harness safety preconditions ----------------------------------------------------------

{- | The two hard safety preconditions: a sibling production config must not exist,
and a production cluster must not be running. The sibling directory and the
production-cluster liveness probe are caller-supplied inputs (the command derives
the directory from the executable's own path and the project supplies the probe);
'harnessPreconditions' assembles both checks into one probe that the mode entry
runs. The probe field label is not exported, so a caller cannot replace the
assembled probe or inject a successful observation.
-}
newtype HarnessPreconditions = HarnessPreconditions
    {harnessPreconditionProbe :: IO (Either HarnessPreconditionFailure ())}

data HarnessPreconditionFailure
    = ProductionConfigPresent FilePath
    | ProductionClusterRunning
    deriving (Eq, Show)

{- | Build the precondition verifier from two caller-supplied inputs: the directory
a sibling production config would occupy (the command derives it from the
executable's own path, never from the config being checked) and the project's
production-cluster liveness probe, which core cannot know how to perform. Both
checks are assembled here into the single probe the mode entry runs, so the
sibling-config half is read from that directory and the cluster half from the
supplied probe inside the same entry that takes the mode.
-}
harnessPreconditions ::
    InstalledProjectIdentity projectId ->
    -- | the directory a sibling production config would occupy
    FilePath ->
    -- | the project's production-cluster liveness probe
    IO Bool ->
    HarnessPreconditions
harnessPreconditions project directory productionClusterRunning =
    HarnessPreconditions $ do
        let configPath = directory </> Text.unpack (installedProjectName project) <.> "dhall"
        present <- doesFileExist configPath
        if present
            then pure (Left (ProductionConfigPresent configPath))
            else do
                running <- productionClusterRunning
                pure (if running then Left ProductionClusterRunning else Right ())

-- Closure -------------------------------------------------------------------------------

{- | Proof that a project reached a closable state. Only the two verifiers below
mint one, and each records which closed way it was reached.
-}
data ProjectClosureEvidence scope
    = ProjectClosureEvidence ProductionCloseKind (Maybe (Word64, RecordVersion))

type role ProjectClosureEvidence nominal

instance Show (ProjectClosureEvidence scope) where
    show (ProjectClosureEvidence kind _) = "ProjectClosureEvidence " <> show kind

projectClosureEvidenceKind :: ProjectClosureEvidence scope -> ProductionCloseKind
projectClosureEvidenceKind (ProjectClosureEvidence kind _) = kind

-- A settled closure cannot be reused after the lease or broker advances.
closureMatchesLease :: ProjectClosureEvidence scope -> BoundRunLease scope specDigest planDigest brokerGeneration -> Bool
closureMatchesLease (ProjectClosureEvidence _ coordinates) lease =
    coordinates == Just (brokerEpochWord (boundRunLeaseEpoch lease), boundRunLeaseRecordVersion lease)

{- | The true-pre-effect verifier: the unbound run's records must contain no
effect of any shape and no same-run acquisition row. A single matching key
refuses without decoding its payload, so partial @up@/@down@ work or impossible
acquisition ownership under an unbound lease cannot be relabelled as a refusal
that preceded acquisition.
-}
verifyNoProjectResourcesAcquired ::
    UnboundRunLease scope brokerGeneration ->
    IO (Either ModeError (ProjectClosureEvidence scope))
verifyNoProjectResourcesAcquired unbound =
    verifyLeaseLocationHasNoUnboundOwnership
        (unboundRunLeaseLocation unbound)
        (runIdentityKey (unboundRunLeaseIdentity unbound))

{- | The corresponding no-effect verifier for a lease that was already bound
before recovery. It is separate from the unbound producer so neither lease
state can be substituted for the other at call sites.
-}
verifyBoundRunHasNoProjectResourcesAcquired ::
    BoundRunLease scope specDigest planDigest brokerGeneration ->
    IO (Either ModeError (ProjectClosureEvidence scope))
verifyBoundRunHasNoProjectResourcesAcquired bound =
    verifyBoundRunHasNoResourcesInPlans bound []

verifyAbandonedHarnessRunHasNoResourcesAcquired ::
    AbandonedHarnessRun projectId runId specDigest planDigest planId brokerGeneration ->
    IO (Either ModeError (ProjectClosureEvidence (Harness projectId runId)))
verifyAbandonedHarnessRunHasNoResourcesAcquired reopened =
    verifyBoundRunHasNoResourcesInPlans (abandonedHarnessBoundLease reopened) (Map.elems (abandonedHarnessChildPlans reopened))

verifyBoundRunHasNoResourcesInPlans ::
    BoundRunLease scope specDigest planDigest brokerGeneration ->
    [Text] ->
    IO (Either ModeError (ProjectClosureEvidence scope))
verifyBoundRunHasNoResourcesInPlans bound childPlans =
    case traverse (isBoundOwnershipKeyForPlan (leaseLocationProjectName location) run) plans of
        Left failure -> pure (Left failure)
        Right ownership -> verifyLeaseLocationHasNoRecords location (\key -> any ($ key) ownership)
  where
    location = boundRunLeaseLocation bound
    run = runIdentityKey (boundRunLeaseIdentity bound)
    plans = nub (boundRunLeasePlanDigest bound : childPlans)

verifyLeaseLocationHasNoUnboundOwnership ::
    LeaseLocation ->
    RunKey ->
    IO (Either ModeError (ProjectClosureEvidence scope))
verifyLeaseLocationHasNoUnboundOwnership location run =
    withModeResult (pure (isUnboundOwnershipKeyForLease location run)) (verifyLeaseLocationHasNoRecords location)

verifyLeaseLocationHasNoRecords ::
    LeaseLocation ->
    (RecordKey -> Bool) ->
    IO (Either ModeError (ProjectClosureEvidence scope))
verifyLeaseLocationHasNoRecords location isOwned = do
    entered <-
        withProtectedEntry (leaseLocationStore location) $ \session -> do
            checked <-
                withOrdinaryProjectAdmissionForName session (leaseLocationProjectName location) $
                    verifyNoProjectRecords session isOwned
            pure (Right checked)
    pure $ case entered of
        Left failure -> Left (ModeStoreFailure failure)
        Right result -> result

verifyNoProjectRecords ::
    ProtectedSession session ->
    (RecordKey -> Bool) ->
    IO (Either ModeError (ProjectClosureEvidence scope))
verifyNoProjectRecords session isOwned = do
    keys <- listProtectedRecords session
    pure $ case keys of
        Left failure -> Left (ModeStoreFailure failure)
        Right present -> case filter isOwned present of
            [] -> Right (ProjectClosureEvidence PreEffectRefusalClose Nothing)
            record : _ -> Left (ModeEffectsRecorded (recordKeyText record))

isUnboundOwnershipKeyForLease :: LeaseLocation -> RunKey -> Either ModeError (RecordKey -> Bool)
isUnboundOwnershipKeyForLease location =
    isUnboundOwnershipKeyForName (leaseLocationProjectName location)

isUnboundOwnershipKeyForName :: Text -> RunKey -> Either ModeError (RecordKey -> Bool)
isUnboundOwnershipKeyForName project run = do
    effect <- runRecordPrefix "effect." project run
    acquisition <- runRecordPrefix "acquisition." project run
    pure (\key -> any (`Text.isPrefixOf` recordKeyText key) [effect, acquisition])

-- Canonical resource records are ownership even when no legacy effect marker
-- exists. Released tombstones likewise require the settled-recovery path;
-- their existence cannot prove that the run acquired nothing.
isBoundOwnershipKeyForPlan :: Text -> RunKey -> Text -> Either ModeError (RecordKey -> Bool)
isBoundOwnershipKeyForPlan project run plan = do
    effect <- runRecordPrefix "effect." project run
    prefix <-
        either
            (Left . ModeMalformedRecord . ("resource record prefix: " <>))
            Right
            (resourceRecordPrefixKernel plan)
    pure $ \key ->
        Text.isPrefixOf effect (recordKeyText key)
            || Text.isPrefixOf prefix (recordKeyText key)

{- | The settled-destroy half of 'ProjectClosureEvidence' (the recursive-lifecycle-command phase).

'verifyNoProjectResourcesAcquired' has always been the only producer, which
meant the @SettledDestroyClose@ branch had none: a Production project could be
closed after a true pre-effect refusal but never after an actual @destroy@.
This is that missing producer, and it is deliberately not a verifier of its own
— it is a **conversion**, and it accepts only proofs the two owning modules
already minted:

* @HostBootstrap.Teardown.verifySubtreeSettled@ proves the exact frame-bound
  forest completed with its ordered terminal observations, and
  @HostBootstrap.Teardown.verifyDestroySettled@ promotes it only after the
  exact plan/current-frame package proves it is the unique-root destroy;
* 'verifyAllSessionsClosed' proves the independently enumerated session set is
  complete and every member Closed, including a zero-operation Open session.

Both are compared against the bound lease's own plan digest, because the phantom
indices alone would let a proof taken over one plan be presented for another.
-}
destroySettledClosure ::
    BoundRunLease scope specDigest planDigest brokerGeneration ->
    VerifiedAllSessionsClosed scope planId ->
    DestroySettled scope planId ->
    Either ModeError (ProjectClosureEvidence scope)
destroySettledClosure lease sessions settled
    | allSessionsClosedPlanDigest sessions /= bound =
        Left (ModeSnapshotMismatch bound (allSessionsClosedPlanDigest sessions))
    | destroySettledPlanDigest settled /= bound =
        Left (ModeSnapshotMismatch bound (destroySettledPlanDigest settled))
    | otherwise = Right (ProjectClosureEvidence SettledDestroyClose (Just (brokerEpochWord (boundRunLeaseEpoch lease), boundRunLeaseRecordVersion lease)))
  where
    bound = boundRunLeasePlanDigest lease

{- | Exact-version proof that an unbound lease recorded neither an effect nor a
plan-bound acquisition. The sweep cannot close an unbound lease without it.

The acquisition check is key-shaped deliberately: once a same-run
@acquisition.<project>.<run>.@ row exists, even a malformed payload or unknown
epoch is durable evidence that acquisition started and must not be swept as a
pre-effect refusal. Such ownership is impossible in the valid unbound flow but
must be treated conservatively if found. The historical
@VerifiedUnboundLeaseHasNoEffects@ name is retained for API continuity; its
proof now also means "no same-run acquisition row".
-}
data VerifiedUnboundLeaseHasNoEffects projectId
    = VerifiedUnboundLeaseHasNoEffects RunKey

type role VerifiedUnboundLeaseHasNoEffects nominal

instance Show (VerifiedUnboundLeaseHasNoEffects projectId) where
    show (VerifiedUnboundLeaseHasNoEffects run) =
        "VerifiedUnboundLeaseHasNoEffects " <> show (runKeyText run)

{- | Mint the historical no-effects proof only when neither effect-shaped nor
same-run acquisition-shaped ownership exists for the exact Harness run.

Acquisition payload and epoch validity are irrelevant here: any matching key is
impossible unbound ownership evidence and refuses the proof.
-}
verifyUnboundLeaseHasNoEffects ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunId runId ->
    IO (Either ModeError (VerifiedUnboundLeaseHasNoEffects projectId))
verifyUnboundLeaseHasNoEffects session project run = do
    verifyUnboundLeaseHasNoEffectsForKey
        session
        project
        (runIdentityKey (HarnessRunIdentity run))

verifyUnboundLeaseHasNoEffectsForKey ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunKey ->
    IO (Either ModeError (VerifiedUnboundLeaseHasNoEffects projectId))
verifyUnboundLeaseHasNoEffectsForKey session project run = do
    withOrdinaryProjectAdmission session project $ do
        owned <- unboundOwnershipRecordsFor session project run
        pure $ case owned of
            Left failure -> Left failure
            Right [] -> Right (VerifiedUnboundLeaseHasNoEffects run)
            Right (record : _) -> Left (ModeEffectsRecorded (recordKeyText record))

{- | Closure retains the complete generative authority package until the final
protected entry. Neither a verb tag nor a digest string can construct it.
-}
data ProductionClosureAuthorization projectId brokerGeneration
    = forall specDigest planDigest planId.
        SettledProductionClosure
        (RootInvocationAuthority (Production projectId) brokerGeneration VerbDestroy)
        (BoundRunLease (Production projectId) specDigest planDigest brokerGeneration)
        (VerifiedAllSessionsClosed (Production projectId) planId)
        (DestroySettled (Production projectId) planId)
    | forall verb. PreEffectProductionClosure (ProductionRoot projectId brokerGeneration verb)

type role ProductionClosureAuthorization nominal nominal

instance Show (ProductionClosureAuthorization projectId brokerGeneration) where
    show SettledProductionClosure{} = "ProductionClosureAuthorization settled destroy"
    show PreEffectProductionClosure{} = "ProductionClosureAuthorization pre-effect refusal"

authorizeProductionDestroy ::
    RootInvocationAuthority (Production projectId) brokerGeneration VerbDestroy ->
    BoundRunLease (Production projectId) specDigest planDigest brokerGeneration ->
    VerifiedAllSessionsClosed (Production projectId) planId ->
    DestroySettled (Production projectId) planId ->
    Either ModeError (ProductionClosureAuthorization projectId brokerGeneration)
authorizeProductionDestroy root bound sessions settled = do
    _ <- destroySettledClosure bound sessions settled
    validateProductionRootBinding root (boundRunLeaseLocation bound) (brokerEpochWord (boundRunLeaseEpoch bound))
    pure (SettledProductionClosure root bound sessions settled)

authorizeProductionPreEffect ::
    ProductionRoot projectId brokerGeneration verb ->
    IO (Either ModeError (ProductionClosureAuthorization projectId brokerGeneration))
authorizeProductionPreEffect root =
    runProtected (leaseLocationStore (unboundRunLeaseLocation (productionRootUnboundLease root))) $ \session -> do
        checked <- validateProductionPreEffect session root
        pure (PreEffectProductionClosure root <$ checked)

validateProductionRootBinding ::
    RootInvocationAuthority (Production projectId) brokerGeneration verb -> LeaseLocation -> Word64 -> Either ModeError ()
validateProductionRootBinding root location epoch = do
    requireProductionBinding "closure root project" (leaseLocationProjectName location) (rootAuthorityProjectName root)
    requireProductionBinding "closure root store" (leaseLocationStoreIdentity location) (rootAuthorityStoreIdentity root)
    requireProductionBinding "closure root epoch" (showWord epoch) (showWord (brokerEpochWord (rootAuthorityEpoch root)))

requireProductionBinding :: Text -> Text -> Text -> Either ModeError ()
requireProductionBinding subject expected observed
    | expected == observed = Right ()
    | otherwise = Left (ModeEvidenceMismatch subject expected observed)

withModeResult :: IO (Either ModeError a) -> (a -> IO (Either ModeError b)) -> IO (Either ModeError b)
withModeResult action use = action >>= either (pure . Left) use

productionModeRecord :: ProtectedSession session -> LeaseLocation -> Word64 -> IO (Either ModeError (RecordKey, ProtectedRecord))
productionModeRecord session location epoch =
    withRecordKey (modeKeyForName (leaseLocationProjectName location)) $ \key -> do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right (Just record)
                | protectedRecordBytes record == encodeMode WireProduction epoch -> Right (key, record)
            Right _ -> Left (ModeEvidenceMismatch "closure mode" "exact Production epoch" "different")

validateProductionPreEffect ::
    ProtectedSession session ->
    ProductionRoot projectId brokerGeneration verb ->
    IO (Either ModeError (LeaseLocation, ProtectedRecord, RecordKey, ProtectedRecord, Text))
validateProductionPreEffect session root =
    withModeResult (pure (validateProductionRootBinding authority location epoch)) $ \() ->
        withModeResult (pure (requireProductionBinding "closure protected store" (leaseLocationStoreIdentity location) (protectedStoreIdentityText (sessionStoreIdentity session)))) $ \() ->
            withModeResult (pure validateModeLease) $ \() ->
                withModeResult (readRetainedUnboundLeaseAt session unbound) $ \leaseRecord ->
                    withModeResult (productionModeRecord session location epoch) $ \(key, modeRecord) -> do
                        listed <- listProtectedRecords session
                        case listed of
                            Left failure -> pure (Left (ModeStoreFailure failure))
                            Right keys -> withModeResult (pure (isUnboundOwnershipKeyForLease location productionRunKey)) $ \isOwned ->
                                case filter isOwned keys of
                                    first : _ -> pure (Left (ModeEffectsRecorded (recordKeyText first)))
                                    [] -> withModeResult (productionPreEffectPlan session unbound) $ \plan -> do
                                        closed <- verifyAllSessionsClosed session plan
                                        pure (either (Left . ModeSessionFailure) (const (Right (location, leaseRecord, key, modeRecord, plan))) closed)
  where
    authority = productionRootAuthority root
    unbound = productionRootUnboundLease root
    location = unboundRunLeaseLocation unbound
    epoch = brokerEpochWord (unboundRunLeaseEpoch unbound)
    validateModeLease = case productionRootModeLease root of
        ProjectModeLease mode name identity heldEpoch -> do
            requireProductionBinding "closure mode kind" "production" (modeWireName mode)
            requireProductionBinding "closure mode project" (leaseLocationProjectName location) name
            requireProductionBinding "closure mode store" (leaseLocationStoreIdentity location) identity
            requireProductionBinding "closure mode epoch" (showWord epoch) (showWord (brokerEpochWord heldEpoch))
productionPreEffectPlan :: ProtectedSession session -> UnboundRunLease (Production projectId) brokerGeneration -> IO (Either ModeError Text)
productionPreEffectPlan session unbound = do
    observed <- readProtectedRecord session (leaseLocationSnapshotKey location)
    pure $ case observed of
        Left failure -> Left (ModeStoreFailure failure)
        Right Nothing -> Right ("production-pre-effect/" <> leaseLocationProjectName location <> "/" <> showWord epoch)
        Right (Just record) -> case decodePlanSnapshotRecord (protectedRecordBytes record) of
            Just snapshot -> Right (snapshotRecordPlanDigest snapshot)
            Nothing -> Left (ModeMalformedRecord "pre-effect snapshot")
  where
    location = unboundRunLeaseLocation unbound
    epoch = brokerEpochWord (unboundRunLeaseEpoch unbound)

productionPreEffectAlreadyClosed ::
    ProtectedSession session -> InstalledProjectIdentity projectId -> ProductionRoot projectId brokerGeneration verb -> IO (Either ModeError Bool)
productionPreEffectAlreadyClosed session project root =
    withModeResult (pure (validateProductionRootBinding (productionRootAuthority root) location epoch)) $ \() ->
        withModeResult (pure (requireProductionBinding "closure project" (installedProjectName project) (leaseLocationProjectName location))) $ \() ->
            withModeResult (pure (requireProductionBinding "closure protected store" (leaseLocationStoreIdentity location) (protectedStoreIdentityText (sessionStoreIdentity session)))) $ \() -> do
                observed <- readProtectedRecord session (leaseLocationLeaseKey location)
                case observed of
                    Left failure -> pure (Left (ModeStoreFailure failure))
                    Right (Just record)
                        | protectedRecordBytes record == encodeLease (LeaseClosed epoch)
                        , unboundRunLeaseRecordVersion unbound < maxBound
                        , recordVersionWord (protectedRecordVersion record) == unboundRunLeaseRecordVersion unbound + 1 ->
                            withModeResult (productionPreEffectPlan session unbound) $ \plan -> do
                                mode <- currentMode session project
                                journal <- readProjectJournalState session plan
                                pure $ do
                                    held <- mode
                                    state <- either (Left . ModeSessionFailure) Right journal
                                    if isNothing held && state == ClosedProject
                                        then Right True
                                        else Left (ModeMalformedRecord "pre-effect closure successor")
                    Right _ -> pure (Right False)
  where
    unbound = productionRootUnboundLease root
    location = unboundRunLeaseLocation unbound
    epoch = brokerEpochWord (unboundRunLeaseEpoch unbound)

{- | The sole Production release boundary. Every live binding is re-read under
the entry which publishes the redo descriptor; mode deletion is its last
materialized target. Session and Mode recover this descriptor before reading.
-}
releaseProductionMode ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    ProductionClosureAuthorization projectId brokerGeneration ->
    IO (Either ModeError ())
releaseProductionMode session project authorization =
    withModeResult (recoverProductionClosures session) $ \() -> case authorization of
        PreEffectProductionClosure root ->
            withModeResult (productionPreEffectAlreadyClosed session project root) $ \alreadyClosed ->
                if alreadyClosed
                    then pure (Right ())
                    else withModeResult (validateProductionPreEffect session root) $ \(location, leaseRecord, key, modeRecord, plan) ->
                        withModeResult (pure (requireProductionBinding "closure project" (installedProjectName project) (leaseLocationProjectName location))) $ \() -> do
                            let epoch = brokerEpochWord (unboundRunLeaseEpoch (productionRootUnboundLease root))
                            prepared <- productionProjectCloseTargetKernel acquisitionJournalAdmissionKernel session plan True
                            case prepared of
                                Left failure -> pure (Left (ModeSessionFailure failure))
                                Right (permit, journal) ->
                                    runProductionModeTransaction
                                        session
                                        plan
                                        permit
                                        Transaction.TxnFinalizeProductionPreEffect
                                        [ journal
                                        , Transaction.productionLeaseTransactionTarget (leaseLocationLeaseKey location) leaseRecord (encodeLease (LeaseClosed epoch))
                                        , Transaction.productionModeTransactionTarget key modeRecord
                                        ]
        SettledProductionClosure root bound sessions settled ->
            withModeResult (pure (void (authorizeProductionDestroy root bound sessions settled))) $ \() ->
                withModeResult (pure (requireProductionBinding "closure project" (installedProjectName project) (rootAuthorityProjectName root))) $ \() ->
                    withModeResult (pure (requireProductionBinding "closure protected store" (rootAuthorityStoreIdentity root) (protectedStoreIdentityText (sessionStoreIdentity session)))) $ \() ->
                        withRecordKey (reverseRootIntentKey project) $ \intentKey -> do
                            observed <- readProtectedRecord session intentKey
                            case observed of
                                Left failure -> pure (Left (ModeStoreFailure failure))
                                Right Nothing -> pure (Left (ModeLeaseMissing "Production destroy intent"))
                                Right (Just intentRecord) ->
                                    case decodeReverseRootIntent ProjectDestroy (protectedRecordBytes intentRecord) of
                                        Just (ReverseRootDestroyCommitted common target modeVersion modeBytes leaseVersion leaseBytes) ->
                                            withModeResult (validateIntent common target leaseVersion) $ \() ->
                                                withModeResult (validateSnapshot common) $ \() ->
                                                    withModeResult (productionModeRecord session location epoch) $ \(key, modeRecord) ->
                                                        withModeResult (readProductionRecord session key modeVersion modeBytes) $ \_ ->
                                                            withModeResult (readProductionRecord session (leaseLocationLeaseKey location) leaseVersion leaseBytes) $ \leaseRecord ->
                                                                withModeResult (pure (if leaseBytes == encodeLease (LeaseBound epoch (boundRunLeaseSpecDigest bound) plan) then Right () else Left (ModeMalformedRecord "closure lease bytes"))) $ \() -> do
                                                                    prepared <- productionProjectCloseTargetKernel acquisitionJournalAdmissionKernel session plan False
                                                                    case prepared of
                                                                        Left failure -> pure (Left (ModeSessionFailure failure))
                                                                        Right (permit, journal)
                                                                            | not (reverseRootPhaseVersion ProjectDestroy 2 (recordVersionWord (protectedRecordVersion intentRecord))) -> pure (Left (ModeMalformedRecord "committed destroy intent version"))
                                                                            | otherwise ->
                                                                                runProductionModeTransaction
                                                                                    session
                                                                                    plan
                                                                                    permit
                                                                                    Transaction.TxnFinalizeProductionProject
                                                                                    [ journal
                                                                                    , Transaction.productionIntentTransactionTarget
                                                                                        intentKey
                                                                                        intentRecord
                                                                                        (encodeReverseRootIntent (ReverseRootDestroyTerminal common target modeVersion modeBytes leaseVersion leaseBytes))
                                                                                    , Transaction.productionLeaseTransactionTarget (leaseLocationLeaseKey location) leaseRecord (encodeLease (LeaseClosed epoch))
                                                                                    , Transaction.productionModeTransactionTarget key modeRecord
                                                                                    ]
                                        Just (ReverseRootDestroyTerminal common target _ _ leaseVersion _) ->
                                            withModeResult (validateIntent common target leaseVersion) $ \() ->
                                                withModeResult (readProductionRecord session (leaseLocationLeaseKey location) (leaseVersion + 1) (encodeLease (LeaseClosed epoch))) $ \_ -> do
                                                    mode <- currentMode session project
                                                    journal <- readProjectJournalState session plan
                                                    pure $ do
                                                        held <- mode
                                                        state <- either (Left . ModeSessionFailure) Right journal
                                                        if isNothing held && state == ClosedProject && reverseRootPhaseVersion ProjectDestroy 3 (recordVersionWord (protectedRecordVersion intentRecord))
                                                            then Right ()
                                                            else Left (ModeEvidenceMismatch "terminal Production closure" "Closed journal, closed lease and absent mode" "different")
                                        Nothing -> pure (Left (ModeMalformedRecord (recordKeyText intentKey)))
                                        _ -> pure (Left ModeReverseRootInProgress)
          where
            location = boundRunLeaseLocation bound
            epoch = brokerEpochWord (boundRunLeaseEpoch bound)
            plan = boundRunLeasePlanDigest bound
            validateSnapshot common = do
                let (_, _, _, revision, _, config, _, bytes, _, _, _, _, _, _, _, _, _, _, _, _, _) = common
                validateProductionSnapshot session bound revision config bytes
            validateIntent common target leaseVersion = pure $ do
                let (intentProject, intentStore, _, _, intentSpec, _, intentPlan, _, _, _, _, _, _, _, _, _, _, _, _, _, _) = common
                requireProductionBinding "closure intent project" (installedProjectName project) intentProject
                requireProductionBinding "closure intent store" (rootAuthorityStoreIdentity root) intentStore
                requireProductionBinding "closure intent spec" (boundRunLeaseSpecDigest bound) intentSpec
                requireProductionBinding "closure intent plan" plan intentPlan
                requireProductionBinding "closure intent epoch" (showWord epoch) (showWord target)
                requireProductionBinding "closure intent lease version" (showWord (recordVersionWord (boundRunLeaseRecordVersion bound))) (showWord leaseVersion)

validateProductionSnapshot ::
    ProtectedSession session -> BoundRunLease (Production projectId) specDigest planDigest brokerGeneration -> Word64 -> Text -> ByteString -> IO (Either ModeError ())
validateProductionSnapshot session bound revision config bytes = do
    observed <-
        readVerifiedPlanSnapshotAt
            session
            (leaseLocationSnapshotKey location)
            (boundRunLeaseIdentity bound)
            (leaseLocationProjectName location)
            (leaseLocationStoreIdentity location)
    pure $ case observed of
        Left failure -> Left failure
        Right (SomeVerifiedPlanSnapshot snapshot) -> do
            _ <- recoveryCanonicalSnapshot snapshot
            requireProductionBinding "closure snapshot revision" (showWord revision) (showWord (planSnapshotRevision snapshot))
            if planSnapshotConfigDigest snapshot == Just config && planSnapshotCanonicalBytes snapshot == Just bytes
                then Right ()
                else Left (ModeMalformedRecord "closure canonical snapshot source")
            requireProductionBinding "closure snapshot spec" (boundRunLeaseSpecDigest bound) (planSnapshotSpecDigest snapshot)
            requireProductionBinding "closure snapshot plan" (boundRunLeasePlanDigest bound) (planSnapshotPlanDigest snapshot)
  where
    location = boundRunLeaseLocation bound

readProductionRecord :: ProtectedSession session -> RecordKey -> Word64 -> ByteString -> IO (Either ModeError ProtectedRecord)
readProductionRecord session key version bytes = do
    observed <- readProtectedRecord session key
    pure $ case observed of
        Left failure -> Left (ModeStoreFailure failure)
        Right (Just record)
            | recordVersionWord (protectedRecordVersion record) == version
            , protectedRecordBytes record == bytes ->
                Right record
        Right _ -> Left (ModeEvidenceMismatch (recordKeyText key) "exact closure version/bytes" "different")

runProductionModeTransaction ::
    ProtectedSession session -> Text -> Transaction.TransactionPermit -> Transaction.TxnKind -> [Transaction.TransactionTarget] -> IO (Either ModeError ())
runProductionModeTransaction session plan permit kind targets = do
    result <- Transaction.runLifecycleTransaction session plan permit kind targets
    pure (either (Left . ModeSessionFailure . SessionRecordCorrupt . Transaction.transactionErrorMessage) (const (Right ())) result)

recoverProductionClosures :: ProtectedSession session -> IO (Either ModeError ())
recoverProductionClosures session = do
    recovered <- Transaction.recoverProductionTransactions session
    pure (either (Left . ModeSessionFailure . SessionRecordCorrupt . Transaction.transactionErrorMessage) Right recovered)

-- Production invocation close ------------------------------------------------------

{- | Proof that one ordinary Production @up@\/@down@ invocation finished: every
session for the plan was observed Closed at one store version.

This is *not* project closure. It ends an invocation while the project keeps its
mode, its resources, and its Open journal — which is exactly what makes
@down@ retain Production mode (§ Y). Only `ProjectDestroy` or a verified
true-pre-effect refusal can release the mode, and neither goes through here.
-}
data ProductionInvocationCompleted projectId specDigest planDigest brokerGeneration
    = ProductionInvocationCompleted
        (BoundRunLease (Production projectId) specDigest planDigest brokerGeneration)
        Int

type role ProductionInvocationCompleted nominal nominal nominal nominal

instance Show (ProductionInvocationCompleted projectId specDigest planDigest brokerGeneration) where
    show (ProductionInvocationCompleted run sessions) =
        "ProductionInvocationCompleted " <> show run <> " " <> show sessions

productionInvocationCompletedRun ::
    ProductionInvocationCompleted projectId specDigest planDigest brokerGeneration -> Text
productionInvocationCompletedRun (ProductionInvocationCompleted bound _) =
    boundRunLeaseRunText bound

{- | Mint the completion proof from the bound lease and the independently derived
complete-session set. The session proof is the load-bearing argument: it is
produced by enumerating every session record for the plan, so an invocation
cannot be declared complete while a zero-operation session it opened is still
Open.
-}
completeProductionInvocation ::
    BoundRunLease (Production projectId) specDigest planDigest brokerGeneration ->
    VerifiedAllSessionsClosed (Production projectId) planId ->
    Either
        ModeError
        (ProductionInvocationCompleted projectId specDigest planDigest brokerGeneration)
completeProductionInvocation bound closed
    -- The proof must have been taken over THIS plan: phantom indices alone
    -- would admit a proof from another plan's journal.
    | allSessionsClosedPlanDigest closed /= boundRunLeasePlanDigest bound =
        Left
            ( ModeSnapshotMismatch
                (boundRunLeasePlanDigest bound)
                (allSessionsClosedPlanDigest closed)
            )
    | otherwise =
        Right
            ( ProductionInvocationCompleted
                bound
                (allSessionsClosedCount closed)
            )

{- | Proof that the invocation\'s lease is closed while the project remains open.
Deliberately carries no lease, admission, or permit: this value authorizes
nothing further.
-}
data ProductionInvocationClosed projectId specDigest planDigest brokerGeneration
    = ProductionInvocationClosed RunKey

type role ProductionInvocationClosed nominal nominal nominal nominal

instance Show (ProductionInvocationClosed projectId specDigest planDigest brokerGeneration) where
    show (ProductionInvocationClosed run) = "ProductionInvocationClosed " <> show run

productionInvocationClosedRun ::
    ProductionInvocationClosed projectId specDigest planDigest brokerGeneration -> Text
productionInvocationClosedRun (ProductionInvocationClosed run) = runKeyText run

{- | The outcome of the close transaction. An uncertain acknowledgment is its own
constructor, not an error: the close may in fact have committed, so the only
sound continuation is to resume the same stable key rather than retry blindly.
-}
data ProductionInvocationClose projectId specDigest planDigest brokerGeneration
    = ProductionInvocationCloseCommitted
        (ProductionInvocationClosed projectId specDigest planDigest brokerGeneration)
    | ProductionInvocationCloseUnknown InvocationCloseKey
    deriving (Show)

type role ProductionInvocationClose nominal nominal nominal nominal

{- | Close a completed ordinary Production invocation.

The order is what makes a crash recoverable: the terminal acknowledgment is
recorded under a stable close key /before/ the lease is closed, so an
interruption between the two leaves evidence bound recovery can classify (it
reaches 'ProductionTerminalAcknowledgment' and resumes this same key) instead of
an ambiguous half-closed lease.

It revalidates that Production mode is still held under the same broker
generation, and it does **not** release the mode, mark the project closed, or
release any resource.
-}
closeCompletedProductionInvocation ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    ProjectModeLease projectId ProductionMode brokerGeneration ->
    ProductionInvocationCompleted projectId specDigest planDigest brokerGeneration ->
    InvocationCloseKey ->
    IO
        ( Either
            ModeError
            (ProductionInvocationClose projectId specDigest planDigest brokerGeneration)
        )
closeCompletedProductionInvocation session project modeLease completed key
    | brokerEpochWord (projectModeLeaseEpoch modeLease)
        /= brokerEpochWord (boundRunLeaseEpoch bound) =
        pure
            ( Left
                ( ModeEpochMismatch
                    (brokerEpochWord (boundRunLeaseEpoch bound))
                    (brokerEpochWord (projectModeLeaseEpoch modeLease))
                )
            )
    | otherwise = do
        held <- currentModeWithEpoch session project
        case held of
            Left failure -> pure (Left failure)
            Right (Just (WireProduction, storedEpoch))
                | storedEpoch /= brokerEpochWord (boundRunLeaseEpoch bound) ->
                    pure
                        ( Left
                            ( ModeEpochMismatch
                                (brokerEpochWord (boundRunLeaseEpoch bound))
                                storedEpoch
                            )
                        )
                | otherwise -> do
                    acknowledged <-
                        recordProductionInvocationAcknowledgment session project bound key
                    case acknowledged of
                        Left failure -> pure (Left failure)
                        Right () -> do
                            closed <- closeBoundLeaseExactly session project bound
                            pure $ case closed of
                                -- Only an uncertain store write may have
                                -- committed, so only it resumes this exact key;
                                -- the acknowledgment is already durable.
                                Left (ModeStoreFailure _) -> Right (ProductionInvocationCloseUnknown key)
                                Left failure -> Left failure
                                Right () ->
                                    Right
                                        ( ProductionInvocationCloseCommitted
                                            (ProductionInvocationClosed run)
                                        )
            Right observed ->
                pure
                    ( Left
                        ( ModeHeldByAnother
                            (maybe "none" (modeWireName . fst) observed)
                            "production"
                        )
                    )
  where
    ProductionInvocationCompleted bound _ = completed
    run = runIdentityKey (boundRunLeaseIdentity bound)

{- | Close the lease at exactly the version and bytes the bound lease recorded.
A lease already closed at the bound epoch is an idempotent success, so a retry
after an uncertain write converges; any other record is a definite refusal.
-}
closeBoundLeaseExactly ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    BoundRunLease scope specDigest planDigest brokerGeneration ->
    IO (Either ModeError ())
closeBoundLeaseExactly session project bound =
    withOrdinaryProjectAdmission session project $ do
        let location = boundRunLeaseLocation bound
            key = leaseLocationLeaseKey location
            epochWord = brokerEpochWord (boundRunLeaseEpoch bound)
        observed <- readProtectedRecord session key
        case observed of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right Nothing -> pure (Left (ModeMalformedRecord (recordKeyText key)))
            Right (Just record) -> case decodeLease (protectedRecordBytes record) of
                Just (LeaseClosed closedEpoch)
                    | closedEpoch == epochWord -> pure (Right ())
                _
                    | recordVersionWord (protectedRecordVersion record)
                        /= recordVersionWord (boundRunLeaseRecordVersion bound) ->
                        pure
                            ( Left
                                ( ModeEvidenceMismatch
                                    "completed invocation lease version"
                                    (showWord (recordVersionWord (boundRunLeaseRecordVersion bound)))
                                    (showWord (recordVersionWord (protectedRecordVersion record)))
                                )
                            )
                    | protectedRecordBytes record
                        /= encodeLease
                            ( LeaseBound
                                epochWord
                                (boundRunLeaseSpecDigest bound)
                                (boundRunLeasePlanDigest bound)
                            ) ->
                        pure (Left (ModeEvidenceMismatch "completed invocation lease bytes" "bound" "different"))
                    | otherwise -> do
                        written <-
                            compareAndSwapProtectedRecord
                                session
                                key
                                (ExpectVersion (protectedRecordVersion record))
                                (encodeLease (LeaseClosed epochWord))
                        pure (either (Left . ModeStoreFailure) (const (Right ())) written)

-- Harness terminal close -----------------------------------------------------------

{- | Move one still-live Harness run from a settled intermediate destroy to a
fresh invocation generation without releasing its run identity, generated
configuration, durable root, snapshot, or project-wide mode.

The old live root, held mode, and bound lease must agree exactly, and only a
settled-destroy closure may cross this boundary. Inside one protected entry the
function allocates a strictly fresh broker epoch, advances the mode and bound
lease to it, rearms the one-use lifecycle-profile slot, and mints a new root
authority. The continuation receives only the fresh generation. A crash in the
small durable suffix is handled by ordinary abandoned-Harness recovery, which
already retains a bound run onto a fresh generation before interpreting it.
-}
withFreshHarnessInvocationFrom ::
    forall projectId runId sourceBrokerGeneration specDigest planDigest result.
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    HarnessCloseRoot projectId runId sourceBrokerGeneration ->
    ProjectModeLease
        projectId
        (HarnessMode runId)
        sourceBrokerGeneration ->
    BoundRunLease
        (Harness projectId runId)
        specDigest
        planDigest
        sourceBrokerGeneration ->
    ProjectClosureEvidence (Harness projectId runId) ->
    ( forall targetBrokerGeneration.
      RootInvocationAuthority
        (Harness projectId runId)
        targetBrokerGeneration
        VerbUp ->
      ProjectModeLease
        projectId
        (HarnessMode runId)
        targetBrokerGeneration ->
      BoundRunLease
        (Harness projectId runId)
        specDigest
        planDigest
        targetBrokerGeneration ->
      LifecycleProfile (Harness projectId runId) ->
      HarnessCloseRoot projectId runId targetBrokerGeneration ->
      IO result
    ) ->
    IO (Either ModeError result)
withFreshHarnessInvocationFrom store project sourceCloseRoot sourceMode sourceBound closure use
    | projectClosureEvidenceKind closure /= SettledDestroyClose =
        pure (Left (ModeClosureMismatch "settled destroy" "pre-effect refusal"))
    | not (closureMatchesLease closure sourceBound) =
        pure (Left (ModeClosureMismatch "settled destroy for the current lease" "different generation or lease version"))
    | brokerEpochWord (boundRunLeaseEpoch sourceBound)
        /= brokerEpochWord (projectModeLeaseEpoch sourceMode) =
        pure
            ( Left
                ( ModeEpochMismatch
                    (brokerEpochWord (projectModeLeaseEpoch sourceMode))
                    (brokerEpochWord (boundRunLeaseEpoch sourceBound))
                )
            )
    | otherwise = case checkHarnessCloseRoot project sourceCloseRoot sourceMode run of
        Left failure -> pure (Left failure)
        Right () -> do
            prepared <- runProtected store advance
            case prepared of
                Left failure -> pure (Left failure)
                Right action -> Right <$> action
  where
    run = harnessCloseRootRun sourceCloseRoot
    location = boundRunLeaseLocation sourceBound
    wantedMode = WireHarness (runIdentityKey (HarnessRunIdentity run))
    sourceEpoch = brokerEpochWord (boundRunLeaseEpoch sourceBound)
    sourceLeaseVersion = boundRunLeaseRecordVersion sourceBound
    sourceLeaseBytes =
        encodeLease
            ( LeaseBound
                sourceEpoch
                (boundRunLeaseSpecDigest sourceBound)
                (boundRunLeasePlanDigest sourceBound)
            )

    advance :: forall session. ProtectedSession session -> IO (Either ModeError (IO result))
    advance session = withOrdinaryProjectAdmission session project $ do
        modeRecord <- readExactSourceMode session
        leaseRecord <- readExactSourceLease session
        case (modeRecord, leaseRecord) of
            (Left failure, _) -> pure (Left failure)
            (_, Left failure) -> pure (Left failure)
            (Right (retainedModeKey, retainedMode), Right retainedLease) -> do
                operator <- verifyOsPrincipal session
                case operator of
                    Left failure -> pure (Left (ModeAuthorityFailure failure))
                    Right authorized ->
                        withExistingVerifiedRoot
                            HarnessRootScope
                            session
                            project
                            authorized
                            (boundRunLeaseEpoch sourceBound)
                            ProjectUp
                            $ \_ ->
                                withFreshEpoch session project $ \targetEpoch -> do
                                    movedMode <-
                                        compareAndSwapProtectedRecord
                                            session
                                            retainedModeKey
                                            (ExpectVersion (protectedRecordVersion retainedMode))
                                            (encodeMode wantedMode (brokerEpochWord targetEpoch))
                                    case movedMode of
                                        Left failure -> pure (Left (ModeStoreFailure failure))
                                        Right _ -> do
                                            movedLease <-
                                                compareAndSwapProtectedRecord
                                                    session
                                                    (leaseLocationLeaseKey location)
                                                    (ExpectVersion (protectedRecordVersion retainedLease))
                                                    ( encodeLease
                                                        ( LeaseBound
                                                            (brokerEpochWord targetEpoch)
                                                            (boundRunLeaseSpecDigest sourceBound)
                                                            (boundRunLeasePlanDigest sourceBound)
                                                        )
                                                    )
                                            case movedLease of
                                                Left failure -> pure (Left (ModeStoreFailure failure))
                                                Right targetLeaseVersion -> do
                                                    initialized <-
                                                        initializeProfileSlot
                                                            session
                                                            location
                                                            targetEpoch
                                                            (recordVersionWord targetLeaseVersion)
                                                    case initialized of
                                                        Left failure -> pure (Left failure)
                                                        Right () ->
                                                            withExistingVerifiedRoot
                                                                HarnessRootScope
                                                                session
                                                                project
                                                                authorized
                                                                targetEpoch
                                                                ProjectUp
                                                                (deliver targetLeaseVersion targetEpoch)

    deliver ::
        forall targetBrokerGeneration.
        RecordVersion ->
        BrokerEpoch targetBrokerGeneration ->
        RootInvocationAuthority (Harness projectId runId) targetBrokerGeneration VerbUp ->
        IO (Either ModeError (IO result))
    deliver targetLeaseVersion targetEpoch targetRoot =
        pure
            ( Right
                ( use
                    targetRoot
                    (ProjectModeLease wantedMode projectName storeIdentity targetEpoch)
                    ( BoundRunLease
                        (HarnessRunIdentity run)
                        location
                        (boundRunLeaseSpecDigest sourceBound)
                        (boundRunLeasePlanDigest sourceBound)
                        targetEpoch
                        targetLeaseVersion
                        ExistingBinding
                    )
                    (LifecycleProfile wantedMode projectName storeIdentity (brokerEpochWord targetEpoch) Nothing)
                    (HarnessCloseRoot LiveHarnessClose run projectName targetEpoch)
                )
            )
      where
        projectName = installedProjectName project
        storeIdentity = protectedStoreIdentityText (protectedStoreIdentity store)

    readExactSourceMode :: forall session. ProtectedSession session -> IO (Either ModeError (RecordKey, ProtectedRecord))
    readExactSourceMode session = withRecordKey (modeKey project) $ \key -> do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right Nothing -> Left (ModeHeldByAnother "none" (modeWireName wantedMode))
            Right (Just record) -> case decodeMode (protectedRecordBytes record) of
                Just (observedMode, observedEpoch)
                    | observedMode /= wantedMode -> Left (ModeHeldByAnother (modeWireName observedMode) (modeWireName wantedMode))
                    | observedEpoch /= sourceEpoch -> Left (ModeEpochMismatch sourceEpoch observedEpoch)
                    | otherwise -> Right (key, record)
                Nothing -> Left (ModeMalformedRecord (recordKeyText key))

    readExactSourceLease :: forall session. ProtectedSession session -> IO (Either ModeError ProtectedRecord)
    readExactSourceLease session = do
        observed <- readProtectedRecord session (leaseLocationLeaseKey location)
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right Nothing -> Left (ModeLeaseMissing (runIdText run))
            Right (Just record)
                | protectedRecordVersion record /= sourceLeaseVersion ->
                    Left
                        ( ModeEvidenceMismatch
                            "bound lease record version"
                            (showWord (recordVersionWord sourceLeaseVersion))
                            (showWord (recordVersionWord (protectedRecordVersion record)))
                        )
                | protectedRecordBytes record /= sourceLeaseBytes ->
                    Left (ModeSnapshotMismatch "exact bound lease" "different bound lease")
                | otherwise -> Right record

{- | Move one live, bound Harness invocation onto a fresh destroy-only broker
generation.

This is the reverse half of 'withFreshHarnessInvocationFrom'.  The run identity,
mode, snapshot digests, and lease location are retained; only the broker
generation advances. The continuation receives destroy authority and a
rearmed planning profile for the exact retained plan, so it can run that
plan's reverse projection.  A crash anywhere in the suffix remains an
ordinary abandoned bound Harness run and is handled by the existing sweep.
-}
withFreshHarnessDestroyInvocation ::
    forall projectId runId sourceBrokerGeneration specDigest planDigest result.
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    RootInvocationAuthority
        (Harness projectId runId)
        sourceBrokerGeneration
        VerbUp ->
    HarnessCloseRoot projectId runId sourceBrokerGeneration ->
    ProjectModeLease
        projectId
        (HarnessMode runId)
        sourceBrokerGeneration ->
    BoundRunLease
        (Harness projectId runId)
        specDigest
        planDigest
        sourceBrokerGeneration ->
    ( forall targetBrokerGeneration.
      RootInvocationAuthority
        (Harness projectId runId)
        targetBrokerGeneration
        VerbDestroy ->
      ProjectModeLease
        projectId
        (HarnessMode runId)
        targetBrokerGeneration ->
      BoundRunLease
        (Harness projectId runId)
        specDigest
        planDigest
        targetBrokerGeneration ->
      LifecycleProfile (Harness projectId runId) ->
      HarnessCloseRoot projectId runId targetBrokerGeneration ->
      IO result
    ) ->
    IO (Either ModeError result)
withFreshHarnessDestroyInvocation store project sourceRoot sourceCloseRoot sourceMode sourceBound use
    | brokerEpochWord (rootAuthorityEpoch sourceRoot) /= sourceEpoch =
        pure
            ( Left
                ( ModeEpochMismatch
                    sourceEpoch
                    (brokerEpochWord (rootAuthorityEpoch sourceRoot))
                )
            )
    | brokerEpochWord (projectModeLeaseEpoch sourceMode) /= sourceEpoch =
        pure
            ( Left
                ( ModeEpochMismatch
                    sourceEpoch
                    (brokerEpochWord (projectModeLeaseEpoch sourceMode))
                )
            )
    | otherwise = case checkHarnessCloseRoot project sourceCloseRoot sourceMode run of
        Left failure -> pure (Left failure)
        Right () -> do
            prepared <- runProtected store advance
            case prepared of
                Left failure -> pure (Left failure)
                Right action -> Right <$> action
  where
    run = harnessCloseRootRun sourceCloseRoot
    location = boundRunLeaseLocation sourceBound
    wantedMode = WireHarness (runIdentityKey (HarnessRunIdentity run))
    sourceEpoch = brokerEpochWord (boundRunLeaseEpoch sourceBound)
    sourceLeaseVersion = boundRunLeaseRecordVersion sourceBound
    sourceLeaseBytes =
        encodeLease
            ( LeaseBound
                sourceEpoch
                (boundRunLeaseSpecDigest sourceBound)
                (boundRunLeasePlanDigest sourceBound)
            )

    advance :: forall session. ProtectedSession session -> IO (Either ModeError (IO result))
    advance session = withOrdinaryProjectAdmission session project $ do
        modeRecord <- readExactSourceMode session
        leaseRecord <- readExactSourceLease session
        case (modeRecord, leaseRecord) of
            (Left failure, _) -> pure (Left failure)
            (_, Left failure) -> pure (Left failure)
            (Right (retainedModeKey, retainedMode), Right retainedLease) -> do
                operator <- verifyOsPrincipal session
                case operator of
                    Left failure -> pure (Left (ModeAuthorityFailure failure))
                    Right authorized ->
                        withExistingVerifiedRoot
                            HarnessRootScope
                            session
                            project
                            authorized
                            (boundRunLeaseEpoch sourceBound)
                            ProjectDestroy
                            $ \_ ->
                                withFreshEpoch session project $ \targetEpoch -> do
                                    movedMode <-
                                        compareAndSwapProtectedRecord
                                            session
                                            retainedModeKey
                                            (ExpectVersion (protectedRecordVersion retainedMode))
                                            (encodeMode wantedMode (brokerEpochWord targetEpoch))
                                    case movedMode of
                                        Left failure -> pure (Left (ModeStoreFailure failure))
                                        Right _ -> do
                                            movedLease <-
                                                compareAndSwapProtectedRecord
                                                    session
                                                    (leaseLocationLeaseKey location)
                                                    (ExpectVersion (protectedRecordVersion retainedLease))
                                                    ( encodeLease
                                                        ( LeaseBound
                                                            (brokerEpochWord targetEpoch)
                                                            (boundRunLeaseSpecDigest sourceBound)
                                                            (boundRunLeasePlanDigest sourceBound)
                                                        )
                                                    )
                                            case movedLease of
                                                Left failure -> pure (Left (ModeStoreFailure failure))
                                                Right targetLeaseVersion -> do
                                                    initialized <- initializeProfileSlot session location targetEpoch (recordVersionWord targetLeaseVersion)
                                                    case initialized of
                                                        Left failure -> pure (Left failure)
                                                        Right () ->
                                                            withExistingVerifiedRoot
                                                                HarnessRootScope
                                                                session
                                                                project
                                                                authorized
                                                                targetEpoch
                                                                ProjectDestroy
                                                                (deliver targetLeaseVersion targetEpoch)

    deliver ::
        forall targetBrokerGeneration.
        RecordVersion ->
        BrokerEpoch targetBrokerGeneration ->
        RootInvocationAuthority
            (Harness projectId runId)
            targetBrokerGeneration
            VerbDestroy ->
        IO (Either ModeError (IO result))
    deliver targetLeaseVersion targetEpoch targetRoot =
        pure
            ( Right
                ( use
                    targetRoot
                    (ProjectModeLease wantedMode projectName storeIdentity targetEpoch)
                    ( BoundRunLease
                        (HarnessRunIdentity run)
                        location
                        (boundRunLeaseSpecDigest sourceBound)
                        (boundRunLeasePlanDigest sourceBound)
                        targetEpoch
                        targetLeaseVersion
                        ExistingBinding
                    )
                    (LifecycleProfile wantedMode projectName storeIdentity (brokerEpochWord targetEpoch) Nothing)
                    (HarnessCloseRoot LiveHarnessClose run projectName targetEpoch)
                )
            )
      where
        projectName = installedProjectName project
        storeIdentity = protectedStoreIdentityText (protectedStoreIdentity store)

    readExactSourceMode :: forall session. ProtectedSession session -> IO (Either ModeError (RecordKey, ProtectedRecord))
    readExactSourceMode session = withRecordKey (modeKey project) $ \key -> do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right Nothing -> Left (ModeHeldByAnother "none" (modeWireName wantedMode))
            Right (Just record) -> case decodeMode (protectedRecordBytes record) of
                Just (observedMode, observedEpoch)
                    | observedMode /= wantedMode -> Left (ModeHeldByAnother (modeWireName observedMode) (modeWireName wantedMode))
                    | observedEpoch /= sourceEpoch -> Left (ModeEpochMismatch sourceEpoch observedEpoch)
                    | otherwise -> Right (key, record)
                Nothing -> Left (ModeMalformedRecord (recordKeyText key))

    readExactSourceLease :: forall session. ProtectedSession session -> IO (Either ModeError ProtectedRecord)
    readExactSourceLease session = do
        observed <- readProtectedRecord session (leaseLocationLeaseKey location)
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right Nothing -> Left (ModeLeaseMissing (runIdText run))
            Right (Just record)
                | protectedRecordVersion record /= sourceLeaseVersion ->
                    Left
                        ( ModeEvidenceMismatch
                            "bound lease record version"
                            (showWord (recordVersionWord sourceLeaseVersion))
                            (showWord (recordVersionWord (protectedRecordVersion record)))
                        )
                | protectedRecordBytes record /= sourceLeaseBytes ->
                    Left (ModeSnapshotMismatch "exact bound lease" "different bound lease")
                | otherwise -> Right record

{- | Which of the two ways a harness close root was reached.

Both authorize the same close, but they are not the same evidence, so the origin
is retained rather than erased: it travels onto the close authorization, so a
report or an operator message can say whether a close belongs to the run that is
still executing or to a recovery that reopened an abandoned one.
-}
data HarnessCloseOrigin
    = -- | The live run\'s own root authority is closing it.
      LiveHarnessClose
    | {- | The sweep reopened an abandoned run through 'withAbandonedHarnessRun'
      and recovery is closing it under a fresh broker generation.
      -}
      RecoveredHarnessClose
    deriving (Eq, Show)

{- | The exact live or recovered root that participates in Harness terminal close.

Closing a harness run used to need only the mode lease, the bound lease and the
session proof. All three are reachable from the live run, so there was no value
that distinguished "the live root is closing itself" from "recovery is closing an
abandoned run", and § EE\'s requirement that the close root be /derived from the
live root or abandoned-run recovery authority/ had no representation at all: any
holder of a run identity could close it.

The constructor is private. 'currentHarnessCloseRoot' consumes a live
'HarnessRoot', 'withAbandonedHarnessRun' mints the recovered one, and the
rotation continuations of 'withFreshHarnessInvocationFrom' and
'withFreshHarnessDestroyInvocation' mint the corresponding fresh live root.
The @runId@ index is generative, so a close root minted for one run cannot be
presented for another even when the run names coincide.
-}
data HarnessCloseRoot projectId runId brokerGeneration
    = HarnessCloseRoot
        HarnessCloseOrigin
        (RunId runId)
        Text
        (BrokerEpoch brokerGeneration)

type role HarnessCloseRoot nominal nominal nominal

instance Show (HarnessCloseRoot projectId runId brokerGeneration) where
    show (HarnessCloseRoot origin run project epoch) =
        "HarnessCloseRoot "
            <> show origin
            <> " "
            <> show run
            <> " "
            <> show project
            <> " "
            <> show epoch

harnessCloseRootRun :: HarnessCloseRoot projectId runId brokerGeneration -> RunId runId
harnessCloseRootRun (HarnessCloseRoot _ run _ _) = run

harnessCloseRootOrigin :: HarnessCloseRoot projectId runId brokerGeneration -> HarnessCloseOrigin
harnessCloseRootOrigin (HarnessCloseRoot origin _ _ _) = origin

{- | The live producer: the run that is still executing closes itself. Every
field is read off the root\'s own verified authority, so the project name, run,
and broker generation cannot be supplied independently of it.
-}
currentHarnessCloseRoot ::
    HarnessRoot projectId runId brokerGeneration verb ->
    HarnessCloseRoot projectId runId brokerGeneration
currentHarnessCloseRoot root =
    HarnessCloseRoot
        LiveHarnessClose
        (harnessRootRunId root)
        (rootAuthorityProjectName authority)
        (rootAuthorityEpoch authority)
  where
    authority = harnessRootAuthority root

{- | Authorization to run one harness run\'s terminal close projection, carrying
the fresh Closing epoch the project journal was moved to.

Its constructor is private and it is minted only after every session was proved
Closed, so a close cannot be authorized while operations are outstanding.
-}
data HarnessCloseAuthorization projectId runId
    = HarnessCloseAuthorization HarnessCloseOrigin (RunId runId) Text Word64

type role HarnessCloseAuthorization nominal nominal

instance Show (HarnessCloseAuthorization projectId runId) where
    show (HarnessCloseAuthorization origin run _ epoch) =
        "HarnessCloseAuthorization " <> show origin <> " " <> show run <> " " <> show epoch

harnessCloseRun :: HarnessCloseAuthorization projectId runId -> RunId runId
harnessCloseRun (HarnessCloseAuthorization _ run _ _) = run

harnessCloseEpoch :: HarnessCloseAuthorization projectId runId -> Word64
harnessCloseEpoch (HarnessCloseAuthorization _ _ _ epoch) = epoch

-- | Which way the close that this authorization ends was reached.
harnessCloseOrigin :: HarnessCloseAuthorization projectId runId -> HarnessCloseOrigin
harnessCloseOrigin (HarnessCloseAuthorization origin _ _ _) = origin

{- | Authorize terminal close for one harness run.

It requires the close root — the live run\'s or recovery\'s, and nothing a caller
can build — the exact Harness mode lease for this run, the bound lease, the
complete-session proof, and settled-destroy closure evidence for this exact
Harness scope. A true-pre-effect proof is deliberately rejected: only after
ordinary destroy has settled may this function persist the Closing epoch, so
recovery can finish terminal cleanup without abandoning live project resources.
Moving the project journal itself to @ClosingProject@ is
"HostBootstrap.Lifecycle.Session"\'s 'Session.beginClosingProject', which
contends on the same version session-opening advances.

The close root is checked against the bound lease and the mode lease rather than
trusted: the shared @runId@ and @brokerGeneration@ indices already rule out most
substitutions, but a root and a lease can still be minted for two /different/
projects under the same indices, and the epochs can disagree when a caller
retains a root across a generation boundary.
-}
authorizeHarnessClose ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    HarnessCloseRoot projectId runId brokerGeneration ->
    ProjectModeLease projectId (HarnessMode runId) brokerGeneration ->
    BoundRunLease (Harness projectId runId) specDigest planDigest brokerGeneration ->
    VerifiedAllSessionsClosed (Harness projectId runId) planId ->
    ProjectClosureEvidence (Harness projectId runId) ->
    IO (Either ModeError (HarnessCloseAuthorization projectId runId))
authorizeHarnessClose session project closeRoot modeLease bound closed closure =
    case checkHarnessCloseRoot project closeRoot modeLease run of
        Left failure -> pure (Left failure)
        Right ()
            | allSessionsClosedPlanDigest closed /= plan ->
                pure (Left (ModeSnapshotMismatch plan (allSessionsClosedPlanDigest closed)))
            | projectClosureEvidenceKind closure /= SettledDestroyClose ->
                pure (Left (ModeClosureMismatch "settled destroy" "pre-effect refusal"))
            | not (closureMatchesLease closure bound) ->
                pure (Left (ModeClosureMismatch "settled destroy for the current lease" "different generation or lease version"))
            | otherwise -> withOrdinaryProjectAdmission session project $
                withRecordKey (invocationKeyForRunKey project runKey) $ \key -> do
                    observed <- readProtectedRecord session key
                    case observed of
                        Left failure -> pure (Left (ModeStoreFailure failure))
                        Right initial -> case maybe (Just InvocationOpen) (decodeDisposition . protectedRecordBytes) initial of
                            Nothing -> pure (Left (ModeMalformedRecord (recordKeyText key)))
                            Just InvocationOpen -> do
                                begun <- beginClosingAfterSessionsKernel acquisitionJournalAdmissionKernel session closed key initial
                                case begun of
                                    Left failure -> pure (Left (ModeSessionFailure failure))
                                    Right proof -> do
                                        verified <- verifyClosingProjectEpochKernel session plan proof
                                        pure (either (Left . ModeSessionFailure) (Right . authorize) verified)
                            Just (InvocationClosing epoch) -> do
                                journal <- readProjectJournalState session plan
                                pure $ case journal of
                                    Left failure -> Left (ModeSessionFailure failure)
                                    Right (ClosingProject recorded) | recorded == epoch -> Right (authorize epoch)
                                    Right state -> Left (ModeEvidenceMismatch "closing project journal" (Text.pack (show (ClosingProject epoch))) (Text.pack (show state)))
                            Just recorded -> pure (Left (ModeEvidenceMismatch "terminal invocation disposition" "open Harness invocation" (Text.pack (show recorded))))
  where
    run = harnessBoundRunId bound
    runKey = runIdentityKey (HarnessRunIdentity run)
    plan = boundRunLeasePlanDigest bound
    authorize = HarnessCloseAuthorization (harnessCloseRootOrigin closeRoot) run plan

{- | The checks shared by every consumer of a 'HarnessCloseRoot': the root must
name this project, this exact run, and the same broker generation the held mode
lease does, and the mode must actually be this run\'s Harness mode.
-}
checkHarnessCloseRoot ::
    InstalledProjectIdentity projectId ->
    HarnessCloseRoot projectId runId brokerGeneration ->
    ProjectModeLease projectId (HarnessMode runId) brokerGeneration ->
    RunId runId ->
    Either ModeError ()
checkHarnessCloseRoot project (HarnessCloseRoot _ rootRun rootProject rootEpoch) modeLease run
    | rootProject /= installedProjectName project =
        Left (ModeClosureMismatch (installedProjectName project) rootProject)
    | runIdentityKey (HarnessRunIdentity rootRun)
        /= runIdentityKey (HarnessRunIdentity run) =
        Left
            ( ModeClosureMismatch
                ("harness:" <> runIdText run)
                ("harness:" <> runIdText rootRun)
            )
    | brokerEpochWord rootEpoch /= brokerEpochWord (projectModeLeaseEpoch modeLease) =
        Left
            ( ModeEpochMismatch
                (brokerEpochWord (projectModeLeaseEpoch modeLease))
                (brokerEpochWord rootEpoch)
            )
    | mode /= WireHarness (runIdentityKey (HarnessRunIdentity run)) =
        Left
            ( ModeWrongMode
                ("harness:" <> runIdText run)
                (modeWireName mode)
            )
    | otherwise = Right ()
  where
    ProjectModeLease mode _ _ _ = modeLease

{- | Resume a close that was already authorized and never finished.

'authorizeHarnessClose' consumes settled-destroy evidence and then persists the
Closing epoch **before** terminal finalization, exactly so a crash between those
two operations is resumable rather than indistinguishable from a live run. This
is that resumption, and it is the only route to a 'HarnessCloseAuthorization'
that does not persist a new epoch.

It cannot invent a close. The durable disposition is re-read inside the caller's
entry and must be exactly the @Closing@ epoch the recovery classification
observed; an Open or acknowledged record — a run that never reached its close —
is refused. It also needs no fresh 'VerifiedAllSessionsClosed': the close it
resumes already consumed one, and manufacturing a second proof for a dead run's
sessions is precisely what recovery must not do.

The close root is the recovery's, so what finishes the close is the reopening's
own authority under its fresh broker generation.
-}
resumeHarnessClose ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    HarnessCloseRoot projectId runId brokerGeneration ->
    ProjectModeLease projectId (HarnessMode runId) brokerGeneration ->
    BoundRunLease (Harness projectId runId) specDigest planDigest brokerGeneration ->
    -- | the epoch the abandoned run persisted; must be positive
    Word64 ->
    IO (Either ModeError (HarnessCloseAuthorization projectId runId))
resumeHarnessClose session project closeRoot modeLease bound epoch
    | epoch == 0 =
        pure (Left (ModeInvalidIdentity "a closing epoch must be positive"))
    | otherwise = case checkHarnessCloseRoot project closeRoot modeLease run of
        Left failure -> pure (Left failure)
        Right () -> do
            recorded <-
                readInvocationDispositionForKey
                    session
                    project
                    (runIdentityKey (HarnessRunIdentity run))
            case recorded of
                Left failure -> pure (Left failure)
                Right (InvocationClosing persisted)
                    | persisted == epoch ->
                        fmap (HarnessCloseAuthorization origin run plan epoch <$) $
                            verifyHarnessClosingJournal session plan epoch
                    | otherwise -> pure (Left (ModeEpochMismatch persisted epoch))
                Right InvocationOpen ->
                    pure (Left (ModeRecoveryRequired (runIdText run <> " has no persisted close to resume")))
                Right (InvocationAcknowledged key) ->
                    pure $
                        Left
                            ( ModeClosureMismatch
                                ("harness closing epoch " <> Text.pack (show epoch))
                                ("production acknowledgment " <> invocationCloseKeyText key)
                            )
  where
    run = harnessBoundRunId bound
    origin = harnessCloseRootOrigin closeRoot

    plan = boundRunLeasePlanDigest bound

verifyHarnessClosingJournal :: ProtectedSession session -> Text -> Word64 -> IO (Either ModeError ())
verifyHarnessClosingJournal session plan epoch = do
    journal <- readProjectJournalState session plan
    pure $ case journal of
        Left failure -> Left (ModeSessionFailure failure)
        Right (ClosingProject recorded)
            | recorded == epoch -> Right ()
            | otherwise -> Left (ModeEpochMismatch recorded epoch)
        Right ClosedProject -> Right ()
        Right _ -> Left (ModeClosureMismatch "the exact closing Harness journal" "open project")

{- | Proof that a harness run reached terminal @ClosedProject@ and gave its mode
back.
-}
data ClosedHarnessProject projectId runId = ClosedHarnessProject (RunId runId)

type role ClosedHarnessProject nominal nominal

instance Show (ClosedHarnessProject projectId runId) where
    show (ClosedHarnessProject run) = "ClosedHarnessProject " <> show run

closedHarnessProjectRun :: ClosedHarnessProject projectId runId -> RunId runId
closedHarnessProjectRun (ClosedHarnessProject run) = run

{- | The terminal finalizer: close the run\'s lease, then release the exact
Harness mode epoch **last**.

Mode is released after the lease. If the process dies between those writes,
the liveness-guarded sweep releases the retained mode after reading the
closed lease (§ Y).
-}
finalizeHarnessClose ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    HarnessCloseAuthorization projectId runId ->
    IO (Either ModeError (ClosedHarnessProject projectId runId))
finalizeHarnessClose session project (HarnessCloseAuthorization _ run plan epoch) =
    withOrdinaryProjectAdmission session project $
        withModeResult (readInvocationDispositionForKey session project runKey) $ \disposition ->
            case disposition of
                InvocationClosing recorded | recorded == epoch -> do
                    journal <- settleHarnessClosingJournalKernel acquisitionJournalAdmissionKernel session plan epoch
                    case journal of
                        Left failure -> pure (Left (ModeSessionFailure failure))
                        Right () -> withModeResult (closeLeaseForKey session project runKey) $ \() -> do
                            released <- releaseMode session project (WireHarness runKey)
                            pure (ClosedHarnessProject run <$ released)
                other -> pure (Left (ModeEvidenceMismatch "terminal invocation disposition" (Text.pack (show (InvocationClosing epoch))) (Text.pack (show other))))
  where
    runKey = runIdentityKey (HarnessRunIdentity run)

{- | Terminal harness close for a run that provably acquired nothing: record the
run\'s lease Closed, then release the exact Harness mode epoch last. The
next liveness-guarded sweep can release the retained mode if the process dies
after recording the Closed lease.

This is the __short__ close, and it is deliberately restricted to the
'PreEffectRefusalClose' branch of 'ProjectClosureEvidence'. A settled destroy
released real resources, so its close has to persist a Closing epoch before the
terminal projection runs and resume it after a crash — that is
'authorizeHarnessClose' followed by 'finalizeHarnessClose', and routing settled
evidence through here would skip the epoch entirely and leave a half-finished
close indistinguishable from a live run. The evidence argument was previously
ignored, so nothing enforced that.

Both halves of the close root pair are required rather than a bare 'RunId': the
run identity is read off the close root, so a caller cannot close a run it holds
no close authority for.
-}
closeHarnessRun ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    HarnessCloseRoot projectId runId brokerGeneration ->
    ProjectModeLease projectId (HarnessMode runId) brokerGeneration ->
    ProjectClosureEvidence (Harness projectId runId) ->
    IO (Either ModeError ())
closeHarnessRun session project closeRoot modeLease evidence =
    case checkHarnessCloseRoot project closeRoot modeLease run of
        Left failure -> pure (Left failure)
        Right () -> case projectClosureEvidenceKind evidence of
            SettledDestroyClose ->
                pure (Left (ModeClosureMismatch "pre-effect refusal" "settled destroy"))
            PreEffectRefusalClose -> do
                checked <- verifyHarnessShortClose session project runKey (brokerEpochWord (projectModeLeaseEpoch modeLease))
                case checked of
                    Left failure -> pure (Left failure)
                    Right () -> do
                        closed <- closeLeaseForKey session project runKey
                        case closed of
                            Left failure -> pure (Left failure)
                            Right () -> releaseMode session project (WireHarness runKey)
  where
    run = harnessCloseRootRun closeRoot
    runKey = runIdentityKey (HarnessRunIdentity run)

-- A previously obtained no-effect proof is not a snapshot of the close entry.
-- Recheck the current lease and ownership before its close removes the run from
-- the abandoned-run sweep. Session opening and this check share the store entry.
verifyHarnessShortClose ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunKey ->
    Word64 ->
    IO (Either ModeError ())
verifyHarnessShortClose session project run expectedEpoch =
    withOrdinaryProjectAdmission session project $
        withRecordKey (leaseKeyForRunKey project run) $ \key -> do
            observed <- readProtectedRecord session key
            case observed of
                Left failure -> pure (Left (ModeStoreFailure failure))
                Right Nothing -> pure (Left (ModeLeaseMissing (runKeyText run)))
                Right (Just record) -> case decodeLease (protectedRecordBytes record) of
                    Nothing -> pure (Left (ModeMalformedRecord (recordKeyText key)))
                    Just state
                        | leaseEpoch state /= expectedEpoch ->
                            pure (Left (ModeEpochMismatch expectedEpoch (leaseEpoch state)))
                    Just LeaseUnbound{} ->
                        withModeResult (pure (isUnboundOwnershipKeyForName projectName run)) $ \isOwned ->
                            fmap (fmap (const ())) (verifyNoProjectRecords session isOwned)
                    Just (LeaseBound _ _ planDigest) ->
                        case isBoundOwnershipKeyForPlan projectName run planDigest of
                            Left failure -> pure (Left failure)
                            Right isOwned -> do
                                absent <- verifyNoProjectRecords session isOwned
                                case absent of
                                    Left failure -> pure (Left failure)
                                    Right _ -> do
                                        closed <- verifyAllSessionsClosed session planDigest
                                        pure (either (Left . ModeSessionFailure) (const (Right ())) closed)
                    Just LeaseClosed{} -> pure (Right ())
                    Just other -> pure (Left (ModeLeaseNotBindable (runKeyText run) (leaseStateName other)))
  where
    projectName = installedProjectName project

-- Abandoned-run recovery -------------------------------------------------------------------

data IncompleteLeaseKind
    = -- | Recorded before any plan snapshot existed.
      IncompleteUnbound
    | -- | Bound to a plan snapshot; its spec and plan digests are recorded.
      IncompleteBound Text Text
    deriving (Eq, Show)

{- | An abandoned lease the sweep observed at one store version. Its constructor
is private: a caller cannot manufacture a run to skip.
-}
data VerifiedIncompleteRunLease projectId
    = VerifiedIncompleteRunLease RunKey IncompleteLeaseKind

type role VerifiedIncompleteRunLease nominal

instance Show (VerifiedIncompleteRunLease projectId) where
    show (VerifiedIncompleteRunLease run kind) =
        "VerifiedIncompleteRunLease " <> show (runKeyText run) <> " " <> show kind

incompleteRunLeaseRunText :: VerifiedIncompleteRunLease projectId -> Text
incompleteRunLeaseRunText (VerifiedIncompleteRunLease run _) = runKeyText run

incompleteRunLeaseRunKey :: VerifiedIncompleteRunLease projectId -> RunKey
incompleteRunLeaseRunKey (VerifiedIncompleteRunLease run _) = run

incompleteRunLeaseKind :: VerifiedIncompleteRunLease projectId -> IncompleteLeaseKind
incompleteRunLeaseKind (VerifiedIncompleteRunLease _ kind) = kind

{- | Proof that the sweep observed an empty incomplete-lease set. 'withHarnessRoot'
consumes it and re-verifies emptiness inside its own entry, so racing the sweep
cannot bypass unresolved ownership.
-}
data ClosedAbandonedHarnessRuns projectId
    = ClosedAbandonedHarnessRuns Int

type role ClosedAbandonedHarnessRuns nominal

instance Show (ClosedAbandonedHarnessRuns projectId) where
    show (ClosedAbandonedHarnessRuns closed) =
        "ClosedAbandonedHarnessRuns " <> show closed

closedAbandonedHarnessRunsCount :: ClosedAbandonedHarnessRuns projectId -> Int
closedAbandonedHarnessRunsCount (ClosedAbandonedHarnessRuns closed) = closed

{- | Enumerate every incomplete lease at one store version and settle it.

Both kinds reach a fold callback, because both can own durable state. An
unbound member's callback runs /before/ the sweep closes its lease, so whatever
that run acquired outside the lease — its @.test_data@ generation, for instance
— is reclaimed while the run is still identifiable; only then is the lease
closed, and only behind 'verifyUnboundLeaseHasNoEffects'. A bound member is
handed to its own callback, which must resolve it. The sweep then re-reads the
leases and refuses to finish while any is still incomplete, so neither callback
can return a no-op success. Only an empty final set mints
'ClosedAbandonedHarnessRuns'.
-}
recoverAbandonedHarnessRuns ::
    forall projectId.
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    -- | reclaim an unbound run's owned state, before its lease is closed
    ( VerifiedIncompleteRunLease projectId ->
      IO (Either ModeError ())
    ) ->
    -- | resolve a bound run, which may own real lifecycle resources
    ( VerifiedIncompleteRunLease projectId ->
      IO (Either ModeError ())
    ) ->
    IO (Either ModeError (ClosedAbandonedHarnessRuns projectId))
recoverAbandonedHarnessRuns store project reclaimUnbound resolveBound = do
    observed <- runProtected store $ \session ->
        withModeResult (abandonedHarnessLeases session project) $ \leases ->
            fmap (leases <$) (releaseClosedHarnessMode session project)
    case observed of
        Left failure -> pure (Left failure)
        Right leases -> do
            settled <- traverseEither settleOne leases
            case settled of
                Left failure -> pure (Left failure)
                Right () -> do
                    -- Recheck after the callbacks: a fold that resolved nothing
                    -- cannot report a vacuous success.
                    remaining <- runProtected store (\session -> abandonedHarnessLeases session project)
                    case remaining of
                        Left failure -> pure (Left failure)
                        Right [] -> pure (Right (ClosedAbandonedHarnessRuns (length leases)))
                        Right (unresolved : _) ->
                            pure
                                ( Left
                                    ( ModeRecoveryRequired
                                        (incompleteRunLeaseRunText unresolved)
                                    )
                                )
  where
    settleOne :: VerifiedIncompleteRunLease projectId -> IO (Either ModeError ())
    settleOne lease = case incompleteRunLeaseKind lease of
        IncompleteUnbound -> do
            reclaimed <- reclaimUnbound lease
            case reclaimed of
                Left failure -> pure (Left failure)
                Right () -> runProtected store $ \session -> do
                    proof <-
                        verifyUnboundLeaseHasNoEffectsForKey
                            session
                            project
                            (incompleteRunLeaseRunKey lease)
                    case proof of
                        Left failure -> pure (Left failure)
                        Right _ -> do
                            closed <-
                                closeLeaseForKey
                                    session
                                    project
                                    (incompleteRunLeaseRunKey lease)
                            case closed of
                                Left failure -> pure (Left failure)
                                Right () ->
                                    releaseModeIfRunKey
                                        session
                                        project
                                        (incompleteRunLeaseRunKey lease)
        IncompleteBound _ _ -> resolveBound lease

-- The owner holds project liveness. Check the exact retained mode and lease
-- inside the same protected entry before repairing an interrupted close.
releaseClosedHarnessMode ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    IO (Either ModeError ())
releaseClosedHarnessMode session project =
    withModeResult (currentMode session project) $ \held ->
        case held of
            Just mode@(WireHarness run)
                | not (isProductionRunKey run) ->
                    withRecordKey (leaseKeyForRunKey project run) $ \leaseKey -> do
                        observed <- readProtectedRecord session leaseKey
                        case observed of
                            Left failure -> pure (Left (ModeStoreFailure failure))
                            Right Nothing -> releaseMode session project mode
                            Right (Just record) -> case decodeLease (protectedRecordBytes record) of
                                Nothing -> pure (Left (ModeMalformedRecord (recordKeyText leaseKey)))
                                Just LeaseClosed{} -> releaseMode session project mode
                                Just _ -> pure (Right ())
            _ -> pure (Right ())

-- Reopening an abandoned bound run ----------------------------------------------------------

{- | Everything reopening one abandoned __bound__ harness run establishes.

Read the field list as the boundary, because it is the whole of what recovery
gets. There is no 'HarnessAuthority', no fresh 'LifecycleProfile', no
'UnboundRunLease' to bind to a different snapshot, and the root authority is
@VerbDestroy@ — never @VerbUp@. So a reopened run can settle what its
predecessor left behind and nothing else: it cannot mint a normal config, start
new lifecycle work, or hand harness planning authority to a project.

The four indices are all generative and shared across the fields, so the
snapshot, the lease, the destroy root and the close root are pinned to /this/
reopening: none of them can be mixed with a value from the live run or from a
second reopening.
-}
data AbandonedHarnessRun projectId oldRunId specDigest planDigest planId brokerGeneration
    = AbandonedHarnessRun
    { abandonedHarnessRunId :: RunId oldRunId
    -- ^ the abandoned run this reopening belongs to
    , abandonedHarnessProject :: InstalledProjectIdentity projectId
    -- ^ the independently installed identity retained by the reopening
    , abandonedHarnessSnapshot ::
        VerifiedPlanSnapshot (Harness projectId oldRunId) specDigest planDigest
    -- ^ the exact plan snapshot the old lease was bound to, read back durably
    , abandonedHarnessBoundLease ::
        BoundRunLease (Harness projectId oldRunId) specDigest planDigest brokerGeneration
    -- ^ the /already-bound/ lease, retained on the fresh broker generation
    , abandonedHarnessModeLease ::
        ProjectModeLease projectId (HarnessMode oldRunId) brokerGeneration
    -- ^ the old run's own project-wide Harness mode, likewise retained
    , abandonedHarnessDestroyRoot ::
        RootInvocationAuthority (Harness projectId oldRunId) brokerGeneration VerbDestroy
    -- ^ recovery's only root authority: @destroy@, so it can release and not acquire
    , abandonedHarnessRecovery :: HarnessBoundRecovery projectId oldRunId
    -- ^ the exhaustive first branch: a persisted Closing epoch, or Open revision recovery
    , abandonedHarnessCloseRoot :: HarnessCloseRoot projectId oldRunId brokerGeneration
    -- ^ the narrow close authority, marked 'RecoveredHarnessClose'
    , abandonedHarnessBroker :: BrokerEpoch brokerGeneration
    -- ^ the fresh authority broker every retained record was rebound onto
    , abandonedHarnessAdmission ::
        Maybe (CurrentBrokerSessionAdmission (Harness projectId oldRunId) planId brokerGeneration)
    -- ^ the admission only both complete sets can mint
    , abandonedHarnessChildPlans :: Map.Map Text Text
    -- ^ actual journal and resource plan addresses of the verified catalog's child frames
    }

type role AbandonedHarnessRun nominal nominal nominal nominal nominal nominal

-- | Borrow the signing capability of the reopened run's current Destroy root.
withAbandonedHarnessRecoveryBroker ::
    ProtectedStore ->
    ProjectSigningKey ->
    AbandonedHarnessRun projectId runId specDigest planDigest planId brokerGeneration ->
    ( HandoffScope (Harness projectId runId) ->
      RootBroker (Harness projectId runId) brokerGeneration VerbDestroy ->
      IO result
    ) ->
    IO (Either ModeError result)
withAbandonedHarnessRecoveryBroker store signing reopened use =
    withModeResult checkCurrent $ \() ->
        fmap (either (Left . ModeOwnershipUnresolved run . Text.pack . handoffErrorMessage) Right) $
            withAbandonedHarnessDestroyBrokerKernel (AbandonedHarnessHandoffScope project run root) store signing use
  where
    root = abandonedHarnessDestroyRoot reopened
    project = abandonedHarnessProject reopened
    runId = abandonedHarnessRunId reopened
    run = runIdText runId
    runKey = runIdentityKey (HarnessRunIdentity runId)
    epoch = rootAuthorityEpoch root
    generation = brokerEpochWord epoch
    BoundRunLease _ location spec plan _ version _ = abandonedHarnessBoundLease reopened
    checkCurrent = runProtected store $ \session ->
        withModeResult (fmap (either (Left . ModeAuthorityFailure) Right) (validateAllocatedBrokerEpochKernel session epoch)) $ \() ->
            withModeResult (readAbandonedHarnessMode session project runId) $ \(_, heldMode) ->
                if protectedRecordBytes heldMode /= encodeMode (WireHarness runKey) generation
                    then pure (Left (ModeOwnershipUnresolved run "the abandoned recovery broker's mode changed"))
                    else withModeResult (readInvocationDispositionForKey session project runKey) $ \disposition ->
                        case disposition of
                            InvocationOpen -> verifyLease session
                            _ -> pure (Left (ModeOwnershipUnresolved run "the abandoned recovery invocation is no longer open"))

    verifyLease :: ProtectedSession session -> IO (Either ModeError ())
    verifyLease session = do
        observed <- readProtectedRecord session (leaseLocationLeaseKey location)
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right (Just record)
                | protectedRecordVersion record == version
                , protectedRecordBytes record == encodeLease (LeaseBound generation spec plan) ->
                    Right ()
            _ -> Left (ModeOwnershipUnresolved run "the abandoned recovery broker's bound lease changed")

verifyAbandonedHarnessSessionsClosed ::
    ProtectedSession session ->
    AbandonedHarnessRun projectId runId specDigest planDigest planId brokerGeneration ->
    IO (Either ModeError (VerifiedAllSessionsClosed (Harness projectId runId) recoveredPlanId))
verifyAbandonedHarnessSessionsClosed session reopened =
    withModeResult (foldM checkChild (Right ()) (nub (Map.elems (abandonedHarnessChildPlans reopened)))) $ \() ->
        fmap (either (Left . ModeSessionFailure) Right) $
            verifyAllSessionsClosed session (planSnapshotPlanDigest (abandonedHarnessSnapshot reopened))
  where
    checkChild (Left failure) _ = pure (Left failure)
    checkChild (Right ()) plan = fmap (either (Left . ModeSessionFailure) (const (Right ()))) (verifyAllSessionsClosed session plan)

{- | A reopening whose generative indices are hidden, so the protected
transaction that mints it can complete before the continuation runs.
-}
data SomeAbandonedHarnessRun projectId
    = forall oldRunId specDigest planDigest planId brokerGeneration.
        SomeAbandonedHarnessRun
        (AbandonedHarnessRun projectId oldRunId specDigest planDigest planId brokerGeneration)

{- | Reopen one abandoned __bound__ harness run under a fresh broker generation.

This is the opener the sweep's bound-lease callback needs. Before it existed, the
one provably-nothing-acquired branch could be closed, but the close went through a
bare 'RunId' — so every other branch could only be /named/ in a refusal string,
and even the branch that did resolve carried no authority saying who was allowed
to resolve it.

Every step is ordered so a crash leaves the store no worse than it found it:

1. the lease must still be recorded @bound@ to the same two digests the sweep
   observed. The sweep read it at an earlier store version, so this is a
   recheck, not a repetition — a lease that closed or was rebound in between is
   refused rather than reopened;
2. the persisted plan snapshot is read back and its digests must equal the
   lease's. That is what makes the yielded snapshot /the old run's/ rather than
   whatever is currently persisted, so a substituted snapshot cannot be presented
   as this run's;
3. the durable invocation record is classified __before__ any authority is
   minted, so the exhaustive Closing-versus-Open branch is decided from the dead
   run's own state;
4. a fresh broker generation is allocated and the @destroy@ root verified under
   it. Recovery never resumes the old generation: the old generation's tokens,
   permits and admissions must all be fenced out, and reusing its epoch would
   make a delayed one from the dead run indistinguishable from a live one;
5. the old run's Harness mode and bound lease are retained onto that fresh
   generation. Neither identity changes — same mode, same run, same snapshot
   digests — only the generation they are recorded under.

Retaining is not inert, and it is worth being explicit about: a reopening that
then refuses (a persisted Closing epoch, either migration branch) leaves the mode
and lease recorded under the new generation. Nothing reads a retained record's
generation to resume — 'bindRunLease' compares generations only for an /unbound/
lease, 'releaseMode' compares the mode alone, and a close journal is keyed by its
Closing epoch — so a second reopening reads exactly the same state and reaches
exactly the same branch. The records that must not change across a reopening are
the snapshot and the invocation disposition, and this opener writes neither.

The continuation runs /outside/ the protected entry, exactly as
'withHarnessRoot''s does, because resolving a run needs many further protected
transactions.
-}
withAbandonedHarnessRun ::
    forall projectId result.
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    -- | the bound lease the sweep minted; an unbound one is refused
    VerifiedIncompleteRunLease projectId ->
    ( forall
        (oldRunId :: Type)
        (specDigest :: Type)
        (planDigest :: Type)
        (planId :: Type)
        (brokerGeneration :: Type).
      AbandonedHarnessRun projectId oldRunId specDigest planDigest planId brokerGeneration ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withAbandonedHarnessRun store project lease use = case incompleteRunLeaseKind lease of
    IncompleteUnbound ->
        -- An unbound lease has no snapshot, so there is nothing to reopen: the
        -- sweep closes it behind 'verifyUnboundLeaseHasNoEffects' instead.
        pure (Left (ModeLeaseNotBindable (runKeyText runKey) "unbound"))
    IncompleteBound recordedSpec recordedPlan ->
        withReifiedRunId runKey $ \run -> do
            prepared <- runProtected store (reopen run recordedSpec recordedPlan)
            case prepared of
                Left failure -> pure (Left failure)
                Right (SomeAbandonedHarnessRun reopened) -> use reopened
  where
    runKey = incompleteRunLeaseRunKey lease

    reopen ::
        RunId oldRunId ->
        Text ->
        Text ->
        ProtectedSession session ->
        IO (Either ModeError (SomeAbandonedHarnessRun projectId))
    reopen run recordedSpec recordedPlan session =
        withOrdinaryProjectAdmission session project $ do
            stillBound <- leaseStillBoundTo session project runKey recordedSpec recordedPlan
            case stillBound of
                Left failure -> pure (Left failure)
                Right () -> do
                    classifyHarnessBoundRunFor session project run (incompleteRunLeaseKind lease) $ \recovery ->
                        case makeLeaseLocation store project runKey of
                            Left failure -> pure (Left failure)
                            Right location ->
                                verifyPlanSnapshotInSession
                                    session
                                    (leaseLocationSnapshotKey location)
                                    (HarnessRunIdentity run)
                                    (installedProjectName project)
                                    (leaseLocationStoreIdentity location)
                                    $ \snapshot ->
                                        case checkSnapshotDigests recovery snapshot recordedSpec recordedPlan of
                                            Left failure -> pure (Left failure)
                                            Right () ->
                                                withModeResult (verifyRecoveryJournal recovery) $ \() ->
                                                    withModeResult (readAbandonedHarnessMode session project run) $ \modeRecord -> do
                                                        operator <- verifyOsPrincipal session
                                                        case operator of
                                                            Left failure ->
                                                                pure (Left (ModeAuthorityFailure failure))
                                                            Right authorized ->
                                                                withModeResult (preflightRootedChildReleases session run snapshot recovery modeRecord) $ \() ->
                                                                    withFreshEpoch session project $ \epoch ->
                                                                        withVerifiedRoot
                                                                            HarnessRootScope
                                                                            session
                                                                            project
                                                                            authorized
                                                                            epoch
                                                                            ProjectDestroy
                                                                            ( retain
                                                                                run
                                                                                session
                                                                                snapshot
                                                                                (recordedSpec, recordedPlan)
                                                                                recovery
                                                                                modeRecord
                                                                                epoch
                                                                            )
      where
        verifyRecoveryJournal (HarnessPersistedClosing epoch) = verifyHarnessClosingJournal session recordedPlan epoch
        verifyRecoveryJournal (HarnessOpenRevisionRecovery _) = pure (Right ())

    preflightRootedChildReleases ::
        ProtectedSession session ->
        RunId oldRunId ->
        VerifiedPlanSnapshot (Harness projectId oldRunId) specDigest planDigest ->
        HarnessBoundRecovery projectId oldRunId ->
        (RecordKey, ProtectedRecord) ->
        IO (Either ModeError ())
    preflightRootedChildReleases session run snapshot recovery (_, modeRecord) =
        case (recovery, decodeMode (protectedRecordBytes modeRecord)) of
            (HarnessOpenRevisionRecovery revision, Just (_, current))
                | NormalRevision <- openRevisionKind revision ->
                    preflightAbandonedRootedChildSessions session (installedProjectName project) ("harness:" <> runIdText run) current snapshot
            _ -> pure (Right ())

    retain ::
        RunId oldRunId ->
        ProtectedSession session ->
        VerifiedPlanSnapshot (Harness projectId oldRunId) specDigest planDigest ->
        (Text, Text) ->
        HarnessBoundRecovery projectId oldRunId ->
        (RecordKey, ProtectedRecord) ->
        BrokerEpoch brokerGeneration ->
        RootInvocationAuthority (Harness projectId oldRunId) brokerGeneration VerbDestroy ->
        IO (Either ModeError (SomeAbandonedHarnessRun projectId))
    retain run session snapshot recordedDigests recovery modeRecord epoch root = do
        retained <- retainAbandonedHarnessMode session project run modeRecord epoch
        case retained of
            Left failure -> pure (Left failure)
            Right modeLease -> do
                rebound <-
                    retainBoundLeaseGeneration
                        store
                        session
                        project
                        run
                        snapshot
                        recordedDigests
                        epoch
                case rebound of
                    Left failure -> pure (Left failure)
                    Right bound -> do
                        admitted <- case recovery of
                            HarnessPersistedClosing _ -> pure (Right (Map.empty, Nothing))
                            HarnessOpenRevisionRecovery _ ->
                                withModeResult (recoverRootedChildSessions session run snapshot recovery epoch) $ \(childPlans, reboundCatalog) ->
                                    withModeResult (foldM (readmitChild session epoch) (Right ()) (nub (Map.elems childPlans))) $ \() ->
                                        withModeResult (readmitSessions session (planSnapshotPlanDigest snapshot) epoch) $ \sessionAdmission ->
                                            fmap ((childPlans, Just sessionAdmission) <$) $
                                                maybe (pure (Right ())) (retainRecoveredRootedCatalog session epoch) reboundCatalog
                        pure $ case admitted of
                            Left failure -> Left failure
                            Right (childPlans, admission) ->
                                Right
                                    ( SomeAbandonedHarnessRun
                                        AbandonedHarnessRun
                                            { abandonedHarnessRunId = run
                                            , abandonedHarnessProject = project
                                            , abandonedHarnessSnapshot = snapshot
                                            , abandonedHarnessBoundLease = bound
                                            , abandonedHarnessModeLease = modeLease
                                            , abandonedHarnessDestroyRoot = root
                                            , abandonedHarnessRecovery = recovery
                                            , abandonedHarnessCloseRoot =
                                                HarnessCloseRoot
                                                    RecoveredHarnessClose
                                                    run
                                                    (installedProjectName project)
                                                    epoch
                                            , abandonedHarnessBroker = epoch
                                            , abandonedHarnessAdmission = admission
                                            , abandonedHarnessChildPlans = childPlans
                                            }
                                    )

    {- Fence the dead generation's permits, verify the paired complete session
    and operation sets, run the recorded-session interpreter over them, and mint
    the admission the three of them together authorize.

    The order is § EE's and each step depends on the one before it: the fence
    must be rotated before the interpreter settles anything, because the phase it
    writes records the epoch under which the operation was abandoned; the
    manifest must be verified before the interpreter runs, because the
    interpreter drives the manifest's members rather than re-enumerating; and the
    admission is minted last from all three, so no partial evidence can produce
    one.

    All four run inside the reopening's own protected entry, so a concurrent
    holder cannot open a session between the interpretation and the admission. -}
    readmitSessions ::
        forall session oldRunId planId brokerGeneration.
        ProtectedSession session ->
        Text ->
        BrokerEpoch brokerGeneration ->
        IO (Either ModeError (CurrentBrokerSessionAdmission (Harness projectId oldRunId) planId brokerGeneration))
    readmitSessions session planDigest epoch = do
        journalForFence <- openProjectJournal session planDigest
        fenced <- case journalForFence of
            Left failure -> pure (Left failure)
            Right permit -> fenceOldPermits session permit
        case fenced of
            Left failure -> pure (Left (ModeSessionFailure failure))
            Right fencedPermits -> do
                manifested <- verifySessionManifest session planDigest
                case manifested of
                    Left failure -> pure (Left (ModeSessionFailure failure))
                    Right manifest -> do
                        journal <- openProjectJournal session planDigest
                        case journal of
                            Left failure -> pure (Left (ModeSessionFailure failure))
                            Right (permit :: ProjectPermit (Harness projectId oldRunId) planId) -> do
                                driven <-
                                    interpretRecordedSessions
                                        session
                                        epoch
                                        manifest
                                        fencedPermits
                                        permit
                                case driven of
                                    Left failure -> pure (Left (ModeSessionFailure failure))
                                    Right (interpreted, _spent) -> do
                                        admitted <-
                                            admitCurrentBroker
                                                session
                                                epoch
                                                manifest
                                                fencedPermits
                                                interpreted
                                        pure (either (Left . ModeSessionFailure) Right admitted)

    readmitChild :: ProtectedSession session -> BrokerEpoch brokerGeneration -> Either ModeError () -> Text -> IO (Either ModeError ())
    readmitChild _ _ (Left failure) _ = pure (Left failure)
    readmitChild session epoch (Right ()) plan = do
        observed <- verifySessionManifest session plan
        case observed of
            Left failure -> pure (Left (ModeSessionFailure failure))
            Right manifest
                | not (any manifestSessionIsOpen (manifestSessions manifest)) -> pure (Right ())
                | otherwise -> do
                    safe <- verifyNoUnknownSessionOperations session plan
                    case safe of
                        Left failure -> pure (Left (ModeSessionFailure failure))
                        Right () -> fmap (fmap (const ())) (readmitSessions session plan epoch)

    recoverRootedChildSessions ::
        ProtectedSession session ->
        RunId oldRunId ->
        VerifiedPlanSnapshot (Harness projectId oldRunId) specDigest planDigest ->
        HarnessBoundRecovery projectId oldRunId ->
        BrokerEpoch brokerGeneration ->
        IO (Either ModeError (Map.Map Text Text, Maybe (RecordKey, ByteString)))
    recoverRootedChildSessions session run snapshot recovery epoch = case recovery of
        HarnessOpenRevisionRecovery revision | NormalRevision <- openRevisionKind revision ->
            withModeResult (recoverAbandonedRootedChildSessions session (installedProjectName project) ("harness:" <> runIdText run) epoch snapshot) $ \childCatalog ->
                withModeResult (pure (recoveryCanonicalSnapshot snapshot)) $ \canonical ->
                    fmap (childCatalog <$) (recoverLocalRootReleaseCheckpoints session (installedProjectName project) (runIdText run) epoch canonical)
        _ -> pure (Right (Map.empty, Nothing))

    {- The lease and the persisted snapshot must name the same revision — except
    across a committed activation barrier, where they are *supposed* to differ.

    A completed migration bound the lease to the candidate and could not rewrite
    the immutable snapshot record, so the divergence there is the evidence that
    the barrier was crossed rather than a substitution. The snapshot the
    reopening yields stays the old revision's, which is what teardown of the
    superseded revision needs. -}
    checkSnapshotDigests ::
        HarnessBoundRecovery projectId oldRunId ->
        VerifiedPlanSnapshot (Harness projectId oldRunId) specDigest planDigest ->
        Text ->
        Text ->
        Either ModeError ()
    checkSnapshotDigests _recovery snapshot recordedSpec recordedPlan
        | planSnapshotSpecDigest snapshot /= recordedSpec =
            Left (ModeSnapshotMismatch recordedSpec (planSnapshotSpecDigest snapshot))
        | planSnapshotPlanDigest snapshot /= recordedPlan =
            Left (ModeSnapshotMismatch recordedPlan (planSnapshotPlanDigest snapshot))
        | otherwise = Right ()

{- | Read only catalogs for the verified abandoned run. Each old child
journal is indexed by the exact child-plan digest in that catalog, while the
rooted attachment and checkpoint are indexed by the root plan's lineage.
-}
recoverAbandonedRootedChildSessions ::
    ProtectedSession session ->
    Text ->
    Text ->
    BrokerEpoch brokerGeneration ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    IO (Either ModeError (Map.Map Text Text, Maybe (RecordKey, ByteString)))
recoverAbandonedRootedChildSessions session project profile epoch snapshot =
    withModeResult (readArchivedRootedCatalogs session project profile (brokerEpochWord epoch - 1) snapshot) $ \archives ->
        case verifyArchives archives of
            Left failure -> pure (Left failure)
            Right (plans, rebound, frames) -> fmap ((plans, rebound) <$) (foldM readFrame (Right ()) frames)
  where
    catalogPrefix = "catalog/" <> project <> "/" <> profile
    rootPlan = planSnapshotPlanDigest snapshot
    storeIdentity = protectedStoreIdentityText (sessionStoreIdentity session)

    verifyArchives archives = do
        let frames = [(generation, frame, plan, path) | (generation, _, _, catalog) <- archives, (frame, plan, path) <- catalog]
        plans <- foldM rememberPlan Map.empty frames
        projections <- traverse rebase archives
        rebound <- case nub projections of
            [] -> Right Nothing
            [payload] -> do
                key <-
                    either (Left . ModeStoreFailure) Right $
                        mkRecordName (catalogPrefix <> "/" <> showWord (brokerEpochWord epoch)) >>= mkRecordKey
                Right (Just (key, payload))
            _ -> Left (ModeMalformedRecord "recorded catalogs disagree on the retained frame projection")
        Right (plans, rebound, frames)

    rebase (generation, rootFrame, raw, _) =
        either (Left . ModeMalformedRecord) Right $
            rebaseRecordedRootedPlanCatalogKernel project profile generation (brokerEpochWord epoch) storeIdentity (planSnapshotSpecDigest snapshot) rootPlan rootFrame raw

    rememberPlan completed (_, frame, journalPlan, _)
        | Just expected <- Map.lookup frame completed
        , expected /= journalPlan =
            Left (ModeEvidenceMismatch ("child catalog plan for " <> frame) expected journalPlan)
        | otherwise = Right (Map.insert frame journalPlan completed)

    readFrame (Left failure) _ = pure (Left failure)
    readFrame (Right ()) (generation, frame, journalPlan, path) = do
        rows <- findUnresolvedSessionOperations session journalPlan
        case rows of
            Left failure -> pure (Left (ModeSessionFailure failure))
            Right operations -> foldM (readOperation generation frame path) (Right ()) operations

    readOperation _ _ _ (Left failure) _ = pure (Left failure)
    readOperation generation frame path (Right ()) row = do
        let (journalPlan, sid, operation, _, _, _) = unresolvedOperationFields row
            catalog = catalogPrefix <> "/" <> showWord generation
            checkpoint oldGeneration fence
                | oldGeneration == generation = readAbandonedRootedReleaseCheckpointKernel session rootPlan catalog journalPlan frame path sid operation generation fence
                | otherwise = pure (Right Nothing)
        reconciled <- reconcileAbandonedRootedReleaseKernel session epoch row checkpoint
        pure (either (Left . ModeSessionFailure) (const (Right ())) reconciled)

{- | Use the exact old catalogs for both read-only refusal and current-broker
reconciliation. Only the latter selects a successor catalog.
-}
readArchivedRootedCatalogs ::
    ProtectedSession session ->
    Text ->
    Text ->
    Word64 ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    IO (Either ModeError [(Word64, Text, ByteString, [(Text, Text, [Text])])])
readArchivedRootedCatalogs session project profile maximumGeneration snapshot =
    case mkRecordName ("catalog/" <> project <> "/" <> profile) of
        Left failure -> pure (Left (ModeStoreFailure failure))
        Right encodedPrefix -> do
            listed <- listProtectedRecords session
            case listed of
                Left failure -> pure (Left (ModeStoreFailure failure))
                Right keys -> case catMaybes <$> traverse (catalogAddress encodedPrefix) keys of
                    Left failure -> pure (Left failure)
                    Right catalogs -> fmap sequence (traverse readCatalog catalogs)
  where
    catalogAddress encodedPrefix key = case Text.stripPrefix (encodedPrefix <> "..") (recordKeyText key) of
        Nothing -> Right Nothing
        Just suffix -> case readWord suffix of
            Just generation | generation > 0 && generation <= maximumGeneration -> Right (Just (generation, key))
            _ -> Left (ModeMalformedRecord (recordKeyText key))

    readCatalog (generation, key) = do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right (Just row)
                | recordVersionWord (protectedRecordVersion row) == 1 ->
                    catalogFrames generation (protectedRecordBytes row)
            _ -> Left (ModeMalformedRecord (recordKeyText key))

    catalogFrames generation raw = do
        canonical <- recoveryCanonicalSnapshot snapshot
        frames <- either (Left . ModeMalformedRecord) Right (canonicalPlanRecoveryFramesKernel canonical)
        expectedEdges <- either (Left . ModeMalformedRecord) Right (canonicalPlanRecoveryEdgesKernel canonical)
        case frames of
            (rootFrame, _, _, _) : _ -> do
                let storeIdentity = protectedStoreIdentityText (sessionStoreIdentity session)
                catalog <-
                    either (Left . ModeMalformedRecord) Right $
                        recordedRootedPlanCatalogFramesKernel project profile generation storeIdentity (planSnapshotSpecDigest snapshot) (planSnapshotPlanDigest snapshot) rootFrame raw
                let children = [(child, plan, path) | (child, plan, path@(_ : _)) <- catalog]
                if sort [(frameParent rootFrame path, child) | (child, _, path) <- children] == sort expectedEdges
                    then Right (generation, rootFrame, raw, children)
                    else Left (ModeMalformedRecord "the recorded child catalog differs from the root snapshot topology")
            [] -> Left (ModeMalformedRecord "the recorded rooted catalog has no root frame")

    frameParent root path = case reverse path of
        _ : parent : _ -> parent
        _ -> root

preflightAbandonedRootedChildSessions ::
    ProtectedSession session ->
    Text ->
    Text ->
    Word64 ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    IO (Either ModeError ())
preflightAbandonedRootedChildSessions session project profile current snapshot =
    withModeResult (readArchivedRootedCatalogs session project profile current snapshot) $ \archives ->
        fmap sequence_ $
            traverse
                preflight
                [ (generation, frame, plan, path)
                | (generation, _, _, children) <- archives
                , (frame, plan, path) <- children
                ]
  where
    preflight (generation, frame, plan, path) =
        withModeResult (fmap (either (Left . ModeSessionFailure) Right) (readAbandonedRootedReleaseCoordinatesKernel session plan)) $ \operations ->
            fmap sequence_ $
                traverse
                    (check generation frame plan path)
                    [(sid, operation, fence) | (sid, operation, owner, fence) <- operations, owner == generation]

    check generation frame plan path (sid, operation, fence) =
        fmap (either (Left . ModeSessionFailure) Right) $
            preflightLegacyRootedReleaseCheckpointKernel
                session
                (planSnapshotPlanDigest snapshot)
                ("catalog/" <> project <> "/" <> profile <> "/" <> showWord generation)
                plan
                frame
                path
                sid
                operation
                generation
                fence

-- | Retain an authenticated catalog before opening a new rooted child journal.
retainRecoveredRootedCatalog ::
    ProtectedSession session -> BrokerEpoch brokerGeneration -> (RecordKey, ByteString) -> IO (Either ModeError ())
retainRecoveredRootedCatalog session epoch (key, bytes) = do
    validated <- validateAllocatedBrokerEpochKernel session epoch
    case validated of
        Left failure -> pure (Left (ModeAuthorityFailure failure))
        Right () -> do
            observed <- readProtectedRecord session key
            case observed of
                Left failure -> pure (Left (ModeStoreFailure failure))
                Right (Just present) -> pure (verify present)
                Right Nothing -> do
                    written <- compareAndSwapProtectedRecord session key ExpectAbsent bytes
                    case written of
                        Left failure -> pure (Left (ModeStoreFailure failure))
                        Right _ -> do
                            retained <- readProtectedRecord session key
                            pure $ case retained of
                                Left failure -> Left (ModeStoreFailure failure)
                                Right (Just present) -> verify present
                                Right Nothing -> Left mismatch
  where
    mismatch = ModeMalformedRecord ("the recovery catalog readback differs at " <> recordKeyText key)
    verify present
        | recordVersionWord (protectedRecordVersion present) == 1 && protectedRecordBytes present == bytes = Right ()
        | otherwise = Left mismatch

{- | Recheck that the lease is still recorded @bound@ to the digests the sweep
observed. The sweep's observation was taken at an earlier store version, so
between it and this entry the lease may have been closed by a competing resolver
or bound to a different snapshot; neither is a run this opener may reopen.
-}
leaseStillBoundTo ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunKey ->
    Text ->
    Text ->
    IO (Either ModeError ())
leaseStillBoundTo session project run expectedSpec expectedPlan =
    withRecordKey (leaseKeyForRunKey project run) $ \key -> do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right Nothing -> Left (ModeLeaseMissing (runKeyText run))
            Right (Just record) -> case decodeLease (protectedRecordBytes record) of
                Nothing -> Left (ModeMalformedRecord (recordKeyText key))
                Just (LeaseBound _ spec plan)
                    | spec /= expectedSpec -> Left (ModeSnapshotMismatch expectedSpec spec)
                    | plan /= expectedPlan -> Left (ModeSnapshotMismatch expectedPlan plan)
                    | otherwise -> Right ()
                Just other ->
                    Left (ModeLeaseNotBindable (runKeyText run) (leaseStateName other))

{- | Retain an abandoned run's own Harness mode onto a fresh broker generation.

This is deliberately /not/ a branch of 'acquireMode'. 'acquireMode' refuses every
harness re-take, and that refusal is what the four-process reservation race
exists to guarantee: if a starting run could re-take a harness mode, it could
steal a live run's project. Recovery is admitted here only because its single
route in is a 'VerifiedIncompleteRunLease' the sweep minted, and the sweep runs
under the run-liveness lock that proves the holder is dead.

The mode must be exactly this run's. A Production mode, another run's mode, or an
absent record all refuse: an absent mode under a still-bound lease is a torn
store, not an invitation to claim one.
-}
readAbandonedHarnessMode ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunId runId ->
    IO (Either ModeError (RecordKey, ProtectedRecord))
readAbandonedHarnessMode session project run =
    withRecordKey (modeKey project) $ \key -> do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right Nothing -> Left (ModeHeldByAnother "none" wanted)
            Right (Just record) -> case decodeMode (protectedRecordBytes record) of
                Nothing -> Left (ModeMalformedRecord (recordKeyText key))
                Just (held, _)
                    | held /= wantedMode -> Left (ModeHeldByAnother (modeWireName held) wanted)
                    | otherwise -> Right (key, record)
  where
    wantedMode = WireHarness (runIdentityKey (HarnessRunIdentity run))
    wanted = modeWireName wantedMode

retainAbandonedHarnessMode ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunId runId ->
    (RecordKey, ProtectedRecord) ->
    BrokerEpoch brokerGeneration ->
    IO
        ( Either
            ModeError
            (ProjectModeLease projectId (HarnessMode runId) brokerGeneration)
        )
retainAbandonedHarnessMode session project run (key, record) epoch = do
    written <-
        compareAndSwapProtectedRecord
            session
            key
            (ExpectVersion (protectedRecordVersion record))
            (encodeMode wantedMode (brokerEpochWord epoch))
    pure $ case written of
        Left failure -> Left (ModeStoreFailure failure)
        Right _ ->
            Right
                ( ProjectModeLease
                    wantedMode
                    (installedProjectName project)
                    (protectedStoreIdentityText (sessionStoreIdentity session))
                    epoch
                )
  where
    wantedMode = WireHarness (runIdentityKey (HarnessRunIdentity run))

{- | Retain the already-bound lease onto the fresh generation.

The digests it retains are the ones the __lease record__ holds. The caller
passes the digests it expects (the ones the sweep classified from that record,
already checked against the verified snapshot), and any divergence from them is a
substitution and refuses.
-}
retainBoundLeaseGeneration ::
    ProtectedStore ->
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunId runId ->
    VerifiedPlanSnapshot (Harness projectId runId) specDigest planDigest ->
    -- | the digests the lease record must currently hold
    (Text, Text) ->
    BrokerEpoch brokerGeneration ->
    IO
        ( Either
            ModeError
            (BoundRunLease (Harness projectId runId) specDigest planDigest brokerGeneration)
        )
retainBoundLeaseGeneration store session project run snapshot (spec, plan) epoch =
    case makeLeaseLocation store project runKey of
        Left failure -> pure (Left failure)
        Right location -> do
            observed <- readProtectedRecord session (leaseLocationLeaseKey location)
            case observed of
                Left failure -> pure (Left (ModeStoreFailure failure))
                Right Nothing -> pure (Left (ModeLeaseMissing (runIdText run)))
                Right (Just record) -> case decodeLease (protectedRecordBytes record) of
                    Nothing ->
                        pure
                            ( Left
                                (ModeMalformedRecord (recordKeyText (leaseLocationLeaseKey location)))
                            )
                    Just (LeaseBound _ recordedSpec recordedPlan)
                        | planSnapshotRunKey snapshot /= runKey ->
                            pure
                                ( Left
                                    ( ModeSnapshotMismatch
                                        (runIdText run)
                                        (planSnapshotRunText snapshot)
                                    )
                                )
                        | recordedSpec /= spec ->
                            pure (Left (ModeSnapshotMismatch spec recordedSpec))
                        | recordedPlan /= plan ->
                            pure (Left (ModeSnapshotMismatch plan recordedPlan))
                        | otherwise -> do
                            written <-
                                compareAndSwapProtectedRecord
                                    session
                                    (leaseLocationLeaseKey location)
                                    (ExpectVersion (protectedRecordVersion record))
                                    (encodeLease (LeaseBound (brokerEpochWord epoch) spec plan))
                            pure $ case written of
                                Left failure -> Left (ModeStoreFailure failure)
                                Right leaseVersion ->
                                    Right
                                        ( BoundRunLease
                                            (HarnessRunIdentity run)
                                            location
                                            spec
                                            plan
                                            epoch
                                            leaseVersion
                                            ExistingBinding
                                        )
                    Just other ->
                        pure (Left (ModeLeaseNotBindable (runIdText run) (leaseStateName other)))
  where
    runKey = runIdentityKey (HarnessRunIdentity run)

{- | Release the project-wide mode when it is held by this exact abandoned run.
A Production mode, or another run's mode, is left untouched.
-}
releaseModeIfRunKey ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunKey ->
    IO (Either ModeError ())
releaseModeIfRunKey session project run = do
    held <- currentMode session project
    case held of
        Left failure -> pure (Left failure)
        Right (Just (WireHarness active))
            | active == run -> releaseMode session project (WireHarness run)
        Right _ -> pure (Right ())

-- The protected record layer -------------------------------------------------------------------

data LeaseState
    = LeaseUnbound Word64
    | LeaseBound Word64 Text Text
    | {- | The old revision, frozen by a migration under one stable key. The
      candidate's digests travel with it, so the activation compare-and-swap
      reads which revision it is switching to off the frozen record rather
      than off a caller's argument.
      -}
      LeaseFrozen Word64 Text Text Text Text Text Text
    | {- | The one-CAS migration commit. It is bindable as the new revision,
      while retaining the complete barrier tuple for crash recovery.
      -}
      LeaseMigrated Word64 Text Text Text Text Text Text
    | LeaseClosed Word64
    deriving (Eq, Show)

leaseStateName :: LeaseState -> Text
leaseStateName (LeaseUnbound _) = "unbound"
leaseStateName LeaseBound{} = "bound"
leaseStateName LeaseFrozen{} = "frozen"
leaseStateName LeaseMigrated{} = "migrated-bound"
leaseStateName (LeaseClosed _) = "closed"

encodeLease :: LeaseState -> ByteString
encodeLease state = case state of
    LeaseUnbound epoch -> encodeFields ["unbound", showWord epoch]
    LeaseBound epoch spec plan -> encodeFields ["bound", showWord epoch, spec, plan]
    LeaseFrozen epoch key setDigest oldSpec oldPlan newSpec newPlan ->
        encodeFields ["frozen", showWord epoch, key, setDigest, oldSpec, oldPlan, newSpec, newPlan]
    LeaseMigrated epoch key setDigest oldSpec oldPlan newSpec newPlan ->
        encodeFields ["migrated", showWord epoch, key, setDigest, oldSpec, oldPlan, newSpec, newPlan]
    LeaseClosed epoch -> encodeFields ["closed", showWord epoch]

decodeLease :: ByteString -> Maybe LeaseState
decodeLease raw = case decodeFields raw of
    ["unbound", epoch] -> LeaseUnbound <$> readWord epoch
    ["bound", epoch, spec, plan]
        | not (Text.null spec) && not (Text.null plan) ->
            (\value -> LeaseBound value spec plan) <$> readWord epoch
    ["frozen", epoch, key, setDigest, oldSpec, oldPlan, newSpec, newPlan]
        | not (Text.null key) && not (Text.null setDigest) ->
            (\value -> LeaseFrozen value key setDigest oldSpec oldPlan newSpec newPlan) <$> readWord epoch
    ["migrated", epoch, key, setDigest, oldSpec, oldPlan, newSpec, newPlan]
        | not (Text.null key) && not (Text.null setDigest) ->
            (\value -> LeaseMigrated value key setDigest oldSpec oldPlan newSpec newPlan) <$> readWord epoch
    ["closed", epoch] -> LeaseClosed <$> readWord epoch
    _ -> Nothing

encodeDisposition :: InvocationDisposition -> ByteString
encodeDisposition disposition = case disposition of
    InvocationOpen -> encodeFields ["open"]
    InvocationAcknowledged (InvocationCloseKey key) -> encodeFields ["ack", key]
    InvocationClosing epoch -> encodeFields ["closing", showWord epoch]

decodeDisposition :: ByteString -> Maybe InvocationDisposition
decodeDisposition raw = case exactFields raw of
    ["open"] -> Just InvocationOpen
    ["ack", key] ->
        either (const Nothing) (Just . InvocationAcknowledged) (mkInvocationCloseKey key)
    ["closing", epoch] -> do
        value <- readWord epoch
        if value == 0 then Nothing else Just (InvocationClosing value)
    _ -> Nothing

exactFields :: ByteString -> [Text]
exactFields raw =
    either (const []) (Text.splitOn "\t") (TextEncoding.decodeUtf8' raw)

encodeRevisionKind :: OpenRevisionKind -> ByteString
encodeRevisionKind kind = case kind of
    NormalRevision -> encodeFields ["normal"]
    IncompleteMigration key -> encodeFields ["incomplete", key]
    CompletedMigration key -> encodeFields ["completed", key]

decodeRevisionKind :: ByteString -> Maybe OpenRevisionKind
decodeRevisionKind raw = case decodeFields raw of
    ["normal"] -> Just NormalRevision
    ["incomplete", key] | not (Text.null key) -> Just (IncompleteMigration key)
    ["completed", key] | not (Text.null key) -> Just (CompletedMigration key)
    _ -> Nothing

encodeMode :: ModeWire -> Word64 -> ByteString
encodeMode WireProduction epoch = encodeFields ["production", showWord epoch]
encodeMode (WireHarness run) epoch =
    encodeFields ["harness", showWord epoch, runKeyText run]

decodeMode :: ByteString -> Maybe (ModeWire, Word64)
decodeMode raw = case decodeFields raw of
    ["production", epoch] -> (\value -> (WireProduction, value)) <$> readWord epoch
    ["harness", epoch, run] -> do
        value <- readWord epoch
        parsed <- either (const Nothing) Just (parseRunKey run)
        pure (WireHarness parsed, value)
    _ -> Nothing

encodeFields :: [Text] -> ByteString
encodeFields = TextEncoding.encodeUtf8 . Text.intercalate "\t"

decodeFields :: ByteString -> [Text]
decodeFields = exactFields

showWord :: Word64 -> Text
showWord = Text.pack . show

readWord :: Text -> Maybe Word64
readWord raw
    | Text.null raw || Text.length raw > 20 = Nothing
    | not (Text.all asciiDigit raw) = Nothing
    | raw /= "0" && "0" `Text.isPrefixOf` raw = Nothing
    | otherwise = case (reads (Text.unpack raw) :: [(Integer, String)]) of
        [(value, "")]
            | value >= 0
            , value <= toInteger (maxBound :: Word64)
            , let word = fromInteger value
            , showWord word == raw ->
                Just word
        _ -> Nothing
  where
    asciiDigit character = character >= '0' && character <= '9'

{- | Take or retain the project-wide mode.

Production retains an already-held Production mode (this is what @down@ relies
on) and refuses while a harness run holds it. A harness run may take the mode
only when it is absent: two harness runs, or a harness run against live
Production, contend on this exact record and exactly one wins.
-}
acquireModeWire ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    ModeWire ->
    BrokerEpoch brokerGeneration ->
    IO (Either ModeError ())
acquireModeWire session project requested epoch =
    withRecordKey (modeKey project) $ \key -> do
        observed <- readProtectedRecord session key
        case observed of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right Nothing -> take_ key Nothing ExpectAbsent
            Right (Just record) -> case decodeMode (protectedRecordBytes record) of
                Nothing -> pure (Left (ModeMalformedRecord (recordKeyText key)))
                Just (held, _) -> take_ key (Just held) (ExpectVersion (protectedRecordVersion record))
  where
    take_ key held expectation = case modeEligibility requested held of
        Left failure -> pure (Left failure)
        Right () -> do
            written <-
                compareAndSwapProtectedRecord
                    session
                    key
                    expectation
                    (encodeMode requested (brokerEpochWord epoch))
            pure $ case written of
                Left failure -> Left (ModeStoreFailure failure)
                Right _ -> Right ()

-- | Mode eligibility is shared by read-only preflight and the actual CAS.
modeEligibility :: ModeWire -> Maybe ModeWire -> Either ModeError ()
modeEligibility _ Nothing = Right ()
modeEligibility requested (Just held)
    | held == requested && requested == WireProduction = Right ()
    | otherwise = Left (ModeHeldByAnother (modeWireName held) (modeWireName requested))

acquireProductionMode ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    BrokerEpoch brokerGeneration ->
    IO (Either ModeError (ProjectModeLease projectId ProductionMode brokerGeneration))
acquireProductionMode session project epoch = do
    acquired <- acquireModeWire session project WireProduction epoch
    pure
        ( fmap
            ( const
                ( ProjectModeLease
                    WireProduction
                    (installedProjectName project)
                    (protectedStoreIdentityText (sessionStoreIdentity session))
                    epoch
                )
            )
            acquired
        )

acquireHarnessMode ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunId runId ->
    BrokerEpoch brokerGeneration ->
    IO
        ( Either
            ModeError
            (ProjectModeLease projectId (HarnessMode runId) brokerGeneration)
        )
acquireHarnessMode session project run epoch = do
    let mode = WireHarness (runIdentityKey (HarnessRunIdentity run))
    acquired <- acquireModeWire session project mode epoch
    pure
        ( fmap
            ( const
                ( ProjectModeLease
                    mode
                    (installedProjectName project)
                    (protectedStoreIdentityText (sessionStoreIdentity session))
                    epoch
                )
            )
            acquired
        )

-- | The mode currently recorded, if any.
currentMode ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    IO (Either ModeError (Maybe ModeWire))
currentMode session project =
    withRecordKey (modeKey project) $ \key -> do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right Nothing -> Right Nothing
            Right (Just record) -> case decodeMode (protectedRecordBytes record) of
                Nothing -> Left (ModeMalformedRecord (recordKeyText key))
                Just (held, _) -> Right (Just held)

currentModeWithEpoch ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    IO (Either ModeError (Maybe (ModeWire, Word64)))
currentModeWithEpoch session project =
    withRecordKey (modeKey project) $ \key -> do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right Nothing -> Right Nothing
            Right (Just record) -> case decodeMode (protectedRecordBytes record) of
                Nothing -> Left (ModeMalformedRecord (recordKeyText key))
                Just held -> Right (Just held)

releaseMode ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    ModeWire ->
    IO (Either ModeError ())
releaseMode session project expected =
    withOrdinaryProjectAdmission session project $
        withRecordKey (modeKey project) $ \key -> do
            observed <- readProtectedRecord session key
            case observed of
                Left failure -> pure (Left (ModeStoreFailure failure))
                Right Nothing -> pure (Right ())
                Right (Just record) -> case decodeMode (protectedRecordBytes record) of
                    Nothing -> pure (Left (ModeMalformedRecord (recordKeyText key)))
                    Just (held, _)
                        | held /= expected ->
                            pure
                                ( Left
                                    ( ModeHeldByAnother
                                        (modeWireName held)
                                        (modeWireName expected)
                                    )
                                )
                        | otherwise -> do
                            deleted <-
                                compareAndDeleteProtectedRecord
                                    session
                                    key
                                    (ExpectVersion (protectedRecordVersion record))
                            pure (either (Left . ModeStoreFailure) Right deleted)

{- | Refuse ineligible settled Production state before allocating any fresh
epoch or writing authority, mode, lease or profile records. Mandatory closure
recovery and operator verification run before this read-only check.
-}
preflightProductionRoot ::
    ProtectedStore ->
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    Bool ->
    IO (Either ModeError ())
preflightProductionRoot store session project rearmClosed =
    withModeResult (currentMode session project) $ \held ->
        case modeEligibility WireProduction held of
            Left failure -> pure (Left failure)
            Right () -> case makeLeaseLocation store project productionRunKey of
                Left failure -> pure (Left failure)
                Right location -> do
                    admitted <-
                        readUnboundLeaseAdmission
                            session
                            project
                            (runKeyText productionRunKey)
                            (leaseLocationLeaseKey location)
                            rearmClosed
                    withModeResult (pure admitted) $ \_ ->
                        if rearmClosed
                            then fmap (() <$) (readRetiredProductionMigration session project location)
                            else pure (Right ())

{- | Retain the exact record and whether it needs Closed-Up rearming. This
classification performs no writes and is shared by preflight and recording.
A bound lease is rearmed only for Up, and only when it is the lease a terminal
Down recorded.
-}
readUnboundLeaseAdmission ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    Text ->
    RecordKey ->
    Bool ->
    IO (Either ModeError (Maybe (ProtectedRecord, Bool)))
readUnboundLeaseAdmission session project run key rearmClosed = do
    observed <- readProtectedRecord session key
    case observed of
        Left failure -> pure (Left (ModeStoreFailure failure))
        Right Nothing -> pure (Right Nothing)
        Right (Just record) -> case decodeLease (protectedRecordBytes record) of
            Nothing -> pure (Left (ModeMalformedRecord (recordKeyText key)))
            Just LeaseUnbound{} -> pure (Right (Just (record, False)))
            Just LeaseClosed{} | rearmClosed -> pure (Right (Just (record, True)))
            Just bound@LeaseBound{}
                | rearmClosed ->
                    withModeResult (retainedTerminalDownLease session project record) $ \retained ->
                        pure $
                            if retained
                                then Right (Just (record, True))
                                else Left (ModeLeaseNotBindable run (leaseStateName bound))
            Just other -> pure (Left (ModeLeaseNotBindable run (leaseStateName other)))

{- | Whether this bound lease is exactly the lease a terminal Down recorded,
which is the lease the Destroy that continues that Down verifies. The row is the
only evidence that no invocation still holds the lease, so an absent row, an
in-flight or migration row, and a Down row that recorded another lease version
or other lease bytes do not match.
-}
retainedTerminalDownLease ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    ProtectedRecord ->
    IO (Either ModeError Bool)
retainedTerminalDownLease session project lease =
    withRecordKey (reverseRootIntentKey project) $ \key -> do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right Nothing -> Right False
            Right (Just record)
                | reverseRootPhaseVersion ProjectDown 3 (recordVersionWord (protectedRecordVersion record))
                , Just (ReverseRootDownTerminal _ _ _ _ leaseVersion leaseBytes) <-
                    decodeReverseRootIntent ProjectDown (protectedRecordBytes record) ->
                    Right
                        ( leaseVersion == recordVersionWord (protectedRecordVersion lease)
                            && leaseBytes == protectedRecordBytes lease
                        )
                | otherwise -> Right False

-- Preserve the exact Down result the renewed Up supersedes. The renewal
-- generation keys the receipt, so a later Up cannot inherit this proof.
archiveProductionDown ::
    ProtectedSession session -> InstalledProjectIdentity projectId -> Word64 -> ProtectedRecord -> IO (Either ModeError ())
archiveProductionDown session project renewal prior =
    case decodeReverseRootIntent ProjectDown (protectedRecordBytes prior) of
        Just (ReverseRootDownTerminal common stopped _ _ _ _)
            | protectedRecordVersionWord prior == 3 && stopped < renewal ->
                withRecordKey (renewedUpDownKey project renewal) $ \key ->
                    withModeResult (productionResourceImageDigest session) $ \resources -> do
                        let (_, _, _, _, _, _, plan, _, _, _, _, _, _, _, _, _, _, _, _, _, _) = common
                            receipt = encodeFields ["v1", plan, showWord stopped, resources]
                        observed <- readProtectedRecord session key
                        case observed of
                            Left failure -> pure (Left (ModeStoreFailure failure))
                            Right Nothing ->
                                fmap (either (Left . ModeStoreFailure) (const (Right ()))) $
                                    compareAndSwapProtectedRecord session key ExpectAbsent receipt
                            Right (Just existing)
                                | protectedRecordVersionWord existing == 1 && protectedRecordBytes existing == receipt -> pure (Right ())
                                | otherwise -> pure (Left (ModeMalformedRecord "renewed Up's retained Down"))
        _ -> pure (Right ())

renewedUpDownKey :: InstalledProjectIdentity projectId -> Word64 -> Either ModeError RecordKey
renewedUpDownKey project renewal =
    either (Left . ModeStoreFailure) Right $
        mkRecordName ("renewed-up-down/" <> installedProjectName project <> "/" <> showWord renewal) >>= mkRecordKey

productionResourceImageDigest :: ProtectedSession session -> IO (Either ModeError Text)
productionResourceImageDigest session = do
    listed <- listProtectedRecords session
    case listed of
        Left failure -> pure (Left (ModeStoreFailure failure))
        Right keys -> do
            members <- traverse readMember (filter (Text.isPrefixOf "resource." . recordKeyText) keys)
            pure (checkpointDigest . ByteString.concat <$> sequence members)
  where
    readMember key = do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right Nothing -> Left (ModeMalformedRecord "the retained resource image changed while read")
            Right (Just record) ->
                Right $
                    frameWire (TextEncoding.encodeUtf8 (recordKeyText key))
                        <> frameWire (TextEncoding.encodeUtf8 (showWord (protectedRecordVersionWord record)))
                        <> frameWire (protectedRecordBytes record)

protectedRecordVersionWord :: ProtectedRecord -> Word64
protectedRecordVersionWord = recordVersionWord . protectedRecordVersion

verifyRetainedDownForRefusedUp ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    Word64 ->
    VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
    CanonicalPlanSnapshot ->
    IO (Either ModeError Bool)
verifyRetainedDownForRefusedUp session project generation snapshot canonical =
    withRecordKey (renewedUpDownKey project generation) $ \key -> do
        observed <- readProtectedRecord session key
        case observed of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right Nothing -> pure (Right False)
            Right (Just record) -> case decodeFields (protectedRecordBytes record) of
                ["v1", plan, stopped, resources]
                    | protectedRecordVersionWord record == 1
                    , Just prior <- readWord stopped
                    , prior > 0 && prior < generation ->
                        if plan /= planSnapshotPlanDigest snapshot
                            then pure (Right False)
                            else withModeResult (productionResourceImageDigest session) $ \current ->
                                if current == resources then verifyRefusal plan else pure (Right False)
                _ -> pure (Left (ModeMalformedRecord "renewed Up's retained Down"))
  where
    verifyRefusal plan = withModeResult (productionSnapshotChildPlans session generation snapshot canonical) $ \children ->
        withModeResult (pure (either (Left . ModeMalformedRecord) Right (canonicalPlanRecoveryFramesKernel canonical))) $ \frames ->
            case frames of
                (root, _, _, _) : _ | Map.keys children == sort (nub [frame | (frame, _, _, _) <- frames, frame /= root]) -> do
                    let preserved = concat [names | (frame, names, "preserve", _) <- frames, frame == root]
                    rootOperations <- currentOperations plan
                    childOperations <- traverse currentOperations (Map.elems children)
                    withModeResult (pure ((,) <$> rootOperations <*> sequence childOperations)) $ \(own, remote) -> do
                        let attempted = filter ((`notElem` preserved) . snd) own
                        if null attempted || any (not . null) remote
                            then pure (Right False)
                            else fmap (fmap refusedWithoutAcquisition . sequence) (traverse (readAttempt plan) attempted)
                _ -> pure (Right False)
    readAttempt plan (sid, operation) = do
        phase <- sessionResult (readManifestOperationPhase session plan sid operation)
        outcome <- sessionResult (readRootOperationOutcome session plan sid operation)
        pure ((\observed recorded -> (operation, observed, recorded)) <$> phase <*> outcome)
    refusedWithoutAcquisition attempts =
        let refusals = [operation | (operation, Just "StepObservedTerminal", Nothing) <- attempts]
         in not (null refusals) && all (settledByRefusal refusals) attempts
    settledByRefusal refusals attempted = case attempted of
        (_, Just "StepObservedTerminal", Nothing) -> True
        (operation, Just "Released", Just ("released", _)) -> operation `elem` refusals
        _ -> False
    currentOperations plan = do
        manifest <- sessionResult (verifySessionManifest session plan)
        pure $ fmap (concatMap operations . manifestSessions) manifest
    operations member
        | manifestSessionGeneration member == Just generation = map (\operation -> (manifestSessionId member, operation)) (manifestSessionOperations member)
        | otherwise = []
    sessionResult action = fmap (either (Left . ModeSessionFailure) Right) action

recordUnboundLease ::
    ProtectedStore ->
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunIdentity scope ->
    BrokerEpoch brokerGeneration ->
    Bool ->
    IO (Either ModeError (UnboundRunLease scope brokerGeneration))
recordUnboundLease store session project run epoch rearmClosed =
    case makeLeaseLocation store project (runIdentityKey run) of
        Left failure -> pure (Left failure)
        Right location -> do
            let key = leaseLocationLeaseKey location
                writeUnbound expectation = do
                    written <-
                        compareAndSwapProtectedRecord
                            session
                            key
                            expectation
                            (encodeLease (LeaseUnbound (brokerEpochWord epoch)))
                    case written of
                        Left failure -> pure (Left (ModeStoreFailure failure))
                        Right version -> do
                            let leaseVersion = recordVersionWord version
                            initialized <- initializeProfileSlot session location epoch leaseVersion
                            pure
                                ( fmap
                                    (const (UnboundRunLease run location epoch leaseVersion))
                                    initialized
                                )
            observed <- readUnboundLeaseAdmission session project (runIdentityText run) key rearmClosed
            withModeResult (pure observed) $ \prior -> do
                retired <- if rearmClosed then readRetiredProductionMigration session project location else pure (Right Nothing)
                withModeResult (pure retired) $ \migration -> case (migration, prior) of
                    (Just value, Just (record, _)) ->
                        withModeResult (clearInvocationDisposition location) $ \() ->
                            withModeResult (prepareRetiredMigration location value) $ \() ->
                                withModeResult (writeUnbound (ExpectVersion (protectedRecordVersion record))) $ \unbound ->
                                    fmap (unbound <$) (finishRetiredMigration value)
                    (_, Nothing) -> writeUnbound ExpectAbsent
                    (_, Just (record, False)) -> writeUnbound (ExpectVersion (protectedRecordVersion record))
                    (_, Just (record, True)) ->
                        withModeResult (clearInvocationDisposition location) $ \() ->
                            withModeResult clearTerminalReverseRoot $ \() ->
                                withModeResult (reopenProductionJournal location) $ \() ->
                                    writeUnbound (ExpectVersion (protectedRecordVersion record))
  where
    reopenProductionJournal location = do
        observed <- readProtectedRecord session (leaseLocationSnapshotKey location)
        case observed of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right Nothing -> pure (Right ())
            Right (Just record) -> case decodePlanSnapshotRecord (protectedRecordBytes record) of
                Nothing -> pure (Left (ModeMalformedRecord "Production rearm snapshot"))
                Just snapshot -> do
                    reopened <- reopenClosedProductionJournalKernel acquisitionJournalAdmissionKernel session (snapshotRecordPlanDigest snapshot)
                    pure (either (Left . ModeSessionFailure) Right reopened)
    clearInvocationDisposition location = do
        let key = leaseLocationInvocationKey location
        observed <- readProtectedRecord session key
        case observed of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right Nothing -> pure (Right ())
            Right (Just record) -> do
                deleted <-
                    compareAndDeleteProtectedRecord
                        session
                        key
                        (ExpectVersion (protectedRecordVersion record))
                pure (either (Left . ModeStoreFailure) Right deleted)
    prepareRetiredMigration location (RetiredProductionMigration _ intent archive current original selected)
        | brokerEpochWord epoch <= migrationReverseBroker intent = pure (Left ModeReverseRootInProgress)
        | otherwise =
            withModeResult
                ( fmap (either (Left . ModeSessionFailure) Right) $
                    reopenClosedProductionJournalKernel acquisitionJournalAdmissionKernel session (snapshotRecordPlanDigest selected)
                )
                $ \() ->
                    withModeResult (persistSnapshotRecordAt session archive original) $ \() ->
                        withModeResult (selectSnapshot location current selected) $ \() ->
                            withModeResult (readOpenRevisionKindForKey session project productionRunKey) $ \revision ->
                                case revision of
                                    NormalRevision -> pure (Right ())
                                    _ -> writeOpenRevisionMigrationAt session project productionRunKey NormalRevision

    selectSnapshot location current selected
        | protectedRecordBytes current == bytes = pure (Right ())
        | otherwise =
            fmap (either (Left . ModeStoreFailure) (const (Right ()))) $
                compareAndSwapProtectedRecord
                    session
                    (leaseLocationSnapshotKey location)
                    (ExpectVersion (protectedRecordVersion current))
                    bytes
      where
        bytes = encodePlanSnapshotRecord selected

    finishRetiredMigration (RetiredProductionMigration retained _ _ _ _ _) =
        withRecordKey (reverseRootIntentKey project) $ \key ->
            fmap (either (Left . ModeStoreFailure) Right) $
                compareAndDeleteProtectedRecord session key (ExpectVersion (protectedRecordVersion retained))

    clearTerminalReverseRoot = withRecordKey (reverseRootIntentKey project) $ \key -> do
        observed <- readProtectedRecord session key
        case observed of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right Nothing -> pure (Right ())
            Right (Just record)
                | Just _ <- decodeMigrationReverseIntent record ->
                    pure (Left ModeReverseRootInProgress)
                | not (reverseRootPhaseVersion ProjectDestroy 3 (recordVersionWord (protectedRecordVersion record))) ->
                    pure (Left ModeReverseRootInProgress)
                | otherwise ->
                    let terminalTarget bytes =
                            case decodeReverseRootIntent ProjectDown bytes of
                                Just (ReverseRootDownTerminal _ target _ _ _ _)
                                    | reverseRootPhaseVersion ProjectDown 3 (recordVersionWord (protectedRecordVersion record)) -> Just target
                                _ -> case decodeReverseRootIntent ProjectDestroy bytes of
                                    Just (ReverseRootDestroyTerminal _ target _ _ _ _) -> Just target
                                    _ -> Nothing
                     in case terminalTarget (protectedRecordBytes record) of
                            Just target | brokerEpochWord epoch > target -> do
                                withModeResult (archiveProductionDown session project (brokerEpochWord epoch) record) $ \() -> do
                                    deleted <-
                                        compareAndDeleteProtectedRecord
                                            session
                                            key
                                            (ExpectVersion (protectedRecordVersion record))
                                    pure (either (Left . ModeStoreFailure) Right deleted)
                            _ -> pure (Left ModeReverseRootInProgress)

initializeProfileSlot ::
    ProtectedSession session ->
    LeaseLocation ->
    BrokerEpoch brokerGeneration ->
    Word64 ->
    IO (Either ModeError ())
initializeProfileSlot session location epoch leaseVersion = do
    observed <- readProtectedRecord session key
    case observed of
        Left failure -> pure (Left (ModeStoreFailure failure))
        Right existing -> do
            let expectation = maybe ExpectAbsent (ExpectVersion . protectedRecordVersion) existing
            written <-
                compareAndSwapProtectedRecord
                    session
                    key
                    expectation
                    (encodeProfileSlot (ProfileAvailable (brokerEpochWord epoch) leaseVersion))
            pure (either (Left . ModeStoreFailure) (const (Right ())) written)
  where
    key = leaseLocationProfileKey location

makeLeaseLocation ::
    ProtectedStore ->
    InstalledProjectIdentity projectId ->
    RunKey ->
    Either ModeError LeaseLocation
makeLeaseLocation store project run = do
    leaseRecordKey <- leaseKeyForRunKey project run
    snapshotRecordKey <- snapshotKeyForRunKey project run
    invocationRecordKey <- invocationKeyForRunKey project run
    migrationRecordKey <- migrationKeyForRunKey project run
    profileRecordKey <- profileKeyForRunKey project run
    pure
        LeaseLocation
            { leaseLocationStore = store
            , leaseLocationProjectName = installedProjectName project
            , leaseLocationStoreIdentity =
                protectedStoreIdentityText (protectedStoreIdentity store)
            , leaseLocationLeaseKey = leaseRecordKey
            , leaseLocationSnapshotKey = snapshotRecordKey
            , leaseLocationInvocationKey = invocationRecordKey
            , leaseLocationMigrationKey = migrationRecordKey
            , leaseLocationProfileKey = profileRecordKey
            }

closeLeaseForKey ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunKey ->
    IO (Either ModeError ())
closeLeaseForKey session project run =
    withOrdinaryProjectAdmission session project $
        withRecordKey (leaseKeyForRunKey project run) $ \key -> do
            observed <- readProtectedRecord session key
            case observed of
                Left failure -> pure (Left (ModeStoreFailure failure))
                Right Nothing -> pure (Right ())
                Right (Just record) -> case decodeLease (protectedRecordBytes record) of
                    Nothing -> pure (Left (ModeMalformedRecord (recordKeyText key)))
                    Just state -> do
                        written <-
                            compareAndSwapProtectedRecord
                                session
                                key
                                (ExpectVersion (protectedRecordVersion record))
                                (encodeLease (LeaseClosed (leaseEpoch state)))
                        pure (either (Left . ModeStoreFailure) (const (Right ())) written)

leaseEpoch :: LeaseState -> Word64
leaseEpoch (LeaseUnbound epoch) = epoch
leaseEpoch (LeaseBound epoch _ _) = epoch
leaseEpoch (LeaseFrozen epoch _ _ _ _ _ _) = epoch
leaseEpoch (LeaseMigrated epoch _ _ _ _ _ _) = epoch
leaseEpoch (LeaseClosed epoch) = epoch

{- | The incomplete leases the harness sweep may resolve: every one except the
reserved Production invocation lease.

Production's lease is shaped exactly like an abandoned harness run's — unbound,
open, and carrying no generative identity — but it belongs to the /other/
profile's snapshot admission and stable 'InvocationCloseKey' recovery.
Reading it as abandoned closed a __live__ invocation's lease: the same shape as
the four-process reservation defect, across profiles instead of within one, and
it also discarded the evidence Production's own recovery reads.

Skipping it opens no hole, because Production always closes its lease /before/
releasing its mode ('releaseProductionMode',
'closeCompletedProductionInvocation'). An open Production lease therefore
implies the Production mode is still held, so 'acquireMode' refuses the harness
with the stated 'ModeHeldByAnother' exclusion § Z requires — rather than a sweep
quietly resolving another profile's state and then refusing for a different
reason.
-}
abandonedHarnessLeases ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    IO (Either ModeError [VerifiedIncompleteRunLease projectId])
abandonedHarnessLeases session project =
    withOrdinaryProjectAdmission session project (incompleteLeases session project)

incompleteLeases ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    IO (Either ModeError [VerifiedIncompleteRunLease projectId])
incompleteLeases session project = case leasePrefix project of
    Left failure -> pure (Left failure)
    Right prefix -> do
        keys <- listProtectedRecords session
        case keys of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right present -> collect prefix (sort (filter (isLeaseKey prefix) present))
  where
    collect _ [] = pure (Right [])
    collect prefix (key : rest)
        | Just run <- runOfLeaseKey prefix key
        , isProductionRunKey run =
            collect prefix rest
    collect prefix (key : rest) = do
        observed <- readProtectedRecord session key
        case observed of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right Nothing -> collect prefix rest
            Right (Just record) -> case (runOfLeaseKey prefix key, decodeLease (protectedRecordBytes record)) of
                (Just _, Just (LeaseClosed _)) -> collect prefix rest
                -- Migration is Production-only: a harness lease can never
                -- legitimately be frozen or migrated.
                (Just _, Just (LeaseFrozen{})) -> pure (Left (ModeMalformedRecord (recordKeyText key)))
                (Just _, Just (LeaseMigrated{})) -> pure (Left (ModeMalformedRecord (recordKeyText key)))
                (Just run, Just state) -> do
                    rest' <- collect prefix rest
                    pure (fmap (VerifiedIncompleteRunLease run (kindOf state) :) rest')
                _ -> pure (Left (ModeMalformedRecord (recordKeyText key)))
    kindOf (LeaseUnbound _) = IncompleteUnbound
    kindOf (LeaseBound _ spec plan) = IncompleteBound spec plan
    -- A frozen lease reached a plan — the *old* one, which is the revision an
    -- interrupted migration must be recovered against. Classifying it by the
    -- old digests is what sends it down the bound branch, where the recorded
    -- migration kind then selects which side of the activation barrier it is
    -- on. Classifying it as unbound would let the sweep close it behind the
    -- no-effect proof, discarding a revision that may hold real resources.
    kindOf (LeaseFrozen _ _ _ oldSpec oldPlan _ _) = IncompleteBound oldSpec oldPlan
    kindOf (LeaseMigrated _ _ _ _ _ newSpec newPlan) = IncompleteBound newSpec newPlan
    kindOf (LeaseClosed _) = IncompleteUnbound

sweptSetStillEmpty ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    ClosedAbandonedHarnessRuns projectId ->
    IO (Either ModeError ())
sweptSetStillEmpty session project _ = do
    remaining <- abandonedHarnessLeases session project
    pure $ case remaining of
        Left failure -> Left failure
        Right [] -> Right ()
        Right (unresolved : _) ->
            Left (ModeRecoveryRequired (incompleteRunLeaseRunText unresolved))

unboundOwnershipRecordsFor ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunKey ->
    IO (Either ModeError [RecordKey])
unboundOwnershipRecordsFor session project run =
    case isUnboundOwnershipKeyForName (installedProjectName project) run of
        Left failure -> pure (Left failure)
        Right isOwned -> do
            keys <- listProtectedRecords session
            pure $ case keys of
                Left failure -> Left (ModeStoreFailure failure)
                Right present -> Right (filter isOwned present)

-- Record keys ------------------------------------------------------------------------------------

modeKey :: InstalledProjectIdentity projectId -> Either ModeError RecordKey
modeKey = modeKeyForName . installedProjectName

modeKeyForName :: Text -> Either ModeError RecordKey
modeKeyForName project = recordName project >>= storeKey . ("mode." <>)

reverseRootIntentKey :: InstalledProjectIdentity projectId -> Either ModeError RecordKey
reverseRootIntentKey = reverseRootIntentKeyForName . installedProjectName

reverseRootIntentKeyForName :: Text -> Either ModeError RecordKey
reverseRootIntentKeyForName project = do
    name <- recordName project
    storeKey ("reverse-root." <> name <> ".production")

reverseSessionReceiptKey :: Text -> Text -> Either ModeError RecordKey
reverseSessionReceiptKey plan sessionName = do
    planName <- recordName plan
    sessionId <- recordName sessionName
    storeKey ("reverse-session." <> planName <> recordTupleSeparator <> sessionId)

rootSourceCommitmentRow ::
    ProtectedSession session -> Text -> Text -> Text -> Word64 -> Word64 -> IO (Either ModeError (RecordKey, ByteString))
rootSourceCommitmentRow session project store plan source expectedCount =
    fmap (rootSourceCommitmentBytes project store plan source expectedCount) $
        sourceSessionCommitment session plan source

rootSourceCommitmentBytes ::
    Text -> Text -> Text -> Word64 -> Word64 -> Either SessionError (Int, Text) -> Either ModeError (RecordKey, ByteString)
rootSourceCommitmentBytes project store plan source expectedCount computed = do
    (count, digest) <- either (Left . ModeSessionFailure) Right computed
    if fromIntegral count /= expectedCount
        then Left (ModeEvidenceMismatch "source session count" (showWord expectedCount) (Text.pack (show count)))
        else do
            planName <- recordName plan
            key <- storeKey ("reverse-source." <> planName <> recordTupleSeparator <> showWord source)
            Right (key, encodeFields ["v1", project, store, plan, showWord source, showWord expectedCount, digest])

recordRootSourceCommitment ::
    ProtectedSession session -> Text -> Text -> Text -> Word64 -> Word64 -> IO (Either ModeError ())
recordRootSourceCommitment session project store plan source count = do
    row <- rootSourceCommitmentRow session project store plan source count
    case row of
        Left failure -> pure (Left failure)
        Right (key, bytes) -> do
            observed <- readProtectedRecord session key
            case observed of
                Left failure -> pure (Left (ModeStoreFailure failure))
                Right (Just record) -> pure (check record bytes)
                Right Nothing -> do
                    written <- compareAndSwapProtectedRecord session key ExpectAbsent bytes
                    case written of
                        Left failure -> pure (Left (ModeStoreFailure failure))
                        Right version
                            | recordVersionWord version /= 1 -> pure (Left mismatchFailure)
                            | otherwise -> do
                                reread <- readProtectedRecord session key
                                pure $ case reread of
                                    Left failure -> Left (ModeStoreFailure failure)
                                    Right (Just record) -> check record bytes
                                    Right Nothing -> Left mismatchFailure
  where
    mismatchFailure = ModeEvidenceMismatch "source session commitment" "exact version/bytes" "different"
    check record bytes
        | recordVersionWord (protectedRecordVersion record) == 1
        , protectedRecordBytes record == bytes =
            Right ()
        | otherwise = Left mismatchFailure

verifyRootSourceCommitment ::
    ProtectedSession session -> Text -> Text -> Text -> Word64 -> Word64 -> VerifiedSessionManifest session scope planId -> IO (Either ModeError ())
verifyRootSourceCommitment session project store plan source count manifest = do
    row <-
        fmap (rootSourceCommitmentBytes project store plan source count) $
            sourceSessionCommitmentFromManifestKernel session source manifest
    case row of
        Left failure -> pure (Left failure)
        Right (key, bytes) -> do
            observed <- readProtectedRecord session key
            pure $ case observed of
                Left failure -> Left (ModeStoreFailure failure)
                Right (Just record)
                    | recordVersionWord (protectedRecordVersion record) == 1
                    , protectedRecordBytes record == bytes ->
                        Right ()
                -- The exact retained intent independently fixes the original
                -- source count. The freshly verified paired set supplies the
                -- same empty commitment without attributing any later row.
                Right Nothing | count == 0 -> Right ()
                _ -> Left (ModeEvidenceMismatch "source session commitment" "exact version/bytes" "absent or different")

reversePriorTargets :: ProjectVerb verb -> Word64 -> ByteString -> [(Word64, Text)]
reversePriorTargets verb source bytes = case (verb, decodeMode bytes) of
    (ProjectDestroy, Just (WireProduction, generation)) | generation > source -> [(generation, "down")]
    _ -> []

-- Check all target outcomes before fencing or closing an interrupted session.
-- The committed-intent and receipt checks are performed by the caller first.
verifyRootOutcomeRecovery ::
    ProtectedSession session -> Text -> Word64 -> VerifiedSessionManifest session scope planId -> IO (Either ModeError [(SessionId, Text)])
verifyRootOutcomeRecovery session plan target manifest = do
    safe <- verifyNoUnknownSessionOperations session plan
    case safe of
        Left failure -> pure (Left (ModeSessionFailure failure))
        Right () -> do
            rows <- traverse checkMember [member | member <- manifestSessions manifest, manifestSessionGeneration member == Just target]
            pure $ do
                checked <- sequence (concat rows)
                let terminal = [(operation, result) | (_, operation, Just (result, _)) <- checked, fst result /= "failed"]
                if any (\(operation, result) -> any (\(other, value) -> operation == other && result /= value) terminal) terminal
                    then Left (ModeSessionFailure (SessionRecordCorrupt "conflicting root operation outcomes"))
                    else Right [(sid, operation) | (sid, operation, Just (_, True)) <- checked]
  where
    checkMember member = traverse (checkOperation (manifestSessionId member)) (manifestSessionOperations member)
    checkOperation sid operation =
        fmap (either (Left . ModeSessionFailure) (Right . (,,) sid operation)) $
            readRecoverableRootOutcome session plan sid operation

-- An acknowledged release has one canonical detail-free result. The other
-- terminal phases need their own retained kind and detail.
readRecoverableRootOutcome ::
    ProtectedSession session ->
    Text ->
    SessionId ->
    Text ->
    IO (Either SessionError (Maybe ((Text, Text), Bool)))
readRecoverableRootOutcome session plan sid operation = do
    phase <- readManifestOperationPhase session plan sid operation
    case phase of
        Left failure -> pure (Left failure)
        Right Nothing -> pure (Left (SessionRecordCorrupt "root operation disappeared"))
        Right (Just recorded)
            | recorded `elem` ["Released", "ObservedForeign", "StepObservedTerminal"] -> do
                result <- readRootOperationOutcome session plan sid operation
                pure $ case result of
                    Left failure -> Left failure
                    Right (Just value) -> Right (Just (value, False))
                    Right Nothing
                        | recorded == "Released" -> Right (Just (("released", ""), True))
                        | otherwise -> Left (SessionRecordCorrupt "root operation outcome detail is absent")
            | otherwise -> pure (Right Nothing)

publishLegacyReleases ::
    ProtectedSession session -> Text -> [(SessionId, Text)] -> IO (Either ModeError ())
publishLegacyReleases session plan = foldM publish (Right ())
  where
    publish (Left failure) _ = pure (Left failure)
    publish (Right ()) (sid, operation) =
        fmap (either (Left . ModeSessionFailure) Right) (publishLegacyRootReleaseKernel session plan sid operation)

-- The source count covers only sessions from the retained source generation or
-- earlier. Every later session must pair with the exact receipt minted
-- under the retained reverse intent and one of its admitted target generations.
verifyReverseSessionReceipts ::
    ProtectedSession session -> Text -> Text -> Text -> Word64 -> Word64 -> [(Word64, Text)] -> IO (Either ModeError ())
verifyReverseSessionReceipts session project store plan source expectedSource allowed =
    withVerifiedReverseSessionReceipts session project store plan source expectedSource allowed $ \_ _ ->
        pure (Right ())

withVerifiedReverseSessionReceipts ::
    ProtectedSession session ->
    Text ->
    Text ->
    Text ->
    Word64 ->
    Word64 ->
    [(Word64, Text)] ->
    ( VerifiedSessionManifest session scope planId ->
      RecoveredSessionGenerations session scope planId ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withVerifiedReverseSessionReceipts session project store plan source expectedSource allowed use = do
    checked <-
        withVerifiedRecoveredSessionGenerationsKernel session project store plan source allowed $ \manifest attributed ->
            Right
                <$> withModeResult
                    (verifyRootSourceCommitment session project store plan source expectedSource manifest)
                    ( \() -> do
                        verified <- traverse verifyMember (manifestSessions manifest)
                        withModeResult (pure (sequence_ verified)) (\() -> use manifest attributed)
                    )
    pure (either (Left . ModeSessionFailure) id checked)
  where
    refused detail = Left (ModeEvidenceMismatch "reverse session provenance" "the exact admitted session and operation" detail)
    verifyMember member = case manifestSessionGeneration member of
        Just generation | generation > 0 && generation <= source -> pure (Right ())
        Just generation -> case lookup generation allowed of
            Just verbName -> case (reverseSessionReceiptKey plan sessionName, recordName sessionName) of
                (Right key, Right sessionId) -> do
                    found <- readProtectedRecord session key
                    pure $ case found of
                        Left failure -> Left (ModeStoreFailure failure)
                        Right (Just record)
                            | recordVersionWord (protectedRecordVersion record) == 1
                            , ["v1", receiptProject, receiptStore, receiptPlan, receiptSource, receiptTarget, receiptVerb, receiptSession, receiptOperation] <- decodeFields (protectedRecordBytes record)
                            , (receiptProject, receiptStore, receiptPlan, receiptSource, receiptTarget, receiptVerb, receiptSession)
                                == (project, store, plan, showWord source, showWord generation, verbName, sessionId)
                            , Right receiptOperation == recordName (recordNameIdentity receiptOperation)
                            , not (Text.null (recordNameIdentity receiptOperation))
                            , case manifestSessionOperations member of
                                [] -> True
                                [operation] -> recordName operation == Right receiptOperation
                                _ -> False
                            , protectedRecordBytes record == encodeFields ["v1", project, store, plan, showWord source, showWord generation, verbName, sessionId, receiptOperation] ->
                                Right ()
                        _ -> refused "missing or different receipt"
                _ -> pure (refused "invalid receipt coordinates")
            Nothing -> pure (refused "unadmitted generation or operation set")
        Nothing -> pure (refused "invalid session generation")
      where
        sessionName = sessionIdText (manifestSessionId member)

{- | Reuse a terminal outcome recorded by this committed reverse invocation.
The returned observation is checked under the live teardown entry; it does
not authorize a different operation, generation, or lifecycle command.
-}
readRootReverseOutcomeKernel ::
    ProtectedSession session ->
    RootInvocationAuthority scope brokerGeneration verb ->
    ProjectPlan scope specDigest planId configId cfg ->
    CommandAuthority scope planId frame brokerGeneration verb TeardownPhase ->
    LifecycleCursor scope planId frame brokerGeneration verb TeardownPhase ->
    LocalWork scope planId frame verb ->
    IO (Either SessionError (Maybe (Text, Text)))
readRootReverseOutcomeKernel session root plan authority cursor local =
    withLifecycleTeardownPrepareEntry session authority cursor (lifecycleCursorFrame cursor) $
        if projectPlanProfileNameKernel plan /= "production"
            then pure (Right Nothing)
            else do
                validEpoch <- validateAllocatedBrokerEpochKernel session (rootAuthorityEpoch root)
                case validEpoch of
                    Left failure -> pure (Left (SessionRecordCorrupt (authorityErrorMessage failure)))
                    Right () -> case reverseRootIntentKeyForName (rootAuthorityProjectName root) of
                        Left failure -> pure (Left (SessionRecordCorrupt (modeErrorMessage failure)))
                        Right key -> do
                            observed <- readProtectedRecord session key
                            case observed of
                                Left failure -> pure (Left (SessionStoreFailure failure))
                                Right (Just record) -> checkIntent record
                                Right Nothing -> pure (Left (SessionRecordCorrupt "reverse session intent is absent"))
  where
    planDigest = canonicalPlanSnapshotDigest (projectPlanCanonicalSnapshotKernel plan)
    committed bytes = case rootAuthorityVerb root of
        ProjectDown -> case decodeReverseRootIntent ProjectDown bytes of
            Just (ReverseRootDownCommitted common target _ _ _ _) -> Just (common, target)
            _ -> Nothing
        ProjectDestroy -> case decodeReverseRootIntent ProjectDestroy bytes of
            Just (ReverseRootDestroyCommitted common target _ _ _ _) -> Just (common, target)
            _ -> Nothing
        ProjectUp -> Nothing
    checkIntent record = case committed (protectedRecordBytes record) of
        Just ((project, store, _, _, _, _, recordedPlan, _, source, _, _, _, _, _, _, _, sourceSessions, _, oldModeBytes, _, _), target)
            | project == rootAuthorityProjectName root
            , store == rootAuthorityStoreIdentity root
            , store == protectedStoreIdentityText (sessionStoreIdentity session)
            , recordedPlan == planDigest
            , source > 0
            , target > source
            , target == brokerEpochWord (rootAuthorityEpoch root)
            , reverseRootPhaseVersion (rootAuthorityVerb root) 2 (recordVersionWord (protectedRecordVersion record)) -> do
                receipts <-
                    verifyReverseSessionReceipts
                        session
                        project
                        store
                        planDigest
                        source
                        sourceSessions
                        ((target, projectVerbName (rootAuthorityVerb root)) : reversePriorTargets (rootAuthorityVerb root) source oldModeBytes)
                case receipts of
                    Left failure -> pure (Left (SessionRecordCorrupt (modeErrorMessage failure)))
                    Right () -> do
                        safe <- verifyNoUnknownSessionOperations session planDigest
                        case safe of
                            Left failure -> pure (Left failure)
                            Right () -> do
                                manifest <- verifySessionManifest session planDigest
                                case manifest of
                                    Left failure -> pure (Left failure)
                                    Right paired -> do
                                        let matching = [manifestSessionId member | member <- manifestSessions paired, manifestSessionGeneration member == Just target, localWorkKey local `elem` manifestSessionOperations member]
                                        outcomes <- traverse readOutcome matching
                                        pure $ do
                                            checked <- sequence outcomes
                                            let terminal = [outcome | Just outcome <- checked, fst outcome /= "failed"]
                                            case terminal of
                                                [] -> Right Nothing
                                                first : rest
                                                    | all (== first) rest -> Right (Just first)
                                                    | otherwise -> Left (SessionRecordCorrupt "conflicting root operation outcomes")
        _ -> pure (Left (SessionRecordCorrupt "reverse session intent does not match its live authority"))
    readOutcome sid =
        fmap (fmap (fmap fst)) (readRecoverableRootOutcome session planDigest sid (localWorkKey local))

{- | Record the lineage of a root-local reverse session before it is opened.
An unattached row carries no session or effect authority; the session and its
operation must still be found in the independently verified journal manifest.
-}
recordRootReverseSessionKernel ::
    ProtectedSession session ->
    RootInvocationAuthority scope brokerGeneration verb ->
    ProjectPlan scope specDigest planId configId cfg ->
    CommandAuthority scope planId frame brokerGeneration verb TeardownPhase ->
    LifecycleCursor scope planId frame brokerGeneration verb TeardownPhase ->
    LocalWork scope planId frame verb ->
    Text ->
    IO (Either SessionError ())
recordRootReverseSessionKernel session root plan authority cursor local sessionName =
    recordRootReverseSessionAt session root plan authority cursor (localWorkKey local) sessionName

-- | Attach the distinct provider start operation to the active root Destroy.
recordRootReachSessionKernel ::
    ProtectedSession session ->
    RootInvocationAuthority scope brokerGeneration verb ->
    ProjectPlan scope specDigest planId configId cfg ->
    CommandAuthority scope planId frame brokerGeneration verb TeardownPhase ->
    LifecycleCursor scope planId frame brokerGeneration verb TeardownPhase ->
    PreDescentStep scope planId frame verb ->
    Text ->
    IO (Either SessionError ())
recordRootReachSessionKernel session root plan authority cursor pre sessionName
    | preDescentStepFrame pre /= lifecycleCursorFrame cursor =
        pure (Left (SessionRecordCorrupt "provider reachability belongs to another reverse frame"))
    | otherwise = case rootAuthorityVerb root of
        ProjectDestroy -> recordRootReverseSessionAt session root plan authority cursor (preDescentStepJournalKey pre) sessionName
        _ -> pure (Left (SessionRecordCorrupt "provider reachability requires root Destroy authority"))

recordRootReverseSessionAt ::
    ProtectedSession session ->
    RootInvocationAuthority scope brokerGeneration verb ->
    ProjectPlan scope specDigest planId configId cfg ->
    CommandAuthority scope planId frame brokerGeneration verb TeardownPhase ->
    LifecycleCursor scope planId frame brokerGeneration verb TeardownPhase ->
    Text ->
    Text ->
    IO (Either SessionError ())
recordRootReverseSessionAt session root plan authority cursor operationName sessionName =
    withLifecycleTeardownPrepareEntry session authority cursor (lifecycleCursorFrame cursor) $
        if projectPlanProfileNameKernel plan /= "production"
            then pure (Right ())
            else do
                validEpoch <- validateAllocatedBrokerEpochKernel session (rootAuthorityEpoch root)
                case validEpoch of
                    Left failure -> pure (Left (SessionRecordCorrupt (authorityErrorMessage failure)))
                    Right () -> case reverseRootIntentKeyForName (rootAuthorityProjectName root) of
                        Left failure -> pure (Left (SessionRecordCorrupt (modeErrorMessage failure)))
                        Right intentKey -> do
                            observed <- readProtectedRecord session intentKey
                            case observed of
                                Left failure -> pure (Left (SessionStoreFailure failure))
                                Right Nothing -> pure (Left (SessionRecordCorrupt "reverse session intent is absent"))
                                Right (Just record) -> publish record
  where
    planDigest = canonicalPlanSnapshotDigest (projectPlanCanonicalSnapshotKernel plan)
    coordinates (project, store, _, _, _, _, recordedPlan, _, source, _, _, _, _, _, _, _, _, _, _, _, _) target =
        (project, store, recordedPlan, source, target)
    committed bytes = case rootAuthorityVerb root of
        ProjectDown -> case decodeReverseRootIntent ProjectDown bytes of
            Just (ReverseRootDownCommitted common target _ _ _ _) -> Just (coordinates common target)
            _ -> Nothing
        ProjectDestroy -> case decodeReverseRootIntent ProjectDestroy bytes of
            Just (ReverseRootDestroyCommitted common target _ _ _ _) -> Just (coordinates common target)
            _ -> Nothing
        ProjectUp -> Nothing
    publish record = case committed (protectedRecordBytes record) of
        Just (project, store, recordedPlan, source, target)
            | project == rootAuthorityProjectName root
            , store == rootAuthorityStoreIdentity root
            , store == protectedStoreIdentityText (sessionStoreIdentity session)
            , recordedPlan == planDigest
            , source > 0
            , target > source
            , target == brokerEpochWord (rootAuthorityEpoch root)
            , reverseRootPhaseVersion (rootAuthorityVerb root) 2 (recordVersionWord (protectedRecordVersion record)) ->
                case (reverseSessionReceiptKey planDigest sessionName, recordName sessionName, recordName operationName) of
                    (Right key, Right sessionId, Right operation) -> do
                        let bytes = encodeFields ["v1", project, store, planDigest, showWord source, showWord target, projectVerbName (rootAuthorityVerb root), sessionId, operation]
                        written <- compareAndSwapProtectedRecord session key ExpectAbsent bytes
                        case written of
                            Left failure -> pure (Left (SessionStoreFailure failure))
                            Right version
                                | recordVersionWord version /= 1 -> pure (Left (SessionRecordCorrupt "reverse session receipt version is invalid"))
                                | otherwise -> do
                                    reread <- readProtectedRecord session key
                                    pure $ case reread of
                                        Left failure -> Left (SessionStoreFailure failure)
                                        Right (Just stored)
                                            | recordVersionWord (protectedRecordVersion stored) == 1
                                            , protectedRecordBytes stored == bytes ->
                                                Right ()
                                        _ -> Left (SessionRecordCorrupt "reverse session receipt readback differs")
                    _ -> pure (Left (SessionRecordCorrupt "reverse session coordinates are invalid"))
        _ -> pure (Left (SessionRecordCorrupt "reverse session intent does not match its live authority"))

refuseReverseRootIntent ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    IO (Either ModeError ())
refuseReverseRootIntent session project =
    refuseReverseRootIntentAt session (reverseRootIntentKey project)

refuseReverseRootIntentForName ::
    ProtectedSession session ->
    Text ->
    IO (Either ModeError ())
refuseReverseRootIntentForName session project =
    refuseReverseRootIntentAt session (reverseRootIntentKeyForName project)

data MigrationReverseOrigin = InterruptedBeforeActivation | InterruptedAfterActivation
    deriving (Eq)

data MigrationReversePhase = MigrationReversePending | MigrationReverseSettled
    deriving (Eq)

data MigrationReverseIntent = MigrationReverseIntent
    { migrationReversePhase :: MigrationReversePhase
    , migrationReverseOrigin :: MigrationReverseOrigin
    , migrationReverseVerb :: Text
    , migrationReverseProject :: Text
    , migrationReverseStore :: Text
    , migrationReverseBroker :: Word64
    , migrationReverseKey :: Text
    , migrationReverseSource :: Text
    , migrationReverseCandidate :: Text
    , migrationReverseResourceSet :: Text
    , migrationReverseOriginalOwners :: [Text]
    }
    deriving (Eq)

encodeMigrationReverseIntent :: MigrationReverseIntent -> ByteString
encodeMigrationReverseIntent intent =
    encodeFields
        [ "production-migration-reverse-v1"
        , case migrationReversePhase intent of
            MigrationReversePending -> "pending"
            MigrationReverseSettled -> "settled"
        , case migrationReverseOrigin intent of
            InterruptedBeforeActivation -> "incomplete"
            InterruptedAfterActivation -> "completed"
        , migrationReverseVerb intent
        , migrationReverseProject intent
        , migrationReverseStore intent
        , showWord (migrationReverseBroker intent)
        , migrationReverseKey intent
        , migrationReverseSource intent
        , migrationReverseCandidate intent
        , migrationReverseResourceSet intent
        , Text.intercalate "," (migrationReverseOriginalOwners intent)
        ]

decodeMigrationReverseIntent :: ProtectedRecord -> Maybe MigrationReverseIntent
decodeMigrationReverseIntent record = do
    [domain, wirePhase, wireOrigin, verb, project, store, wireBroker, stable, source, candidate, resources, ownerList] <-
        pure (decodeFields (protectedRecordBytes record))
    phase <- case (wirePhase, verb, recordVersionWord (protectedRecordVersion record)) of
        ("pending", _, 1) -> Just MigrationReversePending
        ("settled", _, 2) -> Just MigrationReverseSettled
        ("pending", "destroy", 3) -> Just MigrationReversePending
        ("settled", "destroy", 4) -> Just MigrationReverseSettled
        _ -> Nothing
    origin <- case wireOrigin of
        "incomplete" -> Just InterruptedBeforeActivation
        "completed" -> Just InterruptedAfterActivation
        _ -> Nothing
    broker <- readWord wireBroker
    let owners = if Text.null ownerList then [] else Text.splitOn "," ownerList
        intent = MigrationReverseIntent phase origin verb project store broker stable source candidate resources owners
    if domain == "production-migration-reverse-v1"
        && verb `elem` ["down", "destroy"]
        && all (not . Text.null) [project, store, source, candidate]
        && broker > 0
        && source /= candidate
        && stable == "production." <> source <> "." <> candidate
        && Text.length resources == 64
        && Text.all (\character -> ('0' <= character && character <= '9') || ('a' <= character && character <= 'f')) resources
        && all (\owner -> fmap recordKeyText (mkRecordKey owner) == Right owner && "resource." `Text.isPrefixOf` owner) owners
        && owners == sort (nub owners)
        && protectedRecordBytes record == encodeMigrationReverseIntent intent
        then Just intent
        else Nothing

data RetiredProductionMigration
    = RetiredProductionMigration ProtectedRecord MigrationReverseIntent RecordKey ProtectedRecord PlanSnapshotRecord PlanSnapshotRecord

{- | Verify the terminal generation and retain the original and selected
canonical snapshots. Once the active pointer advances, the archived source
and live candidate continue to prove the same terminal intent.
-}
readRetiredProductionMigration ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    LeaseLocation ->
    IO (Either ModeError (Maybe RetiredProductionMigration))
readRetiredProductionMigration session project location =
    withRecordKey (reverseRootIntentKey project) $ \intentKey -> do
        observed <- readProtectedRecord session intentKey
        case observed of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right (Just row)
                | Just intent <- decodeMigrationReverseIntent row
                , migrationReversePhase intent == MigrationReverseSettled
                , migrationReverseVerb intent == "destroy" ->
                    fmap (fmap Just) (verifyRetired row intent)
            _ -> pure (Right Nothing)
  where
    getRow key = fmap (either (Left . ModeStoreFailure) Right) (readProtectedRecord session key)

    verifyRetired row intent =
        withModeResult (pure (verifyOrigin intent)) $ \() ->
            withModeResult (currentModeWithEpoch session project) $ \mode ->
                withModeResult (verifyLease intent mode) $ \() ->
                    withRecordKey (storeKey ("retired-production-source." <> checkpointDigest (encodeMigrationReverseIntent intent))) $ \archive ->
                        withModeResult (getRow (leaseLocationSnapshotKey location)) $ \active ->
                            withModeResult (getRow archive) $ \previous ->
                                withModeResult (pure (identifySource intent active previous)) $ \(current, original) ->
                                    withModeResult (selectSnapshot intent original) $ \selected ->
                                        withModeResult (pure (verifyActive original selected current)) $ \() ->
                                            fmap
                                                (RetiredProductionMigration row intent archive current original selected <$)
                                                (checkJournal intent mode (snapshotRecordPlanDigest selected))

    verifyOrigin intent = do
        requireProductionBinding "retired migration project" (installedProjectName project) (migrationReverseProject intent)
        requireProductionBinding "retired migration store" (protectedStoreIdentityText (sessionStoreIdentity session)) (migrationReverseStore intent)

    verifyLease intent mode = withModeResult (getRow (leaseLocationLeaseKey location)) $ \lease ->
        pure $ case lease >>= decodeLease . protectedRecordBytes of
            Just (LeaseClosed generation) | generation == migrationReverseBroker intent -> Right ()
            Just (LeaseUnbound generation)
                | Just (WireProduction, pending) <- mode
                , pending >= generation
                , generation > migrationReverseBroker intent ->
                    Right ()
            _ -> Left (ModeSnapshotMismatch "the retired migration lease" "a different lease")

    identifySource intent active previous = do
        current <- maybe (Left (ModeSnapshotMissing "production")) Right active
        let source = fromMaybe current previous
        original <-
            maybe
                (Left (ModeMalformedRecord "the retired migration source snapshot"))
                Right
                (decodePlanSnapshotRecord (protectedRecordBytes source))
        requireProductionBinding "retired migration source" (migrationReverseSource intent) (snapshotRecordPlanDigest original)
        case (snapshotRecordConfigDigest original, snapshotRecordCanonicalBytes original) of
            (Just config, Just bytes) ->
                either (Left . ModeMalformedRecord) (const (Right (current, original))) $
                    admitPersistedCanonicalPlanSnapshotKernel (snapshotRecordSpecDigest original) (snapshotRecordPlanDigest original) (Just config) (Just bytes)
            _ -> Left (ModeMalformedRecord "the retired migration source lacks canonical material")

    selectSnapshot intent original = case migrationReverseOrigin intent of
        InterruptedBeforeActivation -> pure (Right original)
        InterruptedAfterActivation ->
            withModeResult (readProspectiveSnapshot session project (StableMigrationKey (migrationReverseKey intent))) $ \(spec, plan, config, bytes) ->
                pure $ do
                    requireProductionBinding "retired migration candidate" (migrationReverseCandidate intent) plan
                    snapshot <- either (Left . ModeMalformedRecord) Right (admitPersistedCanonicalPlanSnapshotKernel spec plan (Just config) (Just bytes))
                    canonicalSnapshotRecord initialPlanSnapshotRevision snapshot

    verifyActive original selected current
        | protectedRecordBytes current `elem` map encodePlanSnapshotRecord [original, selected] = Right ()
        | otherwise = Left (ModeClosureMismatch "the retired migration snapshot" "a different snapshot")

    checkJournal intent mode plan = do
        journal <- readProjectJournalState session plan
        pure $ case journal of
            Left failure -> Left (ModeSessionFailure failure)
            Right ClosedProject -> Right ()
            Right OpenProject
                | Just (WireProduction, epoch) <- mode
                , epoch > migrationReverseBroker intent ->
                    Right ()
            _ -> Left (ModeClosureMismatch "the retired migration journal" "a different journal state")

verifyMigrationReverseResources ::
    MigrationReverseIntent -> RehydratedResourceSet scope planId brokerGeneration -> Either ModeError ()
verifyMigrationReverseResources intent =
    either (Left . ModeMalformedRecord) Right
        . verifyRecoveredResourceSetOriginKernel (migrationReverseOriginalOwners intent) (migrationReverseResourceSet intent)

verifyMigrationBarrierResources ::
    Maybe MigrationReverseIntent ->
    Text ->
    RehydratedResourceSet scope planId brokerGeneration ->
    Either ModeError ()
verifyMigrationBarrierResources saved expected resources
    | current == expected = Right ()
    | Just intent <- saved
    , migrationReverseResourceSet intent == expected =
        verifyMigrationReverseResources intent resources
    | otherwise = Left (ModeSnapshotMismatch expected current)
  where
    current = fst (foldRehydratedResourceSet resources () (\() _ _ -> ()) (\() _ -> ()))

{- | Hold the exact migration origin before canceling its lease or beginning
reverse execution. A replay can reuse only this verb and the same source.
-}
reserveMigrationReverseIntent ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    MigrationReverseIntent ->
    IO (Either ModeError ())
reserveMigrationReverseIntent session project intent =
    withRecordKey (reverseRootIntentKey project) $ \key -> do
        observed <- readProtectedRecord session key
        case observed of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right (Just retained)
                | decodeMigrationReverseIntent retained == Just intent -> pure (Right ())
                | migrationReverseVerb intent == "destroy"
                , decodeMigrationReverseIntent retained
                    == Just intent{migrationReversePhase = MigrationReverseSettled, migrationReverseVerb = "down"} ->
                    publish key (ExpectVersion (protectedRecordVersion retained))
                | otherwise -> pure (Left ModeReverseRootInProgress)
            Right Nothing -> publish key ExpectAbsent
  where
    bytes = encodeMigrationReverseIntent intent
    publish key expected = do
        published <- compareAndSwapProtectedRecord session key expected bytes
        case published of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right _ -> do
                retained <- readProtectedRecord session key
                pure $ case retained of
                    Left failure -> Left (ModeStoreFailure failure)
                    Right (Just row) | decodeMigrationReverseIntent row == Just intent -> Right ()
                    _ -> Left (ModeMalformedRecord "migration reverse intent readback")

{- | Terminalize a verified, completed migration reverse from the current
protected entry. The production redo coordinator carries the Destroy result
through Project, intent, lease, and mode in that order.
-}
finishMigrationReverseIntent ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RootInvocationAuthority (Production projectId) brokerGeneration verb ->
    BoundRunLease (Production projectId) specDigest planDigest brokerGeneration ->
    VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
    VerifiedPlanSnapshot (Production projectId) sourceSpec sourcePlan ->
    MigrationReverseIntent ->
    RecoveredForestSettled (Production projectId) resourcePlanId brokerGeneration ->
    IO (Either ModeError ())
finishMigrationReverseIntent session project root bound selected source intent forest =
    withModeResult (pure exactBinding) $ \() ->
        withRecordKey (reverseRootIntentKey project) $ \key -> do
            retained <- readProtectedRecord session key
            case retained of
                Left failure -> pure (Left (ModeStoreFailure failure))
                Right (Just row) | decodeMigrationReverseIntent row == Just intent ->
                    withModeResult verifyTerminalSource $ \() ->
                        withModeResult (productionModeRecord session location generation) $ \(modeKeyAt, modeRecord) ->
                            withModeResult readMatchingLease $ \leaseRecord ->
                                case rootAuthorityVerb root of
                                    ProjectDown ->
                                        fmap (either (Left . ModeStoreFailure) (const (Right ()))) $
                                            compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion row)) terminal
                                    ProjectDestroy -> do
                                        prepared <- productionProjectCloseTargetKernel acquisitionJournalAdmissionKernel session plan False
                                        case prepared of
                                            Left failure -> pure (Left (ModeSessionFailure failure))
                                            Right (permit, journal) ->
                                                runProductionModeTransaction
                                                    session
                                                    plan
                                                    permit
                                                    Transaction.TxnFinalizeProductionProject
                                                    [ journal
                                                    , Transaction.productionIntentTransactionTarget key row terminal
                                                    , Transaction.productionLeaseTransactionTarget (leaseLocationLeaseKey location) leaseRecord (encodeLease (LeaseClosed generation))
                                                    , Transaction.productionModeTransactionTarget modeKeyAt modeRecord
                                                    ]
                                    ProjectUp -> pure (Left (ModeWrongRecoveryScope "down-or-destroy" "up"))
                _ -> pure (Left (ModeMalformedRecord "migration reverse terminal origin"))
  where
    generation = brokerEpochWord (boundRunLeaseEpoch bound)
    plan = boundRunLeasePlanDigest bound
    location = boundRunLeaseLocation bound
    expectedPlan = case migrationReverseOrigin intent of
        InterruptedBeforeActivation -> migrationReverseSource intent
        InterruptedAfterActivation -> migrationReverseCandidate intent
    terminal = encodeMigrationReverseIntent intent{migrationReversePhase = MigrationReverseSettled}

    exactBinding = do
        requireProductionBinding "migration reverse project" (installedProjectName project) (migrationReverseProject intent)
        requireProductionBinding "migration reverse root project" (installedProjectName project) (rootAuthorityProjectName root)
        requireProductionBinding "migration reverse store" (protectedStoreIdentityText (sessionStoreIdentity session)) (migrationReverseStore intent)
        requireProductionBinding "migration reverse root store" (migrationReverseStore intent) (rootAuthorityStoreIdentity root)
        requireProductionBinding "migration reverse broker" (showWord generation) (showWord (migrationReverseBroker intent))
        requireProductionBinding "migration reverse root broker" (showWord generation) (showWord (brokerEpochWord (rootAuthorityEpoch root)))
        requireProductionBinding "migration reverse verb" (projectVerbName (rootAuthorityVerb root)) (migrationReverseVerb intent)
        requireProductionBinding "migration reverse selected plan" expectedPlan plan
        requireProductionBinding "migration reverse settled forest" expectedPlan (recoveredForestPlanDigest forest)
        if null (recoveredForestFrameOrder forest)
            then Left (ModeClosureMismatch "non-empty migration reverse forest" "empty forest")
            else Right ()

    verifyTerminalSource =
        withModeResult (pure ((,) <$> recoveryCanonicalSnapshot source <*> recoveryCanonicalSnapshot selected)) $ \(sourceCanonical, selectedCanonical) ->
            withModeResult (productionSnapshotChildPlans session generation source sourceCanonical) $ \sourceChildren ->
                withModeResult
                    ( case migrationReverseOrigin intent of
                        InterruptedBeforeActivation -> pure (Right sourceChildren)
                        InterruptedAfterActivation -> productionSnapshotChildPlansAt session generation selected selectedCanonical "catalog-migration" ("/" <> plan)
                    )
                    $ \selectedChildren ->
                        let plans = nub (plan : planSnapshotPlanDigest source : Map.elems sourceChildren ++ Map.elems selectedChildren)
                         in withModeResult
                                ( checkMigrationSourcePlans
                                    (fmap (either (Left . ModeSessionFailure) (const (Right ()))) . verifyAllSessionsClosed session)
                                    plans
                                )
                                (const (verifyNoRemainingOwnership sourceCanonical))

    verifyNoRemainingOwnership sourceCanonical =
        withModeResult
            ( withVerifiedResourceRecordSetFromSnapshot session generation source $ \set ->
                withRehydratedResourceSet session (boundRunLeaseEpoch bound) set $ \retained ->
                    let (_, checkOwned) = foldRehydratedResourceSet retained [] (\checks handle receipt -> verifyRetained sourceCanonical (rehydratedHandleFrameKernel handle) (describeRetained handle receipt) : checks) (\checks _ -> checks)
                     in withModeResult (pure (verifyMigrationReverseResources intent retained)) $ \() ->
                            foldM (\previous check -> withModeResult (pure previous) (const check)) (Right ()) checkOwned
            )
            ( \rehydrated -> do
                checked <- rehydrated
                either (pure . Left . ModeSessionFailure) id checked
            )

    describeRetained ::
        RehydratedResourceHandle scope planId resourceId generation ->
        RehydratedOwnershipReceipt scope planId resourceId generation ->
        Either Text (Text, ByteString)
    describeRetained handle receipt = do
        operation <- rehydratedHandleOperationKernel handle receipt
        (_, predecessor, _) <- recoveredOwnedReleaseTransitionKernel handle receipt
        pure (operation, predecessor)

    verifyRetained sourceCanonical frame description = case rootAuthorityVerb root of
        ProjectDown ->
            withModeResult (pure (either (Left . ModeMalformedRecord) Right description)) $
                uncurry (verifyMigrationRetainedResource session root sourceCanonical frame)
        _ -> pure (Left (ModeOwnershipUnresolved "production" "the migration reverse still has owned work"))

    readMatchingLease = do
        retained <- readProtectedRecord session (leaseLocationLeaseKey location)
        pure $ case retained of
            Left failure -> Left (ModeStoreFailure failure)
            Right (Just row)
                | protectedRecordVersion row == boundRunLeaseRecordVersion bound ->
                    case (migrationReverseOrigin intent, decodeLease (protectedRecordBytes row)) of
                        (InterruptedBeforeActivation, Just (LeaseBound broker spec observed))
                            | (broker, spec, observed) == (generation, boundRunLeaseSpecDigest bound, plan) ->
                                Right row
                        (InterruptedAfterActivation, Just (LeaseMigrated broker key set _ recordedSource spec observed))
                            | (broker, spec, observed) == (generation, boundRunLeaseSpecDigest bound, plan)
                            , key == migrationReverseKey intent
                            , recordedSource == migrationReverseSource intent
                            , set == migrationReverseResourceSet intent ->
                                Right row
                        _ -> Left (ModeMalformedRecord "migration reverse selected lease")
            _ -> Left (ModeMalformedRecord "migration reverse selected lease version")

refuseReverseRootIntentAt ::
    ProtectedSession session ->
    Either ModeError RecordKey ->
    IO (Either ModeError ())
refuseReverseRootIntentAt session keyResult =
    withRecordKey keyResult $ \key -> do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (ModeStoreFailure failure)
            Right Nothing -> Right ()
            Right (Just record)
                | Just intent <- decodeMigrationReverseIntent record ->
                    if migrationReversePhase intent == MigrationReverseSettled
                        then Right ()
                        else Left ModeReverseRootInProgress
            Right (Just record) ->
                case decodeReverseRootIntent ProjectDown (protectedRecordBytes record) of
                    Just ReverseRootDownTerminal{} -> Right ()
                    Just _ -> Left ModeReverseRootInProgress
                    Nothing -> case decodeReverseRootIntent ProjectDestroy (protectedRecordBytes record) of
                        Just ReverseRootDestroyTerminal{} -> Right ()
                        Just _ -> Left ModeReverseRootInProgress
                        Nothing -> Left (ModeMalformedRecord (recordKeyText key))

withOrdinaryProjectAdmission ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    IO (Either ModeError result) ->
    IO (Either ModeError result)
withOrdinaryProjectAdmission session project =
    withOrdinaryProjectAdmissionForName session (installedProjectName project)

withOrdinaryProjectAdmissionForName ::
    ProtectedSession session ->
    Text ->
    IO (Either ModeError result) ->
    IO (Either ModeError result)
withOrdinaryProjectAdmissionForName session project action = do
    clear <- withModeResult (recoverProductionClosures session) (const (refuseReverseRootIntentForName session project))
    case clear of
        Left failure -> pure (Left failure)
        Right () -> action

snapshotKeyForRunKey :: InstalledProjectIdentity projectId -> RunKey -> Either ModeError RecordKey
snapshotKeyForRunKey project run = projectRunKey "snapshot." project run

invocationKeyForRunKey :: InstalledProjectIdentity projectId -> RunKey -> Either ModeError RecordKey
invocationKeyForRunKey project run = projectRunKey "invocation." project run

migrationKeyForRunKey :: InstalledProjectIdentity projectId -> RunKey -> Either ModeError RecordKey
migrationKeyForRunKey project run = projectRunKey "migration." project run

leaseKeyForRunKey :: InstalledProjectIdentity projectId -> RunKey -> Either ModeError RecordKey
leaseKeyForRunKey project run = projectRunKey "lease." project run

profileKeyForRunKey :: InstalledProjectIdentity projectId -> RunKey -> Either ModeError RecordKey
profileKeyForRunKey project run = projectRunKey "profile." project run

projectRunKey :: Text -> InstalledProjectIdentity projectId -> RunKey -> Either ModeError RecordKey
projectRunKey namespace project run = do
    fields <- projectRunName (installedProjectName project) run
    storeKey (namespace <> fields)

recordName :: Text -> Either ModeError Text
recordName = either (Left . ModeStoreFailure) Right . mkRecordName

projectRunName :: Text -> RunKey -> Either ModeError Text
projectRunName project run =
    Text.intercalate recordTupleSeparator <$> traverse recordName [project, runKeyText run]

leasePrefix :: InstalledProjectIdentity projectId -> Either ModeError Text
leasePrefix project = do
    name <- recordName (installedProjectName project)
    let prefix = "lease." <> name <> recordTupleSeparator
    _ <- storeKey (prefix <> "0")
    pure prefix

isLeaseKey :: Text -> RecordKey -> Bool
isLeaseKey prefix key = prefix `Text.isPrefixOf` recordKeyText key

runOfLeaseKey :: Text -> RecordKey -> Maybe RunKey
runOfLeaseKey prefix key = do
    encoded <- Text.stripPrefix prefix (recordKeyText key)
    let raw = recordNameIdentity encoded
    run <- either (const Nothing) Just (parseRunKey raw)
    encodedAgain <- either (const Nothing) Just (recordName raw)
    if encodedAgain == encoded then Just run else Nothing

-- A prefix must leave room for at least one suffix byte. Validate that bound
-- before a scanner can run, without publishing the validation-only key.
runRecordPrefix :: Text -> Text -> RunKey -> Either ModeError Text
runRecordPrefix namespace project run = do
    fields <- projectRunName project run
    let prefix = namespace <> fields <> recordTupleSeparator
    _ <- storeKey (prefix <> "0")
    pure prefix

storeKey :: Text -> Either ModeError RecordKey
storeKey raw = case mkRecordKey raw of
    Left failure -> Left (ModeStoreFailure failure)
    Right key -> Right key

-- Small plumbing ------------------------------------------------------------------------------------

runProtected ::
    ProtectedStore ->
    (forall session. ProtectedSession session -> IO (Either ModeError result)) ->
    IO (Either ModeError result)
runProtected store action = do
    outcome <- withProtectedEntry store (\session -> fmap Right (withModeResult (recoverProductionClosures session) (const (action session))))
    pure (either (Left . ModeStoreFailure) id outcome)

withRecordKey ::
    Either ModeError RecordKey ->
    (RecordKey -> IO (Either ModeError result)) ->
    IO (Either ModeError result)
withRecordKey (Left failure) _ = pure (Left failure)
withRecordKey (Right key) use = use key

withFreshEpoch ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    ( forall brokerGeneration.
      BrokerEpoch brokerGeneration ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withFreshEpoch session project use = do
    clear <- refuseReverseRootIntent session project
    case clear of
        Left failure -> pure (Left failure)
        Right () -> do
            outcome <- withFreshBrokerEpochKernel session project (fmap Right . use)
            pure (either (Left . ModeAuthorityFailure) id outcome)

withRecordedEpoch ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    Word64 ->
    ( forall brokerGeneration.
      BrokerEpoch brokerGeneration ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withRecordedEpoch session project recorded use = do
    outcome <-
        withReifiedAllocatedBrokerEpochKernel
            session
            project
            recorded
            (fmap Right . use)
    pure (either (Left . ModeAuthorityFailure) id outcome)

withVerifiedRoot ::
    RootScopeWitness projectId scope ->
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    VerifiedOsPrincipal ->
    BrokerEpoch brokerGeneration ->
    ProjectVerb verb ->
    ( RootInvocationAuthority scope brokerGeneration verb ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withVerifiedRoot scope session project operator epoch verb use = do
    outcome <-
        withVerifiedRootInvocationKernel
            scope
            session
            project
            operator
            epoch
            verb
            (fmap Right . use)
    pure (either (Left . ModeAuthorityFailure) id outcome)

withExistingVerifiedRoot ::
    RootScopeWitness projectId scope ->
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    VerifiedOsPrincipal ->
    BrokerEpoch brokerGeneration ->
    ProjectVerb verb ->
    ( RootInvocationAuthority scope brokerGeneration verb ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withExistingVerifiedRoot scope session project operator epoch verb use = do
    outcome <-
        withExistingVerifiedRootInvocationKernel
            scope
            session
            project
            operator
            epoch
            verb
            (fmap Right . use)
    pure (either (Left . ModeAuthorityFailure) id outcome)

traverseEither :: (a -> IO (Either e ())) -> [a] -> IO (Either e ())
traverseEither _ [] = pure (Right ())
traverseEither action (value : rest) = do
    outcome <- action value
    case outcome of
        Left failure -> pure (Left failure)
        Right () -> traverseEither action rest

-- Failures ----------------------------------------------------------------------------------------------

data ModeError
    = ModeInvalidIdentity Text
    | -- | Another mode holds the project: held, then requested.
      ModeHeldByAnother Text Text
    | -- | A profile was requested for a mode the lease does not hold.
      ModeWrongMode Text Text
    | -- | The lease record is missing.
      ModeLeaseMissing Text
    | -- | The lease is not in a bindable state: run, then observed state.
      ModeLeaseNotBindable Text Text
    | -- | A recorded epoch did not match the presented one.
      ModeEpochMismatch Word64 Word64
    | -- | A durable record could not be decoded. Never silently ignored.
      ModeMalformedRecord Text
    | -- | A persisted canonical snapshot failed structural admission: key, then reason.
      ModeMalformedCanonicalSnapshot Text Text
    | -- | The harness safety preconditions refused.
      ModeHarnessRefused HarnessPreconditionFailure
    | -- | An effect- or acquisition-shaped record exists, so this is not a pre-effect state.
      ModeEffectsRecorded Text
    | -- | An abandoned run must be resolved before a new run may start.
      ModeRecoveryRequired Text
    | -- | A sweep callback could not settle a run's owned state: run, then reason.
      ModeOwnershipUnresolved Text Text
    | -- | The closure root and closure evidence disagree.
      ModeClosureMismatch Text Text
    | -- | No plan snapshot is persisted for a run that needs one.
      ModeSnapshotMissing Text
    | -- | A presented identity/digest did not match the persisted one.
      ModeSnapshotMismatch Text Text
    | -- | Fresh snapshot evidence disagreed before any protected mutation.
      ModeEvidenceMismatch Text Text Text
    | -- | A recovery record belongs to the other lifecycle scope.
      ModeWrongRecoveryScope Text Text
    | -- | A durable reverse root owns admission until its later terminal protocol.
      ModeReverseRootInProgress
    | -- | The exact requested reverse verb is already terminal; no effect is admitted.
      ModeReverseRootTerminal
    | ModeAuthorityFailure AuthorityError
    | -- | The recorded-session interpreter, the manifest, or the fence set refused.
      ModeSessionFailure SessionError
    | ModeStoreFailure ProtectedError
    deriving (Eq, Show)

modeErrorMessage :: ModeError -> Text
modeErrorMessage failure = case failure of
    ModeInvalidIdentity reason -> reason
    ModeHeldByAnother held requested ->
        "the project is already in " <> held <> " mode; refusing to enter " <> requested
    ModeWrongMode expected observed ->
        "expected " <> expected <> " mode, observed " <> observed
    ModeLeaseMissing run -> "no run lease is recorded for " <> run
    ModeLeaseNotBindable run state ->
        "the run lease for " <> run <> " is " <> state <> " and cannot be bound"
    ModeEpochMismatch recorded presented ->
        "broker generation "
            <> Text.pack (show presented)
            <> " does not match the recorded generation "
            <> Text.pack (show recorded)
    ModeMalformedRecord key -> "durable record " <> key <> " is malformed"
    ModeMalformedCanonicalSnapshot key reason ->
        "canonical plan snapshot " <> key <> " is malformed: " <> reason
    ModeHarnessRefused obstacle -> case obstacle of
        ProductionConfigPresent path ->
            "a production config already exists at "
                <> Text.pack path
                <> "; refusing to overwrite it"
        ProductionClusterRunning ->
            "a production cluster is already running; refusing to touch production state"
    ModeEffectsRecorded key ->
        "effect or acquisition record " <> key <> " exists, so no pre-effect proof can be made"
    ModeRecoveryRequired run ->
        "the abandoned run " <> run <> " must be recovered before a new run starts"
    ModeOwnershipUnresolved run reason ->
        "the abandoned run " <> run <> " still owns state: " <> reason
    ModeClosureMismatch expected observed ->
        "closure authorization is " <> expected <> " but the evidence is " <> observed
    ModeSnapshotMissing run ->
        "no plan snapshot is persisted for " <> run <> "; a lease cannot be bound without one"
    ModeSnapshotMismatch expected observed ->
        "expected " <> expected <> " but the persisted record says " <> observed
    ModeEvidenceMismatch subject expected observed ->
        "snapshot admission "
            <> subject
            <> " expected "
            <> expected
            <> " but observed "
            <> observed
    ModeWrongRecoveryScope scope observed ->
        scope <> " recovery cannot consume " <> observed
    ModeReverseRootInProgress ->
        "a durable reverse-root intent owns ordinary lifecycle admission"
    ModeReverseRootTerminal -> "the requested reverse root is already terminal"
    ModeAuthorityFailure inner -> authorityErrorMessage inner
    ModeSessionFailure inner -> Text.pack (sessionErrorMessage inner)
    ModeStoreFailure inner -> protectedErrorMessage inner
