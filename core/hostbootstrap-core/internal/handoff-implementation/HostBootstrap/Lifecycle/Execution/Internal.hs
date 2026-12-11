{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RoleAnnotations #-}

module HostBootstrap.Lifecycle.Execution.Internal (
    ExecutionNode (..),
    PlanExecutionPackage,
    ExecutionSpecDigest (..),
    ExecutionPlanDigest (..),
    ExecutionConfigDigest (..),
    mintPlanExecutionPackage,
    planExecutionPackagePlanDigest,
    planExecutionPackageSpecDigest,
    planExecutionPackageConfigDigest,
    planExecutionPackageNodeIdentity,
    planExecutionPackageProfile,
    planExecutionPackageGeneration,
    planExecutionPackageProject,
    planExecutionPackageRoot,
    planExecutionPackageNode,
    planExecutionPackageResourceDependencies,
    planExecutionPackageResourceMembers,
    planExecutionPackageFrameContext,
    planExecutionPackageBudgetEnvelope,
    StepExecution,
    mintStepExecution,
    mintPlanBinding,
    mintCarriedPlanBinding,
    stepExecutionHostConfig,
    stepExecutionPlanDigest,
    stepExecutionSpecDigest,
    stepExecutionConfigDigest,
    stepExecutionNodeIdentity,
    stepExecutionOperationKey,
    stepExecutionFrame,
    stepExecutionNode,
    stepExecutionRuntime,
    stepExecutionPackage,
    stepExecutionBudgetEnvelope,
    installStepEffectSuccessorKernel,
    requestStepEffectSuccessorKernel,
    requestStepPendingEffectKernel,
    executionNodeDependencyKeys,

    -- * The per-node runtime the interpreter opens
    StepRuntime,
    newStepRuntime,
    setStepRuntimeOwnGate,
    stepRuntimeOwnGate,
    openStepRuntimeGate,
    stepRuntimeOpenGates,
    stepRuntimeTakenGates,
    takeStepRuntimeGate,
    stepRuntimeCarrier,
    registerStepRuntimeDependencyPackage,
    stepRuntimeDependencyPackages,
    registerStepRuntimeDependencyService,
    replaceStepRuntimeDependencyService,
    invokeStepRuntimeDependencyService,
    replaceStepRuntimeActivationSigningService,
    invokeStepRuntimeActivationSigningService,

    -- * The in-process carrier for managed handles
    ResourceCarrier,
    newResourceCarrier,
    CarriedResource,
    ResourceGeneration (..),
    ObservationVersion (..),
    CarriedFrame (..),
    CarriedOperation (..),
    mintTransferredCarriedResource,
    mintSettledCarriedResource,
    carriedResourceKey,
    carriedResourceGeneration,
    carriedResourceObservationVersion,
    carriedResourceOwnershipOperation,
    carriedResourceIsOwned,
    carriedResourceSettlement,
    pushCarriedResource,
    readCarriedResources,
) where

import Control.Exception (mask_)
import Data.ByteString (ByteString)
import Data.IORef (atomicModifyIORef', readIORef)
import Data.List (find)
import Data.Text (Text)
import Data.Word (Word64)
import HostBootstrap.Context (BinaryContext, ResourceEnvelope)
import HostBootstrap.HostConfig (HostConfig)
import HostBootstrap.Lifecycle.Dependency.Internal (
    ChartWorkloadDeclaration,
    ClusterKey,
    PlanBinding (MintedPlanBinding),
    RuntimeDependencyPackage,
    runtimeDependencyPackageCommitment,
    runtimeDependencyPackageKey,
    runtimeDependencyPackageRoute,
 )
import HostBootstrap.Lifecycle.Execution.Core (
    CarriedFrame (..),
    CarriedOperation (..),
    CarriedResource,
    ObservationVersion (..),
    ResourceCarrierCore,
    ResourceGeneration (..),
    StepRuntimeCore,
    carriedResourceGeneration,
    carriedResourceIsOwned,
    carriedResourceKey,
    carriedResourceObservationVersion,
    carriedResourceOwnershipOperation,
    carriedResourceSettlement,
    mintSettledCarriedResource,
    mintTransferredCarriedResource,
    resourceCarrierCoreRefs,
    stepRuntimeCoreRefs,
 )
import qualified HostBootstrap.Lifecycle.Execution.Core as Core (
    newResourceCarrierCore,
    newStepRuntimeCore,
    pushCarriedResource,
    readCarriedResources,
 )
import HostBootstrap.Lifecycle.Prepared.Internal (
    GateCallDigest (GateCallDigest),
    GateUnknownPhase (GateUnknownPhase),
    PreparedGate,
    effectBindingPendingPhase,
    isConcreteEffectPhase,
    preparedGateAttempt,
    preparedGateEffect,
    preparedGateFence,
    preparedGateJournalVersion,
    preparedGateOperation,
    preparedGatePlan,
    preparedGateSession,
    preparedGateSupersessionGeneration,
 )

{- | A neutral view of one validated plan node.

It deliberately contains no 'HostBootstrap.Step.Step' callback and no
'HostBootstrap.Reconcile' value.  Trusted lifecycle interpreters build this
view from an exact validated plan; reconciliation may then inspect it without
creating a @Step <-> Reconcile@ module cycle.

This module is hidden by the Cabal package.  In particular, downstream
projects cannot construct an 'ExecutionNode' and use it to mint plan authority.
-}
data ExecutionNode = ExecutionNode
    { executionNodeOperationKey :: Text
    , executionNodeFrame :: Text
    , executionNodeDependencies :: [(Text, Text)]
    {- ^ This node's exact ordered plan prefix, each member as its operation key
    paired with the frame the plan placed it in.  The frame travels with the
    key because a node that adopts a dependency's resource must name the same
    planned resource the plan did, and a planned resource is keyed by frame.
    -}
    , executionNodeProjectedKeys :: [Text]
    {- ^ The operations this node projects: keys the plan validated as living
    under this node's own key.  A relating resource's key is a projection of
    the keys it relates and is therefore nobody's own key, so this is the
    only route by which a node can reach one.
    -}
    , executionNodeChartWorkload :: Maybe (ChartWorkloadDeclaration, ClusterKey)
    {- ^ The chart workload this node declares and the cluster resource key it
    deploys into, or 'Nothing' for a node that is not a chart.
    -}
    }
    deriving (Eq, Show)

executionNodeDependencyKeys :: ExecutionNode -> [Text]
executionNodeDependencyKeys = map fst . executionNodeDependencies

{- | The specification digest an execution package was projected under. A role
newtype: the specification, plan, and configuration digests are all digest
text, so only distinct types keep one from standing in for another.
-}
newtype ExecutionSpecDigest = ExecutionSpecDigest {executionSpecDigestText :: Text}
    deriving (Eq, Show)

-- | The stable digest of the exact admitted plan an execution package binds.
newtype ExecutionPlanDigest = ExecutionPlanDigest {executionPlanDigestText :: Text}
    deriving (Eq, Show)

-- | The digest of the configuration an execution package was projected under.
newtype ExecutionConfigDigest = ExecutionConfigDigest {executionConfigDigestText :: Text}
    deriving (Eq, Show)

{- | Canonical, backend-neutral metadata projected from one exact admitted plan
for one executing node. The nominal indices bind it to that plan and scope;
the value contains no callback, backend witness, mutable gate, or carried
resource.
-}
data PlanExecutionPackage scope planId
    = PlanExecutionPackage
        ExecutionSpecDigest
        ExecutionPlanDigest
        ExecutionConfigDigest
        Text
        Text
        Word64
        Text
        FilePath
        ExecutionNode
        (Either Text [(Text, Bool)])
        (Either Text [(Text, Text, Bool)])
        (Maybe BinaryContext)
        (Maybe ResourceEnvelope)
    deriving (Eq, Show)

type role PlanExecutionPackage nominal nominal

mintPlanExecutionPackage ::
    ExecutionSpecDigest -> ExecutionPlanDigest -> ExecutionConfigDigest -> Text -> Text -> Word64 -> Text -> FilePath -> ExecutionNode -> Either Text [(Text, Bool)] -> Either Text [(Text, Text, Bool)] -> Maybe BinaryContext -> Maybe ResourceEnvelope -> PlanExecutionPackage scope planId
mintPlanExecutionPackage = PlanExecutionPackage

planExecutionPackageSpecDigest :: PlanExecutionPackage scope planId -> ExecutionSpecDigest
planExecutionPackageSpecDigest (PlanExecutionPackage value _ _ _ _ _ _ _ _ _ _ _ _) = value

planExecutionPackagePlanDigest :: PlanExecutionPackage scope planId -> ExecutionPlanDigest
planExecutionPackagePlanDigest (PlanExecutionPackage _ value _ _ _ _ _ _ _ _ _ _ _) = value

planExecutionPackageConfigDigest :: PlanExecutionPackage scope planId -> ExecutionConfigDigest
planExecutionPackageConfigDigest (PlanExecutionPackage _ _ value _ _ _ _ _ _ _ _ _ _) = value

planExecutionPackageNodeIdentity :: PlanExecutionPackage scope planId -> Text
planExecutionPackageNodeIdentity (PlanExecutionPackage _ _ _ value _ _ _ _ _ _ _ _ _) = value

planExecutionPackageProfile :: PlanExecutionPackage scope planId -> Text
planExecutionPackageProfile (PlanExecutionPackage _ _ _ _ value _ _ _ _ _ _ _ _) = value

planExecutionPackageGeneration :: PlanExecutionPackage scope planId -> Word64
planExecutionPackageGeneration (PlanExecutionPackage _ _ _ _ _ value _ _ _ _ _ _ _) = value

planExecutionPackageProject :: PlanExecutionPackage scope planId -> Text
planExecutionPackageProject (PlanExecutionPackage _ _ _ _ _ _ value _ _ _ _ _ _) = value

planExecutionPackageRoot :: PlanExecutionPackage scope planId -> FilePath
planExecutionPackageRoot (PlanExecutionPackage _ _ _ _ _ _ _ value _ _ _ _ _) = value

planExecutionPackageNode :: PlanExecutionPackage scope planId -> ExecutionNode
planExecutionPackageNode (PlanExecutionPackage _ _ _ _ _ _ _ _ value _ _ _ _) = value

planExecutionPackageResourceDependencies :: PlanExecutionPackage scope planId -> Either Text [(Text, Bool)]
planExecutionPackageResourceDependencies (PlanExecutionPackage _ _ _ _ _ _ _ _ _ value _ _ _) = value

planExecutionPackageResourceMembers :: PlanExecutionPackage scope planId -> Either Text [(Text, Text, Bool)]
planExecutionPackageResourceMembers (PlanExecutionPackage _ _ _ _ _ _ _ _ _ _ value _ _) = value

planExecutionPackageFrameContext :: PlanExecutionPackage scope planId -> Maybe BinaryContext
planExecutionPackageFrameContext (PlanExecutionPackage _ _ _ _ _ _ _ _ _ _ _ context _) = context

{- | The resource envelope of the configuration admitted with the plan, projected
by core when it minted the package ('cfgResourceEnvelope'), or 'Nothing' for a
configuration family that retains none.
-}
planExecutionPackageBudgetEnvelope :: PlanExecutionPackage scope planId -> Maybe ResourceEnvelope
planExecutionPackageBudgetEnvelope (PlanExecutionPackage _ _ _ _ _ _ _ _ _ _ _ _ envelope) = envelope

{- | Plan-minted authority to execute one exact step.

The @scope@ and @planId@ indices bind the descriptor to the lifecycle plan that
minted it.  Its constructor stays private even inside the package: trusted
interpreters use 'mintStepExecution', while project callbacks receive only the
opaque public type from "HostBootstrap.Lifecycle.Execution".
-}
data StepExecution scope planId
    = StepExecution
        HostConfig
        (PlanExecutionPackage scope planId)
        (StepRuntime scope planId)
        (Maybe StepEffectSuccessor)

type role StepExecution nominal nominal

type StepEffectSuccessor = PreparedGate -> Text -> Text -> IO (Either Text PreparedGate)

{- | Package-internal minting seam.  The node is a neutral view derived from the
exact validated lifecycle plan, and it already carries that node's ordered edge
set and projected operations, so the descriptor holds exactly one copy of them.

The runtime is the interpreter's own per-node state: the gates it opened for
this node's projections and the interpretation-wide carrier of managed handles.
It is mutable because a gate can only be opened inside an exclusive protected
entry, which is a strictly later moment than the pure mint.
-}
mintStepExecution ::
    HostConfig ->
    PlanExecutionPackage scope planId ->
    StepRuntime scope planId ->
    StepExecution scope planId
mintStepExecution cfg package runtime = StepExecution cfg package runtime Nothing

{- | The only mint of a 'PlanBinding': the plan digest of this execution's own
package, paired with the scope commitment its producer states.  The indices are
the execution's, so a package minted from the binding cannot be registered in
another plan's runtime.
-}
mintPlanBinding :: StepExecution scope planId -> Text -> PlanBinding scope planId
mintPlanBinding execution = MintedPlanBinding (stepExecutionPlanDigest execution)

{- | The binding a receiving frame builds for the plan a carried package's
producer executed.  Both texts must already be authenticated by the caller: the
plan digest is the producer frame's entry in the edge's signed lineage and the
scope is the edge's authenticated root scope.  The carrier fixes the receiving
frame's indices, and 'rebindCarriedRuntimeDependencyPackage' refuses a package
that names any other plan or scope.
-}
mintCarriedPlanBinding :: ResourceCarrier scope planId -> Text -> Text -> PlanBinding scope planId
mintCarriedPlanBinding _ = MintedPlanBinding

stepExecutionHostConfig :: StepExecution scope planId -> HostConfig
stepExecutionHostConfig (StepExecution cfg _ _ _) = cfg

stepExecutionPlanDigest :: StepExecution scope planId -> Text
stepExecutionPlanDigest (StepExecution _ package _ _) = executionPlanDigestText (planExecutionPackagePlanDigest package)

stepExecutionSpecDigest :: StepExecution scope planId -> Text
stepExecutionSpecDigest (StepExecution _ package _ _) = executionSpecDigestText (planExecutionPackageSpecDigest package)

-- | The stable digest of the exact configuration admitted with the plan.
stepExecutionConfigDigest :: StepExecution scope planId -> Text
stepExecutionConfigDigest (StepExecution _ package _ _) = executionConfigDigestText (planExecutionPackageConfigDigest package)

{- | Reporting view of the exact stable node identity retained by the plan.

The identity is rendered before it enters this module so the execution kernel
does not import "HostBootstrap.Step" and create a @Step -> Execution -> Step@
module cycle. It is never parsed back into authority.
-}
stepExecutionNodeIdentity :: StepExecution scope planId -> Text
stepExecutionNodeIdentity (StepExecution _ package _ _) = planExecutionPackageNodeIdentity package

stepExecutionOperationKey :: StepExecution scope planId -> Text
stepExecutionOperationKey = executionNodeOperationKey . stepExecutionNode

stepExecutionFrame :: StepExecution scope planId -> Text
stepExecutionFrame = executionNodeFrame . stepExecutionNode

-- | Package-internal view of the descriptor's exact current node.
stepExecutionNode :: StepExecution scope planId -> ExecutionNode
stepExecutionNode (StepExecution _ package _ _) = planExecutionPackageNode package

-- | Package-internal view of the interpreter state behind the descriptor.
stepExecutionRuntime :: StepExecution scope planId -> StepRuntime scope planId
stepExecutionRuntime (StepExecution _ _ runtime _) = runtime

stepExecutionPackage :: StepExecution scope planId -> PlanExecutionPackage scope planId
stepExecutionPackage (StepExecution _ package _ _) = package

-- | The resource envelope core projected from the exact admitted configuration.
stepExecutionBudgetEnvelope :: StepExecution scope planId -> Maybe ResourceEnvelope
stepExecutionBudgetEnvelope = planExecutionPackageBudgetEnvelope . stepExecutionPackage

-- | Install the interpreter service for the exact running node.
installStepEffectSuccessorKernel :: StepEffectSuccessor -> StepExecution scope planId -> StepExecution scope planId
installStepEffectSuccessorKernel prepare (StepExecution cfg package runtime _) =
    StepExecution cfg package runtime (Just prepare)

-- | Advance the runtime's own gate after a successful prepare.
requestStepEffectSuccessorKernel ::
    StepExecution scope planId -> Text -> Text -> IO (Either Text PreparedGate)
requestStepEffectSuccessorKernel (StepExecution _ _ runtime service) =
    advanceStepGate service (stepRuntimeOwnGate runtime) (setStepRuntimeOwnGate runtime) hasConcretePrior
  where
    hasConcretePrior prior = case preparedGateEffect prior of
        Just (GateUnknownPhase priorPhase, _) -> priorPhase /= effectBindingPendingPhase
        Nothing -> False

-- | Bind the current node or a projection this action has already taken.
requestStepPendingEffectKernel ::
    StepExecution scope planId -> Text -> Text -> Text -> IO (Either Text PreparedGate)
requestStepPendingEffectKernel execution@(StepExecution _ _ runtime service) operation phase digest
    | not (isConcreteEffectPhase phase) = pure (Left "the pending gate requires exact effect coordinates")
    | operation == stepExecutionOperationKey execution =
        advanceStepGate service (stepRuntimeOwnGate runtime) (setStepRuntimeOwnGate runtime) pending phase digest
    | operation `elem` executionNodeProjectedKeys (stepExecutionNode execution) =
        advanceStepGate service (find named <$> stepRuntimeTakenGates runtime) replaceTaken pending phase digest
    | otherwise = pure (Left "the operation is not owned or projected by this step")
  where
    named gate = preparedGateOperation gate == operation
    pending gate = case preparedGateEffect gate of
        Just (GateUnknownPhase current, _) -> current == effectBindingPendingPhase
        Nothing -> False
    replaceTaken successor = case stepRuntimeCoreRefs runtime of
        (_, _, taken, _) -> atomicModifyIORef' taken (\gates -> (map replace gates, ()))
      where
        replace gate
            | named gate = successor
            | otherwise = gate

advanceStepGate ::
    Maybe StepEffectSuccessor ->
    IO (Maybe PreparedGate) ->
    (PreparedGate -> IO ()) ->
    (PreparedGate -> Bool) ->
    Text ->
    Text ->
    IO (Either Text PreparedGate)
advanceStepGate service readGate retain allowed phase digest = mask_ $
    case service of
        Nothing -> pure (Left "the step has no effect successor service")
        Just prepare -> do
            current <- readGate
            case current of
                Just prior | allowed prior -> do
                    result <- prepare prior phase digest
                    case result of
                        Left failure -> pure (Left failure)
                        Right successor
                            | matches prior successor -> do
                                retain successor
                                pure (Right successor)
                            | otherwise -> pure (Left "the prepared successor differs from the running step")
                _ -> pure (Left "the step has no live effect gate")
  where
    matches prior successor =
        preparedGatePlan successor == preparedGatePlan prior
            && preparedGateSession successor == preparedGateSession prior
            && preparedGateOperation successor == preparedGateOperation prior
            && preparedGateFence successor == preparedGateFence prior
            && preparedGateSupersessionGeneration successor == preparedGateSupersessionGeneration prior
            && preparedGateAttempt successor > preparedGateAttempt prior
            && preparedGateJournalVersion successor > preparedGateJournalVersion prior
            && preparedGateEffect successor == Just (GateUnknownPhase phase, GateCallDigest digest)

-- ---------------------------------------------------------------------------
-- The per-node runtime

{- | What the interpreter opened for one node, and what the interpretation is
carrying between nodes.

The node's own gate is held apart from its projections. A successful callback
settles the own gate and only the projections the action took. A synchronous
exception or returned non-success observation terminalizes the own gate and
every projection opened for this node, including untaken gates.
The two projection 'IORef's track available and taken gates; a take moves a gate
between them exactly once, letting the interpreter apply the appropriate
settlement policy to each callback outcome.
-}
type StepRuntime scope planId =
    StepRuntimeCore scope planId PreparedGate (RuntimeDependencyPackage scope planId)

-- | Open an empty runtime over the interpretation's carrier.
newStepRuntime :: ResourceCarrier scope planId -> IO (StepRuntime scope planId)
newStepRuntime = Core.newStepRuntimeCore

{- | Record the gate the interpreter opened for this node's own operation.
Package-internal: its only caller is the chain interpreter, inside the exclusive
entry that published the node's unknown phase.
-}
setStepRuntimeOwnGate :: StepRuntime scope planId -> PreparedGate -> IO ()
setStepRuntimeOwnGate runtime gate =
    case stepRuntimeCoreRefs runtime of
        (own, _, _, _) -> atomicModifyIORef' own (\_ -> (Just gate, ()))

{- | The gate for this node's own operation, if the interpreter has opened it.

Unlike a projection this is read rather than taken: the interpreter settles the
node's own operation from the same gate once the action returns, so handing it
out does not transfer responsibility for it.
-}
stepRuntimeOwnGate :: StepRuntime scope planId -> IO (Maybe PreparedGate)
stepRuntimeOwnGate runtime =
    case stepRuntimeCoreRefs runtime of
        (own, _, _, _) -> readIORef own

{- | Record a gate the interpreter opened for one of this node's projections.
Package-internal: the only caller is the chain interpreter, which reads the keys
off the validated plan.
-}
openStepRuntimeGate :: StepRuntime scope planId -> PreparedGate -> IO ()
openStepRuntimeGate runtime gate =
    case stepRuntimeCoreRefs runtime of
        (_, available, _, _) -> atomicModifyIORef' available (\gates -> (gates ++ [gate], ()))

-- | The gates still available to this node's action.
stepRuntimeOpenGates :: StepRuntime scope planId -> IO [PreparedGate]
stepRuntimeOpenGates runtime =
    case stepRuntimeCoreRefs runtime of
        (_, available, _, _) -> readIORef available

{- | The gates this node's action took, in the order it took them.  The
interpreter settles exactly these with the node.
-}
stepRuntimeTakenGates :: StepRuntime scope planId -> IO [PreparedGate]
stepRuntimeTakenGates runtime =
    case stepRuntimeCoreRefs runtime of
        (_, _, taken, _) -> readIORef taken

{- | Hand out the gate for one projected operation, at most once.

'Nothing' means the node has no such gate available — either it never declared
the projection, or the gate has already been taken.  A prepared call authorises
exactly one effect, so a second take would run two effects behind one durable
unknown record.
-}
takeStepRuntimeGate :: StepRuntime scope planId -> Text -> IO (Maybe PreparedGate)
takeStepRuntimeGate runtime key =
    case stepRuntimeCoreRefs runtime of
        (_, available, taken, _) -> do
            picked <-
                atomicModifyIORef'
                    available
                    ( \gates -> case break ((== key) . preparedGateOperation) gates of
                        (before, gate : after) -> (before ++ after, Just gate)
                        (_, []) -> (gates, Nothing)
                    )
            case picked of
                Nothing -> pure Nothing
                Just gate -> do
                    atomicModifyIORef' taken (\gates -> (gates ++ [gate], ()))
                    pure (Just gate)

stepRuntimeCarrier :: StepRuntime scope planId -> ResourceCarrier scope planId
stepRuntimeCarrier runtime =
    case stepRuntimeCoreRefs runtime of
        (_, _, _, carrier) -> carrier

{- | Register one canonical dependency commitment in the invocation-wide
registry. Exact retries converge; a different package under the same closed
domain/resource key refuses rather than replacing recovery identity.
-}
registerStepRuntimeDependencyPackage ::
    StepRuntime scope planId ->
    RuntimeDependencyPackage scope planId ->
    IO (Either Text ())
registerStepRuntimeDependencyPackage runtime package =
    let (_, packages, _, _) = resourceCarrierCoreRefs (stepRuntimeCarrier runtime)
     in atomicModifyIORef' packages $ \current ->
            case filter ((== runtimeDependencyPackageKey package) . runtimeDependencyPackageKey) current of
                [] -> (current ++ [package], Right ())
                [existing]
                    | existing == package -> (current, Right ())
                    | otherwise -> (current, Left "runtime dependency key already names another canonical package")
                _ -> (current, Left "runtime dependency registry contains a duplicate canonical key")

stepRuntimeDependencyPackages :: StepRuntime scope planId -> IO [RuntimeDependencyPackage scope planId]
stepRuntimeDependencyPackages runtime =
    let (_, packages, _, _) = resourceCarrierCoreRefs (stepRuntimeCarrier runtime)
     in readIORef packages

{- | Retain the first live closure for an exact package and route. In particular,
exact registration cannot discard nonce consumption captured by that closure.
-}
registerStepRuntimeDependencyService ::
    StepRuntime scope planId ->
    RuntimeDependencyPackage scope planId ->
    (ByteString -> IO (Either Text ByteString)) ->
    IO (Either Text ())
registerStepRuntimeDependencyService runtime package service = do
    let (_, packages, services, _) = resourceCarrierCoreRefs (stepRuntimeCarrier runtime)
        route = runtimeDependencyPackageRoute package
        commitment = runtimeDependencyPackageCommitment package
    canonical <- readIORef packages
    if package `notElem` canonical
        then pure (Left "runtime dependency live service has no exact canonical package")
        else atomicModifyIORef' services $ \current ->
            case [(observed, retained) | (existing, observed, retained) <- current, existing == route] of
                [] -> (current ++ [(route, commitment, service)], Right ())
                [(observed, _)]
                    | observed == commitment -> (current, Right ())
                    | otherwise -> (current, Left "runtime dependency live route names another canonical package")
                _ -> (current, Left "runtime dependency live route is duplicated")

{- | Install or replace the live closure for one already-registered exact
package. The closure is held only in the separate live tuple and is never a
field of the canonical package. A route is bound to exactly one registered
package: installing under a route already held under another package's
commitment refuses, and only an entry with the same commitment is replaced, so
a second package can never evict the first package's closure.
-}
replaceStepRuntimeDependencyService ::
    StepRuntime scope planId ->
    RuntimeDependencyPackage scope planId ->
    (ByteString -> IO (Either Text ByteString)) ->
    IO (Either Text ())
replaceStepRuntimeDependencyService runtime package service = do
    let (_, packages, services, _) = resourceCarrierCoreRefs (stepRuntimeCarrier runtime)
        route = runtimeDependencyPackageRoute package
        commitment = runtimeDependencyPackageCommitment package
    canonical <- readIORef packages
    if package `notElem` canonical
        then pure (Left "runtime dependency live service has no exact canonical package")
        else atomicModifyIORef' services $ \current ->
            if any (\(existingRoute, observed, _) -> existingRoute == route && observed /= commitment) current
                then (current, Left "runtime dependency live route is bound to another package")
                else
                    ( filter (\(existingRoute, _, _) -> existingRoute /= route) current ++ [(route, commitment, service)]
                    , Right ()
                    )

{- | Invoke the separately retained live closure only after the exact package,
route, and canonical commitment all match. A refusal returns before the closure
is evaluated.
-}
invokeStepRuntimeDependencyService ::
    StepRuntime scope planId ->
    RuntimeDependencyPackage scope planId ->
    ByteString ->
    IO (Either Text ByteString)
invokeStepRuntimeDependencyService runtime package request = do
    let (_, packages, services, _) = resourceCarrierCoreRefs (stepRuntimeCarrier runtime)
        route = runtimeDependencyPackageRoute package
        commitment = runtimeDependencyPackageCommitment package
    canonical <- readIORef packages
    live <- readIORef services
    if package `notElem` canonical
        then pure (Left "runtime dependency probe has no exact canonical package")
        else case [(observedCommitment, service) | (observedRoute, observedCommitment, service) <- live, observedRoute == route] of
            [(observedCommitment, service)]
                | observedCommitment == commitment -> service request
                | otherwise -> pure (Left "runtime dependency live commitment mismatch")
            [] -> pure (Left "runtime dependency live service is absent")
            _ -> pure (Left "runtime dependency live route is duplicated")

-- | Install the one invocation-local route to the admitted root activation signer.
replaceStepRuntimeActivationSigningService ::
    StepRuntime scope planId ->
    (ByteString -> IO (Either Text ByteString)) ->
    IO ()
replaceStepRuntimeActivationSigningService runtime service =
    let (_, _, _, activation) = resourceCarrierCoreRefs (stepRuntimeCarrier runtime)
     in atomicModifyIORef' activation (const (Just service, ()))

-- | Ask the admitted root to sign one canonical activation manifest.
invokeStepRuntimeActivationSigningService ::
    StepRuntime scope planId ->
    ByteString ->
    IO (Either Text ByteString)
invokeStepRuntimeActivationSigningService runtime request = do
    let (_, _, _, activation) = resourceCarrierCoreRefs (stepRuntimeCarrier runtime)
    service <- readIORef activation
    maybe (pure (Left "runtime activation signing service is absent")) ($ request) service

-- ---------------------------------------------------------------------------
-- The in-process carrier

{- | One exact interpretation's shared carrier, specialized to this unit's
canonical dependency package. Registry and service validation stay above the
primitive shared representation.
-}
type ResourceCarrier scope planId =
    ResourceCarrierCore scope planId (RuntimeDependencyPackage scope planId)

-- | Allocate the shared carrier for trusted interpreter entry points.
newResourceCarrier :: IO (ResourceCarrier scope planId)
newResourceCarrier = Core.newResourceCarrierCore

pushCarriedResource :: ResourceCarrier scope planId -> CarriedResource -> IO ()
pushCarriedResource = Core.pushCarriedResource

readCarriedResources :: ResourceCarrier scope planId -> IO [CarriedResource]
readCarriedResources = Core.readCarriedResources
