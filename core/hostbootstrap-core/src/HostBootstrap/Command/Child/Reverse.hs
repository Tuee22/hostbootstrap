{-# LANGUAGE OverloadedStrings #-}

module HostBootstrap.Command.Child.Reverse (
    openRecoveredBatch,
    openProductionMigrationBatch,
    recoveryProfileName,
    reverseDescentBody,
    reverseObservation,
    runCoreManagedReverse,
) where

import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import Data.Either (isRight)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import HostBootstrap.Authority (ProjectVerb (ProjectDestroy), projectVerbName)
import HostBootstrap.Cluster.Backend (releaseHostedRegistryDeployment, releaseRecordedClusterExposureFenced, releaseRetainedClusterFenced, runRecoveredKindDelete)
import HostBootstrap.Command.Child.Reverse.Internal (coreManagedReverseKernel, recoveryProfileNameKernel)
import qualified HostBootstrap.Context as Context
import HostBootstrap.Handoff (
    HandoffBinding,
    HandoffPayloadKind (ProductionMigrationFrameWire),
    ProjectVerificationKey,
    handoffChildFrame,
    handoffErrorMessage,
    handoffInstalledProject,
    handoffPayloadKind,
    handoffScope,
    handoffSpecDigest,
    handoffVerb,
    harnessScopeCapsuleRun,
    productionScopeTag,
    renderAuthenticatedRootScope,
    renderLifecycleObservations,
    takeHandoffFrame,
    verifiedHandoffBinding,
 )
import HostBootstrap.Handoff.Process.Route (withLifecycleChildOpeningKernel)
import HostBootstrap.Handoff.Receiver (ReceiverError, receiverErrorMessage)
import HostBootstrap.Handoff.Receiver.Internal (ReceivedEdge, receivedEdgeAuthenticatedRootScope, receivedEdgeHandoff)
import HostBootstrap.Handoff.Recovery (
    RecoveredFrameAdapters (RecoveredFrameAdapters),
    RecoveredFrameMember (RecoveredFrameMember),
    RecoveredMemberAdapter (RecoveredMemberAdapter),
    readRecoveredFrameAdaptersKernel,
    recoveryChildPackageFromWireKernel,
    withRecoveryChildPackageKernel,
 )
import HostBootstrap.Handoff.Relay (BrokerLink, withNestedRecursiveHandoffRuntimeKernel)
import HostBootstrap.Handoff.Rooted (RootedReverseObservation (..), RootedReverseResource (..), renderRootedReverseObservationKernel)
import HostBootstrap.HostConfig (HostConfig)
import HostBootstrap.Lifecycle.Execution.Internal (ExecutionNode (..))
import HostBootstrap.Lifecycle.FrameExecutor (FrameExecutor, FrameRequest (..), withAdvancedFrameExecutorKernel, withExecutedFrameNodeKernel, withFrameExecutorRequestKernel, withOpenedReverseFrameExecutorKernel)
import HostBootstrap.Lifecycle.Mode (withVerifiedRecoveredFrameWorkKernel)
import HostBootstrap.Lifecycle.Plan (canonicalPlanRecoveryClusterObjectKernel, canonicalPlanRecoveryProviderKernel, canonicalPlanSnapshotDigest, projectPlanCanonicalSnapshotKernel)
import HostBootstrap.Lifecycle.Prepared (PreparedGate, preparedGateFence, preparedGateOperation, preparedGatePlan)
import HostBootstrap.Lifecycle.ResourceRecord (renderRecoveredResourceReleaseKernel, resourceRecordReleasedKernel)
import HostBootstrap.ProjectPlan (ProjectPlan, projectPlanProfileName, projectPlanProjectName, renderSnapshot, stablePlanSnapshotDigest, stablePlanSnapshotRoot)
import HostBootstrap.ProjectRoot (CanonicalProjectRoot, canonicalProjectRootPath)
import HostBootstrap.ProjectScope (Harness, Production)
import HostBootstrap.Recovery.Provider (runRecoveredProviderDelete)
import HostBootstrap.Step (ReversePolicy (ProjectManagedReverse), TeardownOutcome (TeardownForeignRetained, TeardownRefused, TeardownReleased))
import HostBootstrap.Teardown (LocalWork, localWorkAction, localWorkKey, localWorkPolicy, teardownErrorMessage, teardownObservationsFromWire)

reverseDescentBody :: ByteString -> Either Text (Text, ByteString)
reverseDescentBody body = do
    (childBytes, afterChild) <- either (Left . Text.pack . handoffErrorMessage) Right (takeHandoffFrame body)
    (observations, trailing) <- either (Left . Text.pack . handoffErrorMessage) Right (takeHandoffFrame afterChild)
    if ByteString.null trailing
        then case TextEncoding.decodeUtf8' childBytes of
            Left _ -> Left "reverse child: Descend names a non-UTF-8 child frame"
            Right child -> Right (child, observations)
        else Left "reverse child: Descend has trailing bytes"

{- | Render one node's reverse observation. A @destroy@ that continues a @down@
meets records that @down@ already released and reports no transition for them.
Under any other verb a released predecessor was released by someone else, and
rendering its release refuses.
-}
reverseObservation :: Bool -> ExecutionNode -> PreparedGate -> Maybe ByteString -> ByteString -> Either Text ByteString
reverseObservation destroying node gate predecessor observation = do
    rows <- either (Left . Text.pack . teardownErrorMessage) Right (teardownObservationsFromWire observation)
    let operation = executionNodeOperationKey node
        frame = executionNodeFrame node
    resources <- case (rows, predecessor) of
        ([(actual, TeardownReleased)], Just previous)
            | actual == operation
            , not (destroying && resourceRecordReleasedKernel previous) -> do
                successor <- renderRecoveredResourceReleaseKernel (preparedGatePlan gate) frame operation previous
                Right [RootedReverseResource frame operation previous successor]
        ([(actual, _)], _) | actual == operation -> Right []
        _ -> Left "reverse child: observation does not name the prepared operation"
    renderRootedReverseObservationKernel (RootedReverseObservation operation observation resources)

recoveryProfileName :: HandoffBinding scope brokerGeneration -> Either Text Text
recoveryProfileName = recoveryProfileNameKernel . handoffScope

{- | Execute the core-owned reverse action in the authenticated child frame.

A registry node whose prepared predecessor is an owned record also removes its
Deployment here. A removal that cannot be proven keeps the record and reports
the node retained, so the reverse itself goes on to the cluster.
-}
runCoreManagedReverse ::
    CanonicalProjectRoot scope rootId ->
    Context.BinaryContext ->
    ProjectPlan scope specDigest planId configId cfg ->
    HostConfig ->
    -- | Whether this reverse is a @destroy@.
    Bool ->
    Maybe ByteString ->
    PreparedGate ->
    LocalWork scope planId frame verb ->
    IO TeardownOutcome
runCoreManagedReverse root context plan host destroying predecessor gate local
    | preparedGatePlan gate /= stablePlanSnapshotDigest (renderSnapshot plan)
        || preparedGateOperation gate /= localWorkKey local
        || preparedGateFence gate == 0
        || Context.project context /= projectPlanProjectName plan
        || canonicalProjectRootPath root /= stablePlanSnapshotRoot (renderSnapshot plan) =
        pure (TeardownRefused "the reverse action has no matching prepared operation fence")
    -- What an earlier @down@ released has nothing left to run.
    | destroying, Just previous <- predecessor, resourceRecordReleasedKernel previous = pure TeardownReleased
    | Just previous <- ownedRegistry =
        either (TeardownForeignRetained . Text.unpack) (const TeardownReleased)
            <$> releaseHostedRegistryDeployment host (projectPlanProjectName plan) (projectPlanProfileName plan) snapshot frame gate previous
    | otherwise =
        coreManagedReverseKernel
            (localWorkPolicy local)
            (localWorkAction local)
            (releaseRecordedClusterExposureFenced host plan gate)
            (releaseRetainedClusterFenced host plan gate)
  where
    snapshot = projectPlanCanonicalSnapshotKernel plan
    frame = Context.currentFrame context
    -- Only an owned record with a retained cluster object is released here.
    ownedRegistry = do
        previous <- predecessor
        if localWorkPolicy local == ProjectManagedReverse
            && localWorkKey local == "project:deploy-registry"
            && isRight (canonicalPlanRecoveryClusterObjectKernel snapshot frame (localWorkKey local))
            && isRight (renderRecoveredResourceReleaseKernel (preparedGatePlan gate) frame (localWorkKey local) previous)
            then Just previous
            else Nothing

-- | Open the exact signed batch, installing only known native release adapters.
openRecoveredBatch ::
    ProjectVerificationKey ->
    ReceivedEdge (Harness projectId runId) brokerGeneration ->
    ByteString ->
    ByteString ->
    IO (Either Text HostConfig) ->
    IO ByteString ->
    (BrokerLink (Harness projectId runId) brokerGeneration -> ByteString -> IO (Either Text ByteString)) ->
    (ByteString -> ByteString -> Either Text (Text, ByteString)) ->
    (ByteString -> IO (Either ReceiverError ())) ->
    IO (Either Text ())
openRecoveredBatch key edge package descriptor hostConfig freshNonce transmit view sendReport =
    case harnessScopeCapsuleRun (renderAuthenticatedRootScope (receivedEdgeAuthenticatedRootScope edge)) of
        Left failure -> pure (Left failure)
        Right run ->
            openRecoveredBatchAtScope ("harness:" <> run) ProjectDestroy key edge package descriptor hostConfig freshNonce transmit view sendReport

openProductionMigrationBatch ::
    ProjectVerb verb ->
    ProjectVerificationKey ->
    ReceivedEdge (Production projectId) brokerGeneration ->
    ByteString ->
    ByteString ->
    IO (Either Text HostConfig) ->
    IO ByteString ->
    (BrokerLink (Production projectId) brokerGeneration -> ByteString -> IO (Either Text ByteString)) ->
    (ByteString -> ByteString -> Either Text (Text, ByteString)) ->
    (ByteString -> IO (Either ReceiverError ())) ->
    IO (Either Text ())
openProductionMigrationBatch verb key edge package descriptor hostConfig freshNonce transmit view sendReport
    | handoffScope binding == productionScopeTag
    , handoffPayloadKind binding == ProductionMigrationFrameWire
    , handoffVerb binding == projectVerbName verb
    , handoffVerb binding `elem` ["down", "destroy"] =
        openRecoveredBatchAtScope "production" verb key edge package descriptor hostConfig freshNonce transmit view sendReport
    | otherwise = pure (Left "the recovery batch does not carry an authenticated Production migration reverse edge")
  where
    binding = verifiedHandoffBinding (receivedEdgeHandoff edge)

openRecoveredBatchAtScope ::
    Text ->
    ProjectVerb verb ->
    ProjectVerificationKey ->
    ReceivedEdge scope brokerGeneration ->
    ByteString ->
    ByteString ->
    IO (Either Text HostConfig) ->
    IO ByteString ->
    (BrokerLink scope brokerGeneration -> ByteString -> IO (Either Text ByteString)) ->
    (ByteString -> ByteString -> Either Text (Text, ByteString)) ->
    (ByteString -> IO (Either ReceiverError ())) ->
    IO (Either Text ())
openRecoveredBatchAtScope profile verb key edge packageBytes descriptor hostConfig freshNonce transmit view sendReport = case admitted of
    Left failure -> pure (Left failure)
    Right run -> run
  where
    binding = verifiedHandoffBinding (receivedEdgeHandoff edge)
    frame = handoffChildFrame binding
    project = handoffInstalledProject binding
    admitted = do
        package <- recoveryChildPackageFromWireKernel packageBytes
        RecoveredFrameAdapters _ _ adapters <- readRecoveredFrameAdaptersKernel descriptor
        withRecoveryChildPackageKernel package $ \work adapter -> do
            if descriptor == adapter then Right () else Left "the recovered package carries a different adapter batch"
            withVerifiedRecoveredFrameWorkKernel (handoffSpecDigest binding) frame descriptor work $ \snapshot requests ->
                case traverse (selectAdapter snapshot) adapters of
                    Left failure -> pure (Left failure)
                    Right selected -> do
                        configured <- hostConfig
                        case configured of
                            Left failure -> pure (Left failure)
                            Right host -> withNestedRecursiveHandoffRuntimeKernel edge verb $ \runtime link -> do
                                nonce <- freshNonce
                                let plan = canonicalPlanSnapshotDigest snapshot
                                    nodes = [ExecutionNode operation frame [] [] Nothing | (RecoveredFrameMember operation _, _) <- requests]
                                withLifecycleChildOpeningKernel runtime key nonce (transmit link) $ \request signedOpened ->
                                    withOpenedReverseFrameExecutorKernel key (receivedEdgeAuthenticatedRootScope edge) verb frame plan nodes request signedOpened $
                                        driveRecoveredBatch key (transmit link) view freshNonce frame host (zip requests selected) sendReport

    selectAdapter snapshot (RecoveredMemberAdapter operation "core-managed" 1) = case operation of
        "core:deploy-kind" -> Right (runRecoveredKindDeleteFor snapshot)
        _ -> Left ("no native recovery adapter is installed for " <> operation)
    selectAdapter snapshot (RecoveredMemberAdapter operation "project-managed" 1)
        | operation == "core:deploy-vm"
        , projectVerbName verb == "destroy" = do
            _ <- canonicalPlanRecoveryProviderKernel snapshot frame operation
            Right (\host gate predecessor -> fmap (either (Left . Text.pack . show) Right) (runRecoveredProviderDelete host snapshot frame gate predecessor))
    selectAdapter snapshot (RecoveredMemberAdapter "project:deploy-registry" "project-managed" 1) = do
        _ <- canonicalPlanRecoveryClusterObjectKernel snapshot frame "project:deploy-registry"
        Right (\host gate predecessor -> releaseHostedRegistryDeployment host project profile snapshot frame gate predecessor)
    selectAdapter _ (RecoveredMemberAdapter operation _ _) = Left ("the recovered release adapter is unavailable for " <> operation)
    runRecoveredKindDeleteFor snapshot host gate predecessor =
        runRecoveredKindDelete host project profile snapshot frame gate predecessor

-- | Execute the next exact member and acknowledge its transition before requesting another.
driveRecoveredBatch ::
    ProjectVerificationKey ->
    (ByteString -> IO (Either Text ByteString)) ->
    (ByteString -> ByteString -> Either Text (Text, ByteString)) ->
    IO ByteString ->
    Text ->
    HostConfig ->
    [((RecoveredFrameMember, ByteString), HostConfig -> PreparedGate -> ByteString -> IO (Either Text ()))] ->
    (ByteString -> IO (Either ReceiverError ())) ->
    FrameExecutor scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    IO (Either Text ())
driveRecoveredBatch key send view freshNonce frame host remaining sendReport executor = case remaining of
    [] -> issue executor FrameCloseFrame $ \request complete ->
        case view request complete of
            Right ("frame-complete", report) -> withAdvancedFrameExecutorKernel executor key request complete $ \completed ->
                issue completed FrameReceiptConfirm $ \receipt confirmed ->
                    case view receipt confirmed of
                        Right ("receipt-recorded", _) -> either (Left . Text.pack . receiverErrorMessage) Right <$> sendReport report
                        Right (family, _) -> unexpected family
                        Left failure -> pure (Left failure)
            Right (family, _) -> unexpected family
            Left failure -> pure (Left failure)
    ((RecoveredFrameMember operation expected, successor), native) : rest ->
        issue executor FrameNextNode $ \request answer ->
            case view request answer of
                Right ("prepared", _) ->
                    withExecutedFrameNodeKernel
                        executor
                        key
                        request
                        answer
                        ( \node gate projected _carrier predecessor ->
                            if executionNodeOperationKey node == operation && null projected && predecessor == Just expected
                                then do
                                    released <- native host gate expected
                                    pure $ do
                                        () <- released
                                        observed <- either (Left . Text.pack . handoffErrorMessage) Right (renderLifecycleObservations [(operation, "released", "none")])
                                        renderRootedReverseObservationKernel (RootedReverseObservation operation observed [RootedReverseResource frame operation expected successor])
                                else pure (Left "the signed cleanup grant differs from the recovered resource request")
                        )
                        ( \observation -> withAdvancedFrameExecutorKernel executor key request answer $ \prepared ->
                            issue prepared (FrameSettleNode observation) $ \settlement accepted ->
                                case view settlement accepted of
                                    Right ("settled", _) ->
                                        withAdvancedFrameExecutorKernel prepared key settlement accepted $
                                            driveRecoveredBatch key send view freshNonce frame host rest sendReport
                                    Right (family, _) -> unexpected family
                                    Left failure -> pure (Left failure)
                        )
                Right (family, _) -> unexpected family
                Left failure -> pure (Left failure)
  where
    issue current request use = do
        nonce <- freshNonce
        withFrameExecutorRequestKernel current request nonce $ \raw -> send raw >>= either (pure . Left) (use raw)
    unexpected family = pure (Left ("the root answered the recovered resource batch with " <> family))
