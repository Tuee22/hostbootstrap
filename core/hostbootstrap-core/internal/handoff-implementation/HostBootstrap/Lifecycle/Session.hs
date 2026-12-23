{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}
{-# LANGUAGE ScopedTypeVariables #-}

{- | The protected operation session, fence rotation, and the prepare
compare-and-swap (§ EE, the operator-root-and-command-authority phase).

the canonical-quantities-and-reconcile-results phase landed the *pure* journal algebra in "HostBootstrap.Reconcile":
'Reconcile.withPreparedOperation' validates a dependency set and mints the
'Reconcile.PreparedOperation' \/ 'Reconcile.PreparedPreconditions' pair an
adapter needs. It originally took the journal version as an ordinary 'Word64'
the caller supplied, so nothing proved that version was ever observed, that it
was still current, or that any session was open — two concurrent invocations
could each pass @7@ and each receive a prepared pair for the same operation.
It now takes a 'PreparedGate' instead, whose sole producer is the durable
unknown-phase write this module performs
("HostBootstrap.Lifecycle.Prepared").

This module is the durable half that makes those indices real. Every state
transition here is a compare-and-swap in the protected store
("HostBootstrap.Protected"), so:

* a session opens only against the live broker generation and only when no older
  session is still Open, and opening advances the shared project-journal
  version;
* an operation's initial intent is added to one exact session atomically with
  the version advance, so neither an orphan intent nor a session member without
  a record can exist;
* a prepare re-reads the journal under the exclusive entry, revalidates the
  broker epoch, session, project state, current fence, and recorded phase,
  durably records the operation-specific *unknown* phase **before** returning,
  and consumes the journal version it observed. The consumed version cannot
  authorize a second prepare or a close;
* a terminal observation returns 'OperationAdvance', whose eliminator yields the
  adapter's result only together with the sole successor permit;
* closing proves every registered operation settled before the session record
  moves to Closed, so a close cannot race a prepare.

The fence protocol (@FenceIntentRecorded -> FenceOutcomeUnknown ->
FenceObserved@) is durable and idempotent: a crash between any two records
resumes the same proposed epoch rather than proposing a new one, and a permit
issued under a superseded fence is rejected.
-}
module HostBootstrap.Lifecycle.Session (
    -- * Plan-bound acquisition admission
    AcquisitionBindingCoordinates (..),
    AcquisitionJournal,
    acquisitionJournalStableScope,
    acquisitionJournalSnapshotDigest,
    acquisitionJournalMigratedRevision,
    acquisitionJournalRunLease,
    acquisitionJournalBrokerGeneration,
    acquisitionJournalRecordVersion,
    acquisitionJournalRootVerb,
    validateAcquisitionJournalBindingKernel,
    withAcquisitionJournalPhase,
    openAcquisitionJournalKernel,
    openMigratedAcquisitionJournalKernel,

    -- * Same-broker frame cursors
    LifecycleCursor,
    lifecycleCursorFrame,
    lifecycleCursorRecordVersion,
    lifecycleCursorVerb,
    lifecycleCursorPhase,
    lifecycleCursorMatchesCommandAuthority,
    validateCurrentLifecycleCursor,
    withLifecyclePrepareEntry,
    withLifecycleTeardownPrepareEntry,
    withReverseRootSourceRecordsKernel,
    withReverseRootTargetLifecycleCursorKernel,
    withLifecycleCursor,
    withCurrentLifecycleCursor,
    withExecuteLifecycleCursor,
    withTeardownLifecycleCursor,
    reserveCurrentLifecycleCommandKernel,

    -- * The project journal
    ProjectJournalState (..),
    ProjectPermit,
    ClosingProjectPermit,
    ClosedProjectPermit,
    projectPermitVersion,
    openProjectJournal,
    readProjectJournalState,
    beginClosingProject,
    VerifiedClosingProject,
    beginClosingAfterSessionsKernel,
    verifyClosingProjectEpochKernel,
    settleHarnessClosingJournalKernel,
    recordClosedProject,
    productionProjectCloseTargetKernel,
    reopenClosedProductionJournalKernel,
    reopenClosedHarnessJournalKernel,

    -- * Completeness proofs
    VerifiedAllSessionsClosed,
    allSessionsClosedCount,
    allSessionsClosedPlanDigest,
    verifyAllSessionsClosed,
    verifySourceSessionGenerations,

    -- * Operation sessions
    SessionId,
    sessionIdText,
    OperationSession,
    operationSessionId,
    operationSessionMatchesPlan,
    openOperationSession,
    closeOperationSession,

    -- * Rooted frame session rows
    rootedFrameSessionKeyKernel,
    rootedDirectFrameSessionKeyKernel,
    MigrationFrameAttempt,
    migrationFrameAttemptNumber,
    readMigrationFrameAttemptKernel,
    advanceMigrationFrameAttemptKernel,
    openRootedFrameSessionRecordKernel,
    attachRootedFrameSessionRecordKernel,
    cancelOpenedRootedFrameSessionRecordKernel,
    rootedSettlementKeyKernel,
    rootedSettlementKeysKernel,
    publishRootedSettlementRowKernel,

    -- * Fences
    FencePhase (..),
    FenceEpoch,
    fenceEpochWord,
    establishInitialFence,
    rotateFence,
    currentFence,

    -- * Operation intent
    IntentOrigin (NoHistory),
    readReleasedIntentOrigin,
    registerOperationIntent,

    -- * The prepare compare-and-swap
    PreparedGate,
    preparedGatePlan,
    preparedGateOperation,
    preparedGateFence,
    preparedGateAttempt,
    preparedGateJournalVersion,
    withPreparedGate,
    withPreparedGateForEffect,
    withPreparedGateSuccessorForEffect,
    withStepPreparedGate,

    -- * Terminal acknowledgment
    OperationAdvance,
    acknowledgeOutcome,
    recordRootOperationOutcome,
    readRootOperationOutcome,
    publishLegacyRootReleaseKernel,
    validatePreparedGateForSettlementKernel,
    withOperationAdvance,

    -- * Recovery
    OperationDisposition (..),
    classifyRecordedPhase,
    isOutcomeUnknownPhase,
    RecoveredSessions,
    recoveredSessionCount,
    recoveredContinuableCount,
    recoverAbandonedSessions,

    -- * The old-permit fence set
    OldPermitsFenced,
    oldPermitsFencedPlanDigest,
    oldPermitsFencedFrom,
    oldPermitsFencedTo,
    oldPermitsFencedOperations,
    oldPermitsFencedMembers,
    fenceOldPermits,

    -- * The session\/operation manifest
    ManifestSession,
    manifestSessionId,
    manifestSessionIsOpen,
    manifestSessionGeneration,
    manifestSessionOperations,
    VerifiedSessionManifest,
    manifestPlanDigest,
    manifestSessions,
    manifestOperationCount,
    verifySessionManifest,
    RecoveredSessionGenerations,
    withVerifiedRecoveredSessionGenerationsKernel,
    publishRecoveredSessionGenerationsKernel,
    verifyNoUnknownSessionOperations,
    UnresolvedOperation,
    unresolvedOperationFields,
    unresolvedOperationAttempt,
    findUnresolvedSessionOperations,
    describeUnresolvedRefusal,
    RecoveryVerdict (..),
    recordRecoveryObservation,
    reconcileAbandonedRootedReleaseKernel,
    prepareMigrationRootReleaseKernel,
    readManifestOperationPhase,
    readAbandonedRootedReleaseCoordinatesKernel,
    readLegacyRootedTerminalAttemptKernel,
    readCommittedResourceDispositions,
    readPotentialResourceAcquisitions,
    sourceSessionCommitment,
    sourceSessionCommitmentFromManifestKernel,

    -- * The recorded-session interpreter
    RecoveredOperation (..),
    InterpretedRecovery,
    interpretedRecoveryPlanDigest,
    interpretedRecoverySessions,
    interpretedRecoveryOperations,
    interpretRecordedSessions,

    -- * Broker-bound resource recovery
    RehydratedResourceSet,
    RehydratedResourceHandle,
    RehydratedOwnershipReceipt,
    RehydratedReleasedTombstone,
    withRehydratedResourceSet,
    foldRehydratedResourceSet,

    -- * Current-broker admission
    CurrentBrokerSessionAdmission,
    admissionPlanDigest,
    admissionBrokerGeneration,
    admissionSessionCount,
    admissionOperationCount,
    admitCurrentBroker,

    -- * Failures
    LifecycleError,
    lifecycleErrorMessage,
    SessionError (..),
    sessionErrorMessage,
) where

import Control.Monad (foldM, void)
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Builder as Builder
import qualified Data.ByteString.Char8 as ByteStringChar8
import qualified Data.ByteString.Lazy as LazyByteString
import Data.List (sort)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64)
import HostBootstrap.Authority (
    AuthorityError (AuthorityMalformedBinding, AuthorityStoreFailure, AuthorityWrongStore),
    BrokerEpoch,
    CommandAuthority,
    ExecutePhase,
    InstalledProjectIdentity,
    LifecyclePhase (..),
    PreparePhase,
    ProjectVerb (ProjectDestroy, ProjectDown, ProjectUp),
    TeardownPhase,
    VerbUp,
    authorityErrorMessage,
    brokerEpochWord,
    commandAuthorityFrame,
    commandAuthorityVerb,
    lifecyclePhaseName,
    projectVerbName,
 )
import HostBootstrap.Authority.Kernel (
    CommandProjectName (CommandProjectName),
    CommandReservation,
    CommandStoreIdentity (CommandStoreIdentity),
    commandAuthorityOriginMatchesKernel,
    reserveCommandInvocationKernel,
    validateAllocatedBrokerEpochKernel,
 )
import HostBootstrap.Digest (frameWire, sha256Hex)
import HostBootstrap.Lifecycle.Execution (
    StepExecution,
    stepExecutionOperationKey,
    stepExecutionPlanDigest,
 )
import HostBootstrap.Lifecycle.Plan (
    AcquisitionJournalAdmission,
    consumeAcquisitionJournalAdmissionKernel,
 )
import HostBootstrap.Lifecycle.Prepared (
    PreparedGate,
    decodeFields,
    encodeFields,
    preparedGateAttempt,
    preparedGateFence,
    preparedGateJournalVersion,
    preparedGateOperation,
    preparedGatePlan,
    preparedGateSession,
 )
import HostBootstrap.Lifecycle.Prepared.Internal (
    GateAttempt (GateAttempt),
    GateCallDigest (GateCallDigest),
    GateFence (GateFence),
    GateJournalVersion (GateJournalVersion),
    GateOperationKey (GateOperationKey),
    GatePlanDigest (GatePlanDigest),
    GateSession (GateSession),
    GateUnknownPhase (GateUnknownPhase),
    bindPreparedGateEffect,
    effectBindingPendingPhase,
    isConcreteEffectPhase,
    managedPhaseCoordinates,
    managedPhaseUnknown,
    mintPreparedGate,
    preparedGateEffect,
 )
import HostBootstrap.Lifecycle.ResourceRecord (
    AbandonedRootedRelease (..),
    RehydratedOwnershipReceipt,
    RehydratedReleasedTombstone,
    RehydratedResourceHandle,
    RehydratedResourceSet,
    VerifiedResourceRecordSet,
    foldRehydratedResourceSetKernel,
    persistAbandonedRootedReleaseKernel,
    rehydrateResourceRecordSetKernel,
    verifyRecoveredResourceReleaseKernel,
 )
import HostBootstrap.Lifecycle.Transaction (
    TransactionError (..),
    TransactionPermit,
    TransactionRecord,
    TransactionTarget,
    TxnKind (..),
    ensureTransactionCoordinator,
    harnessInvocationClosingTarget,
    operationTransactionTarget,
    projectTransactionTarget,
    readTransactionRecord,
    runLifecycleTransaction,
    sessionTransactionTarget,
    transactionErrorMessage,
    transactionPermitVersion,
    transactionRecordPayload,
    transactionRecordStamp,
    transactionRecordVersion,
 )
import HostBootstrap.ProjectPlan.Frame (
    ProjectFrame,
    projectFrameId,
 )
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

withRehydratedResourceSet ::
    ProtectedSession session ->
    BrokerEpoch brokerGeneration ->
    VerifiedResourceRecordSet scope planId ->
    (RehydratedResourceSet scope planId brokerGeneration -> result) ->
    IO (Either SessionError result)
withRehydratedResourceSet session epoch verified consume = do
    allocated <- validateAllocatedBrokerEpochKernel session epoch
    case allocated of
        Left failure -> pure (refused (authorityErrorMessage failure))
        Right () ->
            fmap (either refused (Right . consume)) $
                rehydrateResourceRecordSetKernel session (brokerEpochWord epoch) verified
  where
    refused = Left . SessionRecordCorrupt . ("resource rehydration: " <>)

foldRehydratedResourceSet ::
    RehydratedResourceSet scope planId brokerGeneration ->
    result ->
    (forall id. result -> RehydratedResourceHandle scope planId id brokerGeneration -> RehydratedOwnershipReceipt scope planId id brokerGeneration -> result) ->
    (forall id. result -> RehydratedReleasedTombstone scope planId id brokerGeneration -> result) ->
    (Text, result)
foldRehydratedResourceSet = foldRehydratedResourceSetKernel

-- ---------------------------------------------------------------------------
-- The project journal

{- | Whether the plan's journal is accepting new work. A closed project cannot
open a session, and a session cannot be opened and then discover the project was
closed underneath it, because both contend on the same record version.
-}
data ProjectJournalState
    = OpenProject
    | {- | Terminal close is under way, under this exact epoch. A run that
      crashed here resumes /this/ close rather than reopening work, so the
      epoch is part of the state and not a separate flag.
      -}
      ClosingProject Word64
    | ClosedProject
    deriving (Eq, Show)

{- | Named coordinates for an acquisition request and its immutable durable
binding. Mode derives them from one bound lease and the independently admitted
root verb; both journal opening and later authority comparison use this record.

The local @planId@ is deliberately absent. It is generated afresh when an
existing snapshot is admitted and exists only as the nominal index on
'AcquisitionJournal'. The lease record key/version are included as well as its
decoded content, so a same-content compare-and-swap cannot revive an admission
made with stale lease evidence.
-}
data AcquisitionBindingCoordinates = AcquisitionBindingCoordinates
    { acquisitionBindingStableScope :: Text
    , acquisitionBindingProject :: Text
    , acquisitionBindingStore :: Text
    , acquisitionBindingSnapshotDigest :: Text
    , acquisitionBindingLeaseRecord :: Text
    , acquisitionBindingLeaseVersion :: Word64
    , acquisitionBindingRun :: Text
    , acquisitionBindingSpecDigest :: Text
    , acquisitionBindingLeasePlanDigest :: Text
    , acquisitionBindingBrokerEpoch :: Word64
    , acquisitionBindingRootVerb :: Text
    }
    deriving (Eq, Show)

-- The existential closed 'LifecyclePhase' retained below is intentionally
-- separate from 'ProjectJournalState'. Fresh acquisition starts at 'Prepare'.

{- | One exact local view of the durable acquisition journal.

The constructor is hidden and all three indices are nominal.  The retained
store is the store owned by the admitted bound lease, and the retained rank-2
validator can recheck the exact live mode, lease, and snapshot in any later
entry into that store. Neither is projected publicly, while the descriptive
projections below remain non-authorizing.
-}
data AcquisitionJournal scope planId brokerGeneration where
    AcquisitionJournal ::
        ProtectedStore ->
        (forall session. ProtectedSession session -> IO (Either SessionError ())) ->
        RecordKey ->
        RecordVersion ->
        AcquisitionBindingCoordinates ->
        LifecyclePhase phase ->
        AcquisitionJournal scope planId brokerGeneration

type role AcquisitionJournal nominal nominal nominal

instance Show (AcquisitionJournal scope planId brokerGeneration) where
    show (AcquisitionJournal _ _ _ _ binding phase) =
        "AcquisitionJournal "
            <> show (acquisitionBindingStableScope binding)
            <> " "
            <> show (acquisitionBindingSnapshotDigest binding)
            <> " "
            <> show (acquisitionBindingBrokerEpoch binding)
            <> " "
            <> Text.unpack (lifecyclePhaseName phase)

-- | Stable scope identity retained by the protected binding.
acquisitionJournalStableScope :: AcquisitionJournal scope planId brokerGeneration -> Text
acquisitionJournalStableScope (AcquisitionJournal _ _ _ _ binding _) =
    acquisitionBindingStableScope binding

-- | Exact stable snapshot digest bound inside the acquisition record.
acquisitionJournalSnapshotDigest :: AcquisitionJournal scope planId brokerGeneration -> Text
acquisitionJournalSnapshotDigest (AcquisitionJournal _ _ _ _ binding _) =
    acquisitionBindingSnapshotDigest binding

-- | Supply the lineage only for the acquisition address opened for a migrated revision.
acquisitionJournalMigratedRevision :: AcquisitionJournal scope planId brokerGeneration -> Maybe Text
acquisitionJournalMigratedRevision (AcquisitionJournal _ _ key _ binding _)
    | "acquisition-migration." `Text.isPrefixOf` recordKeyText key =
        Just (acquisitionBindingSnapshotDigest binding)
    | otherwise = Nothing

-- | Stable run identity retained from the exact bound run lease.
acquisitionJournalRunLease :: AcquisitionJournal scope planId brokerGeneration -> Text
acquisitionJournalRunLease (AcquisitionJournal _ _ _ _ binding _) =
    acquisitionBindingRun binding

-- | Durable broker epoch retained by the journal binding.
acquisitionJournalBrokerGeneration :: AcquisitionJournal scope planId brokerGeneration -> Word64
acquisitionJournalBrokerGeneration (AcquisitionJournal _ _ _ _ binding _) =
    acquisitionBindingBrokerEpoch binding

-- | Descriptive version of the exact acquisition source retained for every cursor check.
acquisitionJournalRecordVersion :: AcquisitionJournal scope planId brokerGeneration -> Word64
acquisitionJournalRecordVersion (AcquisitionJournal _ _ _ version _ _) = recordVersionWord version

-- | Closed root verb retained by the protected acquisition record.
acquisitionJournalRootVerb :: AcquisitionJournal scope planId brokerGeneration -> Text
acquisitionJournalRootVerb (AcquisitionJournal _ _ _ _ binding _) =
    acquisitionBindingRootVerb binding

{- | Package-level pure comparison between a journal's retained acquisition
binding and the expected bound-lease origin and root verb presented by a later
authority gate.

The individual protected location and record-key members remain private.  This
helper grants no authority and performs no store access; it only prevents an
@unsafeCoerce@-substituted lease with coincident public run/digest fields from
being treated as the lease that originally opened the journal.
-}
validateAcquisitionJournalBindingKernel ::
    AcquisitionJournal scope planId brokerGeneration ->
    AcquisitionBindingCoordinates ->
    Either SessionError ()
validateAcquisitionJournalBindingKernel (AcquisitionJournal store _ _ _ binding _) expected =
    compareAcquisitionBindingCoordinates
        (protectedStoreIdentityText (protectedStoreIdentity store))
        expected
        binding

compareAcquisitionBindingCoordinates ::
    Text ->
    AcquisitionBindingCoordinates ->
    AcquisitionBindingCoordinates ->
    Either SessionError ()
compareAcquisitionBindingCoordinates actualStore expected observed = do
    require "stable scope" acquisitionBindingStableScope
    require "project" acquisitionBindingProject
    require "protected store" acquisitionBindingStore
    requireText "journal store" (acquisitionBindingStore expected) actualStore
    require "snapshot digest" acquisitionBindingSnapshotDigest
    require "lease record" acquisitionBindingLeaseRecord
    requireWord "lease record version" acquisitionBindingLeaseVersion
    require "run" acquisitionBindingRun
    require "specification digest" acquisitionBindingSpecDigest
    require "lease plan digest" acquisitionBindingLeasePlanDigest
    requireWord "broker epoch" acquisitionBindingBrokerEpoch
    require "root verb" acquisitionBindingRootVerb
  where
    require field project = requireText field (project expected) (project observed)
    requireWord field project = requireText field (showWord (project expected)) (showWord (project observed))
    requireText field wanted actual
        | wanted == actual = Right ()
        | otherwise = Left (SessionAcquisitionBindingMismatch field wanted actual)

{- | Eliminate the exact closed lifecycle seed decoded from the protected
acquisition record.

The phase phantom is generated by matching the closed 'LifecyclePhase'
vocabulary; callers can inspect it but cannot choose or relabel it.  Before a
frame's cursor row exists this is its initial phase.  After the atomic handoff,
the acquisition-v1 value remains unchanged and 'withCurrentLifecycleCursor'
discovers that frame's authoritative current phase instead.
-}
withAcquisitionJournalPhase ::
    AcquisitionJournal scope planId brokerGeneration ->
    (forall phase. LifecyclePhase phase -> result) ->
    result
withAcquisitionJournalPhase (AcquisitionJournal _ _ _ _ _ phase) use = use phase

{- | The sole successor permit for one Open project-journal version.

Every operation that advances the journal returns exactly one of these, and the
version inside it is the version the *next* operation must present. A retained
older permit therefore cannot authorize a second advance — the compare-and-swap
against its version fails.
-}
type role ProjectPermit nominal nominal

data ProjectPermit scope planId = ProjectPermit Text TransactionPermit

instance Show (ProjectPermit scope planId) where
    show (ProjectPermit _ permit) = "ProjectPermit " <> show (transactionPermitVersion permit)

{- | The sole permit for a project journal in its terminal Closing epoch.

This is deliberately a different type from 'ProjectPermit': close recovery may
resume with it, but no Open-state operation accepts it and therefore it cannot
reopen the project journal.
-}
type role ClosingProjectPermit nominal nominal

newtype ClosingProjectPermit scope planId = ClosingProjectPermit TransactionPermit

instance Show (ClosingProjectPermit scope planId) where
    show (ClosingProjectPermit permit) =
        "ClosingProjectPermit " <> show (transactionPermitVersion permit)

-- | Proof that the project journal reached its terminal Closed state.
type role ClosedProjectPermit nominal nominal

newtype ClosedProjectPermit scope planId = ClosedProjectPermit TransactionPermit

instance Show (ClosedProjectPermit scope planId) where
    show (ClosedProjectPermit permit) =
        "ClosedProjectPermit " <> show (transactionPermitVersion permit)

-- | The journal version this permit authorizes the next transition against.
projectPermitVersion :: ProjectPermit scope planId -> Word64
projectPermitVersion (ProjectPermit _ permit) = transactionPermitVersion permit

projectPermitPlanDigest :: ProjectPermit scope planId -> Text
projectPermitPlanDigest (ProjectPermit planDigest _) = planDigest

projectKey :: Text -> Either SessionError RecordKey
projectKey planDigest = do
    digest <- recordName planDigest
    keyFor ("project." <> digest)

keyFor :: Text -> Either SessionError RecordKey
keyFor raw = either (Left . SessionStoreFailure) Right (mkRecordKey raw)

-- | 'mkRecordName' in this module's failure type.
recordName :: Text -> Either SessionError Text
recordName raw = either (Left . SessionStoreFailure) Right (mkRecordName raw)

-- | The identity a record-name component denotes ('recordNameIdentity').
recordIdentity :: Text -> Text
recordIdentity = recordNameIdentity

recordIdentities :: Text -> [RecordKey] -> Either SessionError [Text]
recordIdentities prefix keys =
    traverse decode (recordIdentityComponents prefix keys)
  where
    decode encoded = do
        let identity = recordIdentity encoded
        canonical <- recordName identity
        if canonical == encoded then Right identity else Left (SessionRecordCorrupt "record identity")

recordIdentityComponents :: Text -> [RecordKey] -> [Text]
recordIdentityComponents prefix keys =
    [suffix | key <- keys, Just suffix <- [Text.stripPrefix prefix (recordKeyText key)]]

transactionFailure :: TransactionError -> SessionError
transactionFailure failure = case failure of
    TransactionStoreFailure storeFailure -> SessionStoreFailure storeFailure
    TransactionMalformed reason -> SessionRecordCorrupt reason
    TransactionStalePermit version -> SessionStaleProjectPermit version
    TransactionInvalidTargets{} -> SessionTransactionFailure (transactionErrorMessage failure)
    TransactionTargetConflict{} -> SessionTransactionFailure (transactionErrorMessage failure)

ensureCoordinator ::
    ProtectedSession session ->
    Text ->
    IO (Either SessionError TransactionPermit)
ensureCoordinator session planDigest =
    fmap (either (Left . transactionFailure) Right) (ensureTransactionCoordinator session planDigest)

runTransaction ::
    ProtectedSession session ->
    Text ->
    TransactionPermit ->
    TxnKind ->
    [TransactionTarget] ->
    IO (Either SessionError TransactionPermit)
runTransaction session planDigest permit kind targets =
    fmap
        (either (Left . transactionFailure) Right)
        (runLifecycleTransaction session planDigest permit kind targets)

{- | Open or resume the dedicated acquisition record after Mode has verified
the live lease. Its store-local key covers project/run/broker; the strict
13-field payload collision-checks the full binding and mutable phase.
Fresh state is 'Prepare', and the exact record key/version and decoded phase are
retained for the next CAS. No user callback runs in this entry.
-}
openAcquisitionJournalKernel ::
    AcquisitionJournalAdmission ->
    ProtectedStore ->
    ProtectedSession session ->
    (forall liveSession. ProtectedSession liveSession -> IO (Either SessionError ())) ->
    AcquisitionBindingCoordinates ->
    IO (Either SessionError (AcquisitionJournal scope planId brokerGeneration))
openAcquisitionJournalKernel = openAcquisitionJournalAt acquisitionKey

{- | A migrated revision has its own acquisition address under the same broker.
The ordinary address remains the immutable origin for the superseded plan.
-}
openMigratedAcquisitionJournalKernel ::
    AcquisitionJournalAdmission ->
    ProtectedStore ->
    ProtectedSession session ->
    (forall liveSession. ProtectedSession liveSession -> IO (Either SessionError ())) ->
    AcquisitionBindingCoordinates ->
    IO (Either SessionError (AcquisitionJournal scope planId brokerGeneration))
openMigratedAcquisitionJournalKernel = openAcquisitionJournalAt migratedAcquisitionKey

openAcquisitionJournalAt ::
    (AcquisitionBindingCoordinates -> Either SessionError RecordKey) ->
    AcquisitionJournalAdmission ->
    ProtectedStore ->
    ProtectedSession session ->
    (forall liveSession. ProtectedSession liveSession -> IO (Either SessionError ())) ->
    AcquisitionBindingCoordinates ->
    IO (Either SessionError (AcquisitionJournal scope planId brokerGeneration))
openAcquisitionJournalAt selectKey admission store session validateLive expected =
    case consumeAcquisitionJournalAdmissionKernel admission of
        ()
            | not (validAcquisitionBinding expected) -> invalid "binding"
            | expectedStore /= actualStore -> mismatch "protected store" expectedStore actualStore
            | expectedStore /= actualSessionStore -> mismatch "protected session store" expectedStore actualSessionStore
            | otherwise -> either (pure . Left) openKey (selectKey expected)
  where
    expectedStore = acquisitionBindingStore expected
    actualStore = protectedStoreIdentityText (protectedStoreIdentity store)
    actualSessionStore = protectedStoreIdentityText (sessionStoreIdentity session)
    invalid field = pure (Left (SessionAcquisitionBindingInvalid field))
    mismatch field wanted actual =
        pure (Left (SessionAcquisitionBindingMismatch field wanted actual))
    openKey key = do
        observed <- readProtectedRecord session key
        case observed of
            Left failure -> pure (Left (SessionStoreFailure failure))
            Right Nothing -> do
                written <- compareAndSwapProtectedRecord session key ExpectAbsent (encodeAcquisitionRecord expected Prepare)
                pure
                    ( either
                        (Left . SessionStoreFailure)
                        (\version -> Right (AcquisitionJournal store validateLive key version expected Prepare))
                        written
                    )
            Right (Just record) -> case decodeAcquisitionRecord (protectedRecordBytes record) of
                Nothing -> pure (Left (SessionRecordCorrupt "acquisition journal"))
                Just (recorded, SomeLifecyclePhase phase)
                    | protectedRecordBytes record /= encodeAcquisitionRecord recorded phase ->
                        pure (Left (SessionRecordCorrupt "acquisition journal"))
                    | Left failure <- compareAcquisitionBindingCoordinates actualStore expected recorded ->
                        pure (Left failure)
                    | otherwise ->
                        pure
                            ( Right
                                ( AcquisitionJournal
                                    store
                                    validateLive
                                    key
                                    (protectedRecordVersion record)
                                    recorded
                                    phase
                                )
                            )

acquisitionSchema :: Text
acquisitionSchema = "acquisition-journal-v1"

acquisitionKey :: AcquisitionBindingCoordinates -> Either SessionError RecordKey
acquisitionKey binding = do
    fields <- traverse recordName [acquisitionBindingProject binding, acquisitionBindingRun binding]
    keyFor
        ( "acquisition."
            <> Text.intercalate
                recordTupleSeparator
                (fields <> [showWord (acquisitionBindingBrokerEpoch binding)])
        )

migratedAcquisitionKey :: AcquisitionBindingCoordinates -> Either SessionError RecordKey
migratedAcquisitionKey binding =
    keyFor $
        "acquisition-migration."
            <> sha256Hex
                ( encodeFields
                    [ acquisitionBindingProject binding
                    , acquisitionBindingRun binding
                    , showWord (acquisitionBindingBrokerEpoch binding)
                    , acquisitionBindingSnapshotDigest binding
                    ]
                )

encodeAcquisitionRecord :: AcquisitionBindingCoordinates -> LifecyclePhase phase -> ByteString
encodeAcquisitionRecord binding phase =
    encodeFields
        [ acquisitionSchema
        , acquisitionBindingStableScope binding
        , acquisitionBindingProject binding
        , acquisitionBindingStore binding
        , acquisitionBindingSnapshotDigest binding
        , acquisitionBindingLeaseRecord binding
        , showWord (acquisitionBindingLeaseVersion binding)
        , acquisitionBindingRun binding
        , acquisitionBindingSpecDigest binding
        , acquisitionBindingLeasePlanDigest binding
        , showWord (acquisitionBindingBrokerEpoch binding)
        , acquisitionBindingRootVerb binding
        , acquisitionPhaseText phase
        ]

decodeAcquisitionRecord :: ByteString -> Maybe (AcquisitionBindingCoordinates, SomeLifecyclePhase)
decodeAcquisitionRecord raw = case decodeFields raw of
    [schema, scope, project, storeId, snapshot, leaseKey, leaseVersion, run, spec, leasePlan, epoch, verb, phase]
        | schema == acquisitionSchema -> do
            version <- readPositiveWord leaseVersion
            generation <- readPositiveWord epoch
            parsedPhase <- parseAcquisitionPhase phase
            let binding = AcquisitionBindingCoordinates scope project storeId snapshot leaseKey version run spec leasePlan generation verb
            if validAcquisitionBinding binding then Just (binding, parsedPhase) else Nothing
    _ -> Nothing

validAcquisitionBinding :: AcquisitionBindingCoordinates -> Bool
validAcquisitionBinding binding =
    acquisitionBindingLeaseVersion binding > 0
        && acquisitionBindingBrokerEpoch binding > 0
        && acquisitionBindingSnapshotDigest binding == acquisitionBindingLeasePlanDigest binding
        && isAcquisitionRootVerb (acquisitionBindingRootVerb binding)
        && all (not . Text.null) textFields
  where
    textFields =
        [ acquisitionBindingStableScope binding
        , acquisitionBindingProject binding
        , acquisitionBindingStore binding
        , acquisitionBindingSnapshotDigest binding
        , acquisitionBindingLeaseRecord binding
        , acquisitionBindingRun binding
        , acquisitionBindingSpecDigest binding
        , acquisitionBindingLeasePlanDigest binding
        ]

isAcquisitionRootVerb :: Text -> Bool
isAcquisitionRootVerb raw = raw == "up" || raw == "down" || raw == "destroy"

acquisitionPhaseText :: LifecyclePhase phase -> Text
acquisitionPhaseText = lifecyclePhaseName

data SomeLifecyclePhase where
    SomeLifecyclePhase :: LifecyclePhase phase -> SomeLifecyclePhase

parseAcquisitionPhase :: Text -> Maybe SomeLifecyclePhase
parseAcquisitionPhase raw = case raw of
    "prepare" -> Just (SomeLifecyclePhase Prepare)
    "execute" -> Just (SomeLifecyclePhase Execute)
    "teardown" -> Just (SomeLifecyclePhase Teardown)
    _ -> Nothing

showWord :: Word64 -> Text
showWord = Text.pack . show

readPositiveWord :: Text -> Maybe Word64
readPositiveWord raw = readWord raw >>= \value -> if value == 0 then Nothing else Just value

-- ---------------------------------------------------------------------------
-- Same-broker frame cursors

{- | The immutable durable binding of one frame-local cursor row.

The source acquisition bytes are retained whole, rather than projected into a
second copy of their fields.  Every open and successor can therefore require
the exact source key, version, and canonical bytes that originally handed the
phase to this frame.  The frame is kept out of the record key's filesystem
alphabet by hashing a length-framed identity, while the full value remains in
the payload for collision checking.
-}
data LifecycleCursorBinding = LifecycleCursorBinding
    { cursorBindingAcquisitionKey :: RecordKey
    , cursorBindingAcquisitionVersion :: Word64
    , cursorBindingAcquisitionBytes :: ByteString
    , cursorBindingFrame :: Text
    , cursorBindingVerb :: Text
    }
    deriving (Eq, Show)

{- | One exact frame-local lifecycle position under the broker generation that
opened its source acquisition journal.

The constructor is hidden and all six roles are nominal.  The retained record
version is the one and only predecessor version accepted by a phase successor;
an older cursor can therefore lose a race but cannot replay its transition.
The original acquisition validator is retained for later prepare entries;
it is never encoded in the durable cursor row or supplied by a public caller.
-}
data LifecycleCursor scope planId frame brokerGeneration verb phase where
    LifecycleCursor ::
        ProtectedStore ->
        RecordKey ->
        RecordVersion ->
        ByteString ->
        LifecycleCursorBinding ->
        ProjectVerb verb ->
        LifecyclePhase phase ->
        (forall session. ProtectedSession session -> IO (Either SessionError ())) ->
        LifecycleCursor scope planId frame brokerGeneration verb phase

type role LifecycleCursor nominal nominal nominal nominal nominal nominal

data SomeLifecycleCursor scope planId frame brokerGeneration verb where
    SomeLifecycleCursor ::
        LifecyclePhase phase ->
        LifecycleCursor scope planId frame brokerGeneration verb phase ->
        SomeLifecycleCursor scope planId frame brokerGeneration verb

instance Show (LifecycleCursor scope planId frame brokerGeneration verb phase) where
    show (LifecycleCursor _ _ version _ binding verb phase _) =
        "LifecycleCursor "
            <> show (cursorBindingFrame binding)
            <> " "
            <> Text.unpack (projectVerbName verb)
            <> " "
            <> Text.unpack (lifecyclePhaseName phase)
            <> " "
            <> show (recordVersionWord version)

-- | Descriptive current-frame identity retained by the cursor.
lifecycleCursorFrame ::
    LifecycleCursor scope planId frame brokerGeneration verb phase -> Text
lifecycleCursorFrame (LifecycleCursor _ _ _ _ binding _ _ _) = cursorBindingFrame binding

-- | Exact protected cursor-row version retained for the next legal successor.
lifecycleCursorRecordVersion ::
    LifecycleCursor scope planId frame brokerGeneration verb phase -> Word64
lifecycleCursorRecordVersion (LifecycleCursor _ _ version _ _ _ _ _) = recordVersionWord version

-- | Closed root verb retained unchanged throughout this cursor lineage.
lifecycleCursorVerb ::
    LifecycleCursor scope planId frame brokerGeneration verb phase -> ProjectVerb verb
lifecycleCursorVerb (LifecycleCursor _ _ _ _ _ verb _ _) = verb

-- | Current frame-local phase retained by the exact cursor row.
lifecycleCursorPhase ::
    LifecycleCursor scope planId frame brokerGeneration verb phase -> LifecyclePhase phase
lifecycleCursorPhase (LifecycleCursor _ _ _ _ _ _ phase _) = phase

{- | Compare the complete retained broker origin of a cursor and command
authority.

Nominal indices make an ordinary cross-origin substitution ill typed.  This
term check additionally refuses a hostile package substitution before an
effectful interpreter opens any durable state.
-}
lifecycleCursorMatchesCommandAuthority ::
    CommandAuthority scope planId frame brokerGeneration verb phase ->
    LifecycleCursor scope planId frame brokerGeneration verb phase ->
    Bool
lifecycleCursorMatchesCommandAuthority
    authority
    (LifecycleCursor cursorStore _ _ _ binding _ _ _) =
        case decodeAcquisitionRecord (cursorBindingAcquisitionBytes binding) of
            Nothing -> False
            Just (source, SomeLifecyclePhase _) ->
                let retainedStore = acquisitionBindingStore source
                    actualCursorStore =
                        protectedStoreIdentityText (protectedStoreIdentity cursorStore)
                 in retainedStore == actualCursorStore
                        && commandAuthorityOriginMatchesKernel
                            authority
                            (CommandProjectName (acquisitionBindingProject source))
                            (CommandStoreIdentity retainedStore)
                            (acquisitionBindingBrokerEpoch source)

{- | Revalidate a cursor's exact acquisition source and current durable row
inside the protected entry that is about to make a dependent transition.

This is deliberately an entry-scoped check: reading the row before acquiring
the lock and then opening a session afterwards would leave a revocation race.
-}
validateCurrentLifecycleCursor ::
    ProtectedSession session ->
    LifecycleCursor scope planId frame brokerGeneration verb phase ->
    IO (Either SessionError ())
validateCurrentLifecycleCursor session cursor = do
    source <- requireExactCursorSource session (cursorBinding cursor)
    case source of
        Left failure -> pure (Left failure)
        Right () -> requireExactCurrentLifecycleCursor session cursor

{- | Validate the fixed live binding before registration and preparation.

The descriptor-frame argument is descriptive; Chain supplies its actual
execution projection. The original Mode-created validator stays private;
callers supply only the action that runs after its live checks and the exact
cursor-row checks.
Cleanup continues to use 'validateCurrentLifecycleCursor' independently.
-}
withLifecyclePrepareEntry ::
    ProtectedSession session ->
    CommandAuthority scope planId frame brokerGeneration verb ExecutePhase ->
    LifecycleCursor scope planId frame brokerGeneration verb ExecutePhase ->
    Text ->
    IO (Either SessionError result) ->
    IO (Either SessionError result)
withLifecyclePrepareEntry = withLifecyclePreparedEntry

-- | Admit reverse preparation only through matching live teardown authority.
withLifecycleTeardownPrepareEntry ::
    ProtectedSession session ->
    CommandAuthority scope planId frame brokerGeneration verb TeardownPhase ->
    LifecycleCursor scope planId frame brokerGeneration verb TeardownPhase ->
    Text ->
    IO (Either SessionError result) ->
    IO (Either SessionError result)
withLifecycleTeardownPrepareEntry = withLifecyclePreparedEntry

withLifecyclePreparedEntry ::
    ProtectedSession session ->
    CommandAuthority scope planId frame brokerGeneration verb phase ->
    LifecycleCursor scope planId frame brokerGeneration verb phase ->
    Text ->
    IO (Either SessionError result) ->
    IO (Either SessionError result)
withLifecyclePreparedEntry
    session
    authority
    cursor@(LifecycleCursor cursorStore _ _ _ _ _ _ validateLive)
    descriptorFrame
    action
        | retainedStore /= actualStore =
            pure (Left (SessionAuthorityFailure (AuthorityWrongStore retainedStore actualStore)))
        | not (lifecycleCursorMatchesCommandAuthority authority cursor) =
            pure (Left (SessionCursorBindingMismatch "command authority origin" "matching cursor acquisition" "different command origin"))
        | authorityVerb /= cursorVerb =
            pure (Left (SessionCursorVerbMismatch cursorVerb authorityVerb))
        | authorityFrame /= lifecycleCursorFrame cursor =
            pure (Left (SessionCursorBindingMismatch "command frame" authorityFrame (lifecycleCursorFrame cursor)))
        | authorityFrame /= descriptorFrame =
            pure (Left (SessionCursorBindingMismatch "descriptor frame" authorityFrame descriptorFrame))
        | otherwise = do
            live <- validateLive session
            case live of
                Left failure -> pure (Left failure)
                Right () -> do
                    current <- validateCurrentLifecycleCursor session cursor
                    case current of
                        Left failure -> pure (Left failure)
                        Right () -> action
      where
        retainedStore = protectedStoreIdentityText (protectedStoreIdentity cursorStore)
        actualStore = protectedStoreIdentityText (sessionStoreIdentity session)
        authorityVerb = projectVerbName (commandAuthorityVerb authority)
        cursorVerb = projectVerbName (lifecycleCursorVerb cursor)
        authorityFrame = commandAuthorityFrame authority

{- | Package-private exact durable coordinates for a successful @up@ source.

The hidden admission is consumed before either opaque value is inspected.  The
callback receives only the already-retained acquisition and current-cursor
records after their complete source binding has been compared; it grants no
transition, reservation, or mutation authority.
-}
withReverseRootSourceRecordsKernel ::
    AcquisitionJournalAdmission ->
    AcquisitionJournal scope planId brokerGeneration ->
    LifecycleCursor scope planId frame brokerGeneration VerbUp TeardownPhase ->
    ( RecordKey ->
      RecordVersion ->
      ByteString ->
      RecordKey ->
      RecordVersion ->
      ByteString ->
      result
    ) ->
    Either SessionError result
{-# OPAQUE withReverseRootSourceRecordsKernel #-}
withReverseRootSourceRecordsKernel admission =
    admission `seq` consumeReverseRootSourceAdmission admission eliminate
  where
    eliminate journal cursor use =
        case validateJournalCursorSource journal cursor of
            Left failure -> Left failure
            Right () ->
                case (journal, cursor) of
                    ( AcquisitionJournal _ _ journalKey journalVersion binding seed
                        , LifecycleCursor _ cursorKey cursorVersion cursorBytes _ verb phase _
                        )
                            | projectVerbName verb == projectVerbName ProjectUp
                            , lifecyclePhaseName phase == lifecyclePhaseName Teardown ->
                                Right
                                    ( use
                                        journalKey
                                        journalVersion
                                        (encodeAcquisitionRecord binding seed)
                                        cursorKey
                                        cursorVersion
                                        cursorBytes
                                    )
                            | otherwise ->
                                Left
                                    ( SessionCursorBindingMismatch
                                        "reverse root source"
                                        "up/teardown"
                                        (projectVerbName verb <> "/" <> lifecyclePhaseName phase)
                                    )

consumeReverseRootSourceAdmission :: AcquisitionJournalAdmission -> result -> result
{-# OPAQUE consumeReverseRootSourceAdmission #-}
consumeReverseRootSourceAdmission admission result =
    case consumeAcquisitionJournalAdmissionKernel admission of
        () -> result

{- | Open or resume only one reverse root target and deliver its exact
Teardown cursor after monotonically advancing any retained predecessor.

The hidden admission is forced before the journal, frame, or verb is
inspected.  Up is a total refusal, and the closed phase cases provide no
generic transition or phase callback to the caller.
-}
withReverseRootTargetLifecycleCursorKernel ::
    forall scope planId brokerGeneration specDigest configId frame verb result.
    AcquisitionJournalAdmission ->
    AcquisitionJournal scope planId brokerGeneration ->
    ProjectFrame scope specDigest planId configId frame ->
    ProjectVerb verb ->
    (LifecycleCursor scope planId frame brokerGeneration verb TeardownPhase -> IO result) ->
    IO (Either LifecycleError result)
{-# OPAQUE withReverseRootTargetLifecycleCursorKernel #-}
withReverseRootTargetLifecycleCursorKernel admission =
    case consumeAcquisitionJournalAdmissionKernel admission of
        () -> \journal@(AcquisitionJournal store validateLive _ sourceVersion _ seedPhase) frame verb use ->
            let advance :: IO (Either LifecycleError result)
                advance = case seedPhase of
                    Prepare
                        | recordVersionWord sourceVersion == 1 -> case validateLifecycleCursorRequest journal frame verb of
                            Left failure -> pure (Left failure)
                            Right () -> do
                                terminal <-
                                    inLifecycleCursorEntry store $ \session -> do
                                        live <- validateLive session
                                        case live of
                                            Left failure -> pure (Left failure)
                                            Right () -> do
                                                current <-
                                                    openCurrentLifecycleCursorInEntry session Nothing journal frame verb
                                                case current of
                                                    Left failure -> pure (Left failure)
                                                    Right (SomeLifecycleCursor phase cursor) -> case phase of
                                                        Prepare -> case checkedVersion 1 cursor of
                                                            Left failure -> pure (Left failure)
                                                            Right prepareCursor -> do
                                                                executed <- advanceLifecycleCursorInEntry session prepareCursor Execute
                                                                case executed >>= checkedVersion 2 of
                                                                    Left failure -> pure (Left failure)
                                                                    Right executeCursor -> do
                                                                        teardown <- advanceLifecycleCursorInEntry session executeCursor Teardown
                                                                        pure (teardown >>= checkedVersion 3)
                                                        Execute -> case checkedVersion 2 cursor of
                                                            Left failure -> pure (Left failure)
                                                            Right executeCursor -> do
                                                                teardown <- advanceLifecycleCursorInEntry session executeCursor Teardown
                                                                pure (teardown >>= checkedVersion 3)
                                                        Teardown -> pure (checkedVersion 3 cursor)
                                either (pure . Left) (fmap Right . use) terminal
                        | otherwise -> refuseAcquisition "record version" "1" (showWord (recordVersionWord sourceVersion))
                    Execute -> refuseAcquisition "seed phase" "prepare" "execute"
                    Teardown -> refuseAcquisition "seed phase" "prepare" "teardown"
                refuseAcquisition field expected observed = pure (Left (SessionAcquisitionBindingMismatch field expected observed))
             in case verb of
                    ProjectUp -> pure (Left (SessionCursorVerbMismatch "down or destroy" "up"))
                    ProjectDown -> advance
                    ProjectDestroy -> advance
  where
    checkedVersion expected cursor =
        cursor
            <$ requireCursorBindingWord
                "reverse root target cursor version"
                expected
                (lifecycleCursorRecordVersion cursor)

{- | Open or exactly resume one frame-local cursor.

There is one atomic authority handoff.  While the derived cursor row is absent,
the unchanged acquisition-v1 phase is the initial seed and the absent-to-present
compare-and-swap copies it into the full frame binding.  Once the row exists,
its phase is authoritative for that frame; the acquisition phase is no longer
consulted as a current-position field.  A crash before the compare-and-swap
therefore resumes from acquisition, and a crash after it resumes from the
cursor row.  No two-record update or torn phase is possible.

Every path still rereads the exact source acquisition key, version, and
canonical bytes.  The root verb remains immutable, an existing exact row is
resumed without a write, and the continuation runs only after the protected
entry has closed.  Compare-and-swap reservation is at most once; callback
delivery is deliberately at least once.  An exact retry, a concurrent
current-row reader, or a retry after the callback throws can receive the same
durable current cursor again.
-}
withLifecycleCursor ::
    AcquisitionJournal scope planId brokerGeneration ->
    ProjectFrame scope specDigest planId configId frame ->
    ProjectVerb verb ->
    LifecyclePhase phase ->
    (LifecycleCursor scope planId frame brokerGeneration verb phase -> IO result) ->
    IO (Either LifecycleError result)
withLifecycleCursor
    journal@(AcquisitionJournal store _ _ _ _ _)
    frame
    verb
    phase
    use =
        case validateLifecycleCursorRequest journal frame verb of
            Left failure -> pure (Left failure)
            Right () -> do
                opened <-
                    inLifecycleCursorEntry store $ \session ->
                        openLifecycleCursorInEntry
                            session
                            journal
                            frame
                            verb
                            phase
                case opened of
                    Left failure -> pure (Left failure)
                    Right cursor -> Right <$> use cursor

{- | Discover and resume the authoritative current phase for one exact frame.

Before the first cursor row this reports the acquisition seed; afterwards it
reports the phase decoded from the exact per-frame row.  The existential phase
is generated by the closed decoder and delivered with its matching cursor only
after the protected entry closes, so recovery never has to guess or probe an
expected phase.
-}
withCurrentLifecycleCursor ::
    AcquisitionJournal scope planId brokerGeneration ->
    ProjectFrame scope specDigest planId configId frame ->
    ProjectVerb verb ->
    ( forall phase.
      LifecyclePhase phase ->
      LifecycleCursor scope planId frame brokerGeneration verb phase ->
      IO result
    ) ->
    IO (Either LifecycleError result)
withCurrentLifecycleCursor
    journal@(AcquisitionJournal store _ _ _ _ _)
    frame
    verb
    use =
        case validateLifecycleCursorRequest journal frame verb of
            Left failure -> pure (Left failure)
            Right () -> do
                opened <-
                    inLifecycleCursorEntry store $ \session ->
                        openCurrentLifecycleCursorInEntry session Nothing journal frame verb
                case opened of
                    Left failure -> pure (Left failure)
                    Right (SomeLifecycleCursor phase cursor) -> Right <$> use phase cursor

{- | Consume exactly one Prepare cursor version and yield its Execute successor.

The successor is written and read back under one protected entry before the
entry is released. Callback delivery is at least once: if it throws, recovery
rediscovers the already-durable Execute row rather than replaying this CAS.
-}
withExecuteLifecycleCursor ::
    LifecycleCursor scope planId frame brokerGeneration verb PreparePhase ->
    (LifecycleCursor scope planId frame brokerGeneration verb ExecutePhase -> IO result) ->
    IO (Either LifecycleError result)
withExecuteLifecycleCursor cursor use =
    withLifecycleCursorSuccessor cursor Execute use

{- | Consume exactly one Execute cursor version and yield its Teardown successor.

There is intentionally no successor eliminator for Teardown and no
verb-changing edge within one acquisition invocation.
-}
withTeardownLifecycleCursor ::
    LifecycleCursor scope planId frame brokerGeneration verb ExecutePhase ->
    (LifecycleCursor scope planId frame brokerGeneration verb TeardownPhase -> IO result) ->
    IO (Either LifecycleError result)
withTeardownLifecycleCursor cursor use =
    withLifecycleCursorSuccessor cursor Teardown use

{- | Atomically reserve one command invocation from an exact, still-current
frame cursor.

The 'CommandReservation' argument is deliberately type-sealed at this exposed
module boundary: its type and sole producer remain package-private in
"HostBootstrap.Authority.Kernel".  The lifecycle authority facade can therefore
join its plan, root, frame, and context checks before entering this narrow
bridge, while public callers cannot manufacture the stable reservation
members.

One protected entry revalidates the live mode, bound lease, and canonical
snapshot retained by the acquisition opener; proves that the journal is the
cursor's exact source; rereads the exact current cursor key, version, bytes,
binding, verb, and phase; and only then consumes the one-use reservation against
its caller's independently verified installed identity. A stale cursor or any
live-evidence drift therefore returns before the invocation record can be written.
-}
reserveCurrentLifecycleCommandKernel ::
    forall projectId scope planId frame brokerGeneration verb phase.
    InstalledProjectIdentity projectId ->
    AcquisitionJournal scope planId brokerGeneration ->
    LifecycleCursor scope planId frame brokerGeneration verb phase ->
    CommandReservation scope planId frame brokerGeneration verb phase ->
    IO
        ( Either
            AuthorityError
            (CommandAuthority scope planId frame brokerGeneration verb phase)
        )
reserveCurrentLifecycleCommandKernel
    project
    journal@(AcquisitionJournal store validateLive _ _ _ _)
    cursor
    reservation = do
        entered <-
            withProtectedEntry store $ \session -> do
                outcome <- reserveInEntry session
                pure (Right outcome)
        pure $ case entered of
            Left failure -> Left (AuthorityStoreFailure failure)
            Right outcome -> outcome
      where
        reserveInEntry ::
            forall session.
            ProtectedSession session ->
            IO
                ( Either
                    AuthorityError
                    (CommandAuthority scope planId frame brokerGeneration verb phase)
                )
        reserveInEntry session = do
            live <- validateLive session
            case live of
                Left failure -> pure (Left (sessionAuthorityFailure failure))
                Right () -> case validateJournalCursorSource journal cursor of
                    Left failure -> pure (Left (sessionAuthorityFailure failure))
                    Right () -> do
                        source <- requireExactCursorSource session (cursorBinding cursor)
                        case source of
                            Left failure -> pure (Left (sessionAuthorityFailure failure))
                            Right () -> do
                                current <- requireExactCurrentLifecycleCursor session cursor
                                case current of
                                    Left failure -> pure (Left (sessionAuthorityFailure failure))
                                    Right () ->
                                        reserveCommandInvocationKernel
                                            session
                                            project
                                            reservation
                                            (pure . Right)

cursorBinding ::
    LifecycleCursor scope planId frame brokerGeneration verb phase ->
    LifecycleCursorBinding
cursorBinding (LifecycleCursor _ _ _ _ binding _ _ _) = binding

validateJournalCursorSource ::
    AcquisitionJournal scope planId brokerGeneration ->
    LifecycleCursor scope planId frame brokerGeneration verb phase ->
    Either SessionError ()
validateJournalCursorSource
    (AcquisitionJournal journalStore _ sourceKey sourceVersion sourceBinding sourcePhase)
    (LifecycleCursor cursorStore cursorKey _ retainedBytes binding verb phase _) = do
        requireCursorBindingText
            "protected store"
            (protectedStoreIdentityText (protectedStoreIdentity journalStore))
            (protectedStoreIdentityText (protectedStoreIdentity cursorStore))
        requireCursorBindingText
            "source acquisition key"
            (recordKeyText sourceKey)
            (recordKeyText (cursorBindingAcquisitionKey binding))
        requireCursorBindingWord
            "source acquisition version"
            (recordVersionWord sourceVersion)
            (cursorBindingAcquisitionVersion binding)
        requireCursorBindingBytes
            "source acquisition bytes"
            (encodeAcquisitionRecord sourceBinding sourcePhase)
            (cursorBindingAcquisitionBytes binding)
        requireCursorBindingText
            "source protected store"
            (acquisitionBindingStore sourceBinding)
            (protectedStoreIdentityText (protectedStoreIdentity journalStore))
        requireCursorBindingText
            "cursor verb"
            (cursorBindingVerb binding)
            (projectVerbName verb)
        expectedKey <- lifecycleCursorKey binding
        requireCursorBindingText
            "cursor key"
            (recordKeyText expectedKey)
            (recordKeyText cursorKey)
        requireCursorBindingBytes
            "retained cursor bytes"
            (encodeLifecycleCursorRecord binding phase)
            retainedBytes

requireExactCurrentLifecycleCursor ::
    ProtectedSession session ->
    LifecycleCursor scope planId frame brokerGeneration verb phase ->
    IO (Either SessionError ())
requireExactCurrentLifecycleCursor
    session
    (LifecycleCursor _ key retainedVersion retainedBytes retainedBinding retainedVerb retainedPhase _) = do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Left failure -> Left (SessionStoreFailure failure)
            Right Nothing ->
                Left
                    ( SessionCursorBindingMismatch
                        "cursor row"
                        (recordKeyText key)
                        "absent"
                    )
            Right (Just record)
                | protectedRecordVersion record /= retainedVersion ->
                    Left
                        ( SessionStaleCursorVersion
                            (recordVersionWord retainedVersion)
                            (recordVersionWord (protectedRecordVersion record))
                        )
                | protectedRecordBytes record /= retainedBytes ->
                    Left
                        ( SessionCursorBindingMismatch
                            "cursor row bytes"
                            "exact retained bytes"
                            "different bytes"
                        )
                | otherwise ->
                    case decodeLifecycleCursorRecord (protectedRecordBytes record) of
                        Nothing -> Left (SessionRecordCorrupt "lifecycle cursor")
                        Just (recordedBinding, SomeLifecyclePhase recordedPhase)
                            | protectedRecordBytes record
                                /= encodeLifecycleCursorRecord recordedBinding recordedPhase ->
                                Left (SessionRecordCorrupt "lifecycle cursor")
                            | recordedBinding /= retainedBinding ->
                                Left
                                    ( SessionCursorBindingMismatch
                                        "durable binding"
                                        "exact acquisition and frame binding"
                                        "different binding"
                                    )
                            | cursorBindingVerb recordedBinding
                                /= projectVerbName retainedVerb ->
                                Left
                                    ( SessionCursorVerbMismatch
                                        (cursorBindingVerb recordedBinding)
                                        (projectVerbName retainedVerb)
                                    )
                            | lifecyclePhaseName recordedPhase
                                /= lifecyclePhaseName retainedPhase ->
                                Left
                                    ( SessionCursorPhaseMismatch
                                        (lifecyclePhaseName recordedPhase)
                                        (lifecyclePhaseName retainedPhase)
                                    )
                            | otherwise -> Right ()

requireCursorBindingText :: Text -> Text -> Text -> Either SessionError ()
requireCursorBindingText field expected observed
    | expected == observed = Right ()
    | otherwise = Left (SessionCursorBindingMismatch field expected observed)

requireCursorBindingWord :: Text -> Word64 -> Word64 -> Either SessionError ()
requireCursorBindingWord field expected observed =
    requireCursorBindingText field (showWord expected) (showWord observed)

requireCursorBindingBytes :: Text -> ByteString -> ByteString -> Either SessionError ()
requireCursorBindingBytes field expected observed
    | expected == observed = Right ()
    | otherwise =
        Left
            ( SessionCursorBindingMismatch
                field
                "exact canonical bytes"
                "different bytes"
            )

sessionAuthorityFailure :: SessionError -> AuthorityError
sessionAuthorityFailure failure = case failure of
    SessionAuthorityFailure authorityFailure -> authorityFailure
    SessionStoreFailure storeFailure -> AuthorityStoreFailure storeFailure
    _ -> AuthorityMalformedBinding (Text.pack (sessionErrorMessage failure))

withLifecycleCursorSuccessor ::
    LifecycleCursor scope planId frame brokerGeneration verb from ->
    LifecyclePhase to ->
    (LifecycleCursor scope planId frame brokerGeneration verb to -> IO result) ->
    IO (Either LifecycleError result)
withLifecycleCursorSuccessor
    cursor@(LifecycleCursor store _ _ _ _ _ _ _)
    successorPhase
    use = do
        advanced <-
            inLifecycleCursorEntry store $ \session ->
                advanceLifecycleCursorInEntry session cursor successorPhase
        case advanced of
            Left failure -> pure (Left failure)
            Right successor -> Right <$> use successor

inLifecycleCursorEntry ::
    ProtectedStore ->
    (forall session. ProtectedSession session -> IO (Either SessionError result)) ->
    IO (Either SessionError result)
inLifecycleCursorEntry store action = do
    entered <- withProtectedEntry store (fmap Right . action)
    pure $ case entered of
        Left failure -> Left (SessionStoreFailure failure)
        Right result -> result

openLifecycleCursorInEntry ::
    ProtectedSession session ->
    AcquisitionJournal scope planId brokerGeneration ->
    ProjectFrame scope specDigest planId configId frame ->
    ProjectVerb verb ->
    LifecyclePhase phase ->
    IO (Either SessionError (LifecycleCursor scope planId frame brokerGeneration verb phase))
openLifecycleCursorInEntry
    session
    journal
    frame
    verb
    requestedPhase = do
        opened <-
            openCurrentLifecycleCursorInEntry
                session
                (Just (lifecyclePhaseName requestedPhase))
                journal
                frame
                verb
        pure $ case opened of
            Left failure -> Left failure
            Right
                ( SomeLifecycleCursor
                        recordedPhase
                        (LifecycleCursor store key version bytes binding recordedVerb _ validateLive)
                    )
                    | lifecyclePhaseName recordedPhase
                        /= lifecyclePhaseName requestedPhase ->
                        Left
                            ( SessionCursorPhaseMismatch
                                (lifecyclePhaseName recordedPhase)
                                (lifecyclePhaseName requestedPhase)
                            )
                    | otherwise ->
                        Right
                            ( LifecycleCursor
                                store
                                key
                                version
                                bytes
                                binding
                                recordedVerb
                                requestedPhase
                                validateLive
                            )

openCurrentLifecycleCursorInEntry ::
    ProtectedSession session ->
    Maybe Text ->
    AcquisitionJournal scope planId brokerGeneration ->
    ProjectFrame scope specDigest planId configId frame ->
    ProjectVerb verb ->
    IO
        ( Either
            SessionError
            (SomeLifecycleCursor scope planId frame brokerGeneration verb)
        )
openCurrentLifecycleCursorInEntry
    session
    expectedPhase
    (AcquisitionJournal store validateLive sourceKey sourceVersion sourceBinding sourcePhase)
    frame
    verb
        | projectVerbName verb /= acquisitionBindingRootVerb sourceBinding =
            pure
                ( Left
                    ( SessionCursorVerbMismatch
                        (acquisitionBindingRootVerb sourceBinding)
                        (projectVerbName verb)
                    )
                )
        | otherwise = do
            let binding = lifecycleCursorBinding sourceKey sourceVersion sourceBinding sourcePhase frame
            source <- requireExactCursorSource session binding
            case source of
                Left failure -> pure (Left failure)
                Right () -> case lifecycleCursorKey binding of
                    Left failure -> pure (Left failure)
                    Right cursorKey -> do
                        observed <- readProtectedRecord session cursorKey
                        case observed of
                            Left failure -> pure (Left (SessionStoreFailure failure))
                            Right Nothing
                                | Just requested <- expectedPhase
                                , requested /= lifecyclePhaseName sourcePhase ->
                                    pure
                                        ( Left
                                            ( SessionCursorPhaseMismatch
                                                (lifecyclePhaseName sourcePhase)
                                                requested
                                            )
                                        )
                                | otherwise -> do
                                    let desiredBytes =
                                            encodeLifecycleCursorRecord binding sourcePhase
                                    written <-
                                        compareAndSwapProtectedRecord
                                            session
                                            cursorKey
                                            ExpectAbsent
                                            desiredBytes
                                    case written of
                                        Left failure -> pure (Left (SessionStoreFailure failure))
                                        Right version -> do
                                            verified <-
                                                verifyLifecycleCursorWrite
                                                    session
                                                    cursorKey
                                                    version
                                                    desiredBytes
                                            pure
                                                ( ( \record ->
                                                        SomeLifecycleCursor
                                                            sourcePhase
                                                            ( LifecycleCursor
                                                                store
                                                                cursorKey
                                                                (protectedRecordVersion record)
                                                                (protectedRecordBytes record)
                                                                binding
                                                                verb
                                                                sourcePhase
                                                                validateLive
                                                            )
                                                  )
                                                    <$> verified
                                                )
                            Right (Just record) ->
                                resumeCurrentLifecycleCursor
                                    store
                                    cursorKey
                                    record
                                    binding
                                    verb
                                    validateLive

resumeCurrentLifecycleCursor ::
    ProtectedStore ->
    RecordKey ->
    ProtectedRecord ->
    LifecycleCursorBinding ->
    ProjectVerb verb ->
    (forall session. ProtectedSession session -> IO (Either SessionError ())) ->
    IO
        ( Either
            SessionError
            (SomeLifecycleCursor scope planId frame brokerGeneration verb)
        )
resumeCurrentLifecycleCursor store key record expected verb validateLive =
    pure $ case decodeLifecycleCursorRecord (protectedRecordBytes record) of
        Nothing -> Left (SessionRecordCorrupt "lifecycle cursor")
        Just (recorded, SomeLifecyclePhase recordedPhase)
            | protectedRecordBytes record
                /= encodeLifecycleCursorRecord recorded recordedPhase ->
                Left (SessionRecordCorrupt "lifecycle cursor")
            | recorded /= expected ->
                Left
                    ( SessionCursorBindingMismatch
                        "durable binding"
                        "exact acquisition and frame binding"
                        "different binding"
                    )
            | otherwise ->
                Right
                    ( SomeLifecycleCursor
                        recordedPhase
                        ( LifecycleCursor
                            store
                            key
                            (protectedRecordVersion record)
                            (protectedRecordBytes record)
                            recorded
                            verb
                            recordedPhase
                            validateLive
                        )
                    )

lifecycleCursorBinding ::
    RecordKey ->
    RecordVersion ->
    AcquisitionBindingCoordinates ->
    LifecyclePhase phase ->
    ProjectFrame scope specDigest planId configId frame ->
    LifecycleCursorBinding
lifecycleCursorBinding sourceKey sourceVersion sourceBinding sourcePhase frame =
    LifecycleCursorBinding
        { cursorBindingAcquisitionKey = sourceKey
        , cursorBindingAcquisitionVersion = recordVersionWord sourceVersion
        , cursorBindingAcquisitionBytes = encodeAcquisitionRecord sourceBinding sourcePhase
        , cursorBindingFrame = projectFrameId frame
        , cursorBindingVerb = acquisitionBindingRootVerb sourceBinding
        }

maxLifecycleCursorFrameBytes :: Int
maxLifecycleCursorFrameBytes = 4096

maxLifecycleCursorPayloadBytes :: Int
maxLifecycleCursorPayloadBytes = 65536

validateLifecycleCursorRequest ::
    AcquisitionJournal scope planId brokerGeneration ->
    ProjectFrame scope specDigest planId configId frame ->
    ProjectVerb verb ->
    Either SessionError ()
validateLifecycleCursorRequest
    (AcquisitionJournal _ _ sourceKey sourceVersion sourceBinding sourcePhase)
    frame
    verb
        | projectVerbName verb /= acquisitionBindingRootVerb sourceBinding =
            Left
                ( SessionCursorVerbMismatch
                    (acquisitionBindingRootVerb sourceBinding)
                    (projectVerbName verb)
                )
        | Text.null frameName = Left (SessionCursorBindingInvalid "frame")
        | ByteString.length frameBytes > maxLifecycleCursorFrameBytes =
            Left (SessionCursorBindingInvalid "frame length")
        | maximum (map ByteString.length phasePayloads)
            > maxLifecycleCursorPayloadBytes =
            Left (SessionCursorBindingInvalid "payload length")
        | otherwise = () <$ lifecycleCursorKey binding
      where
        binding = lifecycleCursorBinding sourceKey sourceVersion sourceBinding sourcePhase frame
        frameName = cursorBindingFrame binding
        frameBytes = TextEncoding.encodeUtf8 frameName
        phasePayloads =
            [ encodeLifecycleCursorRecord binding Prepare
            , encodeLifecycleCursorRecord binding Execute
            , encodeLifecycleCursorRecord binding Teardown
            ]

advanceLifecycleCursorInEntry ::
    ProtectedSession session ->
    LifecycleCursor scope planId frame brokerGeneration verb from ->
    LifecyclePhase to ->
    IO (Either SessionError (LifecycleCursor scope planId frame brokerGeneration verb to))
advanceLifecycleCursorInEntry
    session
    (LifecycleCursor store key retainedVersion retainedBytes binding verb retainedPhase validateLive)
    successorPhase = do
        source <- requireExactCursorSource session binding
        case source of
            Left failure -> pure (Left failure)
            Right () -> do
                observed <- readProtectedRecord session key
                case observed of
                    Left failure -> pure (Left (SessionStoreFailure failure))
                    Right Nothing ->
                        pure
                            ( Left
                                ( SessionCursorBindingMismatch
                                    "cursor row"
                                    (recordKeyText key)
                                    "absent"
                                )
                            )
                    Right (Just record)
                        | protectedRecordVersion record /= retainedVersion ->
                            pure
                                ( Left
                                    ( SessionStaleCursorVersion
                                        (recordVersionWord retainedVersion)
                                        (recordVersionWord (protectedRecordVersion record))
                                    )
                                )
                        | protectedRecordBytes record /= retainedBytes ->
                            pure
                                ( Left
                                    ( SessionCursorBindingMismatch
                                        "cursor row bytes"
                                        "exact retained bytes"
                                        "different bytes"
                                    )
                                )
                        | otherwise ->
                            case decodeLifecycleCursorRecord (protectedRecordBytes record) of
                                Nothing -> pure (Left (SessionRecordCorrupt "lifecycle cursor"))
                                Just (recorded, SomeLifecyclePhase recordedPhase)
                                    | protectedRecordBytes record
                                        /= encodeLifecycleCursorRecord recorded recordedPhase ->
                                        pure (Left (SessionRecordCorrupt "lifecycle cursor"))
                                    | recorded /= binding ->
                                        pure
                                            ( Left
                                                ( SessionCursorBindingMismatch
                                                    "durable binding"
                                                    "exact acquisition and frame binding"
                                                    "different binding"
                                                )
                                            )
                                    | lifecyclePhaseName recordedPhase
                                        /= lifecyclePhaseName retainedPhase ->
                                        pure
                                            ( Left
                                                ( SessionCursorPhaseMismatch
                                                    (lifecyclePhaseName recordedPhase)
                                                    (lifecyclePhaseName retainedPhase)
                                                )
                                            )
                                    | otherwise -> do
                                        let desiredBytes =
                                                encodeLifecycleCursorRecord binding successorPhase
                                        written <-
                                            compareAndSwapProtectedRecord
                                                session
                                                key
                                                (ExpectVersion retainedVersion)
                                                desiredBytes
                                        case written of
                                            Left failure -> pure (Left (SessionStoreFailure failure))
                                            Right version -> do
                                                verified <-
                                                    verifyLifecycleCursorWrite
                                                        session
                                                        key
                                                        version
                                                        desiredBytes
                                                pure
                                                    ( ( \successorRecord ->
                                                            LifecycleCursor
                                                                store
                                                                key
                                                                (protectedRecordVersion successorRecord)
                                                                (protectedRecordBytes successorRecord)
                                                                binding
                                                                verb
                                                                successorPhase
                                                                validateLive
                                                      )
                                                        <$> verified
                                                    )

verifyLifecycleCursorWrite ::
    ProtectedSession session ->
    RecordKey ->
    RecordVersion ->
    ByteString ->
    IO (Either SessionError ProtectedRecord)
verifyLifecycleCursorWrite session key expectedVersion expectedBytes = do
    observed <- readProtectedRecord session key
    pure $ case observed of
        Left failure -> Left (SessionStoreFailure failure)
        Right Nothing ->
            Left
                ( SessionCursorBindingMismatch
                    "cursor write readback"
                    (recordKeyText key)
                    "absent"
                )
        Right (Just record)
            | protectedRecordVersion record /= expectedVersion ->
                Left
                    ( SessionStaleCursorVersion
                        (recordVersionWord expectedVersion)
                        (recordVersionWord (protectedRecordVersion record))
                    )
            | protectedRecordBytes record /= expectedBytes ->
                Left
                    ( SessionCursorBindingMismatch
                        "cursor write readback bytes"
                        "exact canonical successor bytes"
                        "different bytes"
                    )
            | otherwise -> Right record

requireExactCursorSource ::
    ProtectedSession session ->
    LifecycleCursorBinding ->
    IO (Either SessionError ())
requireExactCursorSource session binding = do
    observed <- readProtectedRecord session (cursorBindingAcquisitionKey binding)
    pure $ case observed of
        Left failure -> Left (SessionStoreFailure failure)
        Right Nothing ->
            Left
                ( SessionCursorBindingMismatch
                    "source acquisition record"
                    (recordKeyText (cursorBindingAcquisitionKey binding))
                    "absent"
                )
        Right (Just record)
            | recordVersionWord (protectedRecordVersion record)
                /= cursorBindingAcquisitionVersion binding ->
                Left
                    ( SessionCursorBindingMismatch
                        "source acquisition version"
                        (showWord (cursorBindingAcquisitionVersion binding))
                        (showWord (recordVersionWord (protectedRecordVersion record)))
                    )
            | protectedRecordBytes record /= cursorBindingAcquisitionBytes binding ->
                Left
                    ( SessionCursorBindingMismatch
                        "source acquisition bytes"
                        "exact canonical bytes"
                        "different bytes"
                    )
            | not (canonicalAcquisitionRecord (protectedRecordBytes record)) ->
                Left (SessionRecordCorrupt "source acquisition journal")
            | otherwise -> Right ()

canonicalAcquisitionRecord :: ByteString -> Bool
canonicalAcquisitionRecord raw = case decodeAcquisitionRecord raw of
    Just (binding, SomeLifecyclePhase phase) -> raw == encodeAcquisitionRecord binding phase
    Nothing -> False

lifecycleCursorSchema :: Text
lifecycleCursorSchema = "lifecycle-cursor-v1"

lifecycleCursorKey :: LifecycleCursorBinding -> Either SessionError RecordKey
lifecycleCursorKey binding =
    keyFor
        ( "cursor."
            <> sha256Hex
                ( encodeLengthFramed
                    [ TextEncoding.encodeUtf8 "lifecycle-cursor-key-v1"
                    , TextEncoding.encodeUtf8
                        (recordKeyText (cursorBindingAcquisitionKey binding))
                    , TextEncoding.encodeUtf8 (cursorBindingFrame binding)
                    ]
                )
        )

encodeLifecycleCursorRecord ::
    LifecycleCursorBinding ->
    LifecyclePhase phase ->
    ByteString
encodeLifecycleCursorRecord binding phase =
    encodeLengthFramed
        [ TextEncoding.encodeUtf8 lifecycleCursorSchema
        , TextEncoding.encodeUtf8
            (recordKeyText (cursorBindingAcquisitionKey binding))
        , TextEncoding.encodeUtf8
            (showWord (cursorBindingAcquisitionVersion binding))
        , cursorBindingAcquisitionBytes binding
        , TextEncoding.encodeUtf8 (cursorBindingFrame binding)
        , TextEncoding.encodeUtf8 (cursorBindingVerb binding)
        , TextEncoding.encodeUtf8 (lifecyclePhaseName phase)
        ]

decodeLifecycleCursorRecord ::
    ByteString ->
    Maybe (LifecycleCursorBinding, SomeLifecyclePhase)
decodeLifecycleCursorRecord raw
    | ByteString.length raw > maxLifecycleCursorPayloadBytes = Nothing
    | otherwise = do
        fields <- decodeLengthFramedExactly 7 raw
        case fields of
            [schemaRaw, sourceKeyRaw, sourceVersionRaw, sourceBytes, frameRaw, verbRaw, phaseRaw] -> do
                schema <- decodeCursorText schemaRaw
                if schema /= lifecycleCursorSchema
                    then Nothing
                    else do
                        sourceKeyText <- decodeCursorText sourceKeyRaw
                        sourceKey <- either (const Nothing) Just (mkRecordKey sourceKeyText)
                        sourceVersionText <- decodeCursorText sourceVersionRaw
                        sourceVersionWord <- readPositiveWord sourceVersionText
                        frame <- decodeCursorText frameRaw
                        verb <- decodeCursorText verbRaw
                        phaseText <- decodeCursorText phaseRaw
                        phase <- parseAcquisitionPhase phaseText
                        let binding =
                                LifecycleCursorBinding
                                    { cursorBindingAcquisitionKey = sourceKey
                                    , cursorBindingAcquisitionVersion = sourceVersionWord
                                    , cursorBindingAcquisitionBytes = sourceBytes
                                    , cursorBindingFrame = frame
                                    , cursorBindingVerb = verb
                                    }
                        if validLifecycleCursorBinding binding
                            then Just (binding, phase)
                            else Nothing
            _ -> Nothing

validLifecycleCursorBinding :: LifecycleCursorBinding -> Bool
validLifecycleCursorBinding binding =
    not (Text.null (cursorBindingFrame binding))
        && ByteString.length (TextEncoding.encodeUtf8 (cursorBindingFrame binding))
            <= maxLifecycleCursorFrameBytes
        && ByteString.length (cursorBindingAcquisitionBytes binding)
            <= maxLifecycleCursorPayloadBytes
        && isAcquisitionRootVerb (cursorBindingVerb binding)
        && case decodeAcquisitionRecord (cursorBindingAcquisitionBytes binding) of
            Just (sourceBinding, SomeLifecyclePhase sourcePhase) ->
                cursorBindingAcquisitionBytes binding
                    == encodeAcquisitionRecord sourceBinding sourcePhase
                    && cursorBindingVerb binding == acquisitionBindingRootVerb sourceBinding
            Nothing -> False

encodeLengthFramed :: [ByteString] -> ByteString
encodeLengthFramed =
    ByteString.concat
        . map
            ( \field ->
                ByteStringChar8.pack (show (ByteString.length field))
                    <> ":"
                    <> field
            )

decodeLengthFramedExactly :: Int -> ByteString -> Maybe [ByteString]
decodeLengthFramedExactly expected raw = go expected raw []
  where
    go remaining rest fields
        | remaining == 0 =
            if ByteString.null rest then Just (reverse fields) else Nothing
        | ByteString.null rest = Nothing
        | otherwise = do
            let (lengthRaw, separatorAndRest) = ByteStringChar8.break (== ':') rest
            if ByteString.null lengthRaw
                || ByteString.null separatorAndRest
                || not (ByteString.all isAsciiDigit lengthRaw)
                then Nothing
                else do
                    fieldLength <- parseFieldLength lengthRaw
                    let afterSeparator = ByteString.drop 1 separatorAndRest
                    if ByteString.length afterSeparator < fieldLength
                        then Nothing
                        else do
                            let (field, trailing) =
                                    ByteString.splitAt fieldLength afterSeparator
                            go (remaining - 1) trailing (field : fields)
    isAsciiDigit byte = byte >= 48 && byte <= 57
    parseFieldLength bytes = case ByteStringChar8.readInteger bytes of
        Just (value, trailing)
            | ByteString.null trailing
                && value >= 0
                && value <= toInteger (maxBound :: Int) ->
                Just (fromInteger value)
        _ -> Nothing

decodeCursorText :: ByteString -> Maybe Text
decodeCursorText raw = either (const Nothing) Just (TextEncoding.decodeUtf8' raw)

{- | Open (or resume) the plan's project journal, returning the permit for its
current version. Idempotent: an already-open journal is observed, not
republished, so a re-invocation after a crash does not reset the version other
holders are contending on.
-}
openProjectJournal ::
    ProtectedSession session ->
    -- | plan digest
    Text ->
    IO (Either SessionError (ProjectPermit scope planId))
openProjectJournal session planDigest =
    case projectKey planDigest of
        Left failure -> pure (Left failure)
        Right key -> do
            coordinator <- ensureCoordinator session planDigest
            case coordinator of
                Left failure -> pure (Left failure)
                Right permit -> do
                    observed <- readTransactionRecord session key
                    case observed of
                        Left failure -> pure (Left (transactionFailure failure))
                        Right (Just record) -> case decodeJournalState (transactionRecordPayload record) of
                            Just OpenProject -> pure (Right (ProjectPermit planDigest permit))
                            -- A closing or closed project accepts no new work:
                            -- the distinction matters to recovery, not to this
                            -- opener.
                            Just (ClosingProject _) -> pure (Left (SessionProjectClosing planDigest))
                            Just ClosedProject -> pure (Left (SessionProjectClosed planDigest))
                            Nothing -> pure (Left (SessionRecordCorrupt "project journal"))
                        Right Nothing -> do
                            advanced <-
                                runTransaction
                                    session
                                    planDigest
                                    permit
                                    TxnOpenProject
                                    [projectTransactionTarget key Nothing (encodeJournalState OpenProject)]
                            pure (ProjectPermit planDigest <$> advanced)

-- | Read the journal state without advancing it.
readProjectJournalState ::
    ProtectedSession session ->
    Text ->
    IO (Either SessionError ProjectJournalState)
readProjectJournalState session planDigest =
    case projectKey planDigest of
        Left failure -> pure (Left failure)
        Right key -> do
            coordinator <- ensureCoordinator session planDigest
            case coordinator of
                Left failure -> pure (Left failure)
                Right _ -> do
                    observed <- readTransactionRecord session key
                    pure $ case observed of
                        Left failure -> Left (transactionFailure failure)
                        Right Nothing -> Left (SessionProjectMissing planDigest)
                        Right (Just record) ->
                            maybe
                                (Left (SessionRecordCorrupt "project journal"))
                                Right
                                (decodeJournalState (transactionRecordPayload record))

{- | Revalidate an Open-state permit before mutating any operation or session
record.

The protected entry excludes other store holders for the lifetime of the
caller, so this read establishes that the later operation-record write is not
being driven by an already-consumed or Closing permit. In particular, a stale
prepare returns before 'recordDurableUnknown' can change the operation phase.
-}
withCurrentOpenPermit ::
    ProtectedSession session ->
    Text ->
    TransactionPermit ->
    IO (Either SessionError result) ->
    IO (Either SessionError result)
withCurrentOpenPermit session planDigest presented action =
    case projectKey planDigest of
        Left failure -> pure (Left failure)
        Right key -> do
            coordinator <- ensureCoordinator session planDigest
            case coordinator of
                Left failure -> pure (Left failure)
                Right live -> do
                    observed <- readTransactionRecord session key
                    case observed of
                        Left failure -> pure (Left (transactionFailure failure))
                        Right Nothing -> pure (Left (SessionProjectMissing planDigest))
                        Right (Just record) ->
                            case decodeJournalState (transactionRecordPayload record) of
                                Nothing -> pure (Left (SessionRecordCorrupt "project journal"))
                                Just ClosedProject -> pure (Left (SessionProjectClosed planDigest))
                                Just (ClosingProject _) -> pure (Left (SessionProjectClosing planDigest))
                                Just OpenProject
                                    | transactionPermitVersion live /= transactionPermitVersion presented ->
                                        pure
                                            ( Left
                                                ( SessionStaleProjectPermit
                                                    (transactionPermitVersion presented)
                                                )
                                            )
                                    | otherwise -> action

encodeJournalState :: ProjectJournalState -> ByteString
encodeJournalState state = case state of
    OpenProject -> encodeFields ["open"]
    ClosingProject epoch -> encodeFields ["closing", Text.pack (show epoch)]
    ClosedProject -> encodeFields ["closed"]

decodeJournalState :: ByteString -> Maybe ProjectJournalState
decodeJournalState raw = case decodeFields raw of
    ["open"] -> Just OpenProject
    ["closed"] -> Just ClosedProject
    ["closing", epoch] -> do
        value <- readWord epoch
        if value == 0 then Nothing else Just (ClosingProject value)
    _ -> Nothing

{- | Move the project journal from Open to a fresh Closing epoch, against the
caller's exact permit version.

Session opening advances that same record, so a close and a concurrent
session-open contend on one version and exactly one wins. That is what makes
"a prepare cannot slip in after close was authorized" a compare-and-swap result
rather than an ordering hope.
-}
beginClosingProject ::
    ProtectedSession session ->
    -- | plan digest
    Text ->
    -- | the closing epoch; must be positive
    Word64 ->
    ProjectPermit scope planId ->
    IO (Either SessionError (ClosingProjectPermit scope planId))
beginClosingProject session planDigest epoch (ProjectPermit _ presented)
    | epoch == 0 = pure (Left (SessionRecordCorrupt "closing epoch must be positive"))
    | otherwise = case projectKey planDigest of
        Left failure -> pure (Left failure)
        Right key -> do
            coordinator <- ensureCoordinator session planDigest
            case coordinator of
                Left failure -> pure (Left failure)
                Right live -> do
                    observed <- readTransactionRecord session key
                    case observed of
                        Left failure -> pure (Left (transactionFailure failure))
                        Right Nothing -> pure (Left (SessionProjectMissing planDigest))
                        Right (Just record) -> case decodeJournalState (transactionRecordPayload record) of
                            Nothing -> pure (Left (SessionRecordCorrupt "project journal"))
                            Just ClosedProject -> pure (Left (SessionProjectClosed planDigest))
                            -- Resuming the same persisted Closing epoch is
                            -- idempotent; a different one is a second close.
                            Just (ClosingProject persisted)
                                | persisted == epoch -> pure (Right (ClosingProjectPermit live))
                                | otherwise -> pure (Left (SessionProjectClosing planDigest))
                            Just OpenProject
                                | transactionPermitVersion live /= transactionPermitVersion presented ->
                                    pure (Left (SessionStaleProjectPermit (transactionPermitVersion presented)))
                                | otherwise -> do
                                    advanced <-
                                        runTransaction
                                            session
                                            planDigest
                                            presented
                                            TxnBeginProjectClose
                                            [ projectTransactionTarget
                                                key
                                                (Just record)
                                                (encodeJournalState (ClosingProject epoch))
                                            ]
                                    pure (ClosingProjectPermit <$> advanced)

{- | The checked Closing journal for one plan inside its current protected
entry. Even a second entry for the same store must read its own proof.
-}
type role VerifiedClosingProject nominal nominal nominal

data VerifiedClosingProject session scope planId = VerifiedClosingProject Text Word64

{- | The Harness owner's opening transition locks the exact journal and its invocation
row in one coordinator entry. The caller supplies the verified initial invocation
row and the package-private Mode capability.
-}
beginClosingAfterSessionsKernel ::
    AcquisitionJournalAdmission ->
    ProtectedSession session ->
    VerifiedAllSessionsClosed scope planId ->
    RecordKey ->
    Maybe ProtectedRecord ->
    IO (Either SessionError (VerifiedClosingProject session scope planId))
beginClosingAfterSessionsKernel admission session proof invocation initial =
    consumeAcquisitionJournalAdmissionKernel admission `seq` do
        fresh <- verifyAllSessionsClosed session plan
        case fresh of
            Left failure -> pure (Left failure)
            Right current
                | allSessionsClosedCount current /= allSessionsClosedCount proof ->
                    pure (Left (SessionRecordCorrupt "the closed session set changed before project closing"))
                | otherwise -> begin
  where
    plan = allSessionsClosedPlanDigest proof
    begin = case projectKey plan of
        Left failure -> pure (Left failure)
        Right key -> do
            coordinated <- ensureCoordinator session plan
            case coordinated of
                Left failure -> pure (Left failure)
                Right permit -> do
                    observed <- readTransactionRecord session key
                    case observed of
                        Left failure -> pure (Left (transactionFailure failure))
                        Right Nothing -> pure (Left (SessionProjectMissing plan))
                        Right (Just row) -> case decodeJournalState (transactionRecordPayload row) of
                            Just OpenProject -> do
                                let epoch = transactionPermitVersion permit
                                    journal = projectTransactionTarget key (Just row) (encodeJournalState (ClosingProject epoch))
                                    disposition = harnessInvocationClosingTarget invocation initial epoch
                                result <- runTransaction session plan permit TxnBeginHarnessClose [journal, disposition]
                                pure (VerifiedClosingProject plan epoch <$ result)
                            Just (ClosingProject _) -> pure (Left (SessionProjectClosing plan))
                            Just ClosedProject -> pure (Left (SessionProjectClosed plan))
                            Nothing -> pure (Left (SessionRecordCorrupt "project journal"))

verifyClosingProjectEpochKernel ::
    ProtectedSession session ->
    Text ->
    VerifiedClosingProject session scope planId ->
    IO (Either SessionError Word64)
verifyClosingProjectEpochKernel session expectedPlan (VerifiedClosingProject plan epoch)
    | expectedPlan /= plan = pure (Left (SessionRecoveryPlanMismatch expectedPlan plan))
    | otherwise = do
        observed <- readClosingProjectEpoch session plan
        pure $ do
            current <- observed
            if current == epoch
                then Right epoch
                else Left (SessionProjectClosing plan)

readClosingProjectEpoch :: ProtectedSession session -> Text -> IO (Either SessionError Word64)
readClosingProjectEpoch session plan = case projectKey plan of
    Left failure -> pure (Left failure)
    Right key -> do
        observed <- readTransactionRecord session key
        pure $ case observed of
            Left failure -> Left (transactionFailure failure)
            Right Nothing -> Left (SessionProjectMissing plan)
            Right (Just record) -> case decodeJournalState (transactionRecordPayload record) of
                Just (ClosingProject epoch) -> Right epoch
                Just ClosedProject -> Left (SessionProjectClosed plan)
                Just OpenProject -> Left (SessionRecordCorrupt "project is not closing")
                Nothing -> Left (SessionRecordCorrupt "project journal")

{- | Record the terminal @ClosedProject@ state, only from the exact Closing
epoch that authorized it. An Open journal cannot jump straight to Closed.
-}
recordClosedProject ::
    ProtectedSession session ->
    Text ->
    -- | the closing epoch recorded by 'beginClosingProject'
    Word64 ->
    ClosingProjectPermit scope planId ->
    IO (Either SessionError (ClosedProjectPermit scope planId))
recordClosedProject session planDigest epoch (ClosingProjectPermit presented) =
    case projectKey planDigest of
        Left failure -> pure (Left failure)
        Right key -> do
            coordinator <- ensureCoordinator session planDigest
            case coordinator of
                Left failure -> pure (Left failure)
                Right live -> do
                    observed <- readTransactionRecord session key
                    case observed of
                        Left failure -> pure (Left (transactionFailure failure))
                        Right Nothing -> pure (Left (SessionProjectMissing planDigest))
                        Right (Just record) -> case decodeJournalState (transactionRecordPayload record) of
                            Nothing -> pure (Left (SessionRecordCorrupt "project journal"))
                            Just ClosedProject -> pure (Right (ClosedProjectPermit live))
                            Just OpenProject -> pure (Left (SessionRecordCorrupt "project is not closing"))
                            Just (ClosingProject persisted)
                                | persisted /= epoch -> pure (Left (SessionProjectClosing planDigest))
                                | transactionPermitVersion live /= transactionPermitVersion presented ->
                                    pure (Left (SessionStaleProjectPermit (transactionPermitVersion presented)))
                                | otherwise -> do
                                    advanced <-
                                        runTransaction
                                            session
                                            planDigest
                                            presented
                                            TxnRecordProjectClosed
                                            [ projectTransactionTarget
                                                key
                                                (Just record)
                                                (encodeJournalState ClosedProject)
                                            ]
                                    pure (ClosedProjectPermit <$> advanced)

{- | Finish the exact epoch already persisted by the Harness owner. A legacy
Closing invocation may still have an Open journal. It must prove the complete
set closed before moving the same retained epoch into the journal.
-}
settleHarnessClosingJournalKernel ::
    AcquisitionJournalAdmission ->
    ProtectedSession session ->
    Text ->
    Word64 ->
    IO (Either SessionError ())
settleHarnessClosingJournalKernel admission session plan epoch =
    consumeAcquisitionJournalAdmissionKernel admission `seq` do
        closed <- verifyAllSessionsClosed session plan
        case closed of
            Left failure -> pure (Left failure)
            Right _ -> do
                opened <- openProjectJournal session plan
                case opened of
                    Right permit -> finish =<< beginClosingProject session plan epoch permit
                    Left (SessionProjectClosing _) -> do
                        coordinated <- ensureCoordinator session plan
                        finish (ClosingProjectPermit <$> coordinated)
                    Left (SessionProjectClosed _) -> pure (Right ())
                    Left failure -> pure (Left failure)
  where
    finish (Left failure) = pure (Left failure)
    finish (Right permit) = void <$> recordClosedProject session plan epoch permit

{- | Package-only finalization preparation. The returned target and permit are
consumed by Mode through the hidden transaction runner while this protected
entry remains held. Session opening contends on this same coordinator.
-}
productionProjectCloseTargetKernel ::
    AcquisitionJournalAdmission ->
    ProtectedSession session ->
    Text ->
    Bool ->
    IO (Either SessionError (TransactionPermit, TransactionTarget))
productionProjectCloseTargetKernel admission session planDigest allowAbsent = do
    consumeAcquisitionJournalAdmissionKernel admission `seq` pure ()
    closed <- verifyAllSessionsClosed session planDigest
    case closed of
        Left failure -> pure (Left failure)
        Right _ -> case projectKey planDigest of
            Left failure -> pure (Left failure)
            Right key -> do
                coordinated <- ensureCoordinator session planDigest
                case coordinated of
                    Left failure -> pure (Left failure)
                    Right permit -> do
                        observed <- readTransactionRecord session key
                        pure $ case observed of
                            Left failure -> Left (transactionFailure failure)
                            Right Nothing | allowAbsent -> Right (permit, projectTransactionTarget key Nothing (encodeJournalState ClosedProject))
                            Right Nothing -> Left (SessionProjectMissing planDigest)
                            Right (Just record) -> case decodeJournalState (transactionRecordPayload record) of
                                Just OpenProject -> Right (permit, projectTransactionTarget key (Just record) (encodeJournalState ClosedProject))
                                Just ClosedProject -> Left (SessionProjectClosed planDigest)
                                Just (ClosingProject _) -> Left (SessionProjectClosing planDigest)
                                Nothing -> Left (SessionRecordCorrupt "project journal")

{- | A Mode-authorized fresh Production Up reopens only a terminal journal.
The caller has already checked the closed invocation lease and fresh broker.
Old permits remain stale because the existing coordinator is advanced.
-}
reopenClosedProductionJournalKernel :: AcquisitionJournalAdmission -> ProtectedSession session -> Text -> IO (Either SessionError ())
reopenClosedProductionJournalKernel = reopenTerminalProjectJournal TxnReopenProductionProject

{- | A freshly bound Harness Up can reuse the canonical digest of an earlier
run. Mode has verified its live lease and the new broker before this call.
-}
reopenClosedHarnessJournalKernel :: AcquisitionJournalAdmission -> ProtectedSession session -> Text -> IO (Either SessionError ())
reopenClosedHarnessJournalKernel = reopenTerminalProjectJournal TxnReopenHarnessProject

reopenTerminalProjectJournal ::
    TxnKind -> AcquisitionJournalAdmission -> ProtectedSession session -> Text -> IO (Either SessionError ())
reopenTerminalProjectJournal kind admission session planDigest =
    consumeAcquisitionJournalAdmissionKernel admission `seq` case projectKey planDigest of
        Left failure -> pure (Left failure)
        Right key -> do
            coordinated <- ensureCoordinator session planDigest
            case coordinated of
                Left failure -> pure (Left failure)
                Right permit -> do
                    observed <- readTransactionRecord session key
                    case observed of
                        Left failure -> pure (Left (transactionFailure failure))
                        Right Nothing -> pure (Right ())
                        Right (Just record) -> case decodeJournalState (transactionRecordPayload record) of
                            Just ClosedProject -> do
                                reopened <-
                                    runTransaction
                                        session
                                        planDigest
                                        permit
                                        kind
                                        [projectTransactionTarget key (Just record) (encodeJournalState OpenProject)]
                                pure (void reopened)
                            Just OpenProject -> pure (Right ())
                            Just (ClosingProject _) -> pure (Left (SessionProjectClosing planDigest))
                            Nothing -> pure (Left (SessionRecordCorrupt "project journal"))

{- | Proof that every session for a plan was observed Closed at one store
version, with the count it covered.

Its constructor is private, and it enumerates the complete set rather than
accepting one the caller supplies: a zero-operation Open session is still a
member, which is exactly the state an invocation killed right after opening
leaves behind.
-}
type role VerifiedAllSessionsClosed nominal nominal

data VerifiedAllSessionsClosed scope planId
    = VerifiedAllSessionsClosed Text Int

instance Show (VerifiedAllSessionsClosed scope planId) where
    show (VerifiedAllSessionsClosed plan n) =
        "VerifiedAllSessionsClosed " <> show plan <> " " <> show n

allSessionsClosedCount :: VerifiedAllSessionsClosed scope planId -> Int
allSessionsClosedCount (VerifiedAllSessionsClosed _ n) = n

{- | The observed plan digest. Nominal roles prevent re-indexing a held proof.
The raw-text producer leaves result indices caller-instantiated and supplies no
runtime plan authentication. Consumers compare this digest with the bound
lease's digest.
-}
allSessionsClosedPlanDigest :: VerifiedAllSessionsClosed scope planId -> Text
allSessionsClosedPlanDigest (VerifiedAllSessionsClosed plan _) = plan

verifyAllSessionsClosed ::
    ProtectedSession session ->
    -- | plan digest
    Text ->
    IO (Either SessionError (VerifiedAllSessionsClosed scope planId))
verifyAllSessionsClosed session planDigest = case sessionKeyPrefixFor planDigest of
    Left failure -> pure (Left failure)
    Right prefix -> do
        coordinator <- ensureCoordinator session planDigest
        case coordinator of
            Left failure -> pure (Left failure)
            Right _ -> do
                listed <- listProtectedRecords session
                case listed of
                    Left failure -> pure (Left (SessionStoreFailure failure))
                    Right keys -> case recordIdentities prefix keys of
                        Left failure -> pure (Left failure)
                        Right identities -> do
                            open <- foldM step (Right []) (map SessionId identities)
                            pure $ case open of
                                Left failure -> Left failure
                                Right (still : _) -> Left (SessionStillOpen still)
                                Right [] -> Right (VerifiedAllSessionsClosed planDigest (length identities))
  where
    step (Left failure) _ = pure (Left failure)
    step (Right acc) sid = do
        state <- readSessionState session planDigest sid
        pure $ case state of
            Left failure -> Left failure
            Right True -> Right (sid : acc)
            Right False -> Right acc

{- | Refuse a source manifest containing a session from a later broker generation.
The caller supplies the generation authenticated by its source lease. This
check grants no recovery or continuation authority.
-}
verifySourceSessionGenerations :: ProtectedSession session -> Text -> Word64 -> IO (Either SessionError ())
verifySourceSessionGenerations session planDigest sourceGeneration = do
    manifested <- verifySessionManifest session planDigest
    pure $ manifested >>= mapM_ check . manifestSessions
  where
    check member = case manifestSessionGeneration member of
        Just generation | generation > 0 && generation <= sourceGeneration -> Right ()
        _ -> Left (SessionRecordCorrupt "session generation is outside the admitted source generation")

-- ---------------------------------------------------------------------------
-- Sessions

-- | A session's durable identifier.
newtype SessionId = SessionId Text
    deriving (Eq, Ord, Show)

sessionIdText :: SessionId -> Text
sessionIdText (SessionId value) = value

{- | One open operation session. Opaque: it exists only as the result of
'openOperationSession', which proved the broker generation current and no older
session Open.
-}
type role OperationSession nominal nominal

data OperationSession scope planId = OperationSession
    { sessionRecordId :: SessionId
    , sessionPlanDigest :: Text
    , sessionBrokerGeneration :: Word64
    }

instance Show (OperationSession scope planId) where
    show sess = "OperationSession " <> show (sessionRecordId sess)

operationSessionId :: OperationSession scope planId -> SessionId
operationSessionId = sessionRecordId

-- | Check a plan coordinate without exposing the session's internal record key.
operationSessionMatchesPlan :: Text -> OperationSession scope planId -> Bool
operationSessionMatchesPlan expected = (== expected) . sessionPlanDigest

sessionKey :: Text -> SessionId -> Either SessionError RecordKey
sessionKey planDigest (SessionId sid) = do
    prefix <- sessionKeyPrefixFor planDigest
    name <- recordName sid
    keyFor (prefix <> name)

sessionKeyPrefixFor :: Text -> Either SessionError Text
sessionKeyPrefixFor planDigest = do
    digest <- recordName planDigest
    let prefix = "session." <> digest <> recordTupleSeparator
    _ <- keyFor (prefix <> "0")
    pure prefix

data SessionRecordState = SessionRecordState
    { sessionRecordIsOpen :: Bool
    , sessionRecordMarker :: Text
    , sessionRecordMembers :: [Text]
    , sessionRecordHasExactMembership :: Bool
    }
    deriving (Eq, Show)

encodeSessionRecord :: Bool -> Text -> [Text] -> ByteString
encodeSessionRecord isOpen marker members =
    encodeFields
        ( (if isOpen then "open" else "closed")
            : marker
            : "members"
            : sort members
        )

decodeSessionRecord :: ByteString -> Maybe SessionRecordState
decodeSessionRecord raw = case decodeFields raw of
    [phase, marker]
        | phase == "open" || phase == "closed" ->
            Just
                SessionRecordState
                    { sessionRecordIsOpen = phase == "open"
                    , sessionRecordMarker = marker
                    , sessionRecordMembers = []
                    , sessionRecordHasExactMembership = False
                    }
    (phase : marker : "members" : members)
        | phase == "open" || phase == "closed" ->
            Just
                SessionRecordState
                    { sessionRecordIsOpen = phase == "open"
                    , sessionRecordMarker = marker
                    , sessionRecordMembers = sort members
                    , sessionRecordHasExactMembership = True
                    }
    _ -> Nothing

readSessionRecord ::
    ProtectedSession session ->
    Text ->
    SessionId ->
    IO (Either SessionError (Maybe (TransactionRecord, SessionRecordState)))
readSessionRecord session planDigest sid =
    case sessionKey planDigest sid of
        Left failure -> pure (Left failure)
        Right key -> do
            observed <- readTransactionRecord session key
            pure $ case observed of
                Left failure -> Left (transactionFailure failure)
                Right Nothing -> Right Nothing
                Right (Just record) ->
                    case decodeSessionRecord (transactionRecordPayload record) of
                        Nothing -> Left (SessionRecordCorrupt "session")
                        Just state -> Right (Just (record, state))

legacyOperationNames ::
    ProtectedSession session ->
    Text ->
    SessionId ->
    IO (Either SessionError [Text])
legacyOperationNames session planDigest sid = case operationPrefixFor planDigest sid of
    Left failure -> pure (Left failure)
    Right prefix -> do
        listed <- listProtectedRecords session
        pure $ case listed of
            Left failure -> Left (SessionStoreFailure failure)
            Right keys -> sort <$> recordIdentities prefix keys

sessionOperationNames ::
    ProtectedSession session ->
    Text ->
    SessionId ->
    SessionRecordState ->
    IO (Either SessionError [Text])
sessionOperationNames session planDigest sid state
    | sessionRecordHasExactMembership state = pure (Right (sessionRecordMembers state))
    | otherwise = legacyOperationNames session planDigest sid

{- | Derive the durable record key one rooted frame session is addressed by.

The key is a function of root lineage, catalog identity, and frame alone, so a
second invocation lineage never addresses the row a live one owns, and no part
of a request can select which row is opened.
-}
rootedFrameSessionKeyKernel :: Text -> Text -> Text -> Either SessionError RecordKey
rootedFrameSessionKeyKernel rootPlanDigest catalogIdentity frame = do
    lineage <- recordName rootPlanDigest
    catalog <- recordName catalogIdentity
    named <- recordName frame
    keyFor
        ( "rooted-frame-session."
            <> rootedCoordinateDigest [lineage, catalog, named]
        )

-- | Direct reverse openings use a separate key family from canonical paths.
rootedDirectFrameSessionKeyKernel :: Text -> Text -> Text -> Either SessionError RecordKey
rootedDirectFrameSessionKeyKernel rootPlanDigest catalogIdentity frame = do
    lineage <- recordName rootPlanDigest
    catalog <- recordName catalogIdentity
    named <- recordName frame
    keyFor ("rooted-frame-session-direct." <> rootedCoordinateDigest [lineage, catalog, named])

{- | A validated counter belongs to the protected entry that read it.
Advancing it uses that exact predecessor and leaves each frame receipt intact.
-}
type role MigrationFrameAttempt nominal

data MigrationFrameAttempt session
    = MigrationFrameAttempt RecordKey (Maybe RecordVersion)

migrationFrameAttemptNumber :: MigrationFrameAttempt session -> Maybe Word64
migrationFrameAttemptNumber (MigrationFrameAttempt _ version) = recordVersionWord <$> version

readMigrationFrameAttemptKernel ::
    ProtectedSession session ->
    Text ->
    Text ->
    Text ->
    Text ->
    IO (Either SessionError (MigrationFrameAttempt session))
readMigrationFrameAttemptKernel session lineage catalog frame verb
    | any Text.null [lineage, catalog, frame] || verb `notElem` ["down", "destroy"] =
        pure (Left (SessionRecordCorrupt "the migration frame attempt has invalid coordinates"))
    | otherwise = case keyFor ("migration-frame-attempt." <> sha256Hex coordinates) of
        Left failure -> pure (Left failure)
        Right key -> do
            observed <- readProtectedRecord session key
            pure $ case observed of
                Left failure -> Left (SessionStoreFailure failure)
                Right Nothing -> Right (MigrationFrameAttempt key Nothing)
                Right (Just row)
                    | let version = protectedRecordVersion row
                    , let count = recordVersionWord version
                    , count > 0 && protectedRecordBytes row == migrationAttemptBytes count ->
                        Right (MigrationFrameAttempt key (Just version))
                    | otherwise -> Left (SessionRecordCorrupt "the migration frame attempt is not canonical")
  where
    coordinates = ByteString.concat (map (frameWire . TextEncoding.encodeUtf8) [lineage, catalog, frame, verb])

advanceMigrationFrameAttemptKernel ::
    ProtectedSession session -> MigrationFrameAttempt session -> IO (Either SessionError Word64)
advanceMigrationFrameAttemptKernel session attempt@(MigrationFrameAttempt key previous)
    | migrationFrameAttemptNumber attempt == Just maxBound =
        pure (Left (SessionRecordCorrupt "the migration frame attempt counter is exhausted"))
    | otherwise = do
        let next = maybe 1 (+ 1) (migrationFrameAttemptNumber attempt)
            expectation = maybe ExpectAbsent ExpectVersion previous
        written <- compareAndSwapProtectedRecord session key expectation (migrationAttemptBytes next)
        pure $ case written of
            Left failure -> Left (SessionStoreFailure failure)
            Right version
                | recordVersionWord version == next -> Right next
                | otherwise -> Left (SessionRecordCorrupt "the migration frame attempt version differs")

migrationAttemptBytes :: Word64 -> ByteString
migrationAttemptBytes = LazyByteString.toStrict . Builder.toLazyByteString . Builder.word64BE

{- | Publish one root-opened rooted frame session row, or converge on it.

The bytes are the caller's exact canonical rendering; this operation supplies
only the durable transition and interprets no framing of its own. A freshly
opened row expects to be absent, and the decision comes from the strict
readback rather than from who won the swap, so an exact retry converges on the
record already present.

What comes back is the version and the exact bytes the store actually holds,
never a claim that they are the ones presented. A row already advanced to its
attached successor is returned as it stands; only the caller's own codec can
say whether that successor nests this opening, so only the caller decides.
-}
openRootedFrameSessionRecordKernel ::
    ProtectedSession session ->
    RecordKey ->
    ByteString ->
    IO (Either SessionError (RecordVersion, ByteString))
openRootedFrameSessionRecordKernel session key opened = do
    observed <- readProtectedRecord session key
    case observed of
        Left failure -> pure (Left (SessionStoreFailure failure))
        Right (Just record) -> pure (Right (present record))
        Right Nothing -> do
            written <- compareAndSwapProtectedRecord session key ExpectAbsent opened
            case written of
                Left failure -> reread (Just failure)
                Right version
                    | recordVersionWord version /= 1 -> pure conflict
                    | otherwise -> reread Nothing
  where
    present record = (protectedRecordVersion record, protectedRecordBytes record)
    reread writeFailure = do
        readback <- readProtectedRecord session key
        pure $ case readback of
            Left failure -> Left (SessionStoreFailure failure)
            Right (Just record)
                | writeFailure == Nothing || exactRootedFrameSessionRow 1 opened record -> Right (present record)
            _ -> case writeFailure of
                Just failure -> Left (SessionStoreFailure failure)
                Nothing -> Left (SessionRecordCorrupt "rooted frame session readback differs")
    conflict = Left (SessionRecordCorrupt "a conflicting rooted frame session row exists")

{- | Advance one exact opened row to its attached successor, or replay it.

The opened bytes and version presented are the ones the caller read back, so
the compare-and-swap consumes exactly that row and nothing else. An exact
replay returns the attached version already present without a second mutation;
anything that is neither the exact opened row nor the exact attached row
refuses.
-}
attachRootedFrameSessionRecordKernel ::
    ProtectedSession session ->
    RecordKey ->
    RecordVersion ->
    ByteString ->
    ByteString ->
    IO (Either SessionError RecordVersion)
attachRootedFrameSessionRecordKernel session key openedVersion opened attached = do
    observed <- readProtectedRecord session key
    case observed of
        Left failure -> pure (Left (SessionStoreFailure failure))
        Right Nothing -> pure conflict
        Right (Just record)
            | exactRootedFrameSessionRow 2 attached record ->
                pure (Right (protectedRecordVersion record))
            | exactRootedFrameSessionRow 1 opened record
            , protectedRecordVersion record == openedVersion -> do
                written <- compareAndSwapProtectedRecord session key (ExpectVersion openedVersion) attached
                case written of
                    Left failure -> rereadAttached (Just failure)
                    Right version
                        | recordVersionWord version /= 2 -> pure conflict
                        | otherwise -> rereadAttached Nothing
            | otherwise -> pure conflict
  where
    rereadAttached writeFailure = do
        readback <- readProtectedRecord session key
        pure $ case readback of
            Left failure -> Left (SessionStoreFailure failure)
            Right (Just record)
                | exactRootedFrameSessionRow 2 attached record ->
                    Right (protectedRecordVersion record)
            _ -> case writeFailure of
                Just failure -> Left (SessionStoreFailure failure)
                Nothing -> Left (SessionRecordCorrupt "rooted frame session attachment readback differs")
    conflict = Left (SessionRecordCorrupt "the rooted frame session row conflicts")

{- | Remove one exact root-opened session which no child ever attached.

This is the failed-Up counterpart of opening: it accepts only the version-1
bytes the root itself read back. An attached/replaced row, a different version,
or absence refuses, so cancellation cannot erase evidence of a child exchange.
-}
cancelOpenedRootedFrameSessionRecordKernel ::
    ProtectedSession session ->
    RecordKey ->
    RecordVersion ->
    ByteString ->
    IO (Either SessionError ())
cancelOpenedRootedFrameSessionRecordKernel session key openedVersion opened = do
    observed <- readProtectedRecord session key
    case observed of
        Left failure -> pure (Left (SessionStoreFailure failure))
        Right Nothing -> pure (Left (SessionRecordCorrupt "the rooted frame session row is absent"))
        Right (Just record)
            | exactRootedFrameSessionRow 1 opened record
            , protectedRecordVersion record == openedVersion -> do
                deleted <- compareAndDeleteProtectedRecord session key (ExpectVersion openedVersion)
                pure (either (Left . SessionStoreFailure) Right deleted)
            | otherwise -> pure (Left (SessionRecordCorrupt "only the exact unattached rooted frame session can be cancelled"))

{- | Derive the durable key one rooted node settlement is addressed by.

The session and ordinal are part of the key, so one node settled in different
sessions or at different ordinals addresses different rows and neither can overwrite the other.
-}
rootedSettlementKeyKernel ::
    Text -> Text -> Text -> Text -> Text -> Word64 -> Either SessionError RecordKey
rootedSettlementKeyKernel rootPlanDigest catalogIdentity frame session node ordinal = do
    lineage <- recordName rootPlanDigest
    catalog <- recordName catalogIdentity
    named <- recordName frame
    sessionName <- recordName session
    settled <- recordName node
    at <- recordName (Text.pack (show ordinal))
    keyFor
        ( rootedSettlementKeyPrefix
            <> rootedCoordinateDigest [lineage, catalog, named, sessionName, settled, at]
        )

rootedSettlementKeyPrefix :: Text
rootedSettlementKeyPrefix = "rooted-node-settlement."

{- | Read only the addresses in the rooted settlement journal. The frame
owner verifies each selected row's complete coordinates before replay.
-}
rootedSettlementKeysKernel :: ProtectedSession session -> IO (Either SessionError [RecordKey])
rootedSettlementKeysKernel session =
    fmap (either (Left . SessionStoreFailure) (Right . filter matches)) (listProtectedRecords session)
  where
    matches = Text.isPrefixOf rootedSettlementKeyPrefix . recordKeyText

{- | Hash an already-validated rooted coordinate tuple into one bounded key
component. NUL cannot occur in a record-name component, so the framing is
injective before SHA-256 is applied; changing any coordinate changes the
durable identity without letting long plan or catalog digests exceed the
protected store's 200-character key limit.
-}
rootedCoordinateDigest :: [Text] -> Text
rootedCoordinateDigest =
    sha256Hex
        . TextEncoding.encodeUtf8
        . Text.intercalate "\NUL"

{- | Publish one exact rooted settlement row and read back what the store holds.

This is the same absent-then-strict-readback transition the rooted frame
session opens with, and it interprets no framing of its own: the bytes are the
caller's canonical rendering, and what comes back is the version and the bytes
actually present rather than a claim they are the ones presented. An exact
retry converges on the record already there, so publishing the same settlement row
twice is one settlement rather than two.
-}
publishRootedSettlementRowKernel ::
    ProtectedSession session ->
    RecordKey ->
    ByteString ->
    IO (Either SessionError (RecordVersion, ByteString))
publishRootedSettlementRowKernel = openRootedFrameSessionRecordKernel

exactRootedFrameSessionRow :: Word64 -> ByteString -> ProtectedRecord -> Bool
exactRootedFrameSessionRow version bytes record =
    recordVersionWord (protectedRecordVersion record) == version
        && protectedRecordBytes record == bytes

{- | Open a session for this plan against the live broker generation.

Refuses when the project journal is closed, when the caller's permit is not the
current journal version (someone else advanced it first), or when any older
session for this plan is still Open — including a session that registered no
operations at all, which is exactly the state an invocation killed immediately
after opening leaves behind.
-}
openOperationSession ::
    ProtectedSession session ->
    BrokerEpoch brokerGeneration ->
    -- | plan digest
    Text ->
    -- | this session's identifier
    Text ->
    ProjectPermit scope planId ->
    IO (Either SessionError (OperationSession scope planId, ProjectPermit scope planId))
openOperationSession session epoch planDigest rawSessionId (ProjectPermit _ presented) = case sessionKey planDigest sid of
    Left failure -> pure (Left failure)
    Right sKey -> do
        recovered <- ensureCoordinator session planDigest
        case recovered of
            Left failure -> pure (Left failure)
            Right _ -> do
                stale <- openSessionsFor session planDigest
                case stale of
                    Left failure -> pure (Left failure)
                    Right (older : _) -> pure (Left (SessionOlderStillOpen older))
                    Right [] ->
                        withCurrentOpenPermit session planDigest presented $ do
                            observed <- readTransactionRecord session sKey
                            case observed of
                                Left failure -> pure (Left (transactionFailure failure))
                                Right (Just _) -> pure (Left (SessionNotOpen sid))
                                Right Nothing -> do
                                    advanced <-
                                        runTransaction
                                            session
                                            planDigest
                                            presented
                                            TxnOpenSession
                                            [ sessionTransactionTarget
                                                sKey
                                                Nothing
                                                ( encodeSessionRecord
                                                    True
                                                    (Text.pack (show (brokerEpochWord epoch)))
                                                    []
                                                )
                                            ]
                                    pure $ do
                                        next <- advanced
                                        Right
                                            ( OperationSession
                                                { sessionRecordId = sid
                                                , sessionPlanDigest = planDigest
                                                , sessionBrokerGeneration = brokerEpochWord epoch
                                                }
                                            , ProjectPermit planDigest next
                                            )
  where
    sid = SessionId rawSessionId

-- | Every session record for this plan that is still Open.
openSessionsFor ::
    ProtectedSession session ->
    Text ->
    IO (Either SessionError [SessionId])
openSessionsFor session planDigest = case sessionKeyPrefixFor planDigest of
    Left failure -> pure (Left failure)
    Right prefix -> do
        listed <- listProtectedRecords session
        case listed of
            Left failure -> pure (Left (SessionStoreFailure failure))
            Right keys -> case recordIdentities prefix keys of
                Left failure -> pure (Left failure)
                Right identities -> foldM step (Right []) (map SessionId identities)
  where
    step (Left failure) _ = pure (Left failure)
    step (Right acc) sid = do
        state <- readSessionState session planDigest sid
        pure $ case state of
            Left failure -> Left failure
            Right True -> Right (sid : acc)
            Right False -> Right acc

readSessionState ::
    ProtectedSession session ->
    Text ->
    SessionId ->
    IO (Either SessionError Bool)
readSessionState session planDigest sid =
    fmap
        (fmap (maybe False (sessionRecordIsOpen . snd)))
        (readSessionRecord session planDigest sid)

{- | Close a session, proving first that every operation it registered has
settled.

Closing and preparation consume the same project-journal permit. The first
advance spends that version; a retained older permit refuses rather than
authorizing a second transition.
-}
closeOperationSession ::
    ProtectedSession session ->
    OperationSession scope planId ->
    ProjectPermit scope planId ->
    IO (Either SessionError (ProjectPermit scope planId))
closeOperationSession session sess (ProjectPermit _ presented) =
    withCurrentOpenPermit session (sessionPlanDigest sess) presented $ do
        unsettled <- unsettledOperations session sess
        case unsettled of
            Left failure -> pure (Left failure)
            Right (pending : _) -> pure (Left (SessionOperationUnsettled pending))
            Right [] -> case sessionKey (sessionPlanDigest sess) (sessionRecordId sess) of
                Left failure -> pure (Left failure)
                Right sKey -> do
                    observed <- readSessionRecord session (sessionPlanDigest sess) (sessionRecordId sess)
                    case observed of
                        Left failure -> pure (Left failure)
                        Right Nothing -> pure (Left (SessionUnknown (sessionRecordId sess)))
                        Right (Just (record, state))
                            | not (sessionRecordIsOpen state) ->
                                pure (Left (SessionNotOpen (sessionRecordId sess)))
                            | otherwise -> do
                                members <-
                                    sessionOperationNames
                                        session
                                        (sessionPlanDigest sess)
                                        (sessionRecordId sess)
                                        state
                                case members of
                                    Left failure -> pure (Left failure)
                                    Right names -> do
                                        advanced <-
                                            runTransaction
                                                session
                                                (sessionPlanDigest sess)
                                                presented
                                                TxnCloseSession
                                                [ sessionTransactionTarget
                                                    sKey
                                                    (Just record)
                                                    (encodeSessionRecord False (sessionRecordMarker state) names)
                                                ]
                                        pure (ProjectPermit (sessionPlanDigest sess) <$> advanced)

-- ---------------------------------------------------------------------------
-- Operation records

operationKeyFor :: Text -> SessionId -> Text -> Either SessionError RecordKey
operationKeyFor planDigest (SessionId sid) opKey = do
    prefix <- operationPrefixFor planDigest (SessionId sid)
    name <- recordName opKey
    keyFor (prefix <> name)

operationPrefixFor :: Text -> SessionId -> Either SessionError Text
operationPrefixFor planDigest (SessionId sid) = do
    _ <- recordName planDigest
    let digest = sha256Hex (TextEncoding.encodeUtf8 planDigest)
    name <- recordName sid
    let prefix = "op." <> digest <> "." <> name <> recordTupleSeparator
    _ <- keyFor (prefix <> "0")
    pure prefix

{- | Where an operation's first intent may come from: absent history, or an
exact durable Released observation made by 'readReleasedIntentOrigin'. The
released variant is private; registration revalidates its store, key and record
version before replacing that record with a new intent.
-}
data IntentOrigin
    = NoHistory
    | ReleasedReacquisition Text RecordKey RecordVersion
    deriving (Eq, Show)

{- | Observe one ordinary Released operation record. This retains its exact
protected-store identity, key and physical record version, not effect authority
or proof of arbitrary payload integrity or backend history.
-}
readReleasedIntentOrigin ::
    ProtectedSession session ->
    OperationSession scope planId ->
    Text ->
    IO (Either SessionError IntentOrigin)
readReleasedIntentOrigin session sess opKey =
    case operationKeyFor (sessionPlanDigest sess) (sessionRecordId sess) opKey of
        Left failure -> pure (Left failure)
        Right key -> do
            observed <- readTransactionRecord session key
            pure $ case observed of
                Left failure -> Left (transactionFailure failure)
                Right Nothing -> Left (SessionIntentOriginRefused opKey "absent")
                Right (Just record)
                    | phaseTextOf (transactionRecordPayload record) == "Released" ->
                        Right
                            ( ReleasedReacquisition
                                (protectedStoreIdentityText (sessionStoreIdentity session))
                                key
                                (transactionRecordVersion record)
                            )
                    | otherwise ->
                        Left (SessionIntentOriginRefused opKey (phaseTextOf (transactionRecordPayload record)))

{- | Register an operation's initial intent, atomically joining it to this exact
session and advancing the project journal.

The two writes are ordered so neither an orphan intent (a record belonging to no
session) nor a recordless session member can exist: the operation record names
its session, and the journal advance is what makes the pair visible to the next
holder.
-}
registerOperationIntent ::
    ProtectedSession session ->
    OperationSession scope planId ->
    -- | the operation key
    Text ->
    IntentOrigin ->
    ProjectPermit scope planId ->
    IO (Either SessionError (ProjectPermit scope planId))
registerOperationIntent session sess opKey origin (ProjectPermit _ presented) =
    case (operationKeyFor plan (sessionRecordId sess) opKey, sessionKey plan (sessionRecordId sess)) of
        (Left failure, _) -> pure (Left failure)
        (_, Left failure) -> pure (Left failure)
        (Right oKey, Right sKey) ->
            withCurrentOpenPermit session plan presented $ do
                sessionObserved <- readSessionRecord session plan (sessionRecordId sess)
                case sessionObserved of
                    Left failure -> pure (Left failure)
                    Right Nothing -> pure (Left (SessionUnknown (sessionRecordId sess)))
                    Right (Just (_, state))
                        | not (sessionRecordIsOpen state) ->
                            pure (Left (SessionNotOpen (sessionRecordId sess)))
                    Right (Just (sessionRecord, state)) -> do
                        observed <- readTransactionRecord session oKey
                        case observed of
                            Left failure -> pure (Left (transactionFailure failure))
                            Right operationRecord
                                | Left failure <- validateIntentOrigin storeIdentity oKey opKey origin operationRecord ->
                                    pure (Left failure)
                            Right operationRecord -> do
                                existingMembers <-
                                    sessionOperationNames session plan (sessionRecordId sess) state
                                case existingMembers of
                                    Left failure -> pure (Left failure)
                                    Right members -> do
                                        let exactMembers =
                                                sort
                                                    ( if opKey `elem` members
                                                        then members
                                                        else opKey : members
                                                    )
                                        advanced <-
                                            runTransaction
                                                session
                                                plan
                                                presented
                                                TxnRegisterIntent
                                                [ operationTransactionTarget
                                                    oKey
                                                    operationRecord
                                                    ( encodeFields
                                                        [ "IntentRecorded"
                                                        , sessionIdText (sessionRecordId sess)
                                                        , "0"
                                                        ]
                                                    )
                                                , sessionTransactionTarget
                                                    sKey
                                                    (Just sessionRecord)
                                                    ( encodeSessionRecord
                                                        True
                                                        (sessionRecordMarker state)
                                                        exactMembers
                                                    )
                                                ]
                                        pure (ProjectPermit plan <$> advanced)
  where
    plan = sessionPlanDigest sess
    storeIdentity = protectedStoreIdentityText (sessionStoreIdentity session)

validateIntentOrigin ::
    Text ->
    RecordKey ->
    Text ->
    IntentOrigin ->
    Maybe TransactionRecord ->
    Either SessionError ()
validateIntentOrigin _ _ _ NoHistory Nothing = Right ()
validateIntentOrigin _ _ opKey NoHistory (Just record) =
    Left (SessionIntentAlreadyRecorded opKey (phaseTextOf (transactionRecordPayload record)))
validateIntentOrigin store key opKey (ReleasedReacquisition observedStore observedKey observedVersion) observed
    | store /= observedStore = refused "another protected store"
    | key /= observedKey = refused "another operation key"
    | otherwise = case observed of
        Nothing -> refused "absent"
        Just record
            | phaseTextOf (transactionRecordPayload record) /= "Released" ->
                refused (phaseTextOf (transactionRecordPayload record))
            | transactionRecordVersion record /= observedVersion -> refused "a changed record version"
            | otherwise -> Right ()
  where
    refused detail = Left (SessionIntentOriginRefused opKey detail)

phaseTextOf :: ByteString -> Text
phaseTextOf raw = case decodeFields raw of
    (phase : _) -> phase
    [] -> ""

recordedFenceOf :: ByteString -> Maybe Word64
recordedFenceOf raw = case decodeFields raw of
    ["IntentRecorded", _sid, "0"] -> Just 0
    (_phase : _sid : fence : _attempt : _) -> readWord fence
    _ -> Nothing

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

{- | Every operation in this session that has not reached a settled phase. Used
by 'closeOperationSession' to refuse a close that would strand work.
-}
unsettledOperations ::
    ProtectedSession session ->
    OperationSession scope planId ->
    IO (Either SessionError [Text])
unsettledOperations session sess = do
    sessionObserved <- readSessionRecord session (sessionPlanDigest sess) (sessionRecordId sess)
    case sessionObserved of
        Left failure -> pure (Left failure)
        Right Nothing -> pure (Left (SessionUnknown (sessionRecordId sess)))
        Right (Just (_, state)) -> do
            names <-
                sessionOperationNames
                    session
                    (sessionPlanDigest sess)
                    (sessionRecordId sess)
                    state
            case names of
                Left failure -> pure (Left failure)
                Right operationNames -> foldM step (Right []) operationNames
  where
    step (Left failure) _ = pure (Left failure)
    step (Right acc) name =
        case operationKeyFor (sessionPlanDigest sess) (sessionRecordId sess) name of
            Left failure -> pure (Left failure)
            Right key -> do
                observed <- readTransactionRecord session key
                pure $ case observed of
                    Left failure -> Left (transactionFailure failure)
                    Right Nothing -> Left (SessionOperationUnregistered name)
                    Right (Just record) ->
                        case classifyRecordedPhase (phaseTextOf (transactionRecordPayload record)) of
                            Settled -> Right acc
                            TerminalDisposition -> Right acc
                            _ -> Right (name : acc)

-- ---------------------------------------------------------------------------
-- Fences

{- | The durable fence-rotation protocol.

A fence is proposed, then its outcome is unknown, then it is observed. The
middle state is the load-bearing one: a crash there must resume the *same*
proposed epoch rather than proposing a new one, because a delayed permit issued
under the proposal may still be in flight.
-}
data FencePhase
    = FenceIntentRecorded
    | FenceOutcomeUnknown
    | FenceObserved
    deriving (Eq, Show)

-- | An observed fence epoch. Only a 'FenceObserved' record produces one.
type role FenceEpoch nominal nominal

newtype FenceEpoch scope planId = FenceEpoch Word64

instance Show (FenceEpoch scope planId) where
    show (FenceEpoch value) = "FenceEpoch " <> show value

fenceEpochWord :: FenceEpoch scope planId -> Word64
fenceEpochWord (FenceEpoch value) = value

fenceKey :: Text -> Either SessionError RecordKey
fenceKey planDigest = do
    digest <- recordName planDigest
    keyFor ("fence." <> digest)

{- | Establish the plan's initial fence, or resume an interrupted establishment.

Idempotent by construction: the proposed epoch is written before it is used, so
a resume reads the proposal back rather than choosing a different one. An
interrupted run therefore converges on one epoch no matter how many times it is
restarted.
-}
establishInitialFence ::
    ProtectedSession session ->
    ProjectPermit scope planId ->
    -- | the proposed epoch
    Word64 ->
    IO (Either SessionError (FenceEpoch scope planId))
establishInitialFence session permit proposed
    | proposed == 0 = pure (Left (SessionFenceInvalid "a fence epoch must be positive"))
    | otherwise = case fenceKey planDigest of
        Left failure -> pure (Left failure)
        Right key -> do
            observed <- readProtectedRecord session key
            case observed of
                Left failure -> pure (Left (SessionStoreFailure failure))
                Right Nothing -> do
                    -- Record the intent first; the epoch is durable before any
                    -- permit can be issued under it.
                    intent <-
                        compareAndSwapProtectedRecord
                            session
                            key
                            ExpectAbsent
                            (fenceRecord FenceIntentRecorded proposed)
                    case intent of
                        Left failure -> pure (Left (SessionStoreFailure failure))
                        Right version -> settleFence session key version proposed Nothing
                Right (Just record) ->
                    case decodeFenceRecord (protectedRecordBytes record) of
                        Nothing -> pure (Left (SessionRecordCorrupt "fence"))
                        -- Resume the persisted proposal, never the caller's.
                        Just (FenceIntentRecorded, persisted) ->
                            settleFence session key (protectedRecordVersion record) persisted (decodeFencePrior (protectedRecordBytes record))
                        Just (FenceOutcomeUnknown, persisted) ->
                            settleFence session key (protectedRecordVersion record) persisted (decodeFencePrior (protectedRecordBytes record))
                        Just (FenceObserved, persisted) -> pure (Right (FenceEpoch persisted))
  where
    planDigest = projectPermitPlanDigest permit

settleFence ::
    ProtectedSession session ->
    RecordKey ->
    RecordVersion ->
    Word64 ->
    -- | the last Observed epoch a rotation superseded, kept until the rotation settles
    Maybe Word64 ->
    IO (Either SessionError (FenceEpoch scope planId))
settleFence session key version epoch prior = do
    unknown <-
        compareAndSwapProtectedRecord
            session
            key
            (ExpectVersion version)
            (fenceRecordWithPrior FenceOutcomeUnknown epoch prior)
    case unknown of
        Left failure -> pure (Left (SessionStoreFailure failure))
        Right nextVersion -> do
            settled <-
                compareAndSwapProtectedRecord
                    session
                    key
                    (ExpectVersion nextVersion)
                    (fenceRecord FenceObserved epoch)
            pure $ case settled of
                Left failure -> Left (SessionStoreFailure failure)
                Right _ -> Right (FenceEpoch epoch)

{- | Rotate to a strictly greater fence epoch. A rotation to the same or a lower
epoch is refused, so a replayed rotation cannot reopen a superseded epoch.
-}
rotateFence ::
    ProtectedSession session ->
    ProjectPermit scope planId ->
    FenceEpoch scope planId ->
    IO (Either SessionError (FenceEpoch scope planId))
rotateFence session permit (FenceEpoch previous) =
    case fenceKey planDigest of
        Left failure -> pure (Left failure)
        Right key -> do
            observed <- readProtectedRecord session key
            case observed of
                Left failure -> pure (Left (SessionStoreFailure failure))
                Right Nothing -> pure (Left (SessionFenceMissing planDigest))
                Right (Just record) -> case decodeFenceRecord (protectedRecordBytes record) of
                    Nothing -> pure (Left (SessionRecordCorrupt "fence"))
                    Just (_, persisted)
                        | persisted /= previous ->
                            pure (Left (SessionFenceSuperseded previous persisted))
                        | previous == maxBound ->
                            pure (Left (SessionFenceInvalid "a fence epoch cannot rotate past its maximum"))
                        | otherwise -> do
                            intent <-
                                compareAndSwapProtectedRecord
                                    session
                                    key
                                    (ExpectVersion (protectedRecordVersion record))
                                    (fenceRecordWithPrior FenceIntentRecorded (previous + 1) (Just previous))
                            case intent of
                                Left failure -> pure (Left (SessionStoreFailure failure))
                                Right version -> settleFence session key version (previous + 1) (Just previous)
  where
    planDigest = projectPermitPlanDigest permit

-- | Read the current observed fence, if the protocol has settled one.
currentFence ::
    ProtectedSession session ->
    ProjectPermit scope planId ->
    IO (Either SessionError (FenceEpoch scope planId))
currentFence session permit =
    currentFenceAtDigest session (projectPermitPlanDigest permit)

currentFenceAtDigest ::
    ProtectedSession session ->
    Text ->
    IO (Either SessionError (FenceEpoch scope planId))
currentFenceAtDigest session planDigest =
    case fenceKey planDigest of
        Left failure -> pure (Left failure)
        Right key -> do
            observed <- readProtectedRecord session key
            pure $ case observed of
                Left failure -> Left (SessionStoreFailure failure)
                Right Nothing -> Left (SessionFenceMissing planDigest)
                Right (Just record) -> case decodeFenceRecord (protectedRecordBytes record) of
                    Just (FenceObserved, epoch) -> Right (FenceEpoch epoch)
                    Just (phase, _) -> Left (SessionFenceUnsettled phase)
                    Nothing -> Left (SessionRecordCorrupt "fence")

fenceRecord :: FencePhase -> Word64 -> ByteString
fenceRecord phase epoch = fenceRecordWithPrior phase epoch Nothing

-- | An unsettled rotation also records the Observed epoch it supersedes.
fenceRecordWithPrior :: FencePhase -> Word64 -> Maybe Word64 -> ByteString
fenceRecordWithPrior phase epoch prior =
    encodeFields ([fencePhaseText phase, Text.pack (show epoch)] <> maybe [] (\value -> [Text.pack (show value)]) prior)

-- | The superseded Observed epoch an unsettled rotation recorded, if any.
decodeFencePrior :: ByteString -> Maybe Word64
decodeFencePrior raw = case decodeFields raw of
    [_, _, prior] -> readWord prior
    _ -> Nothing

fencePhaseText :: FencePhase -> Text
fencePhaseText FenceIntentRecorded = "FenceIntentRecorded"
fencePhaseText FenceOutcomeUnknown = "FenceOutcomeUnknown"
fencePhaseText FenceObserved = "FenceObserved"

decodeFenceRecord :: ByteString -> Maybe (FencePhase, Word64)
decodeFenceRecord raw = case decodeFields raw of
    [phase, epoch] -> (,) <$> parsePhase phase <*> readWord epoch
    [phase, epoch, _prior] -> (,) <$> parsePhase phase <*> readWord epoch
    _ -> Nothing
  where
    parsePhase "FenceIntentRecorded" = Just FenceIntentRecorded
    parsePhase "FenceOutcomeUnknown" = Just FenceOutcomeUnknown
    parsePhase "FenceObserved" = Just FenceObserved
    parsePhase _ = Nothing

-- ---------------------------------------------------------------------------
-- Recovery classification

{- | The total discriminator every recorded operation phase falls into.

Totality is the point: recovery must decide something for every phase the
journal can hold, including a phase it does not recognise, and the decision
determines whether that operation may receive effect authority again.
-}
data OperationDisposition
    = -- | unresolved outcome, absent record, or unrecognised phase
      UnknownDisposition
    | -- | a pre-call phase; may receive current-fence prepare authority
      Continuable
    | {- | an already-observed phase on the closed retry whitelist; may receive
      fenced same-key retry authority only
      -}
      FencedRetryable
    | -- | no further backend effect authority; not evidence of a durable commit
      Settled
    | -- | a terminal branch (foreign, refused, unexpected); no effect authority
      TerminalDisposition
    deriving (Eq, Show)

-- | Canonical phase names written by reconciliation and session recovery.
data RecordedPhase
    = IntentRecorded
    | ReservationOutcomeUnknown
    | ReservationAbsent
    | ReservationRetryFenced
    | Reserved
    | EffectOutcomeUnknown
    | EffectBindingPending
    | EffectAbsent
    | EffectRetryFenced
    | ObservedManaged
    | ObservedForeign
    | Committed
    | TeardownOutcomeUnknown
    | TeardownObservedForeign
    | Released
    | AdoptionIntentRecorded
    | AdoptionOutcomeUnknown
    | AdoptionObservedManaged
    | AdoptionObservedAbsent
    | AdoptionRetryFenced
    | AdoptionObservedForeign
    | AdoptionRefused
    | AdoptionCommitted
    | AdoptionTeardownOutcomeUnknown
    | AdoptionTeardownObservedForeign
    | AdoptionReleased
    | RepairIntentRecorded
    | RepairEffectOutcomeUnknown
    | RepairObservedOriginal
    | RepairRetryFenced
    | RepairObservedTarget
    | RepairObservedAbsent
    | RepairObservedUnexpected
    | RepairObservedForeign
    | RepairCommitted
    | PhaseIntentRecorded
    | PhaseEffectOutcomeUnknown
    | PhaseObservedFrom
    | PhaseRetryFenced
    | PhaseObservedTo
    | PhaseObservedAbsent
    | PhaseObservedUnexpected
    | PhaseObservedForeign
    | PhaseCommitted
    | -- A definite step non-success cannot be retried by a successor.
      StepObservedTerminal
    | -- The original run is gone; a successor cannot inherit its authority.
      RecoveryAbandoned
    deriving (Eq, Show, Enum, Bounded)

decodeRecordedPhase :: Text -> Maybe RecordedPhase
decodeRecordedPhase raw =
    lookup raw [(Text.pack (show phase), phase) | phase <- [minBound .. maxBound]]

{- | Classify a canonical recorded phase name.

The six continuable phases may receive current-fence prepare authority. The
closed retry whitelist contains reservation/effect absence, adoption absence,
repair-original and managed-phase-from observations, plus their explicit fenced
retry states. Ordinary and adopted same-identity teardown return to 'Committed'
and 'AdoptionCommitted', respectively; both classify as 'Settled'.

Known unresolved outcomes each explicitly yield 'UnknownDisposition'; text that
does not decode reaches that disposition separately. Successful observations,
commits and releases are 'Settled': this grants no further backend effect
authority and does not itself prove a durable ownership commit. Foreign,
refused, absent-target and unexpected terminal branches grant no effect
authority either.
-}
classifyRecordedPhase :: Text -> OperationDisposition
classifyRecordedPhase phase = case decodeRecordedPhase phase of
    Nothing -> UnknownDisposition
    Just recorded -> recordedPhaseDisposition recorded

recordedPhaseDisposition :: RecordedPhase -> OperationDisposition
recordedPhaseDisposition phase = case phase of
    IntentRecorded -> Continuable
    ReservationOutcomeUnknown -> UnknownDisposition
    ReservationAbsent -> FencedRetryable
    ReservationRetryFenced -> Continuable
    Reserved -> Continuable
    EffectOutcomeUnknown -> UnknownDisposition
    EffectBindingPending -> UnknownDisposition
    EffectAbsent -> FencedRetryable
    EffectRetryFenced -> FencedRetryable
    ObservedManaged -> Settled
    ObservedForeign -> TerminalDisposition
    Committed -> Settled
    TeardownOutcomeUnknown -> UnknownDisposition
    TeardownObservedForeign -> TerminalDisposition
    Released -> Settled
    AdoptionIntentRecorded -> Continuable
    AdoptionOutcomeUnknown -> UnknownDisposition
    AdoptionObservedManaged -> Settled
    AdoptionObservedAbsent -> FencedRetryable
    AdoptionRetryFenced -> FencedRetryable
    AdoptionObservedForeign -> TerminalDisposition
    AdoptionRefused -> TerminalDisposition
    AdoptionCommitted -> Settled
    AdoptionTeardownOutcomeUnknown -> UnknownDisposition
    AdoptionTeardownObservedForeign -> TerminalDisposition
    AdoptionReleased -> Settled
    RepairIntentRecorded -> Continuable
    RepairEffectOutcomeUnknown -> UnknownDisposition
    RepairObservedOriginal -> FencedRetryable
    RepairRetryFenced -> FencedRetryable
    RepairObservedTarget -> Settled
    RepairObservedAbsent -> TerminalDisposition
    RepairObservedUnexpected -> TerminalDisposition
    RepairObservedForeign -> TerminalDisposition
    RepairCommitted -> Settled
    PhaseIntentRecorded -> Continuable
    PhaseEffectOutcomeUnknown -> UnknownDisposition
    PhaseObservedFrom -> FencedRetryable
    PhaseRetryFenced -> FencedRetryable
    PhaseObservedTo -> Settled
    PhaseObservedAbsent -> TerminalDisposition
    PhaseObservedUnexpected -> TerminalDisposition
    PhaseObservedForeign -> TerminalDisposition
    PhaseCommitted -> Settled
    StepObservedTerminal -> TerminalDisposition
    RecoveryAbandoned -> TerminalDisposition

-- | What a recovery sweep settled.
data RecoveredSessions = RecoveredSessions
    { recoveredSessionCount :: Int
    , recoveredContinuableCount :: Int
    }
    deriving (Eq, Show)

{- | Close every Open session for this plan, classifying each of its operations.

This is what a new invocation runs before it may open its own session. It is
deliberately total over recorded phases: an operation whose phase this binary
does not recognise is 'UnknownDisposition' and blocks admission rather than
being swept as though it were finished.
-}
recoverAbandonedSessions ::
    ProtectedSession session ->
    Text ->
    IO (Either SessionError RecoveredSessions)
recoverAbandonedSessions session planDigest = do
    coordinator <- ensureCoordinator session planDigest
    case coordinator of
        Left failure -> pure (Left failure)
        Right initialPermit -> do
            listed <- openSessionsFor session planDigest
            case listed of
                Left failure -> pure (Left failure)
                Right sessions -> do
                    recovered <-
                        foldM
                            step
                            (Right (RecoveredSessions 0 0, initialPermit))
                            (sort sessions)
                    pure (fst <$> recovered)
  where
    step (Left failure) _ = pure (Left failure)
    step (Right (acc, permit)) sid = do
        counted <- classifySessionOperations session planDigest sid
        case counted of
            Left failure -> pure (Left failure)
            Right continuable -> case sessionKey planDigest sid of
                Left failure -> pure (Left failure)
                Right key -> do
                    observed <- readSessionRecord session planDigest sid
                    case observed of
                        Left failure -> pure (Left failure)
                        Right Nothing -> pure (Right (acc, permit))
                        Right (Just (record, state))
                            | not (sessionRecordIsOpen state) -> pure (Right (acc, permit))
                            | otherwise -> do
                                members <- sessionOperationNames session planDigest sid state
                                case members of
                                    Left failure -> pure (Left failure)
                                    Right names -> do
                                        closed <-
                                            runTransaction
                                                session
                                                planDigest
                                                permit
                                                TxnCloseSession
                                                [ sessionTransactionTarget
                                                    key
                                                    (Just record)
                                                    (encodeSessionRecord False (sessionRecordMarker state) names)
                                                ]
                                        pure $ case closed of
                                            Left failure -> Left failure
                                            Right nextPermit ->
                                                Right
                                                    ( RecoveredSessions
                                                        { recoveredSessionCount =
                                                            recoveredSessionCount acc + 1
                                                        , recoveredContinuableCount =
                                                            recoveredContinuableCount acc + continuable
                                                        }
                                                    , nextPermit
                                                    )

classifySessionOperations ::
    ProtectedSession session ->
    Text ->
    SessionId ->
    IO (Either SessionError Int)
classifySessionOperations session planDigest sid = do
    observedSession <- readSessionRecord session planDigest sid
    case observedSession of
        Left failure -> pure (Left failure)
        Right Nothing -> pure (Right 0)
        Right (Just (_, state)) -> do
            names <- sessionOperationNames session planDigest sid state
            case names of
                Left failure -> pure (Left failure)
                Right operationNames -> foldM step (Right 0) operationNames
  where
    step (Left failure) _ = pure (Left failure)
    step (Right acc) name = case operationKeyFor planDigest sid name of
        Left failure -> pure (Left failure)
        Right key -> do
            observed <- readTransactionRecord session key
            pure $ case observed of
                Left failure -> Left (transactionFailure failure)
                Right Nothing -> Left (SessionOperationUnregistered name)
                Right (Just record) ->
                    case classifyRecordedPhase (phaseTextOf (transactionRecordPayload record)) of
                        UnknownDisposition ->
                            Left
                                ( SessionUnclassifiedPhase
                                    name
                                    (phaseTextOf (transactionRecordPayload record))
                                )
                        Continuable -> Right (acc + 1)
                        _ -> Right acc

-- ---------------------------------------------------------------------------
-- Abandoned-run recovery admission

{- | The exact set of permits the old broker generation could still be holding,
proved fenced out.

Its constructor is private and it carries the /enumerated/ operation keys rather
than a count, because § EE requires recovery to consume "the exact old-permit
fence set in a protected exact-set fold". A caller cannot present a set it chose:
'fenceOldPermits' reads the set out of the store and rotates the fence in the
same protected entry, so the set named here is exactly the set the rotation
superseded.

The two epochs describe this call's fresh rotation. @from@ is the Observed
epoch after any existing proposal has been settled; @to@ is the epoch the
prepare gate now demands. Older generations fail the live-epoch comparison.
-}
type role OldPermitsFenced nominal nominal nominal

data OldPermitsFenced session scope planId
    = OldPermitsFenced Text Word64 Word64 [(Text, Text)]

instance Show (OldPermitsFenced session scope planId) where
    show (OldPermitsFenced plan from to keys) =
        "OldPermitsFenced "
            <> show plan
            <> " "
            <> show from
            <> " -> "
            <> show to
            <> " "
            <> show keys

-- | The plan digest this fencing was taken over.
oldPermitsFencedPlanDigest :: OldPermitsFenced session scope planId -> Text
oldPermitsFencedPlanDigest (OldPermitsFenced plan _ _ _) = plan

-- | The Observed epoch superseded by this call's fresh rotation.
oldPermitsFencedFrom :: OldPermitsFenced session scope planId -> Word64
oldPermitsFencedFrom (OldPermitsFenced _ from _ _) = from

-- | The epoch the prepare gate now demands.
oldPermitsFencedTo :: OldPermitsFenced session scope planId -> Word64
oldPermitsFencedTo (OldPermitsFenced _ _ to _) = to

{- | The exact operation keys that were still able to receive authority under the
superseded epoch, in sorted order.
-}
oldPermitsFencedOperations :: OldPermitsFenced session scope planId -> [Text]
oldPermitsFencedOperations (OldPermitsFenced _ _ _ members) = map snd members

{- | The same set as @(sessionId, operationKey)@ pairs, so an interpreter can
check that an operation holding authority was fenced under its own session.
-}
oldPermitsFencedMembers :: OldPermitsFenced session scope planId -> [(Text, Text)]
oldPermitsFencedMembers (OldPermitsFenced _ _ _ members) = members

{- | Fence out every permit the abandoned generation could still be holding.

The order is the whole of the guarantee:

1. the fence protocol is /settled/ first. A run killed between proposing an epoch
   and observing it leaves @FenceIntentRecorded@ or @FenceOutcomeUnknown@, and
   § EE names that "an explicit recovery state" whose stable protocol recovery
   completes idempotently rather than proposing a fresh epoch beside it.
   'establishInitialFence' is exactly that completion: it resumes the persisted
   proposal, and only an absent record starts at 1;
2. the outstanding set is enumerated /before/ the rotation, so it is the set
   issued under the epoch being superseded rather than whatever survives it;
3. only then is the fence rotated. A permit minted under @from@ now fails
   'withPreparedGate''s equality check against the live epoch, so a delayed
   backend call from the dead run cannot land as though it were current.

An operation already at a settled or terminal phase is not a member: it holds no
authority to fence. The membership test is 'classifyRecordedPhase', so the set
here and the set the prepare gate would admit cannot drift apart.
-}
fenceOldPermits ::
    ProtectedSession session ->
    ProjectPermit scope planId ->
    IO (Either SessionError (OldPermitsFenced session scope planId))
fenceOldPermits session permit = do
    -- A resumed interrupted rotation reports the last Observed epoch a delayed
    -- permit can still carry, not the proposal that never settled.
    interrupted <- interruptedRotationPrior session planDigest
    settled <- establishInitialFence session permit 1
    case settled of
        Left failure -> pure (Left failure)
        Right (FenceEpoch settledFrom) -> do
            let from = maybe settledFrom id interrupted
            outstanding <- outstandingOperationMembers session planDigest
            case outstanding of
                Left failure -> pure (Left failure)
                Right keys -> do
                    rotated <- rotateFence session permit (FenceEpoch settledFrom :: FenceEpoch scope planId)
                    pure $ case rotated of
                        Left failure -> Left failure
                        Right (FenceEpoch to) -> Right (OldPermitsFenced planDigest from to keys)
  where
    planDigest = projectPermitPlanDigest permit

interruptedRotationPrior :: ProtectedSession session -> Text -> IO (Maybe Word64)
interruptedRotationPrior session planDigest = case fenceKey planDigest of
    Left _ -> pure Nothing
    Right key -> do
        observed <- readProtectedRecord session key
        pure $ case observed of
            Right (Just record) -> case decodeFenceRecord (protectedRecordBytes record) of
                Just (phase, _) | phase /= FenceObserved -> decodeFencePrior (protectedRecordBytes record)
                _ -> Nothing
            _ -> Nothing

{- | Every operation record of this plan whose recorded phase can still receive
effect authority, named by its own operation key.

This walks the store's own key space rather than any session's declared
membership: an operation whose session record was lost is still an outstanding
permit, and a fence set derived from membership would silently omit it.
-}
outstandingOperationMembers ::
    ProtectedSession session ->
    Text ->
    IO (Either SessionError [(Text, Text)])
outstandingOperationMembers session planDigest = do
    enumerated <- enumerateOperationRecords session planDigest
    pure (fmap (sort . outstanding) enumerated)
  where
    outstanding records =
        [(sid, opKey) | (disposition, opKey, sid) <- records, holdsAuthority disposition]

    holdsAuthority disposition = case disposition of
        Settled -> False
        TerminalDisposition -> False
        _ -> True

{- | Every operation record of this plan, as
@(disposition, operationKey, sessionId)@ triples read out of the store's key
space.
-}
enumerateOperationRecords ::
    ProtectedSession session ->
    Text ->
    IO (Either SessionError [(OperationDisposition, Text, Text)])
enumerateOperationRecords session planDigest = do
    observed <- readNamedOperationRecords session planDigest
    pure (map describe <$> observed)
  where
    describe (record, operation, sid) =
        (classifyRecordedPhase (phaseTextOf (transactionRecordPayload record)), operation, sid)

{- | A terminal step refusal did not commit a resource. Any unresolved or
successful attempt still requires the matching record during recovery.
-}
readPotentialResourceAcquisitions :: ProtectedSession session -> Text -> IO (Either SessionError [Text])
readPotentialResourceAcquisitions session planDigest =
    fmap (potential <$>) (readNamedOperationRecords session planDigest)
  where
    potential records =
        [operation | (record, operation, _) <- records, phaseTextOf (transactionRecordPayload record) /= "StepObservedTerminal"]

{- | Read the already committed ownership outcomes in the plan journal.
Transaction stamps order superseding outcomes across sessions.
-}
readCommittedResourceDispositions ::
    ProtectedSession session ->
    Text ->
    IO (Either SessionError (Map.Map Text Bool))
readCommittedResourceDispositions session planDigest = do
    coordinator <- ensureCoordinator session planDigest
    case coordinator of
        Left failure -> pure (Left failure)
        Right _ -> do
            observed <- readNamedOperationRecords session planDigest
            pure $ observed >>= Map.traverseWithKey settlement . Map.fromListWith newest . committed
  where
    committed records =
        [ (operation, (transactionRecordStamp record, owned, False))
        | (record, operation, _) <- records
        , Just owned <- [committedDisposition (phaseTextOf (transactionRecordPayload record))]
        ]
    newest a@(stamp, owned, ambiguous) b@(prior, priorOwned, priorAmbiguous) =
        case compare stamp prior of
            LT -> b
            GT -> a
            EQ -> (stamp, owned, ambiguous || priorAmbiguous || owned /= priorOwned)
    settlement operation (_, owned, ambiguous)
        | ambiguous = Left (SessionRecordCorrupt ("ambiguous resource disposition at " <> operation))
        | otherwise = Right owned

    committedDisposition phase = case decodeRecordedPhase phase of
        Just Committed -> Just True
        Just AdoptionCommitted -> Just True
        Just RepairCommitted -> Just True
        Just PhaseCommitted -> Just True
        Just Released -> Just False
        Just AdoptionReleased -> Just False
        _ -> Nothing

readNamedOperationRecords ::
    ProtectedSession session ->
    Text ->
    IO (Either SessionError [(TransactionRecord, Text, Text)])
readNamedOperationRecords session planDigest = do
    listed <- listProtectedRecords session
    case (listed, operationKeyNamespace planDigest) of
        (Left failure, _) -> pure (Left (SessionStoreFailure failure))
        (_, Left failure) -> pure (Left failure)
        (Right keys, Right namespace) ->
            foldM step (Right []) [raw | raw <- map recordKeyText keys, namespace `Text.isPrefixOf` raw]
  where
    step (Left failure) _ = pure (Left failure)
    step (Right acc) raw = do
        observed <- readOperationRecordAt session planDigest raw
        pure $ case observed of
            Left failure -> Left failure
            Right Nothing -> Right acc
            Right (Just record) -> Right (record : acc)

{- | The @op.\<digest\>.@ prefix every one of this plan's operation records sits
under.
-}
operationKeyNamespace :: Text -> Either SessionError Text
operationKeyNamespace planDigest = do
    _ <- recordName planDigest
    let digest = sha256Hex (TextEncoding.encodeUtf8 planDigest)
    pure ("op." <> digest <> ".")

{- | Read one operation record by its raw store key and persisted owner.

Record-name components may themselves contain dots: namespaces use @.@ and
relation paths use @..@. The payload's session identity determines the exact
prefix; the whole remaining suffix denotes the operation. Re-encoding both
identities must reproduce the observed key before either is admitted.
-}
readOperationRecordAt ::
    ProtectedSession session ->
    Text ->
    Text ->
    IO (Either SessionError (Maybe (TransactionRecord, Text, Text)))
readOperationRecordAt session planDigest raw = case keyFor raw of
    Left failure -> pure (Left failure)
    Right key -> do
        observed <- readTransactionRecord session key
        pure $ case observed of
            Left failure -> Left (transactionFailure failure)
            Right Nothing -> Right Nothing
            Right (Just record) -> do
                let payload = transactionRecordPayload record
                (sid, opKey) <- identities payload
                Right (Just (record, opKey, sid))
  where
    corrupt = SessionRecordCorrupt ("operation ownership at " <> raw)
    identities payload = case decodeFields payload of
        _phase : sid : _ -> do
            prefix <- operationPrefixFor planDigest (SessionId sid)
            suffix <- maybe (Left corrupt) Right (Text.stripPrefix prefix raw)
            let opKey = recordIdentity suffix
            expected <- operationKeyFor planDigest (SessionId sid) opKey
            if recordKeyText expected == raw
                then Right (sid, opKey)
                else Left corrupt
        _ -> Left corrupt

{- | One session as the manifest observed it, with the operation set the /store/
holds for it rather than the set the session record claims.
-}
data ManifestSession = ManifestSession
    { manifestSessionId :: SessionId
    , manifestSessionIsOpen :: Bool
    , manifestSessionGeneration :: Maybe Word64
    , manifestSessionOperations :: [Text]
    }
    deriving (Eq, Show)

{- | A manifest pairing the plan's independently enumerated complete session set
with its independently enumerated complete operation set.

"Independently" is the load-bearing word. The session set comes from the
@session.\<digest\>.@ key space and the operation set from the
@op.\<digest\>.@ key space; neither is derived from the other. The pairing is
then /checked/ rather than assumed, which is what makes a wrong membership a
refusal instead of an unnoticed divergence.

A zero-operation Open session is a required member (§ EE) — it is precisely what
a run killed immediately after 'openOperationSession' leaves behind, and a
manifest that dropped it would let the next admission believe the plan had no
outstanding session.
-}
type role VerifiedSessionManifest nominal nominal nominal

data VerifiedSessionManifest session scope planId
    = VerifiedSessionManifest Text [ManifestSession]

instance Show (VerifiedSessionManifest session scope planId) where
    show (VerifiedSessionManifest plan sessions) =
        "VerifiedSessionManifest " <> show plan <> " " <> show (length sessions)

-- | The plan digest this manifest was taken over.
manifestPlanDigest :: VerifiedSessionManifest session scope planId -> Text
manifestPlanDigest (VerifiedSessionManifest plan _) = plan

-- | Every session of the plan, in sorted identity order.
manifestSessions :: VerifiedSessionManifest session scope planId -> [ManifestSession]
manifestSessions (VerifiedSessionManifest _ sessions) = sessions

-- | How many operations the paired complete operation set holds.
manifestOperationCount :: VerifiedSessionManifest session scope planId -> Int
manifestOperationCount = sum . map (length . manifestSessionOperations) . manifestSessions

{- | Read an operation only if it belongs to the current complete manifest.
The phase is descriptive evidence: callers must separately authenticate the
session's lineage and hold the authority needed to act on it.
-}
readManifestOperationPhase :: ProtectedSession session -> Text -> SessionId -> Text -> IO (Either SessionError (Maybe Text))
readManifestOperationPhase session planDigest sid operation = do
    observed <- verifySessionManifest session planDigest
    case observed of
        Left failure -> pure (Left failure)
        Right manifest -> case [member | member <- manifestSessions manifest, manifestSessionId member == sid] of
            [] -> pure (Right Nothing)
            [member]
                | operation `notElem` manifestSessionOperations member -> pure (Right Nothing)
                | otherwise -> case operationKeyFor planDigest sid operation of
                    Left failure -> pure (Left failure)
                    Right key -> do
                        current <- readTransactionRecord session key
                        pure $ case current of
                            Left failure -> Left (transactionFailure failure)
                            Right Nothing -> Left (SessionManifestOrphanOperation operation (sessionIdText sid))
                            Right (Just record) -> Right (Just (phaseTextOf (transactionRecordPayload record)))
            _ -> pure (Left (SessionRecordCorrupt "duplicate manifest session"))

{- | Record the exact root-local result while its prepared gate is live.
The journal acknowledgement follows this write under the same protected
entry; an interrupted write alone is not a settled operation.
-}
recordRootOperationOutcome ::
    ProtectedSession session ->
    OperationSession scope planId ->
    PreparedGate ->
    ProjectPermit scope planId ->
    Text ->
    Text ->
    IO (Either SessionError ())
recordRootOperationOutcome session sess gate permit kind detail
    | kind `notElem` ["released", "foreign", "refused", "failed"] =
        pure (Left (SessionRecordCorrupt "root operation outcome kind"))
    | otherwise = do
        valid <- validatePreparedGateForSettlementKernel session sess gate permit
        case valid of
            Left failure -> pure (Left failure)
            Right () ->
                publishRootOperationOutcome session (sessionPlanDigest sess) (sessionRecordId sess) (preparedGateOperation gate) kind detail

publishRootOperationOutcome ::
    ProtectedSession session -> Text -> SessionId -> Text -> Text -> Text -> IO (Either SessionError ())
publishRootOperationOutcome session plan sid operation kind detail =
    case rootOperationOutcomeKey plan sid operation of
        Left failure -> pure (Left failure)
        Right key -> do
            let bytes = encodeFields ["v1", kind, detail]
            written <- compareAndSwapProtectedRecord session key ExpectAbsent bytes
            case written of
                Left failure -> pure (Left (SessionStoreFailure failure))
                Right version
                    | recordVersionWord version /= 1 -> pure (Left (SessionRecordCorrupt "root operation outcome version"))
                    | otherwise -> do
                        observed <- readProtectedRecord session key
                        pure $ case observed of
                            Left failure -> Left (SessionStoreFailure failure)
                            Right (Just record)
                                | recordVersionWord (protectedRecordVersion record) == 1
                                , protectedRecordBytes record == bytes ->
                                    Right ()
                            _ -> Left (SessionRecordCorrupt "root operation outcome readback")

{- | Restore the detail-free result of a released attempt. The recovery
entry checks the independent receipt for the session and operation first.
-}
publishLegacyRootReleaseKernel ::
    ProtectedSession session -> Text -> SessionId -> Text -> IO (Either SessionError ())
publishLegacyRootReleaseKernel session plan sid operation = do
    phase <- readManifestOperationPhase session plan sid operation
    case phase of
        Right (Just "Released") -> do
            prior <- readRootOperationOutcome session plan sid operation
            case prior of
                Left failure -> pure (Left failure)
                Right Nothing -> publishRootOperationOutcome session plan sid operation "released" ""
                Right (Just ("released", "")) -> pure (Right ())
                Right _ -> pure (Left (SessionRecordCorrupt "legacy root release outcome conflicts"))
        Left failure -> pure (Left failure)
        Right _ -> pure (Left (SessionRecordCorrupt "legacy root release has no acknowledged operation"))

{- | Read a root outcome only when its paired operation has the matching
acknowledged phase. A detail row on its own never proves settlement.
-}
readRootOperationOutcome ::
    ProtectedSession session -> Text -> SessionId -> Text -> IO (Either SessionError (Maybe (Text, Text)))
readRootOperationOutcome session planDigest sid operation = do
    phase <- readManifestOperationPhase session planDigest sid operation
    case phase of
        Left failure -> pure (Left failure)
        Right Nothing -> pure (Right Nothing)
        Right (Just recordedPhase) -> case rootOperationOutcomeKey planDigest sid operation of
            Left failure -> pure (Left failure)
            Right key -> do
                observed <- readProtectedRecord session key
                pure $ case observed of
                    Left failure -> Left (SessionStoreFailure failure)
                    Right Nothing -> Right Nothing
                    Right (Just record) -> case decodeFields (protectedRecordBytes record) of
                        "v1" : kind : detailFields@(_ : _)
                            | recordVersionWord (protectedRecordVersion record) == 1
                            , Just recordedPhase == outcomePhase kind ->
                                let detail = Text.intercalate "\t" detailFields
                                 in if protectedRecordBytes record == encodeFields ["v1", kind, detail]
                                        then Right (Just (kind, detail))
                                        else Left (SessionRecordCorrupt "root operation outcome bytes")
                        _ -> Left (SessionRecordCorrupt "root operation outcome record")
  where
    outcomePhase "released" = Just "Released"
    outcomePhase "foreign" = Just "ObservedForeign"
    outcomePhase "refused" = Just "StepObservedTerminal"
    outcomePhase "failed" = Just "StepObservedTerminal"
    outcomePhase _ = Nothing

rootOperationOutcomeKey :: Text -> SessionId -> Text -> Either SessionError RecordKey
rootOperationOutcomeKey planDigest sid operation =
    keyFor ("root-outcome." <> sha256Hex (encodeFields (map (sha256Hex . TextEncoding.encodeUtf8) [planDigest, sessionIdText sid, operation])))

{- | A descriptive snapshot of one unresolved operation from a verified complete
manifest. Its version and exact payload must be rechecked before any later
recovery write; the snapshot itself grants no authority to observe or mutate.
-}
data UnresolvedOperation = UnresolvedOperation Text SessionId Text Text Word64 ByteString

unresolvedOperationFields :: UnresolvedOperation -> (Text, SessionId, Text, Text, Word64, ByteString)
unresolvedOperationFields (UnresolvedOperation plan sid operation phase version payload) =
    (plan, sid, operation, phase, version, payload)

-- | The attempt an unresolved row records, or 'Nothing' when its fields name none.
unresolvedOperationAttempt :: UnresolvedOperation -> Maybe Word64
unresolvedOperationAttempt (UnresolvedOperation _ _ _ _ _ payload) = recordedAttempt payload

{- | The recovery preflight's refusal for one plan, naming the admitted answer
of the operation's declared recovery observer when the root obtained one. The
answer is descriptive: it settles nothing, and the refusal stands.
-}
describeUnresolvedRefusal :: Text -> [((Text, Text), Text)] -> SessionError -> String
describeUnresolvedRefusal planDigest observed failure = case failure of
    SessionUnclassifiedPhase operation _
        | Just answer <- lookup (planDigest, operation) observed ->
            sessionErrorMessage failure
                <> "; its recovery observer reported "
                <> Text.unpack answer
                <> ", which recovery does not yet settle"
    _ -> sessionErrorMessage failure

-- | A declared recovery observer's admitted answer about one unresolved operation.
data RecoveryVerdict
    = RecoveryVerdictAbsent
    | RecoveryVerdictPresent Text
    | RecoveryVerdictForeign Text
    | RecoveryVerdictInconclusive Text
    deriving (Eq, Show)

{- | Record an admitted recovery observation over one unresolved operation.

Only a proven absence is recorded, and only over an exact snapshot: the plan's
manifest still lists the operation in an open session, the operation record has
the snapshot's version and bytes, its phase is a recognised outcome-unknown
phase whose absence is fenced-retryable (effect, reservation or adoption), its attempt is the observed one, and the plan's
current fence is the one the row was written under. The successor is that
family's absence phase at the same session, fence and attempt, so the recorded
session interpreter then abandons it as fenced-retryable under its new fence.
Managed presence, a foreign effect and an inconclusive answer refuse without
writing: each needs its own ownership proof. A replayed or stale snapshot finds
another version and refuses. The caller holds the current broker.
-}
recordRecoveryObservation :: ProtectedSession session -> UnresolvedOperation -> Word64 -> RecoveryVerdict -> IO (Either SessionError ())
recordRecoveryObservation session (UnresolvedOperation planDigest sid operation phase version payload) attempt verdict =
    case (verdict, absenceSuccessor) of
        (RecoveryVerdictAbsent, Just successor) -> settle successor
        (RecoveryVerdictAbsent, Nothing) -> refuse "recovery observation: no absence successor"
        (RecoveryVerdictPresent _, _) -> refuse "recovery observation: managed presence needs its ownership proof"
        (RecoveryVerdictForeign _, _) -> refuse "recovery observation: a foreign effect is not settled"
        (RecoveryVerdictInconclusive _, _) -> refuse "recovery observation: an inconclusive answer is not settled"
  where
    refuse = pure . Left . SessionOutcomePhaseRefused operation phase
    absenceSuccessor = case decodeRecordedPhase phase of
        Just EffectOutcomeUnknown -> Just EffectAbsent
        Just ReservationOutcomeUnknown -> Just ReservationAbsent
        Just AdoptionOutcomeUnknown -> Just AdoptionObservedAbsent
        -- Repair, managed-phase and teardown absences are terminal or mean
        -- release; each follows its own family's proof, not this one.
        _ -> Nothing
    settle successor = do
        observed <- verifySessionManifest session planDigest
        case observed of
            Left failure -> pure (Left failure)
            Right manifest -> case [member | member <- manifestSessions manifest, manifestSessionId member == sid] of
                [member]
                    | not (manifestSessionIsOpen member) -> pure (Left (SessionNotOpen sid))
                    | operation `notElem` manifestSessionOperations member ->
                        pure (Left (SessionOperationUnregistered operation))
                    | otherwise -> checkRecord successor
                _ -> pure (Left (SessionNotOpen sid))
    checkRecord successor = case operationKeyFor planDigest sid operation of
        Left failure -> pure (Left failure)
        Right key -> do
            current <- readTransactionRecord session key
            case current of
                Left failure -> pure (Left (transactionFailure failure))
                Right Nothing -> pure (Left (SessionOperationUnregistered operation))
                Right (Just record)
                    | transactionVersionOf record /= version ->
                        pure (Left (SessionStaleJournalVersion version (transactionVersionOf record)))
                    | transactionRecordPayload record /= payload ->
                        pure (Left (SessionPreparedGateMismatch "unresolved operation bytes"))
                    | not (isOutcomeUnknownPhase phase) ->
                        refuse "recovery observation"
                    | otherwise -> case recordedOperationNumbers payload of
                        Nothing -> pure (Left (SessionRecordCorrupt "operation record"))
                        Just (recordedFence, recordedAttemptNumber)
                            | recordedAttemptNumber /= attempt ->
                                refuse "recovery observation of another attempt"
                            | otherwise -> do
                                fence <- currentFenceAtDigest session planDigest
                                case fence of
                                    Left failure -> pure (Left failure)
                                    Right (FenceEpoch liveFence)
                                        | liveFence /= recordedFence ->
                                            pure (Left (SessionFenceSuperseded recordedFence liveFence))
                                        | otherwise -> write key record successor recordedFence
    write key record successor fence = do
        opened <- openProjectJournal session planDigest
        case opened of
            Left failure -> pure (Left failure)
            Right (ProjectPermit _ permit) -> do
                written <-
                    runTransaction
                        session
                        planDigest
                        permit
                        TxnAcknowledgeOutcome
                        [ operationTransactionTarget
                            key
                            (Just record)
                            ( encodeFields
                                [ Text.pack (show successor)
                                , sessionIdText sid
                                , Text.pack (show fence)
                                , Text.pack (show attempt)
                                ]
                            )
                        ]
                pure (() <$ written)

{- | Commit an exact rooted reverse checkpoint to its old operation and resource.
The private checkpoint reader joins the original generation, journal session,
and operation fence to the durable attachment before it returns a transition.
The current allocated broker and exclusive protected entry guard both writes.
-}
reconcileAbandonedRootedReleaseKernel ::
    ProtectedSession session ->
    BrokerEpoch brokerGeneration ->
    UnresolvedOperation ->
    (Word64 -> Word64 -> IO (Either SessionError (Maybe (AbandonedRootedRelease session)))) ->
    IO (Either SessionError ())
reconcileAbandonedRootedReleaseKernel session epoch operation checkpoint = do
    prepared <- prepareRecordedRootRelease (<) session epoch operation checkpoint
    either (pure . Left) (maybe (pure (Right ())) id) prepared

{- | Recover an exact checkpoint held by a still-active Production migration
reverse intent under its own allocated broker.
-}
prepareMigrationRootReleaseKernel ::
    ProtectedSession session ->
    BrokerEpoch brokerGeneration ->
    UnresolvedOperation ->
    (Word64 -> Word64 -> IO (Either SessionError (Maybe (AbandonedRootedRelease session)))) ->
    IO (Either SessionError (Maybe (IO (Either SessionError ()))))
prepareMigrationRootReleaseKernel =
    prepareRecordedRootRelease (==)

prepareRecordedRootRelease ::
    (Word64 -> Word64 -> Bool) ->
    ProtectedSession session ->
    BrokerEpoch brokerGeneration ->
    UnresolvedOperation ->
    (Word64 -> Word64 -> IO (Either SessionError (Maybe (AbandonedRootedRelease session)))) ->
    IO (Either SessionError (Maybe (IO (Either SessionError ()))))
prepareRecordedRootRelease generationMatches session epoch (UnresolvedOperation plan sid operation phase version payload) readCheckpoint = do
    live <- validateAllocatedBrokerEpochKernel session epoch
    case live of
        Left failure -> pure (Left (SessionAuthorityFailure failure))
        Right () -> case decodeFields payload of
            ["EffectOutcomeUnknown", recordedSession, rawFence, "1"]
                | phase == "EffectOutcomeUnknown"
                , recordedSession == sessionIdText sid
                , Just fence <- readPositiveWord rawFence
                , rawFence == showWord fence ->
                    checkSession fence
            _ -> pure (Right Nothing)
  where
    checkSession fence = do
        observed <- readSessionRecord session plan sid
        case observed of
            Left failure -> pure (Left failure)
            Right (Just (_, state))
                | sessionRecordIsOpen state
                , Just generation <- readPositiveWord (sessionRecordMarker state)
                , generationMatches generation (brokerEpochWord epoch) -> do
                    members <- sessionOperationNames session plan sid state
                    case members of
                        Left failure -> pure (Left failure)
                        Right names | operation `elem` names -> selectCheckpoint generation fence
                        Right _ -> pure (Left (SessionOperationUnregistered operation))
            Right _ -> pure (Left (SessionNotOpen sid))

    selectCheckpoint generation fence = do
        selected <- readCheckpoint generation fence
        case selected of
            Left failure -> pure (Left failure)
            Right Nothing -> pure (Right Nothing)
            Right (Just proof)
                | (abandonedReleasePlan proof, abandonedReleaseSession proof, abandonedReleaseOperation proof, abandonedReleaseGeneration proof, abandonedReleaseFence proof)
                    /= (plan, sessionIdText sid, operation, generation, fence) ->
                    pure (Left (SessionPreparedGateMismatch "abandoned rooted release coordinates"))
                | otherwise -> do
                    let frame = abandonedReleaseFrame proof
                        predecessor = abandonedReleasePredecessor proof
                        successor = abandonedReleaseSuccessor proof
                    current <- currentFenceAtDigest session plan
                    case current of
                        Left failure -> pure (Left failure)
                        Right (FenceEpoch currentFenceWord)
                            | currentFenceWord < fence -> pure (Left (SessionFenceSuperseded fence currentFenceWord))
                            | otherwise -> case verifyRecoveredResourceReleaseKernel plan frame operation predecessor successor of
                                Left failure -> pure (Left (SessionRecordCorrupt failure))
                                Right () -> pure (Right (Just (reconcile fence proof)))

    reconcile fence proof = case operationKeyFor plan sid operation of
        Left failure -> pure (Left failure)
        Right key -> do
            state <- readProjectJournalState session plan
            case state of
                Left failure -> pure (Left failure)
                Right ClosedProject -> pure (Left (SessionProjectClosed plan))
                Right ClosingProject{} -> pure (Left (SessionProjectClosing plan))
                Right OpenProject -> commit key fence proof

    commit key fence proof = do
        current <- ensureCoordinator session plan
        case current of
            Left failure -> pure (Left failure)
            Right permit -> do
                observed <- readTransactionRecord session key
                case observed of
                    Left failure -> pure (Left (transactionFailure failure))
                    Right Nothing -> pure (Left (SessionOperationUnregistered operation))
                    Right (Just record)
                        | transactionVersionOf record /= version ->
                            pure (Left (SessionStaleJournalVersion version (transactionVersionOf record)))
                        | transactionRecordPayload record /= payload ->
                            pure (Left (SessionPreparedGateMismatch "rooted release operation bytes"))
                        | otherwise -> do
                            persisted <- persistAbandonedRootedReleaseKernel session proof
                            case persisted of
                                Left failure -> pure (Left (SessionRecordCorrupt failure))
                                Right () ->
                                    fmap (fmap (const ())) $
                                        runTransaction
                                            session
                                            plan
                                            permit
                                            TxnAcknowledgeOutcome
                                            [operationTransactionTarget key (Just record) (released fence)]

    released fence = encodeFields ["Released", sessionIdText sid, showWord fence, "1"]

{- | Enumerate unresolved records without changing the store or treating an
unrecognised spelling as an observed result.
-}
findUnresolvedSessionOperations :: ProtectedSession session -> Text -> IO (Either SessionError [UnresolvedOperation])
findUnresolvedSessionOperations session planDigest = do
    observed <- verifySessionManifest session planDigest
    case observed of
        Left failure -> pure (Left failure)
        Right manifest -> do
            checked <- traverse checkMember (manifestSessions manifest)
            pure (concat <$> sequence checked)
  where
    checkMember member = do
        checked <- traverse (checkOperation (manifestSessionId member)) (manifestSessionOperations member)
        pure (concat <$> sequence checked)
    checkOperation sid operation = case operationKeyFor planDigest sid operation of
        Left failure -> pure (Left failure)
        Right key -> do
            current <- readTransactionRecord session key
            pure $ case current of
                Left failure -> Left (transactionFailure failure)
                Right Nothing -> Left (SessionManifestOrphanOperation operation (sessionIdText sid))
                Right (Just record) ->
                    let payload = transactionRecordPayload record
                        phase = phaseTextOf payload
                     in case classifyRecordedPhase phase of
                            UnknownDisposition -> Right [UnresolvedOperation planDigest sid operation phase (transactionVersionOf record) payload]
                            _ -> Right []

{- | Refuse unknown operation phases before a recovery fence can mutate state.
This is a preflight only; it grants no recovery or admission authority.
-}
verifyNoUnknownSessionOperations :: ProtectedSession session -> Text -> IO (Either SessionError ())
verifyNoUnknownSessionOperations session planDigest = do
    unresolved <- findUnresolvedSessionOperations session planDigest
    pure $ do
        records <- unresolved
        case records of
            [] -> Right ()
            UnresolvedOperation _ _ operation phase _ _ : _ -> Left (SessionUnclassifiedPhase operation phase)

{- | Describe the exact closed source-era sessions and their operation records.
This digest is data, not authority; its caller must bind it to a live source.
-}
sourceSessionCommitment :: ProtectedSession session -> Text -> Word64 -> IO (Either SessionError (Int, Text))
sourceSessionCommitment _ _ 0 = pure (Left (SessionRecordCorrupt "source session generation is invalid"))
sourceSessionCommitment session planDigest sourceGeneration = do
    observed <- verifySessionManifest session planDigest
    either (pure . Left) (sourceSessionCommitmentFromManifestKernel session sourceGeneration) observed

-- | Commit only the source members of an already paired manifest.
sourceSessionCommitmentFromManifestKernel ::
    ProtectedSession session ->
    Word64 ->
    VerifiedSessionManifest session scope planId ->
    IO (Either SessionError (Int, Text))
sourceSessionCommitmentFromManifestKernel _ 0 _ =
    pure (Left (SessionRecordCorrupt "source session generation is invalid"))
sourceSessionCommitmentFromManifestKernel session sourceGeneration (VerifiedSessionManifest planDigest members) = do
    rows <- traverse sourceRow members
    pure $ do
        selected <- sequence rows
        let present = [row | Just row <- selected]
            fields = ["root-source-sessions-v1", planDigest, showWord sourceGeneration, Text.pack (show (length present))] <> concat present
        Right (length present, sha256Hex (encodeFields fields))
  where
    sourceRow member = case manifestSessionGeneration member of
        Nothing -> pure (Left (SessionRecordCorrupt "session generation is invalid"))
        Just 0 -> pure (Left (SessionRecordCorrupt "session generation is invalid"))
        Just generation
            | generation > sourceGeneration -> pure (Right Nothing)
            | manifestSessionIsOpen member -> pure (Left (SessionStillOpen (manifestSessionId member)))
            | otherwise -> do
                current <- readSessionRecord session planDigest (manifestSessionId member)
                case current of
                    Left failure -> pure (Left failure)
                    Right Nothing -> pure (Left (SessionManifestMissingRecord (manifestSessionId member)))
                    Right (Just (record, _)) -> do
                        operations <- traverse (operationRow (manifestSessionId member)) (manifestSessionOperations member)
                        pure $ do
                            operationFields <- concat <$> sequence operations
                            Right . Just $
                                [ sha256Hex (TextEncoding.encodeUtf8 (sessionIdText (manifestSessionId member)))
                                , showWord generation
                                , showWord (recordVersionWord (transactionRecordVersion record))
                                , sha256Hex (transactionRecordPayload record)
                                , Text.pack (show (length (manifestSessionOperations member)))
                                ]
                                    <> operationFields
    operationRow sid operation = case operationKeyFor planDigest sid operation of
        Left failure -> pure (Left failure)
        Right key -> do
            current <- readTransactionRecord session key
            pure $ case current of
                Left failure -> Left (transactionFailure failure)
                Right Nothing -> Left (SessionManifestOrphanOperation operation (sessionIdText sid))
                Right (Just record) ->
                    Right
                        [ sha256Hex (TextEncoding.encodeUtf8 operation)
                        , showWord (recordVersionWord (transactionRecordVersion record))
                        , sha256Hex (transactionRecordPayload record)
                        ]

{- | Verify the manifest, refusing every way the two sets can fail to pair.

The refusals are exactly § EE's: a missing record, a duplicate record, and a
wrong membership. Concretely:

* an operation record naming a session with no session record is
  'SessionManifestOrphanOperation' — the operation exists but nothing owns it,
  so no admission may be minted over it;
* two store keys resolving to one session identity is
  'SessionManifestDuplicateSession'. Record names are namespaced, so this needs
  two differently-spelled keys denoting the same identity; it is checked rather
  than assumed impossible because the pairing's correctness rests on the session
  set being a set;
* a session whose record declares a membership different from the operation
  records the store actually holds is 'SessionManifestMembershipMismatch'. The
  enumerated set wins as the truth and the declared one is reported beside it,
  because the declaration is what a killed writer can leave stale.

A session record that predates exact membership declares none; that is not a
mismatch, and its enumerated operations are simply adopted.
-}
verifySessionManifest ::
    ProtectedSession session ->
    -- | plan digest
    Text ->
    IO (Either SessionError (VerifiedSessionManifest session scope planId))
verifySessionManifest session planDigest = case sessionKeyPrefixFor planDigest of
    Left failure -> pure (Left failure)
    Right _ -> do
        coordinator <- ensureCoordinator session planDigest
        either (pure . Left) (const (readSessionManifestKernel session planDigest)) coordinator

readSessionManifestKernel ::
    ProtectedSession session -> Text -> IO (Either SessionError (VerifiedSessionManifest session scope planId))
readSessionManifestKernel session planDigest = case sessionKeyPrefixFor planDigest of
    Left failure -> pure (Left failure)
    Right prefix -> do
        listed <- listProtectedRecords session
        case listed of
            Left failure -> pure (Left (SessionStoreFailure failure))
            Right keys
                | Just repeated <- firstDuplicate (sort (map recordIdentity (recordIdentityComponents prefix keys))) ->
                    pure (Left (SessionManifestDuplicateSession (SessionId repeated)))
                | otherwise -> case recordIdentities prefix keys of
                    Left failure -> pure (Left failure)
                    Right identities -> do
                        enumerated <- enumerateOperationRecords session planDigest
                        case enumerated of
                            Left failure -> pure (Left failure)
                            Right records ->
                                pairEnumeratedSets session planDigest (sort identities) records

{- | Observe only the operation coordinates the rooted release checkpoint can
   match. This preflight makes no project, session, or coordinator write.
-}
readAbandonedRootedReleaseCoordinatesKernel ::
    ProtectedSession session ->
    Text ->
    IO (Either SessionError [(SessionId, Text, Word64, Word64)])
readAbandonedRootedReleaseCoordinatesKernel protected plan = do
    observed <- readSessionManifestKernel protected plan
    case observed of
        Left failure -> pure (Left failure)
        Right manifest -> do
            members <- traverse readMember (manifestSessions manifest)
            pure (concat <$> sequence members)
  where
    readMember member = case manifestSessionGeneration member of
        Nothing -> pure (Right [])
        Just generation -> do
            rows <- traverse (readOperation (manifestSessionId member) generation) (manifestSessionOperations member)
            pure (concat <$> sequence rows)
    readOperation sid generation operation = case operationKeyFor plan sid operation of
        Left failure -> pure (Left failure)
        Right key -> do
            observed <- readTransactionRecord protected key
            pure $ case observed of
                Left failure -> Left (transactionFailure failure)
                Right Nothing -> Left (SessionManifestOrphanOperation operation (sessionIdText sid))
                Right (Just record) -> case decodeFields (transactionRecordPayload record) of
                    ["EffectOutcomeUnknown", owner, rawFence, "1"]
                        | owner == sessionIdText sid
                        , Just fence <- readWord rawFence
                        , fence > 0 ->
                            Right [(sid, operation, generation, fence)]
                    _ -> Right []

{- | Observe the one terminal operation belonging to this rooted coordinate.
   Read-only preflight can observe an open session which already settled its
   operation. Publication also requires the exact source session to be closed.
-}
readLegacyRootedTerminalAttemptKernel ::
    ProtectedSession session ->
    Bool ->
    Text ->
    Text ->
    Text ->
    IO (Either SessionError (SessionId, Word64, Word64, Word64))
readLegacyRootedTerminalAttemptKernel protected requireClosed plan rootedToken operation = do
    observed <- readSessionManifestKernel protected plan
    case observed of
        Left failure -> pure (Left failure)
        Right manifest ->
            case [member | member <- manifestSessions manifest, belongs member] of
                [member]
                    | not requireClosed || not (manifestSessionIsOpen member)
                    , Just generation <- manifestSessionGeneration member
                    , generation > 0 ->
                        readTerminal member generation
                _ -> pure (Left unattributed)
  where
    belongs member =
        prefix `Text.isPrefixOf` sessionIdText (manifestSessionId member)
            && operation `elem` manifestSessionOperations member
    prefix = rootedToken <> "-f"
    unattributed = SessionRecordCorrupt "the legacy rooted settlement has no unique closed terminal attempt"

    readTerminal member generation = case operationKeyFor plan sid operation of
        Left failure -> pure (Left failure)
        Right key -> do
            observed <- readTransactionRecord protected key
            closed <- readSessionRecord protected plan sid
            pure $ do
                row <- either (Left . transactionFailure) Right observed >>= maybe (Left unattributed) Right
                (closedRow, _) <- closed >>= maybe (Left unattributed) Right
                case decodeFields (transactionRecordPayload row) of
                    ["StepObservedTerminal", owner, rawFence, rawAttempt]
                        | owner == sessionIdText sid
                        , owner == prefix <> rawFence
                        , Just fence <- readWord rawFence
                        , fence > 0
                        , Just attempt <- readWord rawAttempt
                        , attempt > 0
                        , Just closedStamp <- transactionRecordStamp closedRow
                        , Just stamp <- transactionRecordStamp row
                        , stamp > 0
                        , if manifestSessionIsOpen member then closedStamp > 0 else closedStamp > stamp
                        , transactionRecordPayload row == encodeFields ["StepObservedTerminal", owner, rawFence, rawAttempt] ->
                            Right (sid, generation, fence, stamp)
                    _ -> Left unattributed
      where
        sid = manifestSessionId member

-- Each replacement comes from the exact receipt and acknowledged operation
-- independently held in the same protected entry.
type role RecoveredSessionGenerations nominal nominal nominal

data RecoveredSessionGenerations session scope planId
    = RecoveredSessionGenerations Text [ClosedLegacySession]

data ClosedLegacySession
    = ClosedLegacySession
        RecordKey
        TransactionRecord
        RecordKey
        TransactionRecord
        RecordKey
        ProtectedRecord
        ByteString

{- | Attribute the old closed recovery marker only to the exact reverse
   invocation that registered its one terminal operation.

   The caller supplies source and target coordinates from the checked durable
   reverse intent. Neither the current broker nor a guessed generation may
   substitute for the generation recorded by the earlier session receipt.
-}
withVerifiedRecoveredSessionGenerationsKernel ::
    ProtectedSession session ->
    Text ->
    Text ->
    Text ->
    Word64 ->
    [(Word64, Text)] ->
    ( VerifiedSessionManifest session scope planId ->
      RecoveredSessionGenerations session scope planId ->
      IO (Either SessionError result)
    ) ->
    IO (Either SessionError result)
withVerifiedRecoveredSessionGenerationsKernel protected project store plan source targets use
    | store /= protectedStoreIdentityText (sessionStoreIdentity protected) =
        pure (Left (corrupt "protected store differs"))
    | otherwise = do
        observed <- readSessionManifestKernel protected plan
        case observed of
            Left failure -> pure (Left failure)
            Right (VerifiedSessionManifest _ members) -> do
                resolved <- traverse attribute members
                case sequence resolved of
                    Left failure -> pure (Left failure)
                    Right pairs ->
                        use
                            (VerifiedSessionManifest plan (map fst pairs))
                            (RecoveredSessionGenerations plan [row | (_, Just row) <- pairs])
  where
    corrupt reason = SessionRecordCorrupt ("legacy recovered session: " <> reason)

    attribute member = case manifestSessionGeneration member of
        Just _ -> pure (Right (member, Nothing))
        Nothing
            | manifestSessionIsOpen member -> pure (Left (corrupt "the session is open"))
            | [operation] <- manifestSessionOperations member -> resolve member operation
            | otherwise -> pure (Left (corrupt "the session has no unique terminal operation"))

    resolve member operation =
        case (sessionKey plan sid, operationKeyFor plan sid operation, receiptCoordinates sid operation) of
            (Right key, Right opKey, Right (receiptKey, namedSession, namedOperation)) -> do
                sessionRow <- readSessionRecord protected plan sid
                operationRow <- readTransactionRecord protected opKey
                receipt <- readProtectedRecord protected receiptKey
                pure $ do
                    (row, _) <- sessionRow >>= maybe (Left (SessionManifestMissingRecord sid)) Right
                    recorded <-
                        either (Left . transactionFailure) Right operationRow
                            >>= maybe (Left (SessionManifestOrphanOperation operation (sessionIdText sid))) Right
                    witness <-
                        either (Left . SessionStoreFailure) Right receipt
                            >>= maybe (Left (corrupt "the exact session receipt is absent")) Right
                    let legacy = encodeSessionRecord False "recovered" [operation]
                        rawOperation = transactionRecordPayload recorded
                        expected generation verb =
                            encodeFields ["v1", project, store, plan, showWord source, showWord generation, verb, namedSession, namedOperation]
                        proven =
                            [ generation
                            | (generation, verb) <- targets
                            , source > 0 && generation > source
                            , verb == "down" || verb == "destroy"
                            , protectedRecordBytes witness == expected generation verb
                            ]
                    case (decodeFields rawOperation, proven) of
                        ([phase, owner, fence, attempt], [generation])
                            | recordVersionWord (protectedRecordVersion witness) == 1
                            , transactionRecordPayload row == legacy
                            , Just closedStamp <- transactionRecordStamp row
                            , Just operationStamp <- transactionRecordStamp recorded
                            , closedStamp > operationStamp && operationStamp > 0
                            , recordVersionWord (transactionRecordVersion row) > 1
                            , phase `elem` ["Released", "ObservedForeign", "StepObservedTerminal"]
                            , owner == sessionIdText sid
                            , maybe False (> 0) (readWord fence)
                            , maybe False (> 0) (readWord attempt)
                            , rawOperation == encodeFields [phase, owner, fence, attempt] ->
                                Right
                                    ( member{manifestSessionGeneration = Just generation}
                                    , Just (ClosedLegacySession key row opKey recorded receiptKey witness (encodeSessionRecord False (showWord generation) [operation]))
                                    )
                        _ -> Left (corrupt "the retained receipt and terminal operation do not attribute this marker")
            _ -> pure (Left (corrupt "the receipt coordinates are invalid"))
      where
        sid = manifestSessionId member

    receiptCoordinates sid operation = do
        digest <- recordName plan
        namedSession <- recordName (sessionIdText sid)
        namedOperation <- recordName operation
        key <- keyFor ("reverse-session." <> digest <> recordTupleSeparator <> namedSession)
        pure (key, namedSession, namedOperation)

-- | Publish the verified numeric successor under the original protected entry.
publishRecoveredSessionGenerationsKernel ::
    ProtectedSession session -> RecoveredSessionGenerations session scope planId -> IO (Either SessionError ())
publishRecoveredSessionGenerationsKernel _ (RecoveredSessionGenerations _ []) = pure (Right ())
publishRecoveredSessionGenerationsKernel protected (RecoveredSessionGenerations plan changes) = do
    observed <- traverse verify changes
    case sequence observed of
        Left failure -> pure (Left failure)
        Right _ -> do
            current <- ensureCoordinator protected plan
            case current of
                Left failure -> pure (Left failure)
                Right permit ->
                    fmap (fmap (const ())) $
                        foldM publish (Right permit) changes
  where
    verify (ClosedLegacySession key sessionRecord opKey operationRecord receiptKey receiptRecord _) = do
        observedSession <- readTransactionRecord protected key
        observedOperation <- readTransactionRecord protected opKey
        observedReceipt <- readProtectedRecord protected receiptKey
        pure $ do
            liveSession <- either (Left . transactionFailure) Right observedSession
            liveOperation <- either (Left . transactionFailure) Right observedOperation
            liveReceipt <- either (Left . SessionStoreFailure) Right observedReceipt
            case liveReceipt of
                Just receipt
                    | sameRecord sessionRecord liveSession
                    , sameRecord operationRecord liveOperation
                    , protectedRecordVersion receipt == protectedRecordVersion receiptRecord
                    , protectedRecordBytes receipt == protectedRecordBytes receiptRecord ->
                        Right ()
                _ -> Left (SessionRecordCorrupt "the legacy recovered session attribution changed")

    sameRecord expected observed = case observed of
        Just row ->
            transactionRecordVersion row == transactionRecordVersion expected
                && transactionRecordStamp row == transactionRecordStamp expected
                && transactionRecordPayload row == transactionRecordPayload expected
        Nothing -> False
    publish (Left failure) _ = pure (Left failure)
    publish (Right permit) (ClosedLegacySession key old _ _ _ _ bytes) =
        runTransaction protected plan permit TxnRebindSession [sessionTransactionTarget key (Just old) bytes]

{- | Pair the enumerated session set with the enumerated operation set, or refuse.

An operation whose owning session has no record is refused first: it is the one
failure that cannot be repaired by reading further, because there is no session
whose membership could be compared against it.
-}
pairEnumeratedSets ::
    ProtectedSession session ->
    Text ->
    [Text] ->
    [(OperationDisposition, Text, Text)] ->
    IO (Either SessionError (VerifiedSessionManifest session scope planId))
pairEnumeratedSets session planDigest identities records =
    case [(opKey, sid) | (_, opKey, sid) <- records, sid `notElem` identities] of
        ((opKey, sid) : _) -> pure (Left (SessionManifestOrphanOperation opKey sid))
        [] -> do
            members <- foldM step (Right []) identities
            pure (fmap (VerifiedSessionManifest planDigest . reverse) members)
  where
    step (Left failure) _ = pure (Left failure)
    step (Right acc) sid = do
        observed <- readSessionRecord session planDigest (SessionId sid)
        pure $ case observed of
            Left failure -> Left failure
            Right Nothing -> Left (SessionManifestMissingRecord (SessionId sid))
            Right (Just (_, state))
                | sessionRecordHasExactMembership state
                , sort (sessionRecordMembers state) /= enumeratedFor sid ->
                    Left
                        ( SessionManifestMembershipMismatch
                            (SessionId sid)
                            (Text.intercalate "," (sort (sessionRecordMembers state)))
                            (Text.intercalate "," (enumeratedFor sid))
                        )
                | otherwise ->
                    Right
                        ( ManifestSession
                            { manifestSessionId = SessionId sid
                            , manifestSessionIsOpen = sessionRecordIsOpen state
                            , manifestSessionGeneration = readWord (sessionRecordMarker state)
                            , manifestSessionOperations = enumeratedFor sid
                            }
                            : acc
                        )

    enumeratedFor sid = sort [opKey | (_, opKey, owner) <- records, owner == sid]

-- | The first value that appears twice in a sorted list.
firstDuplicate :: (Eq a) => [a] -> Maybe a
firstDuplicate (x : y : rest)
    | x == y = Just x
    | otherwise = firstDuplicate (y : rest)
firstDuplicate _ = Nothing

{- | What the interpreter did with one recorded operation.

Every constructor is a /handled/ outcome. The unknown phase is not one of them:
it has no disposition the interpreter may act on, so it refuses the whole
interpretation rather than appearing here as a fifth kind of success.
-}
data RecoveredOperation
    = -- | already committed; left exactly as it was
      OperationAlreadySettled Text Text
    | -- | already terminal; left exactly as it was
      OperationAlreadyTerminal Text Text
    | -- | pre-call, so no effect was attempted; recorded terminal for this run
      OperationAbandonedPreCall Text Text
    | -- | observed-absent under the old fence; recorded terminal for this run
      OperationAbandonedRetryable Text Text
    deriving (Eq, Show)

{- | The result of running the recorded-session interpreter over one plan.

Its constructor is private: it exists only as evidence that every session in the
manifest was driven to Closed and every one of their operations was handled.
-}
type role InterpretedRecovery nominal nominal nominal

data InterpretedRecovery session scope planId
    = InterpretedRecovery Text [SessionId] [RecoveredOperation]

instance Show (InterpretedRecovery session scope planId) where
    show (InterpretedRecovery plan sessions operations) =
        "InterpretedRecovery "
            <> show plan
            <> " "
            <> show (length sessions)
            <> " "
            <> show (length operations)

interpretedRecoveryPlanDigest :: InterpretedRecovery session scope planId -> Text
interpretedRecoveryPlanDigest (InterpretedRecovery plan _ _) = plan

-- | Every session the interpretation drove to Closed, in the order it drove them.
interpretedRecoverySessions :: InterpretedRecovery session scope planId -> [SessionId]
interpretedRecoverySessions (InterpretedRecovery _ sessions _) = sessions

-- | Every operation the interpretation handled, with what it did to each.
interpretedRecoveryOperations :: InterpretedRecovery session scope planId -> [RecoveredOperation]
interpretedRecoveryOperations (InterpretedRecovery _ _ operations) = operations

{- | Drive every session in the manifest to Closed under the fresh broker
generation, handling each of its operations by its recorded disposition.

This is § EE's recorded-session interpreter, and it is what normal activation
with an older Open session must run before any current-broker session admission.
It is a strictly stronger thing than 'recoverAbandonedSessions': that sweep
closes Open sessions and /counts/ continuable operations, leaving them at a phase
a later holder could still prepare against, and it never rebinds a session to the
generation that is about to run. This one settles them and rebinds.

Per session, in order:

1. every operation is classified. 'UnknownDisposition' refuses the whole
   interpretation — a phase this binary cannot classify is exactly the case where
   guessing is unsafe, so it blocks admission rather than being swept;
2. a 'Continuable' or 'FencedRetryable' operation is recorded terminal at
   @RecoveryAbandoned@. That is sound in both cases and for the same reason: the
   run that registered the operation is dead, so nothing will continue it. The
   pre-call one attempted no effect at all; the retryable one attempted an effect
   and observed its absence, and its permit is in the set 'fenceOldPermits'
   already superseded, so a delayed landing cannot be mistaken for this run's;
3. a 'Settled' or 'TerminalDisposition' operation is left byte-for-byte alone.
   Recovery never rewrites committed work;
4. the session record is compare-and-swapped to the fresh broker generation while
   /still Open/ — the rebind § EE names — so what closes next is unambiguously
   this generation's record and not a record another generation could still be
   holding a version of;
5. only then is the session closed, which re-proves through
   'closeOperationSession' that no operation was left unsettled.

The permit is threaded through all of it, so the whole interpretation is one
chain of sole-successor advances rather than a set of independent writes.
-}
interpretRecordedSessions ::
    ProtectedSession session ->
    BrokerEpoch brokerGeneration ->
    VerifiedSessionManifest session scope planId ->
    OldPermitsFenced session scope planId ->
    ProjectPermit scope planId ->
    IO (Either SessionError (InterpretedRecovery session scope planId, ProjectPermit scope planId))
interpretRecordedSessions session epoch manifest fenced permit
    | manifestPlanDigest manifest /= oldPermitsFencedPlanDigest fenced =
        pure
            ( Left
                ( SessionRecoveryPlanMismatch
                    (manifestPlanDigest manifest)
                    (oldPermitsFencedPlanDigest fenced)
                )
            )
    | otherwise = do
        let members = manifestSessions manifest
        checked <-
            foldM
                ( \result member -> case result of
                    Left failure -> pure (Left failure)
                    Right () -> fmap (fmap (const ())) (readMember member)
                )
                (Right ())
                members
        case checked of
            Left failure -> pure (Left failure)
            Right () -> do
                driven <- foldM step (Right ([], [], permit)) members
                pure $ case driven of
                    Left failure -> Left failure
                    Right (sessions, operations, finalPermit) ->
                        Right
                            ( InterpretedRecovery planDigest (reverse sessions) (reverse operations)
                            , finalPermit
                            )
  where
    planDigest = manifestPlanDigest manifest

    readMember member = do
        observed <- readSessionRecord session planDigest (manifestSessionId member)
        pure $ case observed of
            Left failure -> Left failure
            Right Nothing -> Left (SessionManifestMissingRecord (manifestSessionId member))
            Right (Just (record, state))
                | sessionRecordHasExactMembership state
                , sort (sessionRecordMembers state) /= sort (manifestSessionOperations member) ->
                    Left
                        ( SessionRecoveryUnresolved
                            (sessionIdText (manifestSessionId member) <> " changed membership after its manifest was verified")
                        )
                | otherwise -> Right (record, state)

    step (Left failure) _ = pure (Left failure)
    step (Right (sessions, operations, current)) member = do
        handled <- foldM (handleOperation member) (Right (operations, current)) (manifestSessionOperations member)
        case handled of
            Left failure -> pure (Left failure)
            Right (afterOperations, afterPermit) -> do
                closed <- rebindAndClose member afterPermit
                pure $ case closed of
                    Left failure -> Left failure
                    Right nextPermit ->
                        Right (manifestSessionId member : sessions, afterOperations, nextPermit)

    handleOperation _ (Left failure) _ = pure (Left failure)
    handleOperation member (Right (operations, current)) opKey =
        case operationKeyFor planDigest (manifestSessionId member) opKey of
            Left failure -> pure (Left failure)
            Right oKey -> do
                observed <- readTransactionRecord session oKey
                case observed of
                    Left failure -> pure (Left (transactionFailure failure))
                    -- The manifest enumerated this key from the store under the
                    -- same protected entry, so an absent record here is a torn
                    -- store rather than an ordinary miss.
                    Right Nothing -> pure (Left (SessionManifestOrphanOperation opKey (sessionIdText (manifestSessionId member))))
                    Right (Just record) -> do
                        let recorded = phaseTextOf (transactionRecordPayload record)
                        case classifyRecordedPhase recorded of
                            UnknownDisposition ->
                                pure (Left (SessionUnclassifiedPhase opKey recorded))
                            Settled ->
                                pure (Right (OperationAlreadySettled opKey recorded : operations, current))
                            TerminalDisposition ->
                                pure (Right (OperationAlreadyTerminal opKey recorded : operations, current))
                            Continuable
                                | not (fencedUnder member opKey) -> pure (Left (unfenced member opKey))
                                | otherwise ->
                                    abandon member oKey record opKey recorded operations current OperationAbandonedPreCall
                            FencedRetryable
                                | not (fencedUnder member opKey) -> pure (Left (unfenced member opKey))
                                | otherwise ->
                                    abandon member oKey record opKey recorded operations current OperationAbandonedRetryable

    -- An operation that holds authority must be in the set that was fenced for
    -- its own session; the manifest alone is not evidence that it was.
    fencedUnder member opKey =
        (sessionIdText (manifestSessionId member), opKey) `elem` oldPermitsFencedMembers fenced

    unfenced member opKey =
        SessionRecoveryUnresolved
            ( opKey
                <> " in "
                <> sessionIdText (manifestSessionId member)
                <> " holds authority but is not in the fenced set"
            )

    abandon member oKey record opKey recorded operations (ProjectPermit _ current) build = case recordedOperationNumbers (transactionRecordPayload record) of
        Nothing -> pure (Left (SessionRecordCorrupt "operation record"))
        Just (_priorFence, attempt) -> do
            let desired =
                    encodeFields
                        [ "RecoveryAbandoned"
                        , sessionIdText (manifestSessionId member)
                        , Text.pack (show (oldPermitsFencedTo fenced))
                        , Text.pack (show attempt)
                        ]
            advanced <-
                runTransaction
                    session
                    planDigest
                    current
                    TxnAcknowledgeOutcome
                    [operationTransactionTarget oKey (Just record) desired]
            pure $ case advanced of
                Left failure -> Left failure
                Right next -> Right (build opKey recorded : operations, ProjectPermit planDigest next)

    rebindAndClose member current@(ProjectPermit _ raw) =
        case sessionKey planDigest (manifestSessionId member) of
            Left failure -> pure (Left failure)
            Right sKey -> do
                observed <- readMember member
                case observed of
                    Left failure -> pure (Left failure)
                    Right (record, state)
                        | not (sessionRecordIsOpen state) -> pure (Right current)
                        | otherwise -> do
                            let generation = Text.pack (show (brokerEpochWord epoch))
                            rebound <-
                                if sessionRecordHasExactMembership state && sessionRecordMarker state == generation
                                    then pure (Right raw)
                                    else
                                        runTransaction
                                            session
                                            planDigest
                                            raw
                                            TxnRebindSession
                                            [ sessionTransactionTarget
                                                sKey
                                                (Just record)
                                                (encodeSessionRecord True generation (manifestSessionOperations member))
                                            ]
                            case rebound of
                                Left failure -> pure (Left failure)
                                Right next ->
                                    closeOperationSession
                                        session
                                        OperationSession
                                            { sessionRecordId = manifestSessionId member
                                            , sessionPlanDigest = planDigest
                                            , sessionBrokerGeneration = brokerEpochWord epoch
                                            }
                                        (ProjectPermit planDigest next)

{- | Proof that the current broker generation may open sessions for this plan.

§ EE: "Only both complete session/operation sets yield
'CurrentBrokerSessionAdmission'; missing/duplicate records, wrong membership,
missing/replaced resource evidence, or unresolved recovery cannot manufacture it
or create a second logical session."

So its constructor is private and 'admitCurrentBroker' is its sole producer,
requiring all three of the fence set, the manifest, and the interpretation that
consumed them — and requiring the interpretation to have covered the manifest
exactly. A caller cannot verify a manifest, skip the interpreter, and present the
manifest alone.
-}
type role CurrentBrokerSessionAdmission nominal nominal nominal

data CurrentBrokerSessionAdmission scope planId brokerGeneration
    = CurrentBrokerSessionAdmission Text Word64 Int Int

instance Show (CurrentBrokerSessionAdmission scope planId brokerGeneration) where
    show (CurrentBrokerSessionAdmission plan generation sessions operations) =
        "CurrentBrokerSessionAdmission "
            <> show plan
            <> " "
            <> show generation
            <> " "
            <> show sessions
            <> " "
            <> show operations

admissionPlanDigest :: CurrentBrokerSessionAdmission scope planId brokerGeneration -> Text
admissionPlanDigest (CurrentBrokerSessionAdmission plan _ _ _) = plan

admissionBrokerGeneration ::
    CurrentBrokerSessionAdmission scope planId brokerGeneration -> Word64
admissionBrokerGeneration (CurrentBrokerSessionAdmission _ generation _ _) = generation

-- | How many sessions the admission's manifest covered.
admissionSessionCount :: CurrentBrokerSessionAdmission scope planId brokerGeneration -> Int
admissionSessionCount (CurrentBrokerSessionAdmission _ _ sessions _) = sessions

-- | How many operations the admission's manifest covered.
admissionOperationCount :: CurrentBrokerSessionAdmission scope planId brokerGeneration -> Int
admissionOperationCount (CurrentBrokerSessionAdmission _ _ _ operations) = operations

{- | Mint current-broker session admission from the complete evidence, or refuse.

Every input is compared rather than trusted:

* all three values must be over the same plan digest, because the phantom indices
  alone would let evidence taken for one plan authorize another;
* the interpretation must have covered exactly the manifest's sessions. A
  manifest of three sessions and an interpretation of two is
  'SessionRecoveryIncomplete', which is the "unresolved recovery" § EE says
  cannot manufacture an admission;
* every session must be observed Closed /again/, at this store version, through
  'verifyAllSessionsClosed'. The interpreter proved it drove them closed; this
  re-proves it against the store after the fact, so a session reopened between
  the interpretation and the admission refuses.
-}
admitCurrentBroker ::
    ProtectedSession session ->
    BrokerEpoch brokerGeneration ->
    VerifiedSessionManifest session scope planId ->
    OldPermitsFenced session scope planId ->
    InterpretedRecovery session scope planId ->
    IO (Either SessionError (CurrentBrokerSessionAdmission scope planId brokerGeneration))
admitCurrentBroker session epoch manifest fenced interpreted
    | manifestPlanDigest manifest /= oldPermitsFencedPlanDigest fenced =
        pure
            ( Left
                ( SessionRecoveryPlanMismatch
                    (manifestPlanDigest manifest)
                    (oldPermitsFencedPlanDigest fenced)
                )
            )
    | manifestPlanDigest manifest /= interpretedRecoveryPlanDigest interpreted =
        pure
            ( Left
                ( SessionRecoveryPlanMismatch
                    (manifestPlanDigest manifest)
                    (interpretedRecoveryPlanDigest interpreted)
                )
            )
    | sort (map manifestSessionId (manifestSessions manifest))
        /= sort (interpretedRecoverySessions interpreted) =
        pure
            ( Left
                ( SessionRecoveryIncomplete
                    (length (manifestSessions manifest))
                    (length (interpretedRecoverySessions interpreted))
                )
            )
    | otherwise = do
        let planDigest = manifestPlanDigest manifest
        closed <- verifyAllSessionsClosed session planDigest
        case closed of
            Left (SessionStillOpen sid) ->
                pure (Left (SessionRecoveryUnresolved (sessionIdText sid <> " is still open")))
            Left failure -> pure (Left failure)
            Right (proof :: VerifiedAllSessionsClosed scope planId) -> do
                live <- verifySessionManifest session planDigest
                pure $ do
                    observed <- live
                    let members = manifestSessions observed
                    if map membership members == map membership (manifestSessions manifest)
                        then
                            Right
                                ( CurrentBrokerSessionAdmission
                                    (allSessionsClosedPlanDigest proof)
                                    (brokerEpochWord epoch)
                                    (length members)
                                    (manifestOperationCount observed)
                                )
                        else Left (SessionRecoveryIncomplete (length members) (length (interpretedRecoverySessions interpreted)))
  where
    membership member = (manifestSessionId member, manifestSessionOperations member)

-- ---------------------------------------------------------------------------
-- The prepare compare-and-swap

{- | Run one operation's prepare compare-and-swap.

The order is the contract. Before the continuation sees anything, this
revalidates the live broker generation, that the session is still Open, that the
project journal is Open and at the presented version, that the fence is the
current observed one, and that the operation's recorded phase is one recovery
classified as able to receive authority. It then **durably records the
operation-specific unknown phase**, so a crash between here and the adapter
leaves evidence that an effect may have been attempted. Only then does it mint
the pure prepared pair and hand both halves to the continuation.

The journal version it consumed is spent: the successor permit carries the new
version, and a retained older permit fails the compare-and-swap.
-}
withPreparedGate ::
    ProtectedSession session ->
    OperationSession scope planId ->
    BrokerEpoch brokerGeneration ->
    FenceEpoch scope planId ->
    -- | the operation key
    Text ->
    -- | the unknown phase to record before the call
    Text ->
    ProjectPermit scope planId ->
    ( PreparedGate ->
      ProjectPermit scope planId ->
      IO (Either SessionError result)
    ) ->
    IO (Either SessionError result)
withPreparedGate session sess epoch fence opKey unknownPhase permit use =
    withPreparedGateInternal session sess epoch fence opKey unknownPhase Nothing Nothing permit use

-- | Bind a nonempty call digest to the phase written by this journal prepare.
withPreparedGateForEffect ::
    ProtectedSession session ->
    OperationSession scope planId ->
    BrokerEpoch brokerGeneration ->
    FenceEpoch scope planId ->
    Text ->
    Text ->
    Text ->
    ProjectPermit scope planId ->
    (PreparedGate -> ProjectPermit scope planId -> IO (Either SessionError result)) ->
    IO (Either SessionError result)
withPreparedGateForEffect session sess epoch fence opKey unknownPhase callDigest permit use
    | Text.null callDigest || Text.any (== '\t') callDigest =
        pure (Left (SessionPreparedGateMismatch "invalid call digest"))
    | otherwise = withPreparedGateInternal session sess epoch fence opKey unknownPhase (Just callDigest) Nothing permit use

{- | Commit the next effect after the caller has admitted the prior effect's
observation. The exact live predecessor is replaced in one journal transaction
under the same fence, so recovery sees either the prior effect or its successor.
-}
withPreparedGateSuccessorForEffect ::
    ProtectedSession session ->
    OperationSession scope planId ->
    BrokerEpoch brokerGeneration ->
    FenceEpoch scope planId ->
    PreparedGate ->
    Text ->
    Text ->
    ProjectPermit scope planId ->
    (PreparedGate -> ProjectPermit scope planId -> IO (Either SessionError result)) ->
    IO (Either SessionError result)
withPreparedGateSuccessorForEffect session sess epoch fence previous unknownPhase callDigest permit use
    | preparedGatePlan previous /= sessionPlanDigest sess =
        pure (Left (SessionPreparedGateMismatch "successor plan"))
    | preparedGateSession previous /= sessionIdText (sessionRecordId sess) =
        pure (Left (SessionPreparedGateMismatch "successor session"))
    | Text.null callDigest || Text.any (== '\t') callDigest =
        pure (Left (SessionPreparedGateMismatch "invalid call digest"))
    | unknownPhase == effectBindingPendingPhase =
        pure (Left (SessionPreparedGateMismatch "a successor requires a concrete effect"))
    | Just (GateUnknownPhase priorPhase, _) <- preparedGateEffect previous
    , priorPhase == effectBindingPendingPhase
    , not (isConcreteEffectPhase unknownPhase) =
        pure (Left (SessionPreparedGateMismatch "a pending effect requires exact call coordinates"))
    | Just (GateUnknownPhase priorPhase, GateCallDigest priorDigest) <- preparedGateEffect previous
    , priorPhase /= unknownPhase
    , priorDigest /= callDigest =
        withPreparedGateInternal
            session
            sess
            epoch
            fence
            (preparedGateOperation previous)
            unknownPhase
            (Just callDigest)
            (Just previous)
            permit
            use
    | otherwise = pure (Left (SessionPreparedGateMismatch "successor effect must differ from the prepared effect"))

withPreparedGateInternal ::
    ProtectedSession session ->
    OperationSession scope planId ->
    BrokerEpoch brokerGeneration ->
    FenceEpoch scope planId ->
    Text ->
    Text ->
    Maybe Text ->
    Maybe PreparedGate ->
    ProjectPermit scope planId ->
    (PreparedGate -> ProjectPermit scope planId -> IO (Either SessionError result)) ->
    IO (Either SessionError result)
withPreparedGateInternal session sess epoch fence opKey unknownPhase effectDigest previous (ProjectPermit _ presented) use
    | Left failure <- phaseCoordinates =
        pure (Left (SessionPreparedGateMismatch failure))
    | Right (Just _) <- phaseCoordinates
    , Nothing <- effectDigest =
        pure (Left (SessionPreparedGateMismatch "managed phase coordinates require a call digest"))
    | unknownPhase == effectBindingPendingPhase
    , Nothing <- effectDigest =
        pure (Left (SessionPreparedGateMismatch "a pending effect requires a declared binding"))
    | brokerEpochWord epoch /= sessionBrokerGeneration sess =
        pure
            ( Left
                ( SessionBrokerEpochMismatch
                    (sessionBrokerGeneration sess)
                    (brokerEpochWord epoch)
                )
            )
    | otherwise = do
        observedFence <- currentFenceAtDigest session plan
        case observedFence of
            Right (FenceEpoch liveEpoch)
                | liveEpoch /= fenceEpochWord fence ->
                    pure (Left (SessionFenceSuperseded (fenceEpochWord fence) liveEpoch))
            _ -> withCurrentOpenPermit session plan presented (prepareRegistered observedFence)
  where
    prepareRegistered observedFence = do
        live <- readSessionRecord session plan (sessionRecordId sess)
        case live of
            Left failure -> pure (Left failure)
            Right Nothing -> pure (Left (SessionNotOpen (sessionRecordId sess)))
            Right (Just (_, state))
                | not (sessionRecordIsOpen state) ->
                    pure (Left (SessionNotOpen (sessionRecordId sess)))
                | Nothing <- readWord (sessionRecordMarker state) ->
                    pure (Left (SessionRecordCorrupt "session"))
                | Just durableMarker <- readWord (sessionRecordMarker state)
                , durableMarker /= brokerEpochWord epoch ->
                    pure (Left (SessionBrokerEpochMismatch durableMarker (brokerEpochWord epoch)))
                | otherwise -> do
                    members <- sessionOperationNames session plan (sessionRecordId sess) state
                    case members of
                        Left failure -> pure (Left failure)
                        Right names
                            | opKey `notElem` names ->
                                pure (Left (SessionOperationUnregistered opKey))
                            | otherwise -> case observedFence of
                                Left failure -> pure (Left failure)
                                Right (FenceEpoch liveEpoch) -> gateOperation liveEpoch

    phaseCoordinates = managedPhaseCoordinates (GateUnknownPhase unknownPhase)
    transitionFields = case phaseCoordinates of
        Right (Just (fromPhase, toPhase)) -> [fromPhase, toPhase]
        _ -> []
    recordedUnknownPhase
        | null transitionFields = unknownPhase
        | otherwise = "PhaseEffectOutcomeUnknown"
    plan = sessionPlanDigest sess

    gateOperation liveEpoch = case operationKeyFor plan (sessionRecordId sess) opKey of
        Left failure -> pure (Left failure)
        Right oKey -> do
            observed <- readTransactionRecord session oKey
            case observed of
                Left failure -> pure (Left (transactionFailure failure))
                Right Nothing -> pure (Left (SessionOperationUnregistered opKey))
                Right (Just record) -> do
                    let recorded = phaseTextOf (transactionRecordPayload record)
                    case previous of
                        Just gate -> prepareSuccessor liveEpoch oKey record recorded gate
                        Nothing -> case classifyRecordedPhase recorded of
                            UnknownDisposition -> pure (Left (SessionUnclassifiedPhase opKey recorded))
                            Settled -> pure (Left (SessionOperationSettled opKey recorded))
                            TerminalDisposition -> pure (Left (SessionOperationTerminal opKey recorded))
                            FencedRetryable -> checkedAdvance True oKey record liveEpoch
                            Continuable -> checkedAdvance False oKey record liveEpoch

    prepareSuccessor liveEpoch oKey record recorded gate
        | preparedGateFence gate /= liveEpoch =
            pure (Left (SessionFenceSuperseded (preparedGateFence gate) liveEpoch))
        | preparedGateJournalVersion gate /= transactionVersionOf record =
            pure (Left (SessionStaleJournalVersion (preparedGateJournalVersion gate) (transactionVersionOf record)))
        | not (isOutcomeUnknownPhase recorded) || not (gateMatchesRecord sess gate (transactionRecordPayload record)) =
            pure (Left (SessionPreparedGateMismatch "successor predecessor"))
        | otherwise = checkedAdvance False oKey record liveEpoch

    checkedAdvance retryable oKey record liveEpoch =
        case recordedOperationNumbers (transactionRecordPayload record) of
            Nothing -> pure (Left (SessionRecordCorrupt "operation record"))
            Just (priorFence, previousAttempt)
                | retryable && priorFence >= liveEpoch ->
                    pure (Left (SessionRetryNeedsFreshFence opKey priorFence liveEpoch))
                | previousAttempt == maxBound -> pure (Left (SessionAttemptExhausted opKey))
                | not (isOutcomeUnknownPhase unknownPhase) ->
                    pure (Left (SessionOutcomePhaseRefused opKey (phaseTextOf (transactionRecordPayload record)) unknownPhase))
                | otherwise -> advance oKey record liveEpoch (previousAttempt + 1)

    advance oKey record liveEpoch attempt = do
        let desiredFields =
                [ recordedUnknownPhase
                , sessionIdText (sessionRecordId sess)
                , Text.pack (show liveEpoch)
                , Text.pack (show attempt)
                ]
                    ++ maybe [] pure effectDigest
                    ++ transitionFields
            desired = encodeFields desiredFields
        advanced <-
            runTransaction
                session
                plan
                presented
                TxnPrepareOperation
                [operationTransactionTarget oKey (Just record) desired]
        case advanced of
            Left failure -> pure (Left failure)
            Right next -> do
                committed <- readTransactionRecord session oKey
                case committed of
                    Left failure -> pure (Left (transactionFailure failure))
                    Right Nothing -> pure (Left (SessionOperationUnregistered opKey))
                    Right (Just durable)
                        | transactionRecordPayload durable /= desired ->
                            pure (Left (SessionRecordCorrupt "prepared operation"))
                        | Just _ <- effectDigest
                        , decodeFields (transactionRecordPayload durable) /= desiredFields ->
                            pure (Left (SessionRecordCorrupt "prepared operation effect"))
                        | otherwise ->
                            use
                                ( bindCommittedEffect (transactionRecordPayload durable) $
                                    mintPreparedGate
                                        (GatePlanDigest plan)
                                        (GateOperationKey opKey)
                                        (GateSession (sessionIdText (sessionRecordId sess)))
                                        (GateFence liveEpoch)
                                        (GateAttempt attempt)
                                        ( GateJournalVersion
                                            (recordVersionWord (transactionRecordVersion durable))
                                        )
                                )
                                (ProjectPermit plan next)

    bindCommittedEffect payload gate = case decodeFields payload of
        phase : _ : _ : _ : fields
            | Just (recordedPhase, digest) <- recordedGateEffect phase fields ->
                bindPreparedGateEffect recordedPhase digest gate
        _ -> gate

{- | The route from a step's plan-minted execution descriptor to the prepared
gate for **that step's own operation** (§ CC).

'withPreparedGate' takes the operation key as an ordinary argument, which is
correct for the core's own operations but is not a route a *step action* may
take: an action holding a descriptor could name any key the plan happens to
contain, and prepare a node other than its own. This seam removes the choice.
The plan digest and the operation key are both read off the descriptor. The
exact producer is 'HostBootstrap.Reconcile.stepExecutionFor' over one admitted
project plan and its matching projected node. A step can therefore reach exactly
one gate — its own.

The @scope@ and @planId@ indices on the session and fence have nominal roles,
so held values cannot be re-indexed with @coerce@. The raw-text journal producer
still permits caller-selected index instantiations and does not authenticate
runtime plan text. The descriptor's and session's plan digests are therefore
compared as values before preparing the step.

Everything else — the broker epoch, the open session, the operation's
registration, the live fence, the recorded phase, and the durable unknown write —
is 'withPreparedGate''s own compare-and-swap, unchanged.
-}
withStepPreparedGate ::
    ProtectedSession session ->
    OperationSession scope planId ->
    BrokerEpoch brokerGeneration ->
    FenceEpoch scope planId ->
    StepExecution scope planId ->
    -- | the unknown phase to record before the call
    Text ->
    ProjectPermit scope planId ->
    ( PreparedGate ->
      ProjectPermit scope planId ->
      IO (Either SessionError result)
    ) ->
    IO (Either SessionError result)
withStepPreparedGate session sess epoch fence execution unknownPhase permit use
    | stepExecutionPlanDigest execution /= sessionPlanDigest sess =
        pure
            ( Left
                ( SessionStepPlanMismatch
                    (sessionPlanDigest sess)
                    (stepExecutionPlanDigest execution)
                )
            )
    | otherwise =
        withPreparedGate
            session
            sess
            epoch
            fence
            (stepExecutionOperationKey execution)
            unknownPhase
            permit
            use

recordedAttempt :: ByteString -> Maybe Word64
recordedAttempt raw = case decodeFields raw of
    ["IntentRecorded", _sid, "0"] -> Just 0
    (_phase : _sid : _fence : attempt : _) -> readWord attempt
    _ -> Nothing

recordedOperationNumbers :: ByteString -> Maybe (Word64, Word64)
recordedOperationNumbers raw = (,) <$> recordedFenceOf raw <*> recordedAttempt raw

isOutcomeUnknownPhase :: Text -> Bool
isOutcomeUnknownPhase raw = case managedPhaseCoordinates (GateUnknownPhase raw) of
    Right (Just _) -> True
    Left _ -> False
    Right Nothing -> case decodeRecordedPhase raw of
        Just ReservationOutcomeUnknown -> True
        Just EffectOutcomeUnknown -> True
        Just EffectBindingPending -> True
        Just AdoptionOutcomeUnknown -> True
        Just RepairEffectOutcomeUnknown -> True
        Just PhaseEffectOutcomeUnknown -> True
        Just TeardownOutcomeUnknown -> True
        Just AdoptionTeardownOutcomeUnknown -> True
        _ -> False

isObservedOutcomePhase :: Text -> Bool
isObservedOutcomePhase raw = case classifyRecordedPhase raw of
    UnknownDisposition -> False
    Continuable -> False
    FencedRetryable -> True
    Settled -> True
    TerminalDisposition -> True

-- ---------------------------------------------------------------------------
-- Terminal acknowledgment

{- | A settled terminal observation. Its eliminator is the only way to read the
adapter's result, and it yields that result together with the sole successor
permit — so a caller cannot take the result and keep the old permit.
-}
type role OperationAdvance nominal nominal representational

data OperationAdvance scope planId result
    = OperationAdvance result (ProjectPermit scope planId)

instance Show (OperationAdvance scope planId result) where
    show (OperationAdvance _ permit) = "OperationAdvance <result> " <> show permit

{- | Recheck a prepared gate under the protected lock before a related resource write.
The caller must retain this same protected session through the write and the
subsequent acknowledgement; the check does not grant a new effect permit.
-}
validatePreparedGateForSettlementKernel ::
    ProtectedSession session ->
    OperationSession scope planId ->
    PreparedGate ->
    ProjectPermit scope planId ->
    IO (Either SessionError ())
validatePreparedGateForSettlementKernel session sess gate (ProjectPermit _ presented)
    | preparedGatePlan gate /= plan = pure (Left (SessionPreparedGateMismatch "plan"))
    | preparedGateSession gate /= sessionIdText (sessionRecordId sess) = pure (Left (SessionPreparedGateMismatch "session"))
    | otherwise = withCurrentOpenPermit session plan presented $ do
        live <- readSessionRecord session plan (sessionRecordId sess)
        case live of
            Left failure -> pure (Left failure)
            Right Nothing -> pure (Left (SessionNotOpen (sessionRecordId sess)))
            Right (Just (_, state))
                | not (sessionRecordIsOpen state) -> pure (Left (SessionNotOpen (sessionRecordId sess)))
                | otherwise -> do
                    observedFence <- currentFenceAtDigest session plan
                    case observedFence of
                        Left failure -> pure (Left failure)
                        Right (FenceEpoch liveEpoch)
                            | preparedGateFence gate /= liveEpoch -> pure (Left (SessionFenceSuperseded (preparedGateFence gate) liveEpoch))
                            | otherwise -> checkOperation
  where
    plan = sessionPlanDigest sess
    checkOperation = case operationKeyFor plan (sessionRecordId sess) (preparedGateOperation gate) of
        Left failure -> pure (Left failure)
        Right key -> do
            observed <- readTransactionRecord session key
            pure $ case observed of
                Left failure -> Left (transactionFailure failure)
                Right Nothing -> Left (SessionOperationUnregistered (preparedGateOperation gate))
                Right (Just record)
                    | transactionVersionOf record /= preparedGateJournalVersion gate ->
                        Left (SessionStaleJournalVersion (preparedGateJournalVersion gate) (transactionVersionOf record))
                    | not (gateMatchesRecord sess gate (transactionRecordPayload record)) ->
                        Left (SessionPreparedGateMismatch "durable operation")
                    | let phase = phaseTextOf (transactionRecordPayload record)
                    , phase == effectBindingPendingPhase || not (isOutcomeUnknownPhase phase) ->
                        Left (SessionOutcomePhaseRefused (preparedGateOperation gate) phase "settlement")
                    | otherwise -> Right ()

{- | Record an operation's observed outcome and mint its advance.

The session must be Open, its fence current, and the gate's durable coordinates
unchanged. A known outcome-unknown record may acknowledge only a settled,
terminal or fenced-retryable target. This is Session category admission, not
Reconcile's family-specific journal graph; generic Session settlement remains
valid without claiming a durable ownership commit.
-}
acknowledgeOutcome ::
    ProtectedSession session ->
    OperationSession scope planId ->
    PreparedGate ->
    -- | the observed outcome phase
    Text ->
    result ->
    ProjectPermit scope planId ->
    IO (Either SessionError (OperationAdvance scope planId result))
acknowledgeOutcome session sess gate observedPhase result (ProjectPermit _ presented)
    | preparedGatePlan gate /= plan =
        pure (Left (SessionPreparedGateMismatch "plan"))
    | preparedGateSession gate /= sessionIdText (sessionRecordId sess) =
        pure (Left (SessionPreparedGateMismatch "session"))
    | otherwise =
        withCurrentOpenPermit session plan presented $ do
            live <- readSessionRecord session plan (sessionRecordId sess)
            case live of
                Left failure -> pure (Left failure)
                Right Nothing -> pure (Left (SessionNotOpen (sessionRecordId sess)))
                Right (Just (_, state))
                    | not (sessionRecordIsOpen state) ->
                        pure (Left (SessionNotOpen (sessionRecordId sess)))
                    | otherwise -> do
                        observedFence <- currentFenceAtDigest session plan
                        case observedFence of
                            Left failure -> pure (Left failure)
                            Right (FenceEpoch liveEpoch)
                                | preparedGateFence gate /= liveEpoch ->
                                    pure (Left (SessionFenceSuperseded (preparedGateFence gate) liveEpoch))
                                | otherwise -> acknowledgeOperation
  where
    plan = sessionPlanDigest sess

    acknowledgeOperation =
        case operationKeyFor plan (sessionRecordId sess) (preparedGateOperation gate) of
            Left failure -> pure (Left failure)
            Right oKey -> do
                observed <- readTransactionRecord session oKey
                case observed of
                    Left failure -> pure (Left (transactionFailure failure))
                    Right Nothing -> pure (Left (SessionOperationUnregistered (preparedGateOperation gate)))
                    Right (Just record)
                        | transactionVersionOf record /= preparedGateJournalVersion gate ->
                            pure
                                ( Left
                                    ( SessionStaleJournalVersion
                                        (preparedGateJournalVersion gate)
                                        (transactionVersionOf record)
                                    )
                                )
                        | not (gateMatchesRecord sess gate (transactionRecordPayload record)) ->
                            pure (Left (SessionPreparedGateMismatch "durable operation"))
                        | let phase = phaseTextOf (transactionRecordPayload record)
                        , not (isOutcomeUnknownPhase phase)
                            || not (isObservedOutcomePhase observedPhase)
                            || (phase == effectBindingPendingPhase && observedPhase /= "StepObservedTerminal") ->
                            pure
                                ( Left
                                    ( SessionOutcomePhaseRefused
                                        (preparedGateOperation gate)
                                        phase
                                        observedPhase
                                    )
                                )
                        | otherwise -> do
                            advanced <-
                                runTransaction
                                    session
                                    plan
                                    presented
                                    TxnAcknowledgeOutcome
                                    [ operationTransactionTarget
                                        oKey
                                        (Just record)
                                        ( encodeFields
                                            [ observedPhase
                                            , sessionIdText (sessionRecordId sess)
                                            , Text.pack (show (preparedGateFence gate))
                                            , Text.pack (show (preparedGateAttempt gate))
                                            ]
                                        )
                                    ]
                            pure
                                ( OperationAdvance result . ProjectPermit plan
                                    <$> advanced
                                )

transactionVersionOf :: TransactionRecord -> Word64
transactionVersionOf = recordVersionWord . transactionRecordVersion

gateMatchesRecord :: OperationSession scope planId -> PreparedGate -> ByteString -> Bool
gateMatchesRecord sess gate raw = case decodeFields raw of
    [_phase, recordedSession, fence, attempt] ->
        preparedGateEffect gate == Nothing && matches recordedSession fence attempt
    phase : recordedSession : fence : attempt : fields
        | Just effect <- recordedGateEffect phase fields ->
            preparedGateEffect gate == Just effect && matches recordedSession fence attempt
    _ -> False
  where
    matches recordedSession fence attempt =
        recordedSession == sessionIdText (sessionRecordId sess)
            && readWord fence == Just (preparedGateFence gate)
            && readWord attempt == Just (preparedGateAttempt gate)

recordedGateEffect :: Text -> [Text] -> Maybe (GateUnknownPhase, GateCallDigest)
recordedGateEffect phase fields = case fields of
    [digest]
        | Right Nothing <- managedPhaseCoordinates (GateUnknownPhase phase) ->
            Just (GateUnknownPhase phase, GateCallDigest digest)
    [digest, fromPhase, toPhase] | phase == "PhaseEffectOutcomeUnknown" -> do
        transition <- either (const Nothing) Just (managedPhaseUnknown fromPhase toPhase)
        pure (transition, GateCallDigest digest)
    _ -> Nothing

-- | Eliminate an advance: the result is available only with its successor permit.
withOperationAdvance ::
    OperationAdvance scope planId result ->
    (result -> ProjectPermit scope planId -> outcome) ->
    outcome
withOperationAdvance (OperationAdvance result permit) use = use result permit

-- ---------------------------------------------------------------------------
-- Failures

{- | Lifecycle composition failures currently share Session's closed error
vocabulary. This preserves the target signature without introducing a
second public error data contract.
-}
type LifecycleError = SessionError

lifecycleErrorMessage :: LifecycleError -> String
lifecycleErrorMessage = sessionErrorMessage

data SessionError
    = SessionStoreFailure ProtectedError
    | SessionAuthorityFailure AuthorityError
    | SessionTransactionFailure Text
    | SessionRecordCorrupt Text
    | SessionProjectMissing Text
    | SessionProjectClosed Text
    | -- | terminal close is under way, so no new work is admitted
      SessionProjectClosing Text
    | -- | a session was still Open when a completeness proof was required
      SessionStillOpen SessionId
    | SessionStaleProjectPermit Word64
    | SessionOlderStillOpen SessionId
    | SessionUnknown SessionId
    | SessionNotOpen SessionId
    | SessionBrokerEpochMismatch Word64 Word64
    | SessionFenceInvalid Text
    | SessionFenceMissing Text
    | SessionFenceUnsettled FencePhase
    | -- | presented epoch, then the live one
      SessionFenceSuperseded Word64 Word64
    | SessionIntentAlreadyRecorded Text Text
    | SessionIntentOriginRefused Text Text
    | SessionOperationUnregistered Text
    | SessionOperationSettled Text Text
    | SessionOperationTerminal Text Text
    | SessionOperationUnsettled Text
    | SessionRetryNeedsFreshFence Text Word64 Word64
    | SessionAttemptExhausted Text
    | SessionOutcomePhaseRefused Text Text Text
    | SessionUnclassifiedPhase Text Text
    | SessionPreparedGateMismatch Text
    | -- | the session's plan digest, then the step descriptor's
      SessionStepPlanMismatch Text Text
    | -- | consumed version, then the version actually on the record
      SessionStaleJournalVersion Word64 Word64
    | -- | an operation record names a session the manifest does not carry
      SessionManifestOrphanOperation Text Text
    | -- | the store holds two records resolving to one session identity
      SessionManifestDuplicateSession SessionId
    | -- | the session's declared membership, then what the store actually holds
      SessionManifestMembershipMismatch SessionId Text Text
    | -- | a manifest member's session record vanished between enumeration and use
      SessionManifestMissingRecord SessionId
    | -- | a value taken over one plan digest was presented for another
      SessionRecoveryPlanMismatch Text Text
    | -- | recovery left something an operator must resolve, so nothing is admitted
      SessionRecoveryUnresolved Text
    | -- | the interpretation did not cover the manifest it was taken against
      SessionRecoveryIncomplete Int Int
    | -- | one required immutable acquisition binding field was absent or zero
      SessionAcquisitionBindingInvalid Text
    | -- | field, expected value, observed value
      SessionAcquisitionBindingMismatch Text Text Text
    | -- | the authenticated root acquisition row does not exist
      SessionAcquisitionMissing Text
    | -- | one cursor binding member is empty or exceeds its canonical bound
      SessionCursorBindingInvalid Text
    | -- | field, expected value, observed value
      SessionCursorBindingMismatch Text Text Text
    | -- | journal/cursor root verb, then the requested verb
      SessionCursorVerbMismatch Text Text
    | -- | authoritative current phase, then the requested phase
      SessionCursorPhaseMismatch Text Text
    | -- | a non-seed child phase was requested before its cursor existed
      SessionCursorMissing Text
    | -- | retained cursor version, then the current protected version
      SessionStaleCursorVersion Word64 Word64
    deriving (Eq, Show)

sessionErrorMessage :: SessionError -> String
sessionErrorMessage err = case err of
    SessionStoreFailure failure -> "session: " <> Text.unpack (protectedErrorMessage failure)
    SessionAuthorityFailure failure -> "session: " <> Text.unpack (authorityErrorMessage failure)
    SessionTransactionFailure failure -> "session: " <> Text.unpack failure
    SessionRecordCorrupt what -> "session: the " <> Text.unpack what <> " record is unreadable"
    SessionProjectMissing plan -> "session: no project journal for plan " <> Text.unpack plan
    SessionProjectClosed plan -> "session: the project journal for " <> Text.unpack plan <> " is closed"
    SessionProjectClosing plan ->
        "session: the project journal for "
            <> Text.unpack plan
            <> " is closing; no new work is admitted"
    SessionStillOpen sid ->
        "session: " <> Text.unpack (sessionIdText sid) <> " is still open"
    SessionStaleProjectPermit version ->
        "session: project permit version " <> show version <> " is no longer current"
    SessionOlderStillOpen sid ->
        "session: an older session " <> Text.unpack (sessionIdText sid) <> " is still open"
    SessionUnknown sid -> "session: no record for " <> Text.unpack (sessionIdText sid)
    SessionNotOpen sid -> "session: " <> Text.unpack (sessionIdText sid) <> " is not open"
    SessionBrokerEpochMismatch expected actual ->
        "session: broker generation " <> show actual <> " does not match the session's " <> show expected
    SessionFenceInvalid detail -> "session: " <> Text.unpack detail
    SessionFenceMissing plan -> "session: no fence for plan " <> Text.unpack plan
    SessionFenceUnsettled phase -> "session: the fence is still at " <> show phase
    SessionFenceSuperseded presented live ->
        "session: fence epoch " <> show presented <> " was superseded by " <> show live
    SessionIntentAlreadyRecorded opKey phase ->
        "session: operation " <> Text.unpack opKey <> " already has a record at " <> Text.unpack phase
    SessionIntentOriginRefused opKey phase ->
        "session: operation " <> Text.unpack opKey <> " cannot reacquire from " <> Text.unpack phase
    SessionOperationUnregistered opKey ->
        "session: operation " <> Text.unpack opKey <> " has no registered intent"
    SessionOperationSettled opKey phase ->
        "session: operation " <> Text.unpack opKey <> " is settled at " <> Text.unpack phase
    SessionOperationTerminal opKey phase ->
        "session: operation " <> Text.unpack opKey <> " is terminal at " <> Text.unpack phase
    SessionOperationUnsettled opKey ->
        "session: operation " <> Text.unpack opKey <> " has not settled"
    SessionRetryNeedsFreshFence opKey recorded live ->
        "session: operation "
            <> Text.unpack opKey
            <> " was observed at fence "
            <> show recorded
            <> " and needs a fence above "
            <> show live
    SessionAttemptExhausted opKey ->
        "session: operation " <> Text.unpack opKey <> " has exhausted its attempt counter"
    SessionOutcomePhaseRefused opKey recorded presented ->
        "session: operation " <> Text.unpack opKey <> " refuses outcome phase " <> Text.unpack presented <> " from " <> Text.unpack recorded
    SessionUnclassifiedPhase opKey phase ->
        "session: operation " <> Text.unpack opKey <> " is at unrecognised phase " <> Text.unpack phase
    SessionPreparedGateMismatch field ->
        "session: the prepared gate does not match the " <> Text.unpack field
    SessionStepPlanMismatch sessionPlan stepPlan ->
        "session: the step descriptor belongs to plan "
            <> Text.unpack stepPlan
            <> ", but this session is open on "
            <> Text.unpack sessionPlan
    SessionStaleJournalVersion consumed actual ->
        "session: journal version " <> show consumed <> " was superseded by " <> show actual
    SessionManifestOrphanOperation opKey sid ->
        "session: operation "
            <> Text.unpack opKey
            <> " names session "
            <> Text.unpack sid
            <> ", which is not a member of the manifest"
    SessionManifestDuplicateSession sid ->
        "session: " <> Text.unpack (sessionIdText sid) <> " is recorded more than once"
    SessionManifestMembershipMismatch sid declared enumerated ->
        "session: "
            <> Text.unpack (sessionIdText sid)
            <> " declares membership ["
            <> Text.unpack declared
            <> "] but the store holds ["
            <> Text.unpack enumerated
            <> "]"
    SessionManifestMissingRecord sid ->
        "session: the record for " <> Text.unpack (sessionIdText sid) <> " is gone"
    SessionRecoveryPlanMismatch expected presented ->
        "session: recovery evidence for plan "
            <> Text.unpack presented
            <> " was presented for "
            <> Text.unpack expected
    SessionRecoveryUnresolved detail ->
        "session: recovery is unresolved: " <> Text.unpack detail
    SessionRecoveryIncomplete manifested interpreted ->
        "session: the interpretation covered "
            <> show interpreted
            <> " of the manifest's "
            <> show manifested
            <> " sessions"
    SessionAcquisitionBindingInvalid field ->
        "session: the acquisition journal "
            <> Text.unpack field
            <> " binding is invalid"
    SessionAcquisitionBindingMismatch field expected observed ->
        "session: the acquisition journal "
            <> Text.unpack field
            <> " expected "
            <> Text.unpack expected
            <> " but observed "
            <> Text.unpack observed
    SessionAcquisitionMissing key ->
        "session: no authenticated acquisition record exists at " <> Text.unpack key
    SessionCursorBindingInvalid field ->
        "session: the lifecycle cursor "
            <> Text.unpack field
            <> " binding is invalid"
    SessionCursorBindingMismatch field expected observed ->
        "session: the lifecycle cursor "
            <> Text.unpack field
            <> " expected "
            <> Text.unpack expected
            <> " but observed "
            <> Text.unpack observed
    SessionCursorVerbMismatch expected observed ->
        "session: the lifecycle cursor verb "
            <> Text.unpack observed
            <> " does not match the journal's "
            <> Text.unpack expected
    SessionCursorPhaseMismatch expected observed ->
        "session: the lifecycle cursor phase "
            <> Text.unpack observed
            <> " does not match the authoritative "
            <> Text.unpack expected
    SessionCursorMissing frame ->
        "session: no lifecycle cursor exists for frame " <> Text.unpack frame
    SessionStaleCursorVersion expected observed ->
        "session: lifecycle cursor version "
            <> show expected
            <> " was superseded by "
            <> show observed
