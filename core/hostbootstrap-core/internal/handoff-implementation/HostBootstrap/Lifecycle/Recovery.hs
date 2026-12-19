{-# LANGUAGE ExistentialQuantification #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}

-- | Snapshot-only frame reconstruction for configless teardown recovery.
module HostBootstrap.Lifecycle.Recovery (
    RecoveredProjectFrame,
    RecoveredFrameTarget,
    recoveredFrameTargetName,
    nativeProviderRecoveryGroupKernel,
    RecoveredForestDriveKernel (RecoveredForestDriveKernel),
    RecoveredRunContext (..),
    RecoveredResourceExecutor (..),
    RecoveredResourceRequest,
    recoveredRequestTarget,
    recoveredRequestAdapter,
    recoveredRequestRevision,
    recoveredRequestRecordKey,
    recoveredRequestOperation,
    recoveredRequestPredecessor,
    recoveredRequestSuccessor,
    RecoveredResourceRelease,
    recoveredReleaseCoordinates,
    verifyRecoveredForestReleaseKernel,
    runRecoveredFrameExecutor,
    withVerifiedRecoveredFrameRequestsKernel,
    driveRecoveredForestByFrameKernel,
    driveMigratedRecoveredForestByFrameKernel,
    withRecoveredFrameTarget,
    RecoveredChildMaterial,
    withRecoveredChildMaterialKernel,
    withRecoveredProductionChildMaterialKernel,
    verifyRecoveredProductionChildRoutesInEntryKernel,
    recoveredChildMaterialParts,
    recoveredFrameName,
    recoveredFrameParent,
    recoveredFrameAdapter,
    withRecoveredProjectFramesKernel,
    withMigratedRecoveredProjectFramesKernel,
    withRecoveredChildProjectionBinding,
    withRecoveredFrameBatchBindingKernel,
    withRecoveredProductionFrameBatchBindingKernel,
    withVerifiedRecoveredFrameWorkKernel,
    isRecoveredFrameBatchWireKernel,
    decodeRecoveryAdapterWire,
    isRecoveryAdapterWire,
    foldRecoveredFrameResources,
    RecoveredForestSettled,
    recoveredForestFrameOrder,
    recoveredForestOwnedCount,
    recoveredForestReleasedCount,
    recoveredForestPlanDigest,
    driveRecoveredForestKernel,
)
where

import Control.Concurrent.MVar (modifyMVar, newMVar, readMVar)
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Builder as Builder
import qualified Data.ByteString.Lazy as LazyByteString
import Data.List (nub, partition)
import Data.List.NonEmpty (NonEmpty)
import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64)
import HostBootstrap.Authority (BrokerEpoch, RootInvocationAuthority, VerbDestroy, brokerEpochWord, rootAuthorityEpoch, rootAuthorityProjectName)
import HostBootstrap.Authority.Kernel (rootAuthorityStoreIdentity, validateAllocatedBrokerEpochKernel)
import HostBootstrap.Handoff (
    HandoffBindingInput (..),
    HandoffError (HandoffBindingMismatch),
    HandoffPayloadKind (ProductionMigrationFrameWire, RecoveredFrameAdapterWire),
    HandoffScope,
    ProjectSigningKey,
    RecoveryProjectionBinding,
    RootBroker,
    childConfigDigest,
    mkRecoveryProjectionBinding,
    withRecoveryProjectionBindingInput,
 )
import HostBootstrap.Handoff.Recovery (isRecoveredFrameBatchWireKernel)
import qualified HostBootstrap.Handoff.Recovery as Wire
import HostBootstrap.Lifecycle.Plan (
    CanonicalPlanSnapshot,
    admitPersistedCanonicalPlanSnapshotKernel,
    canonicalPlanRecoveryEdgesKernel,
    canonicalPlanRecoveryFramesKernel,
    canonicalPlanRecoveryLiftRoutesKernel,
    canonicalPlanRecoveryProviderKernel,
    canonicalPlanResourceMembersKernel,
    canonicalPlanSnapshotBytes,
    canonicalPlanSnapshotConfigDigest,
    canonicalPlanSnapshotDigest,
    canonicalPlanSnapshotSpecDigest,
    decodeCanonicalRecoveryLiftKernel,
 )
import HostBootstrap.Lifecycle.ResourceRecord (
    RehydratedOwnershipReceipt,
    RehydratedReleasedTombstone,
    RehydratedResourceHandle,
    RehydratedResourceSet,
    foldRehydratedResourceSetKernel,
    recoveredOwnedReleaseTransitionKernel,
    rehydratedHandleFrameKernel,
    rehydratedHandleOperationKernel,
    rehydratedResourceSetDigestKernel,
    rehydratedResourceSetPlanKernel,
    rehydratedTombstoneFrameKernel,
    renderRecoveredResourceReleaseKernel,
 )

import qualified HostBootstrap.Lifecycle.RootedPlan.Internal as Catalog
import HostBootstrap.Lift.Context (LiftContext, liftContextFromLayers, liftLayers)
import HostBootstrap.ProjectScope (Harness, Production)
import HostBootstrap.Protected (
    ProtectedSession,
    ProtectedStore,
    mkRecordKey,
    mkRecordName,
    protectedErrorMessage,
    protectedRecordBytes,
    protectedRecordVersion,
    protectedStoreIdentity,
    protectedStoreIdentityText,
    readProtectedRecord,
    recordVersionWord,
    sessionStoreIdentity,
    withProtectedEntry,
 )
import HostBootstrap.Step (ProviderProbeDescription (IncusProviderProbe))

data RecoveredProjectFrame scope planId brokerGeneration frame
    = RecoveredProjectFrame
        Text
        (Maybe Text)
        (Maybe (Text, Word64))
        (RehydratedResourceSet scope planId brokerGeneration)

type role RecoveredProjectFrame nominal nominal nominal nominal

-- | Where a released member must be addressed in the admitted forest.
type role RecoveredFrameTarget nominal nominal nominal

data RecoveredFrameTarget scope planId brokerGeneration
    = forall frame. RecoveredRootTarget (RecoveredProjectFrame scope planId brokerGeneration frame)
    | forall parent child.
        RecoveredChildTarget
        (RecoveredProjectFrame scope planId brokerGeneration parent)
        (RecoveredProjectFrame scope planId brokerGeneration child)

withRecoveredFrameTarget ::
    RecoveredFrameTarget scope planId brokerGeneration ->
    (forall frame. RecoveredProjectFrame scope planId brokerGeneration frame -> result) ->
    ( forall parent child.
      RecoveredProjectFrame scope planId brokerGeneration parent ->
      RecoveredProjectFrame scope planId brokerGeneration child ->
      result
    ) ->
    result
withRecoveredFrameTarget target forRoot forChild = case target of
    RecoveredRootTarget frame -> forRoot frame
    RecoveredChildTarget parent child -> forChild parent child

recoveredFrameTargetName :: RecoveredFrameTarget scope planId brokerGeneration -> Text
recoveredFrameTargetName target = withRecoveredFrameTarget target recoveredFrameName (const recoveredFrameName)

-- | The non-secret plan and process route of one exact archived child edge.
type role RecoveredChildMaterial nominal nominal nominal

data RecoveredChildMaterial scope rootPlanId brokerGeneration
    = RecoveredChildMaterial Text Text Text CanonicalPlanSnapshot LiftContext

recoveredChildMaterialParts ::
    RecoveredChildMaterial scope rootPlanId brokerGeneration ->
    (Text -> Text -> Text -> CanonicalPlanSnapshot -> LiftContext -> result) ->
    result
recoveredChildMaterialParts (RecoveredChildMaterial parent frame lineage plan route) use = use parent frame lineage plan route

withRecoveredChildMaterialKernel ::
    ProtectedStore ->
    RecoveredRunContext projectId runId brokerGeneration ->
    RecoveredFrameTarget (Harness projectId runId) rootPlanId brokerGeneration ->
    (RecoveredChildMaterial (Harness projectId runId) rootPlanId brokerGeneration -> IO (Either Text result)) ->
    IO (Either Text result)
withRecoveredChildMaterialKernel store context =
    withRecoveredChildMaterialAtRoot
        store
        (recoveredRunDestroyRoot context)
        ("harness:" <> recoveredRunId context)
        (recoveredRunSnapshot context)

withRecoveredProductionChildMaterialKernel ::
    ProtectedStore ->
    RootInvocationAuthority (Production projectId) brokerGeneration verb ->
    CanonicalPlanSnapshot ->
    RecoveredFrameTarget (Production projectId) rootPlanId brokerGeneration ->
    (RecoveredChildMaterial (Production projectId) rootPlanId brokerGeneration -> IO (Either Text result)) ->
    IO (Either Text result)
withRecoveredProductionChildMaterialKernel store root = withRecoveredChildMaterialAtRoot store root "production"

withRecoveredChildMaterialAtRoot ::
    ProtectedStore ->
    RootInvocationAuthority scope brokerGeneration verb ->
    Text ->
    CanonicalPlanSnapshot ->
    RecoveredFrameTarget scope rootPlanId brokerGeneration ->
    (RecoveredChildMaterial scope rootPlanId brokerGeneration -> IO (Either Text result)) ->
    IO (Either Text result)
withRecoveredChildMaterialAtRoot store root profile snapshot target use
    | protectedStoreIdentityText (protectedStoreIdentity store) /= rootAuthorityStoreIdentity root =
        pure (Left "the child material belongs to another protected store")
    | otherwise =
        withRecoveredFrameTarget target (const (pure (Left "a recovered root has no child material"))) $ \parent child -> do
            material <- withProtectedEntry store $ \session ->
                Right <$> do
                    live <- validateAllocatedBrokerEpochKernel session epoch
                    case live of
                        Left failure -> pure (Left (Text.pack (show failure)))
                        Right () ->
                            readRecoveredChildMaterialAtEntry
                                session
                                (rootAuthorityProjectName root)
                                profile
                                (brokerEpochWord epoch)
                                snapshot
                                (recoveredFrameName parent)
                                (recoveredFrameName child)
            case material of
                Left failure -> pure (Left (protectedErrorMessage failure))
                Right (Left failure) -> pure (Left failure)
                Right (Right proved) -> use proved
  where
    epoch = rootAuthorityEpoch root

{- | Verify the original physical snapshots and lift routes without creating
a broker, journal, or handoff record.
-}
verifyRecoveredProductionChildRoutesInEntryKernel ::
    ProtectedSession session ->
    Text ->
    Word64 ->
    CanonicalPlanSnapshot ->
    Map.Map Text Text ->
    IO (Either Text ())
verifyRecoveredProductionChildRoutesInEntryKernel protected project generation snapshot required =
    case canonicalPlanRecoveryEdgesKernel snapshot of
        Left failure -> pure (Left failure)
        Right edges ->
            let selected = [(frame, parent) | (parent, frame) <- edges, Map.member frame required]
             in if Map.keysSet required /= Map.keysSet (Map.fromList selected)
                    then pure (Left "the recorded Production resource plans do not have exact lift routes")
                    else fmap (fmap (const ()) . sequence) (traverse check selected)
  where
    check (frame, parent) = do
        retained <- readRecoveredChildMaterialAtEntry protected project "production" generation snapshot parent frame
        pure $ do
            material <- retained
            recoveredChildMaterialParts material $ \_ _ _ physical _ ->
                if Map.lookup frame required == Just (canonicalPlanSnapshotDigest physical)
                    then Right ()
                    else Left "the recovered route does not select the physical Production child plan"

readRecoveredChildMaterialAtEntry ::
    ProtectedSession session ->
    Text ->
    Text ->
    Word64 ->
    CanonicalPlanSnapshot ->
    Text ->
    Text ->
    IO (Either Text (RecoveredChildMaterial scope rootPlanId brokerGeneration))
readRecoveredChildMaterialAtEntry protectedEntry project profile generation snapshot parentName frameName =
    case coordinates parentName frameName of
        Left failure -> pure (Left failure)
        Right (key, rootFrame, path) -> do
            observed <- readProtectedRecord protectedEntry key
            case catalogEntries rootFrame observed of
                Left failure -> pure (Left failure)
                Right retained -> readMaterial protectedEntry parentName frameName retained path
  where
    storeIdentity = protectedStoreIdentityText (sessionStoreIdentity protectedEntry)
    lineage = canonicalPlanSnapshotDigest snapshot
    spec = canonicalPlanSnapshotSpecDigest snapshot

    coordinates parent child = do
        frames <- canonicalPlanRecoveryFramesKernel snapshot
        rootFrame <- case frames of
            (frame, _, _, _) : _ -> Right frame
            _ -> Left "the retained child material has no root frame"
        routes <- canonicalPlanRecoveryLiftRoutesKernel snapshot
        let routeMap = Map.fromList [(to, (from, wire)) | (from, to, wire) <- routes]
        case Map.lookup child routeMap of
            Just (observedParent, _) | observedParent == parent -> do
                path <- ascend routeMap rootFrame child []
                key <-
                    either (Left . protectedErrorMessage) Right $
                        mkRecordName ("catalog/" <> project <> "/" <> profile <> "/" <> Text.pack (show generation)) >>= mkRecordKey
                Right (key, rootFrame, path)
            _ -> Left "the retained child route names another parent"

    ascend routes rootFrame frame path
        | frame == rootFrame = Right path
        | otherwise = case Map.lookup frame routes of
            Nothing -> Left "the recovered route does not reach the root frame"
            Just (parent, liftWire) -> ascend routes rootFrame parent ((frame, liftWire) : path)

    catalogChild frame entries = case filter ((== frame) . Catalog.recordedRootedChildSnapshotFrameKernel) entries of
        [entry] -> Right entry
        _ -> Left "the recovery catalog does not select exactly one child snapshot"

    catalogEntries rootFrame observed = do
        retained <- requiredRecord "the recovery catalog is absent" observed
        if recordVersionWord (protectedRecordVersion retained) == 1
            then Catalog.recordedRootedChildSnapshotsKernel project profile generation storeIdentity spec lineage rootFrame (protectedRecordBytes retained)
            else Left "the recovery catalog is not at its initial version"

    readMaterial ::
        ProtectedSession session ->
        Text ->
        Text ->
        [Catalog.RecordedRootedChildSnapshot] ->
        [(Text, ByteString)] ->
        IO (Either Text (RecoveredChildMaterial scope rootPlanId brokerGeneration))
    readMaterial session parent frame entries path =
        case catalogChild frame entries of
            Left failure -> pure (Left failure)
            Right selected -> do
                planRecord <- readNamed session (Catalog.recordedRootedChildSnapshotKeyKernel selected)
                choices <- traverse (decodeEdge session entries) path
                pure $ do
                    row <- requiredRecord "the retained child snapshot is absent" planRecord
                    plan <- Catalog.verifyRecordedRootedChildSnapshotKernel selected (recordVersionWord (protectedRecordVersion row)) (protectedRecordBytes row)
                    layers <- concatMap liftLayers <$> sequence choices
                    route <- either (Left . Text.pack) Right (liftContextFromLayers layers)
                    Right (RecoveredChildMaterial parent frame lineage plan route)

    decodeEdge session entries (frame, wire) = case catalogChild frame entries of
        Left failure -> pure (Left failure)
        Right entry -> do
            observed <- readNamed session (Catalog.recordedRootedChildPlacementKeyKernel entry)
            pure $ do
                row <- either (Left . protectedErrorMessage) Right observed
                placement <- traverse (\retained -> Catalog.verifyRecordedRootedChildPlacementKernel (recordVersionWord (protectedRecordVersion retained)) (protectedRecordBytes retained)) row
                decodeCanonicalRecoveryLiftKernel placement wire

    readNamed session address = case mkRecordKey address of
        Left failure -> pure (Left failure)
        Right key -> readProtectedRecord session key

    requiredRecord diagnostic = either (Left . protectedErrorMessage) (maybe (Left diagnostic) Right)

{- | A private entry token for low-level forest tests and the checked sweep.
The package facade cannot supply a driver that skips resource settlement.
-}
data RecoveredForestDriveKernel = RecoveredForestDriveKernel

-- | The actual reopened run, with Destroy as its only root authority.
type role RecoveredRunContext nominal nominal nominal

data RecoveredRunContext projectId runId brokerGeneration = RecoveredRunContext
    { recoveredRunId :: Text
    , recoveredRunSnapshot :: CanonicalPlanSnapshot
    , recoveredRunDestroyRoot :: RootInvocationAuthority (Harness projectId runId) brokerGeneration VerbDestroy
    , withRecoveredRunBroker ::
        forall result.
        ProjectSigningKey ->
        (HandoffScope (Harness projectId runId) -> RootBroker (Harness projectId runId) brokerGeneration VerbDestroy -> IO result) ->
        IO (Either Text result)
    }

-- | A request projected from one verified member of the recovered forest.
type role RecoveredResourceRequest nominal nominal nominal

data RecoveredResourceRequest scope planId brokerGeneration = RecoveredResourceRequest
    { recoveredRequestTarget :: RecoveredFrameTarget scope planId brokerGeneration
    , recoveredRequestAdapter :: Text
    , recoveredRequestRevision :: Word64
    , recoveredRequestRecordKey :: Text
    , recoveredRequestOperation :: Text
    , recoveredRequestPredecessor :: ByteString
    , recoveredRequestSuccessor :: ByteString
    }

{- | Enter one frame and acknowledge each authenticated reverse observation
before requesting its next member. The constructor is package-private.
-}
newtype RecoveredResourceExecutor = RecoveredResourceExecutor
    { executeRecoveredFrame ::
        forall projectId runId planId brokerGeneration.
        RecoveredRunContext projectId runId brokerGeneration ->
        RecoveredFrameTarget (Harness projectId runId) planId brokerGeneration ->
        NonEmpty (RecoveredResourceRequest (Harness projectId runId) planId brokerGeneration) ->
        (Text -> ByteString -> IO (Either Text ())) ->
        IO (Either Text ())
    }

{- | A checked outcome of the exact requested ownership transition. The
writer also checks this broker against the store's current allocation.
-}
type role RecoveredResourceRelease nominal nominal nominal nominal

data RecoveredResourceRelease scope planId id brokerGeneration
    = RecoveredResourceRelease (BrokerEpoch brokerGeneration) Text ByteString ByteString

recoveredReleaseCoordinates ::
    RecoveredResourceRelease scope planId id brokerGeneration ->
    (BrokerEpoch brokerGeneration, Text, ByteString, ByteString)
recoveredReleaseCoordinates (RecoveredResourceRelease epoch key predecessor successor) =
    (epoch, key, predecessor, successor)

verifyRecoveredForestReleaseKernel ::
    BrokerEpoch brokerGeneration ->
    RehydratedResourceHandle scope planId id brokerGeneration ->
    RehydratedOwnershipReceipt scope planId id brokerGeneration ->
    ByteString ->
    Either Text (RecoveredResourceRelease scope planId id brokerGeneration)
verifyRecoveredForestReleaseKernel epoch handle receipt observed = do
    (key, predecessor, expected) <- recoveredOwnedReleaseTransitionKernel handle receipt
    if observed == expected
        then Right (RecoveredResourceRelease epoch key predecessor observed)
        else Left "the recovered backend did not observe the exact requested release"

data RecoveredOwnedMember scope planId brokerGeneration
    = forall id. RecoveredOwnedMember
        (Text, Word64)
        (RehydratedResourceHandle scope planId id brokerGeneration)
        (RehydratedOwnershipReceipt scope planId id brokerGeneration)

data RecoveredRequestedMember scope planId brokerGeneration
    = forall id. RecoveredRequestedMember
        (RecoveredResourceRequest scope planId brokerGeneration)
        (RehydratedResourceHandle scope planId id brokerGeneration)
        (RehydratedOwnershipReceipt scope planId id brokerGeneration)

runRecoveredFrameExecutor ::
    RecoveredResourceExecutor ->
    RecoveredRunContext projectId runId brokerGeneration ->
    RecoveredFrameTarget (Harness projectId runId) planId brokerGeneration ->
    NonEmpty (RecoveredOwnedMember (Harness projectId runId) planId brokerGeneration) ->
    (forall id. RecoveredResourceRelease (Harness projectId runId) planId id brokerGeneration -> IO (Either Text ())) ->
    IO (Either Text ())
runRecoveredFrameExecutor executor context =
    withVerifiedRecoveredFrameRequestsKernel
        (rootAuthorityEpoch (recoveredRunDestroyRoot context))
        (canonicalPlanSnapshotDigest (recoveredRunSnapshot context))
        (executeRecoveredFrame executor context)
        Nothing

{- | Retain the exact source addresses and acknowledge each verified settlement
in request order while its frame executor is live.
-}
withVerifiedRecoveredFrameRequestsKernel ::
    BrokerEpoch brokerGeneration ->
    Text ->
    ( RecoveredFrameTarget scope planId brokerGeneration ->
      NonEmpty (RecoveredResourceRequest scope planId brokerGeneration) ->
      (Text -> ByteString -> IO (Either Text ())) ->
      IO (Either Text ())
    ) ->
    Maybe (RecoveredResourceRequest scope planId brokerGeneration -> IO (Either Text ())) ->
    RecoveredFrameTarget scope planId brokerGeneration ->
    NonEmpty (RecoveredOwnedMember scope planId brokerGeneration) ->
    (forall id. RecoveredResourceRelease scope planId id brokerGeneration -> IO (Either Text ())) ->
    IO (Either Text ())
withVerifiedRecoveredFrameRequestsKernel epoch sourcePlan execute retain target owned publish =
    case traverse request owned of
        Left failure -> pure (Left failure)
        Right requested -> do
            remaining <- newMVar (Right (NonEmpty.toList requested))
            executed <- execute target (fmap requestView requested) $ \key observed ->
                modifyMVar remaining $ \pending -> do
                    next <- settleOne key observed pending
                    pure (next, () <$ next)
            pending <- readMVar remaining
            pure $ do
                outstanding <- pending
                executed
                case outstanding of
                    [] -> Right ()
                    _ -> Left "the recovered frame completed with unsettled resources"
  where
    requestView (RecoveredRequestedMember requested _ _) = requested
    request (RecoveredOwnedMember (adapter, revision) handle receipt) = do
        let targetPlan = withRecoveredFrameTarget target framePlan (const framePlan)
        if targetPlan == sourcePlan
            then Right ()
            else Left "the recovered release belongs to another run snapshot"
        if recoveredFrameTargetName target == rehydratedHandleFrameKernel handle
            then Right ()
            else Left "the recovered release is addressed to another frame"
        operation <- rehydratedHandleOperationKernel handle receipt
        (key, predecessor, successor) <- recoveredOwnedReleaseTransitionKernel handle receipt
        pure (RecoveredRequestedMember (RecoveredResourceRequest target adapter revision key operation predecessor successor) handle receipt)
    framePlan = rehydratedResourceSetPlanKernel . recoveredFrameResources

    settleOne _ _ (Left failure) = pure (Left failure)
    settleOne _ _ (Right []) = pure (Left "the recovered frame reported another release after completion")
    settleOne key observed (Right (RecoveredRequestedMember requested handle receipt : pending))
        | key /= recoveredRequestRecordKey requested = pure (Left "the recovered frame reported another resource address")
        | observed == recoveredRequestPredecessor requested
        , Just verifyRetained <- retain =
            fmap (pending <$) (verifyRetained requested)
        | otherwise = case verifyRecoveredForestReleaseKernel epoch handle receipt observed of
            Left failure -> pure (Left failure)
            Right proof -> fmap (pending <$) (publish proof)

data RecoveredForestSettled scope planId brokerGeneration
    = RecoveredForestSettled Text [Text] Int Int

type role RecoveredForestSettled nominal nominal nominal

recoveredForestFrameOrder :: RecoveredForestSettled scope planId brokerGeneration -> [Text]
recoveredForestFrameOrder (RecoveredForestSettled _ frames _ _) = frames

recoveredForestOwnedCount :: RecoveredForestSettled scope planId brokerGeneration -> Int
recoveredForestOwnedCount (RecoveredForestSettled _ _ owned _) = owned

recoveredForestReleasedCount :: RecoveredForestSettled scope planId brokerGeneration -> Int
recoveredForestReleasedCount (RecoveredForestSettled _ _ _ released) = released

recoveredForestPlanDigest :: RecoveredForestSettled scope planId brokerGeneration -> Text
recoveredForestPlanDigest (RecoveredForestSettled plan _ _ _) = plan

recoveredFrameName :: RecoveredProjectFrame scope planId brokerGeneration frame -> Text
recoveredFrameName (RecoveredProjectFrame frame _ _ _) = frame

recoveredFrameParent :: RecoveredProjectFrame scope planId brokerGeneration frame -> Maybe Text
recoveredFrameParent (RecoveredProjectFrame _ parent _ _) = parent

recoveredFrameAdapter :: RecoveredProjectFrame scope planId brokerGeneration frame -> Maybe (Text, Word64)
recoveredFrameAdapter (RecoveredProjectFrame _ _ adapter _) = adapter

{- | Root-only construction of the exact parent-to-child recovery adapter.
The complete-set digest is part of the signed wire bytes, while the frame
values contribute the only accepted plan and edge coordinates.
-}
withRecoveredChildProjectionBinding ::
    RootBroker scope brokerGeneration verb ->
    RecoveredProjectFrame scope planId brokerGeneration parentFrame ->
    RecoveredProjectFrame scope planId brokerGeneration childFrame ->
    ( forall planDigest recoveryParent recoveryChild recoveryWireDigest.
      ByteString ->
      RecoveryProjectionBinding
        scope
        brokerGeneration
        verb
        planDigest
        recoveryParent
        recoveryChild
        recoveryWireDigest ->
      result
    ) ->
    Either HandoffError result
withRecoveredChildProjectionBinding broker parent child use = do
    let parentResources = recoveredFrameResources parent
        childResources = recoveredFrameResources child
        parentName = recoveredFrameName parent
        childName = recoveredFrameName child
        plan = rehydratedResourceSetPlanKernel parentResources
        setDigest = rehydratedResourceSetDigestKernel parentResources
    if recoveredFrameParent child /= Just parentName
        then Left (HandoffBindingMismatch "the recovered frames do not form the requested parent-child edge")
        else
            if rehydratedResourceSetDigestKernel childResources /= setDigest
                then Left (HandoffBindingMismatch "the recovered frames do not retain the same complete resource set")
                else do
                    adapter <-
                        maybe
                            (Left (HandoffBindingMismatch "the recovered child has no single reverse adapter"))
                            Right
                            (recoveredFrameAdapter child)
                    nested <- withRecoveryProjectionBindingInput plan parentName childName $ \input ->
                        let wire = recoveryAdapterWire setDigest childName adapter
                         in mkRecoveryProjectionBinding broker input wire (use wire)
                    nested

{- | Bind the complete batch for a catalog-selected child to its exact old
physical plan and to the root forest's edge and resource-set digest.
-}
withRecoveredFrameBatchBindingKernel ::
    RootBroker (Harness projectId runId) brokerGeneration VerbDestroy ->
    RecoveredFrameTarget (Harness projectId runId) planId brokerGeneration ->
    CanonicalPlanSnapshot ->
    NonEmpty (RecoveredResourceRequest (Harness projectId runId) planId brokerGeneration) ->
    ( forall planDigest recoveryParent recoveryChild recoveryWireDigest.
      HandoffBindingInput ->
      Wire.RecoveryChildPackage ->
      RecoveryProjectionBinding (Harness projectId runId) brokerGeneration VerbDestroy planDigest recoveryParent recoveryChild recoveryWireDigest ->
      result
    ) ->
    Either HandoffError result
withRecoveredFrameBatchBindingKernel = withRecoveredResourceBatchBinding RecoveredFrameAdapterWire

withRecoveredProductionFrameBatchBindingKernel ::
    RootBroker (Production projectId) brokerGeneration verb ->
    RecoveredFrameTarget (Production projectId) planId brokerGeneration ->
    CanonicalPlanSnapshot ->
    NonEmpty (RecoveredResourceRequest (Production projectId) planId brokerGeneration) ->
    ( forall planDigest recoveryParent recoveryChild recoveryWireDigest.
      HandoffBindingInput ->
      Wire.RecoveryChildPackage ->
      RecoveryProjectionBinding (Production projectId) brokerGeneration verb planDigest recoveryParent recoveryChild recoveryWireDigest ->
      result
    ) ->
    Either HandoffError result
withRecoveredProductionFrameBatchBindingKernel = withRecoveredResourceBatchBinding ProductionMigrationFrameWire

withRecoveredResourceBatchBinding ::
    HandoffPayloadKind ->
    RootBroker scope brokerGeneration verb ->
    RecoveredFrameTarget scope planId brokerGeneration ->
    CanonicalPlanSnapshot ->
    NonEmpty (RecoveredResourceRequest scope planId brokerGeneration) ->
    ( forall planDigest recoveryParent recoveryChild recoveryWireDigest.
      HandoffBindingInput ->
      Wire.RecoveryChildPackage ->
      RecoveryProjectionBinding scope brokerGeneration verb planDigest recoveryParent recoveryChild recoveryWireDigest ->
      result
    ) ->
    Either HandoffError result
withRecoveredResourceBatchBinding kind broker target retained requests use =
    withRecoveredFrameTarget target (const (Left (HandoffBindingMismatch "a root recovery frame has no handoff edge"))) $ \parent child -> do
        let parentSet = recoveredFrameResources parent
            childSet = recoveredFrameResources child
            parentName = recoveredFrameName parent
            childName = recoveredFrameName child
            lineage = rehydratedResourceSetPlanKernel parentSet
            digest = rehydratedResourceSetDigestKernel parentSet
        if recoveredFrameParent child == Just parentName && rehydratedResourceSetDigestKernel childSet == digest
            then Right ()
            else Left (HandoffBindingMismatch "the recovered frames do not share the same exact edge and resource set")
        let members = NonEmpty.toList requests
            adapters = map (\member -> Wire.RecoveredMemberAdapter (recoveredRequestOperation member) (recoveredRequestAdapter member) (recoveredRequestRevision member)) members
            requested = map (\member -> Wire.RecoveredFrameMember (recoveredRequestOperation member) (recoveredRequestPredecessor member)) members
            spec = canonicalPlanSnapshotSpecDigest retained
            work = Wire.RecoveredFrameWork (canonicalPlanSnapshotDigest retained) spec (canonicalPlanSnapshotConfigDigest retained) childName digest (canonicalPlanSnapshotBytes retained) requested
        (descriptor, package) <- either (Left . HandoffBindingMismatch) Right $ do
            descriptor <- Wire.renderRecoveredFrameAdaptersKernel (Wire.RecoveredFrameAdapters digest childName adapters)
            payload <- Wire.renderRecoveredFrameWorkKernel work
            successors <- withVerifiedRecoveredFrameWorkKernel spec childName descriptor payload (\_ -> map snd)
            if successors == map recoveredRequestSuccessor members
                then Right ()
                else Left "the recovered child plan produces a different resource release"
            package <- Wire.recoveryChildPackageKernel payload descriptor
            pure (descriptor, package)
        let bindingInput =
                HandoffBindingInput
                    { requestedSpecDigest = spec
                    , requestedPlanRevision = lineage
                    , requestedParentLineage = []
                    , requestedParentFrame = parentName
                    , requestedChildFrame = childName
                    , requestedPayloadKind = kind
                    , requestedChildConfigDigest = childConfigDigest (Wire.renderRecoveryChildPackageKernel package)
                    , requestedPhase = "teardown"
                    }
        nested <- withRecoveryProjectionBindingInput lineage parentName childName $ \input ->
            mkRecoveryProjectionBinding broker input descriptor (use bindingInput package)
        nested

{- | Join the signed startup fields to the exact child plan. A release
successor is descriptive here; executing the release still needs the live
Destroy exchange and its prepared permissions.
-}
withVerifiedRecoveredFrameWorkKernel ::
    Text ->
    Text ->
    ByteString ->
    ByteString ->
    (CanonicalPlanSnapshot -> [(Wire.RecoveredFrameMember, ByteString)] -> result) ->
    Either Text result
withVerifiedRecoveredFrameWorkKernel expectedSpec expectedFrame descriptor payload use = do
    Wire.RecoveredFrameAdapters digest frame adapters <- Wire.readRecoveredFrameAdaptersKernel descriptor
    work <- Wire.readRecoveredFrameWorkKernel payload
    if (frame, Wire.recoveredWorkFrame work, Wire.recoveredWorkSpec work, Wire.recoveredWorkSetDigest work) == (expectedFrame, expectedFrame, expectedSpec, digest)
        then Right ()
        else Left "the recovered startup work differs from the signed frame and set"
    snapshot <-
        admitPersistedCanonicalPlanSnapshotKernel
            (Wire.recoveredWorkSpec work)
            (Wire.recoveredWorkPlan work)
            (Just (Wire.recoveredWorkConfigDigest work))
            (Just (Wire.recoveredWorkSnapshot work))
    catalog <- canonicalPlanRecoveryFramesKernel snapshot
    resources <- canonicalPlanResourceMembersKernel snapshot
    pairs <- pairedMembers adapters (Wire.recoveredWorkMembers work)
    admitted <- traverse (checkMember snapshot catalog resources) pairs
    pure (use snapshot admitted)
  where
    pairedMembers [] [] = Right []
    pairedMembers (adapter : adapters) (member : members) = ((adapter, member) :) <$> pairedMembers adapters members
    pairedMembers _ _ = Left "the recovered work and adapter sizes differ"

    checkMember snapshot catalog resources (Wire.RecoveredMemberAdapter operation kind revision, member@(Wire.RecoveredFrameMember requested predecessor)) = do
        let declared = [(adapter, version) | (frame, operations, adapter, version) <- catalog, frame == expectedFrame, operation `elem` operations]
        if operation == requested && (expectedFrame, operation) `elem` resources && declared == [(kind, revision)]
            then Right ()
            else Left "a recovered release operation differs from its admitted reverse adapter"
        successor <- renderRecoveredResourceReleaseKernel (canonicalPlanSnapshotDigest snapshot) expectedFrame operation predecessor
        pure (member, successor)

recoveredFrameResources ::
    RecoveredProjectFrame scope planId brokerGeneration frame ->
    RehydratedResourceSet scope planId brokerGeneration
recoveredFrameResources (RecoveredProjectFrame _ _ _ resources) = resources

recoveryAdapterWire ::
    Text ->
    Text ->
    (Text, Word64) ->
    ByteString
recoveryAdapterWire setDigest frame (adapter, revision) =
    LazyByteString.toStrict . Builder.toLazyByteString . mconcat . map field $
        [ "hostbootstrap/recovered-frame-adapter"
        , "1"
        , TextEncoding.encodeUtf8 setDigest
        , TextEncoding.encodeUtf8 frame
        , TextEncoding.encodeUtf8 adapter
        , word revision
        ]
  where
    field bytes = Builder.word64BE (fromIntegral (ByteString.length bytes)) <> Builder.byteString bytes
    word = LazyByteString.toStrict . Builder.toLazyByteString . Builder.word64BE

-- | Whether the bytes open with the recovered-frame adapter tag.
isRecoveryAdapterWire :: ByteString -> Bool
isRecoveryAdapterWire bytes =
    ByteString.take 8 bytes == tagLength
        && ByteString.take (ByteString.length tag) (ByteString.drop 8 bytes) == tag
  where
    tag = "hostbootstrap/recovered-frame-adapter"
    tagLength = LazyByteString.toStrict (Builder.toLazyByteString (Builder.word64BE (fromIntegral (ByteString.length tag))))

{- | Decode the exact @hostbootstrap/recovered-frame-adapter@ wire the root
builds: complete-set digest, child frame, adapter kind, and revision. Any other
tag or version, a wrong field count, or trailing bytes refuses.
-}
decodeRecoveryAdapterWire :: ByteString -> Either Text (Text, Text, Text, Word64)
decodeRecoveryAdapterWire bytes = do
    (tag, r1) <- field bytes
    (version, r2) <- field r1
    (setDigest, r3) <- field r2
    (frame, r4) <- field r3
    (kind, r5) <- field r4
    (revisionBytes, r6) <- field r5
    if tag /= "hostbootstrap/recovered-frame-adapter" || version /= "1"
        then Left "the recovery adapter wire is not a recovered-frame adapter"
        else Right ()
    if ByteString.null r6 && ByteString.length revisionBytes == 8
        then Right ()
        else Left "the recovery adapter wire is malformed"
    text setDigest >>= \digest -> do
        childFrame <- text frame
        adapterKind <- text kind
        Right (digest, childFrame, adapterKind, ByteString.foldl' (\acc byte -> acc * 256 + fromIntegral byte) 0 revisionBytes)
  where
    field input
        | ByteString.length input < 8 = Left "the recovery adapter wire is truncated"
        | otherwise =
            let size = ByteString.foldl' (\acc byte -> acc * 256 + fromIntegral byte) (0 :: Word64) (ByteString.take 8 input)
                rest = ByteString.drop 8 input
             in if size > fromIntegral (ByteString.length rest)
                    then Left "the recovery adapter wire is truncated"
                    else Right (ByteString.take (fromIntegral size) rest, ByteString.drop (fromIntegral size) rest)
    text = either (const (Left "the recovery adapter wire is not valid text")) Right . TextEncoding.decodeUtf8'

withRecoveredProjectFramesKernel ::
    CanonicalPlanSnapshot ->
    RehydratedResourceSet scope planId brokerGeneration ->
    (forall frame. RecoveredProjectFrame scope planId brokerGeneration frame -> result -> result) ->
    result ->
    Either Text result
withRecoveredProjectFramesKernel snapshot resources consume initial = do
    if rehydratedResourceSetPlanKernel resources == canonicalPlanSnapshotDigest snapshot
        then Right ()
        else Left "the recovered frame resource set belongs to another plan"
    recoverProjectFrames snapshot resources consume initial

{- | Recover candidate frames over the superseded resource set only when both
snapshots describe exactly the same durable resource coordinates.
-}
withMigratedRecoveredProjectFramesKernel ::
    CanonicalPlanSnapshot ->
    CanonicalPlanSnapshot ->
    RehydratedResourceSet scope planId brokerGeneration ->
    (forall frame. RecoveredProjectFrame scope planId brokerGeneration frame -> result -> result) ->
    result ->
    Either Text result
withMigratedRecoveredProjectFramesKernel candidate superseded resources consume initial = do
    validateMigratedRecovery candidate superseded resources
    recoverProjectFrames candidate resources consume initial

validateMigratedRecovery ::
    CanonicalPlanSnapshot ->
    CanonicalPlanSnapshot ->
    RehydratedResourceSet scope planId brokerGeneration ->
    Either Text ()
validateMigratedRecovery candidate superseded resources = do
    if rehydratedResourceSetPlanKernel resources == canonicalPlanSnapshotDigest superseded
        then Right ()
        else Left "the migrated recovery resource set belongs to another superseded plan"
    candidateMembers <- canonicalPlanResourceMembersKernel candidate
    supersededMembers <- canonicalPlanResourceMembersKernel superseded
    if candidateMembers == supersededMembers
        then Right ()
        else Left "the migrated recovery snapshots have different resource membership"

type RecoveryAdapter = (Text, Word64)

recoverProjectFrames ::
    CanonicalPlanSnapshot ->
    RehydratedResourceSet scope planId brokerGeneration ->
    (forall frame. RecoveredProjectFrame scope planId brokerGeneration frame -> result -> result) ->
    result ->
    Either Text result
recoverProjectFrames snapshot resources consume initial = do
    (frames, adapters) <- recoveryFramesAndAdapters snapshot resources
    let step value coordinate = consume (projectRecoveredFrame resources adapters coordinate) value
    pure (foldl step initial frames)

projectRecoveredFrame ::
    RehydratedResourceSet scope planId brokerGeneration ->
    Map.Map (Text, Text) RecoveryAdapter ->
    (Text, Maybe Text) ->
    RecoveredProjectFrame scope planId brokerGeneration frame
projectRecoveredFrame resources adapters (frame, parent) =
    RecoveredProjectFrame frame parent projection resources
  where
    projection = case nub [adapter | ((owner, _), adapter) <- Map.toList adapters, owner == frame] of
        [adapter] -> Just adapter
        _ -> Nothing

recoveryFramesAndAdapters ::
    CanonicalPlanSnapshot ->
    RehydratedResourceSet scope planId brokerGeneration ->
    Either Text ([(Text, Maybe Text)], Map.Map (Text, Text) RecoveryAdapter)
recoveryFramesAndAdapters snapshot resources = do
    rows <- canonicalPlanRecoveryFramesKernel snapshot
    edges <- canonicalPlanRecoveryEdgesKernel snapshot
    mapM_ admitAdapter rows
    let names = nub [frame | (frame, _, _, _) <- rows]
        frames = [(name, lookup name [(child, parent) | (parent, child) <- edges]) | name <- names]
        entries = [((frame, operation), (kind, revision)) | (frame, operations, kind, revision) <- rows, operation <- operations]
        adapters = Map.fromList entries
    if Map.size adapters == length entries
        then Right ()
        else Left "the recovered snapshot defines duplicate operation adapters"
    snd $
        foldRehydratedResourceSetKernel
            resources
            (Right ())
            (\validated handle receipt -> validated >> (() <$ ownedAdapter adapters handle receipt))
            (\validated _ -> validated)
    pure (frames, adapters)
  where
    admitAdapter (_, _, kind, revision)
        | kind `elem` ["preserve", "core-managed", "project-managed", "step-declared", "native-provider"]
            && revision == 1 =
            Right ()
        | otherwise = Left "the recovery adapter is not in the core's closed table"

ownedAdapter ::
    Map.Map (Text, Text) RecoveryAdapter ->
    RehydratedResourceHandle scope planId id brokerGeneration ->
    RehydratedOwnershipReceipt scope planId id brokerGeneration ->
    Either Text RecoveryAdapter
ownedAdapter adapters handle receipt = do
    operation <- rehydratedHandleOperationKernel handle receipt
    maybe (Left ("the recovered operation has no reverse adapter: " <> operation)) Right $
        Map.lookup (rehydratedHandleFrameKernel handle, operation) adapters

foldRecoveredFrameResources ::
    RecoveredProjectFrame scope planId brokerGeneration frame ->
    result ->
    (forall id. result -> RehydratedResourceHandle scope planId id brokerGeneration -> RehydratedOwnershipReceipt scope planId id brokerGeneration -> result) ->
    (forall id. result -> RehydratedReleasedTombstone scope planId id brokerGeneration -> result) ->
    result
foldRecoveredFrameResources (RecoveredProjectFrame frame _ _ resources) initial onOwned onReleased =
    snd $ foldRehydratedResourceSetKernel resources initial owned released
  where
    owned value handle receipt
        | rehydratedHandleFrameKernel handle == frame = onOwned value handle receipt
        | otherwise = value
    released value tombstone
        | rehydratedTombstoneFrameKernel tombstone == frame = onReleased value tombstone
        | otherwise = value

{- | Drive the exact recovered forest child-first. Released members are counted
as already terminal and never enter the backend callback.
-}
driveRecoveredForestKernel ::
    CanonicalPlanSnapshot ->
    RehydratedResourceSet scope planId brokerGeneration ->
    ( forall id.
      RecoveredFrameTarget scope planId brokerGeneration ->
      Text ->
      Word64 ->
      RehydratedResourceHandle scope planId id brokerGeneration ->
      RehydratedOwnershipReceipt scope planId id brokerGeneration ->
      IO (Either Text ())
    ) ->
    IO (Either Text (RecoveredForestSettled scope planId brokerGeneration))
driveRecoveredForestKernel snapshot resources runOwned =
    driveRecoveredForestByFrameKernel snapshot resources $ \target -> runMembers target . NonEmpty.toList
  where
    runMembers _ [] = pure (Right ())
    runMembers target (RecoveredOwnedMember (adapter, revision) handle receipt : pending) = do
        observed <- runOwned target adapter revision handle receipt
        case observed of
            Left failure -> pure (Left failure)
            Right () -> runMembers target pending

driveRecoveredForestByFrameKernel ::
    CanonicalPlanSnapshot ->
    RehydratedResourceSet scope planId brokerGeneration ->
    (RecoveredFrameTarget scope planId brokerGeneration -> NonEmpty (RecoveredOwnedMember scope planId brokerGeneration) -> IO (Either Text ())) ->
    IO (Either Text (RecoveredForestSettled scope planId brokerGeneration))
driveRecoveredForestByFrameKernel snapshot resources runFrame =
    if rehydratedResourceSetPlanKernel resources == canonicalPlanSnapshotDigest snapshot
        then driveAdmittedRecoveredFrames [] snapshot resources runFrame
        else pure (Left "the recovered forest resource set belongs to another plan")

{- | Drive the activated plan in its own frame order while retaining the
physical resource addresses proved by the superseded revision.
-}
driveMigratedRecoveredForestByFrameKernel ::
    CanonicalPlanSnapshot ->
    CanonicalPlanSnapshot ->
    RehydratedResourceSet scope planId brokerGeneration ->
    (RecoveredFrameTarget scope planId brokerGeneration -> NonEmpty (RecoveredOwnedMember scope planId brokerGeneration) -> IO (Either Text ())) ->
    IO (Either Text (RecoveredForestSettled scope planId brokerGeneration))
driveMigratedRecoveredForestByFrameKernel candidate source resources runFrame =
    case validateMigratedRecovery candidate source resources >> nativeProviderRecoveryGroupKernel source of
        Left failure -> pure (Left failure)
        Right group -> driveAdmittedRecoveredFrames (maybe [] snd group) candidate resources runFrame

-- | Select a native Incus provider and its exact dependent operations at the root.
nativeProviderRecoveryGroupKernel :: CanonicalPlanSnapshot -> Either Text (Maybe (Text, [Text]))
nativeProviderRecoveryGroupKernel snapshot = do
    frames <- canonicalPlanRecoveryFramesKernel snapshot
    case [(frame, operations) | (frame, operations, "native-provider", 1) <- frames] of
        [] -> Right Nothing
        native -> case frames of
            (root, _, _, _) : _ -> selectGroup root native
            [] -> Left "the native provider recovery has no root frame"
  where
    selectGroup root native = do
        let (providers, remaining) = partition (== (root, ["core:deploy-vm"])) native
        case providers of
            [_] -> Right ()
            _ -> Left "the native recovery group requires its root provider"
        companions <- case remaining of
            [] -> Right []
            [(frame, operations)]
                | frame == root
                , operations `elem` [["core:copy-source"], ["core:copy-source", "core:deploy-vm/core:copy-source/guest-alias"]] ->
                    Right operations
            _ -> Left "the native provider recovery group names an unsupported dependent operation"
        provider <- canonicalPlanRecoveryProviderKernel snapshot root "core:deploy-vm"
        case provider of
            IncusProviderProbe{} -> Right (Just (root, companions))
            _ -> Left "the native provider recovery group requires an Incus provider"

driveAdmittedRecoveredFrames ::
    [Text] ->
    CanonicalPlanSnapshot ->
    RehydratedResourceSet scope planId brokerGeneration ->
    (RecoveredFrameTarget scope planId brokerGeneration -> NonEmpty (RecoveredOwnedMember scope planId brokerGeneration) -> IO (Either Text ())) ->
    IO (Either Text (RecoveredForestSettled scope planId brokerGeneration))
driveAdmittedRecoveredFrames companions snapshot resources runFrame =
    case validate of
        Left failure -> pure (Left failure)
        Right (frames, adapters) -> go frames adapters 0 0
  where
    validate = do
        (frames, adapters) <- recoveryFramesAndAdapters snapshot resources
        let children = Map.fromListWith (++) [(parent, [frame]) | (frame, parent) <- frames]
            visit parent frame = concatMap (visit (Just frame)) (Map.findWithDefault [] (Just frame) children) <> [(frame, parent)]
            ordered = concatMap (visit Nothing) (Map.findWithDefault [] Nothing children)
        targets <- traverse (targetFor (Map.fromList frames) adapters) ordered
        pure (targets, adapters)
    targetFor parents adapters coordinate@(_, parent) =
        let frame = projectRecoveredFrame resources adapters coordinate
         in case parent of
                Nothing -> Right (RecoveredRootTarget frame)
                Just name -> case Map.lookup name parents of
                    Nothing -> Left "the recovered child has no parent frame in the snapshot"
                    Just grandparent -> Right (RecoveredChildTarget (projectRecoveredFrame resources adapters (name, grandparent)) frame)
    go [] _ owned released = pure (Right (RecoveredForestSettled (canonicalPlanSnapshotDigest snapshot) [] owned released))
    go (target : remaining) adapters owned released = do
        let frame = recoveredFrameTargetName target
            (members, releasedHere) =
                snd $
                    foldRehydratedResourceSetKernel
                        resources
                        ([], 0 :: Int)
                        ( \(pending, count) handle receipt ->
                            if rehydratedHandleFrameKernel handle == frame
                                then
                                    (selectMember adapters handle receipt : pending, count)
                                else (pending, count)
                        )
                        ( \(pending, count) tombstone ->
                            if rehydratedTombstoneFrameKernel tombstone == frame
                                then (pending, count + 1)
                                else (pending, count)
                        )
        outcome <- case sequenceA (reverse members) of
            Left failure -> pure (Left failure)
            Right admitted -> case NonEmpty.nonEmpty (orderMembers target admitted) of
                Nothing -> pure (Right 0)
                Just selected -> fmap (length admitted <$) (runFrame target selected)
        case outcome of
            Left failure -> pure (Left failure)
            Right count -> do
                settled <- go remaining adapters (owned + count) (released + releasedHere)
                pure $ case settled of
                    Left failure -> Left failure
                    Right (RecoveredForestSettled plan settledFrames totalOwned totalReleased) ->
                        Right (RecoveredForestSettled plan (frame : settledFrames) totalOwned totalReleased)
    orderMembers RecoveredRootTarget{} members =
        let (dependent, independent) = partition isCompanion members
         in independent <> dependent
    orderMembers RecoveredChildTarget{} members = members
    isCompanion (RecoveredOwnedMember _ handle receipt) =
        either (const False) (`elem` companions) (rehydratedHandleOperationKernel handle receipt)
    selectMember adapters handle receipt = do
        adapter <- ownedAdapter adapters handle receipt
        pure (RecoveredOwnedMember adapter handle receipt)
