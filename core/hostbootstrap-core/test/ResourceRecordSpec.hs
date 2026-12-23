{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}

module ResourceRecordSpec (tests, recordFixtureDisposition, recordFixtureRecoveredResourceReleased, withRecoveryFixture, withRecoveryFixtureFor, withReleasedRecoveryFixture, withReleasedRecoveryFixtureFor, withRecoveryRootFixtureFor, withRecoveryDestroyRootFixtureFor, withAlteredRecoveryFixture, withAlteredSnapshot, replaceSnapshotField, withCanonicalResourceFixture, withCanonicalResourceFixtureFor, withCanonicalReleasedResourceFixture, resourceRecords, writeRawOpenRevision, wrongRecoveryMembership, allFrames, replaceFrame) where

import Data.Bits (shiftL, shiftR, (.|.))
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Builder as Builder
import qualified Data.ByteString.Lazy as LazyByteString
import Data.Char (ord)
import Data.Foldable (forM_)
import Data.IORef (modifyIORef', newIORef, readIORef)
import qualified Data.List.NonEmpty as NonEmpty
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64, Word8)
import qualified Fixture
import HostBootstrap.Authority (BrokerEpoch, InstalledProjectIdentity, ProjectVerb (ProjectDestroy), VerbDestroy, VerbUp, installedProjectName)
import qualified HostBootstrap.Authority.Testing as AuthorityFixture
import HostBootstrap.Config.Vocab (Production)
import HostBootstrap.Digest (sha256Hex)
import HostBootstrap.DockerDaemon (dockerDaemonResourceAdapter)
import HostBootstrap.Lifecycle.Mode (
    ModeError (ModeMalformedRecord, ModeSessionFailure, ModeSnapshotMismatch),
    OpenRevisionKind (CompletedMigration, IncompleteMigration, NormalRevision),
    ProductionRoot,
    VerifiedPlanSnapshot,
    persistCanonicalPlanSnapshot,
    planSnapshotCanonicalBytes,
    planSnapshotConfigDigest,
    planSnapshotPlanDigest,
    productionRootAuthority,
    productionRootModeLease,
    productionRootUnboundLease,
    projectModeLeaseEpoch,
    recordRecoveredResourceReleased,
    recordSetDigest,
    unboundRunLeaseRunText,
    verifyPlanSnapshot,
    withVerifiedResourceRecordSet,
 )
import HostBootstrap.Lifecycle.Session (
    IntentOrigin (NoHistory),
    RehydratedOwnershipReceipt,
    RehydratedResourceHandle,
    RehydratedResourceSet,
    SessionError (SessionRecordCorrupt),
    acknowledgeOutcome,
    closeOperationSession,
    establishInitialFence,
    foldRehydratedResourceSet,
    openOperationSession,
    openProjectJournal,
    registerOperationIntent,
    withOperationAdvance,
    withPreparedGateForEffect,
    withRehydratedResourceSet,
 )
import HostBootstrap.ProjectPlan (
    ProjectPlan,
    forward,
    plannedResourceFrame,
    plannedResourceKey,
    plannedStepOperationKey,
    renderSnapshot,
    stablePlanSnapshotDigest,
    withPlannedResourceOfKind,
 )
import HostBootstrap.ProjectPlan.Snapshot (BoundPlanSnapshot, withFreshBoundPlanSnapshot, withPersistedPlanSnapshot)
import HostBootstrap.Protected (
    Expectation (ExpectAbsent, ExpectVersion),
    ProtectedError,
    ProtectedRecord (protectedRecordBytes, protectedRecordVersion),
    ProtectedSession,
    ProtectedStore,
    RecordKey,
    compareAndDeleteProtectedRecord,
    compareAndSwapProtectedRecord,
    mkRecordKey,
    mkRecordName,
    openProtectedStore,
    readProtectedRecord,
    recordTupleSeparator,
    withProtectedEntry,
 )
import HostBootstrap.Reconcile hiding (plannedResourceFrame, plannedResourceKey)
import HostBootstrap.Step (
    ReversePolicy (PreserveOnReverse),
    StepFrame (StepFrame),
    StepObservation (StepChanged),
    StepPlan,
    deployKindStep,
    deployVMStep,
    ensureStep,
    mkStepPlan,
    operationKeyText,
    projectStep,
    projectStepId,
    withoutOwnResourceRecord,
 )
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))
import qualified TestLifecyclePlan as Plan
import TestRootedSession (recoveredOwnedReleaseTransitionKernel, verifyRecoveredForestReleaseKernel)

tests :: TestTree
tests =
    testGroup
        "ResourceRecordSpec"
        [ testCase "a preserved step's resource is no member of a recovered record set" $ do
            plan <-
                either (assertFailure . show) pure $
                    mkStepPlan
                        [ deployVMStep "provider" (StepFrame "host" "Host") (const (pure StepChanged))
                        , ensureStep "docker" "daemon" (StepFrame "host" "Host") (const (pure StepChanged))
                        ]
            Fixture.withFixtureProjectPlan plan $ \projectPlan ->
                Plan.canonicalPlanResourceMembersKernel (Fixture.canonicalSnapshotFromProjectPlan projectPlan)
                    @?= Right [("host", "core:deploy-vm")]
        , testCase "explicit resource membership still refuses an unexpected owned record" $ do
            let frame = StepFrame "host" "Host"
                provider = withoutOwnResourceRecord (deployVMStep "provider" frame (const (pure StepChanged)))
                cluster = deployKindStep "cluster" frame (const (pure StepChanged))
                steps = either (error . show) id (mkStepPlan [provider, cluster])
            result <- withSetFixture steps $ \store _root plan verified bound -> do
                [(clusterKey, clusterBytes)] <- resourceRecordsOfSize 1 plan
                writeRecord store clusterKey clusterBytes
                let verifySet = withSetSession store $ \session -> withVerifiedResourceRecordSet session verified bound (const ())
                verifySet >>= (@?= Right ())
                providerKey <- resourceKey (stablePlanSnapshotDigest (renderSnapshot plan)) "host" "core:deploy-vm"
                writeRecord store providerKey (replaceFrame 4 "core:deploy-vm" (replaceFrame 6 "core:deploy-vm" clusterBytes))
                verifySet
            assertMalformedContaining "membership differs from the snapshot" result
        , testCase "the preserved daemon's own record is not a member of the stored set" $ do
            let provider = deployVMStep "provider" (StepFrame "host" "Host") (const (pure StepChanged))
                daemon = ensureStep "docker" "daemon" (StepFrame "host" "Host") (const (pure StepChanged))
                observe steps adapter =
                    withSetFixture (either (error . show) id (mkStepPlan steps)) $ \store _root plan verified bound -> do
                        records <- resourceRecordsOfSize 1 plan
                        mapM_ (uncurry (writeRecord store)) records
                        daemonKey <- resourceKey (stablePlanSnapshotDigest (renderSnapshot plan)) "host" "core:ensure-docker"
                        forM_ records $ \(_, bytes) ->
                            writeRecord store daemonKey $
                                replaceFrame 4 "core:ensure-docker" $
                                    replaceFrame 6 "core:ensure-docker" $
                                        replaceFrame 9 (TextEncoding.encodeUtf8 adapter) bytes
                        withSetSession store $ \session ->
                            withVerifiedResourceRecordSet session verified bound (const ())
            observe [provider, daemon] dockerDaemonResourceAdapter >>= (@?= Right ())
            observe [provider, daemon] "adapter-v1" >>= assertMalformedContaining "membership differs from the snapshot"
            observe [provider] dockerDaemonResourceAdapter >>= assertMalformedContaining "membership differs from the snapshot"
        , testCase "owned and released canonical records round-trip through the exact bundle" $
            withResource $ \plan planned -> do
                owned <- record plan planned True
                released <- record plan planned False
                (disposition <$> verify plan planned owned) @?= Right "owned:core:deploy-kind"
                (disposition <$> verify plan planned released) @?= Right "released:running:adapter-v1"
        , testCase "resource record keys distinguish long identities, frames, and coordinate boundaries" $ do
            let plan = Text.replicate 64 "a"
                frame = Text.replicate 90 "f"
                commonResource = Text.replicate 89 "a"
                pairs =
                    [ ((frame, commonResource <> "x"), (frame, commonResource <> "y"))
                    , (("frame-a", "shared"), ("frame-b", "shared"))
                    , (("ab", "c"), ("a", "bc"))
                    ]
            mapM_
                ( \(left, right) -> do
                    first <- uncurry (resourceKey plan) left
                    second <- uncurry (resourceKey plan) right
                    assertBool "both resource keys are bounded" (all ((<= 200) . Text.length) [first, second])
                    assertBool ("distinct coordinates must have distinct keys: " <> show (left, right)) (first /= second)
                )
                pairs
        , testCase "every durable binding substitution refuses" $
            withResource $ \plan planned -> do
                canonical <- record plan planned True
                let substitutions =
                        [ (2, "wrong-plan")
                        , (3, "wrong-frame")
                        , (4, "wrong-resource")
                        , (5, "8")
                        , (6, "wrong-operation")
                        , (7, "4")
                        , (8, "stopped")
                        , (9, "adapter-v2")
                        ]
                mapM_
                    (\(index, replacement) -> assertRefused plan planned (replaceFrame index replacement canonical))
                    substitutions
        , testCase "malformed resource record fields refuse with their exact decoding cause" $
            withResource $ \plan planned -> do
                canonical <- record plan planned True
                mapM_
                    ( \(bytes, reason) ->
                        (() <$ verify plan planned bytes)
                            @?= Left (Failure (FailureDetail "verify resource record bundle" reason DoNotRetry))
                    )
                    [ (replaceFrame 0 "wrong-domain" canonical, "resource record domain differs")
                    , (replaceFrame 1 "2" canonical, "resource record format version differs")
                    , (replaceFrame 10 "foreign" canonical, "resource record disposition is unknown")
                    , (replaceFrame 5 "07" canonical, "resource record generation is not a canonical positive word")
                    , (replaceFrame 8 "" canonical, "resource record phase is empty")
                    , (replaceFrame 3 (ByteString.singleton 0xff) canonical, "resource record frame key is not UTF-8")
                    , (ByteString.init canonical, "resource record frame payload is truncated")
                    , (canonical <> "x", "resource record has trailing bytes")
                    ]
        , testCase "the protected exact-set fold accepts every snapshot member" $
            exactSetDigest False >>= assertRightDigest
        , testCase "record-set digest is stable across immutable protected read-back" $ do
            digests <- exactSetDigests
            case digests of
                Left _ -> assertFailure "the immutable record set was refused"
                Right (first, second) -> first @?= second
        , testCase "the complete set refuses a valid member of another plan" $
            changedSet (\key bytes -> (key, replaceFrame 2 "different-plan" bytes))
                >>= assertMalformedContaining "belongs to another plan"
        , testCase "the complete set refuses valid bytes under the wrong key" $ do
            observed <- withSetFixture twoResourcePlan $ \store _root plan verified bound -> do
                records <- resourceRecordsOfSize 2 plan
                case records of
                    [(_, provider), (clusterKey, _)] -> writeRecord store clusterKey provider
                    _ -> assertFailure "expected two fixture members"
                withSetSession store $ \session ->
                    withVerifiedResourceRecordSet session verified bound (const ())
            assertMalformedContaining "key differs from its canonical member" observed
        , testCase "the complete set refuses a partial snapshot membership" $ do
            observed <- withSetFixture twoResourcePlan $ \store _root plan verified bound -> do
                records <- resourceRecordsOfSize 2 plan
                mapM_ (uncurry (writeRecord store)) (take 1 records)
                withSetSession store $ \session ->
                    withVerifiedResourceRecordSet session verified bound (const ())
            assertMalformedContaining "membership differs from the snapshot" observed
        , testCase "the complete set refuses another bound snapshot" $ do
            observed <- withSetFixture resourcePlan $ \store _root _plan verified _bound ->
                Fixture.withFixtureProjectPlan twoResourcePlan $ \other ->
                    Plan.withPersistedBoundPlanSnapshotKernel (Fixture.canonicalSnapshotFromProjectPlan other) $ \wrong _ ->
                        withSetSession store $ \session ->
                            withVerifiedResourceRecordSet session verified wrong (const ())
            assertSnapshotMismatch observed
        , testCase "the complete set refuses another protected store" $ do
            observed <- withSetFixture resourcePlan $ \_store _root _plan verified bound ->
                withSystemTempDirectory "hostbootstrap-resource-set-other-store" $ \directory -> do
                    other <- openProtectedStore (directory </> "store") >>= either (assertFailure . show) pure
                    withSetSession other $ \session ->
                        withVerifiedResourceRecordSet session verified bound (const ())
            assertSnapshotMismatch observed
        , testCase "a digest-only snapshot refuses with a membership-specific error" $
            snapshotMembershipRefusal resourcePlan (const Nothing)
                >>= assertMalformedContaining "plan snapshot is digest-only; resource membership needs a canonical snapshot"
        , testCase "a duplicate member in canonical snapshot steps refuses" $
            snapshotMembershipRefusal
                twoResourcePlan
                (replaceSnapshotField "operation" "core:deploy-kind" "core:deploy-vm")
                >>= assertMalformedContaining "the canonical resource member set contains a duplicate"
        , testCase "a corrupted snapshot step refuses even with the recomputed digest" $
            snapshotMembershipRefusal
                resourcePlan
                (replaceSnapshotField "operation" "core:deploy-kind" (ByteString.singleton 0xff))
                >>= assertMalformedContaining "operation"
        , testCase "the complete set digest includes the plan even for empty memberships" $ do
            first <- stableFixtureSetDigest (emptyResourcePlan "first empty set") False id
            second <- stableFixtureSetDigest (emptyResourcePlan "second empty set") False id
            compareSuccessfulDigests (/=) first second
        , testCase "digest is independent of write order and sensitive to a changed generation or disposition" $ do
            forwardDigest <- exactSetDigest False
            reverseDigest <- exactSetDigest True
            compareSuccessfulDigests (==) forwardDigest reverseDigest
            generation <- stableFixtureSetDigest twoResourcePlan False (replaceFirstRecordField 5 "8")
            released <- stableFixtureSetDigest twoResourcePlan False (replaceFirstRecordField 10 "released")
            compareSuccessfulDigests (/=) forwardDigest generation
            compareSuccessfulDigests (/=) forwardDigest released
        , testCase "the canonical fixed two-member digest matches its committed test vector" $ do
            actual <- exactSetDigest False
            actual @?= Right "b40959832664229e00faa352ab0c69c8a1e95b4da1278e77869360e34dc6ecf6"
        , testCase "missing and extra members refuse the complete set" $ do
            missing <- missingSet
            assertMalformed missing
            extra <- extraSet
            assertMalformed extra
        , testCase "owned member refuses a newer committed release" $
            assertJournalDisposition True "Committed" "Released"
        , testCase "released member refuses a newer committed acquisition" $
            assertJournalDisposition False "Released" "Committed"
        , testCase "the exact set agrees with the newest committed disposition" $ do
            assertJournalDisposition False "Committed" "Released"
            assertJournalDisposition True "Released" "Committed"
        , testCase "a recovered release completes publication after interruption and cannot release a new generation" $
            assertRecoveredReleasePublication
        , testCase "the complete set rehydrates owned and released members under its broker" $
            rehydratedDispositions >>= (@?= Right (1, 1))
        , testCase "rehydration refuses the verified set in another protected store" $
            staleStoreRehydration >>= (@?= Right True)
        , testCase "rehydration refuses a changed member without opening another member" $
            assertRehydrationMemberRefusal True "changed" $ \store key bytes ->
                replaceRecord store key (replaceFrame 10 "released" bytes)
        , testCase "rehydration refuses a deleted member without opening another member" $
            assertRehydrationMemberRefusal False "is missing" $ \store rawKey _ ->
                withProtectedValue store $ \session -> do
                    key <- either (assertFailure . show) pure (mkRecordKey rawKey)
                    current <- requireRecord session key
                    result <- compareAndDeleteProtectedRecord session key (ExpectVersion (protectedRecordVersion current))
                    either (assertFailure . show) (const (pure ())) result
        , testCase "rehydration refuses a broker superseded in the same protected store" $
            assertSupersededRehydration
        ]

assertRightDigest :: Either error Text -> IO ()
assertRightDigest result = case result of
    Left _ -> assertFailure "the exact resource set was refused"
    Right digest | Text.length digest == 64 -> pure ()
    Right _ -> assertFailure "the record-set digest is not SHA-256"

assertMalformed :: Either ModeError result -> IO ()
assertMalformed result = case result of
    Left (ModeMalformedRecord _) -> pure ()
    _ -> assertFailure "an incomplete or extra record set was accepted"

assertMalformedContaining :: Text -> Either ModeError () -> IO ()
assertMalformedContaining expected result = case result of
    Left (ModeMalformedRecord reason) ->
        assertBool ("expected " <> show expected <> " in " <> show reason) (expected `Text.isInfixOf` reason)
    other -> assertFailure ("expected a malformed resource set, got " <> show other)

assertSnapshotMismatch :: Either ModeError () -> IO ()
assertSnapshotMismatch (Left (ModeSnapshotMismatch _ _)) = pure ()
assertSnapshotMismatch other = assertFailure ("expected snapshot mismatch, got " <> show other)

assertJournalDisposition :: Bool -> Text -> Text -> IO ()
assertJournalDisposition owned earlier latest = do
    let key = "core:deploy-kind"
        call = "settled-fixture-call"
        ownershipOperation = key <> ":" <> call
    verifiedSet <- withSetFixture resourcePlan $ \store root plan verified bound -> do
        let digest = stablePlanSnapshotDigest (renderSnapshot plan)
            epoch = projectModeLeaseEpoch (productionRootModeLease root)
        records <- resourceRecordsOfSize 1 plan
        mapM_
            ( uncurry (writeRecord store)
                . fmap
                    (replaceFrame 6 (TextEncoding.encodeUtf8 ownershipOperation) . replaceFrame 10 (if owned then "owned" else "released"))
            )
            records
        recordFixtureDisposition store epoch digest key call "z-first-settlement" earlier
        recordFixtureDisposition store epoch digest key call "a-next-settlement" latest
        withSetSession store $ \session ->
            withVerifiedResourceRecordSet session verified bound (const ())
    if owned == (latest == "Committed")
        then verifiedSet @?= Right ()
        else
            verifiedSet
                @?= Left
                    ( ModeMalformedRecord
                        ("resource record set: resource record disposition disagrees with the committed journal settlement for " <> ownershipOperation)
                    )

recordFixtureDisposition ::
    ProtectedStore -> BrokerEpoch brokerGeneration -> Text -> Text -> Text -> Text -> Text -> IO ()
recordFixtureDisposition store epoch digest key call sid outcome =
    withProtectedValue store $ \session -> do
        initial <- expect =<< openProjectJournal session digest
        (owner, permit) <- expect =<< openOperationSession session epoch digest sid initial
        fence <- expect =<< establishInitialFence session permit 1
        registered <- expect =<< registerOperationIntent session owner key NoHistory permit
        let unknown = if outcome == "Released" then "TeardownOutcomeUnknown" else "EffectOutcomeUnknown"
        settled <- withPreparedGateForEffect session owner epoch fence key unknown call registered $ \gate prepared -> do
            advanced <- expect =<< acknowledgeOutcome session owner gate outcome () prepared
            withOperationAdvance advanced $ \() next ->
                fmap (fmap (const ())) (closeOperationSession session owner next)
        expect settled
  where
    expect = either (assertFailure . show) pure

assertRecoveredReleasePublication :: IO ()
assertRecoveredReleasePublication = do
    result <- withSetFixture resourcePlan $ \store root plan verified bound -> do
        let digest = stablePlanSnapshotDigest (renderSnapshot plan)
            epoch = projectModeLeaseEpoch (productionRootModeLease root)
        records <- resourceRecordsOfSize 1 plan
        case records of
            [(key, owned)] -> do
                writeRecord store key owned
                recordFixtureDisposition store epoch digest "core:deploy-kind" "call" "acquired" "Committed"
                deferred <- withSetSession store $ \session ->
                    withFixtureRehydratedResourceSet session epoch verified bound $ \_ resources ->
                        snd $
                            foldRehydratedResourceSet
                                resources
                                (assertFailure "expected one owned recovery resource")
                                ( \_ handle receipt -> do
                                    (observedKey, predecessor, expected) <-
                                        either (assertFailure . Text.unpack) pure (recoveredOwnedReleaseTransitionKernel handle receipt)
                                    observedKey @?= key
                                    predecessor @?= owned
                                    expected @?= replaceFrame 10 "released" owned
                                    case verifyRecoveredForestReleaseKernel epoch handle receipt (replaceFrame 5 "8" expected) of
                                        Left failure -> failure @?= "the recovered backend did not observe the exact requested release"
                                        Right _ -> assertFailure "another resource generation was accepted as the released member"
                                    case verifyRecoveredForestReleaseKernel epoch handle receipt expected of
                                        Left failure -> assertFailure (Text.unpack failure)
                                        Right _ -> pure ()
                                    recordFixtureRecoveredResourceReleased store epoch handle receipt
                                )
                                (\_ _ -> assertFailure "expected owned recovery resource")
                either (assertFailure . show) (>>= (@?= Right ())) deferred
                let released = replaceFrame 10 "released" owned
                -- The interrupted publication has its committed release entry and its old member.
                replaceRecord store key owned
                withSetSession store (\session -> withVerifiedResourceRecordSet session verified bound (const ()))
                    >>= (@?= Right ())
                readRecord store key >>= (@?= released)
                let nextGeneration = replaceFrame 5 "8" owned
                replaceRecord store key nextGeneration
                reopened <- withSetSession store $ \session ->
                    withVerifiedResourceRecordSet session verified bound (const ())
                readRecord store key >>= (@?= nextGeneration)
                pure reopened
            _ -> assertFailure "expected one recovery resource"
    result @?= Right ()

replaceRecord :: ProtectedStore -> Text -> ByteString.ByteString -> IO ()
replaceRecord store rawKey bytes =
    withProtectedValue store $ \session -> do
        key <- either (assertFailure . show) pure (mkRecordKey rawKey)
        current <- requireRecord session key
        result <- compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion current)) bytes
        either (assertFailure . show) (const (pure ())) result

readRecord :: ProtectedStore -> Text -> IO ByteString.ByteString
readRecord store rawKey =
    withProtectedValue store $ \session -> do
        key <- either (assertFailure . show) pure (mkRecordKey rawKey)
        protectedRecordBytes <$> requireRecord session key

requireRecord :: ProtectedSession session -> RecordKey -> IO ProtectedRecord
requireRecord session key = do
    observed <- readProtectedRecord session key >>= either (assertFailure . show) pure
    maybe (assertFailure "expected the protected resource member") pure observed

changedSet :: (Text -> ByteString.ByteString -> (Text, ByteString.ByteString)) -> IO (Either ModeError ())
changedSet change =
    withSetFixture resourcePlan $ \store _root plan verified bound -> do
        records <- resourceRecordsOfSize 1 plan
        mapM_ (uncurry (writeRecord store) . uncurry change) records
        withSetSession store $ \session ->
            withVerifiedResourceRecordSet session verified bound (const ())

exactSetDigest :: Bool -> IO (Either ModeError Text)
exactSetDigest reverseWrites = stableFixtureSetDigest twoResourcePlan reverseWrites id

compareSuccessfulDigests ::
    (Text -> Text -> Bool) -> Either ModeError Text -> Either ModeError Text -> IO ()
compareSuccessfulDigests relation first second = case (first, second) of
    (Right a, Right b) -> assertBool ("resource-set digests: " <> show (a, b)) (relation a b)
    other -> assertFailure ("expected both resource sets to verify, got " <> show other)

stableFixtureSetDigest ::
    StepPlan ->
    Bool ->
    ([(Text, ByteString.ByteString)] -> [(Text, ByteString.ByteString)]) ->
    IO (Either ModeError Text)
stableFixtureSetDigest steps reverseWrites change =
    Fixture.withFixtureProjectPlanRoot steps $ \store _project root plan -> do
        (spec, config, bytes) <- stableSnapshotMaterial plan
        let planDigest = spec <> ":" <> sha256Hex bytes
        canonical <-
            either (assertFailure . show) pure $
                Plan.admitPersistedCanonicalPlanSnapshotKernel spec planDigest (Just config) (Just bytes)
        let unbound = productionRootUnboundLease root
        persistCanonicalPlanSnapshot unbound 1 canonical >>= either (assertFailure . show) pure
        source <- resourceRecords plan
        records <- traverse (rebindMember planDigest . snd) (change source)
        mapM_ (uncurry (writeRecord store)) (if reverseWrites then reverse records else records)
        verifyPlanSnapshot unbound $ \verified ->
            Plan.withPersistedBoundPlanSnapshotKernel canonical $ \bound _ ->
                withSetSession store $ \session ->
                    withVerifiedResourceRecordSet session verified bound recordSetDigest
  where
    rebindMember planDigest raw =
        case allFrames raw of
            Right (_ : _ : _ : frame : resource : _) -> do
                key <- resourceKey planDigest (TextEncoding.decodeUtf8 frame) (TextEncoding.decodeUtf8 resource)
                pure (key, replaceFrame 2 (TextEncoding.encodeUtf8 planDigest) raw)
            _ -> assertFailure "malformed fixture resource record"

replaceFirstRecordField ::
    Int -> ByteString.ByteString -> [(Text, ByteString.ByteString)] -> [(Text, ByteString.ByteString)]
replaceFirstRecordField index value records = case records of
    (key, bytes) : rest -> (key, replaceFrame index value bytes) : rest
    [] -> error "expected a nonempty fixture resource set"

-- Freeze the snapshot identity independently of the fixture's scratch directory.
stableSnapshotMaterial :: ProjectPlan scope specDigest planId configId cfg -> IO (Text, Text, ByteString.ByteString)
stableSnapshotMaterial plan = do
    let original = Plan.canonicalPlanSnapshotBytes (Fixture.canonicalSnapshotFromProjectPlan plan)
        (header, fields) = ByteString.splitAt (ByteString.length "HOSTBOOTSTRAP-PLAN" + 8) original
        decode = either (assertFailure . show) pure . takeFrame
    (_, rootValue) <- decode fields
    (_, specTag) <- decode rootValue
    (_, specValue) <- decode specTag
    (_, configTag) <- decode specValue
    (_, configValue) <- decode configTag
    (_, steps) <- decode configValue
    let spec = "fixture-spec"
        config = "fixture-config"
        root =
            LazyByteString.toStrict $
                Builder.toLazyByteString $
                    foldMap (Builder.word32BE . fromIntegral . ord) ("//hostbootstrap-fixture/root" :: String)
        stable = header <> ByteString.concat (map frameWire ["root", root, "spec-digest", spec, "config-digest", config]) <> steps
    pure (TextEncoding.decodeUtf8 spec, TextEncoding.decodeUtf8 config, stable)

snapshotMembershipRefusal ::
    StepPlan ->
    (ByteString.ByteString -> Maybe ByteString.ByteString) ->
    IO (Either ModeError ())
snapshotMembershipRefusal steps change =
    withAlteredSnapshot steps change $ \store canonical verified ->
        let admitted =
                either (const canonical) id $
                    Plan.admitPersistedCanonicalPlanSnapshotKernel
                        (Plan.canonicalPlanSnapshotSpecDigest canonical)
                        (planSnapshotPlanDigest verified)
                        (planSnapshotConfigDigest verified)
                        (planSnapshotCanonicalBytes verified)
         in Plan.withPersistedBoundPlanSnapshotKernel admitted $ \bound _ ->
                withSetSession store $ \session ->
                    withVerifiedResourceRecordSet session verified bound (const ())

{- | Record a run's open-revision kind by a raw protected write. The public Mode surface no longer
exports a recorder, so a fixture that needs a migration kind on a harness run writes the record itself.
-}
writeRawOpenRevision ::
    ProtectedSession session ->
    InstalledProjectIdentity projectId ->
    Text ->
    OpenRevisionKind ->
    IO (Either ProtectedError ())
writeRawOpenRevision session project run kind = do
    fields <- traverse (either (assertFailure . show) pure . mkRecordName) [installedProjectName project, run]
    key <- either (assertFailure . show) pure (mkRecordKey ("migration." <> Text.intercalate recordTupleSeparator fields))
    written <- compareAndSwapProtectedRecord session key ExpectAbsent (TextEncoding.encodeUtf8 (Text.intercalate "\t" body))
    pure (() <$ written)
  where
    body = case kind of
        NormalRevision -> ["normal"]
        IncompleteMigration migration -> ["incomplete", migration]
        CompletedMigration migration -> ["completed", migration]

withAlteredSnapshot ::
    StepPlan ->
    (ByteString.ByteString -> Maybe ByteString.ByteString) ->
    ( forall projectId specDigest planDigest.
      ProtectedStore ->
      CanonicalPlanSnapshot ->
      VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withAlteredSnapshot steps change use =
    withAlteredSnapshotRoot steps change $ \store _root plan verified ->
        use store (Fixture.canonicalSnapshotFromProjectPlan plan) verified

withAlteredSnapshotRoot ::
    StepPlan ->
    (ByteString.ByteString -> Maybe ByteString.ByteString) ->
    ( forall projectId brokerGeneration specDigest planId configId verifiedSpec verifiedPlan.
      ProtectedStore ->
      ProductionRoot projectId brokerGeneration VerbUp ->
      ProjectPlan (Production projectId) specDigest planId configId Fixture.ProjectConfig ->
      VerifiedPlanSnapshot (Production projectId) verifiedSpec verifiedPlan ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withAlteredSnapshotRoot steps change use =
    Fixture.withFixtureProjectPlanRoot steps $ \store project root plan -> do
        let unbound = productionRootUnboundLease root
            canonical = Fixture.canonicalSnapshotFromProjectPlan plan
            spec = Plan.canonicalPlanSnapshotSpecDigest canonical
            config = Plan.canonicalPlanSnapshotConfigDigest canonical
            material = change (Plan.canonicalPlanSnapshotBytes canonical)
            planDigest = maybe (Plan.canonicalPlanSnapshotDigest canonical) ((spec <> ":") <>) (sha256Hex <$> material)
            bytes =
                "HOSTBOOTSTRAP-SNAPSHOT"
                    <> ByteString.pack (word64BigEndian 1 <> word64BigEndian 1)
                    <> frameWire (TextEncoding.encodeUtf8 spec)
                    <> frameWire (TextEncoding.encodeUtf8 planDigest)
                    <> maybe
                        (ByteString.singleton 0)
                        (\canonicalBytes -> ByteString.singleton 1 <> frameWire (TextEncoding.encodeUtf8 config) <> frameWire canonicalBytes)
                        material
        fields <- traverse (either (assertFailure . show) pure . mkRecordName) [installedProjectName project, unboundRunLeaseRunText unbound]
        writeRecord store ("snapshot." <> Text.intercalate recordTupleSeparator fields) bytes
        verifyPlanSnapshot unbound (use store root plan)

-- | Populate and rehydrate the complete resource set of a changed topology.
withAlteredRecoveryFixture ::
    StepPlan ->
    (ByteString.ByteString -> Maybe ByteString.ByteString) ->
    ( forall projectId specDigest planDigest planId brokerGeneration.
      VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
      RehydratedResourceSet (Production projectId) planId brokerGeneration ->
      IO result
    ) ->
    IO result
withAlteredRecoveryFixture steps change use = do
    opened <- withAlteredSnapshotRoot steps change $ \store root plan verified -> do
        let digest = planSnapshotPlanDigest verified
            original = Fixture.canonicalSnapshotFromProjectPlan plan
        altered <-
            either (assertFailure . show) pure $
                Plan.admitPersistedCanonicalPlanSnapshotKernel (Plan.canonicalPlanSnapshotSpecDigest original) digest (planSnapshotConfigDigest verified) (planSnapshotCanonicalBytes verified)
        alteredMembers <- either (assertFailure . show) pure (Plan.canonicalPlanResourceMembersKernel altered)
        mapM_ (writeMember store digest) alteredMembers
        Plan.withPersistedBoundPlanSnapshotKernel altered $ \bound _ ->
            withSetSession store $ \session ->
                withFixtureRehydratedResourceSet session (projectModeLeaseEpoch (productionRootModeLease root)) verified bound (const (use verified))
    either (assertFailure . show) id opened
  where
    writeMember store digest (frame, resource) = do
        key <- resourceKey digest frame resource
        let resourceBytes = TextEncoding.encodeUtf8 resource
            fields =
                [ "hostbootstrap/resource-record-bundle"
                , "1"
                , TextEncoding.encodeUtf8 digest
                , TextEncoding.encodeUtf8 frame
                , resourceBytes
                , "7"
                , resourceBytes
                , "3"
                , "running"
                , "adapter-v1"
                , "owned"
                ]
            bytes = ByteString.concat (map frameWire fields)
        writeRecord store key bytes

replaceSnapshotField ::
    ByteString.ByteString ->
    ByteString.ByteString ->
    ByteString.ByteString ->
    ByteString.ByteString ->
    Maybe ByteString.ByteString
replaceSnapshotField tag previous replacement bytes =
    let needle = frameWire tag <> frameWire previous
        (prefix, suffix) = ByteString.breakSubstring needle bytes
     in if ByteString.null suffix
            then error "expected a canonical snapshot fixture field"
            else Just (prefix <> frameWire tag <> frameWire replacement <> ByteString.drop (ByteString.length needle) suffix)

exactSetDigests :: IO (Either ModeError (Text, Text))
exactSetDigests =
    withSetFixture twoResourcePlan $ \store _root plan verified bound -> do
        records <- resourceRecordsOfSize 2 plan
        mapM_ (uncurry (writeRecord store)) (reverse records)
        first <- withSetSession store $ \session ->
            withVerifiedResourceRecordSet session verified bound recordSetDigest
        second <- withSetSession store $ \session ->
            withVerifiedResourceRecordSet session verified bound recordSetDigest
        pure ((,) <$> first <*> second)

missingSet :: IO (Either ModeError ())
missingSet =
    withSetFixture twoResourcePlan $ \store _root _plan verified bound ->
        withSetSession store $ \session ->
            withVerifiedResourceRecordSet session verified bound (const ())

extraSet :: IO (Either ModeError ())
extraSet =
    withSetFixture resourcePlan $ \store _root plan verified bound -> do
        records <- resourceRecordsOfSize 1 plan
        case records of
            [(key, bytes)] -> do
                writeRecord store key bytes
                let extraBytes = replaceFrame 4 "project:extra-resource" bytes
                extraKey <- resourceKey (stablePlanSnapshotDigest (renderSnapshot plan)) "host" "project:extra-resource"
                writeRecord store extraKey extraBytes
            _ -> assertFailure "the singleton resource fixture changed"
        withSetSession store $ \session ->
            withVerifiedResourceRecordSet session verified bound (const ())

wrongRecoveryMembership :: IO (Either ModeError ())
wrongRecoveryMembership = extraSet

withCanonicalResourceFixture ::
    (CanonicalPlanSnapshot -> [(Text, ByteString.ByteString)] -> IO result) ->
    IO result
withCanonicalResourceFixture use =
    Fixture.withFixtureProjectPlan resourcePlan $ \plan -> do
        records <- resourceRecordsOfSize 1 plan
        use (Fixture.canonicalSnapshotFromProjectPlan plan) records

-- | The canonical snapshot and every owned resource record of an arbitrary plan, one per reverse-managed frame step.
withCanonicalResourceFixtureFor ::
    StepPlan ->
    (CanonicalPlanSnapshot -> [(Text, ByteString.ByteString)] -> IO result) ->
    IO result
withCanonicalResourceFixtureFor planSteps use =
    Fixture.withFixtureProjectPlan planSteps $ \plan -> do
        records <- resourceRecords plan
        use (Fixture.canonicalSnapshotFromProjectPlan plan) records

withCanonicalReleasedResourceFixture ::
    (CanonicalPlanSnapshot -> [(Text, ByteString.ByteString)] -> IO result) ->
    IO result
withCanonicalReleasedResourceFixture use =
    withCanonicalResourceFixture $ \snapshot records ->
        use snapshot [(key, replaceFrame 10 "released" bytes) | (key, bytes) <- records]

withSetSession ::
    ProtectedStore ->
    (forall session. ProtectedSession session -> IO (Either ModeError result)) ->
    IO (Either ModeError result)
withSetSession store action = do
    withProtectedValue store action

withProtectedValue ::
    ProtectedStore ->
    (forall session. ProtectedSession session -> IO result) ->
    IO result
withProtectedValue store action = do
    entered <- withProtectedEntry store (fmap Right . action)
    pure $ case entered of
        Left failure -> error (show failure)
        Right result -> result

rehydratedDispositions :: IO (Either ModeError (Int, Int))
rehydratedDispositions =
    withSetFixture twoResourcePlan $ \store root plan verified bound -> do
        records <- resourceRecordsOfSize 2 plan
        case records of
            [(providerKey, provider), (clusterKey, cluster)] -> do
                let releasedCluster = replaceFrame 10 "released" cluster
                    epoch = projectModeLeaseEpoch (productionRootModeLease root)
                writeRecord store providerKey provider
                writeRecord store clusterKey releasedCluster
                prepared <- withSetSession store $ \session ->
                    withFixtureRehydratedResourceSet session epoch verified bound $ \_ rehydrated ->
                        snd $
                            foldRehydratedResourceSet
                                rehydrated
                                ([], 0)
                                ( \(owned, released) handle receipt ->
                                    (recordFixtureRecoveredResourceReleased store epoch handle receipt : owned, released)
                                )
                                (\(owned, released) _tombstone -> (owned, released + 1))
                case prepared of
                    Left failure -> pure (Left failure)
                    Right (owned, released) -> do
                        mapM_ (\release -> release >>= (@?= Right ())) owned
                        readRecord store providerKey >>= (@?= replaceFrame 10 "released" provider)
                        readRecord store clusterKey >>= (@?= releasedCluster)
                        pure (Right (length owned, released))
            _ -> assertFailure "expected one provider and one cluster member"

staleStoreRehydration :: IO (Either ModeError Bool)
staleStoreRehydration =
    withSetFixture resourcePlan $ \store _root plan verified bound -> do
        records <- resourceRecordsOfSize 1 plan
        mapM_ (uncurry (writeRecord store)) records
        withSystemTempDirectory "hostbootstrap-other-protected" $ \directory -> do
            other <- openProtectedStore (directory </> "store") >>= either (assertFailure . show) pure
            deferred <- withSetSession store $ \session ->
                withVerifiedResourceRecordSet session verified bound $ \set ->
                    Fixture.withFixtureInstalledProject $ \project ->
                        withProtectedValue other $ \otherSession -> do
                            rebound <- AuthorityFixture.withFreshBrokerEpochKernel otherSession project $ \epoch ->
                                Right <$> withRehydratedResourceSet otherSession epoch set (const ())
                            pure $ case rebound of
                                Right (Left (SessionRecordCorrupt "resource rehydration: resource rehydration store differs")) -> True
                                _ -> False
            case deferred of
                Left failure -> pure (Left failure)
                Right action -> Right <$> action

assertRehydrationMemberRefusal ::
    Bool -> Text -> (ProtectedStore -> Text -> ByteString.ByteString -> IO ()) -> IO ()
assertRehydrationMemberRefusal otherReleased reason change = do
    tested <- withSetFixture twoResourcePlan $ \store root plan verified bound -> do
        records <- resourceRecordsOfSize 2 plan
        case records of
            [provider, (key, cluster)] -> do
                uncurry (writeRecord store) provider
                writeRecord store key (if otherReleased then replaceFrame 10 "released" cluster else cluster)
            _ -> assertFailure "expected the provider and cluster records"
        exact <- withSetSession store $ \session ->
            withVerifiedResourceRecordSet session verified bound id
        case exact of
            Left failure -> pure (Left failure)
            Right set -> do
                case records of
                    [(providerKey, provider), _] -> change store providerKey provider
                    _ -> assertFailure "expected the provider and cluster records"
                opened <- newIORef (0 :: Int)
                let consume resources =
                        snd $
                            foldRehydratedResourceSet
                                resources
                                (pure ())
                                (\prior _ _ -> prior >> modifyIORef' opened (+ 1))
                                (\prior _ -> prior >> modifyIORef' opened (+ 1))
                rebound <- withProtectedValue store $ \session ->
                    withRehydratedResourceSet session (projectModeLeaseEpoch (productionRootModeLease root)) set consume
                case rebound of
                    Left (SessionRecordCorrupt message) ->
                        message @?= "resource rehydration: resource host/core:deploy-vm " <> reason
                    Left failure -> assertFailure ("unexpected rehydration refusal: " <> show failure)
                    Right consumeMembers -> consumeMembers >> assertFailure "a stale resource set exposed rebound authority"
                readIORef opened >>= (@?= 0)
                pure (Right ())
    tested @?= Right ()

assertSupersededRehydration :: IO ()
assertSupersededRehydration = do
    observed <- withSetFixture resourcePlan $ \store root plan verified bound -> do
        records <- resourceRecordsOfSize 1 plan
        mapM_ (uncurry (writeRecord store)) records
        Fixture.withFixtureInstalledProject $ \project -> withSetSession store $ \session -> do
            allocated <- AuthorityFixture.withFreshBrokerEpochKernel session project $ \_ -> pure (Right ())
            either (assertFailure . show) pure allocated
            withFixtureRehydratedResourceSet session (projectModeLeaseEpoch (productionRootModeLease root)) verified bound (\_ _ -> ())
    case observed of
        Left (ModeSessionFailure (SessionRecordCorrupt message)) ->
            assertBool (Text.unpack message) ("does not match the allocated counter" `Text.isInfixOf` message)
        _ -> assertFailure ("expected a superseded broker refusal, got " <> show observed)

withFixtureRehydratedResourceSet ::
    ProtectedSession session ->
    BrokerEpoch brokerGeneration ->
    VerifiedPlanSnapshot scope specDigest planDigest ->
    BoundPlanSnapshot scope specDigest planDigest planId ->
    (Text -> RehydratedResourceSet scope planId brokerGeneration -> result) ->
    IO (Either ModeError result)
withFixtureRehydratedResourceSet session epoch snapshot bound use = do
    prepared <- withVerifiedResourceRecordSet session snapshot bound $ \set ->
        withRehydratedResourceSet session epoch set (use (recordSetDigest set))
    case prepared of
        Left failure -> pure (Left failure)
        Right action -> fmap (either (Left . ModeSessionFailure) Right) action

withSetFixture ::
    StepPlan ->
    ( forall projectId brokerGeneration specDigest planId configId planDigest.
      ProtectedStore ->
      ProductionRoot projectId brokerGeneration VerbUp ->
      ProjectPlan (Production projectId) specDigest planId configId Fixture.ProjectConfig ->
      VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
      BoundPlanSnapshot (Production projectId) specDigest planDigest planId ->
      IO (Either ModeError result)
    ) ->
    IO (Either ModeError result)
withSetFixture planSteps use =
    Fixture.withFixtureProjectPlanRoot planSteps $ \store _project root plan -> do
        opened <-
            withPersistedPlanSnapshot
                (productionRootAuthority root)
                (productionRootUnboundLease root)
                plan
                (\verified bound _binding _lease _recovery -> use store root plan verified bound)
        pure $ case opened of
            Left failure -> error (show failure)
            Right result -> result

resourceRecords ::
    ProjectPlan scope specDigest planId configId cfg ->
    IO [(Text, ByteString.ByteString)]
resourceRecords projectPlan = do
    members <-
        either (assertFailure . show) pure $
            Plan.canonicalPlanResourceMembersKernel (Fixture.canonicalSnapshotFromProjectPlan projectPlan)
    let declared = map snd members
        ordered = filter (`elem` declared) ["core:deploy-vm", "core:deploy-kind"]
    length ordered @?= length members
    traverse renderNamed ordered
  where
    renderNamed wanted = do
        operation <- findOperation wanted
        let render kind =
                either (assertFailure . show) id $
                    withPlannedResourceOfKind projectPlan kind operation (renderOne projectPlan wanted)
        case wanted of
            "core:deploy-vm" -> render ProviderResourceKind
            _ -> render ClusterResourceKind
    findOperation wanted =
        case [plannedStepOperationKey node | node <- NonEmpty.toList (forward projectPlan), Text.pack (operationKeyText (plannedStepOperationKey node)) == wanted] of
            [found] -> pure found
            _ -> assertFailure ("expected exactly one planned operation " <> Text.unpack wanted)
    renderOne plan operation planned = do
        bytes <- either (assertFailure . show) pure $ renderResourceRecordBundle plan planned 7 operation 3 "running" "adapter-v1" True
        keyText <- resourceKey (stablePlanSnapshotDigest (renderSnapshot plan)) (plannedResourceFrame planned) (plannedResourceKey planned)
        pure (keyText, bytes)

resourceRecordsOfSize :: Int -> ProjectPlan scope specDigest planId configId cfg -> IO [(Text, ByteString.ByteString)]
resourceRecordsOfSize expected plan = do
    records <- resourceRecords plan
    length records @?= expected
    pure records

writeRecord :: ProtectedStore -> Text -> ByteString.ByteString -> IO ()
writeRecord store rawKey bytes = do
    key <- either (assertFailure . show) pure (mkRecordKey rawKey)
    written <- withProtectedEntry store $ \session -> compareAndSwapProtectedRecord session key ExpectAbsent bytes
    either (assertFailure . show) (const (pure ())) written

resourceKey :: Text -> Text -> Text -> IO Text
resourceKey plan frame resource =
    either (assertFailure . show) pure (resourceRecordKey plan frame resource)

record :: ProjectPlan scope specDigest planId configId cfg -> PlannedResource scope planId id resource frame -> Bool -> IO ByteString.ByteString
record plan planned owned =
    either (assertFailure . show) pure $
        renderResourceRecordBundle plan planned 7 "core:deploy-kind" 3 "running" "adapter-v1" owned

verify :: ProjectPlan scope specDigest planId configId cfg -> PlannedResource scope planId id resource frame -> ByteString.ByteString -> Either ReconcileError (VerifiedResourceRecordBundle scope planId id resource)
verify plan planned =
    verifyResourceRecordBundle plan planned 7 "core:deploy-kind" 3 "running" "adapter-v1"

disposition :: VerifiedResourceRecordBundle scope planId id resource -> Text
disposition bundle =
    withVerifiedResourceRecordBundle
        bundle
        (\receipt -> "owned:" <> ownershipReceiptOperationKey receipt)
        (\_ _ _ _ phase adapter _ -> "released:" <> phase <> ":" <> adapter)

assertRefused :: ProjectPlan scope specDigest planId configId cfg -> PlannedResource scope planId id resource frame -> ByteString.ByteString -> IO ()
assertRefused plan planned raw =
    case verify plan planned raw of
        Left _ -> pure ()
        Right _ -> assertFailure "a substituted resource record was accepted"

withRecoveryFixture ::
    ( forall projectId specDigest planDigest planId brokerGeneration.
      VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
      RehydratedResourceSet (Production projectId) planId brokerGeneration ->
      IO result
    ) ->
    IO result
withRecoveryFixture use =
    withRecoveryFixtureFor resourcePlan use

withRecoveryFixtureFor ::
    StepPlan ->
    ( forall projectId specDigest planDigest planId brokerGeneration.
      VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
      RehydratedResourceSet (Production projectId) planId brokerGeneration ->
      IO result
    ) ->
    IO result
withRecoveryFixtureFor planSteps use =
    withRecoveryFixtureDisposition False planSteps use

withReleasedRecoveryFixture ::
    ( forall projectId specDigest planDigest planId brokerGeneration.
      VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
      RehydratedResourceSet (Production projectId) planId brokerGeneration ->
      IO result
    ) ->
    IO result
withReleasedRecoveryFixture =
    withRecoveryFixtureDisposition True resourcePlan

withReleasedRecoveryFixtureFor ::
    StepPlan ->
    ( forall projectId specDigest planDigest planId brokerGeneration.
      VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
      RehydratedResourceSet (Production projectId) planId brokerGeneration ->
      IO result
    ) ->
    IO result
withReleasedRecoveryFixtureFor = withRecoveryFixtureDisposition True

withRecoveryFixtureDisposition ::
    Bool ->
    StepPlan ->
    ( forall projectId specDigest planDigest planId brokerGeneration.
      VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
      RehydratedResourceSet (Production projectId) planId brokerGeneration ->
      IO result
    ) ->
    IO result
withRecoveryFixtureDisposition released planSteps use =
    do
        opened <- withSetFixture planSteps $ \store root plan verified bound -> do
            records <- resourceRecords plan
            let durableRecords =
                    if released
                        then [(key, replaceFrame 10 "released" bytes) | (key, bytes) <- records]
                        else records
            mapM_ (uncurry (writeRecord store)) durableRecords
            withSetSession store $ \session ->
                withFixtureRehydratedResourceSet session (projectModeLeaseEpoch (productionRootModeLease root)) verified bound (const (use verified))
        either (error . show) id opened

withRecoveryRootFixtureFor ::
    StepPlan ->
    ( forall projectId brokerGeneration specDigest planDigest planId.
      ProtectedStore ->
      InstalledProjectIdentity projectId ->
      ProductionRoot projectId brokerGeneration VerbUp ->
      VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
      RehydratedResourceSet (Production projectId) planId brokerGeneration ->
      IO result
    ) ->
    IO result
withRecoveryRootFixtureFor planSteps use =
    Fixture.withFixtureProjectPlanRoot planSteps $ \store project root plan -> do
        opened <-
            withPersistedPlanSnapshot
                (productionRootAuthority root)
                (productionRootUnboundLease root)
                plan
                ( \verified bound _binding _lease _recovery -> do
                    records <- resourceRecords plan
                    mapM_ (uncurry (writeRecord store)) records
                    deferred <- withSetSession store $ \session ->
                        withFixtureRehydratedResourceSet session (projectModeLeaseEpoch (productionRootModeLease root)) verified bound (const (use store project root verified))
                    case deferred of
                        Left failure -> error (show failure)
                        Right action -> action
                )
        either (error . show) pure opened

{- | Admit the fixture's persisted snapshot under a real Destroy root so the
recovery wire can be signed for that invocation and its broker generation.
-}
withRecoveryDestroyRootFixtureFor ::
    StepPlan ->
    ( forall projectId brokerGeneration specDigest planDigest planId.
      ProtectedStore ->
      InstalledProjectIdentity projectId ->
      ProductionRoot projectId brokerGeneration VerbDestroy ->
      VerifiedPlanSnapshot (Production projectId) specDigest planDigest ->
      Text ->
      RehydratedResourceSet (Production projectId) planId brokerGeneration ->
      IO result
    ) ->
    IO result
withRecoveryDestroyRootFixtureFor planSteps use =
    Fixture.withFixtureProjectPlanRootFor ProjectDestroy planSteps $ \store project root plan -> do
        let unbound = productionRootUnboundLease root
            epoch = projectModeLeaseEpoch (productionRootModeLease root)
        persistCanonicalPlanSnapshot unbound 1 (Fixture.canonicalSnapshotFromProjectPlan plan)
            >>= either (assertFailure . show) pure
        opened <- withFreshBoundPlanSnapshot unbound plan $ \verified bound _binding -> do
            records <- resourceRecords plan
            mapM_ (uncurry (writeRecord store)) records
            deferred <- withSetSession store $ \session ->
                withFixtureRehydratedResourceSet session epoch verified bound (use store project root verified)
            either (assertFailure . show) id deferred
        either (assertFailure . show) pure opened

withResource ::
    ( forall projectId specDigest planId configId resourceId frame.
      ProjectPlan (Production projectId) specDigest planId configId Fixture.ProjectConfig ->
      PlannedResource (Production projectId) planId resourceId ClusterResource frame ->
      IO result
    ) ->
    IO result
withResource use =
    Fixture.withFixtureProjectPlan resourcePlan $ \projectPlan ->
        case NonEmpty.toList (forward projectPlan) of
            [node] ->
                either (assertFailure . show) id $
                    withPlannedResourceOfKind
                        projectPlan
                        ClusterResourceKind
                        (plannedStepOperationKey node)
                        (use projectPlan)
            _ -> assertFailure "resource fixture is not a singleton plan"

resourcePlan :: StepPlan
resourcePlan =
    either (error . show) id $
        mkStepPlan [deployKindStep "cluster" (StepFrame "host" "Host") (const (pure StepChanged))]

emptyResourcePlan :: String -> StepPlan
emptyResourcePlan label =
    either (error . show) id $
        mkStepPlan [projectStep (either error id (projectStepId "empty")) PreserveOnReverse label (StepFrame "host" "Host") (const (pure StepChanged))]

twoResourcePlan :: StepPlan
twoResourcePlan =
    either (error . show) id $
        mkStepPlan
            [ deployVMStep "provider" (StepFrame "host" "Host") (const (pure StepChanged))
            , deployKindStep "cluster" (StepFrame "host" "Host") (const (pure StepChanged))
            ]

replaceFrame :: Int -> ByteString.ByteString -> ByteString.ByteString -> ByteString.ByteString
replaceFrame index replacement raw =
    ByteString.concat . map frameWire $
        take index fields <> [replacement] <> drop (index + 1) fields
  where
    fields = either (error . Text.unpack) id (allFrames raw)

allFrames :: ByteString.ByteString -> Either Text [ByteString.ByteString]
allFrames raw
    | ByteString.null raw = Right []
    | otherwise = do
        (field, trailing) <- takeFrame raw
        (field :) <$> allFrames trailing

takeFrame :: ByteString.ByteString -> Either Text (ByteString.ByteString, ByteString.ByteString)
takeFrame raw
    | ByteString.length raw < 8 = Left "truncated"
    | size > fromIntegral (ByteString.length body) = Left "truncated"
    | otherwise = Right (ByteString.splitAt (fromIntegral size) body)
  where
    (prefix, body) = ByteString.splitAt 8 raw
    size = ByteString.foldl' (\value byte -> shiftL value 8 .|. fromIntegral byte) 0 prefix :: Word64

frameWire :: ByteString.ByteString -> ByteString.ByteString
frameWire bytes = ByteString.pack (word64BigEndian (fromIntegral (ByteString.length bytes))) <> bytes

word64BigEndian :: Word64 -> [Word8]
word64BigEndian value = [fromIntegral (shiftR value shift) | shift <- [56, 48 .. 0]]

-- | Turn a fixture's successful release into the same proof the sweep would publish.
recordFixtureRecoveredResourceReleased ::
    ProtectedStore ->
    BrokerEpoch brokerGeneration ->
    RehydratedResourceHandle scope planId id brokerGeneration ->
    RehydratedOwnershipReceipt scope planId id brokerGeneration ->
    IO (Either ModeError ())
recordFixtureRecoveredResourceReleased store epoch handle receipt =
    case do
        (_, _, expected) <- recoveredOwnedReleaseTransitionKernel handle receipt
        verifyRecoveredForestReleaseKernel epoch handle receipt expected of
        Left failure -> pure (Left (ModeMalformedRecord failure))
        Right proof -> recordRecoveredResourceReleased store proof
