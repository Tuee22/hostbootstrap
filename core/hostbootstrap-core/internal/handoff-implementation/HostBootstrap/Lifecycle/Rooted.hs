{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}
{-# LANGUAGE ScopedTypeVariables #-}

{- | One root-owned journal session for an exact catalog frame.

This is the only place the recursive plan catalog meets the durable session
operations, and the direction is deliberately one-way: the catalog tells this
module which frame exists and what its canonical path is, and the store tells
it what is already recorded. A request tells it nothing.

That is the whole point of the shape. Every coordinate a rooted exchange runs
on — the requester path, the session token, the stage, and the next ordinal —
is selected here from root evidence before any request is read. An 'OpenFrame'
carries only a nonce, so there is no field in it that could name a session, a
path, an ordinal, a journal key, or a catalog row even if a caller wanted to.
What a request can do is attach to a session the root already opened, or replay
an attachment that already happened; it cannot bring one into being.

A newly opened session has no predecessor-response digest, because nothing has
been answered yet. The first predecessor appears only when the exact nine-field
root-signed @Opened@ has been produced and read back, and it is the digest of
those complete signed bytes. Signing itself belongs to the live root endpoint,
not here: this module records the digest of bytes it is handed, so nothing in
it can mint a response.

Failures here are all pre-attachment, and pre-attachment failure is an outer
refusal — the authenticated-handoff transport's existing one. This module
therefore produces no rooted @Refused@ at all; that form is post-open only.
-}
module HostBootstrap.Lifecycle.Rooted (
    RootedFrameSession,
    RootedOperationJournal,
    newRootedOperationJournalKernel,
    newForwardRootedOperationJournalKernel,
    withRootedOperationJournalKernel,
    prepareRootedOperationJournalKernel,
    prepareRootedEffectJournalKernel,
    prepareRootedEffectJournalForPrerequisitesKernel,
    advanceRootedEffectJournalKernel,
    validateRootedJournalCoordinatesKernel,
    packageRootedJournalGateKernel,
    prepareRootedOperationJournalWithObservationsKernel,
    prepareRootedOperationJournalForPrerequisitesKernel,
    settleRootedOperationJournalKernel,
    settleRootedOperationJournalObservingKernel,
    settleRootedOperationJournalRetainingKernel,
    settleRootedReverseOperationJournalKernel,
    settleRootedReverseResourceJournalKernel,
    releaseHostedResourceRecordsKernel,
    readRootedResourcePredecessorInEntryKernel,
    RootedResourceObservation,
    retainRootedResourceObservationsKernel,
    selectRootedResourceObservationsKernel,
    selectRootedProbeObservationsKernel,
    selectPlannedRootPrerequisitesKernel,
    observeRootedResourceInEntryKernel,
    observeRootedProviderGenerationInEntryKernel,
    observeRootedShareGenerationInEntryKernel,
    validateRootedResourceObservationInEntryKernel,
    validateRootedProbePrerequisiteInEntryKernel,
    rootedProbeRecordReleasedKernel,
    rootedEmptyFrameProofKernel,
    RootedClusterObjectObservation,
    rootedClusterObjectNativeKernel,
    observeRootedClusterObjectKernel,
    recheckRootedClusterObjectKernel,
    withRootedPreparedResourcePredecessorKernel,
    checkRootedSettlementRowKernel,
    rootedSettlementHeaderKernel,
    rootedSettlementSessionTokenKernel,
    readAbandonedRootedReleaseCheckpointKernel,
    readMigrationChildReleaseCheckpointKernel,
    preflightLegacyRootedReleaseCheckpointKernel,
    preflightLegacyRootedRetryCatalogKernel,
    RecoveredResourceExecutor (..),
    RecoveredForestDriveKernel (RecoveredForestDriveKernel),
    RecoveredRunContext (..),
    RecoveredResourceRequest,
    recoveredFrameTargetName,
    recoveredRequestAdapter,
    recoveredRequestRecordKey,
    recoveredRequestRevision,
    recoveredRequestSuccessor,
    recoveredRequestTarget,
    verifyRecoveredForestReleaseKernel,
    recoveredOwnedReleaseTransitionKernel,
    selectRootedSettlementAddressKernel,
    publishRootedSettlementExactKernel,
    closeRootedOperationJournalKernel,
    withRootOpenedFrameSessionKernel,
    withRootOpenedDirectFrameSessionKernel,
    RecoveredFrameJournalSelection,
    withRecoveredFrameJournalSelectionKernel,
    withRecoveredDirectFrameSessionKernel,
    withRecoveredProductionDirectFrameSessionKernel,
    withAttachedRootedFrameSessionKernel,
    withRootedFrameOpeningKernel,
    withRootedFrameSessionKernel,
    withAdvancedRootedFrameSessionKernel,
    withFailedRootedFrameSessionKernel,
    cancelUnattachedRootedFrameSessionKernel,
)
where

import Control.Concurrent.MVar (MVar, modifyMVar, newMVar)
import Control.Exception (SomeException, throwIO, try)
import Control.Monad (foldM)
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Builder as Builder
import qualified Data.ByteString.Lazy as LazyByteString
import Data.List (nub)
import Data.Maybe (catMaybes, isJust, isNothing)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64)
import HostBootstrap.Authority (BrokerEpoch, CommandAuthority, ExecutePhase, ProjectVerb, RootInvocationAuthority, VerbDestroy, VerbUp, brokerEpochWord, projectVerbName, rootAuthorityEpoch, rootAuthorityProjectName, rootAuthorityVerb)
import HostBootstrap.Authority.Kernel (rootAuthorityStoreIdentity, validateAllocatedBrokerEpochKernel)
import HostBootstrap.Handoff (
    childConfigDigest,
    frameWire,
    handoffErrorMessage,
    lifecycleObservationsFromWire,
    maxWireBytes,
    takeHandoffFrame,
 )
import HostBootstrap.Handoff.Rooted (
    RootedNodeObservation (..),
    RootedProjectedObservation (..),
    RootedReverseObservation (..),
    RootedReverseResource (..),
    mkLifecycleOrdinal,
    mkLifecycleSession,
    mkLifecycleStage,
    mkRequestDigest,
    readRootedNodeObservationForPlanKernel,
    readRootedReverseObservationForPlanKernel,
    renderRootedLifecycleUnsignedResponseKernel,
    rootedLifecycleRequestFromWireKernel,
    rootedLifecycleResponseFromWireKernel,
    rootedOpenedResponseUnsignedKernel,
    withRootedLifecycleRequestKernel,
    withRootedLifecycleResponseKernel,
 )
import HostBootstrap.Handoff.Runtime (
    RecursiveHandoffRuntime,
    withRecursiveHandoffRuntimeKernel,
    withRootArmRecursiveHandoffRuntimeKernel,
 )
import HostBootstrap.Lifecycle.Plan (CanonicalPlanSnapshot, PlannedStep, ProjectPlan, RootProbeFamily (RootChartWorkloadProbe, RootClusterProbe, RootDurableShareProbe, RootObjectStoreProbe, RootProviderProbe, RootRegistryProbe), RootProbeIdentity, canonicalPlanRecoveryFramesKernel, canonicalPlanSnapshotDigest, canonicalPlanSnapshotSpecDigest, forwardKernel, plannedRootProbeIdentitiesKernel, plannedStepFrameIdKernel, rootProbeIdentityCoordinatesKernel, rootProbeIdentityFamilyKernel, topologyDescentFromKernel, topologyKernel, withRootClusterObjectProbeDescriptionKernel)
import HostBootstrap.Lifecycle.Prepared.Internal (
    GateAttempt (GateAttempt),
    GateCallDigest (GateCallDigest),
    GateCatalogIdentity (GateCatalogIdentity),
    GateFence (GateFence),
    GateFrame (GateFrame),
    GateJournalVersion (GateJournalVersion),
    GateOperationKey (GateOperationKey),
    GatePlanDigest (GatePlanDigest),
    GateSession (GateSession),
    GateSupersessionGeneration (GateSupersessionGeneration),
    GateUnknownPhase (GateUnknownPhase),
    PreparedGate,
    effectBindingPendingPhase,
    isConcreteEffectPhase,
    managedPhaseCoordinates,
    preparedGateAttempt,
    preparedGateEffect,
    preparedGateFence,
    preparedGateJournalVersion,
    preparedGateOperation,
    preparedGatePlan,
    preparedGateSession,
    renderEffectPreparedGatePackageKernel,
    renderFencedPreparedGatePackageKernel,
 )
import HostBootstrap.Lifecycle.Recovery (
    RecoveredForestDriveKernel (RecoveredForestDriveKernel),
    RecoveredFrameTarget,
    RecoveredResourceExecutor (..),
    RecoveredResourceRequest,
    RecoveredRunContext (..),
    recoveredFrameName,
    recoveredFrameTargetName,
    recoveredRequestAdapter,
    recoveredRequestRecordKey,
    recoveredRequestRevision,
    recoveredRequestSuccessor,
    recoveredRequestTarget,
    verifyRecoveredForestReleaseKernel,
    withRecoveredFrameTarget,
 )
import HostBootstrap.Lifecycle.ResourceRecord (AbandonedRootedRelease (..), checkResourceSettlementKernel, persistResourcePhasePredecessorKernel, persistResourceSettlementKernel, recoveredOwnedReleaseTransitionKernel, renderRecoveredResourceReleaseKernel, resourceRecordKeyKernel, verifyExactResourceRecordBundleKernel, verifyRecoveredResourceReleaseKernel, withVerifiedResourceRecordBundleKernel)
import HostBootstrap.Lifecycle.RootedPlan (
    ChildFrameId (ChildFrameId),
    ParentFrameId (ParentFrameId),
    RootedPlanCatalog,
    recordedRootedPlanCatalogFramesKernel,
    rootedPlanCatalogRecordIdentityKernel,
    withRootedPlanCatalogEntriesKernel,
    withRootedPlanCatalogRootKernel,
 )
import HostBootstrap.Lifecycle.Session (
    FenceEpoch,
    IntentOrigin (NoHistory),
    LifecycleCursor,
    OperationSession,
    ProjectPermit,
    SessionError (SessionRecordCorrupt, SessionStoreFailure),
    SessionId,
    acknowledgeOutcome,
    advanceMigrationFrameAttemptKernel,
    attachRootedFrameSessionRecordKernel,
    cancelOpenedRootedFrameSessionRecordKernel,
    closeOperationSession,
    currentFence,
    fenceEpochWord,
    isOutcomeUnknownPhase,
    lifecycleCursorFrame,
    migrationFrameAttemptNumber,
    openProjectJournal,
    openRootedFrameSessionRecordKernel,
    operationSessionId,
    operationSessionMatchesPlan,
    projectPermitVersion,
    publishRootedSettlementRowKernel,
    readLegacyRootedTerminalAttemptKernel,
    readMigrationFrameAttemptKernel,
    registerOperationIntent,
    rootedDirectFrameSessionKeyKernel,
    rootedFrameSessionKeyKernel,
    rootedSettlementKeyKernel,
    rootedSettlementKeysKernel,
    sessionErrorMessage,
    sessionIdText,
    validatePreparedGateForSettlementKernel,
    verifyAllSessionsClosed,
    withLifecyclePrepareEntry,
    withOperationAdvance,
    withPreparedGate,
    withPreparedGateForEffect,
    withPreparedGateSuccessorForEffect,
 )
import HostBootstrap.ProjectPlan (renderSnapshot, stablePlanSnapshotDigest)
import HostBootstrap.ProjectPlan.Frame (currentFrameId)
import HostBootstrap.ProjectScope (Harness, Production)
import HostBootstrap.Protected (
    Expectation (ExpectVersion),
    ProtectedSession,
    ProtectedStore,
    RecordKey,
    RecordVersion,
    compareAndDeleteProtectedRecord,
    mkRecordKey,
    mkRecordName,
    protectedErrorMessage,
    protectedRecordBytes,
    protectedRecordVersion,
    protectedStoreIdentity,
    protectedStoreIdentityText,
    readProtectedRecord,
    recordKeyText,
    recordVersionWord,
    sessionStoreIdentity,
    withProtectedEntry,
 )
import HostBootstrap.Step (ClusterObjectProbeDescription, TeardownOutcome (..))

{- | The root's retained plan-indexed operation session and its latest permit.

The existential plan index cannot escape. The lock serializes all journal
transitions, and a refused transition poisons this in-memory handle so a caller
cannot reuse a permit after a partial durable write. The open durable session is
then left for recovery.
-}
data RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb where
    RootedOperationJournal ::
        ProtectedStore ->
        BrokerEpoch brokerGeneration ->
        OperationSession scope planId ->
        FenceEpoch scope planId ->
        (forall entry. ProtectedSession entry -> IO (Either Text ())) ->
        MVar (Maybe (ProjectPermit scope planId, [(Text, PreparedGate)])) ->
        MVar Bool ->
        RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb

type role RootedOperationJournal nominal nominal nominal nominal nominal nominal nominal

newRootedOperationJournalKernel ::
    RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    ProtectedStore ->
    BrokerEpoch brokerGeneration ->
    OperationSession scope planId ->
    FenceEpoch scope planId ->
    ProjectPermit scope planId ->
    IO (RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb)
newRootedOperationJournalKernel _frameSession store epoch session fence permit =
    RootedOperationJournal store epoch session fence (const (pure (Right ()))) <$> newMVar (Just (permit, [])) <*> newMVar False

-- | Retain the root's acquisition for validation inside every forward prepare entry.
newForwardRootedOperationJournalKernel ::
    RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId VerbUp ->
    ProtectedStore ->
    BrokerEpoch brokerGeneration ->
    OperationSession scope planId ->
    FenceEpoch scope planId ->
    ProjectPermit scope planId ->
    CommandAuthority scope rootPlanId rootFrame brokerGeneration VerbUp ExecutePhase ->
    LifecycleCursor scope rootPlanId rootFrame brokerGeneration VerbUp ExecutePhase ->
    IO (RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId VerbUp)
newForwardRootedOperationJournalKernel _frameSession store epoch session fence permit authority cursor =
    RootedOperationJournal store epoch session fence validate <$> newMVar (Just (permit, [])) <*> newMVar False
  where
    validate :: ProtectedSession entry -> IO (Either Text ())
    validate protected = do
        result <- withLifecyclePrepareEntry protected authority cursor (lifecycleCursorFrame cursor) (pure (Right ()))
        pure (either (Left . Text.pack . sessionErrorMessage) Right result)

withRootedOperationJournalKernel ::
    RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    ( forall planId.
      ProtectedStore ->
      BrokerEpoch brokerGeneration ->
      OperationSession scope planId ->
      FenceEpoch scope planId ->
      ProjectPermit scope planId ->
      [(Text, PreparedGate)] ->
      IO (Either Text (ProjectPermit scope planId, [(Text, PreparedGate)], result))
    ) ->
    IO (Either Text result)
withRootedOperationJournalKernel (RootedOperationJournal store epoch session fence _ state _) use = do
    result <- modifyMVar state $ \current -> case current of
        Nothing -> pure (Nothing, Right (Left "rooted operation journal: the retained permit is no longer usable"))
        Just (permit, pending) -> do
            attempted <- tryRootedJournalAction (use store epoch session fence permit pending)
            pure $ case attempted of
                Left exception -> (Nothing, Left exception)
                Right (Left failure) -> (Nothing, Right (Left failure))
                Right (Right (successor, nextPending, value)) -> (Just (successor, nextPending), Right (Right value))
    either throwIO pure result

tryRootedJournalAction :: IO result -> IO (Either SomeException result)
tryRootedJournalAction = try

{- | Close once, returning the same successful result for an exact in-process retry.

The close lock serializes retries. A failed close leaves the handle poisoned for
recovery, rather than issuing a completion for an unsettled operation.
-}
closeRootedOperationJournalKernel ::
    RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb -> IO (Either Text ())
closeRootedOperationJournalKernel journal@(RootedOperationJournal _ _ _ _ _ _ closed) =
    modifyMVar closed $ \alreadyClosed ->
        if alreadyClosed
            then pure (True, Right ())
            else do
                result <- withRootedOperationJournalKernel journal $ \store epoch session _fence permit pending ->
                    if not (null pending)
                        then pure (Left "rooted operation journal: unsettled gates prevent closure")
                        else do
                            entered <- withProtectedEntry store $ \protected -> do
                                live <- validateAllocatedBrokerEpochKernel protected epoch
                                case live of
                                    Left failure -> pure (Right (Left (Text.pack (show failure))))
                                    Right () -> do
                                        result <- closeOperationSession protected session permit
                                        pure (Right (either (Left . Text.pack . sessionErrorMessage) Right result))
                            pure $ case entered of
                                Left failure -> Left (Text.pack (show failure))
                                Right (Left failure) -> Left failure
                                Right (Right successor) -> Right (successor, [], ())
                pure (either (const False) (const True) result, result)

{- | Publish the exact unknown records for ordered operations before returning gates.

An outstanding gate is reused only for the same operation; newly admitted gates
consume the current permit in order. A failure invalidates the retained handle,
leaving any already committed unknown rows to recovery.
-}
prepareRootedOperationJournalKernel ::
    RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    [Text] ->
    IO (Either Text [PreparedGate])
prepareRootedOperationJournalKernel journal = prepareRootedOperationJournalWithObservationsKernel journal []

-- | Check the journal's retained authority before minting a node grant.
validateRootedJournalCoordinatesKernel ::
    RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    Text ->
    Word64 ->
    Text ->
    Text ->
    IO (Either Text Bool)
validateRootedJournalCoordinatesKernel journal runtimeStore generation localDigest token =
    withRootedOperationJournalKernel journal $ \journalStore epoch operationSession fence permit pending -> do
        observed <- withProtectedEntry journalStore $ \protected -> Right <$> currentFence protected permit
        let liveFence = case observed of Right (Right actual) -> fenceEpochWord actual == fenceEpochWord fence; _ -> False
        pure
            ( Right
                ( permit
                , pending
                , liveFence
                    && protectedStoreIdentityText (protectedStoreIdentity journalStore) == runtimeStore
                    && brokerEpochWord epoch == generation
                    && operationSessionMatchesPlan localDigest operationSession
                    && sessionIdText (operationSessionId operationSession) == token <> "-f" <> Text.pack (show (fenceEpochWord fence))
                    && fenceEpochWord fence > 0
                )
            )

-- | Package only the exact committed journal gate selected by the root.
packageRootedJournalGateKernel :: Text -> Text -> Text -> Text -> Word64 -> Bool -> PreparedGate -> Either Text ByteString
packageRootedJournalGateKernel localDigest catalog frame token generation effectAware gate = do
    requireGateCoordinate "the journal gate names another plan" (preparedGatePlan gate == localDigest)
    requireGateCoordinate "the journal gate names another session" (preparedGateSession gate == token <> "-f" <> Text.pack (show (preparedGateFence gate)))
    requireGateCoordinate "the journal gate has no observed fence" (preparedGateFence gate > 0)
    let fenced =
            renderFencedPreparedGatePackageKernel
                (GatePlanDigest localDigest)
                (GateCatalogIdentity catalog)
                (GateFrame frame)
                (GateSession token)
                (GateOperationKey (preparedGateOperation gate))
                (GateSupersessionGeneration generation)
                (GateFence (preparedGateFence gate))
                (GateAttempt (preparedGateAttempt gate))
                (GateJournalVersion (preparedGateJournalVersion gate))
    case (effectAware, preparedGateEffect gate) of
        (False, Nothing) -> Right fenced
        (True, Just (phase, digest)) -> renderEffectPreparedGatePackageKernel fenced phase digest
        _ -> Left "rooted node: the journal gate does not carry the requested effect"
  where
    requireGateCoordinate _ True = Right ()
    requireGateCoordinate detail False = Left ("rooted node: " <> detail)

{- | Prepare ordered operations under explicit effect coordinates. Callers must
authenticate or derive the coordinates before entering this private route.
-}
prepareRootedEffectJournalKernel ::
    RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    [(Text, Text, Text)] ->
    IO (Either Text [PreparedGate])
prepareRootedEffectJournalKernel journal effects
    | any invalidRootedEffect effects =
        pure (Left "rooted operation journal: invalid effect coordinates")
    | otherwise = prepareRootedOperationJournalWithChecksAndEffects journal [] [] (map (\(operation, _, _) -> operation) effects) (Just effects)

-- | Recheck the exact prerequisites before recording supplied effects.
prepareRootedEffectJournalForPrerequisitesKernel ::
    RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    [RootProbeIdentity] ->
    [RootedResourceObservation] ->
    [(Text, Text, Text)] ->
    IO (Either Text [PreparedGate])
prepareRootedEffectJournalForPrerequisitesKernel journal@(RootedOperationJournal store _ _ _ _ _ _) identities retained effects
    | any invalidRootedEffect effects =
        pure (Left "rooted operation journal: invalid effect coordinates")
    | otherwise = case selectRootedProbeObservationsKernel store identities retained of
        Left failure -> pure (Left failure)
        Right observations -> prepareRootedOperationJournalWithChecksAndEffects journal [] (zip identities observations) (map (\(operation, _, _) -> operation) effects) (Just effects)

invalidRootedEffect :: (Text, Text, Text) -> Bool
invalidRootedEffect (_, phase, digest) =
    not (isOutcomeUnknownPhase phase) || Text.null digest || Text.any (== '\t') digest

{- | Replace the retained gate only after the protected journal commits its
successor. The caller admits the prior effect observation before entering here.
An out-of-date request leaves the live journal available for settlement.
-}
advanceRootedEffectJournalKernel ::
    RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId VerbUp ->
    PreparedGate ->
    Maybe (Text, Maybe ByteString, ByteString) ->
    Text ->
    Text ->
    IO (Either Text PreparedGate)
advanceRootedEffectJournalKernel journal@(RootedOperationJournal _ _ _ _ validate _ _) prior resource phase digest =
    fmap (>>= id) $
        withRootedOperationJournalKernel journal $ \store epoch session fence permit pending ->
            case lookup operation pending of
                Just held
                    | held == prior
                    , Just (GateUnknownPhase priorPhase, GateCallDigest priorDigest) <- preparedGateEffect held
                    , phase /= priorPhase
                    , digest /= priorDigest
                    , preparedGateAttempt held < maxBound
                    , priorPhase /= effectBindingPendingPhase || (isNothing resource && isConcreteEffectPhase phase)
                    , not (invalidRootedEffect (operation, phase, digest)) -> do
                        entered <- withProtectedEntry store $ \protected -> do
                            acquisition <- validate protected
                            case acquisition of
                                Left failure -> pure (Right (Left failure))
                                Right () -> do
                                    live <- validateAllocatedBrokerEpochKernel protected epoch
                                    case live of
                                        Left failure -> pure (Right (Left (Text.pack (show failure))))
                                        Right () -> do
                                            exact <-
                                                if priorPhase == effectBindingPendingPhase
                                                    then pure (Right ())
                                                    else validatePreparedGateForSettlementKernel protected session prior permit
                                            case exact of
                                                Left failure -> pure (Right (Left (Text.pack (sessionErrorMessage failure))))
                                                Right () -> do
                                                    persisted <- case resource of
                                                        Nothing -> pure (Right ())
                                                        Just (frame, expected, bytes) ->
                                                            case managedPhaseCoordinates (GateUnknownPhase phase) of
                                                                Right (Just phases) ->
                                                                    persistResourcePhasePredecessorKernel protected (preparedGatePlan prior) frame operation phases expected bytes
                                                                _ ->
                                                                    persistResourceSettlementKernel protected (preparedGatePlan prior) frame operation expected bytes
                                                    case persisted of
                                                        Left failure -> pure (Right (Left failure))
                                                        Right () -> do
                                                            prepared <- withPreparedGateSuccessorForEffect protected session epoch fence prior phase digest permit $
                                                                \gate successor -> pure (Right (gate, successor))
                                                            pure (Right (either (Left . Text.pack . sessionErrorMessage) Right prepared))
                        pure $ case entered of
                            Left failure -> Left (Text.pack (show failure))
                            Right (Left failure) -> Left failure
                            Right (Right (gate, successor)) ->
                                Right (successor, map (replace gate) pending, Right gate)
                _ -> pure (Right (permit, pending, Left "rooted operation journal: invalid successor or stale predecessor"))
  where
    operation = preparedGateOperation prior
    replace gate row@(key, _)
        | key == operation = (key, gate)
        | otherwise = row

{- | Select exact plan-derived prerequisite identities before the entry-scoped
ownership and physical-version rechecks. This does not run backend probes or
establish that the supplied identity set is complete for an operation.
-}
prepareRootedOperationJournalForPrerequisitesKernel ::
    RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    [RootProbeIdentity] ->
    [RootedResourceObservation] ->
    [Text] ->
    IO (Either Text [PreparedGate])
prepareRootedOperationJournalForPrerequisitesKernel journal@(RootedOperationJournal store _ _ _ _ _ _) identities retained operations =
    case selectRootedProbeObservationsKernel store identities retained of
        Left failure -> pure (Left failure)
        Right observations -> prepareRootedOperationJournalWithChecks journal [] (zip identities observations) operations

-- | Recheck root-observed records in the same protected entry as preparation.
prepareRootedOperationJournalWithObservationsKernel ::
    RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    [RootedResourceObservation] ->
    [Text] ->
    IO (Either Text [PreparedGate])
prepareRootedOperationJournalWithObservationsKernel journal observations =
    prepareRootedOperationJournalWithChecks journal observations []

prepareRootedOperationJournalWithChecks ::
    RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    [RootedResourceObservation] ->
    [(RootProbeIdentity, RootedResourceObservation)] ->
    [Text] ->
    IO (Either Text [PreparedGate])
prepareRootedOperationJournalWithChecks journal observations prerequisites operations =
    prepareRootedOperationJournalWithChecksAndEffects journal observations prerequisites operations Nothing

prepareRootedOperationJournalWithChecksAndEffects ::
    forall scope rootPlanId brokerGeneration catalogId frame sessionId verb.
    RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    [RootedResourceObservation] ->
    [(RootProbeIdentity, RootedResourceObservation)] ->
    [Text] ->
    Maybe [(Text, Text, Text)] ->
    IO (Either Text [PreparedGate])
prepareRootedOperationJournalWithChecksAndEffects journal@(RootedOperationJournal _ _ _ _ validate _ _) observations prerequisites operations effects
    | null operations || any Text.null operations || length operations /= length (nub operations) =
        pure (Left "rooted operation journal: invalid or duplicate operation keys")
    | otherwise = withRootedOperationJournalKernel journal $ \store epoch session fence permit pending -> do
        entered <- withProtectedEntry store $ \protected -> do
            acquisition <- validate protected
            case acquisition of
                Left failure -> pure (Right (Left failure))
                Right () -> do
                    live <- validateAllocatedBrokerEpochKernel protected epoch
                    case live of
                        Left failure -> pure (Right (Left (Text.pack (show failure))))
                        Right () -> do
                            observedFence <- currentFence protected permit
                            case observedFence of
                                Left failure -> pure (Right (Left (Text.pack (sessionErrorMessage failure))))
                                Right current
                                    | fenceEpochWord current /= fenceEpochWord fence ->
                                        pure (Right (Left "rooted operation journal: the operation fence is stale"))
                                    | otherwise -> do
                                        checked <- traverse (validateRootedResourceObservationInEntryKernel protected) observations
                                        checkedPrerequisites <- traverse (uncurry (validateRootedProbePrerequisiteInEntryKernel protected)) prerequisites
                                        case sequence_ (checked ++ checkedPrerequisites) of
                                            Left failure -> pure (Right (Left failure))
                                            Right () -> Right <$> prepare protected epoch session fence permit pending operations []
        pure $ case entered of
            Left failure -> Left (Text.pack (show failure))
            Right outcome -> outcome
  where
    prepare ::
        forall protected planId.
        ProtectedSession protected ->
        BrokerEpoch brokerGeneration ->
        OperationSession scope planId ->
        FenceEpoch scope planId ->
        ProjectPermit scope planId ->
        [(Text, PreparedGate)] ->
        [Text] ->
        [PreparedGate] ->
        IO (Either Text (ProjectPermit scope planId, [(Text, PreparedGate)], [PreparedGate]))
    prepare _ _ _ _ permit pending [] collected = pure (Right (permit, pending, reverse collected))
    prepare protected epoch session fence permit pending (operation : rest) collected =
        case lookup operation pending of
            Just gate
                | preparedGateEffect gate == expectedEffect operation ->
                    prepare protected epoch session fence permit pending rest (gate : collected)
                | otherwise -> pure (Left "rooted operation journal: pending gate names another effect")
            Nothing -> do
                registered <- registerOperationIntent protected session operation NoHistory permit
                case registered of
                    Left failure -> pure (Left (Text.pack (sessionErrorMessage failure)))
                    Right registeredPermit -> do
                        prepared <- case expectedEffect operation of
                            Nothing -> withPreparedGate protected session epoch fence operation "EffectOutcomeUnknown" registeredPermit (\gate successor -> pure (Right (gate, successor)))
                            Just (GateUnknownPhase phase, GateCallDigest digest) ->
                                withPreparedGateForEffect protected session epoch fence operation phase digest registeredPermit (\gate successor -> pure (Right (gate, successor)))
                        case prepared of
                            Left failure -> pure (Left (Text.pack (sessionErrorMessage failure)))
                            Right (gate, successor) ->
                                prepare protected epoch session fence successor ((operation, gate) : pending) rest (gate : collected)

    expectedEffect operation = do
        supplied <- effects
        (phase, digest) <- lookup operation [(key, (phase, digest)) | (key, phase, digest) <- supplied]
        pure (GateUnknownPhase phase, GateCallDigest digest)

{- | Persist reported resource settlements before acknowledging their unknown gates.

The report is rechecked against the exact frame and ordered plan operations.
Unused projections remain pending after success; a definite node failure settles
all its prepared gates as terminal. Any partial write invalidates the retained
handle and leaves the durable session to recovery.
-}
settleRootedOperationJournalKernel ::
    RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    Text ->
    Text ->
    [Text] ->
    ByteString ->
    IO (Either Text ())
settleRootedOperationJournalKernel journal frame node projections raw =
    fmap (fmap (const ())) (settleRootedOperationJournalObservingKernel journal frame node projections raw)

-- | Serialize settlement and retention across the root's frame services.
settleRootedOperationJournalRetainingKernel ::
    MVar [RootedResourceObservation] ->
    RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    Text ->
    Text ->
    [Text] ->
    ByteString ->
    IO (Either Text ())
settleRootedOperationJournalRetainingKernel retained journal frame node projections raw =
    case readRootedNodeObservationForPlanKernel frame node projections raw of
        Left failure -> pure (Left failure)
        Right (RootedNodeObservation _ succeeded _ _) ->
            modifyMVar retained $ \previous -> do
                settled <- settleRootedOperationJournalObservingKernel journal frame node projections raw
                let next = case settled of
                        Right current | succeeded -> retainRootedResourceObservationsKernel previous current
                        _ -> previous
                pure (next, () <$ settled)

-- | Return only observations captured under the same entry as settlement.
settleRootedOperationJournalObservingKernel ::
    RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    Text ->
    Text ->
    [Text] ->
    ByteString ->
    IO (Either Text [RootedResourceObservation])
settleRootedOperationJournalObservingKernel journal frame node projections raw =
    case readRootedNodeObservationForPlanKernel frame node projections raw of
        Left failure -> pure (Left failure)
        Right (RootedNodeObservation _ succeeded _ entries) ->
            withRootedOperationJournalKernel journal $ \store epoch session fence permit pending -> do
                entered <- withProtectedEntry store $ \protected -> do
                    live <- validateAllocatedBrokerEpochKernel protected epoch
                    case live of
                        Left failure -> pure (Right (Left (Text.pack (show failure))))
                        Right () -> case traverse (\(RootedProjectedObservation key _ _) -> lookup key pending) entries of
                            Nothing -> pure (Right (Left "rooted operation journal: the observation has no prepared gate"))
                            Just [] -> pure (Right (Left "rooted operation journal: the observation has no node gate"))
                            Just gates@(first : _) -> do
                                current <- openProjectJournal protected (preparedGatePlan first)
                                observedFence <- currentFence protected permit
                                case (current, observedFence) of
                                    (Left failure, _) -> pure (Right (Left (Text.pack (sessionErrorMessage failure))))
                                    (_, Left failure) -> pure (Right (Left (Text.pack (sessionErrorMessage failure))))
                                    (Right currentPermit, Right currentEpoch)
                                        | projectPermitVersion currentPermit /= projectPermitVersion permit ->
                                            pure (Right (Left "rooted operation journal: the retained permit is stale"))
                                        | fenceEpochWord currentEpoch /= fenceEpochWord fence || any ((/= fenceEpochWord fence) . preparedGateFence) gates ->
                                            pure (Right (Left "rooted operation journal: the operation fence is stale"))
                                        | otherwise -> do
                                            checked <- traverse (\gate -> validatePreparedGateForSettlementKernel protected session gate permit) gates
                                            case sequence checked of
                                                Left failure -> pure (Right (Left (Text.pack (sessionErrorMessage failure))))
                                                Right _ -> do
                                                    resources <- traverse (\(RootedProjectedObservation _ _ resource, gate) -> checkResource protected session gate permit resource) (zip entries gates)
                                                    case sequence resources of
                                                        Left failure -> pure (Right (Left failure))
                                                        Right _ -> Right <$> settle protected session permit pending succeeded entries
                pure $ case entered of
                    Left failure -> Left (Text.pack (show failure))
                    Right outcome -> outcome
  where
    settle _ _ permit pending _ [] = pure (Right (permit, pending, []))
    settle protected session permit pending succeeded (RootedProjectedObservation operation taken resource : rest) =
        case lookup operation pending of
            Nothing -> pure (Left "rooted operation journal: the observation has no prepared gate")
            Just gate
                | not taken && succeeded -> settle protected session permit pending succeeded rest
                | otherwise -> do
                    persisted <- persistResource protected session gate permit resource
                    case persisted of
                        Left failure -> pure (Left failure)
                        Right () -> do
                            observed <- case resource of
                                Nothing -> pure (Right [])
                                Just (resourceFrame, _, _) -> fmap (fmap (: [])) (observeRootedResourceInEntryKernel protected resourceFrame (preparedGatePlan gate) operation)
                            case observed of
                                Left failure -> pure (Left failure)
                                Right current -> do
                                    acknowledged <- acknowledgeOutcome protected session gate (if succeeded then "Committed" else "StepObservedTerminal") () permit
                                    case acknowledged of
                                        Left failure -> pure (Left (Text.pack (sessionErrorMessage failure)))
                                        Right advanced -> withOperationAdvance advanced $ \() successor -> do
                                            remaining <- settle protected session successor (filter ((/= operation) . fst) pending) succeeded rest
                                            pure (fmap (\(next, nextPending, found) -> (next, nextPending, current ++ found)) remaining)

    checkResource _ _ _ _ Nothing = pure (Right ())
    checkResource protected session gate permit (Just (resourceFrame, expected, bytes)) = do
        valid <- validatePreparedGateForSettlementKernel protected session gate permit
        case valid of
            Left failure -> pure (Left (Text.pack (sessionErrorMessage failure)))
            Right () -> checkResourceSettlementKernel protected (preparedGatePlan gate) resourceFrame (preparedGateOperation gate) expected bytes
    persistResource _ _ _ _ Nothing = pure (Right ())
    persistResource protected session gate permit (Just (resourceFrame, expected, bytes)) = do
        valid <- validatePreparedGateForSettlementKernel protected session gate permit
        case valid of
            Left failure -> pure (Left (Text.pack (sessionErrorMessage failure)))
            Right () -> persistResourceSettlementKernel protected (preparedGatePlan gate) resourceFrame (preparedGateOperation gate) expected bytes

{- | Settle one authenticated reverse observation under its prepared gate.

The caller must first bind the observation to the exact rooted request and its
current teardown work. This transition records only that observation; it does
not manufacture a resource settlement or infer that a foreign object was ours.
-}
settleRootedReverseOperationJournalKernel ::
    RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    Text ->
    TeardownOutcome ->
    IO (Either Text ())
settleRootedReverseOperationJournalKernel journal operation outcome =
    withRootedOperationJournalKernel journal $ \store epoch session _fence permit pending ->
        case lookup operation pending of
            Nothing -> pure (Left "rooted operation journal: the reverse observation has no prepared gate")
            Just gate -> do
                entered <- withProtectedEntry store $ \protected -> do
                    live <- validateAllocatedBrokerEpochKernel protected epoch
                    case live of
                        Left failure -> pure (Right (Left (Text.pack (show failure))))
                        Right () -> do
                            acknowledged <- acknowledgeOutcome protected session gate (phase outcome) () permit
                            case acknowledged of
                                Left failure -> pure (Right (Left (Text.pack (sessionErrorMessage failure))))
                                Right advanced -> withOperationAdvance advanced $ \() successor ->
                                    pure (Right (Right successor))
                pure $ case entered of
                    Left failure -> Left (Text.pack (show failure))
                    Right (Left failure) -> Left failure
                    Right (Right successor) -> Right (successor, filter ((/= operation) . fst) pending, ())
  where
    phase TeardownReleased = "Released"
    phase (TeardownForeignRetained _) = "ObservedForeign"
    phase (TeardownRefused _) = "StepObservedTerminal"
    phase (TeardownFailed _) = "StepObservedTerminal"

{- | Release the owned records of objects hosted in a cluster, as part of the
release of that cluster. The caller names the hosted operations from the retained
plan and calls this only with the authenticated release of the cluster operation:
deleting the cluster removed every object in it. A hosted operation with no
record, or with a record already released, is left as it is.
-}
releaseHostedResourceRecordsKernel ::
    RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    Text ->
    [Text] ->
    IO (Either Text ())
releaseHostedResourceRecordsKernel _ _ _ [] = pure (Right ())
releaseHostedResourceRecordsKernel journal frameSession cluster hosted =
    withRootedFrameSessionKernel frameSession $ \attached _ _ _ frame _ _ _ _ _ ->
        if not attached
            then pure (Left "rooted operation journal: a hosted release requires an attached frame")
            else withRootedOperationJournalKernel journal $ \store epoch session _fence permit pending ->
                case lookup cluster pending of
                    Nothing -> pure (Left "rooted operation journal: the cluster release has no prepared gate")
                    Just gate -> do
                        entered <- withProtectedEntry store $ \protected -> do
                            live <- validateAllocatedBrokerEpochKernel protected epoch
                            case live of
                                Left failure -> pure (Right (Left (Text.pack (show failure))))
                                Right () -> do
                                    valid <- validatePreparedGateForSettlementKernel protected session gate permit
                                    case valid of
                                        Left failure -> pure (Right (Left (Text.pack (sessionErrorMessage failure))))
                                        Right () -> Right <$> releaseAll protected (preparedGatePlan gate) frame hosted
                        pure $ case entered of
                            Left failure -> Left (Text.pack (show failure))
                            Right (Left failure) -> Left failure
                            Right (Right ()) -> Right (permit, pending, ())
  where
    releaseAll _ _ _ [] = pure (Right ())
    releaseAll protected plan frame (resource : rest) = do
        released <- releaseOne protected plan frame resource
        either (pure . Left) (const (releaseAll protected plan frame rest)) released
    releaseOne protected plan frame resource =
        case resourceRecordKeyKernel plan frame resource >>= either (Left . protectedErrorMessage) Right . mkRecordKey of
            Left failure -> pure (Left failure)
            Right key -> do
                observed <- readProtectedRecord protected key
                case observed of
                    Left failure -> pure (Left (protectedErrorMessage failure))
                    Right Nothing -> pure (Right ())
                    Right (Just current) -> do
                        let previous = protectedRecordBytes current
                        case renderRecoveredResourceReleaseKernel plan frame resource previous of
                            -- An already released record has nothing left to carry.
                            Left "release predecessor is not owned" -> pure (Right ())
                            Left failure -> pure (Left failure)
                            Right successor -> persistResourceSettlementKernel protected plan frame resource (Just previous) successor

{- | Settle a recovered owned resource only after its exact release transition,
predecessor, broker epoch, and prepared operation gate all agree.
-}
settleRootedReverseResourceJournalKernel ::
    RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    Maybe (RecordKey, ByteString) ->
    Text ->
    TeardownOutcome ->
    ByteString ->
    ByteString ->
    IO (Either Text ())
settleRootedReverseResourceJournalKernel journal frameSession checkpoint operation outcome previous successor =
    withRootedFrameSessionKernel frameSession $ \attached _ lineage catalog frame _ token _ ordinal _ ->
        if not attached
            then pure (Left "rooted operation journal: release requires an attached frame")
            else case outcome of
                TeardownReleased -> settle lineage catalog frame token ordinal
                _ -> pure (Left "rooted operation journal: only a released outcome carries a release transition")
  where
    settle lineage catalog frame token ordinal = withRootedOperationJournalKernel journal $ \store epoch session _fence permit pending ->
        case lookup operation pending of
            Nothing -> pure (Left "rooted operation journal: the release has no prepared gate")
            Just gate -> do
                entered <- withProtectedEntry store $ \protected -> do
                    live <- validateAllocatedBrokerEpochKernel protected epoch
                    case live of
                        Left failure -> pure (Right (Left (Text.pack (show failure))))
                        Right () -> do
                            valid <- validatePreparedGateForSettlementKernel protected session gate permit
                            case valid of
                                Left failure -> pure (Right (Left (Text.pack (sessionErrorMessage failure))))
                                Right () -> case verifyRecoveredResourceReleaseKernel (preparedGatePlan gate) frame operation previous successor of
                                    Left failure -> pure (Right (Left failure))
                                    Right () -> do
                                        checked <- checkResourceSettlementKernel protected (preparedGatePlan gate) frame operation (Just previous) successor
                                        case checked of
                                            Left failure -> pure (Right (Left failure))
                                            Right () -> do
                                                recorded <- case checkpoint of
                                                    Nothing -> pure (Left "rooted operation journal: the release has no settlement checkpoint")
                                                    Just (key, row) -> case verifyCheckpoint lineage catalog frame token ordinal key row of
                                                        Left failure -> pure (Left failure)
                                                        Right () -> do
                                                            published <- publishRootedSettlementRowKernel protected key row
                                                            pure $ case published of
                                                                Left failure -> Left (Text.pack (sessionErrorMessage failure))
                                                                Right (_, present) | present == row -> Right ()
                                                                Right _ -> Left "rooted operation journal: the settlement checkpoint conflicts"
                                                case recorded of
                                                    Left failure -> pure (Right (Left failure))
                                                    Right () -> do
                                                        persisted <- persistResourceSettlementKernel protected (preparedGatePlan gate) frame operation (Just previous) successor
                                                        case persisted of
                                                            Left failure -> pure (Right (Left failure))
                                                            Right () -> do
                                                                acknowledged <- acknowledgeOutcome protected session gate "Released" () permit
                                                                case acknowledged of
                                                                    Left failure -> pure (Right (Left (Text.pack (sessionErrorMessage failure))))
                                                                    Right advanced -> withOperationAdvance advanced $ \() next -> pure (Right (Right next))
                pure $ case entered of
                    Left failure -> Left (Text.pack (show failure))
                    Right (Left failure) -> Left failure
                    Right (Right next) -> Right (next, filter ((/= operation) . fst) pending, ())

    verifyCheckpoint lineage catalog frame token ordinal key row = do
        scopedToken <- maybe (Left "the settlement checkpoint has no attached session") Right (rootedSettlementSessionTokenKernel frameSession)
        addresses <- traverse address [token, scopedToken]
        selected <- maybe (Left "the settlement checkpoint names another key") Right (lookup key addresses)
        body <-
            maybe (Left "the settlement checkpoint has different coordinates") Right $
                ByteString.stripPrefix (rootedSettlementHeaderKernel lineage catalog frame selected operation ordinal) row
        (_, recordedPrevious, recordedSuccessor) <- rootedReleaseTransition frame operation body
        require "the settlement checkpoint names a different resource transition" (recordedPrevious == previous && recordedSuccessor == successor)
      where
        address name = do
            expected <- sessionFailure (rootedSettlementKeyKernel lineage catalog frame name operation ordinal)
            pure (expected, name)

-- | Refuse an existing different settlement before any journal transition.
checkRootedSettlementRowKernel :: ProtectedStore -> RecordKey -> ByteString -> IO (Either Text ()) -> IO (Either Text ())
checkRootedSettlementRowKernel store key expected beforePublish = do
    observed <- withProtectedEntry store (\protected -> readProtectedRecord protected key)
    case observed of
        Left failure -> pure (Left (Text.pack (show failure)))
        Right (Just row) | protectedRecordBytes row /= expected -> pure (Left "the durable settlement row conflicts")
        _ -> beforePublish

-- | Use the authenticated opening nonce to distinguish separate attachments.
rootedSettlementSessionTokenKernel :: RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb -> Maybe Text
rootedSettlementSessionTokenKernel session = case session of
    OpenedRootedFrameSession{} -> Nothing
    AttachedRootedFrameSession (OpenedFrameFields _ _ _ _ _ token _ _ _ _ _) nonce _ _ _ ->
        Just (token <> "-" <> childConfigDigest nonce)

-- | Canonical checkpoint coordinates, preceding the single observation field.
rootedSettlementHeaderKernel :: Text -> Text -> Text -> Text -> Text -> Word64 -> ByteString
rootedSettlementHeaderKernel lineage catalog frame token operation ordinal =
    rootedSettlementPrefix lineage catalog frame token operation <> framedWord ordinal

rootedSettlementPrefix :: Text -> Text -> Text -> Text -> Text -> ByteString
rootedSettlementPrefix lineage catalog frame token operation =
    rootedSettlementFramePrefix lineage catalog frame token <> framedText operation

rootedSettlementFramePrefix :: Text -> Text -> Text -> Text -> ByteString
rootedSettlementFramePrefix lineage catalog frame token =
    ByteString.concat
        [ framedText "hostbootstrap/rooted-node-settlement"
        , framedWord 1
        , framedText "settled"
        , framedText lineage
        , framedText catalog
        , framedText frame
        , framedText token
        ]

data LegacyRootedSettlement
    = LegacyRootedSettlement RecordKey ByteString Text ByteString

readLegacyRootedSettlements ::
    ProtectedSession session ->
    Text ->
    Text ->
    Text ->
    Text ->
    IO (Either Text [LegacyRootedSettlement])
readLegacyRootedSettlements protected lineage catalog frame token = do
    listed <- rootedSettlementKeysKernel protected
    case listed of
        Left failure -> pure (Left (Text.pack (sessionErrorMessage failure)))
        Right keys -> fmap (fmap catMaybes . sequence) (traverse readCandidate keys)
  where
    prefix = rootedSettlementFramePrefix lineage catalog frame token
    readCandidate key = do
        found <- readProtectedRecord protected key
        pure $ case found of
            Left failure -> Left (Text.pack (show failure))
            Right (Just row)
                | Just fields <- ByteString.stripPrefix prefix (protectedRecordBytes row) -> do
                    require "the legacy rooted settlement must be at version one" (recordVersionWord (protectedRecordVersion row) == 1)
                    (rawOperation, ordinalAndObservation) <- takeAttachedField fields
                    operation <- either (const (Left "the legacy rooted settlement operation is not UTF-8")) Right (TextEncoding.decodeUtf8' rawOperation)
                    (rawOrdinal, observationField) <- takeAttachedField ordinalAndObservation
                    require "the legacy rooted settlement ordinal is malformed" (ByteString.length rawOrdinal == 8)
                    let ordinal = ByteString.foldl' (\acc byte -> acc * 256 + fromIntegral byte) 0 rawOrdinal
                    expectedKey <- sessionFailure (rootedSettlementKeyKernel lineage catalog frame token operation ordinal)
                    require "the legacy rooted settlement names another address" (key == expectedKey && ordinal > initialOrdinal)
                    (observation, trailing) <- takeAttachedField observationField
                    require "the legacy rooted settlement has trailing bytes" (ByteString.null trailing)
                    Right (Just (LegacyRootedSettlement key (protectedRecordBytes row) operation observation))
            _ -> Right Nothing

-- The original settlement is left at its legacy address. The attribution
-- records the old attached nonce and the corresponding closed attempt.
data LegacyRootedFailure = LegacyRootedFailure RecordKey ByteString

proveLegacyRootedFailures ::
    ProtectedSession session ->
    Bool ->
    Text ->
    Text ->
    Text ->
    Word64 ->
    ByteString ->
    [LegacyRootedSettlement] ->
    IO (Either Text [LegacyRootedFailure])
proveLegacyRootedFailures protected requireClosed physicalPlan frame token generation oldNonce settlements =
    fmap sequence (traverse prove settlements)
  where
    prove (LegacyRootedSettlement key row operation observation) =
        case failedReverse operation observation of
            Left failure -> pure (Left failure)
            Right () -> do
                retained <- readLegacyRootedTerminalAttemptKernel protected requireClosed physicalPlan token operation
                pure $ do
                    (sid, recordedGeneration, fence, stamp) <- sessionFailure retained
                    require "the legacy attempt belongs to another broker" (recordedGeneration == generation)
                    attributionKey <- legacyRootedAttemptKey key
                    let attribution =
                            ByteString.concat
                                [ framedText "hostbootstrap/rooted-legacy-attempt/v1"
                                , framedText physicalPlan
                                , framedText (sessionIdText sid)
                                , framedWord recordedGeneration
                                , framedWord fence
                                , framedWord stamp
                                , frameWire oldNonce
                                , framedText (childConfigDigest row)
                                ]
                    Right (LegacyRootedFailure attributionKey attribution)

    failedReverse operation raw = do
        RootedReverseObservation _ terminal resources <-
            readRootedReverseObservationForPlanKernel frame operation [operation] raw
        outcomes <- either (Left . Text.pack . handoffErrorMessage) Right (lifecycleObservationsFromWire terminal)
        case (outcomes, resources) of
            ([(key, "failed", _)], []) | key == operation -> Right ()
            _ -> Left "the legacy rooted settlement does not prove a completed failure"

legacyRootedAttemptKey :: RecordKey -> Either Text RecordKey
legacyRootedAttemptKey address =
    either (Left . protectedErrorMessage) Right $
        mkRecordKey ("rooted-legacy-attempt." <> childConfigDigest (TextEncoding.encodeUtf8 (recordKeyText address)))

readRootedLegacyAttemptNonce ::
    ProtectedSession session ->
    Text ->
    Maybe (Text, Word64) ->
    RecordKey ->
    ByteString ->
    IO (Either Text (Maybe ByteString))
readRootedLegacyAttemptNonce protected token expectedOrigin address legacyRow = case legacyRootedAttemptKey address of
    Left failure -> pure (Left failure)
    Right key -> do
        found <- readProtectedRecord protected key
        pure $ do
            row <- either (Left . Text.pack . show) Right found
            traverse readNonce row
  where
    readNonce row = do
        require "the rooted legacy attribution must be at version one" (recordVersionWord (protectedRecordVersion row) == 1)
        (domain, afterDomain) <- takeAttachedField (protectedRecordBytes row)
        require "the rooted legacy attribution domain differs" (domain == "hostbootstrap/rooted-legacy-attempt/v1")
        (physicalPlan, afterPlan) <- takeAttachedField afterDomain
        (session, afterSession) <- takeAttachedField afterPlan
        (generation, afterGeneration) <- takeAttachedField afterSession
        (fence, afterFence) <- takeAttachedField afterGeneration
        (stamp, afterStamp) <- takeAttachedField afterFence
        generationWord <- positiveWord generation
        fenceWord <- positiveWord fence
        _ <- positiveWord stamp
        require "the rooted legacy attribution names another operation session" $
            session == TextEncoding.encodeUtf8 (token <> "-f" <> Text.pack (show fenceWord))
        require "the rooted legacy attribution names another physical journal" $
            not (ByteString.null physicalPlan)
                && maybe True (\(plan, broker) -> physicalPlan == TextEncoding.encodeUtf8 plan && generationWord == broker) expectedOrigin
        (nonce, afterNonce) <- takeAttachedField afterStamp
        (digest, trailing) <- takeAttachedField afterNonce
        require "the rooted legacy attribution names different settlement bytes" $
            digest == TextEncoding.encodeUtf8 (childConfigDigest legacyRow) && ByteString.null trailing
        require "the rooted legacy attribution has no attachment nonce" (not (ByteString.null nonce))
        Right nonce
    positiveWord :: ByteString -> Either Text Word64
    positiveWord raw = do
        require "the rooted legacy attribution has invalid operation coordinates" $
            ByteString.length raw == 8 && ByteString.any (/= 0) raw
        pure (ByteString.foldl' (\acc byte -> acc * 256 + fromIntegral byte) 0 raw)

retainLegacyRootedFailure ::
    ProtectedSession session -> LegacyRootedFailure -> IO (Either Text ())
retainLegacyRootedFailure protected (LegacyRootedFailure key bytes) = do
    written <- publishRootedSettlementRowKernel protected key bytes
    pure $ do
        (version, observed) <- sessionFailure written
        require "the rooted legacy attribution changed" (recordVersionWord version == 1 && observed == bytes)

{- | Refuse unattributable legacy evidence before any new reverse session or
recovery handoff can publish its records. Direct reverse launches use the
exact child selected by the admitted catalog, even for deeper frames.
-}
preflightLegacyRootedRetryCatalogKernel ::
    ProtectedSession session ->
    RootInvocationAuthority scope brokerGeneration verb ->
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
    IO (Either Text ())
preflightLegacyRootedRetryCatalogKernel protected root catalog =
    foldM check (Right ()) children
  where
    generation = brokerEpochWord (rootAuthorityEpoch root)
    verb = projectVerbName (rootAuthorityVerb root)
    identity = rootedPlanCatalogRecordIdentityKernel catalog
    lineage =
        withRootedPlanCatalogRootKernel
            catalog
            (\_ _ plan _ _ -> stablePlanSnapshotDigest (renderSnapshot plan))
    children = withRootedPlanCatalogEntriesKernel catalog $
        \plan _ _ _ (ChildFrameId child) _ _ _ _ _ _ ->
            (child, stablePlanSnapshotDigest (renderSnapshot plan))

    check earlier (frame, plan) = case earlier >> sessionFailure (rootedDirectFrameSessionKeyKernel lineage identity frame) of
        Left failure -> pure (Left failure)
        Right key -> do
            let path = [frame]
                token = rootedFrameSessionToken True lineage identity frame verb path
                opened = rootedOpenedFrameRow lineage identity frame verb token initialStage path
            fmap (fmap (const ())) $
                checkLegacyRootedAttempt protected False True lineage identity frame token (plan, generation) path key opened

checkLegacyRootedAttempt ::
    ProtectedSession session ->
    Bool ->
    Bool ->
    Text ->
    Text ->
    Text ->
    Text ->
    (Text, Word64) ->
    [Text] ->
    RecordKey ->
    ByteString ->
    IO (Either Text [LegacyRootedFailure])
checkLegacyRootedAttempt protected requireClosed direct lineage catalog frame token (plan, generation) path key opened = do
    observed <- readLegacyRootedSettlements protected lineage catalog frame token
    case observed of
        Left failure -> pure (Left failure)
        Right [] -> pure (Right [])
        Right rows
            | let operations = [operation | LegacyRootedSettlement _ _ operation _ <- rows]
            , length operations /= length (nub operations) ->
                pure (Left "more than one legacy settlement names this rooted operation")
            | otherwise -> do
                receipts <- traverse lookupAttribution rows
                case sequence receipts of
                    Left failure -> pure (Left failure)
                    Right retained
                        | all isJust retained -> pure (Right [])
                        | otherwise -> verifyOriginal rows
  where
    lookupAttribution (LegacyRootedSettlement legacyKey row _ _) =
        readRootedLegacyAttemptNonce protected token (Just (plan, generation)) legacyKey row

    verifyOriginal rows = do
        attached <- readProtectedRecord protected key
        case attached of
            Left failure -> pure (Left (Text.pack (show failure)))
            Right (Just row) | direct && recordVersionWord (protectedRecordVersion row) == 2 ->
                case attachedRootedFrameSessionNonce lineage catalog path opened (protectedRecordBytes row) of
                    Right nonce -> proveLegacyRootedFailures protected requireClosed plan frame token generation nonce rows
                    Left failure -> pure (Left failure)
            _ -> pure (Left "the legacy rooted settlement has no retained original attachment")

{- | Refuse a legacy release with no independent successor before the
   abandoned-run bracket can allocate a new broker or change its lease.
-}
preflightLegacyRootedReleaseCheckpointKernel ::
    ProtectedSession session ->
    Text ->
    Text ->
    Text ->
    Text ->
    [Text] ->
    SessionId ->
    Text ->
    Word64 ->
    Word64 ->
    IO (Either SessionError ())
preflightLegacyRootedReleaseCheckpointKernel protected lineage catalog journalPlan frame canonicalPath sid operation generation fence =
    case [ token
         | (direct, path) <- [(False, canonicalPath), (True, [frame])]
         , let token = rootedFrameSessionToken direct lineage catalog frame "destroy" path
         , sessionIdText sid == token <> "-f" <> Text.pack (show fence)
         ] of
        [] -> pure (Right ())
        [token] -> do
            listed <- rootedSettlementKeysKernel protected
            case listed of
                Left failure -> pure (Left failure)
                Right keys -> do
                    rows <- traverse (readProtectedRecord protected) keys
                    case traverse (either (Left . SessionStoreFailure) Right) rows of
                        Left failure -> pure (Left failure)
                        Right retained
                            | any (ByteString.isPrefixOf (rootedSettlementPrefix lineage catalog frame token operation) . protectedRecordBytes) (catMaybes retained) ->
                                fmap (fmap (const ())) $
                                    readAbandonedRootedReleaseCheckpointKernel protected lineage catalog journalPlan frame canonicalPath sid operation generation fence
                            | otherwise -> pure (Right ())
        _ -> pure (Left (SessionRecordCorrupt "ambiguous legacy rooted release attachment"))

{- | Select the scoped release checkpoint belonging to an exact abandoned
reverse journal member. The catalog coordinates come from its recorded
manifest, and the session and fence come from the protected operation record.
A legacy unscoped release also requires the exact independently
retained resource successor at this physical plan's address.
-}
readAbandonedRootedReleaseCheckpointKernel ::
    ProtectedSession session ->
    Text ->
    Text ->
    Text ->
    Text ->
    [Text] ->
    SessionId ->
    Text ->
    Word64 ->
    Word64 ->
    IO (Either SessionError (Maybe (AbandonedRootedRelease session)))
readAbandonedRootedReleaseCheckpointKernel protected lineage catalog journalPlan frame canonicalPath =
    readRootedReleaseCheckpoint protected lineage catalog catalog journalPlan frame "destroy" [(False, canonicalPath), (True, [frame])]

{- | Production migration opens the exact retained child by its direct
attachment address. The protected reverse intent supplies the verb.
-}
readMigrationChildReleaseCheckpointKernel ::
    ProtectedSession session ->
    Text ->
    Text ->
    Text ->
    Text ->
    Text ->
    SessionId ->
    Text ->
    Word64 ->
    Word64 ->
    IO (Either SessionError (Maybe (AbandonedRootedRelease session)))
readMigrationChildReleaseCheckpointKernel protected lineage catalog journalPlan frame verb sid operation generation fence
    | verb `elem` ["down", "destroy"] = do
        attempt <- readMigrationFrameAttemptKernel protected lineage catalog frame verb
        case attempt of
            Left failure -> pure (Left failure)
            Right retained ->
                let address = maybe catalog (migrationFrameAttemptAddress catalog verb) (migrationFrameAttemptNumber retained)
                 in readRootedReleaseCheckpoint
                        protected
                        lineage
                        catalog
                        address
                        journalPlan
                        frame
                        verb
                        [(True, [frame])]
                        sid
                        operation
                        generation
                        fence
    | otherwise = pure (Left (SessionRecordCorrupt "the migration checkpoint has an invalid reverse verb"))

readRootedReleaseCheckpoint ::
    ProtectedSession session ->
    Text ->
    Text ->
    Text ->
    Text ->
    Text ->
    Text ->
    [(Bool, [Text])] ->
    SessionId ->
    Text ->
    Word64 ->
    Word64 ->
    IO (Either SessionError (Maybe (AbandonedRootedRelease session)))
readRootedReleaseCheckpoint protected lineage catalog addressCatalog journalPlan frame verb routes sid operation generation fence =
    case filter matches routes of
        [] -> pure (Right Nothing)
        [(direct, path)] -> readAttachment direct path
        _ -> pure (Left (SessionRecordCorrupt "ambiguous rooted release attachment"))
  where
    matches (direct, path) =
        sessionIdText sid == rootedFrameSessionToken direct lineage addressCatalog frame verb path <> "-f" <> Text.pack (show fence)

    readAttachment direct path = case keyFor direct lineage addressCatalog frame of
        Left failure -> pure (Left failure)
        Right key -> do
            observed <- readProtectedRecord protected key
            case observed of
                Left failure -> pure (Left (SessionStoreFailure failure))
                Right Nothing -> pure (Left (SessionRecordCorrupt "the abandoned rooted release attachment is absent"))
                Right (Just row)
                    | recordVersionWord (protectedRecordVersion row) /= 2 ->
                        pure (Left (SessionRecordCorrupt "the abandoned rooted release attachment has the wrong version"))
                    | otherwise -> do
                        let token = rootedFrameSessionToken direct lineage addressCatalog frame verb path
                            opening = rootedOpenedFrameRow lineage catalog frame verb token initialStage path
                        case attachedRootedFrameSessionNonce lineage catalog path opening (protectedRecordBytes row) of
                            Left failure -> pure (Left (SessionRecordCorrupt failure))
                            Right nonce -> selectCheckpoint token (token <> "-" <> childConfigDigest nonce)

    keyFor direct = if direct then rootedDirectFrameSessionKeyKernel else rootedFrameSessionKeyKernel

    selectCheckpoint legacyToken scopedToken = do
        listed <- rootedSettlementKeysKernel protected
        case listed of
            Left failure -> pure (Left failure)
            Right keys -> do
                scoped <- traverse (readCheckpoint scopedToken) keys
                case catMaybes <$> sequence scoped of
                    Left failure -> pure (Left failure)
                    Right [] -> do
                        legacy <- traverse (readCheckpoint legacyToken) keys
                        case catMaybes <$> sequence legacy of
                            Left failure -> pure (Left failure)
                            Right [] -> pure (Right Nothing)
                            Right [release@(_, predecessor, successor)] -> verifyLegacyRelease release predecessor successor
                            Right _ -> pure (Left multiple)
                    Right [release] -> pure (Right (Just (confirmed release)))
                    Right _ -> pure (Left multiple)

    confirmed (target, predecessor, successor) =
        AbandonedRootedRelease journalPlan (sessionIdText sid) operation generation fence target predecessor successor

    multiple = SessionRecordCorrupt "more than one rooted checkpoint names the abandoned operation"

    verifyLegacyRelease release predecessor successor =
        case resourceRecordKeyKernel journalPlan frame operation >>= either (Left . protectedErrorMessage) Right . mkRecordKey of
            Left failure -> pure (Left (SessionRecordCorrupt failure))
            Right key -> do
                observed <- readProtectedRecord protected key
                pure $ do
                    found <- either (Left . SessionStoreFailure) Right observed
                    parse (verifyRecoveredResourceReleaseKernel journalPlan frame operation predecessor successor)
                    case found of
                        Just row
                            | protectedRecordBytes row == successor
                            , recordVersionWord (protectedRecordVersion row) > 1 ->
                                Right (Just (confirmed release))
                        _ -> Left (SessionRecordCorrupt "the legacy rooted checkpoint has no independently verified resource successor")

    readCheckpoint token key = do
        observed <- readProtectedRecord protected key
        pure $ case observed of
            Left failure -> Left (SessionStoreFailure failure)
            Right (Just row)
                | Just body <- ByteString.stripPrefix (rootedSettlementPrefix lineage catalog frame token operation) (protectedRecordBytes row) -> do
                    requireRecord "the rooted release checkpoint has the wrong version" (recordVersionWord (protectedRecordVersion row) == 1)
                    (ordinalRaw, observationField) <- parse (takeAttachedField body)
                    requireRecord "the rooted release checkpoint has an invalid ordinal" (ByteString.length ordinalRaw == 8)
                    let ordinal = ByteString.foldl' (\acc byte -> acc * 256 + fromIntegral byte) 0 ordinalRaw
                    expected <- rootedSettlementKeyKernel lineage catalog frame token operation ordinal
                    requireRecord "the rooted release checkpoint is under another key" (ordinal > initialOrdinal && key == expected)
                    Just <$> parse (rootedReleaseTransition frame operation observationField)
            _ -> Right Nothing

    parse result = either (Left . SessionRecordCorrupt) Right result
    requireRecord reason = parse . require reason

rootedReleaseTransition :: Text -> Text -> ByteString -> Either Text (Text, ByteString, ByteString)
rootedReleaseTransition frame operation body = do
    (observation, trailing) <- takeAttachedField body
    require "the settlement checkpoint has trailing fields" (ByteString.null trailing)
    RootedReverseObservation _ terminal resources <- readRootedReverseObservationForPlanKernel frame operation [operation] observation
    outcomes <- either (Left . Text.pack . handoffErrorMessage) Right (lifecycleObservationsFromWire terminal)
    require "the settlement checkpoint does not report this release" (outcomes == [(operation, "released", "none")])
    case resources of
        [RootedReverseResource _ _ predecessor successor] -> Right (frame, predecessor, successor)
        _ -> Left (rootedFailure "the settlement checkpoint does not carry one exact resource transition")

{- | Attribute existing unscoped rows to their original attachment. A
separate attachment writes its own scoped successor.
-}
selectRootedSettlementAddressKernel ::
    ProtectedStore ->
    RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    RecordKey ->
    ByteString ->
    RecordKey ->
    ByteString ->
    IO (Either Text (RecordKey, ByteString))
selectRootedSettlementAddressKernel store frameSession legacyKey legacyRow scopedKey scopedRow = do
    entered <- withProtectedEntry store $ \entry -> do
        observed <- readProtectedRecord entry legacyKey
        case observed of
            Left failure -> pure (Left failure)
            Right Nothing -> pure (Right (Right (scopedKey, scopedRow)))
            Right (Just row)
                | recordVersionWord (protectedRecordVersion row) /= 1 ->
                    pure (Right (Left "the legacy rooted settlement must be at version one"))
                | AttachedRootedFrameSession (OpenedFrameFields _ _ _ _ _ token _ _ _ _ _) nonce _ _ _ <- frameSession ->
                    Right <$> do
                        attributed <- readRootedLegacyAttemptNonce entry token Nothing legacyKey (protectedRecordBytes row)
                        pure $ do
                            original <- attributed >>= maybe (Left "the legacy rooted settlement has no attributed attempt") Right
                            if nonce /= original
                                then Right (scopedKey, scopedRow)
                                else
                                    if protectedRecordBytes row == legacyRow
                                        then Right (legacyKey, legacyRow)
                                        else Left "the original rooted attempt reports a different settlement"
                | otherwise -> pure (Right (Left "the rooted settlement has no attached attempt"))
    pure (either (Left . Text.pack . show) id entered)

-- | Publish and read back one exact settlement without replacing a conflict.
publishRootedSettlementExactKernel :: ProtectedStore -> RecordKey -> ByteString -> IO (Either Text ())
publishRootedSettlementExactKernel store key expected = do
    entered <- withProtectedEntry store $ \protected -> Right <$> publishRootedSettlementRowKernel protected key expected
    pure $ case entered of
        Left failure -> Left ("rooted node: " <> Text.pack (show failure))
        Right (Left failure) -> Left ("rooted node: " <> Text.pack (sessionErrorMessage failure))
        Right (Right (_, present))
            | present /= expected -> Left "rooted node: the durable settlement row is not this preparation"
            | otherwise -> Right ()

-- | Root-observed physical record, scoped to its actual protected store.
data RootedResourceObservation = RootedResourceObservation Text RecordKey RecordVersion ByteString

-- | Replace only the same store and record key with the latest captured row.
retainRootedResourceObservationsKernel ::
    [RootedResourceObservation] -> [RootedResourceObservation] -> [RootedResourceObservation]
retainRootedResourceObservationsKernel = foldl retain
  where
    retain previous current@(RootedResourceObservation store key _ _) =
        filter (\(RootedResourceObservation oldStore oldKey _ _) -> oldStore /= store || oldKey /= key) previous ++ [current]

-- | Select exactly the requested plan resources, in plan order, from this store.
selectRootedResourceObservationsKernel ::
    ProtectedStore -> [(Text, Text, Text)] -> [RootedResourceObservation] -> Either Text [RootedResourceObservation]
selectRootedResourceObservationsKernel store coordinates retained = do
    keys <- traverse (\(plan, frame, resource) -> resourceRecordKeyKernel plan frame resource >>= either (Left . protectedErrorMessage) Right . mkRecordKey) coordinates
    if length keys /= length (nub keys)
        then Left "rooted resource observation: duplicate required resource"
        else traverse select keys
  where
    storeName = protectedStoreIdentityText (protectedStoreIdentity store)
    select key = case [row | row@(RootedResourceObservation name found _ _) <- retained, name == storeName && found == key] of
        [] -> Left "rooted resource observation: required resource was not observed"
        [row] -> Right row
        _ -> Left "rooted resource observation: duplicate retained resource"

{- | Select protected observations only through plan-derived probe identities.
This checks record identity, not backend readiness or grant authority.
-}
selectRootedProbeObservationsKernel ::
    ProtectedStore -> [RootProbeIdentity] -> [RootedResourceObservation] -> Either Text [RootedResourceObservation]
selectRootedProbeObservationsKernel store identities =
    selectRootedResourceObservationsKernel
        store
        [(plan, frame, operation) | identity <- identities, let (plan, frame, operation, _) = rootProbeIdentityCoordinatesKernel identity]

{- | Derive the complete ordered prerequisite set from the admitted node;
retained observations cannot add, omit or reorder its requirements. The
result establishes protected-record selection, not native backend readiness.
-}
selectPlannedRootPrerequisitesKernel ::
    ProtectedStore ->
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedStep scope planId configId (cfg scope) ->
    Text ->
    [RootedResourceObservation] ->
    Either Text (RootProbeIdentity, [(RootProbeIdentity, RootedResourceObservation)])
selectPlannedRootPrerequisitesKernel store plan node operation retained = do
    (target, prerequisites) <- either (Left . Text.pack . show) Right (plannedRootProbeIdentitiesKernel plan node operation)
    selected <- selectRootedProbeObservationsKernel store prerequisites retained
    pure (target, zip prerequisites selected)

observeRootedResourceInEntryKernel ::
    ProtectedSession session -> Text -> Text -> Text -> IO (Either Text RootedResourceObservation)
observeRootedResourceInEntryKernel protected frame plan operation =
    case resourceRecordKeyKernel plan frame operation >>= either (Left . protectedErrorMessage) Right . mkRecordKey of
        Left failure -> pure (Left failure)
        Right key -> do
            observed <- readProtectedRecord protected key
            pure $ case observed of
                Left failure -> Left (protectedErrorMessage failure)
                Right Nothing -> Left "rooted resource observation: resource record is absent"
                Right (Just record) -> do
                    let bytes = protectedRecordBytes record
                    _ <- verifyExactResourceRecordBundleKernel plan frame operation bytes
                    Right (RootedResourceObservation (protectedStoreIdentityText (sessionStoreIdentity protected)) key (protectedRecordVersion record) bytes)

-- | Compare both physical version and bytes while the caller holds the entry.
validateRootedResourceObservationInEntryKernel ::
    ProtectedSession session -> RootedResourceObservation -> IO (Either Text ())
validateRootedResourceObservationInEntryKernel protected (RootedResourceObservation store key version bytes)
    | protectedStoreIdentityText (sessionStoreIdentity protected) /= store =
        pure (Left "rooted resource observation: protected store differs")
    | otherwise = do
        observed <- readProtectedRecord protected key
        pure $ case observed of
            Left failure -> Left (protectedErrorMessage failure)
            Right Nothing -> Left "rooted resource observation: resource record is absent"
            Right (Just record)
                | protectedRecordVersion record /= version -> Left "rooted resource observation: physical version changed"
                | protectedRecordBytes record /= bytes -> Left "rooted resource observation: resource bytes changed"
                | otherwise -> Right ()

{- | Whether the observed record of this identity is a canonical released one.
A node's own released record is what a destroy leaves, so it is no evidence to
recheck before that node acquires again. A record that does not verify is not
reported released.
-}
rootedProbeRecordReleasedKernel :: RootProbeIdentity -> RootedResourceObservation -> Bool
rootedProbeRecordReleasedKernel identity (RootedResourceObservation _ _ _ bytes) =
    case verifyExactResourceRecordBundleKernel plan frame operation bytes of
        Left _ -> False
        Right bundle -> withVerifiedResourceRecordBundleKernel bundle (\_ _ _ -> False) (\_ _ _ _ _ _ _ -> True)
  where
    (plan, frame, operation, _) = rootProbeIdentityCoordinatesKernel identity

{- | Require the exact plan-derived prerequisite to remain an owned protected
record at the observed physical version. This is not backend readiness.
-}
validateRootedProbePrerequisiteInEntryKernel ::
    ProtectedSession session -> RootProbeIdentity -> RootedResourceObservation -> IO (Either Text ())
validateRootedProbePrerequisiteInEntryKernel protected identity observation@(RootedResourceObservation _ observedKey _ bytes) =
    case resourceRecordKeyKernel plan frame operation >>= either (Left . protectedErrorMessage) Right . mkRecordKey of
        Left failure -> pure (Left failure)
        Right expectedKey
            | expectedKey /= observedKey -> pure (Left "rooted probe prerequisite: resource identity differs")
            | otherwise -> case verifyExactResourceRecordBundleKernel plan frame operation bytes of
                Left failure -> pure (Left failure)
                Right bundle ->
                    withVerifiedResourceRecordBundleKernel
                        bundle
                        (\_ _ _ -> validateRootedResourceObservationInEntryKernel protected observation)
                        (\_ _ _ _ _ _ _ -> pure (Left "rooted probe prerequisite: resource is released"))
  where
    (plan, frame, operation, _) = rootProbeIdentityCoordinatesKernel identity

{- | The root's observation of one plan-owned in-cluster object: the admitted
identity, the description recovered from that identity alone, the exact current
unreleased record it was read under, and the native identity the cluster
reported. It grants nothing.
-}
data RootedClusterObjectObservation native
    = RootedClusterObjectObservation RootProbeIdentity ClusterObjectProbeDescription RootedResourceObservation native

rootedClusterObjectNativeKernel :: RootedClusterObjectObservation native -> native
rootedClusterObjectNativeKernel (RootedClusterObjectObservation _ _ _ native) = native

{- | Observe the plan-owned cluster, object store, registry or chart workload at the root.

The description comes only from the admitted plan through the exact identity,
so a foreign plan or another node selects nothing. The record must be current
and unreleased on both sides of the native query, which receives only that
description; a missing record, a released or replaced one, and a native
refusal (an absent kubeconfig or object) all refuse before any effect.
-}
observeRootedClusterObjectKernel ::
    ProtectedStore ->
    ProjectPlan scope specDigest planId configId cfg ->
    RootProbeIdentity ->
    (ClusterObjectProbeDescription -> IO (Either Text native)) ->
    IO (Either Text (RootedClusterObjectObservation native))
observeRootedClusterObjectKernel store plan identity observeNative
    | rootProbeIdentityFamilyKernel identity `notElem` [RootObjectStoreProbe, RootRegistryProbe, RootClusterProbe, RootChartWorkloadProbe] =
        pure (Left (refusal "the identity is not a cluster or in-cluster object resource"))
    | otherwise = do
        let (digest, frame, operation, _) = rootProbeIdentityCoordinatesKernel identity
        case withRootClusterObjectProbeDescriptionKernel plan identity id of
            Left failure -> pure (Left (refusal (Text.pack (show failure))))
            Right description -> do
                entered <- inEntry $ \protected -> do
                    observed <- observeRootedResourceInEntryKernel protected frame digest operation
                    case observed of
                        Left failure -> pure (Left failure)
                        Right row -> fmap (const row) <$> validateRootedProbePrerequisiteInEntryKernel protected identity row
                case entered of
                    Left failure -> pure (Left (refusal failure))
                    Right row -> do
                        native <- observeNative description
                        after <- inEntry (\protected -> validateRootedProbePrerequisiteInEntryKernel protected identity row)
                        pure $ case (native, after) of
                            (Left failure, _) -> Left (refusal ("the cluster did not report the declared object: " <> failure))
                            (_, Left failure) -> Left (refusal failure)
                            (Right reported, Right ()) -> Right (RootedClusterObjectObservation identity description row reported)
  where
    inEntry :: (forall session. ProtectedSession session -> IO (Either Text value)) -> IO (Either Text value)
    inEntry action = do
        entered <- withProtectedEntry store (fmap Right . action)
        pure $ case entered of
            Left failure -> Left (protectedErrorMessage failure)
            Right inner -> inner
    refusal cause = "rooted cluster object observation: " <> cause

{- | Reobserve the same identity rather than trusting the previous result: the
record must still be the bound one and the native identity, including its
conditional version, must be unchanged.
-}
recheckRootedClusterObjectKernel ::
    (Eq native) =>
    ProtectedStore ->
    ProjectPlan scope specDigest planId configId cfg ->
    RootedClusterObjectObservation native ->
    (ClusterObjectProbeDescription -> IO (Either Text native)) ->
    IO (Either Text ())
recheckRootedClusterObjectKernel store plan (RootedClusterObjectObservation identity _ row expected) observeNative = do
    observed <- observeRootedClusterObjectKernel store plan identity observeNative
    pure $ do
        RootedClusterObjectObservation _ _ currentRow actual <- observed
        if not (sameRow currentRow row)
            then Left "rooted cluster object recheck: the bound record changed"
            else
                if actual == expected
                    then Right ()
                    else Left "rooted cluster object recheck: the cluster object's identity or version changed"
  where
    sameRow (RootedResourceObservation storeA keyA versionA bytesA) (RootedResourceObservation storeB keyB versionB bytesB) =
        storeA == storeB && keyA == keyB && versionA == versionB && bytesA == bytesB

{- | Recover the owned generation only from the exact, still-current root row.
This is descriptive input to a native probe, not a readiness observation.
-}
observeRootedProviderGenerationInEntryKernel ::
    ProtectedSession session -> RootProbeIdentity -> RootedResourceObservation -> IO (Either Text Word64)
observeRootedProviderGenerationInEntryKernel = observeRootedGenerationInEntryKernel RootProviderProbe "provider"

-- | Read the exact owned share generation without preparing a mutation.
observeRootedShareGenerationInEntryKernel ::
    ProtectedSession session -> RootProbeIdentity -> RootedResourceObservation -> IO (Either Text Word64)
observeRootedShareGenerationInEntryKernel = observeRootedGenerationInEntryKernel RootDurableShareProbe "durable share"

observeRootedGenerationInEntryKernel ::
    RootProbeFamily -> Text -> ProtectedSession session -> RootProbeIdentity -> RootedResourceObservation -> IO (Either Text Word64)
observeRootedGenerationInEntryKernel family label protected identity observation@(RootedResourceObservation _ _ _ bytes)
    | rootProbeIdentityFamilyKernel identity /= family =
        pure (Left ("rooted " <> label <> " observation: resource has the wrong family"))
    | otherwise = do
        current <- validateRootedProbePrerequisiteInEntryKernel protected identity observation
        pure $ do
            current
            bundle <- verifyExactResourceRecordBundleKernel plan frame operation bytes
            withVerifiedResourceRecordBundleKernel
                bundle
                (\_ generation _ -> Right generation)
                (\_ _ _ _ _ _ _ -> Left ("rooted " <> label <> " observation: resource is released"))
  where
    (plan, frame, operation, _) = rootProbeIdentityCoordinatesKernel identity

-- | Read descriptive bytes for the gate's exact resource under an already-held entry.
readRootedResourcePredecessorInEntryKernel :: ProtectedSession session -> Text -> Text -> Text -> IO (Either Text (Maybe ByteString))
readRootedResourcePredecessorInEntryKernel protected frame plan operation =
    case resourceRecordKeyKernel plan frame operation >>= either (Left . protectedErrorMessage) Right . mkRecordKey of
        Left failure -> pure (Left failure)
        Right key -> do
            observed <- readProtectedRecord protected key
            pure $ case observed of
                Left failure -> Left (protectedErrorMessage failure)
                Right Nothing -> Right Nothing
                Right (Just record) -> do
                    let bytes = protectedRecordBytes record
                    _ <- verifyExactResourceRecordBundleKernel plan frame operation bytes
                    Right (Just bytes)

-- | Expose only the exact predecessor after checking the live prepared gate.
withRootedPreparedResourcePredecessorKernel ::
    RootedOperationJournal scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    Text ->
    (Maybe ByteString -> IO (Either Text ())) ->
    IO (Either Text ())
withRootedPreparedResourcePredecessorKernel journal frameSession operation use =
    withRootedFrameSessionKernel frameSession $ \attached _ _ _ frame _ _ _ _ _ ->
        if not attached
            then pure (Left "rooted operation journal: predecessor requires an attached frame")
            else do
                selected <- withRootedOperationJournalKernel journal $ \store epoch session _fence permit pending ->
                    case lookup operation pending of
                        Nothing -> pure (Left "rooted operation journal: predecessor has no prepared gate")
                        Just gate -> do
                            entered <- withProtectedEntry store $ \protected -> do
                                live <- validateAllocatedBrokerEpochKernel protected epoch
                                case live of
                                    Left failure -> pure (Right (Left (Text.pack (show failure))))
                                    Right () -> do
                                        valid <- validatePreparedGateForSettlementKernel protected session gate permit
                                        case valid of
                                            Left failure -> pure (Right (Left (Text.pack (sessionErrorMessage failure))))
                                            Right () -> Right <$> readRootedResourcePredecessorInEntryKernel protected frame (preparedGatePlan gate) (preparedGateOperation gate)
                            pure $ case entered of
                                Left failure -> Left (Text.pack (show failure))
                                Right (Left failure) -> Left failure
                                Right (Right predecessor) -> Right (permit, pending, predecessor)
                either (pure . Left) use selected

{- | One root-owned frame session through its two durable states.

Opened retains the root-selected coordinates and the exact durable row they
were published as. Attached nests that exact opening with the admitted nonce,
the first predecessor digest, and its own successor row. Neither constructor
retains a store, catalog, runtime, request, or response value: what escapes an
elimination is coordinates, and coordinates authorize nothing.
-}
data
    RootedFrameSession
        scope
        rootPlanId
        brokerGeneration
        catalogId
        frame
        sessionId
        verb
    where
    OpenedRootedFrameSession ::
        OpenedFrameFields verb ->
        RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb
    AttachedRootedFrameSession ::
        OpenedFrameFields verb ->
        ByteString ->
        Text ->
        RecordVersion ->
        ByteString ->
        RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb

-- A durable opening is retained directly, so an attachment cannot nest another attachment.
data OpenedFrameFields verb
    = OpenedFrameFields
        (ProjectVerb verb)
        Text
        Text
        Text
        [Text]
        Text
        Text
        Word64
        RecordKey
        RecordVersion
        ByteString

type role RootedFrameSession nominal nominal nominal nominal nominal nominal nominal

instance Show (RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb) where
    show OpenedRootedFrameSession{} = "RootedFrameSession <opened>"
    show AttachedRootedFrameSession{} = "RootedFrameSession <attached>"

{- | Open one root-owned session for an exact catalog frame.

Nothing here is caller-selected. The requester path is the catalog's own
descent chain to this frame, the session token is a digest of the root lineage,
catalog identity, frame, verb, opening mode, and requester path — opaque, and stable so that reopening
converges rather than forking — the stage is the fixed initial one, and the
next ordinal is the first nonzero one. The record key is derived from root
lineage, catalog identity, frame, and opening mode.

The runtime is checked before the store is opened, and it must be the root arm:
a keyless nested arm cannot open a session, which is what keeps journal
ownership at the topology root. The published row carries no
predecessor-response digest, because at this point nothing has been answered.

Both the frame and session indices are existential, so a caller cannot name the
type of one frame's session and be handed another's — the indices are minted by
the opening rather than chosen by whoever asked for it.
-}
withRootOpenedFrameSessionKernel ::
    RecursiveHandoffRuntime scope brokerGeneration verb ->
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
    ProtectedStore ->
    ProjectVerb verb ->
    Text ->
    ( forall frame sessionId.
      RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
      IO (Either Text ())
    ) ->
    IO (Either Text ())
{-# OPAQUE withRootOpenedFrameSessionKernel #-}
withRootOpenedFrameSessionKernel runtime catalog store verb requestedFrame use =
    withRootOpenedFrameSessionPathKernel False runtime catalog store verb requestedFrame use

-- | Open a session for a reverse child launched directly by the root owner.
withRootOpenedDirectFrameSessionKernel ::
    RecursiveHandoffRuntime scope brokerGeneration verb ->
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
    ProtectedStore ->
    ProjectVerb verb ->
    Text ->
    ( forall frame sessionId.
      RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
      IO (Either Text ())
    ) ->
    IO (Either Text ())
withRootOpenedDirectFrameSessionKernel runtime catalog store verb requestedFrame use =
    withRootOpenedFrameSessionPathKernel True runtime catalog store verb requestedFrame use

-- | The selected physical plan belongs to the same frame opening and store.
type role RecoveredFrameJournalSelection nominal nominal nominal nominal nominal nominal

data RecoveredFrameJournalSelection scope rootPlanId brokerGeneration catalogId frame sessionId
    = RecoveredFrameJournalSelection Text Text Text Text Text

withRecoveredFrameJournalSelectionKernel ::
    RecoveredFrameJournalSelection scope rootPlanId brokerGeneration catalogId frame sessionId ->
    (Text -> Text -> Text -> Text -> Text -> result) ->
    result
withRecoveredFrameJournalSelectionKernel (RecoveredFrameJournalSelection plan store catalog frame token) use =
    use plan store catalog frame token

{- | Open the exact frame selected by the abandoned Destroy root. The current
catalog was rebound from its recorded predecessor before this entry. Its
physical child plan and requester path remain addressable after interruption.
-}
withRecoveredDirectFrameSessionKernel ::
    RecursiveHandoffRuntime (Harness projectId runId) brokerGeneration VerbDestroy ->
    RecoveredRunContext projectId runId brokerGeneration ->
    RecoveredFrameTarget (Harness projectId runId) rootPlanId brokerGeneration ->
    ProtectedStore ->
    ( forall catalogId frame sessionId.
      RecoveredFrameJournalSelection (Harness projectId runId) rootPlanId brokerGeneration catalogId frame sessionId ->
      RootedFrameSession (Harness projectId runId) rootPlanId brokerGeneration catalogId frame sessionId VerbDestroy ->
      IO (Either Text ())
    ) ->
    IO (Either Text ())
withRecoveredDirectFrameSessionKernel runtime recovery =
    withRecoveredDirectSessionAtRoot
        runtime
        (recoveredRunDestroyRoot recovery)
        ("harness:" <> recoveredRunId recovery)
        (recoveredRunSnapshot recovery)

withRecoveredProductionDirectFrameSessionKernel ::
    RecursiveHandoffRuntime (Production projectId) brokerGeneration verb ->
    RootInvocationAuthority (Production projectId) brokerGeneration verb ->
    CanonicalPlanSnapshot ->
    RecoveredFrameTarget (Production projectId) rootPlanId brokerGeneration ->
    ProtectedStore ->
    ( forall catalogId frame sessionId.
      RecoveredFrameJournalSelection (Production projectId) rootPlanId brokerGeneration catalogId frame sessionId ->
      RootedFrameSession (Production projectId) rootPlanId brokerGeneration catalogId frame sessionId verb ->
      IO (Either Text ())
    ) ->
    IO (Either Text ())
withRecoveredProductionDirectFrameSessionKernel runtime root =
    withRecoveredDirectSessionAtRoot runtime root "production"

withRecoveredDirectSessionAtRoot ::
    RecursiveHandoffRuntime scope brokerGeneration verb ->
    RootInvocationAuthority scope brokerGeneration verb ->
    Text ->
    CanonicalPlanSnapshot ->
    RecoveredFrameTarget scope rootPlanId brokerGeneration ->
    ProtectedStore ->
    ( forall catalogId frame sessionId.
      RecoveredFrameJournalSelection scope rootPlanId brokerGeneration catalogId frame sessionId ->
      RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
      IO (Either Text ())
    ) ->
    IO (Either Text ())
withRecoveredDirectSessionAtRoot runtime root profile snapshot target store use =
    withRecoveredFrameTarget target (const (refuse "a recovered root has no child frame session")) $ \parent child ->
        withRecursiveHandoffRuntimeKernel runtime $ \atRoot project _scope runtimeStore generation verb _key current ->
            case admit atRoot project runtimeStore generation verb current of
                Left failure -> refuse failure
                Right () -> do
                    let frame = recoveredFrameName child
                        parentFrame = recoveredFrameName parent
                        path = [frame]
                    case catalogAddress frame of
                        Left failure -> refuse failure
                        Right catalogKey -> do
                            entered <- withProtectedEntry store $ \session ->
                                Right <$> do
                                    verified <- validateAllocatedBrokerEpochKernel session epoch
                                    case verified of
                                        Left failure -> pure (Left (Text.pack (show failure)))
                                        Right () -> do
                                            retained <- readProtectedRecord session catalogKey
                                            case recordedFrame frame parentFrame retained of
                                                Left failure -> pure (Left failure)
                                                Right physicalPlan -> do
                                                    opened <-
                                                        if profile == "production"
                                                            then selectMigrationFrameAttempt session lineage catalog physicalPlan frame expectedVerb
                                                            else pure (sessionFailure (recoveredDirectFrameOpening lineage catalog catalog frame expectedVerb))
                                                    case opened of
                                                        Left failure -> pure (Left failure)
                                                        Right (key, token, opening) -> do
                                                            observed <- openRootedFrameSessionRecordKernel session key opening
                                                            pure $ do
                                                                (version, bytes) <- sessionFailure observed
                                                                require "an unfinished attachment owns this recovered frame session" (bytes == opening)
                                                                pure (physicalPlan, key, token, opening, version)
                            case entered of
                                Left failure -> refuse (protectedErrorMessage failure)
                                Right (Left failure) -> refuse failure
                                Right (Right (physicalPlan, key, token, opening, version)) ->
                                    use
                                        (RecoveredFrameJournalSelection physicalPlan storeIdentity catalog frame token)
                                        (OpenedRootedFrameSession (OpenedFrameFields (rootAuthorityVerb root) lineage catalog frame path token initialStage initialOrdinal key version opening))
  where
    epoch = rootAuthorityEpoch root
    expectedEpoch = brokerEpochWord epoch
    installedProject = rootAuthorityProjectName root
    storeIdentity = rootAuthorityStoreIdentity root
    lineage = canonicalPlanSnapshotDigest snapshot
    expectedVerb = projectVerbName (rootAuthorityVerb root)
    catalog = "catalog/" <> installedProject <> "/" <> profile <> "/" <> Text.pack (show expectedEpoch)

    admit atRoot project runtimeStore generation verb current = do
        require
            "the recovery runtime is not its own reverse root"
            (atRoot && isNothing current && verb == expectedVerb && verb `elem` ["down", "destroy"])
        require "the recovery runtime names another project or generation" (project == installedProject && generation == expectedEpoch)
        require "the recovery runtime names another protected store" (runtimeStore == storeIdentity && protectedStoreIdentityText (protectedStoreIdentity store) == storeIdentity)

    catalogAddress frame = do
        require "the recovered child exceeds the requester component bound" (ByteString.length (TextEncoding.encodeUtf8 frame) <= maxRootedRequesterComponentBytes)
        either (Left . protectedErrorMessage) Right (mkRecordName catalog >>= mkRecordKey)

    recordedFrame frame parent observed = do
        record <- either (Left . protectedErrorMessage) (maybe (Left "the rebound catalog is absent") Right) observed
        require "the rebound catalog is not at its initial version" (recordVersionWord (protectedRecordVersion record) == 1)
        frames <- canonicalPlanRecoveryFramesKernel snapshot
        case frames of
            (rootFrame, _, _, _) : _ -> do
                entries <- recordedRootedPlanCatalogFramesKernel installedProject profile expectedEpoch storeIdentity (canonicalPlanSnapshotSpecDigest snapshot) lineage rootFrame (protectedRecordBytes record)
                case [(plan, reverse path) | (child, plan, path) <- entries, child == frame] of
                    [(plan, _ : ancestor : _)] | ancestor == parent -> Right plan
                    [(plan, [_])] | rootFrame == parent -> Right plan
                    _ -> Left "the rebound catalog does not select the admitted child edge"
            [] -> Left "the abandoned snapshot has no root frame"

    refuse = pure . Left . rootedFailure

{- | The attempt address distinguishes attached exchanges under one migration
broker. Previously published attachment and settlement bytes stay readable.
-}
recoveredDirectFrameOpening :: Text -> Text -> Text -> Text -> Text -> Either SessionError (RecordKey, Text, ByteString)
recoveredDirectFrameOpening lineage catalog address frame verb = do
    key <- rootedDirectFrameSessionKeyKernel lineage address frame
    let path = [frame]
        token = rootedFrameSessionToken True lineage address frame verb path
        opening = rootedOpenedFrameRow lineage catalog frame verb token initialStage path
    pure (key, token, opening)

migrationFrameAttemptAddress :: Text -> Text -> Word64 -> Text
migrationFrameAttemptAddress catalog verb attempt =
    catalog <> "/migration-reverse/" <> verb <> "/" <> Text.pack (show attempt)

selectMigrationFrameAttempt ::
    ProtectedSession session ->
    Text ->
    Text ->
    Text ->
    Text ->
    Text ->
    IO (Either Text (RecordKey, Text, ByteString))
selectMigrationFrameAttempt protected lineage catalog physical frame verb = do
    retained <- readMigrationFrameAttemptKernel protected lineage catalog frame verb
    case sessionFailure retained of
        Left failure -> pure (Left failure)
        Right attempt -> case migrationFrameAttemptNumber attempt of
            Nothing -> publish attempt 1
            Just value -> case openingAt value of
                Left failure -> pure (Left failure)
                Right opening@(address, _, bytes) -> do
                    previous <- readProtectedRecord protected address
                    case previous of
                        Left failure -> pure (Left (protectedErrorMessage failure))
                        Right Nothing -> pure (Right opening)
                        Right (Just receipt)
                            | recordVersionWord (protectedRecordVersion receipt) == 1
                            , protectedRecordBytes receipt == bytes ->
                                pure (Right opening)
                            | recordVersionWord (protectedRecordVersion receipt) == 2
                            , Right _ <- attachedRootedFrameSessionNonce lineage catalog [frame] bytes (protectedRecordBytes receipt)
                            , value < maxBound -> do
                                closed <- verifyAllSessionsClosed protected physical
                                case sessionFailure closed of
                                    Left failure -> pure (Left failure)
                                    Right _ -> publish attempt (value + 1)
                            | otherwise -> pure (Left "the retained migration frame attempt has an invalid attachment")
  where
    openingAt value =
        sessionFailure $
            recoveredDirectFrameOpening lineage catalog (migrationFrameAttemptAddress catalog verb value) frame verb

    publish attempt value = case openingAt value of
        Left failure -> pure (Left failure)
        Right opening ->
            fmap ((opening <$) . sessionFailure) (advanceMigrationFrameAttemptKernel protected attempt)

withRootOpenedFrameSessionPathKernel ::
    Bool ->
    RecursiveHandoffRuntime scope brokerGeneration verb ->
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
    ProtectedStore ->
    ProjectVerb verb ->
    Text ->
    ( forall frame sessionId.
      RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
      IO (Either Text ())
    ) ->
    IO (Either Text ())
withRootOpenedFrameSessionPathKernel direct runtime catalog store verb requestedFrame use =
    withRecursiveHandoffRuntimeKernel runtime $ \atRoot _project _tag _store generation runtimeVerb _keyDigest frame ->
        case admit atRoot generation runtimeVerb frame of
            Left failure -> pure (Left failure)
            Right (path, key, opened) -> do
                entered <- withProtectedEntry store $ \session ->
                    Right <$> openOrRestartDirect session generation path key opened
                case entered of
                    Left failure -> refused (Text.pack (show failure))
                    Right (Left failure) -> refused failure
                    Right (Right (version, present))
                        | present /= opened ->
                            refused "the durable rooted frame session row is not this opening"
                        | otherwise ->
                            use
                                ( OpenedRootedFrameSession
                                    ( OpenedFrameFields
                                        verb
                                        rootPlanDigest
                                        catalogIdentity
                                        requestedFrame
                                        path
                                        (sessionTokenFor path)
                                        openingStage
                                        initialOrdinal
                                        key
                                        version
                                        opened
                                    )
                                )
  where
    catalogIdentity = rootedPlanCatalogRecordIdentityKernel catalog
    rootPlanDigest = withRootedPlanCatalogRootKernel catalog (\_ _ plan _ _ -> stablePlanSnapshotDigest (renderSnapshot plan))
    verbName = projectVerbName verb
    -- The root itself settles an Up frame its own catalog proves empty; every
    -- other frame opens unsettled and advances only through its work.
    openingStage
        | verbName == "up" && either (const False) (const True) (rootedEmptyFrameProofKernel catalog requestedFrame) = "settled"
        | otherwise = initialStage

    admit atRoot generation runtimeVerb frame = do
        require "a keyless nested arm cannot open a root frame session" atRoot
        require "the runtime is not path-agnostic" (isNothing frame)
        require "the runtime verb differs from the session verb" (runtimeVerb == verbName)
        require "the broker generation is zero" (generation > 0)
        require "the root plan digest is empty" (not (Text.null rootPlanDigest))
        require "the catalog identity is empty" (not (Text.null catalogIdentity))
        path <- canonicalRequesterPath
        require "the root frame has no rooted requester path" (not (null path))
        key <- sessionFailure ((if direct then rootedDirectFrameSessionKeyKernel else rootedFrameSessionKeyKernel) rootPlanDigest catalogIdentity requestedFrame)
        let opened = renderOpenedRow path
        require
            "the rooted frame session row exceeds the durable bound"
            (fromIntegral (ByteString.length opened) <= maxWireBytes)
        pure (path, key, opened)

    {- The catalog's own descent chain to this frame, root-nearest-to-leaf —
    the exact order a sealed external relay envelope is built in, where every
    serving hop prepends its own current frame before forwarding. The root
    itself never appears, because it is the endpoint rather than a hop. Every
    component comes from an admitted descent edge, so a frame no edge names, a
    frame two edges name, and a chain that walks more levels than the catalog
    holds all refuse: a caller can name a frame and be told the one path that
    frame has, and can neither order nor extend it. -}
    canonicalRequesterPath
        | direct = case [parent | (parent, child) <- edges, child == requestedFrame] of
            _ | requestedFrame == rootFrame -> Left (rootedFailure "the root frame has no rooted requester path")
            [_] -> Right [requestedFrame]
            [] -> Left (rootedFailure "no admitted descent edge names the requested frame")
            _ -> Left (rootedFailure "more than one admitted descent edge names the requested frame")
        | otherwise = climb (length edges) requestedFrame []
      where
        edges =
            withRootedPlanCatalogEntriesKernel
                catalog
                (\_plan _binding _current (ParentFrameId parent) (ChildFrameId child) _raw _route _payload _config _payload' _keys -> (parent, child))
        rootFrame = withRootedPlanCatalogRootKernel catalog (\_ _ _ current _ -> currentFrameId current)
        climb remaining frame path
            | frame == rootFrame = Right path
            | remaining <= (0 :: Int) =
                Left (rootedFailure "the admitted descent chain does not reach the root frame")
            | otherwise = case [parent | (parent, child) <- edges, child == frame] of
                [parent] -> climb (remaining - 1) parent (frame : path)
                [] -> Left (rootedFailure "no admitted descent edge names the requested frame")
                _ -> Left (rootedFailure "more than one admitted descent edge names the requested frame")

    sessionTokenFor = rootedFrameSessionToken direct rootPlanDigest catalogIdentity requestedFrame verbName
    renderOpenedRow path =
        rootedOpenedFrameRow rootPlanDigest catalogIdentity requestedFrame verbName (sessionTokenFor path) openingStage path

    openOrRestartDirect ::
        forall session.
        ProtectedSession session ->
        Word64 ->
        [Text] ->
        RecordKey ->
        ByteString ->
        IO (Either Text (RecordVersion, ByteString))
    openOrRestartDirect session generation path key opened = do
        checked <- preflightLegacyAttempt session generation path key opened
        case checked of
            Left failure -> pure (Left failure)
            Right () -> openChecked session path key opened

    openChecked ::
        ProtectedSession session ->
        [Text] ->
        RecordKey ->
        ByteString ->
        IO (Either Text (RecordVersion, ByteString))
    openChecked session path key opened = do
        observed <- openRootedFrameSessionRecordKernel session key opened
        case observed of
            Left failure -> pure (Left (Text.pack (sessionErrorMessage failure)))
            Right exact@(_version, present)
                | present == opened -> pure (Right exact)
            Right (version, present)
                | direct
                , Right () <-
                    validateAttachedRootedFrameSessionRow
                        rootPlanDigest
                        catalogIdentity
                        path
                        opened
                        present -> do
                    current <- readProtectedRecord session key
                    case current of
                        Left failure -> pure (Left (Text.pack (show failure)))
                        Right (Just record)
                            | protectedRecordVersion record == version
                            , protectedRecordBytes record == present -> do
                                deleted <-
                                    compareAndDeleteProtectedRecord
                                        session
                                        key
                                        (ExpectVersion version)
                                case deleted of
                                    Left failure -> pure (Left (Text.pack (show failure)))
                                    Right () -> do
                                        restarted <- openRootedFrameSessionRecordKernel session key opened
                                        pure $ case restarted of
                                            Left failure -> Left (Text.pack (sessionErrorMessage failure))
                                            Right exact@(_restartedVersion, restartedBytes)
                                                | restartedBytes == opened -> Right exact
                                                | otherwise -> Left "the restarted rooted frame session differs from this opening"
                        _ -> pure (Left "the abandoned rooted frame session changed before restart")
            Right _ -> pure (Left "the durable rooted frame session row is not this opening")

    preflightLegacyAttempt ::
        ProtectedSession session ->
        Word64 ->
        [Text] ->
        RecordKey ->
        ByteString ->
        IO (Either Text ())
    preflightLegacyAttempt protected generation path key opened =
        case [plan | (child, plan) <- physicalPlans, child == requestedFrame] of
            [plan] -> do
                checked <-
                    checkLegacyRootedAttempt
                        protected
                        True
                        direct
                        rootPlanDigest
                        catalogIdentity
                        requestedFrame
                        (sessionTokenFor path)
                        (plan, generation)
                        path
                        key
                        opened
                case checked of
                    Left failure -> pure (Left failure)
                    Right evidence -> fmap sequence_ (traverse (retainLegacyRootedFailure protected) evidence)
            _ -> pure (Left "the rooted session has no exact physical plan")

    physicalPlans =
        withRootedPlanCatalogEntriesKernel catalog $ \plan _ _ _ (ChildFrameId frame) _ _ _ _ _ _ ->
            (frame, stablePlanSnapshotDigest (renderSnapshot plan))

    refused = pure . Left . rootedFailure

{- | Cancel an exact session which never crossed the attachment boundary.

The durable kernel rechecks the opening's version and bytes under the store
lock. Attached sessions refuse here and remain subject to terminal-report
recovery.
-}
cancelUnattachedRootedFrameSessionKernel ::
    ProtectedStore ->
    RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    IO (Either Text ())
cancelUnattachedRootedFrameSessionKernel store session =
    case session of
        OpenedRootedFrameSession (OpenedFrameFields _ _ _ _ _ _ _ _ key version opened) -> do
            cancelled <- withProtectedEntry store $ \protected ->
                Right <$> cancelOpenedRootedFrameSessionRecordKernel protected key version opened
            pure $ case cancelled of
                Left failure -> Left (rootedFailure (Text.pack (show failure)))
                Right (Left failure) -> Left (rootedFailure (Text.pack (sessionErrorMessage failure)))
                Right (Right ()) -> Right ()
        AttachedRootedFrameSession{} ->
            pure (Left (rootedFailure "an attached frame session cannot be cancelled as unused"))

{- | Attach one exact 'OpenFrame' to an already opened session, or replay it.

Everything is resolved before a byte is written. The runtime must still be the
root arm, the sealed external envelope path must equal the path the session
itself retains, and the request must decode as exactly an @OpenFrame@ — whose
only field is its nonce. A post-open request form cannot attach at all.

The replay identity is the attached row itself, and that row frames root
lineage, catalog identity, envelope path, and nonce together. Two attachments
therefore collide only when all four agree, so the same nonce under a different
lineage, catalog, or path is a different attachment rather than a replay of
this one.

The predecessor is the lowercase SHA-256 digest of the complete signed @Opened@
bytes as supplied — this module neither produces nor signs a response, and the
digest it records is of bytes it was handed rather than bytes it chose.
-}
withAttachedRootedFrameSessionKernel ::
    RecursiveHandoffRuntime scope brokerGeneration verb ->
    RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    ProtectedStore ->
    [Text] ->
    ByteString ->
    ByteString ->
    ( RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
      IO (Either Text ())
    ) ->
    IO (Either Text ())
{-# OPAQUE withAttachedRootedFrameSessionKernel #-}
withAttachedRootedFrameSessionKernel runtime opened store envelope request signedOpened use =
    case opened of
        AttachedRootedFrameSession{} ->
            pure (Left (rootedFailure "the rooted frame session is already attached"))
        OpenedRootedFrameSession fields@(OpenedFrameFields _ rootPlanDigest catalogIdentity _ path _ _ _ key version openedBytes) ->
            withRecursiveHandoffRuntimeKernel runtime $ \atRoot _project _tag _store _generation _verb _keyDigest frame ->
                case admit atRoot frame path rootPlanDigest catalogIdentity openedBytes of
                    Left failure -> pure (Left failure)
                    Right (nonce, predecessor, attached) -> do
                        entered <- withProtectedEntry store $ \session ->
                            Right
                                <$> attachRootedFrameSessionRecordKernel
                                    session
                                    key
                                    version
                                    openedBytes
                                    attached
                        case entered of
                            Left failure -> refused (Text.pack (show failure))
                            Right (Left failure) -> refused (Text.pack (sessionErrorMessage failure))
                            Right (Right attachedVersion) ->
                                use
                                    ( AttachedRootedFrameSession
                                        fields
                                        nonce
                                        predecessor
                                        attachedVersion
                                        attached
                                    )
  where
    admit atRoot frame path rootPlanDigest catalogIdentity openedBytes = do
        require "a keyless nested arm cannot attach a root frame session" atRoot
        require "the runtime is not path-agnostic" (isNothing frame)
        require "the sealed external envelope is not the session's own path" (envelope == path)
        require "the signed Opened response is empty" (not (ByteString.null signedOpened))
        require
            "the signed Opened response exceeds the durable bound"
            (fromIntegral (ByteString.length signedOpened) <= maxWireBytes)
        decoded <- either (Left . rootedFailure) Right (rootedLifecycleRequestFromWireKernel request)
        nonce <-
            withRootedLifecycleRequestKernel
                decoded
                Right
                (\_ _ _ _ _ _ -> postOpen)
                (\_ _ _ _ _ _ _ -> postOpen)
                (\_ _ _ _ _ _ _ -> postOpen)
                (\_ _ _ _ _ _ -> postOpen)
                (\_ _ _ _ _ _ -> postOpen)
        let predecessor = childConfigDigest signedOpened
            attached =
                renderAttachedRootedFrameSessionRow
                    rootPlanDigest
                    catalogIdentity
                    path
                    openedBytes
                    nonce
                    (TextEncoding.encodeUtf8 predecessor)
        require
            "the attached rooted frame session row exceeds the durable bound"
            (fromIntegral (ByteString.length attached) <= maxWireBytes)
        pure (nonce, predecessor, attached)

    postOpen = Left (rootedFailure "only an OpenFrame request attaches a rooted frame session")

    refused = pure . Left . rootedFailure

{- | Answer one exact 'OpenFrame' from the session the root already opened.

This is the join the live root endpoint stands on, and every value in the
answer comes from the left of it. The requester supplies an envelope and a
nonce; the session supplies the admitted canonical path, the opaque token, the
stage, and the next ordinal; and the response names the request only by the
digest of the exact bytes that arrived. Nothing a requester sent selects a
coordinate.

The envelope is checked as a grammar before it is checked as an identity, and
the grammar is the post-open request codec's own: one to 256 components, none
empty, none wider than 4,096 encoded bytes. A path that is malformed is refused
on those terms rather than compared, so an oversized or empty component never
reaches the session comparison at all. Only then must it equal the path this
session retains.

Signing is a continuation because this module cannot sign. It renders the exact
nine-field unsigned @Opened@, hands those bytes out, and takes back the
complete signed response; the durable attachment then records that response's
digest and reads it back before the caller may release it. So the order is
fixed in the one direction that matters — no answer leaves the root before the
root durably holds what it answered.

An already attached session refuses here rather than opening a second exchange,
and a post-open request form cannot reach this path at all, because the
attachment it delegates to admits only an @OpenFrame@.
-}
withRootedFrameOpeningKernel ::
    RecursiveHandoffRuntime scope brokerGeneration verb ->
    RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    ProtectedStore ->
    [Text] ->
    ByteString ->
    (ByteString -> IO (Either Text ByteString)) ->
    ( RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
      ByteString ->
      IO (Either Text ())
    ) ->
    IO (Either Text ())
{-# OPAQUE withRootedFrameOpeningKernel #-}
withRootedFrameOpeningKernel runtime session store envelope request sign use =
    withRootArmRecursiveHandoffRuntimeKernel runtime $
        \_project _tag _store generation _runtimeVerb _keyDigest ->
            withRootedFrameSessionKernel session $
                \attached _verb _lineage catalogIdentity _frame path token stage ordinal _predecessor ->
                    case admit attached generation catalogIdentity path token stage ordinal of
                        Left failure -> pure (Left failure)
                        Right unsigned -> do
                            signed <- sign unsigned
                            case signed of
                                Left failure -> pure (Left failure)
                                Right signedOpened ->
                                    case validateSignedOpening unsigned signedOpened of
                                        Left failure -> pure (Left failure)
                                        Right () ->
                                            withAttachedRootedFrameSessionKernel
                                                runtime
                                                session
                                                store
                                                envelope
                                                request
                                                signedOpened
                                                (\opened -> use opened signedOpened)
  where
    admit attached generation catalogIdentity path token stage ordinal = do
        require "an attached rooted frame session cannot answer a second opening" (not attached)
        require "the broker generation is zero" (generation > 0)
        require "the catalog identity is empty" (not (Text.null catalogIdentity))
        requireEnvelopeGrammar
        require "the sealed external envelope is not the session's own path" (envelope == path)
        decoded <- either (Left . rootedFailure) Right (rootedLifecycleRequestFromWireKernel request)
        _ <-
            withRootedLifecycleRequestKernel
                decoded
                Right
                (\_ _ _ _ _ _ -> postOpenOpening)
                (\_ _ _ _ _ _ _ -> postOpenOpening)
                (\_ _ _ _ _ _ _ -> postOpenOpening)
                (\_ _ _ _ _ _ -> postOpenOpening)
                (\_ _ _ _ _ _ -> postOpenOpening)
        either (Left . rootedFailure) Right $ do
            checkedDigest <- mkRequestDigest (childConfigDigest request)
            checkedSession <- mkLifecycleSession token
            checkedStage <- mkLifecycleStage stage
            checkedOrdinal <- mkLifecycleOrdinal ordinal
            rootedOpenedResponseUnsignedKernel checkedDigest path checkedSession checkedStage checkedOrdinal

    validateSignedOpening unsigned signedOpened = do
        response <- either (Left . rootedFailure) Right (rootedLifecycleResponseFromWireKernel signedOpened)
        isOpened <-
            withRootedLifecycleResponseKernel
                response
                (\_ _ _ _ _ _ -> Right True)
                (\_ _ _ _ _ _ _ _ _ _ _ -> Right False)
                (\_ _ _ _ _ _ _ _ -> Right False)
                (\_ _ _ _ _ _ _ _ -> Right False)
                (\_ _ _ _ _ _ _ _ -> Right False)
                (\_ _ _ _ _ _ _ _ -> Right False)
                (\_ _ _ _ _ _ _ _ -> Right False)
        require "the signed opening is not an Opened response" isOpened
        require
            "the signed opening differs from the rendered Opened response"
            (renderRootedLifecycleUnsignedResponseKernel response == unsigned)

    {- The sealed external ancestry uses the same grammar as the post-open
    inner path, and it is enforced before the identity comparison so a
    malformed envelope is refused on its own terms. -}
    requireEnvelopeGrammar = do
        require "the sealed external envelope is empty" (not (null envelope))
        require
            "the sealed external envelope exceeds the requester path depth"
            (length envelope <= maxRootedRequesterComponents)
        require
            "the sealed external envelope contains an empty component"
            (not (any Text.null envelope))
        require
            "the sealed external envelope contains an oversized component"
            ( all
                ( (<= maxRootedRequesterComponentBytes)
                    . ByteString.length
                    . TextEncoding.encodeUtf8
                )
                envelope
            )

    postOpenOpening =
        Left (rootedFailure "only an OpenFrame request opens a rooted frame exchange")

{- | Read one session's root-selected coordinates without opening a route.

The continuation receives whether this session has attached, its verb, root
lineage, catalog identity, frame, canonical requester path, opaque session
token, stage, next ordinal, and the first predecessor digest once one exists.
It receives no store, key, record version, catalog, runtime, request, or
response, and its result is fixed.
-}
withRootedFrameSessionKernel ::
    RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    ( Bool ->
      Text ->
      Text ->
      Text ->
      Text ->
      [Text] ->
      Text ->
      Text ->
      Word64 ->
      Maybe Text ->
      IO (Either Text ())
    ) ->
    IO (Either Text ())
{-# OPAQUE withRootedFrameSessionKernel #-}
withRootedFrameSessionKernel session use = case session of
    OpenedRootedFrameSession (OpenedFrameFields verb lineage catalogIdentity frame path token stage ordinal _ _ _) ->
        use False (projectVerbName verb) lineage catalogIdentity frame path token stage ordinal Nothing
    AttachedRootedFrameSession
        (OpenedFrameFields verb lineage catalogIdentity frame path token stage ordinal _ _ _)
        _
        predecessor
        _
        _ ->
            use True (projectVerbName verb) lineage catalogIdentity frame path token stage ordinal (Just predecessor)

{- | Eliminate only an attached Up session whose last root-issued successor is
the closed refusal stage or a durably acknowledged terminal receipt. The
continuation receives descriptive coordinates;
it receives no session constructor, store, request, or mutation capability.
-}
withFailedRootedFrameSessionKernel ::
    RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    (Text -> Text -> Text -> [Text] -> Text -> Word64 -> result) ->
    Either Text result
withFailedRootedFrameSessionKernel session use =
    case session of
        AttachedRootedFrameSession
            (OpenedFrameFields verb lineage catalog frame path token stage ordinal _ _ _)
            _
            _
            _
            _
                | projectVerbName verb /= "up" -> refused "the failed session is not an Up session"
                | stage `notElem` ["refused", "frame-complete", "receipt-recorded"] -> refused "the failed session has not reached a terminal failure stage"
                | otherwise -> Right (use lineage catalog frame path token ordinal)
        OpenedRootedFrameSession{} -> refused "the failed session was never attached"
  where
    refused = Left . rootedFailure

{- | Advance the in-memory conversation only from one exact paired response.

Durable node/terminal owners publish their rows before calling this kernel.
The successor therefore carries no mutation capability: it merely retains the
stage, ordinal, and predecessor digest the root's own canonical response chose.
-}
withAdvancedRootedFrameSessionKernel ::
    RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    ByteString ->
    ByteString ->
    ( RootedFrameSession scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
      IO (Either Text ())
    ) ->
    IO (Either Text ())
withAdvancedRootedFrameSessionKernel session request signedResponse use =
    case session of
        OpenedRootedFrameSession{} ->
            pure (Left (rootedFailure "an unattached frame session cannot advance"))
        AttachedRootedFrameSession (OpenedFrameFields verb lineage catalog frame path token currentStage ordinal key version openedBytes) nonce _ attachedVersion attachedBytes ->
            case advanced currentStage path token ordinal of
                Left failure -> pure (Left failure)
                Right (stage, successor) ->
                    use
                        ( AttachedRootedFrameSession
                            (OpenedFrameFields verb lineage catalog frame path token stage successor key version openedBytes)
                            nonce
                            (childConfigDigest signedResponse)
                            attachedVersion
                            attachedBytes
                        )
  where
    advanced currentStage path token ordinal = do
        require "a terminal rooted frame session cannot advance" (currentStage `notElem` ["refused", "receipt-recorded"])
        response <- either (Left . rootedFailure) Right (rootedLifecycleResponseFromWireKernel signedResponse)
        (digest, responsePath, responseSession, stage, successor) <-
            withRootedLifecycleResponseKernel
                response
                (\_ _ _ _ _ _ -> outside)
                (\d p s st o _ _ _ _ _ _ -> Right (d, p, s, st, o))
                (\d p s st o _ _ _ -> Right (d, p, s, st, o))
                (\d p s st o _ _ _ -> Right (d, p, s, st, o))
                (\d p s st o _ _ _ -> Right (d, p, s, st, o))
                (\d p s st o _ _ _ -> Right (d, p, s, st, o))
                (\d p s st o _ _ _ -> Right (d, p, s, st, o))
        require "the response answers another request" (digest == childConfigDigest request)
        require "the response echoes another requester path" (responsePath == path)
        require "the response echoes another session" (responseSession == token)
        require "the response does not advance the ordinal by exactly one" (ordinal < maxBound && successor == ordinal + 1)
        pure (stage, successor)
    outside = Left (rootedFailure "an Opened response cannot advance an attached frame session")

{- | Recognize only the exact attached successor of one known opening.

This parser is deliberately narrower than a general session-row decoder. It is
used only when a new, mode-exclusive reverse invocation finds the transport
exchange left by its dead predecessor. Durable node and terminal rows carry
the lifecycle progress; the attached row carries only the now-unusable child
nonce and response predecessor. A canonical exact successor may therefore be
removed and reopened atomically, while an ordinary forward opening, a foreign
opening, malformed framing, or a changed row still refuses.
-}
validateAttachedRootedFrameSessionRow ::
    Text ->
    Text ->
    [Text] ->
    ByteString ->
    ByteString ->
    Either Text ()
validateAttachedRootedFrameSessionRow rootPlanDigest catalogIdentity path openedBytes raw = do
    () <$ attachedRootedFrameSessionNonce rootPlanDigest catalogIdentity path openedBytes raw

attachedRootedFrameSessionNonce :: Text -> Text -> [Text] -> ByteString -> ByteString -> Either Text ByteString
attachedRootedFrameSessionNonce rootPlanDigest catalogIdentity path openedBytes raw = do
    (domain, afterDomain) <- takeAttachedField raw
    (version, afterVersion) <- takeAttachedField afterDomain
    (stage, afterStage) <- takeAttachedField afterVersion
    (opening, afterOpening) <- takeAttachedField afterStage
    (lineage, afterLineage) <- takeAttachedField afterOpening
    (catalog, afterCatalog) <- takeAttachedField afterLineage
    (componentCount, afterComponentCount) <- takeAttachedField afterCatalog
    afterPath <- takeAttachedPath path afterComponentCount
    (nonce, afterNonce) <- takeAttachedField afterPath
    (predecessor, trailing) <- takeAttachedField afterNonce
    require
        "the attached rooted frame session domain differs"
        (domain == TextEncoding.encodeUtf8 rootedFrameSessionDomain)
    require "the attached rooted frame session version differs" (version == wordBytes 1)
    require "the rooted frame session is not attached" (stage == "attached")
    require "the attached rooted frame session nests another opening" (opening == openedBytes)
    require
        "the attached rooted frame session has another root plan"
        (lineage == TextEncoding.encodeUtf8 rootPlanDigest)
    require
        "the attached rooted frame session has another catalog"
        (catalog == TextEncoding.encodeUtf8 catalogIdentity)
    require
        "the attached rooted frame session path count differs"
        (componentCount == wordBytes (fromIntegral (length path)))
    require "the attached rooted frame session nonce is empty" (not (ByteString.null nonce))
    require
        "the attached rooted frame session predecessor is not a digest"
        (isLowerHexDigest predecessor)
    require "the attached rooted frame session has trailing bytes" (ByteString.null trailing)
    pure nonce

takeAttachedPath :: [Text] -> ByteString -> Either Text ByteString
takeAttachedPath [] rest = Right rest
takeAttachedPath (expected : remaining) raw = do
    (component, rest) <- takeAttachedField raw
    require
        "the attached rooted frame session path differs"
        (component == TextEncoding.encodeUtf8 expected)
    takeAttachedPath remaining rest

takeAttachedField :: ByteString -> Either Text (ByteString, ByteString)
takeAttachedField =
    either
        (Left . rootedFailure . Text.pack . handoffErrorMessage)
        Right
        . takeHandoffFrame

renderAttachedRootedFrameSessionRow ::
    Text ->
    Text ->
    [Text] ->
    ByteString ->
    ByteString ->
    ByteString ->
    ByteString
renderAttachedRootedFrameSessionRow rootPlanDigest catalogIdentity path openedBytes nonce predecessor =
    ByteString.concat
        ( [ framedText rootedFrameSessionDomain
          , framedWord 1
          , framedText "attached"
          , frameWire openedBytes
          , framedText rootPlanDigest
          , framedText catalogIdentity
          , framedWord (fromIntegral (length path))
          ]
            ++ map framedText path
            ++ [frameWire nonce, frameWire predecessor]
        )

wordBytes :: Word64 -> ByteString
wordBytes = LazyByteString.toStrict . Builder.toLazyByteString . Builder.word64BE

isLowerHexDigest :: ByteString -> Bool
isLowerHexDigest digest =
    ByteString.length digest == 64
        && ByteString.all
            (\byte -> (byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 102))
            digest

rootedFrameSessionDomain :: Text
rootedFrameSessionDomain = "hostbootstrap/rooted-frame-session"

rootedFrameSessionToken :: Bool -> Text -> Text -> Text -> Text -> [Text] -> Text
rootedFrameSessionToken direct lineage catalog frame verb path =
    childConfigDigest . ByteString.concat $
        [ framedText "hostbootstrap/rooted-frame-session-token"
        , framedWord 2
        , framedText (if direct then "direct" else "canonical")
        , framedText lineage
        , framedText catalog
        , framedText frame
        , framedText verb
        , framedWord (fromIntegral (length path))
        ]
            <> map framedText path

rootedOpenedFrameRow :: Text -> Text -> Text -> Text -> Text -> Text -> [Text] -> ByteString
rootedOpenedFrameRow lineage catalog frame verb token stage path =
    ByteString.concat $
        [ framedText rootedFrameSessionDomain
        , framedWord 1
        , framedText "opened"
        , framedText lineage
        , framedText catalog
        , framedText frame
        , framedText verb
        , framedText token
        , framedText stage
        , framedWord initialOrdinal
        , framedWord (fromIntegral (length path))
        ]
            <> map framedText path

initialStage :: Text
initialStage = "open"

{- | Root-owned proof that the exact catalog-selected frame has no work: its one
catalog entry's admitted plan places no forward node in it and gives it no
descent. A forged or ambiguous selection, or any nonempty frame, refuses.
-}
rootedEmptyFrameProofKernel ::
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId -> Text -> Either Text ()
rootedEmptyFrameProofKernel catalog frame =
    case [ empty
         | (child, empty) <-
            withRootedPlanCatalogEntriesKernel
                catalog
                ( \plan _ _ _ (ChildFrameId child) _ _ _ _ _ _ ->
                    ( child
                    , all ((/= child) . plannedStepFrameIdKernel) (forwardKernel plan)
                        && case topologyDescentFromKernel (topologyKernel plan) child of
                            Nothing -> True
                            Just _ -> False
                    )
                )
         , child == frame
         ] of
        [True] -> Right ()
        [False] -> Left "the catalog-selected frame has admitted work"
        _ -> Left "the frame is not exactly one catalog entry"

initialOrdinal :: Word64
initialOrdinal = 1

maxRootedRequesterComponents :: Int
maxRootedRequesterComponents = 256

maxRootedRequesterComponentBytes :: Int
maxRootedRequesterComponentBytes = 4096

framedText :: Text -> ByteString
framedText = frameWire . TextEncoding.encodeUtf8

framedWord :: Word64 -> ByteString
framedWord = frameWire . wordBytes

sessionFailure :: Either SessionError result -> Either Text result
sessionFailure = either (Left . rootedFailure . Text.pack . sessionErrorMessage) Right

require :: Text -> Bool -> Either Text ()
require _ True = Right ()
require detail False = Left (rootedFailure detail)

rootedFailure :: Text -> Text
rootedFailure detail = "rooted frame session: " <> detail
