{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}

-- | Private catalog representation and its bounded durable wire codec.
module HostBootstrap.Lifecycle.RootedPlan.Internal (
    RootedPlanCatalog (..),
    ParentFrameId (..),
    ChildFrameId (..),
    RawLiftRoute (..),
    StrippedLiftRoute (..),
    ConfigDigest (..),
    PayloadDigest (..),
    rootedPlanCatalogManifestKernel,
    rootedPlanCatalogManifestMatchesKernel,
    recordedRootedPlanCatalogFramesKernel,
    rebaseRecordedRootedPlanCatalogKernel,
    RecordedRootedChildSnapshot,
    recordedRootedChildSnapshotKeyKernel,
    recordedRootedChildSnapshotFrameKernel,
    recordedRootedChildPlacementKeyKernel,
    verifyRecordedRootedChildPlacementKernel,
    recordedRootedChildSnapshotsKernel,
    rootedPlanCatalogRecoverySnapshotsKernel,
    verifyRecordedRootedChildSnapshotKernel,
    withRootedPlanCatalogEntriesKernel,
    withRootedPlanCatalogRootKernel,
) where

import Data.Bits (shiftR)
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64)
import HostBootstrap.Authority.Kernel (RootInvocationAuthority)
import HostBootstrap.Config.Class (ProjectCfg)
import HostBootstrap.Digest (sha256Hex)
import HostBootstrap.Lifecycle.Context.Internal (ValidatedLifecycleContext)
import HostBootstrap.Lifecycle.FrameRole (ChildFrameId (..), ParentFrameId (..))
import HostBootstrap.Lifecycle.Plan (
    CanonicalPlanSnapshot,
    PlanDigestBinding,
    ProjectPlan,
    admitPersistedCanonicalPlanSnapshotKernel,
    canonicalPlanRecoveryFramesKernel,
    planDigestBindingDigestKernel,
    projectPlanProfileEpochKernel,
    projectPlanProfileNameKernel,
    projectPlanProfileProjectNameKernel,
    projectPlanProfileStoreIdentityKernel,
    renderSnapshotKernel,
    stablePlanSnapshotBytesKernel,
    stablePlanSnapshotDigestKernel,
    stablePlanSnapshotSpecDigestKernel,
 )
import HostBootstrap.Lift.Context (ContainerLift (clPlacement), ContainerPlacement (..), LiftContext, terminalContainer)
import HostBootstrap.ProjectPlan.Construct.Internal (FinalizedProjectSpec)
import HostBootstrap.ProjectPlan.Frame (CurrentFrame, currentFrameId)
import HostBootstrap.Step (OperationKey, operationKeyText)

{- | The route and digest roles one admitted descent edge carries beside its
parent and child frame roles ('ParentFrameId', 'ChildFrameId'). Each is its own
type, so a transposed raw and stripped route, or configuration and payload
digest, is a type error rather than a value an edge recheck might miss.
-}

-- | The plan-owned lift of one edge, including any staged config delivery.
newtype RawLiftRoute = RawLiftRoute LiftContext

-- | The same one-layer lift with its staged config delivery removed.
newtype StrippedLiftRoute = StrippedLiftRoute LiftContext

newtype ConfigDigest = ConfigDigest Text
    deriving (Eq, Show)

newtype PayloadDigest = PayloadDigest Text
    deriving (Eq, Show)

{- | The exact recursive catalog for one root plan and one invocation broker
generation.

The base carries the root's retained evidence; every extension carries one
admitted descent edge together with the complete target evidence a later
package or storeless executor needs.  The four indices are nominal, so a
catalog admitted for one scope, root plan, broker generation, or construction
cannot be relabelled as another with 'coerce'.
-}
data RootedPlanCatalog scope rootPlanId brokerGeneration catalogId where
    RootedPlanCatalogRoot ::
        (ProjectCfg cfg) =>
        FinalizedProjectSpec scope specDigest cfg ->
        RootInvocationAuthority scope brokerGeneration verb ->
        ProjectPlan scope specDigest rootPlanId rootConfigId cfg ->
        CurrentFrame scope rootPlanId rootFrame ->
        ValidatedLifecycleContext scope specDigest rootPlanId rootConfigId rootFrame ->
        Maybe Text ->
        RootedPlanCatalog scope rootPlanId brokerGeneration catalogId
    RootedPlanCatalogDescent ::
        (ProjectCfg cfg) =>
        RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
        ProjectPlan scope specDigest childPlanId childConfigId cfg ->
        PlanDigestBinding scope specDigest childPlanDigest childPlanId ->
        CurrentFrame scope childPlanId childFrame ->
        ParentFrameId ->
        ChildFrameId ->
        RawLiftRoute ->
        StrippedLiftRoute ->
        ByteString ->
        ConfigDigest ->
        PayloadDigest ->
        [OperationKey] ->
        RootedPlanCatalog scope rootPlanId brokerGeneration catalogId

type role RootedPlanCatalog nominal nominal nominal nominal

{- | Render the one bounded canonical manifest for a complete catalog.

Every variable-width value is length-framed and every list carries an explicit
count, so the bytes are canonical rather than delimiter-joined.  The root
header frames the installed project, stable profile, broker epoch, durable
store identity, specification digest, root plan digest, and root frame; each
admitted descent then frames its exact parent/child edge, target plan digest,
configuration and payload digests, and the parent frame's plan-owned projected
node keys, in the catalog's own root-first order.  A raw configuration payload
is never present.  Both ceilings are refusals rather than truncations.
-}
rootedPlanCatalogManifestKernel ::
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
    Either Text ByteString
rootedPlanCatalogManifestKernel catalog
    | entryCount > rootedPlanCatalogEntryCeiling =
        refusal "the recursive catalog manifest exceeds its entry ceiling"
    | ByteString.length rendered > rootedPlanCatalogManifestCeiling =
        refusal "the recursive catalog manifest exceeds its byte ceiling"
    | otherwise = Right rendered
  where
    entries = withRootedPlanCatalogEntriesKernel catalog manifestEntry
    entryCount = length entries
    rendered =
        ByteString.concat
            ( withRootedPlanCatalogRootKernel catalog manifestRoot
                : manifestWord (fromIntegral entryCount)
                : entries
            )

    manifestRoot _finalized _authority plan current _lifecycle =
        ByteString.concat
            [ manifestFrame "hostbootstrap/rooted-plan-catalog"
            , manifestWord 1
            , manifestText (projectPlanProfileProjectNameKernel plan)
            , manifestText (projectPlanProfileNameKernel plan)
            , manifestWord (projectPlanProfileEpochKernel plan)
            , manifestText (projectPlanProfileStoreIdentityKernel plan)
            , manifestText (stablePlanSnapshotSpecDigestKernel snapshot)
            , manifestText (stablePlanSnapshotDigestKernel snapshot)
            , manifestText (currentFrameId current)
            ]
      where
        snapshot = renderSnapshotKernel plan

    manifestEntry plan binding _current (ParentFrameId parent) (ChildFrameId child) _raw _route _payload (ConfigDigest configDigest) (PayloadDigest payloadDigest) keys =
        ByteString.concat
            [ manifestText parent
            , manifestText child
            , manifestText (planDigestBindingDigestKernel binding)
            , manifestText (stablePlanSnapshotDigestKernel (renderSnapshotKernel plan))
            , manifestText configDigest
            , manifestText payloadDigest
            , manifestWord (fromIntegral (length keys))
            , ByteString.concat
                [manifestText (Text.pack (operationKeyText key)) | key <- keys]
            ]

{- | Strictly compare an observed durable manifest with this catalog's own.

Equality is over the complete canonical bytes, so a differing root plan
digest, specification digest, broker epoch, entry count, entry order, edge
coordinate, digest, or projected node key is a refusal rather than a partial
match.
-}
rootedPlanCatalogManifestMatchesKernel ::
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
    ByteString ->
    Either Text ()
rootedPlanCatalogManifestMatchesKernel catalog observed =
    case rootedPlanCatalogManifestKernel catalog of
        Left failure -> Left failure
        Right expected
            | expected == observed -> Right ()
            | otherwise ->
                refusal "the durable recursive catalog manifest differs from the admitted catalog"

manifestFrame :: ByteString -> ByteString
manifestFrame value =
    manifestWord (fromIntegral (ByteString.length value)) <> value

manifestText :: Text -> ByteString
manifestText = manifestFrame . TextEncoding.encodeUtf8

manifestWord :: Word64 -> ByteString
manifestWord value =
    ByteString.pack
        [fromIntegral (value `shiftR` offset) | offset <- [56, 48, 40, 32, 24, 16, 8, 0]]

-- | Borrow the root evidence the catalog was constructed from.
withRootedPlanCatalogRootKernel ::
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
    ( forall specDigest rootConfigId rootFrame verb cfg.
      (ProjectCfg cfg) =>
      FinalizedProjectSpec scope specDigest cfg ->
      RootInvocationAuthority scope brokerGeneration verb ->
      ProjectPlan scope specDigest rootPlanId rootConfigId cfg ->
      CurrentFrame scope rootPlanId rootFrame ->
      ValidatedLifecycleContext scope specDigest rootPlanId rootConfigId rootFrame ->
      result
    ) ->
    result
withRootedPlanCatalogRootKernel catalog use =
    case catalog of
        RootedPlanCatalogRoot finalized authority plan current lifecycle _ ->
            use finalized authority plan current lifecycle
        RootedPlanCatalogDescent ancestors _ _ _ _ _ _ _ _ _ _ _ ->
            withRootedPlanCatalogRootKernel ancestors use

{- | Fold every admitted descent entry in canonical root-first order.

Each entry jointly exposes the exact target plan, its digest binding and
current frame, the parent/child edge, the raw and stripped plan-owned routes,
the canonical child configuration bytes, the configuration and payload
digests, and the frame's projected node keys.
-}
withRootedPlanCatalogEntriesKernel ::
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
    ( forall specDigest childPlanDigest childPlanId childConfigId childFrame cfg.
      (ProjectCfg cfg) =>
      ProjectPlan scope specDigest childPlanId childConfigId cfg ->
      PlanDigestBinding scope specDigest childPlanDigest childPlanId ->
      CurrentFrame scope childPlanId childFrame ->
      ParentFrameId ->
      ChildFrameId ->
      RawLiftRoute ->
      StrippedLiftRoute ->
      ByteString ->
      ConfigDigest ->
      PayloadDigest ->
      [OperationKey] ->
      result
    ) ->
    [result]
withRootedPlanCatalogEntriesKernel catalog use = collect catalog []
  where
    collect (RootedPlanCatalogRoot _ _ _ _ _ _) collected = collected
    collect (RootedPlanCatalogDescent ancestors plan binding current parent child raw route payload configDigest payloadDigest keys) collected =
        collect
            ancestors
            (use plan binding current parent child raw route payload configDigest payloadDigest keys : collected)

{- | Descriptive coordinates from one exact recorded catalog entry. They
identify bytes to reverify and grant no authority in the recorded frame.
-}
data RecordedRootedChildSnapshot = RecordedRootedChildSnapshot
    { recordedRootedChildSnapshotKeyKernel :: Text
    , recordedRootedChildSnapshotFrameKernel :: Text
    , recordedSnapshotSpecDigest :: Text
    , recordedSnapshotPlanDigest :: Text
    , recordedSnapshotConfigDigest :: Text
    }

data RecordedChildCatalogEntry = RecordedChildCatalogEntry
    { recordedCatalogParent :: Text
    , recordedCatalogChild :: Text
    , recordedCatalogPlan :: Text
    , recordedCatalogConfig :: Text
    , recordedCatalogPath :: [Text]
    }

recoverySnapshotKey :: Text -> Text -> Text -> Text -> Text -> Text -> Text -> Text
recoverySnapshotKey project profile store root parent child plan =
    "catalog-recovery-snapshot."
        <> sha256Hex (ByteString.concat (map manifestText ["hostbootstrap/catalog-recovery-snapshot/1", project, profile, store, root, parent, child, plan]))

{- | An independent placement record binds the native container mode that
historical canonical plan versions did not describe.
-}
recordedRootedChildPlacementKeyKernel :: RecordedRootedChildSnapshot -> Text
recordedRootedChildPlacementKeyKernel = placementKey . recordedRootedChildSnapshotKeyKernel

placementKey :: Text -> Text
placementKey snapshotKey =
    "catalog-recovery-placement." <> sha256Hex (manifestText snapshotKey)

renderPlacement :: ContainerPlacement -> ByteString
renderPlacement ProviderGuestContainer = "provider-guest"
renderPlacement DirectHostContainer = "direct-host"

verifyRecordedRootedChildPlacementKernel :: Word64 -> ByteString -> Either Text ContainerPlacement
verifyRecordedRootedChildPlacementKernel 1 "provider-guest" = Right ProviderGuestContainer
verifyRecordedRootedChildPlacementKernel 1 "direct-host" = Right DirectHostContainer
verifyRecordedRootedChildPlacementKernel _ _ = refusal "the recorded child container placement is malformed"

verifyRecordedRootedChildSnapshotKernel ::
    RecordedRootedChildSnapshot -> Word64 -> ByteString -> Either Text CanonicalPlanSnapshot
verifyRecordedRootedChildSnapshotKernel retained version raw = do
    if version == 1
        then Right ()
        else refusal "the recorded child snapshot is not at its initial version"
    snapshot <-
        admitPersistedCanonicalPlanSnapshotKernel
            (recordedSnapshotSpecDigest retained)
            (recordedSnapshotPlanDigest retained)
            (Just (recordedSnapshotConfigDigest retained))
            (Just raw)
    frames <- canonicalPlanRecoveryFramesKernel snapshot
    if any (\(frame, _, _, _) -> frame == recordedRootedChildSnapshotFrameKernel retained) frames
        then Right snapshot
        else refusal "the recorded snapshot does not contain its own child frame"

{- | Retain each child plan's non-secret snapshot material before opening the
first Harness effect in the corresponding journal.
-}
rootedPlanCatalogRecoverySnapshotsKernel ::
    RootedPlanCatalog scope rootPlanId brokerGeneration catalogId ->
    [(Text, ByteString)]
rootedPlanCatalogRecoverySnapshotsKernel catalog =
    withRootedPlanCatalogRootKernel catalog $ \_finalized _authority root _frame _lifecycle ->
        let profile = projectPlanProfileNameKernel root
            project = projectPlanProfileProjectNameKernel root
            store = projectPlanProfileStoreIdentityKernel root
            lineage = stablePlanSnapshotDigestKernel (renderSnapshotKernel root)
         in concat (withRootedPlanCatalogEntriesKernel catalog (snapshotEntry project profile store lineage))
  where
    snapshotEntry project profile store lineage plan _binding _current (ParentFrameId parent) (ChildFrameId child) _raw (StrippedLiftRoute route) _payload _config _digest _operations =
        let snapshot = renderSnapshotKernel plan
            key = recoverySnapshotKey project profile store lineage parent child (stablePlanSnapshotDigestKernel snapshot)
         in (key, stablePlanSnapshotBytesKernel snapshot)
                : [ (placementKey key, renderPlacement (clPlacement container))
                  | Just container <- [terminalContainer route]
                  ]

recordedRootedChildSnapshotsKernel ::
    Text ->
    Text ->
    Word64 ->
    Text ->
    Text ->
    Text ->
    Text ->
    ByteString ->
    Either Text [RecordedRootedChildSnapshot]
recordedRootedChildSnapshotsKernel project profile generation store spec plan root raw =
    map toSnapshot <$> readRecordedChildFrames project profile generation store spec plan root raw
  where
    toSnapshot entry =
        RecordedRootedChildSnapshot
            { recordedRootedChildSnapshotKeyKernel = recoverySnapshotKey project profile store plan (recordedCatalogParent entry) (recordedCatalogChild entry) (recordedCatalogPlan entry)
            , recordedRootedChildSnapshotFrameKernel = recordedCatalogChild entry
            , recordedSnapshotSpecDigest = spec
            , recordedSnapshotPlanDigest = recordedCatalogPlan entry
            , recordedSnapshotConfigDigest = recordedCatalogConfig entry
            }

{- | Read the journal plan and requester path for each frame in an old catalog.
The expected header comes from the verified snapshot, old generation and
protected project scope. The result describes coordinates only.
-}
recordedRootedPlanCatalogFramesKernel ::
    Text ->
    Text ->
    Word64 ->
    Text ->
    Text ->
    Text ->
    Text ->
    ByteString ->
    Either Text [(Text, Text, [Text])]
recordedRootedPlanCatalogFramesKernel project profile generation store spec plan root raw =
    ((root, plan, []) :) . map coordinates <$> readRecordedChildFrames project profile generation store spec plan root raw
  where
    coordinates entry = (recordedCatalogChild entry, recordedCatalogPlan entry, recordedCatalogPath entry)

readRecordedChildFrames ::
    Text ->
    Text ->
    Word64 ->
    Text ->
    Text ->
    Text ->
    Text ->
    ByteString ->
    Either Text [RecordedChildCatalogEntry]
readRecordedChildFrames project profile generation store spec plan root raw
    | ByteString.length raw > rootedPlanCatalogManifestCeiling = refusal "the recorded manifest exceeds its byte ceiling"
    | otherwise = do
        fields <- maybe (refusal "the recorded manifest names another root") Right (ByteString.stripPrefix header raw)
        (count, entries) <- readManifestWord fields
        if count > fromIntegral rootedPlanCatalogEntryCeiling
            then refusal "the recorded manifest exceeds its entry ceiling"
            else readFrames count [(root, [])] [] entries
  where
    header = recordedCatalogHeader project profile generation store spec plan root

    readFrames 0 _ children trailing
        | ByteString.null trailing = Right (reverse children)
        | otherwise = refusal "the recorded manifest has trailing bytes"
    readFrames count seen children fields = do
        (parent, a) <- readManifestText fields
        (child, b) <- readManifestText a
        (binding, c) <- readManifestText b
        (childPlan, d) <- readManifestText c
        (config, e) <- readManifestText d
        (payload, f) <- readManifestText e
        (keyCount, keys) <- readManifestWord f
        trailing <- readKeys keyCount Set.empty keys
        if Text.null childPlan || binding /= childPlan || config /= payload || not (digestText config)
            then refusal "the recorded manifest has invalid descent digests"
            else case lookup parent seen of
                Just ancestors
                    | not (Text.null child) && child `notElem` map fst seen ->
                        let path = ancestors <> [child]
                            entry = RecordedChildCatalogEntry parent child childPlan config path
                         in readFrames (count - 1) ((child, path) : seen) (entry : children) trailing
                _ -> refusal "the recorded manifest has an invalid or duplicate descent"

    readKeys 0 _ trailing = Right trailing
    readKeys count seen fields = do
        (key, trailing) <- readManifestText fields
        if Text.null key || Set.member key seen
            then refusal "the recorded manifest has an empty or duplicate projected operation"
            else readKeys (count - 1) (Set.insert key seen) trailing

    digestText value = Text.length value == 64 && Text.all (\c -> c `elem` ("0123456789abcdef" :: String)) value

{- | Write the old catalog's exact frame addresses under its recovery
generation. Future interruption recovery can then attribute a new journal
to the same selected snapshot and physical child plan.
-}
rebaseRecordedRootedPlanCatalogKernel ::
    Text -> Text -> Word64 -> Word64 -> Text -> Text -> Text -> Text -> ByteString -> Either Text ByteString
rebaseRecordedRootedPlanCatalogKernel project profile original successor store spec plan root raw = do
    if "harness:" `Text.isPrefixOf` profile && original > 0 && successor > original
        then Right ()
        else refusal "catalog rebinding requires a later Harness recovery generation"
    _ <- readRecordedChildFrames project profile original store spec plan root raw
    let predecessor = recordedCatalogHeader project profile original store spec plan root
        header = recordedCatalogHeader project profile successor store spec plan root
    body <- maybe (refusal "the recorded catalog header changed during rebinding") Right (ByteString.stripPrefix predecessor raw)
    pure (header <> body)

recordedCatalogHeader :: Text -> Text -> Word64 -> Text -> Text -> Text -> Text -> ByteString
recordedCatalogHeader project profile generation store spec plan root =
    ByteString.concat
        [ manifestFrame "hostbootstrap/rooted-plan-catalog"
        , manifestWord 1
        , manifestText project
        , manifestText profile
        , manifestWord generation
        , manifestText store
        , manifestText spec
        , manifestText plan
        , manifestText root
        ]

readManifestWord :: ByteString -> Either Text (Word64, ByteString)
readManifestWord raw
    | ByteString.length raw < 8 = refusal "the recorded manifest has a truncated word"
    | otherwise = Right (ByteString.foldl' (\value byte -> value * 256 + fromIntegral byte) 0 word, trailing)
  where
    (word, trailing) = ByteString.splitAt 8 raw

readManifestText :: ByteString -> Either Text (Text, ByteString)
readManifestText raw = do
    (size, body) <- readManifestWord raw
    if size > fromIntegral (ByteString.length body)
        then refusal "the recorded manifest has a truncated field"
        else do
            let (bytes, trailing) = ByteString.splitAt (fromIntegral size) body
            case TextEncoding.decodeUtf8' bytes of
                Left _ -> refusal "the recorded manifest has an invalid text field"
                Right value -> Right (value, trailing)

refusal :: Text -> Either Text value
refusal detail = Left ("rooted plan catalog: " <> detail)

-- | The most admitted descent edges one durable manifest may carry.
rootedPlanCatalogEntryCeiling :: Int
rootedPlanCatalogEntryCeiling = 64

-- | The most canonical bytes one durable manifest may occupy.
rootedPlanCatalogManifestCeiling :: Int
rootedPlanCatalogManifestCeiling = 65536
