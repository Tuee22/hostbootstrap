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
    recordHarnessClosingEpoch,
    readRecordedOpenRevisionKind,

    -- * Lifecycle profiles
    LifecycleProfile,
    lifecycleProfileName,
    lifecycleProfileEpoch,
    lifecycleProfileProjectName,
    lifecycleProfileStoreIdentity,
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
    RecoveredResourceExecutor (..),
    RecoveredForestSettled,
    recoveredForestFrameOrder,
    recoveredForestOwnedCount,
    recoveredForestReleasedCount,
    recoveredForestPlanDigest,
    driveRecoveredForest,
    recordRecoveredResourceReleased,
    withRehydratedSnapshotResourceSet,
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
    abandonedHarnessFencedPermits,
    abandonedHarnessManifest,
    abandonedHarnessInterpretation,
    abandonedHarnessAdmission,
    withAbandonedHarnessRun,

    -- * Failures
    ModeError (..),
    modeErrorMessage,
    LifecycleError,
    lifecycleErrorMessage,
) where

import Control.Exception (mask, onException)
import Control.Monad (void)
import qualified Crypto.Hash as Hash
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Builder as Builder
import qualified Data.ByteString.Lazy as LazyByteString
import Data.Char (isAlphaNum, isAscii)
import Data.Kind (Type)
import Data.List (sort)
import Data.List.NonEmpty (NonEmpty)
import Data.Maybe (isNothing)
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
import HostBootstrap.Config.Class (ProjectCodec)
import HostBootstrap.Config.Schema (
    ValidatedConfig,
    VerifiedConfigWire,
    validatedConfigDigest,
    verifiedConfigDigest,
 )
import HostBootstrap.Config.Vocab (Harness, Production)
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
    canonicalPlanSnapshotBytes,
    canonicalPlanSnapshotConfigDigest,
    canonicalPlanSnapshotDigest,
    canonicalPlanSnapshotSpecDigest,
    consumeAcquisitionJournalAdmissionKernel,
    consumeExistingBoundSnapshotAdmissionKernel,
    indexedPlanSnapshotCanonicalKernel,
    planDigestBindingDigestKernel,
    projectPlanCanonicalSnapshotKernel,
    projectPlanIndexedSnapshotKernel,
    projectPlanProfileEpochKernel,
    projectPlanProfileNameKernel,
    projectPlanProfileProjectNameKernel,
    projectPlanProfileStoreIdentityKernel,
    withCompletedMigrationProjectPlanKernel,
    withPersistedBoundPlanSnapshotKernel,
    withProspectiveProjectPlanKernel,
 )
import HostBootstrap.Lifecycle.Recovery (
    RecoveredForestSettled,
    RecoveredProjectFrame,
    decodeRecoveryAdapterWire,
    driveRecoveredForestKernel,
    foldRecoveredFrameResources,
    isRecoveryAdapterWire,
    recoveredForestFrameOrder,
    recoveredForestOwnedCount,
    recoveredForestPlanDigest,
    recoveredForestReleasedCount,
    recoveredFrameAdapter,
    recoveredFrameName,
    recoveredFrameParent,
    withMigratedRecoveredProjectFramesKernel,
    withRecoveredChildProjectionBinding,
    withRecoveredProjectFramesKernel,
 )
import HostBootstrap.Lifecycle.ResourceRecord (
    VerifiedResourceRecordSet,
    commitRecoveredResourceReleaseKernel,
    finishRecoveredResourceReleaseKernel,
    recordSetDigestKernel,
    recoveredOwnedReleaseTransitionKernel,
    resourceRecordPrefixKernel,
    verifyResourceRecordSetKernel,
 )
import HostBootstrap.Lifecycle.ReverseRootIntent (
    ReverseRootIntent (..),
    decodeReverseRootIntent,
    encodeReverseRootIntent,
    reverseRootPhaseVersion,
 )
import HostBootstrap.Lifecycle.Session (
    AcquisitionBindingCoordinates (..),
    AcquisitionJournal,
    CurrentBrokerSessionAdmission,
    InterpretedRecovery,
    LifecycleCursor,
    LifecycleError,
    OldPermitsFenced,
    ProjectJournalState (ClosedProject),
    ProjectPermit,
    RehydratedOwnershipReceipt,
    RehydratedResourceHandle,
    RehydratedResourceSet,
    SessionError (..),
    VerifiedAllSessionsClosed,
    VerifiedSessionManifest,
    acquisitionJournalBrokerGeneration,
    acquisitionJournalRecordVersion,
    acquisitionJournalRootVerb,
    acquisitionJournalRunLease,
    acquisitionJournalSnapshotDigest,
    acquisitionJournalStableScope,
    admissionPlanDigest,
    admitCurrentBroker,
    allSessionsClosedCount,
    allSessionsClosedPlanDigest,
    fenceOldPermits,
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
    openProjectJournal,
    productionProjectCloseTargetKernel,
    readCommittedResourceDispositions,
    readManifestOperationPhase,
    readProjectJournalState,
    readRootOperationOutcome,
    reopenClosedProductionJournalKernel,
    sessionErrorMessage,
    sessionIdText,
    sourceSessionCommitment,
    validateAcquisitionJournalBindingKernel,
    validateCurrentLifecycleCursor,
    verifyAllSessionsClosed,
    verifyNoUnknownSessionOperations,
    verifySessionManifest,
    verifySourceSessionGenerations,
    withAcquisitionJournalPhase,
    withCurrentLifecycleCursor,
    withExecuteLifecycleCursor,
    withLifecycleCursor,
    withLifecyclePrepareEntry,
    withLifecycleTeardownPrepareEntry,
    withRehydratedResourceSet,
    withReverseRootSourceRecordsKernel,
    withTeardownLifecycleCursor,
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
    SubtreeSettled,
    destroySettledPlanDigest,
    localWorkKey,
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
    VerifiedPlanSnapshot scope specDigest planDigest ->
    (forall planId. VerifiedResourceRecordSet scope planId -> result) ->
    IO (Either ModeError result)
withVerifiedResourceRecordSetFromSnapshot session snapshot consume =
    case resourceMembershipSnapshot session snapshot of
        Left failure -> pure (Left failure)
        Right canonical ->
            withPersistedBoundPlanSnapshotKernel canonical $ \bound _ ->
                verifySnapshotResourceRecordSet session canonical bound consume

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
    case resourceRecordPrefixKernel (canonicalPlanSnapshotDigest canonical) of
        Left failure -> pure (Left (ModeMalformedRecord ("resource record prefix: " <> failure)))
        Right prefix -> do
            listed <- listProtectedRecords session
            case listed of
                Left failure -> pure (Left (ModeStoreFailure failure))
                Right keys -> do
                    records <- traverse readOne (filter (Text.isPrefixOf prefix . recordKeyText) keys)
                    case sequence records of
                        Left failure -> pure (Left failure)
                        Right observed -> do
                            dispositions <-
                                if null observed
                                    then pure (Right mempty)
                                    else readCommittedResourceDispositions session (canonicalPlanSnapshotDigest canonical)
                            pure $ do
                                committed <- either (Left . ModeSessionFailure) Right dispositions
                                either
                                    (Left . ModeMalformedRecord . ("resource record set: " <>))
                                    (Right . consume)
                                    (verifyResourceRecordSetKernel bound canonical (protectedStoreIdentityText (sessionStoreIdentity session)) observed committed)
  where
    readOne key = do
        observed <- readProtectedRecord session key
        case observed of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right Nothing -> pure (Left (ModeMalformedRecord ("resource record disappeared: " <> recordKeyText key)))
            Right (Just record) -> do
                finished <- finishRecoveredResourceReleaseKernel session (canonicalPlanSnapshotDigest canonical) key record
                pure $ case finished of
                    Left failure -> Left (ModeMalformedRecord ("resource recovery release: " <> failure))
                    Right (bytes, released) -> Right (recordKeyText key, bytes, released)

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
data BindingOrigin = FreshBinding | ExistingBinding | MigratedBinding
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
            Right () ->
                openAcquisitionJournalKernel
                    admission
                    store
                    session
                    validateLiveBinding
                    coordinates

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
                            Right () -> validateLiveSnapshot session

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

    validateLiveLease :: forall session. ProtectedSession session -> IO (Either LifecycleError ())
    validateLiveLease session = do
        observed <- readProtectedRecord session leaseKey
        pure $ case observed of
            Left failure -> Left (SessionStoreFailure failure)
            Right Nothing ->
                Left (SessionAcquisitionBindingMismatch "live lease record" (recordKeyText leaseKey) "absent")
            Right (Just record) ->
                case decodeLease (protectedRecordBytes record) of
                    Just (LeaseBound liveEpoch liveSpec livePlan) -> do
                        requireWord
                            "live lease record version"
                            (recordVersionWord leaseVersion)
                            (recordVersionWord (protectedRecordVersion record))
                        requireWord "live lease broker epoch" epochWord liveEpoch
                        requireText "live lease specification digest" specDigest liveSpec
                        requireText "live lease plan digest" planDigest livePlan
                        requireBytes
                            "live lease bytes"
                            (encodeLease (LeaseBound epochWord specDigest planDigest))
                            (protectedRecordBytes record)
                    Just other ->
                        Left
                            ( SessionAcquisitionBindingMismatch
                                "live lease state"
                                "bound"
                                (leaseStateName other)
                            )
                    Nothing -> Left (SessionRecordCorrupt "run lease")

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
                                        Right (Just _) -> do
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
                                    recovered <-
                                        if hasOpen
                                            then do
                                                preflight <- verifyRootOutcomeRecovery session plan target
                                                case preflight of
                                                    Left failure -> pure (Left failure)
                                                    Right () -> do
                                                        settled <- settleAndAdmit session epoch plan
                                                        case settled of
                                                            Left failure -> pure (Left failure)
                                                            Right _ -> do
                                                                receipts <- verifyReverseSessionReceipts session projectName storeIdentity plan source sourceSessions ((target, projectVerbName verb) : reversePriorTargets verb source oldModeBytes)
                                                                closed <- verifyAllSessionsClosed session plan
                                                                pure $ do
                                                                    receipts
                                                                    _ <- either (Left . ModeSessionFailure) Right closed
                                                                    Right ()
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
        observed <- verifySessionManifest session plan
        snapshot <-
            readVerifiedPlanSnapshotAt
                session
                (leaseLocationSnapshotKey location)
                (ProductionRunIdentity productionRunKey)
                projectName
                storeIdentity
        case (disposition, revisionKind, sourceAcquisition, sourceCursor, observed, snapshot) of
            ( Right InvocationOpen
                , Right NormalRevision
                , Right _
                , Right _
                , Right manifest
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
                    Right canonical -> do
                        receipts <- verifyReverseSessionReceipts session projectName storeIdentity plan source sessions allowedTargets
                        case receipts of
                            Left failure -> pure (Left failure)
                            Right () -> do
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
            (Left failure, _, _, _, _, _) -> pure (Left failure)
            (_, Left failure, _, _, _, _) -> pure (Left failure)
            (_, _, Left failure, _, _, _) -> pure (Left failure)
            (_, _, _, Left failure, _, _) -> pure (Left failure)
            (_, _, _, _, Left failure, _) -> pure (Left (ModeSessionFailure failure))
            (_, _, _, _, _, Left failure) -> pure (Left failure)
            (Right InvocationOpen, Right other, _, _, _, _) ->
                mismatchIO "source revision" "normal revision" (revisionName other)
            (Right other, _, _, _, _, _) ->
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

{- | Record a Harness run's Closing epoch after settled destroy and immediately
before terminal finalization, so a persisted Closing run resumes only its own
close journal.
-}
recordHarnessClosingEpoch ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    RunId runId ->
    Word64 ->
    IO (Either ModeError ())
recordHarnessClosingEpoch session project run epoch
    | epoch == 0 =
        pure (Left (ModeInvalidIdentity "a closing epoch must be positive"))
    | otherwise =
        writeInvocationDispositionForKey session project (runIdentityKey (HarnessRunIdentity run)) (InvocationClosing epoch)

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
    = LifecycleProfile ModeWire Text Text Word64

instance Show (LifecycleProfile scope) where
    show (LifecycleProfile mode _project _store epoch) =
        "LifecycleProfile " <> Text.unpack (modeWireName mode) <> " " <> show epoch

lifecycleProfileName :: LifecycleProfile scope -> Text
lifecycleProfileName (LifecycleProfile mode _ _ _) = modeWireName mode

lifecycleProfileEpoch :: LifecycleProfile scope -> Word64
lifecycleProfileEpoch (LifecycleProfile _ _ _ epoch) = epoch

-- | The installed project whose protected profile slot was consumed.
lifecycleProfileProjectName :: LifecycleProfile scope -> Text
lifecycleProfileProjectName (LifecycleProfile _ project _ _) = project

-- | The durable protected-store identity that owned the consumed slot.
lifecycleProfileStoreIdentity :: LifecycleProfile scope -> Text
lifecycleProfileStoreIdentity (LifecycleProfile _ _ storeIdentity _) = storeIdentity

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
                        written <-
                            compareAndSwapProtectedRecord
                                session
                                key
                                (ExpectVersion (protectedRecordVersion record))
                                (encodeProfileSlot (ProfileConsumed epoch leaseVersion))
                        case written of
                            Right _ ->
                                pure
                                    ( Right
                                        ( LifecycleProfile
                                            expectedMode
                                            projectName
                                            storeIdentity
                                            epoch
                                        )
                                    )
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
readProspectiveSnapshot session project key =
    withRecordKey (prospectiveKey project key) $ \recordKey -> do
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
            (withVerifiedResourceRecordSetFromSnapshot session (migrationProfileSnapshot profile) recordSetDigest)
            $ \setDigest ->
                let frozen = FrozenMigrationRunLease run location key setDigest oldSpec oldPlan newSpec newPlan epoch
                 in case origin of
                        FreezeAlreadyFrozen recorded
                            | recorded /= setDigest -> pure (Left (ModeSnapshotMismatch setDigest recorded))
                            | otherwise ->
                                fmap (either (Left . ModeSessionFailure) (const (Right frozen))) $
                                    verifyAllSessionsClosed session oldPlan
                        FreezeBound current ->
                            withModeResult (settleRevision session (migrationProfileBrokerEpoch profile) oldPlan) $ \() ->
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
    case makeLeaseLocation store project (runIdentityKey run) of
        Left failure -> pure (Left failure)
        Right location -> withOrdinaryProjectAdmission session project $ do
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
                    else withVerifiedResourceRecordSetFromSnapshot session snapshot recordSetDigest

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
                    exact <- withVerifiedResourceRecordSetFromSnapshot session snapshot $ \set ->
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

{- | The recovered-resource executor seam. It lives in this sealed module so no
consumer of the public library can construct one: an executor that reported a
release the backend never performed would let the abandoned-run sweep record the
resource released and close the run.
-}
newtype RecoveredResourceExecutor = RecoveredResourceExecutor
    { executeRecoveredResource ::
        forall scope planId id brokerGeneration.
        Text ->
        Text ->
        Word64 ->
        RehydratedResourceHandle scope planId id brokerGeneration ->
        RehydratedOwnershipReceipt scope planId id brokerGeneration ->
        IO (Either Text ())
    }

driveRecoveredForest ::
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
driveRecoveredForest snapshot resources runOwned =
    case recoveryCanonicalSnapshot snapshot of
        Left failure -> pure (Left failure)
        Right canonical ->
            fmap (either (Left . ModeOwnershipUnresolved (planSnapshotRunText snapshot)) Right) $
                driveRecoveredForestKernel canonical resources runOwned

recordRecoveredResourceReleased ::
    ProtectedStore ->
    RehydratedResourceHandle scope planId id brokerGeneration ->
    RehydratedOwnershipReceipt scope planId id brokerGeneration ->
    IO (Either ModeError ())
recordRecoveredResourceReleased store handle receipt =
    case recoveredOwnedReleaseTransitionKernel handle receipt of
        Left failure -> pure (Left (ModeMalformedRecord failure))
        Right (rawKey, ownedBytes, releasedBytes) ->
            case mkRecordKey rawKey of
                Left failure -> pure (Left (ModeStoreFailure failure))
                Right key -> runProtected store $ \session -> do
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
withRehydratedSnapshotResourceSet store snapshot epoch admission use
    | admissionPlanDigest admission /= planSnapshotPlanDigest snapshot =
        pure (Left (ModeSnapshotMismatch (planSnapshotPlanDigest snapshot) (admissionPlanDigest admission)))
    | otherwise = do
        prepared <- runProtected store $ \session -> do
            exact <- withVerifiedResourceRecordSetFromSnapshot session snapshot $ \set ->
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
cancelIncompletePlanMigrationForTeardown verb recoveryEpoch session project frozen
    | not isTeardown = pure (Left (ModeWrongRecoveryScope "down-or-destroy" "up"))
    | brokerEpochWord recoveryEpoch /= epoch =
        pure (Left (ModeEpochMismatch epoch (brokerEpochWord recoveryEpoch)))
    | leaseLocationProjectName location /= installedProjectName project =
        pure (Left (ModeSnapshotMismatch (installedProjectName project) (leaseLocationProjectName location)))
    | leaseLocationStoreIdentity location /= protectedStoreIdentityText (sessionStoreIdentity session) =
        pure (Left (ModeSnapshotMismatch "frozen migration store" "different protected store"))
    | otherwise = withOrdinaryProjectAdmission session project $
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
        recorded <- recordOpenRevisionMigrationForKey session project (runIdentityKey run) NormalRevision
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
    FrozenMigrationRunLease run location key setDigest oldSpec oldPlan newSpec newPlan _ = frozen
    readSetDigest = verifyPlanSnapshotInSession
        session
        (leaseLocationSnapshotKey location)
        run
        (installedProjectName project)
        (protectedStoreIdentityText (sessionStoreIdentity session))
        $ \snapshot ->
            if (planSnapshotSpecDigest snapshot, planSnapshotPlanDigest snapshot) /= (oldSpec, oldPlan)
                then pure (Left (ModeSnapshotMismatch "commit old snapshot" "different snapshot"))
                else withVerifiedResourceRecordSetFromSnapshot session snapshot recordSetDigest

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
    withOrdinaryProjectAdmissionForName session project proceed
  where
    project = leaseLocationProjectName (boundRunLeaseLocation bound)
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
        | rehydratedDigest /= migrationBarrierRecordSetDigest barrier =
            pure (Left (ModeSnapshotMismatch (migrationBarrierRecordSetDigest barrier) rehydratedDigest))
        | otherwise = do
            -- Settle the old revision's sessions first. Until this succeeds there
            -- is no admission for the new revision at all.
            oldSettled <- settleRevision session epoch (migrationBarrierOldPlanDigest barrier)
            case oldSettled of
                Left failure -> pure (Left failure)
                Right () -> settleAndAdmit session epoch (migrationBarrierNewPlanDigest barrier)
    rehydratedDigest = fst (foldRehydratedResourceSet rehydrated () (\() _ _ -> ()) (\() _ -> ()))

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
    withOrdinaryProjectAdmission session project $ do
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
                                                                                            exact <- withVerifiedResourceRecordSetFromSnapshot session oldSnapshot $ \set ->
                                                                                                let digest = recordSetDigest set
                                                                                                 in if maybe True (== digest) recordedBarrierDigest
                                                                                                        then do
                                                                                                            rebound <-
                                                                                                                withRehydratedResourceSet session (boundRunLeaseEpoch bound) set $
                                                                                                                    use
                                                                                                                        (CompletedMigrationRecoveryProfile stableKey (installedProjectName project) observedStoreIdentity spec plan config bytes recordedEpoch)
                                                                                                                        (PlanMigrationBarrier stableKey runKey digest oldPlan recordedPlan)
                                                                                                                        (VerifiedPlanSnapshot runKey (installedProjectName project) observedStoreIdentity (planSnapshotRevision oldSnapshot) spec plan (Just (CanonicalMaterial config bytes)))
                                                                                                                        oldSnapshot
                                                                                                            either (pure . Left . ModeSessionFailure) id rebound
                                                                                                        else pure (Left (ModeSnapshotMismatch digest (maybe "absent" id recordedBarrierDigest)))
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
prospectiveKey project key = do
    name <- either (Left . ModeStoreFailure) Right (mkRecordName ("migration:" <> stableMigrationKeyDigest key))
    storeKey
        ( "prospective."
            <> installedProjectName project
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
    case isBoundOwnershipKeyForPlan (leaseLocationProjectName location) run (boundRunLeasePlanDigest bound) of
        Left failure -> pure (Left failure)
        Right isOwned -> verifyLeaseLocationHasNoRecords location isOwned
  where
    location = boundRunLeaseLocation bound
    run = runIdentityKey (boundRunLeaseIdentity bound)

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
                    (LifecycleProfile wantedMode projectName storeIdentity (brokerEpochWord targetEpoch))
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
                    (LifecycleProfile wantedMode projectName storeIdentity (brokerEpochWord targetEpoch))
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
    = HarnessCloseAuthorization HarnessCloseOrigin (RunId runId) Word64

type role HarnessCloseAuthorization nominal nominal

instance Show (HarnessCloseAuthorization projectId runId) where
    show (HarnessCloseAuthorization origin run epoch) =
        "HarnessCloseAuthorization " <> show origin <> " " <> show run <> " " <> show epoch

harnessCloseRun :: HarnessCloseAuthorization projectId runId -> RunId runId
harnessCloseRun (HarnessCloseAuthorization _ run _) = run

harnessCloseEpoch :: HarnessCloseAuthorization projectId runId -> Word64
harnessCloseEpoch (HarnessCloseAuthorization _ _ epoch) = epoch

-- | Which way the close that this authorization ends was reached.
harnessCloseOrigin :: HarnessCloseAuthorization projectId runId -> HarnessCloseOrigin
harnessCloseOrigin (HarnessCloseAuthorization origin _ _) = origin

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
    -- | the fresh closing epoch; must be positive
    Word64 ->
    IO (Either ModeError (HarnessCloseAuthorization projectId runId))
authorizeHarnessClose session project closeRoot modeLease bound closed closure epoch
    | epoch == 0 =
        pure (Left (ModeInvalidIdentity "a closing epoch must be positive"))
    | otherwise = case checkHarnessCloseRoot project closeRoot modeLease run of
        Left failure -> pure (Left failure)
        Right ()
            | allSessionsClosedPlanDigest closed /= boundRunLeasePlanDigest bound ->
                pure
                    ( Left
                        ( ModeSnapshotMismatch
                            (boundRunLeasePlanDigest bound)
                            (allSessionsClosedPlanDigest closed)
                        )
                    )
            | projectClosureEvidenceKind closure /= SettledDestroyClose ->
                pure (Left (ModeClosureMismatch "settled destroy" "pre-effect refusal"))
            | not (closureMatchesLease closure bound) ->
                pure (Left (ModeClosureMismatch "settled destroy for the current lease" "different generation or lease version"))
            | otherwise -> do
                recorded <- recordHarnessClosingEpoch session project run epoch
                pure
                    ( fmap
                        (const (HarnessCloseAuthorization origin run epoch))
                        recorded
                    )
  where
    run = harnessBoundRunId bound
    origin = harnessCloseRootOrigin closeRoot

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
            pure $ case recorded of
                Left failure -> Left failure
                Right (InvocationClosing persisted)
                    | persisted == epoch ->
                        Right (HarnessCloseAuthorization origin run epoch)
                    | otherwise -> Left (ModeEpochMismatch persisted epoch)
                Right InvocationOpen ->
                    Left (ModeRecoveryRequired (runIdText run <> " has no persisted close to resume"))
                Right (InvocationAcknowledged key) ->
                    Left
                        ( ModeClosureMismatch
                            ("harness closing epoch " <> Text.pack (show epoch))
                            ("production acknowledgment " <> invocationCloseKeyText key)
                        )
  where
    run = harnessBoundRunId bound
    origin = harnessCloseRootOrigin closeRoot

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
finalizeHarnessClose session project authorization = do
    closed <- closeLeaseForKey session project runKey
    case closed of
        Left failure -> pure (Left failure)
        Right () -> do
            released <- releaseMode session project (WireHarness runKey)
            pure (fmap (const (ClosedHarnessProject run)) released)
  where
    run = harnessCloseRun authorization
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
    , abandonedHarnessFencedPermits ::
        OldPermitsFenced (Harness projectId oldRunId) planId
    -- ^ the exact set of old permits this reopening superseded
    , abandonedHarnessManifest ::
        VerifiedSessionManifest (Harness projectId oldRunId) planId
    -- ^ the paired complete session and operation sets
    , abandonedHarnessInterpretation ::
        InterpretedRecovery (Harness projectId oldRunId) planId
    -- ^ what the recorded-session interpreter did to each of them
    , abandonedHarnessAdmission ::
        CurrentBrokerSessionAdmission (Harness projectId oldRunId) planId brokerGeneration
    -- ^ the admission only both complete sets can mint
    }

type role AbandonedHarnessRun nominal nominal nominal nominal nominal nominal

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
                                                withModeResult (readAbandonedHarnessMode session project run) $ \modeRecord -> do
                                                    operator <- verifyOsPrincipal session
                                                    case operator of
                                                        Left failure ->
                                                            pure (Left (ModeAuthorityFailure failure))
                                                        Right authorized ->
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
                        admitted <- readmitSessions session snapshot epoch
                        pure $ case admitted of
                            Left failure -> Left failure
                            Right (fenced, manifest, interpreted, admission) ->
                                Right
                                    ( SomeAbandonedHarnessRun
                                        AbandonedHarnessRun
                                            { abandonedHarnessRunId = run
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
                                            , abandonedHarnessFencedPermits = fenced
                                            , abandonedHarnessManifest = manifest
                                            , abandonedHarnessInterpretation = interpreted
                                            , abandonedHarnessAdmission = admission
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
        forall session oldRunId planId brokerGeneration specDigest planDigest.
        ProtectedSession session ->
        VerifiedPlanSnapshot (Harness projectId oldRunId) specDigest planDigest ->
        BrokerEpoch brokerGeneration ->
        IO
            ( Either
                ModeError
                ( OldPermitsFenced (Harness projectId oldRunId) planId
                , VerifiedSessionManifest (Harness projectId oldRunId) planId
                , InterpretedRecovery (Harness projectId oldRunId) planId
                , CurrentBrokerSessionAdmission (Harness projectId oldRunId) planId brokerGeneration
                )
            )
    readmitSessions session snapshot epoch = do
        let planDigest = planSnapshotPlanDigest snapshot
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
                                        pure $ case admitted of
                                            Left failure -> Left (ModeSessionFailure failure)
                                            Right admission ->
                                                Right
                                                    ( fencedPermits
                                                    , manifest
                                                    , interpreted
                                                    , admission
                                                    )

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
                            (runKeyText productionRunKey)
                            (leaseLocationLeaseKey location)
                            rearmClosed
                    pure (() <$ admitted)

{- | Retain the exact record and whether it needs Closed-Up rearming. This
classification performs no writes and is shared by preflight and recording.
-}
readUnboundLeaseAdmission ::
    ProtectedSession session ->
    Text ->
    RecordKey ->
    Bool ->
    IO (Either ModeError (Maybe (ProtectedRecord, Bool)))
readUnboundLeaseAdmission session run key rearmClosed = do
    observed <- readProtectedRecord session key
    pure $ case observed of
        Left failure -> Left (ModeStoreFailure failure)
        Right Nothing -> Right Nothing
        Right (Just record) -> case decodeLease (protectedRecordBytes record) of
            Nothing -> Left (ModeMalformedRecord (recordKeyText key))
            Just LeaseUnbound{} -> Right (Just (record, False))
            Just LeaseClosed{} | rearmClosed -> Right (Just (record, True))
            Just other -> Left (ModeLeaseNotBindable run (leaseStateName other))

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
            observed <- readUnboundLeaseAdmission session (runIdentityText run) key rearmClosed
            case observed of
                Left failure -> pure (Left failure)
                Right Nothing -> writeUnbound ExpectAbsent
                Right (Just (record, False)) ->
                    writeUnbound (ExpectVersion (protectedRecordVersion record))
                Right (Just (record, True)) -> do
                    cleared <- clearInvocationDisposition location
                    case cleared of
                        Left failure -> pure (Left failure)
                        Right () -> do
                            rearmed <- clearTerminalReverseRoot
                            case rearmed of
                                Left failure -> pure (Left failure)
                                Right () -> withModeResult (reopenProductionJournal location) $ \() ->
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
    clearTerminalReverseRoot = withRecordKey (reverseRootIntentKey project) $ \key -> do
        observed <- readProtectedRecord session key
        case observed of
            Left failure -> pure (Left (ModeStoreFailure failure))
            Right Nothing -> pure (Right ())
            Right (Just record)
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
rootSourceCommitmentRow session project store plan source expectedCount = do
    computed <- sourceSessionCommitment session plan source
    pure $ do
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
    ProtectedSession session -> Text -> Text -> Text -> Word64 -> Word64 -> IO (Either ModeError ())
verifyRootSourceCommitment session project store plan source count = do
    row <- rootSourceCommitmentRow session project store plan source count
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
                _ -> Left (ModeEvidenceMismatch "source session commitment" "exact version/bytes" "absent or different")

reversePriorTargets :: ProjectVerb verb -> Word64 -> ByteString -> [(Word64, Text)]
reversePriorTargets verb source bytes = case (verb, decodeMode bytes) of
    (ProjectDestroy, Just (WireProduction, generation)) | generation > source -> [(generation, "down")]
    _ -> []

-- Check all target outcomes before fencing or closing an interrupted session.
-- The committed-intent and receipt checks are performed by the caller first.
verifyRootOutcomeRecovery :: ProtectedSession session -> Text -> Word64 -> IO (Either ModeError ())
verifyRootOutcomeRecovery session plan target = do
    safe <- verifyNoUnknownSessionOperations session plan
    case safe of
        Left failure -> pure (Left (ModeSessionFailure failure))
        Right () -> do
            observed <- verifySessionManifest session plan
            case observed of
                Left failure -> pure (Left (ModeSessionFailure failure))
                Right manifest -> do
                    rows <- traverse checkMember [member | member <- manifestSessions manifest, manifestSessionGeneration member == Just target]
                    pure $ do
                        checked <- sequence (concat rows)
                        let terminal = [(operation, result) | (operation, Just result) <- checked, fst result /= "failed"]
                        if any (\(operation, result) -> any (\(other, value) -> operation == other && result /= value) terminal) terminal
                            then Left (ModeSessionFailure (SessionRecordCorrupt "conflicting root operation outcomes"))
                            else Right ()
  where
    checkMember member = traverse (checkOperation (manifestSessionId member)) (manifestSessionOperations member)
    checkOperation sid operation = do
        phase <- readManifestOperationPhase session plan sid operation
        case phase of
            Left failure -> pure (Left (ModeSessionFailure failure))
            Right Nothing -> pure (Left (ModeSessionFailure (SessionRecordCorrupt "root operation disappeared")))
            Right (Just recorded)
                | recorded `elem` ["Released", "ObservedForeign", "StepObservedTerminal"] -> do
                    result <- readRootOperationOutcome session plan sid operation
                    pure $ case result of
                        Left failure -> Left (ModeSessionFailure failure)
                        Right (Just value) -> Right (operation, Just value)
                        Right Nothing
                            | recorded == "Released" -> Right (operation, Just ("released", ""))
                            | otherwise -> Left (ModeSessionFailure (SessionRecordCorrupt "root operation outcome detail is absent"))
                | otherwise -> pure (Right (operation, Nothing))

-- The source count covers only sessions from the retained source generation or
-- earlier. Every later session must pair with the exact receipt minted
-- under the retained reverse intent and one of its admitted target generations.
verifyReverseSessionReceipts ::
    ProtectedSession session -> Text -> Text -> Text -> Word64 -> Word64 -> [(Word64, Text)] -> IO (Either ModeError ())
verifyReverseSessionReceipts session project store plan source expectedSource allowed = do
    sourceCommitment <- verifyRootSourceCommitment session project store plan source expectedSource
    case sourceCommitment of
        Left failure -> pure (Left failure)
        Right () -> do
            observed <- verifySessionManifest session plan
            case observed of
                Left failure -> pure (Left (ModeSessionFailure failure))
                Right manifest -> do
                    verified <- traverse verifyMember (manifestSessions manifest)
                    pure (sequence_ verified)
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
    readOutcome sid = do
        phase <- readManifestOperationPhase session planDigest sid (localWorkKey local)
        case phase of
            Left failure -> pure (Left failure)
            Right Nothing -> pure (Left (SessionRecordCorrupt "root operation disappeared"))
            Right (Just recordedPhase)
                | recordedPhase `elem` ["Released", "ObservedForeign", "StepObservedTerminal"] -> do
                    outcome <- readRootOperationOutcome session planDigest sid (localWorkKey local)
                    pure $ case outcome of
                        Left failure -> Left failure
                        Right (Just value) -> Right (Just value)
                        Right Nothing
                            | recordedPhase == "Released" -> Right (Just ("released", ""))
                            | otherwise -> Left (SessionRecordCorrupt "root operation outcome detail is absent")
                | otherwise -> pure (Right Nothing)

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
                case (reverseSessionReceiptKey planDigest sessionName, recordName sessionName, recordName (localWorkKey local)) of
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
