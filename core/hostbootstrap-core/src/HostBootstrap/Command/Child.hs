{-# LANGUAGE CPP #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}

{- | The protocol-only entry for one storeless forward child frame.

The command line selects only this entry.  Project, scope, verb, plan, frame,
and every conversation coordinate arrive through the authenticated Offer or a
root-signed response.  The child reconstructs its exact local plan, executes
only root-prepared nodes, and returns observations; it opens no protected
store and settles nothing durably.
-}
module HostBootstrap.Command.Child (
    lifecycleChildArguments,
    runForwardLifecycleChild,
    interpretShippedRecoveryObservation,
)
where

#if !defined(mingw32_HOST_OS)
import Control.Concurrent (myThreadId, throwTo)
import Control.Exception (AsyncException (UserInterrupt), bracket)
#endif
import Control.Concurrent.MVar (modifyMVarMasked, newMVar, readMVar)
import Control.Exception (displayException, fromException)
import Control.Exception.Safe (tryAny)
import Crypto.Random (getRandomBytes)
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import Data.IORef (newIORef, readIORef, writeIORef)
import qualified Data.List.NonEmpty as NonEmpty
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import qualified Dhall
import HostBootstrap.Activation (activationErrorMessage, activationGrantSignature, activationManifestFromWire)
import HostBootstrap.Authority (
    InstalledProjectIdentity,
    ProjectVerb (ProjectDestroy, ProjectUp),
    VerbUp,
 )
import HostBootstrap.Command.Child.Reverse (openProductionMigrationBatch, openRecoveredBatch, recoveryProfileName, reverseDescentBody, reverseObservation, runCoreManagedReverse)
import HostBootstrap.Config.Authority.Internal (mintAuthenticatedHarnessConfigAuthority)
import HostBootstrap.Config.Class (
    ProjectCfg (cfgContext),
    decodeProjectCodecWithSettings,
 )
import HostBootstrap.Config.Schema (
    ValidatedConfig,
    VerifiedConfigWire,
    configWireAdmissionErrorMessage,
    renderScopedProjectConfigBytes,
    siblingProjectConfigPath,
    validatedConfigValue,
    withAuthenticatedConfigWire,
    withValidatedConfig,
    withVerifiedConfigHandoff,
 )
import HostBootstrap.Config.Vocab (Harness, HarnessConfigAuthority, Production)
import qualified HostBootstrap.Context as Context
import HostBootstrap.Handoff (
    AuthenticatedConfigPayload,
    HandoffBindingInput (requestedParentLineage),
    ProjectVerificationKey,
    childConfigDigest,
    frameWire,
    handoffBrokerGeneration,
    handoffChildFrame,
    handoffErrorMessage,
    handoffInstalledProject,
    handoffParentFrame,
    handoffParentLineage,
    handoffPlanRevision,
    handoffScope,
    handoffStoreIdentity,
    harnessScopeCapsuleRun,
    installedVerificationKey,
    productionScopeTag,
    renderAuthenticatedRootScope,
    renderRootedLifecycleResponse,
    verifiedHandoffBinding,
    withVerifiedRootedLifecycleResponse,
 )
import HostBootstrap.Handoff.Process (
    withCarriedProviderDependencyFromCarrierKernel,
 )
import HostBootstrap.Handoff.Process.Route (
    withLifecycleChildOpeningKernel,
    withNestedForwardLifecycleProcessRouteKernel,
 )
import HostBootstrap.Handoff.Receiver (
    ReceivedRecoveryDescent,
    ReceiverError (..),
    receiverErrorMessage,
    requireProviderDependencyPackageAdmissionKernel,
    seedProviderDependencyCarrierKernel,
    subtreeDependencyKeysKernel,
    withIsolatedReceivedHandoffEdge,
    withProviderDependencyClientKernel,
 )
import HostBootstrap.Handoff.Receiver.Internal (
    ReceivedEdge,
    receivedEdgeAuthenticatedRootScope,
    receivedEdgeHandoff,
    withReceivedRecoveryDescent,
 )
import HostBootstrap.Handoff.Recovery (
    isRecoveredFrameBatchWireKernel,
    recoveryChildPackageFromWireKernel,
    withRecoveryChildPackageKernel,
 )
import HostBootstrap.Handoff.Relay (
    BrokerLink,
    linkSignActivation,
    receiveRootedLifecycleResponseThroughLink,
    relayErrorMessage,
    withNestedRecursiveHandoffRuntimeKernel,
 )
import HostBootstrap.Handoff.Rooted (
    RecoveryObservationRequest (..),
    RootedNodeObservation (..),
    RootedProjectedObservation (..),
    RootedRecoveryObservation (..),
    RootedRecoveryResult (..),
    isRecoveryObservationRequestKernel,
    predecessorDigestText,
    readRecoveryObservationRequestKernel,
    readRootedNodeObservationKernel,
    renderRootedEffectSuccessorBodyKernel,
    renderRootedNodeObservationKernel,
    renderRootedRecoveryObservationKernel,
    withCheckedRootedLifecycleResponseKernel,
 )
import HostBootstrap.Handoff.Runtime (RecursiveHandoffRuntime)
import HostBootstrap.Harness (SafetyRefusal (SafetyRefusal))
import HostBootstrap.HostConfig (HostConfig, buildHostConfig)
import HostBootstrap.Lifecycle.Execution.Internal (
    CarriedFrame (..),
    ExecutionNode (..),
    ResourceCarrier,
    carriedResourceKey,
    carriedResourceSettlement,
    installStepEffectSuccessorKernel,
    newResourceCarrier,
    newStepRuntime,
    openStepRuntimeGate,
    readCarriedResources,
    replaceStepRuntimeActivationSigningService,
    setStepRuntimeOwnGate,
    stepRuntimeOpenGates,
    stepRuntimeTakenGates,
 )
import HostBootstrap.Lifecycle.FrameExecutor (
    FrameExecutor,
    FrameRequest (..),
    withAdvancedFrameExecutorKernel,
    withExecutedFrameNodeKernel,
    withFrameExecutorRequestKernel,
    withOpenedFrameExecutorForPlanKernel,
    withOpenedReverseFrameExecutorKernel,
    withVerifiedFramePreparedGatesKernel,
 )
import HostBootstrap.Lifecycle.FrameRole (ChildFrameId (ChildFrameId))
import HostBootstrap.Lifecycle.Plan (PlannedStep, plannedStepStepKernel)
import qualified HostBootstrap.Lifecycle.Plan as LifecyclePlan
import HostBootstrap.Lifecycle.Prepared.Internal (
    GateCallDigest (GateCallDigest),
    GateOperationKey (GateOperationKey),
    GateUnknownPhase (GateUnknownPhase),
    PreparedGate,
    effectBindingPendingPhase,
    preparedGateAttempt,
    preparedGateEffect,
    preparedGateFence,
    preparedGateJournalVersion,
    preparedGateOperation,
    preparedGateSupersessionGeneration,
    renderEffectProposalsKernel,
 )
import HostBootstrap.Lift.Context (
    LiftContext,
    LiftLayer (ViaContainer),
    liftLayers,
 )
import HostBootstrap.ProjectPlan (
    ProjectPlan,
    forward,
    operationKeyText,
    plannedStepDependencyOperations,
    plannedStepFrameId,
    plannedStepOperationKey,
    plannedStepProjectedOperationKeys,
    renderSnapshot,
    stablePlanSnapshotDigest,
    topology,
    topologyDescentEdges,
 )
import HostBootstrap.ProjectPlan.Construct (
    FinalizedProjectSpec,
    finalizedProjectCodec,
    projectPlanDrafts,
    withChildProjectPlan,
    withHarnessFinalizedProjectSpec,
 )
import HostBootstrap.ProjectPlan.Frame (CurrentFrame, withCurrentFrame)
import HostBootstrap.ProjectPlan.Projection.Internal (withImmediateTargetAtKernel)
import HostBootstrap.ProjectRoot (CanonicalProjectRoot, withCanonicalProjectRoot)
import HostBootstrap.Reconcile (stepExecutionFor)
import HostBootstrap.Registry (RegistryAuth)
import HostBootstrap.Step (
    RecoveryObservation (RecoveryEffectAbsent, RecoveryEffectForeign, RecoveryEffectPresent, RecoveryInconclusive),
    Step,
    StepObservation (StepRefused),
    TeardownOutcome,
    boundRecoveryObservationResult,
    observationDetail,
    observationSucceeded,
    observeStepRecovery,
    recoveryObserverIdentity,
    recoveryObserverRevision,
    runStep,
    stepRecoveryObserver,
 )
import HostBootstrap.Substrate (detect)
import HostBootstrap.Teardown (
    LocalWork,
    TeardownForest,
    eliminateTeardownProgress,
    nextTeardownWork,
    openTeardownForest,
    teardownErrorMessage,
    teardownForestOutstanding,
 )
import HostBootstrap.Teardown.Executor.Internal (
    runStorelessReversePreparedKernel,
    withStorelessReverseDescentResultKernel,
    withStorelessReverseExecutorKernel,
 )
import System.Environment (getExecutablePath)
import System.Exit (die)
#if !defined(mingw32_HOST_OS)
import System.Posix.Signals (Handler (Catch), installHandler, sigTERM)
#endif

-- | The coordinate-free private process entry rendered by the lifecycle route.
lifecycleChildArguments :: [String]
lifecycleChildArguments = ["--hostbootstrap-lifecycle-child"]

-- | Run the Production forward receiver selected by the fixed entry marker.
runForwardLifecycleChild ::
    (ProjectCfg cfg) =>
    Maybe RegistryAuth ->
    InstalledProjectIdentity projectId ->
    FinalizedProjectSpec (Production projectId) specDigest cfg ->
    IO ()
runForwardLifecycleChild credential project finalized = withTerminationCleanup $ do
    executable <- getExecutablePath
    loadedKey <- installedVerificationKey (executable <> ".handoff.pub")
    key <- either (die . handoffErrorMessage) pure loadedKey
    received <-
        withIsolatedReceivedHandoffEdge
            project
            key
            (runProduction credential key finalized)
            (runProductionRecovery key finalized)
            (runHarness credential key finalized)
            (runHarnessRecovery key finalized)
    either (die . receiverErrorMessage) pure received

-- A lifecycle child owns any further process groups it descends into. Turn the
-- parent's graceful stop into an asynchronous exception so those scoped groups
-- unwind before this process exits. The private entry owns this signal handler.
withTerminationCleanup :: IO a -> IO a
#if defined(mingw32_HOST_OS)
withTerminationCleanup action = action
#else
withTerminationCleanup action = do
    owner <- myThreadId
    bracket
        (installHandler sigTERM (Catch (throwTo owner UserInterrupt)) Nothing)
        (\previous -> installHandler sigTERM previous Nothing >> pure ())
        (\_ -> action)
#endif

runHarness ::
    (ProjectCfg cfg) =>
    Maybe RegistryAuth ->
    ProjectVerificationKey ->
    FinalizedProjectSpec (Production projectId) productionSpecDigest cfg ->
    ReceivedEdge (Harness projectId runId) brokerGeneration ->
    AuthenticatedConfigPayload (Harness projectId runId) brokerGeneration ->
    (ByteString -> IO (Either ReceiverError ())) ->
    IO (Either Text ())
runHarness credential key production edge authenticated sendReport =
    case harnessConfigAuthorityFromEdge edge of
        Left failure -> pure (Left failure)
        Right authority ->
            withHarnessFinalizedProjectSpec authority production $ \finalized ->
                runScoped credential key finalized edge authenticated sendReport

runHarnessRecovery ::
    (ProjectCfg cfg) =>
    ProjectVerificationKey ->
    FinalizedProjectSpec (Production projectId) productionSpecDigest cfg ->
    ReceivedRecoveryDescent
        (Harness projectId runId)
        brokerGeneration
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest
        recoveryWireId
        verb ->
    (ByteString -> IO (Either ReceiverError ())) ->
    IO (Either Text ())
runHarnessRecovery key production descent sendReport =
    withReceivedRecoveryDescent descent $ \edge package verb adapter _projection _grant ->
        if isRecoveredFrameBatchWireKernel adapter
            then case verb of
                ProjectDestroy -> openRecoveredBatch key edge package adapter hostConfig freshNonce (carryRaw key) (responseView key) sendReport
                _ -> pure (Left "the recovered resource batch requires Destroy")
            else case harnessConfigAuthorityFromEdge edge of
                Left failure -> pure (Left failure)
                Right authority ->
                    withHarnessFinalizedProjectSpec authority production $ \finalized ->
                        runScopedRecovery key finalized descent sendReport

-- | The scope text a provider package commits to, from the edge's own authenticated scope.
authenticatedScopeCommitment :: ReceivedEdge scope brokerGeneration -> Either Text Text
authenticatedScopeCommitment edge
    | handoffScope (verifiedHandoffBinding (receivedEdgeHandoff edge)) == productionScopeTag = Right "production"
    | otherwise =
        ("harness:" <>)
            <$> harnessScopeCapsuleRun (renderAuthenticatedRootScope (receivedEdgeAuthenticatedRootScope edge))

harnessConfigAuthorityFromEdge ::
    ReceivedEdge (Harness projectId runId) brokerGeneration ->
    Either Text (HarnessConfigAuthority projectId runId)
harnessConfigAuthorityFromEdge edge =
    mintAuthenticatedHarnessConfigAuthority
        <$> harnessScopeCapsuleRun (renderAuthenticatedRootScope (receivedEdgeAuthenticatedRootScope edge))

runProductionRecovery ::
    (ProjectCfg cfg) =>
    ProjectVerificationKey ->
    FinalizedProjectSpec (Production projectId) specDigest cfg ->
    ReceivedRecoveryDescent
        (Production projectId)
        brokerGeneration
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest
        recoveryWireId
        verb ->
    (ByteString -> IO (Either ReceiverError ())) ->
    IO (Either Text ())
runProductionRecovery key finalized descent sendReport =
    withReceivedRecoveryDescent descent $ \edge package verb adapter _projection _grant ->
        if isRecoveredFrameBatchWireKernel adapter
            then openProductionMigrationBatch verb key edge package adapter hostConfig freshNonce (carryRaw key) (responseView key) sendReport
            else runScopedRecovery key finalized descent sendReport

runScopedRecovery ::
    (ProjectCfg cfg) =>
    ProjectVerificationKey ->
    FinalizedProjectSpec scope specDigest cfg ->
    ReceivedRecoveryDescent
        scope
        brokerGeneration
        planDigest
        parentFrame
        childFrame
        recoveryWireDigest
        recoveryWireId
        verb ->
    (ByteString -> IO (Either ReceiverError ())) ->
    IO (Either Text ())
runScopedRecovery key finalized descent sendReport =
    withReceivedRecoveryDescent descent $ \edge packageBytes verb adapter _projection _grant ->
        case recoveryChildPackageFromWireKernel packageBytes of
            Left failure -> pure (Left ("reverse child: " <> failure))
            Right package -> withRecoveryChildPackageKernel package $ \childConfig packageAdapter ->
                if packageAdapter /= adapter
                    then pure (Left "reverse child: the verified adapter differs from its package")
                    else case TextEncoding.decodeUtf8' childConfig of
                        -- A lenient decode would replace invalid bytes before the codec saw them.
                        Left _ -> pure (Left "reverse child: the child config is not UTF-8")
                        Right configText -> do
                            decoded <-
                                tryAny
                                    ( decodeProjectCodecWithSettings
                                        (finalizedProjectCodec finalized)
                                        Dhall.defaultInputSettings
                                        configText
                                    )
                            case decoded of
                                Left _ -> pure (Left "reverse child: the installed codec rejected the child config")
                                Right value
                                    | renderScopedProjectConfigBytes (finalizedProjectCodec finalized) value /= childConfig ->
                                        pure (Left "reverse child: the child config is not canonical")
                                    | otherwise -> do
                                        admitted <-
                                            withValidatedConfig
                                                (finalizedProjectCodec finalized)
                                                value
                                                (\_wire config -> admitReverse key finalized edge verb adapter config sendReport)
                                        pure $ either (Left . Text.pack) id admitted

{- | Interpret the shipped recovery-observation act in an operation's own frame.

The act carries no authority. The frame re-admits its plan from the installed
finalized spec and the act's canonical child config, under the act's plan
coordinates, and requires the local frame, the admitted operation, and the step's
observer identity and revision to be exactly the ones named. It then runs only
that read-only observer and answers with the canonical recovery-observation
record; it never runs the step's action or reverse effect and opens no
protected store. Another act's bytes fall through ('Nothing').
-}
interpretShippedRecoveryObservation ::
    (ProjectCfg cfg) =>
    FinalizedProjectSpec scope specDigest cfg ->
    ByteString ->
    IO (Maybe (Either Text ByteString))
interpretShippedRecoveryObservation finalized raw
    | not (isRecoveryObservationRequestKernel raw) = pure Nothing
    | otherwise =
        Just <$> case readRecoveryObservationRequestKernel raw of
            Left failure -> pure (Left ("recovery observation: " <> failure))
            Right request -> observe request
  where
    observe request@(RecoveryObservationRequest _ _ _ _ _ _ _ _ _ _ _ childConfig) =
        case TextEncoding.decodeUtf8' childConfig of
            Left _ -> pure (Left "recovery observation: the child config is not UTF-8")
            Right configText -> do
                decoded <-
                    tryAny
                        ( decodeProjectCodecWithSettings
                            (finalizedProjectCodec finalized)
                            Dhall.defaultInputSettings
                            configText
                        )
                case decoded of
                    Left _ -> pure (Left "recovery observation: the installed codec rejected the child config")
                    Right value
                        | renderScopedProjectConfigBytes (finalizedProjectCodec finalized) value /= childConfig ->
                            pure (Left "recovery observation: the child config is not canonical")
                        | otherwise -> do
                            admitted <-
                                withValidatedConfig
                                    (finalizedProjectCodec finalized)
                                    value
                                    (\_wire config -> recoveryObservationInFrame finalized request config)
                            pure (either (Left . Text.pack) id admitted)

-- | Re-admit the exact plan under the act's coordinates in this frame.
recoveryObservationInFrame ::
    (ProjectCfg cfg) =>
    FinalizedProjectSpec scope specDigest cfg ->
    RecoveryObservationRequest ->
    ValidatedConfig scope specDigest configId (cfg scope) ->
    IO (Either Text ByteString)
recoveryObservationInFrame finalized request@(RecoveryObservationRequest profile epoch project store digest _ _ _ _ _ _ _) config = do
    let context = cfgContext (validatedConfigValue config)
    configPath <- siblingProjectConfigPath (Context.project context)
    rooted <-
        withCanonicalProjectRoot configPath (Text.unpack (Context.sourceRoot context)) $ \root ->
            case projectPlanDrafts finalized root config of
                Left failure -> pure (Left ("recovery observation: " <> Text.pack (show failure)))
                Right drafts ->
                    case LifecyclePlan.withChildProjectPlanKernel profile epoch project store digest config drafts (\plan _ -> observeAdmittedStep request context plan) of
                        Left failure -> pure (Left ("recovery observation: " <> Text.pack (show failure)))
                        Right action -> action
    pure (either (Left . Text.pack . show) id rooted)

-- | Run only the named step's own observer, after every coordinate matches.
observeAdmittedStep ::
    RecoveryObservationRequest ->
    Context.BinaryContext ->
    ProjectPlan scope specDigest planId configId cfg ->
    IO (Either Text ByteString)
observeAdmittedStep (RecoveryObservationRequest _ _ _ _ _ frame operation version attempt observer revision _) context plan
    | Context.currentFrame context /= frame =
        pure (Left "recovery observation: the local frame differs from the requested frame")
    | otherwise =
        case [ plannedStepStepKernel planned
             | planned <- NonEmpty.toList (forward plan)
             , Text.pack (operationKeyText (plannedStepOperationKey planned)) == operation
             , plannedStepFrameId planned == frame
             ] of
            [step] -> case stepRecoveryObserver step of
                Just declared
                    | recoveryObserverIdentity declared == observer && recoveryObserverRevision declared == revision -> do
                        observed <- observeStepRecovery step
                        pure $ case observed of
                            Nothing -> Left "recovery observation: the step has no recovery observer"
                            Just bound ->
                                renderRootedRecoveryObservationKernel
                                    (RootedRecoveryObservation operation version attempt observer revision (onWire (boundRecoveryObservationResult bound)))
                _ -> pure (Left "recovery observation: the step's observer differs from the requested one")
            _ -> pure (Left "recovery observation: the frame has no such admitted operation")
  where
    onWire result = case result of
        RecoveryEffectAbsent -> RootedRecoveryAbsent
        RecoveryEffectPresent identity -> RootedRecoveryPresent identity
        RecoveryEffectForeign identity -> RootedRecoveryForeign identity
        RecoveryInconclusive reason -> RootedRecoveryInconclusive reason

admitReverse ::
    (ProjectCfg cfg) =>
    ProjectVerificationKey ->
    FinalizedProjectSpec scope specDigest cfg ->
    ReceivedEdge scope brokerGeneration ->
    ProjectVerb verb ->
    ByteString ->
    ValidatedConfig scope specDigest configId (cfg scope) ->
    (ByteString -> IO (Either ReceiverError ())) ->
    IO (Either Text ())
admitReverse key finalized edge verb adapter config sendReport = do
    configPath <- siblingProjectConfigPath (Context.project context)
    rooted <-
        withCanonicalProjectRoot configPath (Text.unpack (Context.sourceRoot context)) $ \root ->
            case projectPlanDrafts finalized root config of
                Left failure -> pure (Left ("reverse child: " <> Text.pack (show failure)))
                Right drafts -> case recoveryProfileName binding of
                    Left failure -> pure (Left failure)
                    Right profileName ->
                        case LifecyclePlan.withChildProjectPlanKernel
                            profileName
                            (handoffBrokerGeneration binding)
                            (handoffInstalledProject binding)
                            (handoffStoreIdentity binding)
                            (handoffPlanRevision binding)
                            config
                            drafts
                            ( \plan _digestBinding ->
                                case withCurrentFrame plan context $ \current _frame _admitted ->
                                    if Context.currentFrame context /= handoffChildFrame binding
                                        then pure (Left "reverse child: the local frame differs from the authenticated child")
                                        else case withStorelessReverseExecutorKernel plan current verb adapter id of
                                            Left failure -> pure (Left (Text.pack (teardownErrorMessage failure)))
                                            Right projection -> case openTeardownForest projection of
                                                Left failure -> pure (Left (Text.pack (teardownErrorMessage failure)))
                                                Right forest -> do
                                                    configured <- hostConfig
                                                    case configured of
                                                        Left failure -> pure (Left failure)
                                                        Right host -> openReverseFrame key edge host root context verb plan forest sendReport of
                                    Left failure -> pure (Left (Text.pack (show failure)))
                                    Right action -> action
                            ) of
                            Left failure -> pure (Left ("reverse child: " <> Text.pack (show failure)))
                            Right action -> action
    pure $ either (Left . Text.pack . show) id rooted
  where
    binding = verifiedHandoffBinding (receivedEdgeHandoff edge)
    context = cfgContext (validatedConfigValue config)

openReverseFrame ::
    ProjectVerificationKey ->
    ReceivedEdge scope brokerGeneration ->
    HostConfig ->
    CanonicalProjectRoot scope rootId ->
    Context.BinaryContext ->
    ProjectVerb verb ->
    ProjectPlan scope specDigest planId configId cfg ->
    TeardownForest scope planId frame verb ->
    (ByteString -> IO (Either ReceiverError ())) ->
    IO (Either Text ())
openReverseFrame key edge host root context verb plan forest sendReport =
    withNestedRecursiveHandoffRuntimeKernel edge verb $ \runtime link -> do
        nonce <- freshNonce
        withLifecycleChildOpeningKernel runtime key nonce (carry key link) $ \request signedOpened ->
            withOpenedReverseFrameExecutorKernel
                key
                (receivedEdgeAuthenticatedRootScope edge)
                verb
                frameName
                planDigest
                nodes
                request
                signedOpened
                (driveReverse key link host destroying (runCoreManagedReverse root context plan host destroying) forest sendReport)
  where
    binding = verifiedHandoffBinding (receivedEdgeHandoff edge)
    frameName = handoffChildFrame binding
    planDigest = stablePlanSnapshotDigest (renderSnapshot plan)
    nodes = [ExecutionNode operation frameName [] [] Nothing | operation <- teardownForestOutstanding forest]
    destroying = case verb of
        ProjectDestroy -> True
        _ -> False

driveReverse ::
    ProjectVerificationKey ->
    BrokerLink scope linkGeneration ->
    HostConfig ->
    -- | Whether this reverse is a @destroy@.
    Bool ->
    (Maybe ByteString -> PreparedGate -> LocalWork scope planId frame verb -> IO TeardownOutcome) ->
    TeardownForest scope planId frame verb ->
    (ByteString -> IO (Either ReceiverError ())) ->
    FrameExecutor scope rootPlanId executorGeneration catalogId executorFrame sessionId verb ->
    IO (Either Text ())
driveReverse key link host destroying runCoreManaged forest sendReport executor =
    eliminateTeardownProgress (nextTeardownWork forest) (const requestClose) (const requestNext)
  where
    requestNext = sendExecutorRequest executor FrameNextNode $ \exactRequest signed ->
        case responseView key exactRequest signed of
            Left failure -> pure (Left failure)
            Right ("prepared", _) -> do
                successorRef <- newIORef Nothing
                withExecutedFrameNodeKernel
                    executor
                    key
                    exactRequest
                    signed
                    ( \node own _projected _carrier predecessor -> do
                        advanced <- runStorelessReversePreparedKernel host (runCoreManaged predecessor) (reverseObservation destroying node own predecessor) forest own (executionNodeOperationKey node)
                        case advanced of
                            Left failure -> pure (Left (Text.pack (teardownErrorMessage failure)))
                            Right (successor, observation) ->
                                case reverseObservation destroying node own predecessor observation of
                                    Left failure -> pure (Left failure)
                                    Right encoded -> do
                                        writeIORef successorRef (Just successor)
                                        pure (Right encoded)
                    )
                    ( \observation -> do
                        successor <- readIORef successorRef
                        case successor of
                            Nothing -> pure (Left "reverse child: local work produced no successor")
                            Just advancedForest ->
                                withAdvancedFrameExecutorKernel executor key exactRequest signed $ \prepared ->
                                    sendExecutorRequest prepared (FrameSettleNode observation) $ \settleRequest settled ->
                                        case responseView key settleRequest settled of
                                            Right ("settled", _) ->
                                                withAdvancedFrameExecutorKernel prepared key settleRequest settled $ \advanced ->
                                                    driveReverse key link host destroying runCoreManaged advancedForest sendReport advanced
                                            Right (family, _) -> unexpected "settle-node" family
                                            Left failure -> pure (Left failure)
                    )
            Right ("descend", body) -> case reverseDescentBody body of
                Left failure -> pure (Left failure)
                Right (child, observations) ->
                    case withStorelessReverseDescentResultKernel forest child observations id of
                        Left failure -> pure (Left (Text.pack (teardownErrorMessage failure)))
                        Right advancedForest ->
                            withAdvancedFrameExecutorKernel executor key exactRequest signed $ \descending ->
                                sendExecutorRequest descending (FrameDescendResult observations) $ \resultRequest settled ->
                                    case responseView key resultRequest settled of
                                        Right ("settled", _) ->
                                            withAdvancedFrameExecutorKernel descending key resultRequest settled $ \advanced ->
                                                driveReverse key link host destroying runCoreManaged advancedForest sendReport advanced
                                        Right (family, _) -> unexpected "descend-result" family
                                        Left failure -> pure (Left failure)
            Right ("refused", detail) -> pure (Left ("reverse child: root refused NextNode: " <> decode detail))
            Right (family, _) -> unexpected "next-node" family

    requestClose = sendExecutorRequest executor FrameCloseFrame $ \closeRequest completedResponse ->
        case responseView key closeRequest completedResponse of
            Right ("frame-complete", report) ->
                withAdvancedFrameExecutorKernel executor key closeRequest completedResponse $ \completedFrame ->
                    sendExecutorRequest completedFrame FrameReceiptConfirm $ \receiptRequest receipt ->
                        case responseView key receiptRequest receipt of
                            Right ("receipt-recorded", _) ->
                                either (Left . Text.pack . receiverErrorMessage) Right <$> sendReport report
                            Right (family, _) -> unexpected "receipt-confirm" family
                            Left failure -> pure (Left failure)
            Right ("refused", detail) -> pure (Left ("reverse child: root refused CloseFrame: " <> decode detail))
            Right (family, _) -> unexpected "close-frame" family
            Left failure -> pure (Left failure)

    sendExecutorRequest active family continuation = do
        nonce <- freshNonce
        withFrameExecutorRequestKernel active family nonce $ \exactRequest -> do
            answered <- carryRaw key link exactRequest
            either (pure . Left) (continuation exactRequest) answered
    unexpected requestFamily responseFamily =
        pure (Left ("reverse child: " <> requestFamily <> " received " <> responseFamily))
    decode = TextEncoding.decodeUtf8Lenient

runProduction ::
    (ProjectCfg cfg) =>
    Maybe RegistryAuth ->
    ProjectVerificationKey ->
    FinalizedProjectSpec (Production projectId) specDigest cfg ->
    ReceivedEdge (Production projectId) brokerGeneration ->
    AuthenticatedConfigPayload (Production projectId) brokerGeneration ->
    (ByteString -> IO (Either ReceiverError ())) ->
    IO (Either Text ())
runProduction credential key finalized edge authenticated sendReport = do
    runScoped credential key finalized edge authenticated sendReport

runScoped ::
    (ProjectCfg cfg) =>
    Maybe RegistryAuth ->
    ProjectVerificationKey ->
    FinalizedProjectSpec scope specDigest cfg ->
    ReceivedEdge scope brokerGeneration ->
    AuthenticatedConfigPayload scope brokerGeneration ->
    (ByteString -> IO (Either ReceiverError ())) ->
    IO (Either Text ())
runScoped credential key finalized edge authenticated sendReport = do
    admitted <-
        withAuthenticatedConfigWire
            (finalizedProjectCodec finalized)
            authenticated
            (runConfig credential key finalized edge authenticated sendReport)
    pure $ either (Left . configWireAdmissionErrorMessage) id admitted

runConfig ::
    (ProjectCfg cfg) =>
    Maybe RegistryAuth ->
    ProjectVerificationKey ->
    FinalizedProjectSpec scope specDigest cfg ->
    ReceivedEdge scope brokerGeneration ->
    AuthenticatedConfigPayload scope brokerGeneration ->
    (ByteString -> IO (Either ReceiverError ())) ->
    VerifiedConfigWire scope configDigest configId ->
    ValidatedConfig scope specDigest configId (cfg scope) ->
    IO (Either Text ())
runConfig credential key finalized edge _authenticated sendReport wire config = do
    configPath <- siblingProjectConfigPath (Context.project context)
    rooted <-
        withCanonicalProjectRoot
            configPath
            (Text.unpack (Context.sourceRoot context))
            ( \root -> case projectPlanDrafts finalized root config of
                Left failure -> pure (Left (Text.pack (show failure)))
                Right drafts ->
                    case withVerifiedConfigHandoff
                        ProjectUp
                        (receivedEdgeHandoff edge)
                        wire
                        config
                        ( \handoff ->
                            withChildProjectPlan ProjectUp (Context.currentFrame context) handoff wire config drafts $ \_authority plan _binding -> do
                                case withCurrentFrame
                                    plan
                                    context
                                    ( \current _frame _admitted -> do
                                        configured <- hostConfig
                                        case configured of
                                            Left failure -> pure (Left failure)
                                            Right host -> openFrame credential key finalized edge host config plan current sendReport
                                    ) of
                                    Left failure -> pure (Left (Text.pack (show failure)))
                                    Right action -> action
                        ) of
                        Left failure -> pure (Left (Text.pack (handoffErrorMessage failure)))
                        Right (Left failure) -> pure (Left (Text.pack (show failure)))
                        Right (Right action) -> action
            )
    pure $ either (Left . Text.pack . show) id rooted
  where
    context = cfgContext (validatedConfigValue config)

openFrame ::
    (ProjectCfg cfg) =>
    Maybe RegistryAuth ->
    ProjectVerificationKey ->
    FinalizedProjectSpec scope specDigest cfg ->
    ReceivedEdge scope brokerGeneration ->
    HostConfig ->
    ValidatedConfig scope specDigest configId (cfg scope) ->
    ProjectPlan scope specDigest planId configId cfg ->
    CurrentFrame scope planId frame ->
    (ByteString -> IO (Either ReceiverError ())) ->
    IO (Either Text ())
openFrame credential key finalized edge host config plan current sendReport =
    withNestedRecursiveHandoffRuntimeKernel edge ProjectUp $ \runtime link -> do
        nonce <- freshNonce
        carrier <- newResourceCarrier
        activationRuntime <- newStepRuntime carrier
        replaceStepRuntimeActivationSigningService activationRuntime $ \manifestWire ->
            case activationManifestFromWire manifestWire of
                Left failure -> pure (Left (Text.pack (activationErrorMessage failure)))
                Right manifest -> do
                    signed <- linkSignActivation link manifest
                    pure (either (Left . Text.pack . relayErrorMessage) (Right . activationGrantSignature) signed)
        let opened = openWith carrier runtime link nonce
        admitted <- withProviderDependencyClientKernel edge $ \packageWires client ->
            case packageWires of
                Nothing -> fmap (either (Left . ReceiverDeclined) Right) opened
                Just admittedPackages -> case traverse admitPackage admittedPackages of
                    Left failure -> pure (Left (ReceiverDeclined failure))
                    Right _ -> do
                        seeded <-
                            traverse
                                ( \admittedPackage ->
                                    either
                                        (pure . Left)
                                        ( \scope ->
                                            seedProviderDependencyCarrierKernel
                                                carrier
                                                admittedPackage
                                                (handoffParentLineage binding)
                                                scope
                                                (fmap (either (Left . Text.pack . receiverErrorMessage) Right) . client admittedPackage)
                                        )
                                        (authenticatedScopeCommitment edge)
                                )
                                admittedPackages
                        case sequence seeded of
                            Left failure -> pure (Left (ReceiverDeclined failure))
                            Right _ -> fmap (either (Left . ReceiverDeclined) Right) opened
        pure (either (Left . Text.pack . receiverErrorMessage) (const (Right ())) admitted)
  where
    frame = Context.currentFrame (cfgContext (validatedConfigValue config))
    planDigest = stablePlanSnapshotDigest (renderSnapshot plan)
    local =
        [ plannedNode planned
        | planned <- NonEmpty.toList (forward plan)
        , plannedStepFrameId planned == frame
        ]
    -- The authenticated edge, not the package, decides whom a parent-selected
    -- package may serve; every mismatch refuses before the frame executor opens.
    admitPackage packageWire = do
        scope <- authenticatedScopeCommitment edge
        requireProviderDependencyPackageAdmissionKernel
            (handoffParentLineage binding)
            scope
            (handoffParentFrame binding)
            frame
            (planDescentEdges plan)
            (planNodeDependencies plan)
            packageWire
    binding = verifiedHandoffBinding (receivedEdgeHandoff edge)
    openWith carrier runtime link nonce =
        withLifecycleChildOpeningKernel runtime key nonce (carry key link) $ \request signedOpened ->
            withOpenedFrameExecutorForPlanKernel
                key
                (receivedEdgeAuthenticatedRootScope edge)
                ProjectUp
                frame
                planDigest
                [node | (node, _, _) <- local]
                carrier
                request
                signedOpened
                (\executor -> drive credential key runtime link host finalized config plan current carrier (handoffParentLineage binding ++ [(frame, planDigest)]) local [] 0 Nothing executor sendReport)

drive ::
    (ProjectCfg cfg) =>
    Maybe RegistryAuth ->
    ProjectVerificationKey ->
    RecursiveHandoffRuntime scope linkGeneration VerbUp ->
    BrokerLink scope linkGeneration ->
    HostConfig ->
    FinalizedProjectSpec scope specDigest cfg ->
    ValidatedConfig scope specDigest configId (cfg scope) ->
    ProjectPlan scope specDigest planId configId cfg ->
    CurrentFrame scope planId currentFrame ->
    ResourceCarrier scope planId ->
    [(Text, Text)] ->
    [(ExecutionNode, Step, PlannedStep scope planId configId (cfg scope))] ->
    [Text] ->
    Int ->
    Maybe Text ->
    FrameExecutor scope planId executorGeneration catalogId frame sessionId VerbUp ->
    (ByteString -> IO (Either ReceiverError ())) ->
    IO (Either Text ())
drive credential key runtime link host finalized config plan current carrier lineage local completed descended failed executor sendReport
    | failed /= Nothing = requestClose
    -- A genuinely empty frame closes at once: the root opened it already settled.
    | length completed == length local && descended == length childFrames = requestClose
    | otherwise = requestNext
  where
    childFrames = [child | (parent, child, _) <- topologyDescentEdges (topology plan), parent == frameName]
    frameName = Context.currentFrame (cfgContext (validatedConfigValue config))
    requestNext = case nextRequestFamily of
        Left failure -> pure (Left failure)
        Right family -> sendExecutorRequest executor family receiveNext

    nextRequestFamily = case drop (length completed) local of
        (_, _, planned) : _ ->
            case LifecyclePlan.preflightDeclaredPlannedStepKernel planned host of
                Nothing -> Right FrameNextNode
                Just proposed -> do
                    effect <- proposed
                    pure (LifecyclePlan.withPlannedEffectProposalKernel effect (\_ _ -> FrameNextNodeEffect))
        [] -> Right FrameNextNode

    receiveNext exactRequest signed =
        case responseView key exactRequest signed of
            Left failure -> pure (Left failure)
            Right ("prepared", nodeBytes) ->
                case TextEncoding.decodeUtf8' nodeBytes of
                    Left _ -> pure (Left "forward child: Prepared names a non-UTF-8 operation")
                    Right operation ->
                        withVerifiedFramePreparedGatesKernel executor key exactRequest signed Nothing $ \packages ->
                            withAdvancedFrameExecutorKernel executor key exactRequest signed $ \prepared -> do
                                continuation <- newMVar (prepared, packages)
                                withExecutedFrameNodeKernel executor key exactRequest signed (runLocal operation continuation) $ \observation -> do
                                    (latest, _) <- readMVar continuation
                                    settleLocal latest operation observation
            Right ("descend", body) ->
                withAdvancedFrameExecutorKernel executor key exactRequest signed $ \descending -> do
                    nested <- runNested body
                    sendExecutorRequest descending (FrameDescendResult (descentObservation nested)) $ \resultRequest settled ->
                        case responseView key resultRequest settled of
                            Right ("settled", _) ->
                                withAdvancedFrameExecutorKernel descending key resultRequest settled $ \advanced ->
                                    case nested of
                                        Left failure -> drive credential key runtime link host finalized config plan current carrier lineage local completed (descended + 1) (Just failure) advanced sendReport
                                        Right () -> drive credential key runtime link host finalized config plan current carrier lineage local completed (descended + 1) Nothing advanced sendReport
                            Right (family, _) -> unexpected "descend-result" family
                            Left failure -> pure (Left failure)
            Right ("refused", detail) -> pure (Left ("forward child: root refused NextNode: " <> decode detail))
            Right (family, _) -> unexpected "next-node" family

    requestClose = sendExecutorRequest executor FrameCloseFrame $ \closeRequest completedResponse ->
        case responseView key closeRequest completedResponse of
            Right ("frame-complete", report) ->
                withAdvancedFrameExecutorKernel executor key closeRequest completedResponse $ \completedFrame ->
                    sendExecutorRequest completedFrame FrameReceiptConfirm $ \receiptRequest receipt ->
                        case responseView key receiptRequest receipt of
                            Right ("receipt-recorded", _) ->
                                sendReport report >>= \sent ->
                                    pure $
                                        either (Left . Text.pack . receiverErrorMessage) (const (maybe (Right ()) Left failed)) sent
                            Right (family, _) -> unexpected "receipt-confirm" family
                            Left failure -> pure (Left failure)
            Right ("refused", detail) -> pure (Left ("forward child: root refused CloseFrame: " <> decode detail))
            Right (family, _) -> unexpected "close-frame" family
            Left failure -> pure (Left failure)

    settleLocal prepared operation observation =
        sendExecutorRequest prepared (FrameSettleNode observation) $ \settleRequest settled ->
            case responseView key settleRequest settled of
                Right ("settled", _) ->
                    withAdvancedFrameExecutorKernel prepared key settleRequest settled $ \advanced ->
                        case nodeObservationFailure observation of
                            Left failure -> pure (Left failure)
                            Right observedFailure ->
                                drive credential key runtime link host finalized config plan current carrier lineage local (operation : completed) descended observedFailure advanced sendReport
                Right (family, _) -> unexpected "settle-node" family
                Left failure -> pure (Left failure)

    sendExecutorRequest ::
        FrameExecutor requestScope requestPlan requestGeneration requestCatalog requestFrame requestSession VerbUp ->
        FrameRequest ->
        (ByteString -> ByteString -> IO (Either Text result)) ->
        IO (Either Text result)
    sendExecutorRequest activeExecutor family continue = do
        nonce <- freshNonce
        withFrameExecutorRequestKernel activeExecutor family nonce $ \exactRequest -> do
            answered <- carryRaw key link exactRequest
            either (pure . Left) (continue exactRequest) answered

    prepareSuccessor resources continuation prior phase digest =
        modifyMVarMasked continuation $ \state@(prepared, retained) ->
            case [package | (gate, package) <- retained, gate == prior] of
                [package] -> do
                    let operation = preparedGateOperation prior
                    observationResource <- case preparedGateEffect prior of
                        Just (GateUnknownPhase currentPhase, _)
                            | currentPhase == effectBindingPendingPhase ->
                                pure (Right Nothing)
                        _ -> (\carried -> settlementFor carried operation) <$> readCarriedResources resources
                    let successorBody = do
                            settlement <- observationResource
                            observation <-
                                renderRootedNodeObservationKernel
                                    (RootedNodeObservation operation True "" [RootedProjectedObservation operation True settlement])
                            proposal <- renderEffectProposalsKernel [(GateOperationKey operation, GateUnknownPhase phase, GateCallDigest digest)]
                            renderRootedEffectSuccessorBodyKernel (childConfigDigest package) observation proposal
                    advanced <- case successorBody of
                        Left failure -> pure (Left failure)
                        Right body ->
                            sendExecutorRequest prepared (FrameSettleNode body) $ \request response ->
                                withVerifiedFramePreparedGatesKernel prepared key request response (Just retained) $ \updated ->
                                    case [gate | (gate, _) <- updated, preparedGateOperation gate == operation] of
                                        [successor]
                                            | preparedGateFence successor == preparedGateFence prior
                                            , preparedGateSupersessionGeneration successor == preparedGateSupersessionGeneration prior
                                            , preparedGateAttempt successor > preparedGateAttempt prior
                                            , preparedGateJournalVersion successor > preparedGateJournalVersion prior ->
                                                withAdvancedFrameExecutorKernel prepared key request response $ \next ->
                                                    pure (Right (next, updated, successor))
                                        _ -> pure (Left "forward child: the signed successor does not advance the live gate")
                    pure $ case advanced of
                        Left failure -> (state, Left failure)
                        Right (next, updated, successor) -> ((next, updated), Right successor)
                _ -> pure (state, Left "forward child: the effect successor has a stale gate")

    settlementFor resources operation =
        case filter ((== operation) . carriedResourceKey) resources of
            [] -> Right Nothing
            [resource] -> case carriedResourceSettlement resource of
                Nothing -> Left "forward child: managed resource has no durable settlement"
                Just (CarriedFrame frame, expected, bytes) -> Right (Just (frame, expected, bytes))
            _ -> Left "forward child: duplicate carried resource settlement"

    runLocal operation continuation node own projected runtimeCarrier _predecessor =
        case [(step, planned) | (candidate, step, planned) <- local, candidate == node] of
            [(step, planned)] -> do
                stepRuntime <- newStepRuntime runtimeCarrier
                setStepRuntimeOwnGate stepRuntime own
                mapM_ (openStepRuntimeGate stepRuntime) projected
                let execution =
                        installStepEffectSuccessorKernel
                            (prepareSuccessor runtimeCarrier continuation)
                            (stepExecutionFor plan host stepRuntime planned)
                result <- tryAny (runStep step execution)
                let (succeeded, detail) = case result of
                        Right observed -> (observationSucceeded observed, observationDetail observed)
                        Left exception -> case fromException exception of
                            Just (SafetyRefusal reason) -> (False, observationDetail (StepRefused (Text.pack reason)))
                            Nothing -> (False, Text.pack (displayException exception))
                taken <- stepRuntimeTakenGates stepRuntime
                available <- stepRuntimeOpenGates stepRuntime
                resources <- readCarriedResources runtimeCarrier
                let evidence projectionKey =
                        let takenMatches = filter ((== projectionKey) . preparedGateOperation) taken
                            availableMatches = filter ((== projectionKey) . preparedGateOperation) available
                         in case (takenMatches, availableMatches) of
                                ([_], []) -> RootedProjectedObservation projectionKey True <$> settlementFor resources projectionKey
                                ([], [_]) -> Right (RootedProjectedObservation projectionKey False Nothing)
                                _ -> Left "forward child: projected gate state does not match the node"
                pure $ do
                    ownSettlement <- settlementFor resources operation
                    projectedEvidence <- traverse evidence (executionNodeProjectedKeys node)
                    let ownEvidence = RootedProjectedObservation operation True ownSettlement
                    renderRootedNodeObservationKernel
                        (RootedNodeObservation operation succeeded detail (ownEvidence : projectedEvidence))
            _ -> pure (Left "forward child: the prepared node is not uniquely present in the local plan")

    unexpected requestFamily responseFamily =
        pure (Left ("forward child: " <> requestFamily <> " received " <> responseFamily))
    decode = TextEncoding.decodeUtf8Lenient

    runNested body =
        case drop descended childFrames of
            nextChild : _
                | TextEncoding.decodeUtf8' body == Right nextChild ->
                    withImmediateTargetAtKernel
                        (Just (ChildFrameId nextChild))
                        finalized
                        plan
                        current
                        (cfgContext (validatedConfigValue config))
                        ( \_targetPlan _binding _targetCurrent _childContext _parent _child _raw route payload _configDigest _payloadDigest projected ->
                            withNestedForwardLifecycleProcessRouteKernel
                                runtime
                                route
                                (withLineage projected)
                                ProjectUp
                                (targetBinary route)
                                credential
                                ( \processRoute ->
                                    withCarriedProviderDependencyFromCarrierKernel
                                        host
                                        link
                                        processRoute
                                        1
                                        (withLineage projected)
                                        payload
                                        carrier
                                        (subtreeKeys nextChild)
                                )
                        )
            _ -> pure (Left "forward child: Descend names another admitted child frame")

    subtreeKeys = subtreeDependencyKeysKernel (planDescentEdges plan) (planNodeDependencies plan)

    -- The projected input names no lineage; the edge this frame was admitted on
    -- does, and the frame's own digest completes it for the next descent.
    withLineage projected = projected{requestedParentLineage = lineage}

    targetBinary :: LiftContext -> Text
    targetBinary route = case liftLayers route of
        [ViaContainer _] -> Text.empty
        _ -> "/usr/local/bin/" <> Context.binary (cfgContext (validatedConfigValue config))

    descentObservation (Right ()) =
        frameWire "hostbootstrap/forward-descent-result/v1" <> frameWire "succeeded"
    descentObservation (Left failure) =
        frameWire "hostbootstrap/forward-descent-result/v1"
            <> frameWire "failed"
            <> frameWire (TextEncoding.encodeUtf8 failure)

nodeObservationFailure :: ByteString -> Either Text (Maybe Text)
nodeObservationFailure raw = do
    RootedNodeObservation _ succeeded detail _ <- readRootedNodeObservationKernel raw
    pure (if succeeded then Nothing else Just detail)

-- | The plan's descent edges, each as its parent and child frame.
planDescentEdges :: ProjectPlan scope specDigest planId configId cfg -> [(Text, Text)]
planDescentEdges plan = [(parent, child) | (parent, child, _) <- topologyDescentEdges (topology plan)]

-- | Each planned node's frame with the operation keys it depends on.
planNodeDependencies :: ProjectPlan scope specDigest planId configId cfg -> [(Text, [Text])]
planNodeDependencies plan =
    [ (plannedStepFrameId planned, map fst (executionNodeDependencies node))
    | planned <- NonEmpty.toList (forward plan)
    , let (node, _, _) = plannedNode planned
    ]

plannedNode :: PlannedStep scope planId configId config -> (ExecutionNode, Step, PlannedStep scope planId configId config)
plannedNode planned =
    ( ExecutionNode
        { executionNodeOperationKey = key
        , executionNodeFrame = plannedStepFrameId planned
        , executionNodeDependencies =
            [ (Text.pack (operationKeyText dependency), frame)
            | (dependency, frame) <- plannedStepDependencyOperations planned
            ]
        , executionNodeProjectedKeys =
            map (Text.pack . operationKeyText) (plannedStepProjectedOperationKeys planned)
        , executionNodeChartWorkload = Nothing
        }
    , step
    , planned
    )
  where
    step = plannedStepStepKernel planned
    key = Text.pack (operationKeyText (plannedStepOperationKey planned))

responseView :: ProjectVerificationKey -> ByteString -> ByteString -> Either Text (Text, ByteString)
responseView key request signed = do
    response <- either (Left . Text.pack . handoffErrorMessage) Right (withVerifiedRootedLifecycleResponse key request signed id)
    pure
        ( withCheckedRootedLifecycleResponseKernel
            response
            (\_ _ _ _ _ _ -> ("opened", ByteString.empty))
            (\_ _ _ _ _ _ node _ _ _ _ -> ("prepared", node))
            (\_ _ _ _ _ _ body _ -> ("descend", body))
            (\_ _ _ _ _ _ body _ -> ("settled", body))
            (\_ _ _ _ _ _ body _ -> ("frame-complete", body))
            (\_ _ _ _ _ _ completion _ -> ("receipt-recorded", TextEncoding.encodeUtf8 (predecessorDigestText completion)))
            (\_ _ _ _ _ _ detail _ -> ("refused", TextEncoding.encodeUtf8 detail))
        )

carry ::
    ProjectVerificationKey ->
    BrokerLink scope brokerGeneration ->
    ByteString ->
    IO (Either Text ByteString)
carry = carryRaw

carryRaw ::
    ProjectVerificationKey ->
    BrokerLink scope brokerGeneration ->
    ByteString ->
    IO (Either Text ByteString)
carryRaw key link request = do
    answered <- receiveRootedLifecycleResponseThroughLink key link request
    pure (either (Left . Text.pack . relayErrorMessage) (Right . renderRootedLifecycleResponse) answered)

freshNonce :: IO ByteString
freshNonce = getRandomBytes 32

hostConfig :: IO (Either Text HostConfig)
hostConfig = do
    detected <- detect
    case detected of
        Left failure -> pure (Left (Text.pack failure))
        Right substrate -> Right <$> buildHostConfig substrate
