{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}

{- | Canonical, value-bound resource recovery records.

This owner is Cabal-private. "HostBootstrap.Reconcile" supplies the indexed
plan and resource witnesses and opens the ordinary ownership receipt.
'foldRehydratedResourceSetKernel' mints 'RehydratedOwnershipReceipt' only from
the complete rebound set, through `Session.foldRehydratedResourceSet`.
`Mode.recordRecoveredResourceReleased` consumes that receipt and its exact
handle.
-}
module HostBootstrap.Lifecycle.ResourceRecord (
    VerifiedResourceRecordBundle,
    VerifiedResourceRecordSet,
    RehydratedResourceSet,
    RehydratedResourceHandle,
    RehydratedOwnershipReceipt,
    RehydratedReleasedTombstone,
    AbandonedRootedRelease (..),
    persistAbandonedRootedReleaseKernel,
    recordSetDigestKernel,
    renderResourceRecordBundleKernel,
    verifyResourceRecordBundleKernel,
    verifyExactResourceRecordBundleKernel,
    verifyReleasedResourceSuccessorKernel,
    verifyRecordedResourcePhaseSuccessorKernel,
    verifyRecoveredResourceReleaseKernel,
    renderRecoveredResourceReleaseKernel,
    commitRecoveredResourceReleaseKernel,
    prepareRecoveredResourceReleaseKernel,
    checkResourceSettlementKernel,
    dockerDaemonResourceAdapter,
    verifyReacquiredResourceSuccessorKernel,
    retireSupersededReleaseKernel,
    resourceRecordReleasedKernel,
    releaseResourceMembersKernel,
    persistResourceSettlementKernel,
    persistResourcePhasePredecessorKernel,
    verifyResourceRecordSetKernel,
    verifyAbandonedHarnessRecordSetKernel,
    withVerifiedResourceRecordBundleKernel,
    resourceRecordPrefixKernel,
    resourceRecordKeyKernel,
    rehydrateResourceRecordSetKernel,
    foldRehydratedResourceSetKernel,
    rehydratedHandleFrameKernel,
    rehydratedHandleOperationKernel,
    rehydratedTombstoneFrameKernel,
    rehydratedResourceSetPlanKernel,
    rehydratedResourceSetDigestKernel,
    recoveredResourceOwnershipAddressesKernel,
    verifyRecoveredResourceSetOriginKernel,
    recoveredOwnedReleaseTransitionKernel,
)
where

import Data.Bits (shiftL, (.|.))
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import Data.List (nub, sort, sortOn)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64)
import HostBootstrap.Digest (frameWire, sha256Hex)
import HostBootstrap.Lifecycle.Plan (
    BoundPlanSnapshot,
    CanonicalPlanSnapshot,
    boundPlanSnapshotBytesKernel,
    canonicalPlanRecoveryFramesKernel,
    canonicalPlanResourceMembersKernel,
    canonicalPlanSnapshotBytes,
    canonicalPlanSnapshotDigest,
 )
import HostBootstrap.Protected (
    Expectation (ExpectAbsent, ExpectVersion),
    ProtectedRecord (protectedRecordBytes, protectedRecordVersion),
    ProtectedSession,
    RecordKey,
    compareAndDeleteProtectedRecord,
    compareAndSwapProtectedRecord,
    mkRecordKey,
    mkRecordName,
    protectedErrorMessage,
    protectedStoreIdentityText,
    readProtectedRecord,
    recordKeyText,
    sessionStoreIdentity,
 )

data VerifiedResourceRecordBundle scope planId id resource
    = VerifiedResourceRecordBundle
        Text
        Text
        Text
        Word64
        Text
        Word64
        Text
        Text
        Bool
        ByteString

type role VerifiedResourceRecordBundle nominal nominal nominal nominal

data ResourceRecordMember
    = ResourceRecordMember
        Text
        Text
        Text
        Word64
        Text
        Word64
        Text
        Text
        Bool
        ByteString

data VerifiedResourceRecordSet scope planId
    = VerifiedResourceRecordSet Text Text Text [ResourceRecordMember]

type role VerifiedResourceRecordSet nominal nominal

data RehydratedResourceHandle scope planId id brokerGeneration
    = RehydratedResourceHandle Text Text Text Word64 Word64 Word64 Text Text ByteString

type role RehydratedResourceHandle nominal nominal nominal nominal

data RehydratedOwnershipReceipt scope planId id brokerGeneration
    = RehydratedOwnershipReceipt Text Word64 Text

type role RehydratedOwnershipReceipt nominal nominal nominal nominal

data RehydratedReleasedTombstone scope planId id brokerGeneration
    = RehydratedReleasedTombstone Text Text Word64 Word64 Text Text ByteString

type role RehydratedReleasedTombstone nominal nominal nominal nominal

{- | Exact transition admitted from an abandoned rooted session's durable
checkpoint, usable only inside the protected entry that verified it.
-}
type role AbandonedRootedRelease nominal

data AbandonedRootedRelease session = AbandonedRootedRelease
    { abandonedReleasePlan :: Text
    , abandonedReleaseSession :: Text
    , abandonedReleaseOperation :: Text
    , abandonedReleaseGeneration :: Word64
    , abandonedReleaseFence :: Word64
    , abandonedReleaseFrame :: Text
    , abandonedReleasePredecessor :: ByteString
    , abandonedReleaseSuccessor :: ByteString
    }

{- | Publish the admitted transition while its operation is still checked in
the same protected entry.
-}
persistAbandonedRootedReleaseKernel :: ProtectedSession session -> AbandonedRootedRelease session -> IO (Either Text ())
persistAbandonedRootedReleaseKernel session proof =
    persistResourceSettlementKernel
        session
        (abandonedReleasePlan proof)
        (abandonedReleaseFrame proof)
        (abandonedReleaseOperation proof)
        (Just (abandonedReleasePredecessor proof))
        (abandonedReleaseSuccessor proof)

data RehydratedResource = RehydratedResource ResourceRecordMember

data RehydratedResourceSet scope planId brokerGeneration
    = RehydratedResourceSet Text Text Word64 [RehydratedResource]

type role RehydratedResourceSet nominal nominal nominal

recordSetDigestKernel :: VerifiedResourceRecordSet scope planId -> Text
recordSetDigestKernel (VerifiedResourceRecordSet _ _ digest _) = digest

renderResourceRecordBundleKernel ::
    Text ->
    Text ->
    Text ->
    Word64 ->
    Text ->
    Word64 ->
    Text ->
    Text ->
    Bool ->
    Either Text ByteString
renderResourceRecordBundleKernel plan frame resource generation operation version phase adapter owned = do
    require "resource record plan digest is empty" (not (Text.null plan))
    require "resource record frame key is empty" (not (Text.null frame))
    require "resource record resource key is empty" (not (Text.null resource))
    require "resource record generation is zero" (generation > 0)
    require "resource record ownership operation key is empty" (not (Text.null operation))
    require "resource record version is zero" (version > 0)
    require "resource record phase is empty" (not (Text.null phase))
    require "resource record adapter revision is empty" (not (Text.null adapter))
    pure . ByteString.concat . map frameWire $
        [ "hostbootstrap/resource-record-bundle"
        , "1"
        , text plan
        , text frame
        , text resource
        , word generation
        , text operation
        , word version
        , text phase
        , text adapter
        , if owned then "owned" else "released"
        ]
  where
    text = TextEncoding.encodeUtf8
    word = text . Text.pack . show

verifyResourceRecordBundleKernel ::
    Text ->
    Text ->
    Text ->
    Word64 ->
    Text ->
    Word64 ->
    Text ->
    Text ->
    ByteString ->
    Either Text (VerifiedResourceRecordBundle scope planId id resource)
verifyResourceRecordBundleKernel
    expectedPlan
    expectedFrame
    expectedResource
    expectedGeneration
    expectedOperation
    expectedVersion
    expectedPhase
    expectedAdapter
    raw = do
        ResourceRecordMember plan frame resource generation operation version phase adapter owned canonical <-
            parseResourceRecord raw
        require "resource record plan digest differs" (plan == expectedPlan)
        require "resource record frame key differs" (frame == expectedFrame)
        require "resource record resource key differs" (resource == expectedResource)
        require "resource record generation differs" (generation == expectedGeneration)
        require "resource record ownership operation key differs" (operation == expectedOperation)
        require "resource record version differs" (version == expectedVersion)
        require "resource record phase differs" (phase == expectedPhase)
        require "resource record adapter revision differs" (adapter == expectedAdapter)
        pure (VerifiedResourceRecordBundle plan frame resource generation operation version phase adapter owned canonical)

{- | Verify the root snapshot's complete membership at the actual owning plan
addresses selected by its retained rooted catalog. The set's lineage and its
canonical member contents both contribute to its stable digest.
-}
verifyResourceRecordSetKernel ::
    BoundPlanSnapshot scope specDigest planDigest planId ->
    CanonicalPlanSnapshot ->
    Text ->
    Map.Map Text Text ->
    [(Text, ByteString, Bool)] ->
    Map.Map (Text, Text) Bool ->
    Either Text (VerifiedResourceRecordSet scope planId)
verifyResourceRecordSetKernel bound canonical expectedStore framePlans keyedBytes committedDispositions =
    verifyRecordSet bound canonical expectedStore framePlans keyedBytes committedDispositions (\expected actual -> Right (actual == expected))

{- | An abandoned Harness may leave an incomplete forward prefix. Missing
members require a known plan journal with no possible acquisition for their owning node.
-}
verifyAbandonedHarnessRecordSetKernel ::
    BoundPlanSnapshot scope specDigest planDigest planId ->
    CanonicalPlanSnapshot ->
    Text ->
    Map.Map Text Text ->
    [(Text, ByteString, Bool)] ->
    Map.Map (Text, Text) Bool ->
    Map.Map Text [Text] ->
    Either Text (VerifiedResourceRecordSet scope planId)
verifyAbandonedHarnessRecordSetKernel bound canonical expectedStore framePlans keyedBytes committedDispositions journaled =
    verifyRecordSet bound canonical expectedStore framePlans keyedBytes committedDispositions $ \expected actual -> do
        frames <- canonicalPlanRecoveryFramesKernel canonical
        case frames of
            [] -> Right (actual == expected)
            (root, _, _, _) : _ -> Right (all (`elem` expected) actual && all (provedUnreached root frames) (filter (`notElem` actual) expected))
  where
    provedUnreached root frames (frame, resource) =
        case ([operations | (owner, operations, _, _) <- frames, owner == frame, resource `elem` operations], ownerPlan frame >>= (`Map.lookup` journaled)) of
            ([operations], Just recorded) -> all (unreached recorded) operations
            _ -> False
      where
        ownerPlan owner
            | owner == root = Just (canonicalPlanSnapshotDigest canonical)
            | otherwise = Map.lookup owner framePlans
        unreached recorded operation =
            all (\key -> key /= operation && not ((operation <> ":") `Text.isPrefixOf` key)) recorded

verifyRecordSet ::
    BoundPlanSnapshot scope specDigest planDigest planId ->
    CanonicalPlanSnapshot ->
    Text ->
    Map.Map Text Text ->
    [(Text, ByteString, Bool)] ->
    Map.Map (Text, Text) Bool ->
    ([(Text, Text)] -> [(Text, Text)] -> Either Text Bool) ->
    Either Text (VerifiedResourceRecordSet scope planId)
verifyRecordSet bound canonical expectedStore framePlans keyedBytes committedDispositions checkMembership = do
    require "resource record set bound snapshot differs" (boundPlanSnapshotBytesKernel bound == canonicalPlanSnapshotBytes canonical)
    require "resource record set store identity is empty" (not (Text.null expectedStore))
    require "resource record set plan digest is empty" (not (Text.null expectedPlan))
    expectedMembers <- canonicalPlanResourceMembersKernel canonical
    frames <- canonicalPlanRecoveryFramesKernel canonical
    verified <- traverse verifyOne keyedBytes
    -- A preserved step's own resource is no member. The Docker daemon is the one
    -- such resource with a record, and no release or recovery reads it.
    let preservedDaemon (ResourceRecordMember _ frame resource _ _ _ _ adapter _ _) =
            resource == "core:ensure-docker"
                && adapter == dockerDaemonResourceAdapter
                && (frame, resource) `notElem` expectedMembers
                && any (\(owner, operations, _, _) -> owner == frame && take 1 operations == [resource]) frames
        members = filter (not . preservedDaemon . fst) verified
    let actual = sort [(frame, resource) | (ResourceRecordMember _ frame resource _ _ _ _ _ _ _, _) <- members]
        expected = sort expectedMembers
    require "resource record set contains duplicate members" (length actual == length (nub actual))
    membership <- checkMembership expected actual
    require "resource record set membership differs from the snapshot" membership
    mapM_ checkDisposition members
    let canonicalMembers = sortOn memberCoordinate (map fst members)
        digest =
            sha256Hex $
                ByteString.concat
                    (frameWire "hostbootstrap/resource-record-set" : frameWire (TextEncoding.encodeUtf8 expectedPlan) : map memberBytes canonicalMembers)
    pure (VerifiedResourceRecordSet expectedStore expectedPlan digest canonicalMembers)
  where
    expectedPlan = canonicalPlanSnapshotDigest canonical

    verifyOne (observedKey, raw, recoveredRelease) = do
        member@(ResourceRecordMember plan frame resource _ _ _ _ _ _ _) <- parseResourceRecord raw
        require "resource record set member belongs to another plan" (plan == Map.findWithDefault expectedPlan frame framePlans)
        expectedKey <- resourceRecordKeyKernel plan frame resource
        require "resource record key differs from its canonical member" (observedKey == expectedKey)
        pure (member, recoveredRelease)

    checkDisposition (_, True) = Right ()
    checkDisposition (ResourceRecordMember plan _ resource _ operation _ _ _ owned _, False) =
        case Map.lookup (plan, operation) committedDispositions of
            Just committed -> compareDisposition operation committed owned
            Nothing
                | Just call <- Text.stripPrefix (resource <> ":") operation
                , not (Text.null call)
                , Just committed <- Map.lookup (plan, resource) committedDispositions ->
                    compareDisposition operation committed owned
                | otherwise -> Right ()

    compareDisposition operation committed owned =
        require
            ("resource record disposition disagrees with the committed journal settlement for " <> operation)
            (committed == owned)

verifyExactResourceRecordBundleKernel ::
    Text ->
    Text ->
    Text ->
    ByteString ->
    Either Text (VerifiedResourceRecordBundle scope planId id resource)
verifyExactResourceRecordBundleKernel expectedPlan expectedFrame expectedResource raw = do
    ResourceRecordMember plan frame resource generation operation version phase adapter owned canonical <- parseResourceRecord raw
    require "resource record plan differs" (plan == expectedPlan)
    require "resource record frame differs" (frame == expectedFrame)
    require "resource record identity differs" (resource == expectedResource)
    pure (VerifiedResourceRecordBundle plan frame resource generation operation version phase adapter owned canonical)

{- | Check one canonical resource settlement and its current predecessor.

The caller owns the gate check and holds the same protected session through the
write and acknowledgement. This private helper does not mint effect authority.
-}
checkResourceSettlementKernel ::
    ProtectedSession session -> Text -> Text -> Text -> Maybe ByteString -> ByteString -> IO (Either Text ())
checkResourceSettlementKernel session plan frame resource expected bytes =
    withResourceSettlement session plan frame resource expected bytes (const False) (\_ _ -> pure (Right ()))

-- | Persist a checked settlement under the protected session held by its owner.
persistResourceSettlementKernel ::
    ProtectedSession session -> Text -> Text -> Text -> Maybe ByteString -> ByteString -> IO (Either Text ())
persistResourceSettlementKernel session plan frame resource expected bytes =
    persistResourceSettlement session plan frame resource expected bytes (const False)

-- | Keep an exact target already committed by an earlier invocation.
persistResourcePhasePredecessorKernel ::
    ProtectedSession session -> Text -> Text -> Text -> (Text, Text) -> Maybe ByteString -> ByteString -> IO (Either Text ())
persistResourcePhasePredecessorKernel session plan frame resource phases expected bytes =
    persistResourceSettlement session plan frame resource expected bytes $ \recorded ->
        case expected of
            Nothing -> either (const False) (const True) (verifyRecordedResourcePhaseSuccessorKernel phases bytes recorded)
            Just _ -> False

persistResourceSettlement ::
    ProtectedSession session ->
    Text ->
    Text ->
    Text ->
    Maybe ByteString ->
    ByteString ->
    (ByteString -> Bool) ->
    IO (Either Text ())
persistResourceSettlement session plan frame resource expected bytes retains =
    withResourceSettlement session plan frame resource expected bytes retains $ \key expectation ->
        case expectation of
            Nothing -> pure (Right ())
            Just compareExpectation -> do
                retired <- retireSupersededReleaseKernel session key
                case retired of
                    Left failure -> pure (Left failure)
                    Right () -> do
                        written <- compareAndSwapProtectedRecord session key compareExpectation bytes
                        pure (either (Left . protectedErrorMessage) (const (Right ())) written)

withResourceSettlement ::
    ProtectedSession session ->
    Text ->
    Text ->
    Text ->
    Maybe ByteString ->
    ByteString ->
    (ByteString -> Bool) ->
    (RecordKey -> Maybe Expectation -> IO (Either Text result)) ->
    IO (Either Text result)
withResourceSettlement session plan frame resource expected bytes retains use =
    case (verifyExactResourceRecordBundleKernel plan frame resource bytes, resourceRecordKeyKernel plan frame resource) of
        (Left failure, _) -> pure (Left failure)
        (_, Left failure) -> pure (Left failure)
        (Right _, Right rawKey) -> case mkRecordKey rawKey of
            Left failure -> pure (Left (protectedErrorMessage failure))
            Right key -> do
                observed <- readProtectedRecord session key
                case observed of
                    Left failure -> pure (Left (protectedErrorMessage failure))
                    Right Nothing -> case expected of
                        Nothing -> use key (Just ExpectAbsent)
                        Just _ -> pure (Left "resource settlement is missing its predecessor")
                    Right (Just record)
                        | protectedRecordBytes record == bytes -> use key Nothing
                        | retains (protectedRecordBytes record) -> use key Nothing
                        | Just (protectedRecordBytes record) == expected -> use key (Just (ExpectVersion (protectedRecordVersion record)))
                        | Nothing <- expected
                        , Right () <- verifyReacquiredResourceSuccessorKernel (protectedRecordBytes record) bytes ->
                            use key (Just (ExpectVersion (protectedRecordVersion record)))
                        | otherwise -> pure (Left "resource settlement conflicts with its predecessor")

{- | Verify the only stable-member replacement that does not carry its exact
predecessor bytes in-process: a fresh invocation reacquiring a resource whose
previous invocation durably released it.

Both records are parsed canonically, the stable plan/frame/resource coordinate
must be unchanged, the predecessor must be released, the successor must be
owned, and backend ownership generation must advance strictly. This keeps a
fresh Harness invocation from weakening stable-member CAS into arbitrary
replacement.
-}
verifyReleasedResourceSuccessorKernel :: ByteString -> ByteString -> Either Text ()
verifyReleasedResourceSuccessorKernel predecessor successor = do
    ResourceRecordMember oldPlan oldFrame oldResource oldGeneration _ _ _ _ oldOwned _ <-
        parseResourceRecord predecessor
    ResourceRecordMember newPlan newFrame newResource newGeneration _ _ _ _ newOwned _ <-
        parseResourceRecord successor
    require "resource successor plan differs" (newPlan == oldPlan)
    require "resource successor frame differs" (newFrame == oldFrame)
    require "resource successor identity differs" (newResource == oldResource)
    require "resource successor predecessor is not released" (not oldOwned)
    require "resource successor is not owned" newOwned
    require "resource successor generation did not advance" (newGeneration > oldGeneration)

{- | The adapter name of the Docker daemon's record, the one resource whose
owned record a restart replaces.
-}
dockerDaemonResourceAdapter :: Text
dockerDaemonResourceAdapter = "docker-daemon-v1"

{- | A fresh invocation, which carries no predecessor bytes, replaces a stable
member after its durable release, after a released resource was recreated, or
after the Docker daemon restarted.
-}
verifyReacquiredResourceSuccessorKernel :: ByteString -> ByteString -> Either Text ()
verifyReacquiredResourceSuccessorKernel predecessor successor =
    case verifyReleasedResourceSuccessorKernel predecessor successor of
        Left refusal
            | Right () <- verifyRecreatedResourceSuccessorKernel predecessor successor -> Right ()
            | Right () <- verifyRestartedDaemonSuccessorKernel predecessor successor -> Right ()
            | otherwise -> Left refusal
        Right () -> Right ()

{- | A provider, its share and its guest alias report one generation for every
incarnation, and a cluster's is derived from its plan-owned identity, so a
recreated one carries the generation its released predecessor had. It is admitted
only over a released record, with the coordinate, generation, operation and
adapter unchanged. Every other resource's generation advances, and an equal one
there is refused.
-}
verifyRecreatedResourceSuccessorKernel :: ByteString -> ByteString -> Either Text ()
verifyRecreatedResourceSuccessorKernel predecessor successor = do
    ResourceRecordMember oldPlan oldFrame oldResource oldGeneration oldOperation _ _ oldAdapter oldOwned _ <-
        parseResourceRecord predecessor
    ResourceRecordMember newPlan newFrame newResource newGeneration newOperation _ _ newAdapter newOwned _ <-
        parseResourceRecord successor
    require "recreated resource plan differs" (newPlan == oldPlan)
    require "recreated resource frame differs" (newFrame == oldFrame)
    require "recreated resource identity differs" (newResource == oldResource)
    require "recreated resource adapter differs" (newAdapter == oldAdapter)
    require "recreated resource predecessor is not released" (not oldOwned)
    require "recreated resource successor is not owned" newOwned
    require "recreated resource operation differs" (newOperation == oldOperation)
    require "recreated resource generation differs" (newGeneration == oldGeneration)
    require "recreated resource generation must advance" $
        newAdapter == clusterReconcileResourceAdapter
            || any (\verb -> (newResource <> verb) `Text.isPrefixOf` newOperation) [":provider:", ":guest-alias:"]

-- | The adapter name of the plan-owned cluster's record.
clusterReconcileResourceAdapter :: Text
clusterReconcileResourceAdapter = "cluster-reconcile-v1"

{- | Publish the release of each named member of a frame that is still owned. An
absent or already released member has nothing left to carry, so a retry skips it.
-}
releaseResourceMembersKernel ::
    ProtectedSession session ->
    Text ->
    Text ->
    [Text] ->
    IO (Either Text ())
releaseResourceMembersKernel _ _ _ [] = pure (Right ())
releaseResourceMembersKernel session plan frame (resource : rest) = do
    released <- releaseOne
    either (pure . Left) (const (releaseResourceMembersKernel session plan frame rest)) released
  where
    releaseOne = case resourceRecordKeyKernel plan frame resource >>= either (Left . protectedErrorMessage) Right . mkRecordKey of
        Left failure -> pure (Left failure)
        Right key -> do
            observed <- readProtectedRecord session key
            case observed of
                Left failure -> pure (Left (protectedErrorMessage failure))
                Right Nothing -> pure (Right ())
                Right (Just current) -> do
                    let previous = protectedRecordBytes current
                    case renderRecoveredResourceReleaseKernel plan frame resource previous of
                        -- An already released record has nothing left to carry.
                        Left "release predecessor is not owned" -> pure (Right ())
                        Left failure -> pure (Left failure)
                        Right successor -> persistResourceSettlementKernel session plan frame resource (Just previous) successor

{- | Drop the recorded release of a member that is about to be reacquired. A
recreated cluster's owned record can repeat its predecessor byte for byte, and
a release kept from the earlier incarnation would then read as this one's.
-}
retireSupersededReleaseKernel :: ProtectedSession session -> RecordKey -> IO (Either Text ())
retireSupersededReleaseKernel session key =
    case recoveredReleaseJournalKey key of
        Left failure -> pure (Left failure)
        Right journalKey -> do
            member <- readProtectedRecord session key
            journal <- readProtectedRecord session journalKey
            case (member, journal) of
                (Left failure, _) -> pure (Left (protectedErrorMessage failure))
                (_, Left failure) -> pure (Left (protectedErrorMessage failure))
                (Right (Just current), Right (Just release))
                    | Right (ResourceRecordMember _ _ _ _ _ _ _ _ False _) <- parseResourceRecord (protectedRecordBytes current) ->
                        fmap (either (Left . protectedErrorMessage) Right) $
                            compareAndDeleteProtectedRecord session journalKey (ExpectVersion (protectedRecordVersion release))
                _ -> pure (Right ())

{- | A restarted daemon is a new generation of the record it already owns. Both
records must name the daemon's own resource and adapter with an unchanged
coordinate and operation, both must be owned, and the start must advance
strictly.
-}
verifyRestartedDaemonSuccessorKernel :: ByteString -> ByteString -> Either Text ()
verifyRestartedDaemonSuccessorKernel predecessor successor = do
    ResourceRecordMember oldPlan oldFrame oldResource oldGeneration oldOperation _ _ oldAdapter oldOwned _ <-
        parseResourceRecord predecessor
    ResourceRecordMember newPlan newFrame newResource newGeneration newOperation _ _ newAdapter newOwned _ <-
        parseResourceRecord successor
    require "restarted daemon plan differs" (newPlan == oldPlan)
    require "restarted daemon frame differs" (newFrame == oldFrame)
    require "restarted daemon identity differs" (newResource == oldResource && newResource == "core:ensure-docker")
    require "restarted daemon operation differs" (newOperation == oldOperation)
    require "restarted daemon adapter differs" (oldAdapter == dockerDaemonResourceAdapter && newAdapter == dockerDaemonResourceAdapter)
    require "restarted daemon records are not both owned" (oldOwned && newOwned)
    require "restarted daemon start did not advance" (newGeneration > oldGeneration)

-- | Check a retained target by rendering the only successor of this predecessor.
verifyRecordedResourcePhaseSuccessorKernel :: (Text, Text) -> ByteString -> ByteString -> Either Text ()
verifyRecordedResourcePhaseSuccessorKernel (source, target) predecessor retained = do
    ResourceRecordMember plan frame resource generation operation version phase adapter owned _ <- parseResourceRecord predecessor
    require "phase replay predecessor is not owned" owned
    require "phase replay has the wrong source phase" (source /= target && phase == source)
    require "phase replay predecessor version is exhausted" (version < maxBound)
    exact <- renderResourceRecordBundleKernel plan frame resource generation operation (version + 1) target adapter True
    require "phase replay differs from the retained target" (exact == retained)

{- | Whether these bytes are a canonical record that already records a release.
A @destroy@ that continues a @down@ finds such records and has nothing left to
release for them.
-}
resourceRecordReleasedKernel :: ByteString -> Bool
resourceRecordReleasedKernel raw =
    case parseResourceRecord raw of
        Right (ResourceRecordMember _ _ _ _ _ _ _ _ owned _) -> not owned
        Left _ -> False

{- | A recovered release preserves every retained coordinate and changes only
the owned disposition. The caller must still join it to a live gate and CAS.
-}
verifyRecoveredResourceReleaseKernel :: Text -> Text -> Text -> ByteString -> ByteString -> Either Text ()
verifyRecoveredResourceReleaseKernel expectedPlan expectedFrame expectedResource predecessor successor = do
    expected <- renderRecoveredResourceReleaseKernel expectedPlan expectedFrame expectedResource predecessor
    require "release successor is not the exact retained transition" (successor == expected)

-- | Derive only the released form of this exact recovered owned member.
renderRecoveredResourceReleaseKernel :: Text -> Text -> Text -> ByteString -> Either Text ByteString
renderRecoveredResourceReleaseKernel expectedPlan expectedFrame expectedResource predecessor = do
    ResourceRecordMember plan frame resource generation operation version phase adapter owned _ <- parseResourceRecord predecessor
    require "release predecessor names another plan" (plan == expectedPlan)
    require "release predecessor names another frame" (frame == expectedFrame)
    require "release predecessor names another resource" (resource == expectedResource)
    require "release predecessor is not owned" owned
    renderResourceRecordBundleKernel plan frame resource generation operation version phase adapter False

{- | Persist the definite result of recovered teardown before replacing the
member. The journal entry proves only this exact release. A retry can finish
publication when its predecessor is still the current member.
-}
commitRecoveredResourceReleaseKernel ::
    ProtectedSession session -> RecordKey -> ByteString -> IO (Either Text ())
commitRecoveredResourceReleaseKernel session key released =
    case recoveredReleaseJournalKey key of
        Left failure -> pure (Left failure)
        Right journalKey -> do
            previous <- readProtectedRecord session journalKey
            case previous of
                Left failure -> pure (Left (protectedErrorMessage failure))
                Right (Just prior) | protectedRecordBytes prior == released -> pure (Right ())
                Right outcome ->
                    fmap (either (Left . protectedErrorMessage) (const (Right ()))) $
                        compareAndSwapProtectedRecord
                            session
                            journalKey
                            (maybe ExpectAbsent (ExpectVersion . protectedRecordVersion) outcome)
                            released

{- | Finish an interrupted publication only when the recorded release names
the exact current predecessor. Older release evidence is inert after a
new generation has acquired the resource.
-}

{- | Read a pending release without publishing it. The caller must verify the
entire resource set before it completes any of the returned writes under
this same protected entry.
-}
prepareRecoveredResourceReleaseKernel ::
    ProtectedSession session ->
    Text ->
    RecordKey ->
    ProtectedRecord ->
    IO (Either Text ((ByteString, Bool), Maybe (IO (Either Text ()))))
prepareRecoveredResourceReleaseKernel session expectedPlan key current =
    case recoveredReleaseJournalKey key of
        Left failure -> pure (Left failure)
        Right journalKey -> do
            observed <- readProtectedRecord session journalKey
            case observed of
                Left failure -> pure (Left (protectedErrorMessage failure))
                Right Nothing -> pure unchanged
                Right (Just journal) ->
                    case validatedRelease (protectedRecordBytes journal) of
                        Left failure -> pure (Left failure)
                        Right (frame, resource, released)
                            | raw == released -> pure (Right ((raw, True), Nothing))
                            | renderRecoveredResourceReleaseKernel expectedPlan frame resource raw == Right released ->
                                pure (Right ((released, True), Just (publish released)))
                            | otherwise -> pure unchanged
  where
    raw = protectedRecordBytes current
    unchanged = Right ((raw, False), Nothing)
    publish released =
        fmap (either (Left . protectedErrorMessage) (const (Right ()))) $
            compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion current)) released
    validatedRelease bytes = do
        ResourceRecordMember plan frame resource _ _ _ _ _ owned canonical <- parseResourceRecord bytes
        expectedKey <- resourceRecordKeyKernel plan frame resource
        require "the recovery release journal names another member" $
            plan == expectedPlan && expectedKey == recordKeyText key && not owned
        pure (frame, resource, canonical)

recoveredReleaseJournalKey :: RecordKey -> Either Text RecordKey
recoveredReleaseJournalKey =
    either (Left . protectedErrorMessage) Right
        . mkRecordKey
        . ("resource-release." <>)
        . sha256Hex
        . TextEncoding.encodeUtf8
        . recordKeyText

rehydrateResourceRecordSetKernel ::
    ProtectedSession session ->
    Word64 ->
    VerifiedResourceRecordSet scope planId ->
    IO (Either Text (RehydratedResourceSet scope planId brokerGeneration))
rehydrateResourceRecordSetKernel session broker (VerifiedResourceRecordSet expectedStore plan digest members)
    | protectedStoreIdentityText (sessionStoreIdentity session) /= expectedStore =
        pure (Left "resource rehydration store differs")
    | broker == 0 = pure (Left "resource rehydration broker generation is zero")
    | otherwise = do
        verified <- reverify members
        pure (RehydratedResourceSet plan digest broker (map RehydratedResource members) <$ verified)
  where
    reverify [] = pure (Right ())
    reverify (ResourceRecordMember memberPlan frame resource _ _ _ _ _ _ raw : rest) = do
        let address = "resource " <> frame <> "/" <> resource
            keyFor = resourceRecordKeyKernel memberPlan frame resource >>= either (Left . protectedErrorMessage) Right . mkRecordKey
        case keyFor of
            Left failure -> pure (Left (address <> ": " <> failure))
            Right key -> do
                observed <- readProtectedRecord session key
                case observed of
                    Left failure -> pure (Left (address <> ": " <> protectedErrorMessage failure))
                    Right Nothing -> pure (Left (address <> " is missing"))
                    Right (Just current)
                        | protectedRecordBytes current /= raw -> pure (Left (address <> " changed"))
                        | otherwise -> reverify rest

foldRehydratedResourceSetKernel ::
    RehydratedResourceSet scope planId brokerGeneration ->
    result ->
    (forall id. result -> RehydratedResourceHandle scope planId id brokerGeneration -> RehydratedOwnershipReceipt scope planId id brokerGeneration -> result) ->
    (forall id. result -> RehydratedReleasedTombstone scope planId id brokerGeneration -> result) ->
    (Text, result)
foldRehydratedResourceSetKernel (RehydratedResourceSet _ digest broker members) initial onOwned onReleased =
    (digest, foldl step initial members)
  where
    step value (RehydratedResource (ResourceRecordMember memberPlan frame resource generation operation version phase adapter owned raw))
        | owned =
            onOwned
                value
                (RehydratedResourceHandle memberPlan frame resource generation broker version phase adapter raw)
                (RehydratedOwnershipReceipt resource generation operation)
        | otherwise =
            onReleased value (RehydratedReleasedTombstone frame resource generation version phase adapter raw)

rehydratedHandleFrameKernel :: RehydratedResourceHandle scope planId id brokerGeneration -> Text
rehydratedHandleFrameKernel (RehydratedResourceHandle _ frame _ _ _ _ _ _ _) = frame

{- | Recover the plan operation from its exact journal receipt. Per-call
journal operations qualify the same plan operation with a call key.
-}
rehydratedHandleOperationKernel ::
    RehydratedResourceHandle scope planId id brokerGeneration ->
    RehydratedOwnershipReceipt scope planId id brokerGeneration ->
    Either Text Text
rehydratedHandleOperationKernel
    (RehydratedResourceHandle _ _ resource generation _ _ _ _ _)
    (RehydratedOwnershipReceipt receiptResource receiptGeneration operation) = do
        require "the recovered receipt belongs to another resource" (receiptResource == resource)
        require "the recovered receipt belongs to another generation" (receiptGeneration == generation)
        require "the recovered receipt names another operation" $
            operation == resource
                || maybe False (not . Text.null) (Text.stripPrefix (resource <> ":") operation)
        pure resource

rehydratedTombstoneFrameKernel :: RehydratedReleasedTombstone scope planId id brokerGeneration -> Text
rehydratedTombstoneFrameKernel (RehydratedReleasedTombstone frame _ _ _ _ _ _) = frame

rehydratedResourceSetPlanKernel :: RehydratedResourceSet scope planId brokerGeneration -> Text
rehydratedResourceSetPlanKernel (RehydratedResourceSet plan _ _ _) = plan

rehydratedResourceSetDigestKernel :: RehydratedResourceSet scope planId brokerGeneration -> Text
rehydratedResourceSetDigestKernel (RehydratedResourceSet _ digest _ _) = digest

{- | Retain only addresses whose original record still carried ownership.
They distinguish later releases from tombstones which preceded recovery.
-}
recoveredResourceOwnershipAddressesKernel ::
    RehydratedResourceSet scope planId brokerGeneration -> Either Text [Text]
recoveredResourceOwnershipAddressesKernel (RehydratedResourceSet _ _ _ members) =
    sort <$> traverse address [member | RehydratedResource member@(ResourceRecordMember _ _ _ _ _ _ _ _ True _) <- members]
  where
    address (ResourceRecordMember plan frame operation _ _ _ _ _ _ _) =
        resourceRecordKeyKernel plan frame operation

{- | Join a reread resource set with the exact committed source. Once a
verified release has published its successor, re-rendering only its
ownership disposition reproduces the predecessor committed by the source.
-}
verifyRecoveredResourceSetOriginKernel ::
    [Text] -> Text -> RehydratedResourceSet scope planId brokerGeneration -> Either Text ()
verifyRecoveredResourceSetOriginKernel originallyOwned expected (RehydratedResourceSet plan _ _ members) = do
    observed <- traverse restore members
    require "the recovered resource origin names another member" $
        all (`elem` map fst observed) originallyOwned
    let reconstructed =
            sha256Hex (ByteString.concat (frameWire "hostbootstrap/resource-record-set" : frameWire (TextEncoding.encodeUtf8 plan) : map (frameWire . snd) observed))
    require "the recovered resource set differs from its committed origin" (reconstructed == expected)
  where
    restore (RehydratedResource (ResourceRecordMember physical frame resource generation op version phase adapter owned raw)) = do
        key <- resourceRecordKeyKernel physical frame resource
        require "an originally released resource acquired ownership" (not owned || key `elem` originallyOwned)
        initial <-
            if not owned && key `elem` originallyOwned
                then renderResourceRecordBundleKernel physical frame resource generation op version phase adapter True
                else Right raw
        pure (key, initial)

recoveredOwnedReleaseTransitionKernel ::
    RehydratedResourceHandle scope planId id brokerGeneration ->
    RehydratedOwnershipReceipt scope planId id brokerGeneration ->
    Either Text (Text, ByteString, ByteString)
recoveredOwnedReleaseTransitionKernel
    (RehydratedResourceHandle plan frame resource generation _broker version phase adapter ownedBytes)
    (RehydratedOwnershipReceipt receiptResource receiptGeneration operation) = do
        require "the recovered receipt belongs to another resource" (receiptResource == resource)
        require "the recovered receipt belongs to another generation" (receiptGeneration == generation)
        key <- resourceRecordKeyKernel plan frame resource
        releasedBytes <- renderResourceRecordBundleKernel plan frame resource generation operation version phase adapter False
        pure (key, ownedBytes, releasedBytes)

resourceRecordPrefixKernel :: Text -> Either Text Text
resourceRecordPrefixKernel plan = do
    planName <- either (Left . protectedErrorMessage) Right (mkRecordName plan)
    pure ("resource." <> planName <> ".")

resourceRecordKeyKernel :: Text -> Text -> Text -> Either Text Text
resourceRecordKeyKernel plan frame resource = do
    prefix <- resourceRecordPrefixKernel plan
    frameName <- either (Left . protectedErrorMessage) Right (mkRecordName frame)
    resourceName <- either (Left . protectedErrorMessage) Right (mkRecordName resource)
    let memberDigest = sha256Hex (TextEncoding.encodeUtf8 (frameName <> "\NUL" <> resourceName))
    pure (prefix <> memberDigest)

parseResourceRecord :: ByteString -> Either Text ResourceRecordMember
parseResourceRecord raw = do
    fields <- exactFrames 11 raw
    case fields of
        [domain, format, planRaw, frameRaw, resourceRaw, generationRaw, operationRaw, versionRaw, phaseRaw, adapterRaw, dispositionRaw] -> do
            require "resource record domain differs" (domain == "hostbootstrap/resource-record-bundle")
            require "resource record format version differs" (format == "1")
            plan <- decode "plan digest" planRaw
            frame <- decode "frame key" frameRaw
            resource <- decode "resource key" resourceRaw
            generation <- positive "generation" generationRaw
            operation <- decode "ownership operation key" operationRaw
            version <- positive "record version" versionRaw
            phase <- decode "phase" phaseRaw
            adapter <- decode "adapter revision" adapterRaw
            owned <- case dispositionRaw of
                "owned" -> Right True
                "released" -> Right False
                _ -> Left "resource record disposition is unknown"
            canonical <- renderResourceRecordBundleKernel plan frame resource generation operation version phase adapter owned
            require "resource record bytes are not canonical" (canonical == raw)
            pure (ResourceRecordMember plan frame resource generation operation version phase adapter owned canonical)
        _ -> Left "resource record field count differs"

memberCoordinate :: ResourceRecordMember -> (Text, Text)
memberCoordinate (ResourceRecordMember _ frame resource _ _ _ _ _ _ _) = (frame, resource)

memberBytes :: ResourceRecordMember -> ByteString
memberBytes (ResourceRecordMember _ _ _ _ _ _ _ _ _ raw) = frameWire raw

withVerifiedResourceRecordBundleKernel ::
    VerifiedResourceRecordBundle scope planId id resource ->
    (Text -> Word64 -> Text -> result) ->
    (Text -> Word64 -> Text -> Word64 -> Text -> Text -> ByteString -> result) ->
    result
withVerifiedResourceRecordBundleKernel
    (VerifiedResourceRecordBundle _ _ resource generation operation version phase adapter owned raw)
    onOwned
    onReleased
        | owned = onOwned resource generation operation
        | otherwise = onReleased resource generation operation version phase adapter raw

exactFrames :: Int -> ByteString -> Either Text [ByteString]
exactFrames expected = go expected []
  where
    go 0 fields trailing
        | ByteString.null trailing = Right (reverse fields)
        | otherwise = Left "resource record has trailing bytes"
    go remaining fields bytes = do
        (field, trailing) <- takeFrame bytes
        go (remaining - 1) (field : fields) trailing

takeFrame :: ByteString -> Either Text (ByteString, ByteString)
takeFrame raw
    | ByteString.length raw < 8 = Left "resource record frame is truncated"
    | size > fromIntegral (ByteString.length body) = Left "resource record frame payload is truncated"
    | otherwise = Right (ByteString.splitAt (fromIntegral size) body)
  where
    (prefix, body) = ByteString.splitAt 8 raw
    size = ByteString.foldl' (\value byte -> shiftL value 8 .|. fromIntegral byte) 0 prefix :: Word64

decode :: Text -> ByteString -> Either Text Text
decode label raw = case TextEncoding.decodeUtf8' raw of
    Left _ -> Left ("resource record " <> label <> " is not UTF-8")
    Right value
        | Text.null value -> Left ("resource record " <> label <> " is empty")
        | otherwise -> Right value

positive :: Text -> ByteString -> Either Text Word64
positive label raw = do
    value <- decode label raw
    case reads (Text.unpack value) of
        [(number, "")] | number > 0 && Text.pack (show number) == value -> Right number
        _ -> Left ("resource record " <> label <> " is not a canonical positive word")

require :: Text -> Bool -> Either Text ()
require _ True = Right ()
require failure False = Left failure
