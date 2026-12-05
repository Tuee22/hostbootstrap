{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}

{- | What one nested frame is, once the root has answered its opening.

A frame executor is deliberately the poorest value in the recursive lifecycle.
It holds no protected store, journal, lease, snapshot, catalog row, signing
key, session opener, or settlement operation, and there is no function from one
to any of those. What it holds is a place in a conversation: the canonical path
the root admitted, the opaque session and stage the root selected, the ordinal
the root said comes next, and the digest of the last complete signed response.
Every one of those arrived inside a response this frame independently verified
against the installed key, so none of them is this frame's own claim.

The asymmetry that makes the arrangement work is that those coordinates
authorize nothing. A frame can say which exchange it is in; it cannot say that
an effect may run. That sentence is the root's, and it arrives as a signed
@Prepared@ answer carrying gate packages the root could only render after every
exact durable unknown row was published and read back. This module's job at
that point is not to trust the answer but to check that the answer is about the
work this frame actually has: the authorized node must be one of the frame's
own plan nodes, its ordered dependencies must be that node's own, its projected
gates must be that node's own projections in the plan's order, and every gate
package must name this frame, this plan, and this session.

Only after all of that does the executor mint the local 'PreparedGate' the
effect runs behind. That is why this module is the one place outside the
journal that may reach 'mintPreparedGate': the gate it mints restates a durable
row the root already wrote, and every coordinate in it came out of bytes the
root signed.

Advancing is equally passive. The executor never chooses a successor stage or
ordinal; it copies the ones the verified response selected, and takes its next
predecessor as the digest of that response's complete signed bytes. A frame
that fabricates a coordinate is not a frame that gets ahead — it is a frame
whose next request fails to pair.
-}
module HostBootstrap.Lifecycle.FrameExecutor (
    FrameExecutor,
    FrameRequest (..),
    withOpenedFrameExecutorKernel,
    withOpenedReverseFrameExecutorKernel,
    withOpenedFrameExecutorForPlanKernel,
    withFrameExecutorRequestKernel,
    withAdvancedFrameExecutorKernel,
    withExecutedFrameNodeKernel,
    withVerifiedFramePreparedGateKernel,
    withVerifiedFramePreparedGatesKernel,
)
where

import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import Data.List (find, nub)
import Data.Maybe (isNothing)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64)
import HostBootstrap.Authority (ProjectVerb)
import HostBootstrap.Handoff (
    AuthenticatedRootScope,
    ProjectVerificationKey,
    RootedLifecycleResponse,
    childConfigDigest,
    handoffErrorMessage,
    withVerifiedRootedLifecycleResponse,
 )
import HostBootstrap.Handoff.Rooted (
    RootedLifecycleRequest,
    mkLifecycleOrdinal,
    mkLifecycleSession,
    mkLifecycleStage,
    mkPredecessorDigest,
    readReversePreparedGateEnvelopeKernel,
    readRootedEffectSuccessorBodyKernel,
    renderRootedLifecycleRequestKernel,
    rootedCloseFrameRequestKernel,
    rootedDescendResultRequestKernel,
    rootedLifecycleRequestFromWireKernel,
    rootedNextNodeEffectProposalKernel,
    rootedNextNodeEffectRequestKernel,
    rootedNextNodeRequestKernel,
    rootedReceiptConfirmRequestKernel,
    rootedSettleNodeRequestKernel,
    withRootedLifecycleRequestKernel,
    withRootedLifecycleResponseKernel,
 )
import HostBootstrap.Lifecycle.Execution.Internal (
    ExecutionNode,
    ResourceCarrier,
    executionNodeDependencyKeys,
    executionNodeFrame,
    executionNodeOperationKey,
    executionNodeProjectedKeys,
    newResourceCarrier,
 )
import HostBootstrap.Lifecycle.Prepared.Internal (
    GateAttempt (GateAttempt),
    GateCallDigest,
    GateFence (GateFence),
    GateJournalVersion (GateJournalVersion),
    GateOperationKey (GateOperationKey),
    GatePlanDigest (GatePlanDigest),
    GateSession (GateSession),
    GateSupersessionGeneration (GateSupersessionGeneration),
    GateUnknownPhase,
    PreparedGate,
    bindPreparedGateEffect,
    mintRoutedPreparedGate,
    preparedGateEffect,
    preparedGateOperation,
    readEffectPreparedGatePackageKernel,
    readEffectProposalsKernel,
    readFencedPreparedGatePackageKernel,
    readPreparedGatePackagesKernel,
    renderPreparedGatePackagesKernel,
    renderPreparedNodeKeysKernel,
 )

{- | One nested frame's place in its root-owned exchange.

The seven indices are all nominal. The fresh-carrier opening introduces the
root-plan, broker-generation, catalog, frame, and session indices. The
carrier-bound opening inherits the root-plan index from its supplied
@ResourceCarrier scope rootPlanId@ and introduces the other four. Executors
from different openings remain distinct even when retained values agree.

The retained values are the verified root scope, the closed invocation verb,
the frame's own name, plan digest, and plan nodes, its frame-local carrier, and
the four coordinates the root selected. The carrier is indexed by the same
scope and frame index, so a handle acquired in one frame is unreadable in
another even though the erased form carries no index of its own.
-}
data FrameDirection = ForwardFrame | ReverseFrame

data
    FrameExecutor
        scope
        rootPlanId
        brokerGeneration
        catalogId
        frame
        sessionId
        verb
    where
    FrameExecutor ::
        AuthenticatedRootScope scope ->
        ProjectVerb verb ->
        FrameDirection ->
        Text ->
        Text ->
        [ExecutionNode] ->
        ResourceCarrier scope rootPlanId ->
        Maybe Text ->
        [Text] ->
        Text ->
        Text ->
        Word64 ->
        Text ->
        FrameExecutor scope rootPlanId brokerGeneration catalogId frame sessionId verb

type role FrameExecutor nominal nominal nominal nominal nominal nominal nominal

instance Show (FrameExecutor scope rootPlanId brokerGeneration catalogId frame sessionId verb) where
    show _ = "FrameExecutor <storeless>"

{- | Open one executor from the exact verified answer to this frame's opening.

Nothing here is taken on the requester's word. The signed response is verified
against the independently installed key and against the exact @OpenFrame@ bytes
this frame sent, so a response answering a different request cannot reach the
fold at all. Only an @Opened@ may open an executor; every other response family
leaves through one fixed refusal, which is what stops a @Refused@ or a
post-open answer from being read as permission to start.

The frame's own plan is supplied rather than derived, because a storeless frame
reconstructs its cataloged target plan locally and this module is not where
that happens. What this module insists on is that the nodes supplied are this
frame's: every node must name the frame being opened, and their operation keys
must be distinct, so a plan carrying one key twice can never make a later exact
comparison ambiguous.

The retained coordinates are exactly the response's. The path is the one the
root admitted, the session and stage are the root's opaque selections, the
ordinal is the one the root said comes next, and the first predecessor is the
digest of the complete signed bytes just verified — the same digest the root
recorded before it released them.
-}
withOpenedFrameExecutorKernel ::
    ProjectVerificationKey ->
    AuthenticatedRootScope scope ->
    ProjectVerb verb ->
    Text ->
    Text ->
    [ExecutionNode] ->
    ByteString ->
    ByteString ->
    ( forall rootPlanId brokerGeneration catalogId frame sessionId.
      FrameExecutor scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
      IO (Either Text ())
    ) ->
    IO (Either Text ())
{-# OPAQUE withOpenedFrameExecutorKernel #-}
withOpenedFrameExecutorKernel key scope verb frameName planDigest nodes request signedOpened use =
    openFrameExecutor ForwardFrame key scope verb frameName planDigest nodes request signedOpened use

withOpenedReverseFrameExecutorKernel ::
    ProjectVerificationKey ->
    AuthenticatedRootScope scope ->
    ProjectVerb verb ->
    Text ->
    Text ->
    [ExecutionNode] ->
    ByteString ->
    ByteString ->
    (forall rootPlanId brokerGeneration catalogId frame sessionId. FrameExecutor scope rootPlanId brokerGeneration catalogId frame sessionId verb -> IO (Either Text ())) ->
    IO (Either Text ())
withOpenedReverseFrameExecutorKernel = openFrameExecutor ReverseFrame

openFrameExecutor ::
    FrameDirection ->
    ProjectVerificationKey ->
    AuthenticatedRootScope scope ->
    ProjectVerb verb ->
    Text ->
    Text ->
    [ExecutionNode] ->
    ByteString ->
    ByteString ->
    (forall rootPlanId brokerGeneration catalogId frame sessionId. FrameExecutor scope rootPlanId brokerGeneration catalogId frame sessionId verb -> IO (Either Text ())) ->
    IO (Either Text ())
openFrameExecutor direction key scope verb frameName planDigest nodes request signedOpened use =
    case admitOpenedFrame False key frameName planDigest nodes request signedOpened of
        Left failure -> pure (Left failure)
        Right (path, session, stage, ordinal) -> do
            carrier <- newResourceCarrier
            use (FrameExecutor scope verb direction frameName planDigest nodes carrier Nothing path session stage ordinal (childConfigDigest signedOpened))

withOpenedFrameExecutorForPlanKernel ::
    ProjectVerificationKey ->
    AuthenticatedRootScope scope ->
    ProjectVerb verb ->
    Text ->
    Text ->
    [ExecutionNode] ->
    ResourceCarrier scope planId ->
    ByteString ->
    ByteString ->
    ( forall brokerGeneration catalogId frame sessionId.
      FrameExecutor scope planId brokerGeneration catalogId frame sessionId verb ->
      IO (Either Text ())
    ) ->
    IO (Either Text ())
{-# OPAQUE withOpenedFrameExecutorForPlanKernel #-}
withOpenedFrameExecutorForPlanKernel key scope verb frameName planDigest nodes carrier request signedOpened use =
    -- A forward frame may hold no node: only the root's catalog proof then settles it.
    case admitOpenedFrame True key frameName planDigest nodes request signedOpened of
        Left failure -> pure (Left failure)
        Right (path, session, stage, ordinal) ->
            use (FrameExecutor scope verb ForwardFrame frameName planDigest nodes carrier Nothing path session stage ordinal (childConfigDigest signedOpened))
admitOpenedFrame :: Bool -> ProjectVerificationKey -> Text -> Text -> [ExecutionNode] -> ByteString -> ByteString -> Either Text ([Text], Text, Text, Word64)
admitOpenedFrame allowEmpty key frameName planDigest nodes request signedOpened = do
    require "the executing frame is empty" (not (Text.null frameName))
    require "the frame plan digest is empty" (not (Text.null planDigest))
    require "the frame plan has no execution node" (allowEmpty || not (null nodes))
    require
        "a supplied execution node belongs to another frame"
        (all ((== frameName) . executionNodeFrame) nodes)
    require
        "the frame plan carries one operation key twice"
        (length keys == length (nub keys))
    verified <- verifiedResponse key request signedOpened
    (path, session, stage, ordinal) <-
        withRootedLifecycleResponseKernel
            verified
            (\_ answerPath answerSession answerStage answerOrdinal _ -> Right (answerPath, answerSession, answerStage, answerOrdinal))
            (\_ _ _ _ _ _ _ _ _ _ _ -> beforeOpened)
            (\_ _ _ _ _ _ _ _ -> beforeOpened)
            (\_ _ _ _ _ _ _ _ -> beforeOpened)
            (\_ _ _ _ _ _ _ _ -> beforeOpened)
            (\_ _ _ _ _ _ _ _ -> beforeOpened)
            (\_ _ _ _ _ _ _ _ -> beforeOpened)
    require "the opened path does not end at the executing frame" (not (null path) && last path == frameName)
    pure (path, session, stage, ordinal)
  where
    keys = map executionNodeOperationKey nodes

    beforeOpened =
        Left (executorFailure "only a verified Opened response opens a frame executor")

-- | The closed post-open requests and their required observation bodies.
data FrameRequest
    = FrameNextNode
    | FrameNextNodeEffect ByteString
    | FrameCloseFrame
    | FrameReceiptConfirm
    | FrameSettleNode ByteString
    | FrameDescendResult ByteString

{- | Build this frame's next request from coordinates it did not choose.

The five post-open families a frame may raise are named by a closed selector
rather than assembled from parts, so there is no shape here that produces a
request outside them and none at all that produces an @OpenFrame@ — an executor
exists only because one was already answered.

Every echoed coordinate is the executor's own retained one. The caller supplies
the fresh nonce and, where applicable, a proposal or observation body; it
supplies no path, session, stage, ordinal, or predecessor, so holding an
executor is not a way to move the exchange to a position the root has not yet
selected.

What escapes is the exact canonical request wire and nothing else, so the
caller can send those bytes and later verify the answer against them without
receiving an executor, coordinate, plan, node, or carrier.
-}
withFrameExecutorRequestKernel ::
    FrameExecutor scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    FrameRequest ->
    ByteString ->
    (ByteString -> IO (Either Text result)) ->
    IO (Either Text result)
{-# OPAQUE withFrameExecutorRequestKernel #-}
withFrameExecutorRequestKernel executor family nonce use =
    case built of
        Left failure -> pure (Left failure)
        Right request -> use (renderRootedLifecycleRequestKernel request)
  where
    FrameExecutor _ _ direction _ _ _ _ _ path session stage ordinal predecessor = executor
    built = either (Left . executorFailure) Right $ do
        checkedSession <- mkLifecycleSession session
        checkedStage <- mkLifecycleStage stage
        checkedOrdinal <- mkLifecycleOrdinal ordinal
        checkedPredecessor <- mkPredecessorDigest predecessor
        case family of
            FrameNextNode ->
                rootedNextNodeRequestKernel path checkedSession checkedStage checkedOrdinal nonce checkedPredecessor
            FrameNextNodeEffect proposal -> case direction of
                ForwardFrame -> rootedNextNodeEffectRequestKernel path checkedSession checkedStage checkedOrdinal nonce checkedPredecessor proposal
                ReverseFrame -> Left "reverse execution cannot propose a forward effect"
            FrameCloseFrame ->
                rootedCloseFrameRequestKernel path checkedSession checkedStage checkedOrdinal nonce checkedPredecessor
            FrameReceiptConfirm ->
                rootedReceiptConfirmRequestKernel path checkedSession checkedStage checkedOrdinal nonce checkedPredecessor
            FrameDescendResult observation ->
                rootedDescendResultRequestKernel path checkedSession checkedStage checkedOrdinal nonce checkedPredecessor observation
            FrameSettleNode observation ->
                rootedSettleNodeRequestKernel path checkedSession checkedStage checkedOrdinal nonce checkedPredecessor observation

{- | Advance to the successor the verified response selected.

The response is verified against the installed key and the exact request it
answers before a coordinate is read, so an unpaired or unsigned answer never
reaches an advance. An @Opened@ cannot advance an executor, because an executor
exists only where an opening was already answered and a second one would mean
two openings for one frame.

The successor stage and ordinal are the response's own, and the ordinal must be
strictly greater than the one just used — a root reissuing the same ordinal
would be authorizing one position twice. The next predecessor is the digest of
the complete signed bytes, which is the value the root will require the next
request to echo.
-}
withAdvancedFrameExecutorKernel ::
    FrameExecutor scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    ProjectVerificationKey ->
    ByteString ->
    ByteString ->
    ( FrameExecutor scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
      IO (Either Text result)
    ) ->
    IO (Either Text result)
{-# OPAQUE withAdvancedFrameExecutorKernel #-}
withAdvancedFrameExecutorKernel executor key request signedResponse use =
    case advanced of
        Left failure -> pure (Left failure)
        Right successor -> use successor
  where
    FrameExecutor scope verb direction frameName planDigest nodes carrier catalog path session _ ordinal _ = executor
    advanced = do
        verified <- verifiedResponse key request signedResponse
        (responsePath, responseSession, successorStage, successorOrdinal, preparedPackage) <-
            withRootedLifecycleResponseKernel
                verified
                (\_ _ _ _ _ _ -> afterOpened)
                (\_ p s st o _ node _ operationGate projectedGates _ -> Right (p, s, st, o, Just (node, operationGate, projectedGates)))
                (\_ p s st o _ _ _ -> Right (p, s, st, o, Nothing))
                (\_ p s st o _ _ _ -> Right (p, s, st, o, Nothing))
                (\_ p s st o _ _ _ -> Right (p, s, st, o, Nothing))
                (\_ p s st o _ _ _ -> Right (p, s, st, o, Nothing))
                (\_ p s st o _ _ _ -> Right (p, s, st, o, Nothing))
        require "the verified response echoes another requester path" (responsePath == path)
        require "the verified response echoes another session" (responseSession == session)
        require
            "the verified response does not select a successor ordinal"
            (successorOrdinal > ordinal)
        nextCatalog <- case preparedPackage of
            Nothing -> Right catalog
            Just (node, package, projectedGates) -> do
                decoded <- either (Left . executorFailure) Right (rootedLifecycleRequestFromWireKernel request)
                offered <- frameRequestEffectOffer decoded
                let effects = fmap snd offered
                case direction of
                    ReverseFrame -> require "reverse execution cannot propose a forward effect" (isNothing effects)
                    ForwardFrame -> Right ()
                let expected = case effects of
                        Just ((_, phase, digest) : _) -> Just (phase, digest)
                        _ -> Nothing
                selected <- case offered of
                    Just (Just _, [(GateOperationKey target, _, _)])
                        | TextEncoding.encodeUtf8 target /= node -> selectProjection node target projectedGates
                    _ -> frameOperationPackage direction package
                (fenced, _) <- framePreparedEffectPackage expected selected
                (_, packageCatalog, _, _, _, _, _, _, _) <- readFencedPreparedGatePackageKernel fenced
                require "a gate package names another catalog" (maybe True (== packageCatalog) catalog)
                pure (Just packageCatalog)
        pure
            ( FrameExecutor
                scope
                verb
                direction
                frameName
                planDigest
                nodes
                carrier
                nextCatalog
                path
                session
                successorStage
                successorOrdinal
                (childConfigDigest signedResponse)
            )

    afterOpened =
        Left (executorFailure "an Opened response cannot advance an opened frame executor")

    selectProjection node target wire = do
        planned <- maybe missing Right (find ((== node) . TextEncoding.encodeUtf8 . executionNodeOperationKey) nodes)
        packages <- readPreparedGatePackagesKernel wire
        let keys = executionNodeProjectedKeys planned
        require
            "the projected gate list differs from the admitted node"
            (length packages == length keys && renderPreparedGatePackagesKernel packages == wire)
        maybe missing Right (lookup target (zip keys packages))
      where
        missing = Left (executorFailure "the successor names another projected operation")

{- | Run one node's local effect behind the gate the root already recorded.

The four packages are not arguments here — they are read out of the signed
answer this frame verified, and only out of a @Prepared@ one. Every other
response family, including a signed @Refused@ and the @Descend@ that means this
node is somebody else's work, leaves through one fixed refusal, so "the root
answered" and "the root authorized this effect" cannot be confused at the only
call site where the difference matters.

The comparison happens before the mint and the mint before the effect. The
authorized node the answer names must be one of this frame's own plan nodes;
that node's ordered dependencies must be exactly the ones the plan gave it; and
the projected gates must be exactly that node's own projections, in the plan's
order and with the same count. Each gate package must in turn name this frame's
plan digest, this frame, and this session, and the projected list must
re-render byte-identically from the packages it carried, so a list that decodes
into the same set in another order is a different list.

Only then is 'mintPreparedGate' reached, and what it is given comes entirely
out of the packages: the attempt and journal version are the root's durable
coordinates, which a storeless frame has no other way to know. The effect runs
behind those gates and returns one closed observation, which is the only thing
the continuation may produce.

Nothing durable happens here. There is no store, no compare-and-swap, and no
settlement — the observation goes back to the root as an ordinary request, and
the root alone decides that it settled.
-}
withExecutedFrameNodeKernel ::
    FrameExecutor scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    ProjectVerificationKey ->
    ByteString ->
    ByteString ->
    ( ExecutionNode ->
      PreparedGate ->
      [PreparedGate] ->
      ResourceCarrier scope rootPlanId ->
      Maybe ByteString ->
      IO (Either Text ByteString)
    ) ->
    (ByteString -> IO (Either Text ())) ->
    IO (Either Text ())
{-# OPAQUE withExecutedFrameNodeKernel #-}
withExecutedFrameNodeKernel executor key request signedPrepared run use =
    case admitFrameNodeGate executor key request signedPrepared of
        Left failure -> pure (Left failure)
        Right (node, gate, projected, resourcePredecessor, _) -> do
            observed <- run node gate (map fst projected) carrier resourcePredecessor
            case observed of
                Left failure -> pure (Left failure)
                Right observation
                    | ByteString.null observation ->
                        pure (Left (executorFailure "the local effect returned an empty observation"))
                    | otherwise -> use observation
  where
    FrameExecutor _ _ _ _ _ _ carrier _ _ _ _ _ _ = executor

-- | Admit an own gate and retain the exact signed package for its successor request.
withVerifiedFramePreparedGateKernel ::
    FrameExecutor scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    ProjectVerificationKey ->
    ByteString ->
    ByteString ->
    (PreparedGate -> ByteString -> IO (Either Text result)) ->
    IO (Either Text result)
withVerifiedFramePreparedGateKernel executor key request response use =
    case admitFrameNodeGate executor key request response of
        Left failure -> pure (Left failure)
        Right (_, gate, _, _, package) -> use gate package

-- | Retain each signed package and check that a successor only replaces its requested gate.
withVerifiedFramePreparedGatesKernel ::
    FrameExecutor scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    ProjectVerificationKey ->
    ByteString ->
    ByteString ->
    Maybe [(PreparedGate, ByteString)] ->
    ([(PreparedGate, ByteString)] -> IO (Either Text result)) ->
    IO (Either Text result)
withVerifiedFramePreparedGatesKernel executor key request response retained use =
    case admitFrameNodeGateWithPrior executor key request response retained of
        Left failure -> pure (Left failure)
        Right (_, gate, projected, _, package) -> use ((gate, package) : projected)

admitFrameNodeGate ::
    FrameExecutor scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    ProjectVerificationKey ->
    ByteString ->
    ByteString ->
    Either Text (ExecutionNode, PreparedGate, [(PreparedGate, ByteString)], Maybe ByteString, ByteString)
admitFrameNodeGate executor key request response =
    admitFrameNodeGateWithPrior executor key request response Nothing

admitFrameNodeGateWithPrior ::
    FrameExecutor scope rootPlanId brokerGeneration catalogId frame sessionId verb ->
    ProjectVerificationKey ->
    ByteString ->
    ByteString ->
    Maybe [(PreparedGate, ByteString)] ->
    Either Text (ExecutionNode, PreparedGate, [(PreparedGate, ByteString)], Maybe ByteString, ByteString)
admitFrameNodeGateWithPrior executor key request signedPrepared retained = admit
  where
    FrameExecutor _ _ direction frameName planDigest nodes _ catalog path session stage ordinal predecessor = executor

    admit = do
        verified <- verifiedResponse key request signedPrepared
        decodedRequest <- either (Left . executorFailure) Right (rootedLifecycleRequestFromWireKernel request)
        (requestPath, requestSession, requestStage, requestOrdinal, requestPredecessor) <-
            withRootedLifecycleRequestKernel
                decodedRequest
                (const outsidePrepared)
                (\p sessionName requestStageName requestOrdinalNumber _ prior -> Right (p, sessionName, requestStageName, requestOrdinalNumber, prior))
                ( \p s t o _ prior body -> do
                    successor <- readRootedEffectSuccessorBodyKernel body
                    maybe outsidePrepared (const (Right (p, s, t, o, prior))) successor
                )
                (\_ _ _ _ _ _ _ -> outsidePrepared)
                (\_ _ _ _ _ _ -> outsidePrepared)
                (\_ _ _ _ _ _ -> outsidePrepared)
        require "the request echoes another requester path" (requestPath == path)
        require "the request echoes another session" (requestSession == session)
        require "the request echoes another stage" (requestStage == stage)
        require "the request echoes another ordinal" (requestOrdinal == ordinal)
        require "the request echoes another predecessor" (requestPredecessor == predecessor)
        (responsePath, responseSession, successorOrdinal, authorized, dependencies, operationGate, projectedGates) <-
            withRootedLifecycleResponseKernel
                verified
                (\_ _ _ _ _ _ -> outsidePrepared)
                (\_ p s _ nextOrdinal _ n d o g _ -> Right (p, s, nextOrdinal, n, d, o, g))
                (\_ _ _ _ _ _ _ _ -> outsidePrepared)
                (\_ _ _ _ _ _ _ _ -> outsidePrepared)
                (\_ _ _ _ _ _ _ _ -> outsidePrepared)
                (\_ _ _ _ _ _ _ _ -> outsidePrepared)
                (\_ _ _ _ _ _ _ _ -> outsidePrepared)
        require "the Prepared response echoes another requester path" (responsePath == path)
        require "the Prepared response echoes another session" (responseSession == session)
        require "the Prepared response does not select a successor ordinal" (successorOrdinal > ordinal)
        node <-
            maybe
                (Left (executorFailure "the authorized node is not one of this frame's plan nodes"))
                Right
                ( find
                    ((== authorized) . TextEncoding.encodeUtf8 . executionNodeOperationKey)
                    nodes
                )
        require
            "the authorized dependencies are not this node's own"
            (dependencies == renderPreparedNodeKeysKernel (executionNodeDependencyKeys node))
        packages <- readPreparedGatePackagesKernel projectedGates
        require
            "the projected gate list is not the canonical one it carries"
            (renderPreparedGatePackagesKernel packages == projectedGates)
        require
            "the projected gates are not this node's own projections"
            (length packages == length (executionNodeProjectedKeys node))
        offered <- frameRequestEffectOffer decodedRequest
        let requested = fmap snd offered
        case direction of
            ReverseFrame -> require "reverse execution cannot propose a forward effect" (isNothing requested)
            ForwardFrame -> Right ()
        let operation = executionNodeOperationKey node
            projectionKeys = executionNodeProjectedKeys node
            effects = [(operationKey, (phase, digest)) | (GateOperationKey operationKey, phase, digest) <- maybe [] id requested]
            nodeKeys = operation : projectionKeys
            retainedPackages = [(preparedGateOperation old, (old, bytes)) | (old, bytes) <- maybe [] id retained]
            expectedEffect key' = case lookup key' effects of
                Just exact -> Just exact
                Nothing -> lookup key' retainedPackages >>= preparedGateEffect . fst
        (operationPackage, resourcePredecessor) <- case direction of
            ForwardFrame -> Right (operationGate, Nothing)
            ReverseFrame -> readReversePreparedGateEnvelopeKernel operationGate
        case retained of
            Nothing ->
                require
                    "the proposed operations are not this node's own"
                    (maybe True (const (map fst effects == nodeKeys)) requested)
            Just _ -> do
                require "the retained gates are not this node's own" (map fst retainedPackages == nodeKeys)
                case effects of
                    [(target, _)] -> do
                        (_, prior) <- maybe outsidePrepared Right (lookup target retainedPackages)
                        commitment <- maybe outsidePrepared Right (offered >>= fst)
                        require "the requested successor names another retained package" (commitment == childConfigDigest prior)
                        require
                            "the Prepared response changed an unrelated gate"
                            ( and
                                [ name == target || bytes == old
                                | ((name, (_, old)), bytes) <- zip retainedPackages (operationPackage : packages)
                                ]
                            )
                    _ -> Left (executorFailure "the successor must name one retained operation")
        (fenced, _) <- framePreparedEffectPackage (expectedEffect operation) operationPackage
        (_, operationCatalog, _, _, _, operationGeneration, operationFence, _, _) <- readFencedPreparedGatePackageKernel fenced
        require "a gate package names another catalog" (maybe True (== operationCatalog) catalog)
        let decodeGate operationKey = gateFor operationCatalog operationGeneration operationFence operationKey (expectedEffect operationKey)
            decodeProjection (key', bytes) = do
                decoded <- decodeGate key' bytes
                pure (decoded, bytes)
        gate <- decodeGate operation operationPackage
        projected <- traverse decodeProjection (zip projectionKeys packages)
        pure (node, gate, projected, resourcePredecessor, operationPackage)

    outsidePrepared =
        Left (executorFailure "only a verified Prepared response authorizes a local effect")

    gateFor expectedCatalog expectedGeneration expectedFence operation expectedEffect package = do
        (fenced, effect) <- framePreparedEffectPackage expectedEffect package
        (packagePlan, packageCatalog, packageFrame, packageSession, packageOperation, generation, fence, attempt, journalVersion) <-
            readFencedPreparedGatePackageKernel fenced
        require "a gate package names another catalog" (packageCatalog == expectedCatalog)
        require "a gate package names another operation" (packageOperation == operation)
        require "a gate package names another plan" (packagePlan == planDigest)
        require "a gate package names another frame" (packageFrame == frameName)
        require "a gate package names another session" (packageSession == session)
        require "a gate package carries another supersession generation" (generation == expectedGeneration)
        require "a gate package carries another operation fence" (fence == expectedFence)
        let gate =
                mintRoutedPreparedGate
                    (GatePlanDigest packagePlan)
                    (GateOperationKey operation)
                    (GateSession packageSession)
                    (GateSupersessionGeneration generation)
                    (GateFence fence)
                    (GateAttempt attempt)
                    (GateJournalVersion journalVersion)
        pure $ case effect of
            Just (phase, digest) -> bindPreparedGateEffect phase digest gate
            Nothing -> gate

frameRequestEffectOffer ::
    RootedLifecycleRequest ->
    Either Text (Maybe (Maybe Text, [(GateOperationKey, GateUnknownPhase, GateCallDigest)]))
frameRequestEffectOffer request =
    withRootedLifecycleRequestKernel
        request
        (const noEffects)
        (\_ _ _ _ _ _ -> traverse (offer Nothing) (rootedNextNodeEffectProposalKernel request))
        ( \_ _ _ _ _ _ body -> do
            successor <- readRootedEffectSuccessorBodyKernel body
            traverse (\(commitment, _, proposal) -> offer (Just commitment) proposal) successor
        )
        (\_ _ _ _ _ _ _ -> noEffects)
        (\_ _ _ _ _ _ -> noEffects)
        (\_ _ _ _ _ _ -> noEffects)
  where
    noEffects = Right Nothing
    offer commitment proposal = (,) commitment <$> readEffectProposalsKernel proposal

framePreparedEffectPackage ::
    Maybe (GateUnknownPhase, GateCallDigest) ->
    ByteString ->
    Either Text (ByteString, Maybe (GateUnknownPhase, GateCallDigest))
framePreparedEffectPackage Nothing package = Right (package, Nothing)
framePreparedEffectPackage (Just expected) package = do
    (fenced, phase, digest) <- readEffectPreparedGatePackageKernel package
    let effect = (phase, digest)
    if effect == expected
        then Right (fenced, Just effect)
        else Left (executorFailure "a gate package names another effect")

{- | Turn signed bytes into a response only through the installed key.

Every entry point above goes through this one helper, so there is no branch in
this module that reads a coordinate off bytes that were not verified against
both the installed key and the exact request they claim to answer.
-}
verifiedResponse ::
    ProjectVerificationKey ->
    ByteString ->
    ByteString ->
    Either Text RootedLifecycleResponse
verifiedResponse key request signed =
    either
        (Left . executorFailure . Text.pack . handoffErrorMessage)
        Right
        (withVerifiedRootedLifecycleResponse key request signed id)

require :: Text -> Bool -> Either Text ()
require _ True = Right ()
require detail False = Left (executorFailure detail)

executorFailure :: Text -> Text
executorFailure detail = "frame executor: " <> detail

frameOperationPackage :: FrameDirection -> ByteString -> Either Text ByteString
frameOperationPackage ForwardFrame package = Right package
frameOperationPackage ReverseFrame package = fst <$> readReversePreparedGateEnvelopeKernel package
