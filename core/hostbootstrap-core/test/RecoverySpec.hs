{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}

module RecoverySpec (tests) where

import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Builder as Builder
import qualified Data.ByteString.Lazy as LazyByteString
import Data.IORef (modifyIORef', newIORef, readIORef)
import qualified Data.Text
import qualified Data.Text as Text
import HostBootstrap.Handoff (
    HandoffError (HandoffBindingMismatch),
    productionHandoffScope,
    projectSigningKeyFromBytes,
    renderRecoveryProjectionBinding,
    withRootBroker,
 )
import HostBootstrap.Lifecycle.Mode (
    ModeError (ModeMalformedRecord, ModeOwnershipUnresolved, ModeSnapshotMismatch, ModeSnapshotMissing),
    RecoveredProjectFrame,
    decodeRecoveryAdapterWire,
    driveRecoveredForest,
    foldRecoveredFrameResources,
    isRecoveryAdapterWire,
    planSnapshotCanonicalBytes,
    planSnapshotConfigDigest,
    planSnapshotPlanDigest,
    productionRootAuthority,
    recordRecoveredResourceReleased,
    recoveredForestFrameOrder,
    recoveredForestOwnedCount,
    recoveredForestPlanDigest,
    recoveredForestReleasedCount,
    recoveredFrameAdapter,
    recoveredFrameName,
    recoveredFrameParent,
    withMigratedRecoveredProjectFrames,
    withRecoveredChildProjectionBinding,
    withRecoveredProjectFrames,
 )
import HostBootstrap.Lift (localContext)
import HostBootstrap.Protected (
    Expectation (ExpectVersion),
    ProtectedRecord (protectedRecordBytes, protectedRecordVersion),
    ProtectedStore,
    compareAndDeleteProtectedRecord,
    compareAndSwapProtectedRecord,
    listProtectedRecords,
    readProtectedRecord,
    recordKeyText,
    withProtectedEntry,
 )
import HostBootstrap.Step (
    ReversePolicy (PreserveOnReverse),
    StepFrame (StepFrame),
    StepObservation (StepChanged),
    StepPlan,
    buildImageStep,
    copySourceStep,
    deployKindStep,
    deployVMStep,
    descendsVia,
    mkStepPlan,
    mkStepReverseAdapterRevision,
    projectStep,
    projectStepId,
    reverseAdapterAt,
 )
import ResourceRecordSpec (replaceFrame, replaceSnapshotField, withAlteredSnapshot, withRecoveryFixture, withRecoveryFixtureFor, withRecoveryRootFixtureFor, withReleasedRecoveryFixture, withReleasedRecoveryFixtureFor, wrongRecoveryMembership)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))
import qualified TestLifecyclePlan
import Unsafe.Coerce (unsafeCoerce)

tests :: TestTree
tests =
    testGroup
        "RecoverySpec"
        [ testCase "the canonical snapshot and complete set recover the root frame" $
            withRecoveryFixture $ \snapshot resources ->
                case withRecoveredProjectFrames snapshot resources collect [] of
                    Left failure -> assertFailure (show failure)
                    Right frames -> frames @?= [("host", Nothing, Just ("core-managed", 1), 1, 0)]
        , testCase "nested frames and their exact resources are recovered without config" $
            withRecoveryFixtureFor nestedPlan $ \snapshot resources ->
                case withRecoveredProjectFrames snapshot resources collect [] of
                    Left failure -> assertFailure (show failure)
                    Right frames ->
                        reverse frames
                            @?= [ ("host", Nothing, Just ("project-managed", 1), 1, 0)
                                , ("vm", Just "host", Just ("core-managed", 1), 1, 0)
                                ]
        , testCase "the durable descent targets recover the exact parent edge" $
            withAlteredSnapshot nestedPlan Just (\_ canonical _ -> pure (Right (TestLifecyclePlan.canonicalPlanRecoveryEdgesKernel canonical)))
                >>= either (assertFailure . show) (@?= Right [("host", "vm")])
        , testCase "a descent into the root frame refuses as cyclic" $
            alteredEdges "host" >>= assertEdgeRefusal "cyclic"
        , testCase "a descent into an undeclared frame refuses" $
            alteredEdges "ghost" >>= assertEdgeRefusal "undeclared frame"
        , testCase "two child frames of one host both recover the host as their parent, whatever the step order" $
            alteredEdgesOf siblingPlan siblingSnapshot
                >>= either (assertFailure . show) (@?= [("host", "vmx"), ("host", "ctr")])
        , testCase "a frame with two parents refuses as conflicting" $
            alteredEdgesOf linearThreeFramePlan (replaceSnapshotField "destination" "vmx" "ctr")
                >>= assertEdgeRefusal "conflicting parents"
        , testCase "a historical version-10 snapshot recovers as the linear topology" $
            alteredEdgesOf nestedPlan versionTenSnapshot
                >>= either (assertFailure . show) (@?= [("host", "vm")])
        , testCase "a rehydrated resource set from another plan refuses" $
            withRecoveryFixture $ \_ resources ->
                withRecoveryFixtureFor nestedPlan $ \foreignSnapshot _ ->
                    assertMalformed "belongs to another plan" $
                        withRecoveredProjectFrames foreignSnapshot (unsafeCoerce resources) collect []
        , testCase "migrated frames require identical canonical resource membership" $
            withRecoveryFixture $ \snapshot resources ->
                withRecoveryFixtureFor nestedPlan $ \candidate _ ->
                    assertMalformed "different resource membership" $
                        withMigratedRecoveredProjectFrames (unsafeCoerce candidate) snapshot resources collect []
        , testCase "a resource set with wrong membership refuses" $
            wrongRecoveryMembership >>= \result -> case result of
                Left _ -> pure ()
                Right _ -> assertFailure "foreign recovery membership was admitted"
        , testCase "released resources expose only tombstones" $
            withReleasedRecoveryFixture $ \snapshot resources ->
                case withRecoveredProjectFrames snapshot resources collect [] of
                    Left failure -> assertFailure (show failure)
                    Right frames -> frames @?= [("host", Nothing, Just ("core-managed", 1), 0, 1)]
        , testCase "an adapter revision outside the closed table refuses" $
            withRecoveryFixtureFor unknownAdapterPlan $ \snapshot resources ->
                assertMalformed "closed table" (withRecoveredProjectFrames snapshot resources collect [])
        , testCase "a structurally corrupted canonical reverse adapter refuses" $
            withRecoveryFixtureFor mixedAdapterPlan $ \_ resources -> do
                outcome <-
                    withAlteredSnapshot
                        mixedAdapterPlan
                        (replaceSnapshotField "reverse-adapter" "core-managed" "fake-managed")
                        $ \_ _ corrupted ->
                            pure (withRecoveredProjectFrames corrupted (unsafeCoerce resources) collect [])
                assertMalformed "reverse adapter" outcome
        , testCase "a mixed frame drives each resource with its own operation's reverse adapter" $
            withRecoveryFixtureFor mixedAdapterPlan $ \snapshot resources -> do
                observed <- newIORef []
                outcome <- driveRecoveredForest snapshot resources $ \frame adapter revision _handle _receipt -> do
                    modifyIORef' observed (<> [(frame, adapter, revision)])
                    pure (Right ())
                case outcome of
                    Left failure -> assertFailure (show failure)
                    Right settled -> recoveredForestOwnedCount settled @?= 2
                readIORef observed >>= (@?= [("host", "core-managed", 1), ("host", "project-managed", 1)])
        , testCase "the root derives the exact nested recovery projection and set-bound adapter wire" $
            withRecoveryRootFixtureFor nestedPlan $ \store project root snapshot resources -> do
                signing <- either (assertFailure . show) pure (projectSigningKeyFromBytes (ByteString.replicate 32 73))
                brokered <- withRootBroker (productionHandoffScope project) store signing (productionRootAuthority root) $ \broker ->
                    case withRecoveredProjectFrames snapshot resources (\frame frames -> SomeRecoveredFrame frame : frames) [] of
                        Left failure -> assertFailure (show failure)
                        Right [SomeRecoveredFrame child, SomeRecoveredFrame parent] -> do
                            case withRecoveredChildProjectionBinding broker parent child (\wire binding -> (wire, renderRecoveryProjectionBinding binding)) of
                                Left failure -> assertFailure (show failure)
                                Right (wire, bindingBytes) -> do
                                    ByteString.null wire @?= False
                                    ByteString.null bindingBytes @?= False
                            case withRecoveredChildProjectionBinding broker child parent (\_ _ -> ()) of
                                Left _ -> pure ()
                                Right _ -> assertFailure "the reversed recovered edge was admitted"
                        Right _ -> assertFailure "the nested recovery fixture did not yield exactly two frames"
                either (assertFailure . show) pure brokered
        , testCase "the root's recovered-frame adapter wire decodes to the child frame, adapter, and revision" $
            withRecoveryRootFixtureFor nestedPlan $ \store project root snapshot resources -> do
                signing <- either (assertFailure . show) pure (projectSigningKeyFromBytes (ByteString.replicate 32 73))
                brokered <- withRootBroker (productionHandoffScope project) store signing (productionRootAuthority root) $ \broker ->
                    case withRecoveredProjectFrames snapshot resources (\frame frames -> SomeRecoveredFrame frame : frames) [] of
                        Right [SomeRecoveredFrame child, SomeRecoveredFrame parent] ->
                            case withRecoveredChildProjectionBinding broker parent child (\wire _ -> pure wire) of
                                Right action -> action
                                Left failure -> assertFailure (show failure)
                        _ -> assertFailure "the nested recovery fixture did not yield exactly two frames"
                wire <- either (assertFailure . show) pure brokered
                assertBool "the wire lost its tag" (isRecoveryAdapterWire wire)
                case decodeRecoveryAdapterWire wire of
                    Left reason -> assertFailure (Data.Text.unpack reason)
                    Right (digest, frame, kind, revision) -> do
                        assertBool "the set digest is empty" (not (Data.Text.null digest))
                        (frame, kind, revision) @?= ("vm", "core-managed", 1)
                decodeRecoveryAdapterWire (ByteString.take (ByteString.length wire - 1) wire) @?= Left "the recovery adapter wire is truncated"
                assertBool "trailing bytes were admitted" (either (const True) (const False) (decodeRecoveryAdapterWire (wire <> "x")))
                assertBool "an unrelated adapter was misclassified" (not (isRecoveryAdapterWire "core-managed"))
        , testCase "frames over different complete sets refuse to form a recovery edge" $
            withRecoveryRootFixtureFor nestedPlan $ \store project root snapshot resources ->
                withReleasedRecoveryFixtureFor nestedPlan $ \otherSnapshot otherResources -> do
                    signing <- either (assertFailure . show) pure (projectSigningKeyFromBytes (ByteString.replicate 32 73))
                    brokered <- withRootBroker (productionHandoffScope project) store signing (productionRootAuthority root) $ \broker ->
                        case ( withRecoveredProjectFrames snapshot resources (\frame frames -> SomeRecoveredFrame frame : frames) []
                             , withRecoveredProjectFrames otherSnapshot otherResources (\frame frames -> SomeRecoveredFrame frame : frames) []
                             ) of
                            (Right [_, SomeRecoveredFrame parent], Right [SomeRecoveredFrame child, _]) ->
                                case withRecoveredChildProjectionBinding broker parent (unsafeCoerce child) (\_ _ -> ()) of
                                    Left (HandoffBindingMismatch reason) ->
                                        assertBool (show reason) (Data.Text.isInfixOf "do not retain the same complete resource set" reason)
                                    Left failure -> assertFailure (show failure)
                                    Right _ -> assertFailure "frames over different sets formed an edge"
                            _ -> assertFailure "the recovery fixtures did not yield two frames each"
                    either (assertFailure . show) pure brokered
        , testCase "the recovered forest drives owned resources child-first" $
            withRecoveryFixtureFor nestedPlan $ \snapshot resources -> do
                observed <- newIORef []
                outcome <- driveRecoveredForest snapshot resources $ \frame _adapter _revision _handle _receipt -> do
                    modifyIORef' observed (<> [frame])
                    pure (Right ())
                case outcome of
                    Left failure -> assertFailure (show failure)
                    Right settled -> do
                        recoveredForestFrameOrder settled @?= ["vm", "host"]
                        recoveredForestOwnedCount settled @?= 2
                        recoveredForestReleasedCount settled @?= 0
                readIORef observed >>= (@?= ["vm", "host"])
        , testCase "released recovered resources settle without a backend call" $
            withReleasedRecoveryFixtureFor nestedPlan $ \snapshot resources -> do
                calls <- newIORef (0 :: Int)
                outcome <- driveRecoveredForest snapshot resources $ \_ _ _ _ _ -> do
                    modifyIORef' calls (+ 1)
                    pure (Right ())
                case outcome of
                    Left failure -> assertFailure (show failure)
                    Right settled -> do
                        recoveredForestOwnedCount settled @?= 0
                        recoveredForestReleasedCount settled @?= 2
                readIORef calls >>= (@?= 0)
        , testCase "a recovered backend refusal stops before its parent" $
            withRecoveryFixtureFor nestedPlan $ \snapshot resources -> do
                observed <- newIORef []
                outcome <- driveRecoveredForest snapshot resources $ \frame _ _ _ _ -> do
                    modifyIORef' observed (<> [frame])
                    pure (Left "seeded child refusal")
                case outcome of
                    Left (ModeOwnershipUnresolved _ reason) -> reason @?= "seeded child refusal"
                    Left failure -> assertFailure ("expected an unresolved ownership refusal, received " <> show failure)
                    Right _ -> assertFailure "a failed recovered child settled the forest"
                readIORef observed >>= (@?= ["vm"])
        , testCase "driving a foreign-plan rehydrated set refuses before any callback" $
            withRecoveryFixture $ \_ resources ->
                withRecoveryFixtureFor nestedPlan $ \foreignSnapshot _ -> do
                    calls <- newIORef (0 :: Int)
                    outcome <- driveRecoveredForest foreignSnapshot (unsafeCoerce resources) $ \_ _ _ _ _ -> do
                        modifyIORef' calls (+ 1)
                        pure (Right ())
                    assertUnresolved "belongs to another plan" outcome
                    readIORef calls >>= (@?= 0)
        , testCase "driving an adapter outside the closed table refuses before any callback" $
            withRecoveryFixtureFor unknownAdapterPlan $ \snapshot resources -> do
                calls <- newIORef (0 :: Int)
                outcome <- driveRecoveredForest snapshot resources $ \_ _ _ _ _ -> do
                    modifyIORef' calls (+ 1)
                    pure (Right ())
                assertUnresolved "closed table" outcome
                readIORef calls >>= (@?= 0)
        , testCase "successful recovered release records converge before parent settlement" $
            withRecoveryRootFixtureFor nestedPlan $ \store _project _root snapshot resources -> do
                releasedBefore <- releasedRecordCount store
                releasedBefore @?= 0
                counts <- newIORef []
                outcome <- driveRecoveredForest snapshot resources $ \_ _ _ handle receipt -> do
                    first <- recordRecoveredResourceReleased store handle receipt
                    afterFirst <- releasedRecordCount store
                    second <- recordRecoveredResourceReleased store handle receipt
                    afterSecond <- releasedRecordCount store
                    modifyIORef' counts (<> [(afterFirst, afterSecond)])
                    pure $ case (first, second) of
                        (Right (), Right ()) -> Right ()
                        (Left failure, _) -> Left (showText failure)
                        (_, Left failure) -> Left (showText failure)
                case outcome of
                    Left failure -> assertFailure (show failure)
                    Right settled -> do
                        recoveredForestOwnedCount settled @?= 2
                        recoveredForestPlanDigest settled @?= planSnapshotPlanDigest snapshot
                -- Each member's first record already holds its released bytes, so the second call is an idempotent retry.
                readIORef counts >>= (@?= [(1, 1), (2, 2)])
                releasedRecordCount store >>= (@?= 2)
        , testCase "a recorded release refuses a record rewritten to a higher generation" $
            withRecoveryRootFixtureFor nestedPlan $ \store _project _root snapshot resources -> do
                outcome <- driveRecoveredForest snapshot resources $ \_ _ _ handle receipt -> do
                    before <- resourceRecordImage store
                    rewriteResourceRecords store (replaceFrame 5 "99")
                    altered <- resourceRecordImage store
                    refused <- recordRecoveredResourceReleased store handle receipt
                    after <- resourceRecordImage store
                    pure $ case refused of
                        Left (ModeSnapshotMismatch "owned recovery resource record" _)
                            | after == altered && altered /= before -> Left "refused-as-expected"
                        other -> Left ("UNEXPECTED " <> showText other)
                assertUnresolved "refused-as-expected" outcome
        , testCase "a recorded release refuses a record deleted first" $
            withRecoveryRootFixtureFor nestedPlan $ \store _project _root snapshot resources -> do
                outcome <- driveRecoveredForest snapshot resources $ \_ _ _ handle receipt -> do
                    deleteResourceRecords store
                    refused <- recordRecoveredResourceReleased store handle receipt
                    pure $ case refused of
                        Left (ModeSnapshotMissing _) -> Left "refused-as-expected"
                        other -> Left ("UNEXPECTED " <> showText other)
                assertUnresolved "refused-as-expected" outcome
        ]
  where
    collect frame frames =
        let (owned, released) =
                foldRecoveredFrameResources
                    frame
                    (0 :: Int, 0 :: Int)
                    (\(o, r) _ _ -> (o + 1, r))
                    (\(o, r) _ -> (o, r + 1))
         in (recoveredFrameName frame, recoveredFrameParent frame, recoveredFrameAdapter frame, owned, released) : frames

data SomeRecoveredFrame scope planId brokerGeneration where
    SomeRecoveredFrame :: RecoveredProjectFrame scope planId brokerGeneration frame -> SomeRecoveredFrame scope planId brokerGeneration

showText :: (Show value) => value -> Data.Text.Text
showText = Data.Text.pack . show

nestedPlan :: StepPlan
nestedPlan =
    either (error . show) id $
        mkStepPlan
            [ descendsVia localContext (deployVMStep "provider" (StepFrame "host" "Host") (const (pure StepChanged)))
            , deployKindStep "cluster" (StepFrame "vm" "VM") (const (pure StepChanged))
            ]

unknownAdapterPlan :: StepPlan
unknownAdapterPlan =
    either (error . show) id $
        mkStepPlan
            [ reverseAdapterAt
                (either error id (mkStepReverseAdapterRevision 2))
                (deployKindStep "cluster" (StepFrame "host" "Host") (const (pure StepChanged)))
            ]

hostFrame, vmFrame, ctrFrame :: StepFrame
hostFrame = StepFrame "host" "Host"
vmFrame = StepFrame "vmx" "VM"
ctrFrame = StepFrame "ctr" "Container"

-- | Host, then a VM frame with two steps, the second descending into a container.
siblingPlan :: StepPlan
siblingPlan =
    either (error . show) id $
        mkStepPlan
            [ descendsVia localContext (deployVMStep "provider" hostFrame (const (pure StepChanged)))
            , copySourceStep "source" vmFrame (const (pure StepChanged))
            , descendsVia localContext (buildImageStep "image" vmFrame (const (pure StepChanged)))
            , deployKindStep "cluster" ctrFrame (const (pure StepChanged))
            ]

-- | The same shape with each frame descending once: host to VM to container.
linearThreeFramePlan :: StepPlan
linearThreeFramePlan =
    either (error . show) id $
        mkStepPlan
            [ descendsVia localContext (deployVMStep "provider" hostFrame (const (pure StepChanged)))
            , descendsVia localContext (buildImageStep "image" vmFrame (const (pure StepChanged)))
            , deployKindStep "cluster" ctrFrame (const (pure StepChanged))
            ]

-- | Move the VM frame's descending step into the host frame, so the host owns both children.
siblingSnapshot :: ByteString.ByteString -> Maybe ByteString.ByteString
siblingSnapshot bytes =
    replaceSnapshotField "id" "vmx" "zz" bytes
        >>= replaceSnapshotField "id" "vmx" "host"
        >>= replaceSnapshotField "id" "zz" "vmx"

word64Bytes :: Int -> ByteString.ByteString
word64Bytes = LazyByteString.toStrict . Builder.toLazyByteString . Builder.word64BE . fromIntegral

-- | Rewrite a version-11 snapshot as the historical version 10: bare lift contexts, no destinations.
versionTenSnapshot :: ByteString.ByteString -> Maybe ByteString.ByteString
versionTenSnapshot bytes =
    let (header, rest) = ByteString.breakSubstring (framed "root") bytes
        descent = framed "descent" <> word64Bytes 2 <> framed "destination" <> framed "vm" <> framed "lift"
        (before, after) = ByteString.breakSubstring descent rest
     in if ByteString.null rest || ByteString.null after
            then Nothing
            else Just (ByteString.take (ByteString.length header - 8) header <> word64Bytes 10 <> before <> ByteString.drop (ByteString.length descent) after)
  where
    framed :: Data.Text.Text -> ByteString.ByteString
    framed text = word64Bytes (ByteString.length encoded) <> encoded
      where
        encoded = ByteString.pack (map (fromIntegral . fromEnum) (Data.Text.unpack text))

alteredEdgesOf ::
    StepPlan ->
    (ByteString.ByteString -> Maybe ByteString.ByteString) ->
    IO (Either Data.Text.Text [(Data.Text.Text, Data.Text.Text)])
alteredEdgesOf plan change =
    withAlteredSnapshot
        plan
        change
        ( \_ canonical verified ->
            pure . Right $
                TestLifecyclePlan.admitPersistedCanonicalPlanSnapshotKernel
                    (TestLifecyclePlan.canonicalPlanSnapshotSpecDigest canonical)
                    (planSnapshotPlanDigest verified)
                    (planSnapshotConfigDigest verified)
                    (planSnapshotCanonicalBytes verified)
                    >>= TestLifecyclePlan.canonicalPlanRecoveryEdgesKernel
        )
        >>= either (assertFailure . show) pure

alteredEdges :: ByteString.ByteString -> IO (Either Data.Text.Text [(Data.Text.Text, Data.Text.Text)])
alteredEdges destination =
    withAlteredSnapshot
        nestedPlan
        (replaceSnapshotField "destination" "vm" destination)
        ( \_ canonical verified ->
            pure . Right $
                TestLifecyclePlan.admitPersistedCanonicalPlanSnapshotKernel
                    (TestLifecyclePlan.canonicalPlanSnapshotSpecDigest canonical)
                    (planSnapshotPlanDigest verified)
                    (planSnapshotConfigDigest verified)
                    (planSnapshotCanonicalBytes verified)
                    >>= TestLifecyclePlan.canonicalPlanRecoveryEdgesKernel
        )
        >>= either (assertFailure . show) pure

assertEdgeRefusal :: Data.Text.Text -> Either Data.Text.Text value -> IO ()
assertEdgeRefusal expected outcome = case outcome of
    Left reason -> assertBool (show reason) (Data.Text.isInfixOf expected reason)
    Right _ -> assertFailure "an invalid descent edge was admitted"

assertUnresolved :: Data.Text.Text -> Either ModeError value -> IO ()
assertUnresolved expected outcome =
    case outcome of
        Left (ModeOwnershipUnresolved _ reason) ->
            assertBool ("expected " <> show expected <> " in " <> show reason) (Data.Text.isInfixOf expected reason)
        Left failure -> assertFailure ("expected an unresolved ownership refusal, received " <> show failure)
        Right _ -> assertFailure "an invalid recovery drive was admitted"

assertMalformed :: Data.Text.Text -> Either ModeError value -> IO ()
assertMalformed expected outcome =
    case outcome of
        Left (ModeMalformedRecord reason) ->
            assertBool ("expected " <> show expected <> " in " <> show reason) (Data.Text.isInfixOf expected reason)
        Left failure -> assertFailure ("expected a malformed record, received " <> show failure)
        Right _ -> assertFailure "an invalid recovery frame was admitted"

mixedAdapterPlan :: StepPlan
mixedAdapterPlan =
    either (error . show) id $
        mkStepPlan
            [ projectStep
                (either error id (projectStepId "preserve"))
                PreserveOnReverse
                "Preserve"
                host
                (const (pure StepChanged))
            , deployVMStep "provider" host (const (pure StepChanged))
            , deployKindStep "cluster" host (const (pure StepChanged))
            ]
  where
    host = StepFrame "host" "Host"

-- | Every resource record of the store, by key, in key order.
resourceRecordImage :: ProtectedStore -> IO [(Text.Text, ByteString.ByteString)]
resourceRecordImage store = do
    observed <- withProtectedEntry store $ \session -> do
        keys <- either (error . show) id <$> listProtectedRecords session
        records <- mapM (\key -> (,) (recordKeyText key) . fmap protectedRecordBytes . either (error . show) id <$> readProtectedRecord session key) (filter (Text.isPrefixOf "resource." . recordKeyText) keys)
        pure (Right [(key, bytes) | (key, Just bytes) <- records])
    either (error . show) pure observed

-- | How many resource records already hold the released disposition.
releasedRecordCount :: ProtectedStore -> IO Int
releasedRecordCount store = length . filter (ByteString.isSuffixOf "released" . snd) <$> resourceRecordImage store

-- | Compare-and-swap every resource record to the rewritten bytes.
rewriteResourceRecords :: ProtectedStore -> (ByteString.ByteString -> ByteString.ByteString) -> IO ()
rewriteResourceRecords store rewrite = do
    outcome <- withProtectedEntry store $ \session -> do
        keys <- either (error . show) id <$> listProtectedRecords session
        mapM_
            ( \key -> do
                current <- either (error . show) id <$> readProtectedRecord session key
                case current of
                    Just record
                        | Text.isPrefixOf "resource." (recordKeyText key) ->
                            () <$ compareAndSwapProtectedRecord session key (ExpectVersion (protectedRecordVersion record)) (rewrite (protectedRecordBytes record))
                    _ -> pure ()
            )
            keys
        pure (Right ())
    either (error . show) pure outcome

-- | Delete every resource record.
deleteResourceRecords :: ProtectedStore -> IO ()
deleteResourceRecords store = do
    outcome <- withProtectedEntry store $ \session -> do
        keys <- either (error . show) id <$> listProtectedRecords session
        mapM_
            ( \key -> do
                current <- either (error . show) id <$> readProtectedRecord session key
                case current of
                    Just record
                        | Text.isPrefixOf "resource." (recordKeyText key) ->
                            () <$ compareAndDeleteProtectedRecord session key (ExpectVersion (protectedRecordVersion record))
                    _ -> pure ()
            )
            keys
        pure (Right ())
    either (error . show) pure outcome
