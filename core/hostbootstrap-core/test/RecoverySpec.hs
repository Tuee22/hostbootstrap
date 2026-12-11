{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}

module RecoverySpec (tests, withRecoveredDestroyBinding) where

import Control.Monad (forM, forM_)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Builder as Builder
import qualified Data.ByteString.Lazy as LazyByteString
import Data.IORef (modifyIORef', newIORef, readIORef)
import qualified Data.Text
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Expect (expectRight)
import HostBootstrap.Authority (InstalledProjectIdentity, VerbDestroy, rootAuthorityEpoch)
import HostBootstrap.Config.Vocab (Production)
import HostBootstrap.Digest (sha256Hex)
import HostBootstrap.Handoff (
    HandoffError (HandoffBindingMismatch, HandoffRecoverySignatureInvalid),
    RecoveryProjectionBinding,
    RootBroker,
    mkRecoveryProjectionBinding,
    productionHandoffScope,
    projectSigningKeyFromBytes,
    recoveryWireGrantFromSignature,
    recoveryWireGrantSignature,
    renderRecoveryProjectionBinding,
    rootBrokerVerificationKey,
    signRecoveryWireKernel,
    verifiedRecoveryWireBytes,
    withRecoveryProjectionBindingInput,
    withRootBroker,
    withVerifiedRecoveryWire,
 )
import qualified HostBootstrap.Handoff.Internal as HandoffInternal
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
import HostBootstrap.Lift (
    ConfigDelivery (ConfigDelivery),
    ContainerLift (..),
    ContainerPlacement (DirectHostContainer),
    emptyVMStack,
    inContainer,
    localContext,
    terminalContainer,
 )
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
    declaresEmptyChildFrame,
    deployKindStep,
    deployVMStep,
    descendsVia,
    mkStepPlan,
    mkStepReverseAdapterRevision,
    projectStep,
    projectStepId,
    reverseAdapterAt,
 )
import ResourceRecordSpec (allFrames, recordFixtureRecoveredResourceReleased, replaceFrame, replaceSnapshotField, withAlteredRecoveryFixture, withAlteredSnapshot, withRecoveryDestroyRootFixtureFor, withRecoveryFixture, withRecoveryFixtureFor, withRecoveryRootFixtureFor, withReleasedRecoveryFixture, withReleasedRecoveryFixtureFor, wrongRecoveryMembership)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))
import qualified TestLifecyclePlan
import TestRootedSession (RecoveredForestDriveKernel (RecoveredForestDriveKernel))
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
        , testCase "a declared empty child retains its canonical frame and parent edge" $ do
            let frame = StepFrame "empty" "Empty child"
                draft = declaresEmptyChildFrame frame $ descendsVia localContext $ deployVMStep "provider" hostFrame (const (pure StepChanged))
            plan <- expectRight (mkStepPlan [draft])
            result <- withAlteredSnapshot plan Just $ \_ canonical _ ->
                pure $
                    Right $
                        (TestLifecyclePlan.canonicalPlanRecoveryFramesKernel canonical, TestLifecyclePlan.canonicalPlanRecoveryEdgesKernel canonical)
            (frames, edges) <- expectRight result
            fmap (filter (\(name, _, _, _) -> name == "empty")) frames @?= Right [("empty", [], "preserve", 0)]
            edges @?= Right [("host", "empty")]
        , testCase "a retained container route requires exact placement and strips config delivery" $ do
            let container = ContainerLift "fixture/image" DirectHostContainer [] [] True (Just (ConfigDelivery "/project/config.dhall" "secret config"))
                plan =
                    either (error . show) id $
                        mkStepPlan
                            [ descendsVia (inContainer container emptyVMStack) (buildImageStep "image" hostFrame (const (pure StepChanged)))
                            , deployKindStep "cluster" ctrFrame (const (pure StepChanged))
                            ]
            result <- withAlteredSnapshot plan Just (\_ canonical _ -> pure (Right (TestLifecyclePlan.canonicalPlanRecoveryLiftRoutesKernel canonical)))
            [(parent, child, routeWire)] <- expectRight =<< expectRight result
            (parent, child) @?= ("host", "ctr")
            TestLifecyclePlan.decodeCanonicalRecoveryLiftKernel Nothing routeWire
                @?= Left "the recovered container lift has no exact retained placement"
            route <- expectRight (TestLifecyclePlan.decodeCanonicalRecoveryLiftKernel (Just DirectHostContainer) routeWire)
            terminalContainer route @?= Just container{clConfigDelivery = Nothing}
            assertBool "the recorded lift retained the raw config" (not ("secret config" `ByteString.isInfixOf` routeWire))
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
                outcome <- driveRecoveredForest RecoveredForestDriveKernel snapshot resources $ \frame adapter revision _handle _receipt -> do
                    modifyIORef' observed (<> [(frame, adapter, revision)])
                    pure (Right ())
                case outcome of
                    Left failure -> assertFailure (show failure)
                    Right settled -> do
                        recoveredForestOwnedCount settled @?= 2
                        recoveredForestPlanDigest settled @?= planSnapshotPlanDigest snapshot
                readIORef observed >>= (@?= [("host", "core-managed", 1), ("host", "project-managed", 1)])
        , testCase "the root derives the exact nested recovery projection and set-bound adapter wire" $
            withRecoveryDestroyRootFixtureFor nestedPlan $ \store project root snapshot setDigest resources -> do
                signing <- either (assertFailure . show) pure (projectSigningKeyFromBytes (ByteString.replicate 32 73))
                brokered <- withRootBroker (productionHandoffScope project) store signing (productionRootAuthority root) $ \broker ->
                    case withRecoveredProjectFrames snapshot resources (\frame frames -> SomeRecoveredFrame frame : frames) [] of
                        Left failure -> assertFailure (show failure)
                        Right [SomeRecoveredFrame child, SomeRecoveredFrame parent] -> do
                            case withRecoveredChildProjectionBinding broker parent child (\wire binding -> (wire, renderRecoveryProjectionBinding binding)) of
                                Left failure -> assertFailure (show failure)
                                Right (wire, bindingBytes) -> do
                                    let field bytes = word64Bytes (ByteString.length bytes) <> bytes
                                    wire
                                        @?= ByteString.concat
                                            ( map
                                                field
                                                [ "hostbootstrap/recovered-frame-adapter"
                                                , "1"
                                                , TextEncoding.encodeUtf8 setDigest
                                                , "vm"
                                                , "core-managed"
                                                , word64Bytes 1
                                                ]
                                            )
                                    fields <- either (assertFailure . show) pure (allFrames bindingBytes)
                                    case fields of
                                        [_, _, _, _, verb, plan, parentFrame, childFrame, wireDigest] ->
                                            (verb, plan, parentFrame, childFrame, wireDigest)
                                                @?= ("destroy", TextEncoding.encodeUtf8 (planSnapshotPlanDigest snapshot), "host", "vm", TextEncoding.encodeUtf8 (sha256Hex wire))
                                        _ -> assertFailure "the rendered recovery projection does not contain nine fields"
                            case withRecoveredChildProjectionBinding broker child parent (\_ _ -> ()) of
                                Left _ -> pure ()
                                Right _ -> assertFailure "the reversed recovered edge was admitted"
                        Right _ -> assertFailure "the nested recovery fixture did not yield exactly two frames"
                either (assertFailure . show) pure brokered
        , testCase "a Destroy broker signs the recovered adapter and rejects signed-coordinate substitutions" $
            withRecoveredDestroyBinding $ \_ plan broker wire binding -> do
                grant <-
                    signRecoveryWireKernel
                        HandoffInternal.recoverySigningKernel
                        broker
                        (pure (Right wire :: Either Text.Text ByteString.ByteString))
                        binding
                        wire
                        >>= expectRight
                        >>= expectRight
                let key = rootBrokerVerificationKey broker
                    signature = recoveryWireGrantSignature grant
                withVerifiedRecoveryWire key binding wire grant verifiedRecoveryWireBytes @?= Right wire
                let otherSet = TextEncoding.encodeUtf8 (sha256Hex "another complete resource set")
                forM_
                    [ (sha256Hex "another plan", "vm", wire)
                    , (plan, "vm", replaceFrame 2 otherSet wire)
                    , (plan, "another-child", replaceFrame 3 "another-child" wire)
                    ]
                    $ \(candidatePlan, candidateChild, candidateWire) -> do
                        action <- expectRight $ withRecoveryProjectionBindingInput candidatePlan "host" candidateChild $ \input ->
                            mkRecoveryProjectionBinding broker input candidateWire $ \replacement -> do
                                replayed <- expectRight (recoveryWireGrantFromSignature replacement signature)
                                withVerifiedRecoveryWire key replacement candidateWire replayed (const ())
                                    @?= Left HandoffRecoverySignatureInvalid
                        expectRight action >>= id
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
                outcome <- driveRecoveredForest RecoveredForestDriveKernel snapshot resources $ \frame _adapter _revision _handle _receipt -> do
                    modifyIORef' observed (<> [frame])
                    pure (Right ())
                case outcome of
                    Left failure -> assertFailure (show failure)
                    Right settled -> do
                        recoveredForestFrameOrder settled @?= ["vm", "host"]
                        recoveredForestOwnedCount settled @?= 2
                        recoveredForestReleasedCount settled @?= 0
                        recoveredForestPlanDigest settled @?= planSnapshotPlanDigest snapshot
                readIORef observed >>= (@?= ["vm", "host"])
        , testCase "the recovered forest settles children before parents that follow them in the snapshot" $
            withAlteredRecoveryFixture siblingPlan parentAfterChildSnapshot $ \snapshot resources -> do
                observed <- newIORef []
                outcome <- driveRecoveredForest RecoveredForestDriveKernel snapshot resources $ \frame _adapter _revision _handle _receipt -> do
                    modifyIORef' observed (<> [frame])
                    pure (Right ())
                settled <- expectRight outcome
                recoveredForestFrameOrder settled @?= ["vmx", "ctr", "host"]
                recoveredForestOwnedCount settled @?= 4
                recoveredForestPlanDigest settled @?= planSnapshotPlanDigest snapshot
                readIORef observed >>= (@?= ["vmx", "ctr", "ctr", "host"])
        , testCase "released recovered resources settle without a backend call" $
            withReleasedRecoveryFixtureFor nestedPlan $ \snapshot resources -> do
                calls <- newIORef (0 :: Int)
                outcome <- driveRecoveredForest RecoveredForestDriveKernel snapshot resources $ \_ _ _ _ _ -> do
                    modifyIORef' calls (+ 1)
                    pure (Right ())
                case outcome of
                    Left failure -> assertFailure (show failure)
                    Right settled -> do
                        recoveredForestOwnedCount settled @?= 0
                        recoveredForestReleasedCount settled @?= 2
                        recoveredForestPlanDigest settled @?= planSnapshotPlanDigest snapshot
                readIORef calls >>= (@?= 0)
        , testCase "a recovered backend refusal stops before its parent" $
            withRecoveryFixtureFor nestedPlan $ \snapshot resources -> do
                observed <- newIORef []
                outcome <- driveRecoveredForest RecoveredForestDriveKernel snapshot resources $ \frame _ _ _ _ -> do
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
                    outcome <- driveRecoveredForest RecoveredForestDriveKernel foreignSnapshot (unsafeCoerce resources) $ \_ _ _ _ _ -> do
                        modifyIORef' calls (+ 1)
                        pure (Right ())
                    assertUnresolved "belongs to another plan" outcome
                    readIORef calls >>= (@?= 0)
        , testCase "driving an adapter outside the closed table refuses before any callback" $
            withRecoveryFixtureFor unknownAdapterPlan $ \snapshot resources -> do
                calls <- newIORef (0 :: Int)
                outcome <- driveRecoveredForest RecoveredForestDriveKernel snapshot resources $ \_ _ _ _ _ -> do
                    modifyIORef' calls (+ 1)
                    pure (Right ())
                assertUnresolved "closed table" outcome
                readIORef calls >>= (@?= 0)
        , testCase "successful recovered release records converge before parent settlement" $
            withRecoveryRootFixtureFor nestedPlan $ \store _project root snapshot resources -> do
                initial <- resourceRecordImage store
                members <- forM initial $ \(key, bytes) -> do
                    fields <- expectRight (allFrames bytes)
                    case fields of
                        ["hostbootstrap/resource-record-bundle", "1", _, frame, _, _, _, _, _, _, "owned"] ->
                            pure (key, TextEncoding.decodeUtf8 frame, bytes)
                        _ -> assertFailure "the recovery fixture did not start with canonical owned records"
                length members @?= 2
                let releasedImage frames =
                        [ (key, if frame `elem` frames then replaceFrame 10 "released" bytes else bytes)
                        | (key, frame, bytes) <- members
                        ]
                visited <- newIORef []
                outcome <- driveRecoveredForest RecoveredForestDriveKernel snapshot resources $ \frame _ _ handle receipt -> do
                    prior <- readIORef visited
                    resourceRecordImage store >>= (@?= releasedImage prior)
                    let settled = prior <> [frame]
                    expectRight =<< recordFixtureRecoveredResourceReleased store (rootAuthorityEpoch (productionRootAuthority root)) handle receipt
                    resourceRecordImage store >>= (@?= releasedImage settled)
                    expectRight =<< recordFixtureRecoveredResourceReleased store (rootAuthorityEpoch (productionRootAuthority root)) handle receipt
                    resourceRecordImage store >>= (@?= releasedImage settled)
                    modifyIORef' visited (<> [frame])
                    pure (Right ())
                case outcome of
                    Left failure -> assertFailure (show failure)
                    Right settled -> do
                        recoveredForestOwnedCount settled @?= 2
                        recoveredForestPlanDigest settled @?= planSnapshotPlanDigest snapshot
                readIORef visited >>= (@?= ["vm", "host"])
                resourceRecordImage store >>= (@?= releasedImage ["vm", "host"])
        , testCase "a recorded release refuses a record rewritten to a higher generation" $
            withRecoveryRootFixtureFor nestedPlan $ \store _project root snapshot resources -> do
                outcome <- driveRecoveredForest RecoveredForestDriveKernel snapshot resources $ \_ _ _ handle receipt -> do
                    before <- resourceRecordImage store
                    rewriteResourceRecords store (replaceFrame 5 "99")
                    altered <- resourceRecordImage store
                    refused <- recordFixtureRecoveredResourceReleased store (rootAuthorityEpoch (productionRootAuthority root)) handle receipt
                    after <- resourceRecordImage store
                    pure $ case refused of
                        Left (ModeSnapshotMismatch "owned recovery resource record" _)
                            | after == altered && altered /= before -> Left "refused-as-expected"
                        other -> Left ("UNEXPECTED " <> showText other)
                assertUnresolved "refused-as-expected" outcome
        , testCase "a recorded release refuses a record deleted first" $
            withRecoveryRootFixtureFor nestedPlan $ \store _project root snapshot resources -> do
                outcome <- driveRecoveredForest RecoveredForestDriveKernel snapshot resources $ \_ _ _ handle receipt -> do
                    deleteResourceRecords store
                    refused <- recordFixtureRecoveredResourceReleased store (rootAuthorityEpoch (productionRootAuthority root)) handle receipt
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

withRecoveredDestroyBinding ::
    ( forall projectId generation planDigest parentFrame childFrame wireDigest.
      InstalledProjectIdentity projectId ->
      Text.Text ->
      RootBroker (Production projectId) generation VerbDestroy ->
      ByteString.ByteString ->
      RecoveryProjectionBinding (Production projectId) generation VerbDestroy planDigest parentFrame childFrame wireDigest ->
      IO result
    ) ->
    IO result
withRecoveredDestroyBinding use =
    withRecoveryDestroyRootFixtureFor nestedPlan $ \store project root snapshot _ resources -> do
        signing <- expectRight (projectSigningKeyFromBytes (ByteString.replicate 32 110))
        brokered <- withRootBroker (productionHandoffScope project) store signing (productionRootAuthority root) $ \broker -> do
            frames <- expectRight (withRecoveredProjectFrames snapshot resources (\frame rest -> SomeRecoveredFrame frame : rest) [])
            case frames of
                [SomeRecoveredFrame child, SomeRecoveredFrame parent] ->
                    expectRight (withRecoveredChildProjectionBinding broker parent child (use project (planSnapshotPlanDigest snapshot) broker)) >>= id
                _ -> assertFailure "the nested recovery fixture did not yield exactly two frames"
        expectRight brokered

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

-- | Record the chain host → ctr → vmx while the steps still list vmx before ctr.
parentAfterChildSnapshot :: ByteString.ByteString -> Maybe ByteString.ByteString
parentAfterChildSnapshot bytes =
    replaceSnapshotField "destination" "vmx" "zz" bytes
        >>= replaceSnapshotField "destination" "ctr" "vmx"
        >>= replaceSnapshotField "destination" "zz" "ctr"
        >>= replaceSnapshotField "id" "vmx" "zz"
        >>= replaceSnapshotField "id" "vmx" "ctr"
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
