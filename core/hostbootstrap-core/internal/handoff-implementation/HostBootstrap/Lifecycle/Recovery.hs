{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}

-- | Snapshot-only frame reconstruction for configless teardown recovery.
module HostBootstrap.Lifecycle.Recovery (
    RecoveredProjectFrame,
    recoveredFrameName,
    recoveredFrameParent,
    recoveredFrameAdapter,
    withRecoveredProjectFramesKernel,
    withMigratedRecoveredProjectFramesKernel,
    withRecoveredChildProjectionBinding,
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

import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Builder as Builder
import qualified Data.ByteString.Lazy as LazyByteString
import Data.List (nub)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64)
import HostBootstrap.Handoff (
    HandoffError (HandoffBindingMismatch),
    RecoveryProjectionBinding,
    RootBroker,
    mkRecoveryProjectionBinding,
    withRecoveryProjectionBindingInput,
 )
import HostBootstrap.Lifecycle.Plan (
    CanonicalPlanSnapshot,
    canonicalPlanRecoveryEdgesKernel,
    canonicalPlanRecoveryFramesKernel,
    canonicalPlanResourceMembersKernel,
    canonicalPlanSnapshotDigest,
 )
import HostBootstrap.Lifecycle.ResourceRecord (
    RehydratedOwnershipReceipt,
    RehydratedReleasedTombstone,
    RehydratedResourceHandle,
    RehydratedResourceSet,
    foldRehydratedResourceSetKernel,
    rehydratedHandleFrameKernel,
    rehydratedHandleOperationKernel,
    rehydratedResourceSetDigestKernel,
    rehydratedResourceSetPlanKernel,
    rehydratedTombstoneFrameKernel,
 )

data RecoveredProjectFrame scope planId brokerGeneration frame
    = RecoveredProjectFrame
        Text
        (Maybe Text)
        (Maybe (Text, Word64))
        (RehydratedResourceSet scope planId brokerGeneration)

type role RecoveredProjectFrame nominal nominal nominal nominal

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
    if rehydratedResourceSetPlanKernel resources == canonicalPlanSnapshotDigest superseded
        then Right ()
        else Left "the migrated recovery resource set belongs to another superseded plan"
    candidateMembers <- canonicalPlanResourceMembersKernel candidate
    supersededMembers <- canonicalPlanResourceMembersKernel superseded
    if candidateMembers == supersededMembers
        then recoverProjectFrames candidate resources consume initial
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
    let step value (frame, parent) =
            let frameAdapters = nub [adapter | ((owner, _), adapter) <- Map.toList adapters, owner == frame]
                projection = case frameAdapters of
                    [adapter] -> Just adapter
                    _ -> Nothing
             in consume (RecoveredProjectFrame frame parent projection resources) value
    pure (foldl step initial frames)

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
        | kind `elem` ["preserve", "core-managed", "project-managed", "step-declared"]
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
      Text ->
      Text ->
      Word64 ->
      RehydratedResourceHandle scope planId id brokerGeneration ->
      RehydratedOwnershipReceipt scope planId id brokerGeneration ->
      IO (Either Text ())
    ) ->
    IO (Either Text (RecoveredForestSettled scope planId brokerGeneration))
driveRecoveredForestKernel snapshot resources runOwned =
    case validate of
        Left failure -> pure (Left failure)
        Right (frames, adapters) -> go frames adapters 0 0
  where
    validate = do
        if rehydratedResourceSetPlanKernel resources == canonicalPlanSnapshotDigest snapshot
            then Right ()
            else Left "the recovered forest resource set belongs to another plan"
        (frames, adapters) <- recoveryFramesAndAdapters snapshot resources
        pure (reverse (map fst frames), adapters)
    go [] _ owned released = pure (Right (RecoveredForestSettled (canonicalPlanSnapshotDigest snapshot) [] owned released))
    go ordered@(frame : remaining) adapters owned released = do
        let (actions, releasedHere) =
                snd $
                    foldRehydratedResourceSetKernel
                        resources
                        ([], 0 :: Int)
                        ( \(pending, count) handle receipt ->
                            if rehydratedHandleFrameKernel handle == frame
                                then
                                    (pending <> [runMember adapters frame handle receipt], count)
                                else (pending, count)
                        )
                        ( \(pending, count) tombstone ->
                            if rehydratedTombstoneFrameKernel tombstone == frame
                                then (pending, count + 1)
                                else (pending, count)
                        )
        outcome <- runActions actions
        case outcome of
            Left failure -> pure (Left failure)
            Right count -> do
                settled <- go remaining adapters (owned + count) (released + releasedHere)
                pure $ case settled of
                    Left failure -> Left failure
                    Right (RecoveredForestSettled plan _ totalOwned totalReleased) ->
                        Right (RecoveredForestSettled plan ordered totalOwned totalReleased)
    runMember adapters frame handle receipt =
        case ownedAdapter adapters handle receipt of
            Left failure -> pure (Left failure)
            Right (adapter, revision) -> runOwned frame adapter revision handle receipt
    runActions [] = pure (Right 0)
    runActions (action : remaining) = do
        outcome <- action
        case outcome of
            Left failure -> pure (Left failure)
            Right () -> fmap ((+ 1) <$>) (runActions remaining)
