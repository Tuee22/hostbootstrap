{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE ScopedTypeVariables #-}

{- | The exact current-frame chain interpreter.

The interpreter consumes the non-empty 'HostBootstrap.ProjectPlan.forward'
projection of one admitted project plan.  Its command authority and lifecycle
cursor share the plan, frame, broker, verb, and phase indices, so the operation
session cannot silently allocate a second broker generation or run a node from
another admission.  Descent is read from that plan's 'DerivedTopology'; it is
not reconstructed from steps or accepted as a second caller-supplied graph.
-}
module HostBootstrap.Chain (
    renderChain,
    renderChainPreview,
    nextFrameAfter,
    runChainFromFrameWithDescentFailure,
)
where

import Control.Concurrent.MVar (modifyMVarMasked, newMVar, readMVar)
import Control.Exception.Safe (displayException, throwIO, tryAny)
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.List (partition)
import Data.List.NonEmpty (NonEmpty)
import qualified Data.List.NonEmpty as NonEmpty
import Data.Text (Text)
import qualified Data.Text as Text
import HostBootstrap.Authority (
    CommandAuthority,
    ExecutePhase,
    VerbUp,
    brokerEpochWord,
    commandAuthorityEpoch,
    commandAuthorityFrame,
    commandAuthorityInvocation,
    invocationIdText,
 )
import HostBootstrap.Chain.EntryPolicy (validateCurrentFrameEntry)
import HostBootstrap.Config.Class (ProjectCfg)
import HostBootstrap.HostConfig (HostConfig)
import HostBootstrap.Lifecycle.Execution (
    stepExecutionFrame,
    stepExecutionOperationKey,
    stepExecutionPlanDigest,
    stepExecutionProjectedOperations,
 )
import HostBootstrap.Lifecycle.Execution.Internal (
    CarriedFrame (..),
    ResourceCarrier,
    carriedResourceKey,
    carriedResourceSettlement,
    installStepEffectSuccessorKernel,
    newResourceCarrier,
    newStepRuntime,
    openStepRuntimeGate,
    readCarriedResources,
    setStepRuntimeOwnGate,
    stepRuntimeCarrier,
    stepRuntimeOpenGates,
    stepRuntimeTakenGates,
 )
import HostBootstrap.Lifecycle.Mode (
    LifecycleCursor,
    lifecycleCursorFrame,
    lifecycleCursorMatchesCommandAuthority,
    validateCurrentLifecycleCursor,
    withLifecyclePrepareEntry,
 )
import HostBootstrap.Lifecycle.Plan (preflightDeclaredPlannedStepKernel, withPlannedEffectProposalKernel)
import HostBootstrap.Lifecycle.Prepared.Internal (
    GateCallDigest (GateCallDigest),
    GateOperationKey (GateOperationKey),
    GateUnknownPhase (GateUnknownPhase),
    effectBindingPendingPhase,
    isConcreteEffectPhase,
    managedPhaseCoordinates,
    preparedGateEffect,
    readEffectProposalsKernel,
 )
import HostBootstrap.Lifecycle.ResourceRecord (
    resourceRecordKeyKernel,
    retireSupersededReleaseKernel,
    verifyReacquiredResourceSuccessorKernel,
    verifyRecordedResourcePhaseSuccessorKernel,
 )
import HostBootstrap.Lifecycle.Session (
    FenceEpoch,
    IntentOrigin (NoHistory),
    OperationSession,
    ProjectPermit,
    SessionError (..),
    acknowledgeOutcome,
    closeOperationSession,
    establishInitialFence,
    isOutcomeUnknownPhase,
    openOperationSession,
    openProjectJournal,
    preparedGateOperation,
    recoverAbandonedSessions,
    registerOperationIntent,
    sessionErrorMessage,
    withOperationAdvance,
    withPreparedGate,
    withPreparedGateForEffect,
    withPreparedGateSuccessorForEffect,
    withStepPreparedGate,
 )
import HostBootstrap.Lift (
    LiftContext,
    SelfRef,
 )
import HostBootstrap.ProjectPlan (
    DerivedTopology,
    PlannedStep,
    PlannedStepObservation,
    ProjectPlan,
    forward,
    operationKeyText,
    plannedStepFrameId,
    plannedStepLabel,
    plannedStepObservationDetail,
    plannedStepObservationSucceeded,
    plannedStepOperationKey,
    plannedStepProjectedOperationKeys,
    plannedStepRunsAfterHandoff,
    renderSnapshot,
    runPlannedStep,
    stablePlanSnapshotDigest,
    topology,
    topologyDescentEdges,
    topologyDescentFrom,
    topologyFrameOrder,
 )
import HostBootstrap.Protected (
    Expectation (ExpectAbsent, ExpectVersion),
    ProtectedRecord (protectedRecordBytes, protectedRecordVersion),
    ProtectedSession,
    ProtectedStore,
    compareAndSwapProtectedRecord,
    mkRecordKey,
    protectedErrorMessage,
    readProtectedRecord,
    withProtectedEntry,
 )
import HostBootstrap.Reconcile (stepExecutionFor)

{- | Render the exact non-empty forward projection in its admitted order.

This is the same projection from which 'runChainFromFrameWithDescentFailure' selects its
current-frame segment.  It never opens another plan or reads the hidden raw
step representation.
-}
renderChain ::
    ProjectPlan scope specDigest planId configId cfg ->
    String
renderChain plan = renderChainPreview (orderedProjection plan)

{- | Render a forward projection in its order. 'renderChain' renders an
admitted plan's own projection through it, and @project up --dry-run@ renders
the projection an admission would build, so the two agree line for line.
-}
renderChainPreview :: NonEmpty (PlannedStep scope planId configId config) -> String
renderChainPreview planned =
    unlines
        ( zipWith
            (\number step -> show number ++ ". " ++ renderPlannedStep step)
            [1 :: Int ..]
            (NonEmpty.toList planned)
        )

{- | The exact child frame and lift context derived for a current frame.

The topology itself carries the plan indices.  A missing result means either
the innermost frame or a descriptive frame absent from that topology; the
effectful entry distinguishes those cases before interpreting anything.
-}
nextFrameAfter ::
    DerivedTopology scope planId ->
    Text ->
    Maybe (Text, LiftContext)
nextFrameAfter = topologyDescentFrom

-- | Durable phase published before a node effect is attempted.
unknownStepPhase :: Text
unknownStepPhase = "EffectOutcomeUnknown"

-- | Durable settled phase selected from the node's definite observation.
settledPhaseFor :: PlannedStepObservation scope planId configId -> Text
settledPhaseFor observation
    | plannedStepObservationSucceeded observation = "Committed"
    | otherwise = "StepObservedTerminal"

{- | Retain the exact operation prefix whose durable Prepared gates were
published before a failed forward interpretation. The two operation lists are
identical at this boundary: none has yet been admitted for unwind settlement.
-}
runChainFromFrameWithDescentFailure ::
    forall scope specDigest planId configId cfg frame brokerGeneration.
    (ProjectCfg cfg) =>
    HostConfig ->
    SelfRef ->
    ProtectedStore ->
    ProjectPlan scope specDigest planId configId cfg ->
    CommandAuthority scope planId frame brokerGeneration VerbUp ExecutePhase ->
    LifecycleCursor scope planId frame brokerGeneration VerbUp ExecutePhase ->
    (ResourceCarrier scope planId -> Text -> Text -> LiftContext -> IO (Either String ())) ->
    IO (Either (String, [Text], [Text]) ())
runChainFromFrameWithDescentFailure cfg _self store plan authority cursor runDescent = do
    reachedRef <- newIORef []
    outcome <-
        runChainFromFrameWithDescentObserved
            cfg
            store
            plan
            authority
            cursor
            runDescent
            (modifyIORef' reachedRef . appendNew)
    case outcome of
        Right () -> pure (Right ())
        Left failure -> do
            reached <- readIORef reachedRef
            pure (Left (failure, reached, reached))
  where
    appendNew observed retained = retained <> filter (`notElem` retained) observed

runChainFromFrameWithDescentObserved ::
    forall scope specDigest planId configId cfg frame brokerGeneration.
    (ProjectCfg cfg) =>
    HostConfig ->
    ProtectedStore ->
    ProjectPlan scope specDigest planId configId cfg ->
    CommandAuthority scope planId frame brokerGeneration VerbUp ExecutePhase ->
    LifecycleCursor scope planId frame brokerGeneration VerbUp ExecutePhase ->
    (ResourceCarrier scope planId -> Text -> Text -> LiftContext -> IO (Either String ())) ->
    ([Text] -> IO ()) ->
    IO (Either String ())
runChainFromFrameWithDescentObserved cfg store plan authority cursor runDescent onReached =
    case admittedCurrentFrame of
        Left failure -> pure (Left failure)
        Right currentNodes -> do
            opened <- openChainJournal
            case opened of
                Left failure -> pure (Left failure)
                Right (session, fence, permit) -> do
                    carrier <- newResourceCarrier
                    interpret currentNodes carrier session fence permit
  where
    current = commandAuthorityFrame authority
    derivedTopology = topology plan
    planDigest = stablePlanSnapshotDigest (renderSnapshot plan)
    commandEpoch = commandAuthorityEpoch authority
    invocationIdentity = invocationIdText (commandAuthorityInvocation authority)
    sessionIdentity =
        Text.concat
            [ "chain-"
            , Text.pack (show (brokerEpochWord commandEpoch))
            , "-"
            , Text.take 12 (Text.drop 8 invocationIdentity)
            ]

    admittedCurrentFrame = do
        validateEvidence
        currentFrameProjection plan current

    validateEvidence =
        validateCurrentFrameEntry
            authority
            store
            (lifecycleCursorMatchesCommandAuthority authority cursor)
            (lifecycleCursorFrame cursor)
            (fmap fst (topologyFrameOrder derivedTopology))

    openChainJournal ::
        IO
            ( Either
                String
                ( OperationSession scope planId
                , FenceEpoch scope planId
                , ProjectPermit scope planId
                )
            )
    openChainJournal = inPrepareEntry current $ \protected -> do
        swept <- recoverAbandonedSessions protected planDigest
        case swept of
            Left failure -> pure (Left failure)
            Right _ -> do
                journal <- openProjectJournal protected planDigest
                case journal of
                    Left failure -> pure (Left failure)
                    Right initial -> do
                        started <-
                            openOperationSession
                                protected
                                commandEpoch
                                planDigest
                                sessionIdentity
                                initial
                        case started of
                            Left failure -> pure (Left failure)
                            Right (session, afterOpen) -> do
                                settled <- establishInitialFence protected afterOpen 1
                                case settled of
                                    Left failure -> pure (Left failure)
                                    Right fence -> pure (Right (session, fence, afterOpen))

    registerAll _ _ permit [] = pure (Right permit)
    registerAll protected session permit (operation : rest) = do
        registered <- registerOperationIntent protected session operation NoHistory permit
        case registered of
            Left failure -> pure (Left failure)
            Right next -> registerAll protected session next rest

    interpret currentNodes carrier session fence permit = do
        let (preHandoff, postHandoff) =
                partition (not . plannedStepRunsAfterHandoff) (NonEmpty.toList currentNodes)
        preRan <- runPlanSteps carrier session fence permit preHandoff
        case preRan of
            Left failure -> pure (Left failure)
            Right afterPre -> descendInto carrier session fence afterPre postHandoff children
      where
        children = [(child, route) | (parent, child, route) <- topologyDescentEdges derivedTopology, parent == current]

    runPlanSteps _ _ _ permit [] = pure (Right permit)
    runPlanSteps carrier session fence permit (planned : rest) = do
        runtime <- newStepRuntime carrier
        let execution = stepExecutionFor plan cfg runtime planned
        ran <- runNode session fence permit planned execution runtime
        case ran of
            Left failure -> pure (Left failure)
            Right (observation, afterNode)
                | plannedStepObservationSucceeded observation ->
                    runPlanSteps carrier session fence afterNode rest
                | otherwise -> do
                    closed <- closeAfterNode session afterNode
                    case closed of
                        Left failure -> pure (Left failure)
                        Right _ -> do
                            putStrLn ("  " ++ renderRow planned observation)
                            pure (Left ("project up: " ++ renderRow planned observation))

    runNode session fence permit planned original runtime =
        case traverse (>>= decodePreflight) (preflightDeclaredPlannedStepKernel planned cfg) of
            Left failure -> pure (Left (Text.unpack failure))
            Right effects -> do
                prepared <- prepareNode session fence permit planned original runtime effects
                case prepared of
                    Left failure -> pure (Left failure)
                    Right initial -> executeNode session fence planned original runtime effects initial

    decodePreflight proposal = withPlannedEffectProposalKernel proposal $ \_ _ bytes -> do
        effects <- readEffectProposalsKernel bytes
        if all (\(_, GateUnknownPhase phase, _) -> isOutcomeUnknownPhase phase) effects
            then Right effects
            else Left "project up: the declared effect does not identify an unknown phase"

    prepareNode session fence permit planned execution runtime effects =
        inPrepareEntry (stepExecutionFrame execution) $ \protected -> do
            registered <- registerAll protected session permit (nodeOperationKeys planned)
            case registered of
                Left failure -> pure (Left failure)
                Right afterRegistration ->
                    openProjections protected session commandEpoch fence runtime effects afterRegistration (projectedKeysOf planned) $ \afterProjections ->
                        let retain gate next = do
                                setStepRuntimeOwnGate runtime gate
                                pure (Right (gate, next))
                            operation = stepExecutionOperationKey execution
                         in case effects of
                                Nothing -> withStepPreparedGate protected session commandEpoch fence execution unknownStepPhase afterProjections retain
                                Just declared
                                    | stepExecutionPlanDigest execution /= planDigest ->
                                        pure (Left (SessionStepPlanMismatch planDigest (stepExecutionPlanDigest execution)))
                                    | otherwise ->
                                        withDeclaredGate protected session commandEpoch fence operation declared afterProjections retain

    withDeclaredGate protected session epoch fence operation effects permit use =
        case [(phase, digest) | (GateOperationKey key, GateUnknownPhase phase, GateCallDigest digest) <- effects, key == operation] of
            [(phase, digest)] ->
                withPreparedGateForEffect protected session epoch fence operation phase digest permit use
            _ -> pure (Left (SessionPreparedGateMismatch "declared effect does not identify the operation"))

    prepareSuccessor execution runtime session fence latest prior phase digest =
        modifyMVarMasked latest $ \state@(retained, permit) -> do
            let operation = preparedGateOperation prior
                own = operation == stepExecutionOperationKey execution
            priorIsCurrent <-
                if own
                    then pure (prior == retained)
                    else elem prior <$> stepRuntimeTakenGates runtime
            case preparedGateEffect prior of
                Just (GateUnknownPhase priorPhase, GateCallDigest priorDigest)
                    | priorIsCurrent
                    , acceptsSuccessor execution own priorPhase phase
                    , digest /= priorDigest
                    , not (Text.null digest || Text.any (== '\t') digest) -> do
                        result <- inPrepareEntry (stepExecutionFrame execution) $ \protected -> do
                            persisted <-
                                if priorPhase == effectBindingPendingPhase
                                    then pure (Right ())
                                    else persistCarriedSettlement protected runtime operation (managedSuccessorPhases phase)
                            case persisted of
                                Left failure -> pure (Left failure)
                                Right () ->
                                    withPreparedGateSuccessorForEffect protected session commandEpoch fence prior phase digest permit $ \gate next ->
                                        pure (Right (gate, next))
                        pure $ case result of
                            Left failure -> (state, Left (Text.pack failure))
                            Right (gate, next) -> ((if own then gate else retained, next), Right gate)
                _ -> pure (state, Left "project up: the successor must name a live gate and a distinct effect")

    acceptsSuccessor execution own priorPhase phase
        | priorPhase == effectBindingPendingPhase = isConcreteEffectPhase phase
        | otherwise =
            own
                && null (stepExecutionProjectedOperations execution)
                && priorPhase == "ReservationOutcomeUnknown"
                && acceptsManagedSuccessor phase

    acceptsManagedSuccessor phase = case managedPhaseCoordinates (GateUnknownPhase phase) of
        Right (Just _) -> True
        Right Nothing -> phase == "PhaseEffectOutcomeUnknown"
        Left _ -> False

    managedSuccessorPhases phase =
        either (const Nothing) id (managedPhaseCoordinates (GateUnknownPhase phase))

    executeNode session fence planned original runtime effects initial = do
        latest <- newMVar initial
        let execution = case effects of
                Just _ ->
                    installStepEffectSuccessorKernel (prepareSuccessor original runtime session fence latest) original
                _ -> original
        onReached (nodeOperationKeys planned)
        attempted <- tryAny (runPlannedStep planned execution)
        (gate, afterPrepare) <- readMVar latest
        case attempted of
            Left exception -> do
                -- A synchronous callback failure is a definite terminal
                -- observation by this still-live interpreter.  Settle the
                -- prepared gates before propagating the original exception;
                -- otherwise an ordinary command failure is indistinguishable
                -- from a process crash and strands EffectOutcomeUnknown.
                settled <- tryAny (settleNode True runtime session gate afterPrepare "StepObservedTerminal")
                case settled of
                    Left failure ->
                        pure (callbackCleanupFailure planned exception "terminal settlement" (displayException failure))
                    Right (Left failure) ->
                        pure (callbackCleanupFailure planned exception "terminal settlement" failure)
                    Right (Right advance) ->
                        withOperationAdvance advance $ \_ afterNode -> do
                            closed <- tryAny (closeAfterNode session afterNode)
                            case closed of
                                Left failure ->
                                    pure (callbackCleanupFailure planned exception "session close" (displayException failure))
                                Right (Left failure) ->
                                    pure (callbackCleanupFailure planned exception "session close" failure)
                                Right (Right _) -> throwIO exception
            Right observation -> do
                attemptedSettlement <-
                    tryAny
                        ( settleNode
                            (not (plannedStepObservationSucceeded observation))
                            runtime
                            session
                            gate
                            afterPrepare
                            (settledPhaseFor observation)
                        )
                pure $ case attemptedSettlement of
                    Left failure ->
                        Left
                            ( "settling the prepared project step raised an exception: "
                                ++ displayException failure
                            )
                    Right settled -> case settled of
                        Left failure -> Left failure
                        Right advance ->
                            Right (withOperationAdvance advance (\() afterNode -> (observation, afterNode)))

    callbackCleanupFailure planned exception stage failure =
        Left
            ( "prepared project step callback for "
                ++ operationKeyText (plannedStepOperationKey planned)
                ++ " raised an exception: "
                ++ displayException exception
                ++ "; "
                ++ stage
                ++ " failed: "
                ++ failure
            )

    settleNode includeOpen runtime session gate afterPrepare phase =
        inEntry $ \protected -> do
            taken <- stepRuntimeTakenGates runtime
            available <- if includeOpen then stepRuntimeOpenGates runtime else pure []
            settleProjections
                protected
                session
                runtime
                phase
                (taken <> available)
                afterPrepare
                ( \afterTaken ->
                    persistThenAcknowledge
                        protected
                        session
                        runtime
                        gate
                        phase
                        ()
                        afterTaken
                )

    closeAfterNode session permit =
        inEntry (\protected -> closeOperationSession protected session permit)

    openProjections _ _ _ _ _ _ permit [] use = use permit
    openProjections protected session epoch fence runtime effects permit (operation : rest) use =
        let continue gate next = do
                openStepRuntimeGate runtime gate
                openProjections protected session epoch fence runtime effects next rest use
         in case effects of
                Nothing -> withPreparedGate protected session epoch fence operation unknownStepPhase permit continue
                Just declared -> withDeclaredGate protected session epoch fence operation declared permit continue

    settleProjections _ _ _ _ [] permit use = use permit
    settleProjections protected session runtime phase (projected : rest) permit use = do
        acknowledged <-
            persistThenAcknowledge
                protected
                session
                runtime
                projected
                phase
                ()
                permit
        case acknowledged of
            Left failure -> pure (Left failure)
            Right advance ->
                withOperationAdvance
                    advance
                    (\() next -> settleProjections protected session runtime phase rest next use)

    persistThenAcknowledge protected session runtime gate phase result permit
        | Just (GateUnknownPhase recordedPhase, _) <- preparedGateEffect gate
        , recordedPhase == effectBindingPendingPhase =
            acknowledgeOutcome protected session gate phase result permit
        | otherwise = do
            persisted <- persistCarriedSettlement protected runtime (preparedGateOperation gate) Nothing
            case persisted of
                Left failure -> pure (Left failure)
                Right () -> acknowledgeOutcome protected session gate phase result permit

    persistCarriedSettlement protected runtime operation retainedPhases = do
        carried <- readCarriedResources (stepRuntimeCarrier runtime)
        case filter ((== operation) . carriedResourceKey) carried of
            [] -> pure (Right ())
            [resource] -> case carriedResourceSettlement resource of
                Nothing -> pure (Left (SessionPreparedGateMismatch "managed resource has no durable settlement"))
                Just (CarriedFrame frame, expected, bytes) -> writeStableMember protected frame operation expected bytes retainedPhases
            _ -> pure (Left (SessionPreparedGateMismatch "duplicate carried resource settlement"))

    writeStableMember protected frame resource expected bytes retainedPhases =
        case resourceRecordKey planDigest frame resource of
            Left failure -> pure (Left failure)
            Right key -> do
                observed <- readProtectedRecord protected key
                case observed of
                    Left failure -> pure (Left (SessionStoreFailure failure))
                    Right Nothing -> case expected of
                        Just _ -> pure (Left (SessionPreparedGateMismatch "missing resource settlement predecessor"))
                        Nothing -> do
                            written <- compareAndSwapProtectedRecord protected key ExpectAbsent bytes
                            pure (either (Left . SessionStoreFailure) (const (Right ())) written)
                    Right (Just record)
                        | protectedRecordBytes record == bytes -> pure (Right ())
                        | Nothing <- expected
                        , Just phases <- retainedPhases
                        , Right () <- verifyRecordedResourcePhaseSuccessorKernel phases bytes (protectedRecordBytes record) ->
                            pure (Right ())
                        | Just (protectedRecordBytes record) == expected -> do
                            written <-
                                compareAndSwapProtectedRecord
                                    protected
                                    key
                                    (ExpectVersion (protectedRecordVersion record))
                                    bytes
                            pure (either (Left . SessionStoreFailure) (const (Right ())) written)
                        | Nothing <- expected
                        , Right () <- verifyReacquiredResourceSuccessorKernel (protectedRecordBytes record) bytes -> do
                            retired <- retireSupersededReleaseKernel protected key
                            case retired of
                                Left failure -> pure (Left (SessionPreparedGateMismatch failure))
                                Right () -> do
                                    written <-
                                        compareAndSwapProtectedRecord
                                            protected
                                            key
                                            (ExpectVersion (protectedRecordVersion record))
                                            bytes
                                    pure (either (Left . SessionStoreFailure) (const (Right ())) written)
                        | otherwise -> pure (Left (SessionPreparedGateMismatch "conflicting resource settlement"))

    resourceRecordKey digest frame resource = do
        raw <- either (Left . SessionPreparedGateMismatch) Right (resourceRecordKeyKernel digest frame resource)
        either (Left . SessionStoreFailure) Right (mkRecordKey raw)

    descendInto carrier session fence permit postHandoff [] =
        runPostHandoff carrier session fence permit postHandoff
    descendInto carrier session fence permit postHandoff ((childFrame, descent) : remaining) = do
        attempted <- tryAny (runDescent carrier current childFrame descent)
        case attempted of
            Left failure -> pure (Left ("authenticated project descent raised an exception: " ++ displayException failure))
            Right result -> case result of
                Right () -> descendInto carrier session fence permit postHandoff remaining
                Left failure -> do
                    putStrLn ("project up: authenticated descent refused: " ++ failure)
                    closed <- closeAfterNode session permit
                    pure $ case closed of
                        Left closeFailure -> Left (failure ++ "; closing the forward session failed: " ++ closeFailure)
                        Right _ -> Left failure

    runPostHandoff carrier session fence permit postHandoff = do
        ran <- runPlanSteps carrier session fence permit postHandoff
        case ran of
            Left failure -> pure (Left failure)
            Right afterPost -> do
                closed <- inEntry (\protected -> closeOperationSession protected session afterPost)
                pure (() <$ closed)

    inPrepareEntry ::
        Text ->
        (forall protected. ProtectedSession protected -> IO (Either SessionError result)) ->
        IO (Either String result)
    inPrepareEntry frame action =
        inEntry $ \protected ->
            withLifecyclePrepareEntry protected authority cursor frame (action protected)

    inEntry ::
        (forall protected. ProtectedSession protected -> IO (Either SessionError result)) ->
        IO (Either String result)
    inEntry action = do
        outcome <-
            withProtectedEntry store $ \protected ->
                fmap Right $ do
                    currentCursor <- validateCurrentLifecycleCursor protected cursor
                    case currentCursor of
                        Left failure -> pure (Left failure)
                        Right () -> action protected
        pure $ case outcome of
            Left storeFailure -> Left (Text.unpack (protectedErrorMessage storeFailure))
            Right (Left failure) -> Left (sessionErrorMessage failure)
            Right (Right value) -> Right value

orderedProjection ::
    ProjectPlan scope specDigest planId configId cfg ->
    NonEmpty (PlannedStep scope planId configId (cfg scope))
orderedProjection = forward

currentFrameProjection ::
    ProjectPlan scope specDigest planId configId cfg ->
    Text ->
    Either String (NonEmpty (PlannedStep scope planId configId (cfg scope)))
currentFrameProjection plan current =
    case NonEmpty.nonEmpty
        ( filter
            ((== current) . plannedStepFrameId)
            (NonEmpty.toList (orderedProjection plan))
        ) of
        Nothing ->
            Left
                ( "project up: admitted frame "
                    ++ Text.unpack current
                    ++ " has no forward nodes"
                )
        Just planned -> Right planned

nodeOperationKeys :: PlannedStep scope planId configId config -> [Text]
nodeOperationKeys planned =
    Text.pack (operationKeyText (plannedStepOperationKey planned))
        : projectedKeysOf planned

projectedKeysOf :: PlannedStep scope planId configId config -> [Text]
projectedKeysOf =
    map (Text.pack . operationKeyText) . plannedStepProjectedOperationKeys

renderRow ::
    PlannedStep scope planId configId config ->
    PlannedStepObservation scope planId configId ->
    String
renderRow planned observation =
    renderPlannedStep planned
        ++ ": "
        ++ Text.unpack (plannedStepObservationDetail observation)

renderPlannedStep :: PlannedStep scope planId configId config -> String
renderPlannedStep planned =
    "["
        ++ Text.unpack (plannedStepFrameId planned)
        ++ "] "
        ++ operationKind planned
        ++ " — "
        ++ Text.unpack (plannedStepLabel planned)

operationKind :: PlannedStep scope planId configId config -> String
operationKind planned =
    let rendered = operationKeyText (plannedStepOperationKey planned)
     in case break (== ':') rendered of
            (_, ':' : kind) -> kind
            _ -> rendered
