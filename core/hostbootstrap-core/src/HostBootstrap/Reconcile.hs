{-# LANGUAGE DataKinds #-}
{-# LANGUAGE FlexibleContexts #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeFamilies #-}

{- | Opaque lifecycle/reconciliation state shared by provider implementations.

The module separates untrusted observations and persisted records from
generative local authority. Constructors for handles, receipts, prepared calls,
verified records, and phase evidence are private.
-}
module HostBootstrap.Reconcile (
    CanonicalPlanSnapshot,
    canonicalPlanSnapshotFormatVersion,
    canonicalPlanSnapshotRoot,
    canonicalPlanSnapshotSpecDigest,
    canonicalPlanSnapshotConfigDigest,
    canonicalPlanSnapshotBytes,
    canonicalPlanSnapshotDigest,
    stepExecutionFor,
    ResourcePhaseName,
    carryManagedResourceSettlement,
    carryManagedResourcePhaseSettlement,
    carryReleasedResourceSettlement,
    withCarriedManagedResource,
    withCarriedManagedResourceOfKind,
    withCarriedManagedResourceReceipt,
    Unclassified,
    Managed,
    Unmanaged,
    Observed,
    Provisioned,
    ReadyPhase,
    Staged,
    Built,
    Running,
    Stopped,
    Destroyed,
    ResourceHandle,
    resourceHandleKey,
    resourceHandleGeneration,
    resourceHandleObservationVersion,
    PlannedResource,
    ProviderResource,
    DurableShareResource,
    DurableAliasResource,
    DockerResource,
    ObjectStoreResource,
    RegistryResource,
    ClusterResource,
    PlannedResourceKind (..),
    plannedResourceKey,
    plannedResourceFrame,
    plannedResourcePlanDigest,
    PlannedEdge,
    withNodeResourceOfKind,
    withNodeGuestAliasProjection,
    withNodeObservedResource,
    withNodeChartWorkloadResource,
    plannedNodeOperation,
    plannedNodePhaseOperation,
    withObservedPlannedResource,
    withObservedProjectResource,
    withPreparedChartWorkloadOperation,
    withPreparedStepChartWorkloadOperation,
    withPreparedRegistryDeployment,
    withPreparedDockerDaemon,
    OwnershipReceipt,
    ownershipReceiptOperationKey,
    validateOwnershipReceipt,
    rebindOwnershipReceipt,
    withPlannedReboundManagedResourceEvidence,
    freshManagedResourcePhase,
    VerifiedResourceRecordBundle,
    resourceRecordKey,
    renderResourceRecordBundle,
    verifyResourceRecordBundle,
    verifyProjectChartResourceRecordBundle,
    withVerifiedResourceRecordBundle,
    ReconcileError (..),
    ConflictDetail (..),
    SafetyDetail (..),
    UnsupportedDetail (..),
    FailureDetail (..),
    RecoveryDisposition (..),
    ChangedKind (..),
    ChangeView (..),
    ForeignObservation (..),
    VerifiedForeignOrigin,
    withVerifiedForeignOrigin,
    AdoptionAuthority,
    withAdoptionAuthority,
    completeAdoption,
    BackendReconcileObservation (..),
    OperationDescriptor,
    plannedOperation,
    plannedAdoptionOperation,
    plannedProjectOperation,
    plannedProjectPhaseOperation,
    plannedGuestAliasOperation,
    operationDescriptorDependencies,
    operationEffectCoordinates,
    pendingReconcileEffects,
    withStepExecutionOperationEffect,
    DependencyProbe,
    DependencySnapshot,
    emptyDependencySnapshot,
    withDependencySnapshotEntry,
    PreparedOperation,
    PreparedPreconditions,
    withPreparedOperation,
    withPreparedZeroDependencyOperation,
    PreparedProviderStart,
    withPreparedProviderStart,
    withPreparedProviderStartParts,
    completePreparedProviderStart,
    ReconcileResult,
    completeReconcile,
    withReconcileResult,
    PersistedJournalPhase (..),
    PersistedJournalRecord (..),
    legalJournalTransition,
    advancePersistedJournalRecord,
    VerifiedJournalRecord,
    verifyPersistedJournalRecord,
    verifyChartPersistedJournalRecord,
    PriorCommitProof,
    withPriorCommitProof,
    completePreparedUnchanged,
    PhaseTransition,
    planMarkReady,
    planStage,
    planBuild,
    planProviderBoot,
    planRun,
    planStop,
    planRestart,
    planDestroy,
    planProviderForceDestroy,
    withStepExecutionPhaseSuccessor,
    PreparedPhaseTransition,
    withPreparedPhaseTransition,
    withPreparedZeroDependencyPhaseTransition,
    preparedPhaseTransitionHandle,
    completePreparedPhaseTransition,
    VerifiedAtPhase,
    PhaseAdvance,
    withPhaseAdvance,
)
where

import Data.ByteString (ByteString)
import Data.List (find)
import qualified Data.List.NonEmpty as NonEmpty
import Data.Maybe (fromMaybe)
import Data.Proxy (Proxy (Proxy))
import Data.Text (Text)
import qualified Data.Text as Text
import Data.Word (Word64)
import GHC.TypeLits (KnownSymbol, Symbol, symbolVal)
import HostBootstrap.Config.Class (ProjectCfg (cfgContext, cfgResourceEnvelope))
import HostBootstrap.Config.Schema (validatedConfigValue)
import qualified HostBootstrap.Context as Context
import HostBootstrap.HostConfig (HostConfig)
import qualified HostBootstrap.Lifecycle.Dependency.Internal as Dependency
import HostBootstrap.Lifecycle.Execution (withStepExecutionEffectSuccessor)
import HostBootstrap.Lifecycle.Execution.Internal (
    CarriedFrame (..),
    CarriedOperation (..),
    CarriedResource,
    ExecutionNode (..),
    ObservationVersion (..),
    PlanExecutionPackage,
    ResourceGeneration (..),
    StepExecution,
    StepRuntime,
    carriedResourceGeneration,
    carriedResourceIsOwned,
    carriedResourceKey,
    carriedResourceObservationVersion,
    carriedResourceOwnershipOperation,
    mintPlanExecutionPackage,
    mintSettledCarriedResource,
    mintStepExecution,
    planExecutionPackageResourceDependencies,
    planExecutionPackageResourceMembers,
    pushCarriedResource,
    readCarriedResources,
    requestStepPendingEffectKernel,
    stepExecutionFrame,
    stepExecutionNode,
    stepExecutionOperationKey,
    stepExecutionPackage,
    stepExecutionPlanDigest,
    stepExecutionRuntime,
    stepRuntimeCarrier,
 )
import HostBootstrap.Lifecycle.Plan (
    CanonicalPlanSnapshot,
    ChartWorkloadResource,
    canonicalPlanSnapshotBytes,
    canonicalPlanSnapshotConfigDigest,
    canonicalPlanSnapshotDigest,
    canonicalPlanSnapshotFormatVersion,
    canonicalPlanSnapshotRoot,
    canonicalPlanSnapshotSpecDigest,
    chartWorkloadResourceKeyKernel,
    forwardKernel,
    plannedResourceDependencyKindsKernel,
    plannedResourceKindKeyKernel,
    plannedResourceMembersKernel,
    plannedResourcePlanDigestKernel,
    plannedStepOperationKeyKernel,
    projectPlanExecutionTermsKernel,
    projectPlanValidatedConfigKernel,
    withChartWorkloadResourceDetailsKernel,
    withCompatibilityNodeGuestAliasProjectionKernel,
    withCompatibilityNodeResourceOfKindKernel,
    withExecutionChartWorkloadResourceKernel,
 )
import HostBootstrap.Lifecycle.Prepared (
    PreparedGate,
    preparedGateAttempt,
    preparedGateFence,
    preparedGateJournalVersion,
    preparedGateOperation,
    preparedGatePlan,
 )
import HostBootstrap.Lifecycle.Prepared.Internal (
    GateCallDigest (GateCallDigest),
    GateUnknownPhase (GateUnknownPhase),
    effectBindingPendingPhase,
    managedPhaseCoordinates,
    managedPhaseUnknown,
    preparedGateEffect,
 )
import HostBootstrap.Lifecycle.ResourceRecord (
    VerifiedResourceRecordBundle,
    renderResourceRecordBundleKernel,
    resourceRecordKeyKernel,
    verifyExactResourceRecordBundleKernel,
    verifyResourceRecordBundleKernel,
    withVerifiedResourceRecordBundleKernel,
 )
import HostBootstrap.ProjectPlan (
    ClusterResource,
    DockerResource,
    DurableAliasResource,
    DurableShareResource,
    ObjectStoreResource,
    PlanError (..),
    PlannedEdge,
    PlannedResource,
    PlannedResourceKind (..),
    PlannedStep,
    ProjectPlan,
    ProviderResource,
    RegistryResource,
 )
import qualified HostBootstrap.ProjectPlan as ProjectPlan
import qualified HostBootstrap.Readiness.Kernel as ProbeKernel
import HostBootstrap.Reconcile.Error (
    ConflictDetail (..),
    FailureDetail (..),
    ReconcileError (..),
    RecoveryDisposition (..),
    SafetyDetail (..),
    UnsupportedDetail (..),
 )
import HostBootstrap.Reconcile.ProviderStart.Internal (
    FreshManagedPhaseAuthority (..),
    ProviderStartBackendResult (..),
    ProviderStartProjectionAuthority (..),
 )
import HostBootstrap.Step (EffectPreflight, operationKeyText)

{- | Project an execution descriptor from an admitted plan and its indexed node.

The plan and node share @scope@, @planId@, and @configId@; the runtime shares
@scope@ and @planId@. The hidden @HostBootstrap.Lifecycle.Plan@
@projectPlanExecutionTermsKernel@ projects the stable plan and configuration
digests, node identity, frame, operation key, ordered dependency prefix, and
declared projected operations.
-}
stepExecutionFor ::
    (ProjectCfg cfg) =>
    ProjectPlan scope specDigest planId configId cfg ->
    HostConfig ->
    StepRuntime scope planId ->
    PlannedStep scope planId configId (cfg scope) ->
    StepExecution scope planId
stepExecutionFor plan cfg runtime plannedStep =
    mintProjectedStepExecution
        cfg
        package
        runtime
  where
    ((specDigest, planDigest, configDigest, identity), (profile, generation, project, root), (operation, frame, dependencies, projected, chartWorkload)) =
        projectPlanExecutionTermsKernel plan plannedStep
    context = cfgContext (validatedConfigValue (projectPlanValidatedConfigKernel plan))
    frameContext
        | Context.currentFrame context == frame = Just context
        | otherwise = Nothing
    package =
        mintPlanExecutionPackage
            specDigest
            planDigest
            configDigest
            identity
            profile
            generation
            project
            root
            ExecutionNode
                { executionNodeOperationKey = operation
                , executionNodeFrame = frame
                , executionNodeDependencies = dependencies
                , executionNodeProjectedKeys = projected
                , executionNodeChartWorkload = chartWorkload
                }
            (either (Left . Text.pack . show) Right (plannedResourceDependencyKindsKernel plan plannedStep))
            (either (Left . Text.pack . show) Right (plannedResourceMembersKernel plan plannedStep))
            frameContext
            (cfgResourceEnvelope (validatedConfigValue (projectPlanValidatedConfigKernel plan)))

-- | The one low-level descriptor constructor path.
mintProjectedStepExecution ::
    HostConfig ->
    PlanExecutionPackage scope planId ->
    StepRuntime scope planId ->
    StepExecution scope planId
mintProjectedStepExecution = mintStepExecution

{- | Carry managed state together with the sole canonical durable settlement
member.  The receipt is checked against the exact handle, and the resource key
must be this node's own operation or a declared projection. Chain publishes
these retained bytes before acknowledging the corresponding journal outcome.
-}
carryManagedResourceSettlement ::
    forall scope planId id resource phase.
    (KnownSymbol (ResourcePhaseName phase)) =>
    StepExecution scope planId ->
    ResourceHandle scope planId id resource Managed phase ->
    OwnershipReceipt scope planId id resource ->
    Text ->
    IO (Either ReconcileError ())
carryManagedResourceSettlement execution handle receipt adapter =
    carryResourceSettlementAt
        execution
        handle
        receipt
        Nothing
        (resourceHandleObservationVersion handle)
        (resourcePhaseText (Proxy :: Proxy phase))
        adapter
        True

{- | Carry an already-proved managed phase advance.  The exact predecessor
bytes travel beside the successor, allowing Chain to compare-and-swap only
the expected version while preserving receipt identity. Only this node's own
operation or a declared projection may carry the advance.
-}
carryManagedResourcePhaseSettlement ::
    forall scope planId id resource phase.
    (KnownSymbol (ResourcePhaseName phase)) =>
    StepExecution scope planId ->
    PhaseAdvance scope planId id resource phase ->
    Text ->
    IO (Either ReconcileError ())
carryManagedResourcePhaseSettlement execution (PhaseAdvance handle receipt (VerifiedAtPhase sourcePhase _)) adapter
    | resourceHandleObservationVersion handle <= 1 =
        pure (Left (Failure (FailureDetail "carry phase settlement" "predecessor version is unavailable" DoNotRetry)))
    | otherwise = do
        let predecessorVersion = resourceHandleObservationVersion handle - 1
        case settlementBytes execution handle receipt predecessorVersion sourcePhase adapter True of
            Left failure -> pure (Left failure)
            Right expected ->
                carryResourceSettlementAt
                    execution
                    handle
                    receipt
                    (Just expected)
                    (resourceHandleObservationVersion handle)
                    (resourcePhaseText (Proxy :: Proxy phase))
                    adapter
                    True

{- | Carry the stable member's released disposition.  Release advances the
record version and never deletes the member, so recovery retains exact
negative evidence for the resource. Only this node's own operation or a
declared projection may carry the release.
-}
carryReleasedResourceSettlement ::
    forall scope planId id resource phase.
    (KnownSymbol (ResourcePhaseName phase)) =>
    StepExecution scope planId ->
    ResourceHandle scope planId id resource Managed phase ->
    OwnershipReceipt scope planId id resource ->
    Text ->
    IO (Either ReconcileError ())
carryReleasedResourceSettlement execution handle receipt adapter
    | resourceHandleObservationVersion handle == maxBound =
        pure (Left (Failure (FailureDetail "carry released resource" "record version overflow" DoNotRetry)))
    | otherwise = case settlementBytes execution handle receipt (resourceHandleObservationVersion handle) phase adapter True of
        Left failure -> pure (Left failure)
        Right expected ->
            carryResourceSettlementAt
                execution
                handle
                receipt
                (Just expected)
                (resourceHandleObservationVersion handle + 1)
                phase
                adapter
                False
  where
    phase = resourcePhaseText (Proxy :: Proxy phase)

carryResourceSettlementAt ::
    StepExecution scope planId ->
    ResourceHandle scope planId id resource Managed phase ->
    OwnershipReceipt scope planId id resource ->
    Maybe ByteString ->
    Word64 ->
    Text ->
    Text ->
    Bool ->
    IO (Either ReconcileError ())
carryResourceSettlementAt execution handle receipt expected version phase adapter owned =
    case settlementFrame execution handle receipt of
        Left failure -> pure (Left failure)
        Right frame -> case settlementBytes execution handle receipt version phase adapter owned of
            Left failure -> pure (Left failure)
            Right bytes -> case receipt of
                OwnershipReceipt _ generation operation -> do
                    pushCarriedResource
                        (stepRuntimeCarrier (stepExecutionRuntime execution))
                        (mintSettledCarriedResource key (ResourceGeneration generation) (ObservationVersion version) (CarriedFrame frame) (CarriedOperation operation) owned expected bytes)
                    pure (Right ())
  where
    key = resourceHandleKey handle

settlementBytes ::
    StepExecution scope planId ->
    ResourceHandle scope planId id resource Managed phase ->
    OwnershipReceipt scope planId id resource ->
    Word64 ->
    Text ->
    Text ->
    Bool ->
    Either ReconcileError ByteString
settlementBytes execution handle receipt@(OwnershipReceipt _ generation operation) version phase adapter owned = do
    frame <- settlementFrame execution handle receipt
    either (Left . resourceRecordFailure) Right $
        renderResourceRecordBundleKernel
            (stepExecutionPlanDigest execution)
            frame
            (resourceHandleKey handle)
            generation
            operation
            version
            phase
            adapter
            owned

-- Settlement publication belongs to the node whose own/projected gate Chain
-- acknowledges. Dependency readback uses nodeResources without transferring it.
settlementFrame ::
    StepExecution scope planId ->
    ResourceHandle scope planId id resource Managed phase ->
    OwnershipReceipt scope planId id resource ->
    Either ReconcileError Text
settlementFrame execution handle receipt = do
    validateOwnershipReceipt handle receipt
    if key == executionNodeOperationKey node || key `elem` executionNodeProjectedKeys node
        then Right (executionNodeFrame node)
        else
            Left
                ( Conflict
                    ( ConflictDetail
                        key
                        "this node's own operation or a declared projected operation"
                        "a resource outside this node's settlement view"
                        "carry settlement only for a resource owned by this node"
                    )
                )
  where
    key = resourceHandleKey handle
    node = stepExecutionNode execution

{- | Read one carried managed resource back under fresh generative indices, so
this node can supply it with a matching probe in a 'DependencySnapshot' for
fresh preparation through 'withPreparedOperation'.

The key must be one this node may name — its own, or a member of its exact
ordered plan prefix — so a node reaches the resource it acquired and the ones it
declared an edge to, and no others. Its own is admitted because a relation a node
performs may depend on the resource that same node just acquired: the carrier is
where a managed handle lives for the interpretation, so the acquiring node
publishes it there rather than threading a generative handle through call
signatures. The continuation is rank-2, so the recovered @dependencyId@ is a
skolem the caller cannot choose and the handle can only be paired with a probe
minted in the same continuation.
-}
withCarriedManagedResource ::
    StepExecution scope planId ->
    Text ->
    ( forall dependencyId dependency phase.
      ResourceHandle scope planId dependencyId dependency Managed phase ->
      result
    ) ->
    IO (Either ReconcileError result)
withCarriedManagedResource execution dependencyKey consume
    | dependencyKey `notElem` map fst (nodeResources execution) =
        pure
            ( Left
                ( Conflict
                    ( ConflictDetail
                        dependencyKey
                        "this node's own operation or a member of its plan dependency prefix"
                        "an operation this node neither owns nor depends on"
                        "declare the dependency in the plan before adopting its handle"
                    )
                )
            )
    | otherwise = do
        carried <- carriedManagedEntries execution dependencyKey
        pure $ case carried of
            [] ->
                Left
                    ( Failure
                        ( FailureDetail
                            "adopt carried dependency"
                            ( "no managed resource has been carried for plan dependency "
                                <> dependencyKey
                            )
                            ReprobeBeforeRetry
                        )
                    )
            (entry : _) ->
                Right
                    ( consume
                        ( ResourceHandle
                            (carriedResourceKey entry)
                            (resourceGenerationWord (carriedResourceGeneration entry))
                            (observationVersionWord (carriedResourceObservationVersion entry))
                        )
                    )

withCarriedManagedResourceOfKind ::
    StepExecution scope planId ->
    PlannedResource scope planId dependencyId dependency frame ->
    (forall phase. ResourceHandle scope planId dependencyId dependency Managed phase -> result) ->
    IO (Either ReconcileError result)
withCarriedManagedResourceOfKind execution planned consume
    | plannedResourceKey planned `notElem` map fst (nodeResources execution) =
        pure
            ( Left
                ( Conflict
                    ( ConflictDetail
                        (plannedResourceKey planned)
                        "this node's own operation or a member of its plan dependency prefix"
                        "an operation this node neither owns nor depends on"
                        "declare the dependency in the plan before adopting its handle"
                    )
                )
            )
    | otherwise = do
        carried <- carriedManagedEntries execution (plannedResourceKey planned)
        pure $ case carried of
            [entry] ->
                Right
                    (consume (ResourceHandle (carriedResourceKey entry) (resourceGenerationWord (carriedResourceGeneration entry)) (observationVersionWord (carriedResourceObservationVersion entry))))
            [] -> Left (Failure (FailureDetail "adopt carried dependency" "the exact managed dependency is absent" ReprobeBeforeRetry))
            _ -> Left (Conflict (ConflictDetail (plannedResourceKey planned) "one carried managed dependency" "duplicate carried entries" "retain one settlement per planned resource"))

{- | Recover the exact invocation-local managed handle and ownership receipt
that an acknowledged settlement carried for a fixed successor.

The ownership operation was already validated when the canonical settlement
bytes were produced. It remains a separate private tuple field so this opener
does not decode authority from stable bytes. The rank-2 continuation prevents
the freshly rebound resource identity from escaping.
-}
withCarriedManagedResourceReceipt ::
    StepExecution scope planId ->
    Text ->
    ( forall dependencyId dependency phase.
      ResourceHandle scope planId dependencyId dependency Managed phase ->
      OwnershipReceipt scope planId dependencyId dependency ->
      result
    ) ->
    IO (Either ReconcileError result)
withCarriedManagedResourceReceipt execution dependencyKey consume
    | dependencyKey `notElem` map fst (nodeResources execution) =
        pure
            ( Left
                ( Conflict
                    ( ConflictDetail
                        dependencyKey
                        "this node's own operation or a member of its plan dependency prefix"
                        "an operation this node neither owns nor depends on"
                        "declare the dependency in the plan before adopting its ownership evidence"
                    )
                )
            )
    | otherwise = do
        carried <- carriedManagedEntries execution dependencyKey
        pure $ case carried of
            [] -> missing "no settled managed resource has been carried for the plan dependency"
            [entry]
                | Text.null (carriedOperationText (carriedResourceOwnershipOperation entry)) -> missing "the carried ownership operation is empty"
                | otherwise ->
                    Right
                        ( consume
                            ( ResourceHandle
                                (carriedResourceKey entry)
                                (resourceGenerationWord (carriedResourceGeneration entry))
                                (observationVersionWord (carriedResourceObservationVersion entry))
                            )
                            ( OwnershipReceipt
                                (carriedResourceKey entry)
                                (resourceGenerationWord (carriedResourceGeneration entry))
                                (carriedOperationText (carriedResourceOwnershipOperation entry))
                            )
                        )
            _ -> missing "the carried ownership registry contains duplicate resource keys"
  where
    missing reason =
        Left
            ( Failure
                ( FailureDetail
                    "adopt carried ownership evidence"
                    (reason <> ": " <> dependencyKey)
                    ReprobeBeforeRetry
                )
            )

carriedManagedEntries :: StepExecution scope planId -> Text -> IO [CarriedResource]
carriedManagedEntries execution key = do
    entries <- readCarriedResources (stepRuntimeCarrier (stepExecutionRuntime execution))
    pure (filter (\entry -> carriedResourceKey entry == key && carriedResourceIsOwned entry) entries)

data Unclassified
data Managed
data Unmanaged
data Observed
data Provisioned
data ReadyPhase
data Staged
data Built
data Running
data Stopped
data Destroyed

-- | The canonical stable phase written for each typed resource handle.
type family ResourcePhaseName phase :: Symbol where
    ResourcePhaseName Observed = "observed"
    ResourcePhaseName Provisioned = "provisioned"
    ResourcePhaseName ReadyPhase = "ready"
    ResourcePhaseName Staged = "staged"
    ResourcePhaseName Built = "built"
    ResourcePhaseName Running = "running"
    ResourcePhaseName Stopped = "stopped"
    ResourcePhaseName Destroyed = "destroyed"

resourcePhaseText :: forall phase. (KnownSymbol (ResourcePhaseName phase)) => Proxy phase -> Text
resourcePhaseText _ = Text.pack (symbolVal (Proxy :: Proxy (ResourcePhaseName phase)))

data ResourceHandle scope planId id resource ownership phase
    = ResourceHandle Text Word64 Word64

type role ResourceHandle nominal nominal nominal nominal nominal nominal

resourceHandleKey ::
    ResourceHandle scope planId id resource ownership phase ->
    Text
resourceHandleKey (ResourceHandle key _ _) = key

resourceHandleGeneration ::
    ResourceHandle scope planId id resource ownership phase ->
    Word64
resourceHandleGeneration (ResourceHandle _ generation _) = generation

resourceHandleObservationVersion ::
    ResourceHandle scope planId id resource ownership phase ->
    Word64
resourceHandleObservationVersion (ResourceHandle _ _ version) = version

plannedResourceKey ::
    PlannedResource scope planId id resource frame ->
    Text
plannedResourceKey = ProjectPlan.plannedResourceKey

plannedResourceFrame ::
    PlannedResource scope planId id resource frame ->
    Text
plannedResourceFrame = ProjectPlan.plannedResourceFrame

{- | The plan digest this resource was resolved from. The prepare gate is
checked against it, so a gate recorded in another plan's journal cannot
prepare this plan's operation.
-}
plannedResourcePlanDigest ::
    PlannedResource scope planId id resource frame ->
    Text
plannedResourcePlanDigest = plannedResourcePlanDigestKernel

{- | The closed plan-kernel resource-family set used to filter dependency
descriptors.  Reconciliation consumes it; it cannot extend the relation.
-}

-- The plan owns family keys; this closed relation supplies each family's
-- baseline readiness condition without duplicating those keys here.
resourceEdgeReadinessKind :: Text -> Maybe ProbeKernel.BackendProbeKind
resourceEdgeReadinessKind key
    | key == plannedResourceKindKeyKernel ProviderResourceKind = Just ProbeKernel.ProviderRespondingKind
    | key == plannedResourceKindKeyKernel DurableShareResourceKind = Just ProbeKernel.DurableShareKind
    | key == plannedResourceKindKeyKernel DockerResourceKind = Just ProbeKernel.DockerDaemonKind
    | key == plannedResourceKindKeyKernel ObjectStoreResourceKind = Just ProbeKernel.ObjectStoreRolloutKind
    | key == plannedResourceKindKeyKernel RegistryResourceKind = Just ProbeKernel.RegistryServingKind
    | key == plannedResourceKindKeyKernel ClusterResourceKind = Just ProbeKernel.ClusterApiKind
    | otherwise = Nothing

resourceDependencyKind :: (Text, Bool) -> (Text, Maybe ProbeKernel.BackendProbeKind)
resourceDependencyKind (key, isProvider)
    | isProvider = (key, Just ProbeKernel.ProviderRespondingKind)
    | otherwise = (key, resourceEdgeReadinessKind key)

{- | The precondition edges an operation seals, read from its ordered resource
prefix.

The in-VM Docker daemon is in that prefix for resource identity but is not a
precondition-set member. Its one consumer, the image build, holds it through a
polled 'Ready'; a later node, including one running inside a container the daemon
hosts, has no observation of the daemon's service to seal.
-}
preconditionEdges :: [(Text, Bool)] -> [(Text, Maybe ProbeKernel.BackendProbeKind)]
preconditionEdges =
    map resourceDependencyKind . filter ((/= plannedResourceKindKeyKernel DockerResourceKind) . fst)

dependencyProjectionFailure :: Text -> Either ReconcileError value
dependencyProjectionFailure detail = Left (Failure (FailureDetail "plan resource dependencies" detail DoNotRetry))

{- | Resolve a resource __this node may name__ as a planned resource (§ CC):
either its own, or one member of its exact ordered plan prefix.

A step action never receives the 'ProjectPlan': it receives the descriptor the
plan minted for its own node. That descriptor carries the node's own key and
frame together with its edge set and each member's frame, which is everything a
planned resource is — so a node can name what it acquires and what it declared a
dependency on, and nothing else. A key outside that set is refused even when the
plan contains it, because acting on a resource a node did not declare an edge to
is acting on a precondition the plan never ordered.
-}
withNodeResourceOfKind ::
    StepExecution scope planId ->
    PlannedResourceKind resource ->
    Text ->
    ( forall id frame.
      PlannedResource scope planId id resource frame ->
      result
    ) ->
    Either ReconcileError result
withNodeResourceOfKind execution resourceKind requestedKey consume = do
    resources <- either dependencyProjectionFailure Right (planExecutionPackageResourceMembers (stepExecutionPackage execution))
    mapPlanProjection
        ( withCompatibilityNodeResourceOfKindKernel
            (stepExecutionPlanDigest execution)
            resources
            resourceKind
            requestedKey
            consume
        )

{- | Derive the provider-guest durable alias from __this node's own__ declared
projection.

'HostBootstrap.ProjectPlan.withProviderGuestAliasProjection' derives the same
relating resource from the exact project plan. This is the compatibility
descriptor route: the alias key must be one the plan validated as
a projection of this node, and the provider must come before the durable share in
the node's own plan order. Validation already guarantees the declaring node is
the last resource the key names — the durable share — so the node holds every
input the relation needs, and it cannot mint an alias identity the plan did not
admit.
-}
withNodeGuestAliasProjection ::
    StepExecution scope planId ->
    PlannedResource scope planId providerId ProviderResource providerFrame ->
    PlannedResource scope planId shareId DurableShareResource shareFrame ->
    ( forall aliasId.
      PlannedResource scope planId aliasId DurableAliasResource shareFrame ->
      PlannedEdge
        scope
        planId
        aliasId
        DurableAliasResource
        shareFrame
        shareId
        DurableShareResource
        shareFrame ->
      result
    ) ->
    Either ReconcileError result
withNodeGuestAliasProjection execution provider share consume = do
    resources <- either dependencyProjectionFailure Right (planExecutionPackageResourceMembers (stepExecutionPackage execution))
    mapPlanProjection
        ( withCompatibilityNodeGuestAliasProjectionKernel
            (stepExecutionPlanDigest execution)
            [(key, frame) | (key, frame, _) <- resources]
            (executionNodeProjectedKeys (stepExecutionNode execution))
            provider
            share
            consume
        )

mapPlanProjection :: Either PlanError result -> Either ReconcileError result
mapPlanProjection = either (Left . planProjectionError) Right

withNodeChartWorkloadResource ::
    StepExecution scope planId ->
    (forall resourceId frame. ChartWorkloadResource scope planId resourceId frame -> result) ->
    Either ReconcileError result
withNodeChartWorkloadResource execution consume =
    mapPlanProjection
        ( withExecutionChartWorkloadResourceKernel
            (stepExecutionPlanDigest execution)
            (stepExecutionOperationKey execution)
            (stepExecutionFrame execution)
            (executionNodeChartWorkload (stepExecutionNode execution))
            consume
        )

planProjectionError :: PlanError -> ReconcileError
planProjectionError projectionFailure =
    case projectionFailure of
        PlanResourceOperationMissing key ->
            Failure
                ( FailureDetail
                    "resolve planned resource"
                    ("operation key is absent from the validated plan: " <> key)
                    DoNotRetry
                )
        PlanResourceKindMismatch key expectedKind ->
            Conflict
                ( ConflictDetail
                    key
                    ("operation key for " <> expectedKind)
                    "operation key belongs to another resource family"
                    "use the closed plan resource kind associated with this operation"
                )
        PlanDependencyEdgeMissing target dependency ->
            Conflict
                ( ConflictDetail
                    target
                    ("dependency in the validated prefix: " <> dependency)
                    "no such plan edge"
                    "use an edge derived from the finalized project plan"
                )
        PlanResourceBindingMismatch field expected observed ->
            Conflict
                ( ConflictDetail
                    field
                    expected
                    observed
                    "use resources projected from the same plan or node"
                )
        PlanNodeResourceOutsidePrefix key ->
            Failure
                ( FailureDetail
                    "resolve node resource"
                    ( "operation key is neither this node's own nor in its plan "
                        <> "dependency prefix: "
                        <> key
                    )
                    DoNotRetry
                )
        PlanProjectedOperationMissing key ->
            Conflict
                ( ConflictDetail
                    key
                    "an operation this node projects"
                    "an operation the plan did not place under this node"
                    "declare the projection on the step that performs it"
                )
        PlanDraftRootMismatch _ _ -> invalidProjection
        PlanDraftSpecificationMismatch _ _ -> invalidProjection
        PlanDraftConfigurationMismatch _ _ -> invalidProjection
        PlanProjectedRootInvalid _ -> invalidProjection
        PlanRecoveryEvidenceMismatch _ _ _ -> invalidProjection
        PlanHandoffEvidenceMismatch _ _ _ -> invalidProjection
        InvalidProjectPlan _ -> invalidProjection
  where
    invalidProjection =
        Failure
            ( FailureDetail
                "project plan projection"
                (Text.pack (show projectionFailure))
                DoNotRetry
            )

{- | Observe one of this node's nameable resources, checking the planned value
came out of the same interpretation the descriptor names.

The plan-level 'withObservedPlannedResource' takes the plan for symmetry and
never reads it; here the descriptor's digest is a real comparison, because a step
action holds only descriptors and could otherwise pair a planned resource from
another plan with this node's gate.
-}
withNodeObservedResource ::
    StepExecution scope planId ->
    PlannedResource scope planId id resource frame ->
    Word64 ->
    Word64 ->
    ( ResourceHandle scope planId id resource Unclassified Observed ->
      result
    ) ->
    Either ReconcileError result
withNodeObservedResource execution planned generation version consume
    | plannedResourcePlanDigest planned /= stepExecutionPlanDigest execution =
        Left
            ( Conflict
                ( ConflictDetail
                    (plannedResourceKey planned)
                    ("a planned resource from plan " <> stepExecutionPlanDigest execution)
                    ("a planned resource from plan " <> plannedResourcePlanDigest planned)
                    "resolve the resource through this node's own descriptor"
                )
            )
    | otherwise = withObservedPlannedResourceValues planned generation version consume

{- | Plan one operation on __this node's own__ resource.

The plan-level 'plannedOperation' reads the target's ordered edge set out of the
plan. A step action has no plan, but it has its own node's edge set on the
descriptor, which is the same list for the same node — so this is restricted to
the node's own resource rather than any planned one. Reconciliation narrows the
prefix to its resource-bearing members exactly as the plan-level route does.
-}
plannedNodeOperation ::
    StepExecution scope planId ->
    PlannedResource scope planId id resource frame ->
    ResourceHandle scope planId id resource Unclassified Observed ->
    Text ->
    Either
        ReconcileError
        (OperationDescriptor scope planId id resource Observed Provisioned)
plannedNodeOperation = plannedNodeDescriptor ReservationEffect

{- | Plan a managed phase operation on __this node's own__ resource.

Unlike an acquisition descriptor, this route requires the matching ownership
receipt and an opaque legal transition minted from the same handle.  The
descriptor retains the transition's exact @from@/@to@ indices; it therefore
cannot be substituted for an acquisition descriptor when the prepared phase
package is minted below.
-}
plannedNodePhaseOperation ::
    StepExecution scope planId ->
    PlannedResource scope planId id resource frame ->
    ResourceHandle scope planId id resource Managed fromPhase ->
    OwnershipReceipt scope planId id resource ->
    PhaseTransition scope planId id resource fromPhase toPhase ->
    Text ->
    Either
        ReconcileError
        (OperationDescriptor scope planId id resource fromPhase toPhase)
plannedNodePhaseOperation execution planned handle receipt transition callDigest = do
    validateOwnershipReceipt handle receipt
    validatePhaseTransitionBinding handle transition
    plannedNodeDescriptor (managedPhaseEffect transition) execution planned handle callDigest

plannedNodeDescriptor ::
    OperationJournalEffect ->
    StepExecution scope planId ->
    PlannedResource scope planId id resource frame ->
    ResourceHandle scope planId id resource ownership phase ->
    Text ->
    Either
        ReconcileError
        (OperationDescriptor scope planId id resource fromPhase toPhase)
plannedNodeDescriptor effect execution planned handle callDigest
    | plannedResourcePlanDigest planned /= stepExecutionPlanDigest execution =
        Left
            ( Conflict
                ( ConflictDetail
                    (plannedResourceKey planned)
                    ("a planned resource from plan " <> stepExecutionPlanDigest execution)
                    ("a planned resource from plan " <> plannedResourcePlanDigest planned)
                    "resolve the resource through this node's own descriptor"
                )
            )
    | plannedResourceKey planned /= stepExecutionOperationKey execution =
        Left
            ( Conflict
                ( ConflictDetail
                    (plannedResourceKey planned)
                    ("this node's own operation " <> stepExecutionOperationKey execution)
                    "another node's operation"
                    "plan an operation on the node's own resource"
                )
            )
    | plannedResourceKey planned /= resourceHandleKey handle =
        Left
            ( Conflict
                ( ConflictDetail
                    (resourceHandleKey handle)
                    ("planned target " <> plannedResourceKey planned)
                    "different observed target"
                    "prepare the handle obtained from the same planned resource"
                )
            )
    | nullText callDigest =
        Left (Failure (FailureDetail "plan operation" "call digest is empty" DoNotRetry))
    | otherwise = do
        dependencies <- either dependencyProjectionFailure Right (planExecutionPackageResourceDependencies (stepExecutionPackage execution))
        Right (OperationDescriptor (plannedResourcePlanDigest planned) (plannedResourceKey planned) callDigest effect (preconditionEdges dependencies))

{- | Every resource this node may name, in plan order: its dependency prefix
followed by its own.
-}
nodeResources :: StepExecution scope planId -> [(Text, Text)]
nodeResources execution =
    executionNodeDependencies node
        ++ [(executionNodeOperationKey node, executionNodeFrame node)]
  where
    node = stepExecutionNode execution

withObservedPlannedResource ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedResource scope planId id resource frame ->
    Word64 ->
    Word64 ->
    ( ResourceHandle scope planId id resource Unclassified Observed ->
      result
    ) ->
    Either ReconcileError result
withObservedPlannedResource _ = withObservedPlannedResourceValues

{- | Observe a resource projected from one exact admitted project plan.

The shared @scope@ and @planId@ indices reject a resource from another
admission before the raw backend generation can be paired with it. This is
the project-plan spelling of 'withObservedPlannedResource'.
-}
withObservedProjectResource ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedResource scope planId id resource frame ->
    Word64 ->
    Word64 ->
    ( ResourceHandle scope planId id resource Unclassified Observed ->
      result
    ) ->
    Either ReconcileError result
withObservedProjectResource = withObservedPlannedResource

{- | Prepare one admitted chart resource against its exact ready cluster
dependency and durable gate. The chart handle and descriptor are derived here;
no caller can construct either representation.
-}
withPreparedChartWorkloadOperation ::
    ChartWorkloadResource scope planId chartId chartFrame ->
    ResourceHandle scope planId clusterId ClusterResource Managed clusterPhase ->
    DependencyProbe scope planId clusterId ClusterResource readiness ->
    Text ->
    Maybe (PriorCommitProof scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame)) ->
    PreparedGate ->
    ( forall operationKey callDigest attempt journalVersion.
      [Text] ->
      ResourceHandle scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) Unclassified Observed ->
      PreparedOperation scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) operationKey callDigest attempt journalVersion ->
      PreparedPreconditions scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) operationKey callDigest attempt journalVersion ->
      result
    ) ->
    IO (Either ReconcileError result)
withPreparedChartWorkloadOperation = withPreparedChartOperation Nothing

-- | Bind a pending chart call through the same step that owns the chart.
withPreparedStepChartWorkloadOperation ::
    StepExecution scope planId ->
    ChartWorkloadResource scope planId chartId chartFrame ->
    ResourceHandle scope planId clusterId ClusterResource Managed clusterPhase ->
    DependencyProbe scope planId clusterId ClusterResource readiness ->
    Text ->
    Maybe (PriorCommitProof scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame)) ->
    PreparedGate ->
    ( forall operationKey callDigest attempt journalVersion.
      [Text] ->
      ResourceHandle scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) Unclassified Observed ->
      PreparedOperation scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) operationKey callDigest attempt journalVersion ->
      PreparedPreconditions scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) operationKey callDigest attempt journalVersion ->
      result
    ) ->
    IO (Either ReconcileError result)
withPreparedStepChartWorkloadOperation execution = withPreparedChartOperation (Just execution)

withPreparedChartOperation ::
    Maybe (StepExecution scope planId) ->
    ChartWorkloadResource scope planId chartId chartFrame ->
    ResourceHandle scope planId clusterId ClusterResource Managed clusterPhase ->
    DependencyProbe scope planId clusterId ClusterResource readiness ->
    Text ->
    Maybe (PriorCommitProof scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame)) ->
    PreparedGate ->
    ( forall operationKey callDigest attempt journalVersion.
      [Text] ->
      ResourceHandle scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) Unclassified Observed ->
      PreparedOperation scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) operationKey callDigest attempt journalVersion ->
      PreparedPreconditions scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) operationKey callDigest attempt journalVersion ->
      result
    ) ->
    IO (Either ReconcileError result)
withPreparedChartOperation execution chart cluster probe callDigest prior gate consume
    | Text.null callDigest = pure (Left (Failure (FailureDetail "prepare chart workload" "call digest must be non-empty" DoNotRetry)))
    | preparedGateFence gate == 0 = pure (Left (Failure (FailureDetail "prepare chart workload" "gate fence must be positive" DoNotRetry)))
    | preparedGateJournalVersion gate == 0 = pure (Left (Failure (FailureDetail "prepare chart workload" "gate journal version must be positive" DoNotRetry)))
    | otherwise =
        withChartWorkloadResourceDetailsKernel chart $ \_ _ _ _ _ _ _ _ _ _ planDigest clusterKey ->
            if resourceHandleKey cluster /= clusterKey
                then pure (Left (Conflict (ConflictDetail operationKey clusterKey (resourceHandleKey cluster) "use the chart declaration's exact ready cluster")))
                else
                    let descriptor = OperationDescriptor planDigest operationKey callDigest ReservationEffect [(clusterKey, Just ProbeKernel.ClusterApiKind)]
                        snapshot = withDependencySnapshotEntry cluster probe emptyDependencySnapshot
                        deliver active =
                            withPreparedOperation descriptor snapshot active $ \prepared exact ->
                                let observed = ResourceHandle operationKey chartGeneration (preparedGateJournalVersion active)
                                 in consume (operationDescriptorDependencies descriptor) observed prepared exact
                     in case (execution, preparedGateEffect gate) of
                            (Just step, Just (GateUnknownPhase phase, _))
                                | phase == effectBindingPendingPhase ->
                                    withStepExecutionOperationEffect step descriptor deliver
                            _ -> deliver gate
  where
    operationKey = chartWorkloadResourceKeyKernel chart
    -- The chart's generation is its own: the prior committed record's, else the
    -- first. It never follows the lease, whose fence only rotates upward.
    chartGeneration = case prior of
        Just (PriorCommitProof (OwnershipReceipt _ generation _)) -> generation
        Nothing -> 1

{- | Prepare the acquisition of the registry Deployment this node owns.

The registry is a cluster-hosted object (§ CC), so its one plan dependency is the
ready cluster it is applied to, exactly as a chart's is: the descriptor names that
single 'ProbeKernel.ClusterApiKind' edge and the snapshot carries the supplied
managed cluster handle and probe, which the traversal re-runs at prepare time. The
registry and cluster planned resources must come from this node's own plan, the
registry must be this node's own operation, and the cluster must be a member of the
node's plan prefix whose key is the supplied handle's; each mismatch refuses before
any probe runs.

The observed handle carries the live Deployment's @metadata.generation@ when one
exists (the first generation when the Deployment is absent) and the first record
version, so a repeated @project up@ against an unchanged Deployment renders the
record it already holds. Settlement can tell a repaired Deployment, whose generation
holds, from a newly created or respecified one.
-}
withPreparedRegistryDeployment ::
    StepExecution scope planId ->
    PlannedResource scope planId registryId RegistryResource registryFrame ->
    PlannedResource scope planId clusterId ClusterResource clusterFrame ->
    ResourceHandle scope planId clusterId ClusterResource Managed clusterPhase ->
    DependencyProbe scope planId clusterId ClusterResource readiness ->
    Maybe Word64 ->
    Text ->
    PreparedGate ->
    ( forall operationKey callDigest attempt journalVersion.
      ResourceHandle scope planId registryId RegistryResource Unclassified Observed ->
      PreparedOperation scope planId registryId RegistryResource operationKey callDigest attempt journalVersion ->
      PreparedPreconditions scope planId registryId RegistryResource operationKey callDigest attempt journalVersion ->
      result
    ) ->
    IO (Either ReconcileError result)
withPreparedRegistryDeployment execution registry clusterPlanned cluster probe prior callDigest gate consume
    | Text.null callDigest =
        refusal "call digest must be non-empty"
    | plannedResourcePlanDigest registry /= digest || plannedResourcePlanDigest clusterPlanned /= digest =
        pure (Left (conflict registryKey ("planned resources from plan " <> digest) "a planned resource from another plan" "resolve both resources through this node's own descriptor"))
    | registryKey /= stepExecutionOperationKey execution =
        pure (Left (conflict registryKey ("this node's own operation " <> stepExecutionOperationKey execution) "another node's operation" "prepare the registry from the node that owns it"))
    | clusterKey /= resourceHandleKey cluster =
        pure (Left (conflict clusterKey ("the planned cluster " <> clusterKey) ("the managed cluster " <> resourceHandleKey cluster) "supply the handle of the plan's own ready cluster"))
    | clusterKey `notElem` map fst (nodeResources execution) =
        pure (Left (conflict clusterKey "a cluster in this node's plan prefix" "a cluster this node does not depend on" "declare the cluster dependency in the plan"))
    | otherwise = case preparedGateEffect gate of
        Just (GateUnknownPhase phase, _)
            | phase == effectBindingPendingPhase ->
                withStepExecutionOperationEffect execution descriptor deliver
        _ -> deliver gate
  where
    digest = stepExecutionPlanDigest execution
    registryKey = plannedResourceKey registry
    clusterKey = plannedResourceKey clusterPlanned
    recordVersion = 1
    descriptor =
        OperationDescriptor digest registryKey callDigest ReservationEffect [(clusterKey, Just ProbeKernel.ClusterApiKind)]
    snapshot = withDependencySnapshotEntry cluster probe emptyDependencySnapshot
    refusal reason = pure (Left (Failure (FailureDetail "prepare registry deployment" reason DoNotRetry)))
    conflict key expected observed remedy = Conflict (ConflictDetail key expected observed remedy)
    deliver active =
        case withNodeObservedResource execution registry (fromMaybe 1 prior) recordVersion id of
            Left failure -> pure (Left failure)
            Right observed ->
                withPreparedOperation descriptor snapshot active $ \prepared exact ->
                    consume observed prepared exact

{- | Prepare the in-frame Docker daemon's acquisition from the node that owns it.
The daemon has no dependency in its own frame, so the operation is a checked
zero-dependency one. The prior generation, when the daemon was already running,
is the start observed before the install.
-}
withPreparedDockerDaemon ::
    StepExecution scope planId ->
    PlannedResource scope planId dockerId DockerResource dockerFrame ->
    Maybe Word64 ->
    Text ->
    PreparedGate ->
    ( forall operationKey callDigest attempt journalVersion.
      ResourceHandle scope planId dockerId DockerResource Unclassified Observed ->
      PreparedOperation scope planId dockerId DockerResource operationKey callDigest attempt journalVersion ->
      PreparedPreconditions scope planId dockerId DockerResource operationKey callDigest attempt journalVersion ->
      result
    ) ->
    IO (Either ReconcileError result)
withPreparedDockerDaemon execution docker prior callDigest gate consume
    | Text.null callDigest =
        pure (Left (Failure (FailureDetail "prepare docker daemon" "call digest must be non-empty" DoNotRetry)))
    | plannedResourcePlanDigest docker /= digest =
        conflict ("a planned resource from plan " <> digest) "a planned resource from another plan" "resolve the daemon through this node's own descriptor"
    | dockerKey /= stepExecutionOperationKey execution =
        conflict ("this node's own operation " <> stepExecutionOperationKey execution) "another node's operation" "prepare the daemon from the node that owns it"
    | otherwise = case preparedGateEffect gate of
        Just (GateUnknownPhase phase, _)
            | phase == effectBindingPendingPhase ->
                withStepExecutionOperationEffect execution descriptor deliver
        _ -> deliver gate
  where
    digest = stepExecutionPlanDigest execution
    dockerKey = plannedResourceKey docker
    recordVersion = 1
    descriptor = OperationDescriptor digest dockerKey callDigest ReservationEffect []
    conflict expected observed remedy = pure (Left (Conflict (ConflictDetail dockerKey expected observed remedy)))
    deliver active =
        case withNodeObservedResource execution docker (fromMaybe 1 prior) recordVersion id of
            Left failure -> pure (Left failure)
            Right observed ->
                pure (withPreparedZeroDependencyOperation descriptor active $ \prepared exact -> consume observed prepared exact)

withObservedPlannedResourceValues ::
    PlannedResource scope planId id resource frame ->
    Word64 ->
    Word64 ->
    ( ResourceHandle scope planId id resource Unclassified Observed ->
      result
    ) ->
    Either ReconcileError result
withObservedPlannedResourceValues planned generation version consume
    | nullText key =
        Left (Failure (FailureDetail "observe resource" "resource key is empty" DoNotRetry))
    | generation == 0 =
        Left (Failure (FailureDetail "observe resource" "generation must be positive" DoNotRetry))
    | version == 0 =
        Left (Failure (FailureDetail "observe resource" "observation version must be positive" DoNotRetry))
    | otherwise = Right (consume (ResourceHandle key generation version))
  where
    key = plannedResourceKey planned

data OwnershipReceipt scope planId id resource
    = OwnershipReceipt Text Word64 Text

type role OwnershipReceipt nominal nominal nominal nominal

ownershipReceiptOperationKey ::
    OwnershipReceipt scope planId id resource ->
    Text
ownershipReceiptOperationKey (OwnershipReceipt _ _ operationKey) = operationKey

{- | Check that an opaque receipt still names the exact managed identity and
generation.  The shared type indices reject cross-plan/resource use at compile
time; these value checks reject stale durable records.
-}
validateOwnershipReceipt ::
    ResourceHandle scope planId id resource Managed phase ->
    OwnershipReceipt scope planId id resource ->
    Either ReconcileError ()
validateOwnershipReceipt handle (OwnershipReceipt receiptKey receiptGeneration _)
    | receiptKey /= resourceHandleKey handle =
        mismatch "resource key" (resourceHandleKey handle) receiptKey
    | receiptGeneration /= resourceHandleGeneration handle =
        mismatch
            "generation"
            (showText (resourceHandleGeneration handle))
            (showText receiptGeneration)
    | otherwise = Right ()
  where
    mismatch field expected observed =
        Left
            ( Conflict
                ( ConflictDetail
                    (resourceHandleKey handle)
                    (field <> "=" <> expected)
                    (field <> "=" <> observed)
                    "load the ownership receipt for the exact managed generation"
                )
            )

{- | Reindex an ownership receipt to a freshly rebound handle only after its
runtime key and generation agree. This is the value-level bridge from erased
invocation carriage back to a resource-specialized lexical witness.
-}
rebindOwnershipReceipt ::
    ResourceHandle scope planId id resource Managed phase ->
    OwnershipReceipt scope planId oldId oldResource ->
    Either ReconcileError (OwnershipReceipt scope planId id resource)
rebindOwnershipReceipt handle (OwnershipReceipt key generation operation) = do
    validateOwnershipReceipt handle (OwnershipReceipt key generation operation)
    pure (OwnershipReceipt key generation operation)

withPlannedReboundManagedResourceEvidence ::
    PlannedResource scope planId id resource frame ->
    ResourceHandle scope planId oldId oldResource Managed oldPhase ->
    OwnershipReceipt scope planId oldId oldResource ->
    ( ResourceHandle scope planId id resource Managed oldPhase ->
      OwnershipReceipt scope planId id resource ->
      result
    ) ->
    Either ReconcileError result
withPlannedReboundManagedResourceEvidence planned oldHandle oldReceipt consume = do
    let handle =
            ResourceHandle
                (plannedResourceKey planned)
                (resourceHandleGeneration oldHandle)
                (resourceHandleObservationVersion oldHandle)
    receipt <- rebindOwnershipReceipt handle oldReceipt
    pure (consume handle receipt)

{- | The sealed phase producer used by the package's dependency owner.
The private argument cannot be constructed by an ordinary library client.
A rebound handle preserves its old phase until a fresh probe answers this
exact generation; receipt validation still belongs to the consuming owner.
-}
freshManagedResourcePhase ::
    FreshManagedPhaseAuthority ->
    Word64 ->
    ResourceHandle scope planId id resource Managed oldPhase ->
    Either ReconcileError (ResourceHandle scope planId id resource Managed phase)
freshManagedResourcePhase FreshManagedPhaseAuthority fresh handle
    | fresh /= resourceHandleGeneration handle =
        Left
            ( Conflict
                ( ConflictDetail
                    (resourceHandleKey handle)
                    ("generation=" <> Text.pack (show (resourceHandleGeneration handle)))
                    ("fresh generation=" <> Text.pack (show fresh))
                    "reconcile the managed generation before using its dependency"
                )
            )
    | otherwise =
        Right (ResourceHandle (resourceHandleKey handle) fresh (resourceHandleObservationVersion handle))

-- | Derive the bounded canonical store key for one exact resource coordinate.
resourceRecordKey :: Text -> Text -> Text -> Either ReconcileError Text
resourceRecordKey plan frame resource =
    either (Left . resourceRecordFailure) Right (resourceRecordKeyKernel plan frame resource)

-- | Render the canonical durable member for one exact planned resource.
renderResourceRecordBundle ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedResource scope planId id resource frame ->
    Word64 ->
    Text ->
    Word64 ->
    Text ->
    Text ->
    Bool ->
    Either ReconcileError ByteString
renderResourceRecordBundle plan planned generation operation version phase adapter owned =
    either (Left . resourceRecordFailure) Right $
        renderResourceRecordBundleKernel
            (ProjectPlan.stablePlanSnapshotDigest (ProjectPlan.renderSnapshot plan))
            (plannedResourceFrame planned)
            (plannedResourceKey planned)
            generation
            operation
            version
            phase
            adapter
            owned

-- | Verify canonical bytes against every exact plan/resource coordinate.
verifyResourceRecordBundle ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedResource scope planId id resource frame ->
    Word64 ->
    Text ->
    Word64 ->
    Text ->
    Text ->
    ByteString ->
    Either ReconcileError (VerifiedResourceRecordBundle scope planId id resource)
verifyResourceRecordBundle plan planned generation operation version phase adapter raw =
    either (Left . resourceRecordFailure) Right $
        verifyResourceRecordBundleKernel
            (ProjectPlan.stablePlanSnapshotDigest (ProjectPlan.renderSnapshot plan))
            (plannedResourceFrame planned)
            (plannedResourceKey planned)
            generation
            operation
            version
            phase
            adapter
            raw

verifyProjectChartResourceRecordBundle ::
    ProjectPlan scope specDigest planId configId cfg ->
    ProjectPlan.ChartWorkloadResource scope planId id frame ->
    ByteString ->
    Either ReconcileError (VerifiedResourceRecordBundle scope planId id (ProjectPlan.ChartWorkloadResource scope planId id frame))
verifyProjectChartResourceRecordBundle plan chart raw =
    either (Left . resourceRecordFailure) Right $
        verifyExactResourceRecordBundleKernel
            (ProjectPlan.stablePlanSnapshotDigest (ProjectPlan.renderSnapshot plan))
            (ProjectPlan.chartWorkloadResourceFrame chart)
            (ProjectPlan.chartWorkloadResourceKey chart)
            raw

{- | Eliminate the sole verified view into its mutually exclusive disposition.
Owned members mint the existing indexed receipt; released members disclose
only their already-verified tombstone coordinates and canonical bytes.
-}
withVerifiedResourceRecordBundle ::
    VerifiedResourceRecordBundle scope planId id resource ->
    (OwnershipReceipt scope planId id resource -> result) ->
    (Text -> Word64 -> Text -> Word64 -> Text -> Text -> ByteString -> result) ->
    result
withVerifiedResourceRecordBundle bundle onOwned =
    withVerifiedResourceRecordBundleKernel bundle $ \resource generation operation ->
        onOwned (OwnershipReceipt resource generation operation)

resourceRecordFailure :: Text -> ReconcileError
resourceRecordFailure detail =
    Failure (FailureDetail "verify resource record bundle" detail DoNotRetry)

data ChangedKind = Created | Repaired | Adopted
    deriving (Eq, Show)

data ChangeView = Changed ChangedKind | Unchanged
    deriving (Eq, Show)

data ForeignObservation = ForeignObservation
    { foreignIdentity :: Text
    , foreignDetail :: Text
    }
    deriving (Eq, Show)

data VerifiedForeignOrigin scope planId id resource originId
    = VerifiedForeignOrigin Text Word64 Word64 ForeignObservation

type role VerifiedForeignOrigin nominal nominal nominal nominal nominal

withVerifiedForeignOrigin ::
    ResourceHandle scope planId id resource Unmanaged Observed ->
    ForeignObservation ->
    ( forall originId.
      VerifiedForeignOrigin scope planId id resource originId ->
      result
    ) ->
    result
withVerifiedForeignOrigin handle observation consume =
    consume
        ( VerifiedForeignOrigin
            (resourceHandleKey handle)
            (resourceHandleGeneration handle)
            (resourceHandleObservationVersion handle)
            observation
        )

data AdoptionAuthority scope planId id resource originId operationKey
    = AdoptionAuthority Text Text

type role AdoptionAuthority nominal nominal nominal nominal nominal nominal

withAdoptionAuthority ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedResource scope planId id resource frame ->
    ResourceHandle scope planId id resource Unmanaged Observed ->
    VerifiedForeignOrigin scope planId id resource originId ->
    Text ->
    ( forall operationKey.
      AdoptionAuthority scope planId id resource originId operationKey ->
      result
    ) ->
    Either ReconcileError result
withAdoptionAuthority _ planned handle (VerifiedForeignOrigin originKey originGeneration originVersion _) operationKey consume
    | plannedResourceKey planned /= resourceHandleKey handle =
        mismatch "planned resource" (plannedResourceKey planned) (resourceHandleKey handle)
    | originKey /= resourceHandleKey handle =
        mismatch "foreign origin resource" (resourceHandleKey handle) originKey
    | originGeneration /= resourceHandleGeneration handle =
        mismatch "foreign origin generation" (showText (resourceHandleGeneration handle)) (showText originGeneration)
    | originVersion /= resourceHandleObservationVersion handle =
        mismatch "foreign origin observation" (showText (resourceHandleObservationVersion handle)) (showText originVersion)
    | nullText operationKey =
        Left (Failure (FailureDetail "authorize adoption" "operation key must not be empty" DoNotRetry))
    | otherwise =
        Right (consume (AdoptionAuthority (resourceHandleKey handle) operationKey))
  where
    mismatch field expected observed =
        Left
            ( Conflict
                ( ConflictDetail
                    (resourceHandleKey handle)
                    (field <> "=" <> expected)
                    (field <> "=" <> observed)
                    "reprobe and authorize adoption for the exact foreign origin"
                )
            )

data BackendReconcileObservation
    = BackendCreated Word64
    | BackendRepaired Word64
    | BackendForeign Word64 ForeignObservation
    | BackendAbsent
    | BackendUnsupported Text
    | BackendFailed Text RecoveryDisposition
    deriving (Eq, Show)

completeAdoption ::
    ResourceHandle scope planId id resource Unmanaged Observed ->
    VerifiedForeignOrigin scope planId id resource originId ->
    AdoptionAuthority scope planId id resource originId operationKey ->
    BackendReconcileObservation ->
    Either ReconcileError (ReconcileResult scope planId id resource Provisioned)
completeAdoption handle (VerifiedForeignOrigin originKey originGeneration originVersion _) (AdoptionAuthority authorityKey operationKey) observation
    | originKey /= resourceHandleKey handle
        || authorityKey /= resourceHandleKey handle
        || originGeneration /= resourceHandleGeneration handle
        || originVersion /= resourceHandleObservationVersion handle =
        Left
            ( Conflict
                ( ConflictDetail
                    (resourceHandleKey handle)
                    "matching verified foreign origin and adoption authority"
                    "stale or unrelated adoption evidence"
                    "reprobe and restart the adoption transaction"
                )
            )
    | otherwise =
        case observation of
            BackendCreated generation -> adopted generation
            BackendRepaired generation -> adopted generation
            BackendForeign _ foreignState ->
                Left
                    ( Conflict
                        ( ConflictDetail
                            (resourceHandleKey handle)
                            "adoption transferred to managed ownership"
                            ("still foreign: " <> foreignDetail foreignState)
                            "leave the resource unmanaged and resolve ownership"
                        )
                    )
            BackendAbsent ->
                Left
                    (Failure (FailureDetail "adopt resource" "resource became absent" OperatorResolutionRequired))
            BackendUnsupported reason ->
                Left (Unsupported (UnsupportedDetail "adopt resource" reason))
            BackendFailed cause disposition ->
                Left (Failure (FailureDetail "adopt resource" cause disposition))
  where
    adopted generation
        | generation /= resourceHandleGeneration handle =
            Left
                ( Conflict
                    ( ConflictDetail
                        (resourceHandleKey handle)
                        (showText (resourceHandleGeneration handle))
                        (showText generation)
                        "reprobe the replacement before adoption"
                    )
                )
        | otherwise =
            Right
                ( ManagedResult
                    ( ResourceHandle
                        (resourceHandleKey handle)
                        generation
                        (resourceHandleObservationVersion handle)
                    )
                    (OwnershipReceipt (resourceHandleKey handle) generation operationKey)
                    (Changed Adopted)
                )

data OperationJournalEffect
    = ReservationEffect
    | AdoptionEffect
    | ManagedPhaseEffect Text Text
    deriving (Eq)

journalEffectPhase :: OperationJournalEffect -> Text
journalEffectPhase effect = case effect of
    ReservationEffect -> "ReservationOutcomeUnknown"
    AdoptionEffect -> "AdoptionOutcomeUnknown"
    ManagedPhaseEffect _ _ -> "PhaseEffectOutcomeUnknown"

describeJournalEffect :: OperationJournalEffect -> Text
describeJournalEffect effect = case effect of
    ManagedPhaseEffect fromPhase toPhase ->
        journalEffectPhase effect <> " (" <> fromPhase <> " -> " <> toPhase <> ")"
    _ -> journalEffectPhase effect

managedPhaseEffect :: PhaseTransition scope planId id resource fromPhase toPhase -> OperationJournalEffect
managedPhaseEffect (PhaseTransition _ _ fromPhase toPhase) = ManagedPhaseEffect fromPhase toPhase

data OperationDescriptor scope planId id resource fromPhase toPhase
    = OperationDescriptor Text Text Text OperationJournalEffect [(Text, Maybe ProbeKernel.BackendProbeKind)]

type role OperationDescriptor nominal nominal nominal nominal nominal nominal

-- | The operation key, unknown phase and call digest to publish before preparation.
operationEffectCoordinates ::
    OperationDescriptor scope planId id resource fromPhase toPhase ->
    Either ReconcileError (Text, Text, Text)
operationEffectCoordinates (OperationDescriptor _ operation digest effect _) =
    case coordinate of
        Left detail -> Left (Failure (FailureDetail "describe operation effect" detail DoNotRetry))
        Right (GateUnknownPhase phase) -> Right (operation, phase, digest)
  where
    coordinate = case effect of
        ManagedPhaseEffect fromPhase toPhase -> managedPhaseUnknown fromPhase toPhase
        _ -> Right (GateUnknownPhase (journalEffectPhase effect))

-- | Declare that these admitted operations need runtime inputs before preparing.
pendingReconcileEffects :: EffectPreflight
pendingReconcileEffects _ operations =
    Right [(operation, effectBindingPendingPhase, "pending:" <> operation) | operation <- NonEmpty.toList operations]

-- | Bind the descriptor's exact backend call to its live pending step gate.
withStepExecutionOperationEffect ::
    StepExecution scope planId ->
    OperationDescriptor scope planId id resource fromPhase toPhase ->
    (PreparedGate -> IO (Either ReconcileError result)) ->
    IO (Either ReconcileError result)
withStepExecutionOperationEffect execution descriptor@(OperationDescriptor plan operation _ _ _) consume
    | plan /= stepExecutionPlanDigest execution =
        pure
            ( Left
                ( Conflict
                    ( ConflictDetail
                        operation
                        ("operation from plan " <> plan)
                        ("step from plan " <> stepExecutionPlanDigest execution)
                        "prepare through the operation's own plan"
                    )
                )
            )
    | otherwise = case operationEffectCoordinates descriptor of
        Left failure -> pure (Left failure)
        Right (effectOperation, phase, digest) -> do
            bound <- requestStepPendingEffectKernel execution effectOperation phase digest
            case bound of
                Left failure -> pure (Left (refused failure))
                Right gate -> either (pure . Left) (const (consume gate)) (validatePreparedOperationGate descriptor gate)
  where
    refused detail = Failure (FailureDetail "prepare pending operation" detail ReprobeBeforeRetry)

plannedOperation ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedResource scope planId id resource frame ->
    ResourceHandle scope planId id resource Unclassified Observed ->
    Text ->
    Either
        ReconcileError
        (OperationDescriptor scope planId id resource Observed Provisioned)
plannedOperation = plannedProjectOperation

{- | Produce an operation descriptor from the exact admitted project plan.

Like 'plannedOperation', it retains the caller's existing plan identity and
reads the target's ordered resource prefix
from the graph hidden inside that same 'ProjectPlan'; no caller-supplied plan
digest, frame, or dependency graph enters the descriptor.
-}
plannedProjectOperation ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedResource scope planId id resource frame ->
    ResourceHandle scope planId id resource Unclassified Observed ->
    Text ->
    Either
        ReconcileError
        (OperationDescriptor scope planId id resource Observed Provisioned)
plannedProjectOperation plan =
    plannedOperationFromGraph ReservationEffect plan

-- | Derive an adoption effect from the verified foreign origin and the exact plan resource.
plannedAdoptionOperation ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedResource scope planId id resource frame ->
    ResourceHandle scope planId id resource Unmanaged Observed ->
    VerifiedForeignOrigin scope planId id resource originId ->
    Text ->
    Either ReconcileError (OperationDescriptor scope planId id resource Observed Provisioned)
plannedAdoptionOperation plan planned handle origin callDigest = do
    descriptor <- withAdoptionAuthority plan planned handle origin (plannedResourceKey planned) $ \_ ->
        plannedOperationFromGraph AdoptionEffect plan planned handle callDigest
    descriptor

{- | Produce a managed phase descriptor from the exact admitted project plan.

This is the plan-level peer of 'plannedNodePhaseOperation'.  The matching
ownership receipt and opaque legal transition are validated before the plan's
ordered resource dependency prefix is read; callers cannot relabel an
acquisition descriptor as a later mutation.
-}
plannedProjectPhaseOperation ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedResource scope planId id resource frame ->
    ResourceHandle scope planId id resource Managed fromPhase ->
    OwnershipReceipt scope planId id resource ->
    PhaseTransition scope planId id resource fromPhase toPhase ->
    Text ->
    Either
        ReconcileError
        (OperationDescriptor scope planId id resource fromPhase toPhase)
plannedProjectPhaseOperation plan planned handle receipt transition callDigest = do
    validateOwnershipReceipt handle receipt
    validatePhaseTransitionBinding handle transition
    plannedOperationFromGraph
        (managedPhaseEffect transition)
        plan
        planned
        handle
        callDigest

plannedOperationFromGraph ::
    OperationJournalEffect ->
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedResource scope planId id resource frame ->
    ResourceHandle scope planId id resource ownership phase ->
    Text ->
    Either
        ReconcileError
        (OperationDescriptor scope planId id resource fromPhase toPhase)
plannedOperationFromGraph effect plan planned handle callDigest
    | plannedResourceKey planned /= resourceHandleKey handle =
        Left
            ( Conflict
                ( ConflictDetail
                    (resourceHandleKey handle)
                    ("planned target " <> plannedResourceKey planned)
                    "different observed target"
                    "prepare the handle obtained from the same planned resource"
                )
            )
    | nullText callDigest =
        Left (Failure (FailureDetail "plan operation" "call digest is empty" DoNotRetry))
    | otherwise = case targetStep of
        Nothing ->
            Left
                (Failure (FailureDetail "plan operation" "planned target disappeared" DoNotRetry))
        Just step -> do
            dependencies <- either (dependencyProjectionFailure . Text.pack . show) Right (plannedResourceDependencyKindsKernel plan step)
            Right (OperationDescriptor (plannedResourcePlanDigest planned) (plannedResourceKey planned) callDigest effect (preconditionEdges dependencies))
  where
    targetStep =
        find
            ((== Text.unpack (plannedResourceKey planned)) . operationKeyText . plannedStepOperationKeyKernel)
            (NonEmpty.toList (forwardKernel plan))

{- | Prepare the synthetic provider-guest alias operation from the exact sealed
alias -> durable-share edge.  Unlike 'plannedOperation', this operation is a
plan-derived child rather than a standalone step, so its dependency set is
exactly the durable share named by the edge.
-}
plannedGuestAliasOperation ::
    PlannedResource scope planId aliasId DurableAliasResource aliasFrame ->
    PlannedEdge
        scope
        planId
        aliasId
        DurableAliasResource
        aliasFrame
        shareId
        DurableShareResource
        shareFrame ->
    ResourceHandle scope planId aliasId DurableAliasResource Unclassified Observed ->
    Text ->
    Either
        ReconcileError
        ( OperationDescriptor
            scope
            planId
            aliasId
            DurableAliasResource
            Observed
            Provisioned
        )
plannedGuestAliasOperation planned edge handle callDigest
    | plannedResourceKey planned /= resourceHandleKey handle =
        mismatch
            "planned alias"
            (plannedResourceKey planned)
            (resourceHandleKey handle)
    | edgeTarget /= plannedResourceKey planned =
        mismatch "alias edge target" (plannedResourceKey planned) edgeTarget
    | nullText edgeDependency =
        Left
            (Failure (FailureDetail "plan guest alias" "durable-share dependency is empty" DoNotRetry))
    | nullText callDigest =
        Left (Failure (FailureDetail "plan guest alias" "call digest is empty" DoNotRetry))
    | otherwise =
        Right
            ( OperationDescriptor
                (plannedResourcePlanDigest planned)
                (plannedResourceKey planned)
                callDigest
                ReservationEffect
                [(edgeDependency, Just ProbeKernel.DurableShareKind)]
            )
  where
    edgeTarget = ProjectPlan.plannedEdgeTargetKey edge
    edgeDependency = ProjectPlan.plannedEdgeDependencyKey edge
    mismatch field expected observed =
        Left
            ( Conflict
                ( ConflictDetail
                    (resourceHandleKey handle)
                    (field <> "=" <> expected)
                    (field <> "=" <> observed)
                    "derive the alias operation from one provider guest projection"
                )
            )

-- | The exact ordered dependency operation keys a descriptor demands.
operationDescriptorDependencies ::
    OperationDescriptor scope planId id resource fromPhase toPhase ->
    [Text]
operationDescriptorDependencies (OperationDescriptor _ _ _ _ dependencies) = map fst dependencies

data DependencyObservation scope planId dependencyId dependency
    = DependencyObservation Text Word64 Word64

type role DependencyObservation nominal nominal nominal nominal

dependencyObservation ::
    ResourceHandle scope planId dependencyId dependency Managed phase ->
    Word64 ->
    Either
        ReconcileError
        (DependencyObservation scope planId dependencyId dependency)
dependencyObservation handle phaseVersion
    | phaseVersion == 0 =
        Left
            (Failure (FailureDetail "dependency observation" "phase version must be positive" DoNotRetry))
    | otherwise =
        Right
            ( DependencyObservation
                (resourceHandleKey handle)
                (resourceHandleGeneration handle)
                phaseVersion
            )

{- | A plan-owned probe that produces a /fresh/ phase-observation version for one
managed dependency at prepare time. Its nominal readiness index and runtime kind
identify the condition observed. 'HostBootstrap.Readiness.planDependencyProbe'
re-polls a backend-minted probe; cluster readiness and running-provider and
provider-share producers re-observe their exact backend-owned resources. The
snapshot traversal runs the probe and refuses an untagged or wrong-kind result
for a readiness-bearing edge before it can authorize an effect.
-}
type DependencyProbe scope planId dependencyId dependency readiness =
    Dependency.DependencyProbe ReconcileError ProbeKernel.BackendProbeKind readiness scope planId dependencyId dependency

data DependencySnapshotEntry scope planId where
    DependencySnapshotEntry ::
        ResourceHandle scope planId dependencyId dependency Managed phase ->
        DependencyProbe scope planId dependencyId dependency readiness ->
        DependencySnapshotEntry scope planId

type role DependencySnapshotEntry nominal nominal

{- | The managed resources this plan has acquired so far, each paired with its
plan-owned probe. Managed handles come from acquisition completion through
'completeReconcile' or 'completePreparedUnchanged', 'completeAdoption', phase
completion through 'completePreparedPhaseTransition' and 'withPhaseAdvance',
'withPlannedReboundManagedResourceEvidence', and carrier openers such as
@Substrate.Provider.Reconcile.withFreshRunningProviderHandle@. An entry requires
a managed handle; storing its probe does not run it.
-}
newtype DependencySnapshot scope planId
    = DependencySnapshot [DependencySnapshotEntry scope planId]

type role DependencySnapshot nominal nominal

emptyDependencySnapshot :: DependencySnapshot scope planId
emptyDependencySnapshot = DependencySnapshot []

withDependencySnapshotEntry ::
    ResourceHandle scope planId dependencyId dependency Managed phase ->
    DependencyProbe scope planId dependencyId dependency readiness ->
    DependencySnapshot scope planId ->
    DependencySnapshot scope planId
withDependencySnapshotEntry handle probe (DependencySnapshot entries) =
    DependencySnapshot (entries ++ [DependencySnapshotEntry handle probe])

{- | The private preconditions of exactly one operation. Preparation derives
them through the plan-owned traversal or the checked empty-edge branch; callers
cannot retain a set, assemble its observations or choose the descriptor's edges.
-}
data OperationPreconditionSet scope planId id resource
    = OperationPreconditionSet Text Text Text [SomeDependencyObservation scope planId]

type role OperationPreconditionSet nominal nominal nominal nominal

{- | The zero-dependency branch of the traversal.  It is reachable only for an
operation whose plan descriptor declares no edges — a descriptor that names any
dependency is refused here and must go through 'withOperationPreconditions', so
this is not a route around the snapshot.
-}
zeroDependencyPreconditions ::
    OperationDescriptor scope planId id resource fromPhase toPhase ->
    Either ReconcileError (OperationPreconditionSet scope planId id resource)
zeroDependencyPreconditions (OperationDescriptor planDigestOfOperation operationKey callDigest _ expectedDependencies)
    | null expectedDependencies =
        Right (OperationPreconditionSet planDigestOfOperation operationKey callDigest [])
    | otherwise =
        Left
            ( Conflict
                ( ConflictDetail
                    operationKey
                    "an operation with no plan dependencies"
                    ( "the plan declares "
                        <> Text.intercalate "," (map fst expectedDependencies)
                    )
                    "seal this operation through the plan dependency-snapshot traversal"
                )
            )

{- | The plan-owned dependency-snapshot traversal (§ CC).

It reads the exact ordered edge set out of the descriptor the plan minted, looks
up each member's managed resource in the snapshot, and runs that member's
plan-owned probe /now/. A member the snapshot does not carry refuses; a member
carried twice refuses; a probe that does not observe readiness refuses. The
zero-dependency branch is reached only when the descriptor itself declares no
edges, because the traversal iterates the descriptor rather than the snapshot.
-}
withOperationPreconditions ::
    OperationDescriptor scope planId id resource fromPhase toPhase ->
    DependencySnapshot scope planId ->
    IO (Either ReconcileError (OperationPreconditionSet scope planId id resource))
withOperationPreconditions
    (OperationDescriptor planDigestOfOperation operationKey callDigest _ expectedDependencies)
    (DependencySnapshot entries) = go [] expectedDependencies
      where
        go acc [] =
            pure
                ( Right
                    ( OperationPreconditionSet
                        planDigestOfOperation
                        operationKey
                        callDigest
                        (reverse acc)
                    )
                )
        go acc ((dependencyKey, requiredKind) : rest) =
            case [entry | entry@(DependencySnapshotEntry handle _) <- entries, resourceHandleKey handle == dependencyKey] of
                [] ->
                    pure
                        ( Left
                            ( Failure
                                ( FailureDetail
                                    "seal operation preconditions"
                                    ( "no managed resource for plan dependency "
                                        <> dependencyKey
                                        <> " of "
                                        <> operationKey
                                    )
                                    ReprobeBeforeRetry
                                )
                            )
                        )
                _ : _ : _ ->
                    pure
                        ( Left
                            ( Conflict
                                ( ConflictDetail
                                    dependencyKey
                                    "one managed resource per plan dependency"
                                    "the dependency snapshot carries the key more than once"
                                    "register each acquired resource under its plan operation key exactly once"
                                )
                            )
                        )
                [DependencySnapshotEntry handle (Dependency.DependencyProbe actualKind probe)]
                    | Just required <- requiredKind
                    , actualKind /= Just required ->
                        pure
                            ( Left
                                ( Conflict
                                    ( ConflictDetail
                                        dependencyKey
                                        ("readiness kind " <> Text.pack (show required))
                                        (maybe "an untagged probe" (\actual -> "readiness kind " <> Text.pack (show actual)) actualKind)
                                        "use the probe for this dependency edge's required readiness"
                                    )
                                )
                            )
                    | otherwise -> do
                        observed <- probe
                        case observed >>= dependencyObservation handle of
                            Left err -> pure (Left err)
                            Right observation ->
                                go (SomeDependencyObservation observation : acc) rest

data PreparedOperation scope planId id resource operationKey callDigest attempt journalVersion
    = PreparedOperation Text Text Text Word64 Word64

type role PreparedOperation nominal nominal nominal nominal nominal nominal nominal nominal

data PreparedPreconditions scope planId id resource operationKey callDigest attempt journalVersion
    = PreparedPreconditions Text Text Text Word64 Word64

type role PreparedPreconditions nominal nominal nominal nominal nominal nominal nominal nominal

{- | One exact, zero-dependency provider start prepared against the admitted
project plan.

The package retains the original observed handle and the inseparable journal
operation/preconditions pair. Its constructor is private. Projecting the
journal pair and completing this prepared start require capabilities from
Cabal-hidden modules.

The generic reconciliation API can still produce a managed provider handle,
including @Running@. Such a handle is neither provider-backend nor bound-exec
authority: @GenericProviderHandleAsManaged.hs@ and
@GenericProviderHandleAsBoundExec.hs@ pin that distinction.
-}
data PreparedProviderStart scope planId providerResourceId operationKey callDigest attempt journalVersion
    = PreparedProviderStart
        (ResourceHandle scope planId providerResourceId ProviderResource Unclassified Observed)
        PreparedGate
        ( PreparedOperation
            scope
            planId
            providerResourceId
            ProviderResource
            operationKey
            callDigest
            attempt
            journalVersion
        )
        ( PreparedPreconditions
            scope
            planId
            providerResourceId
            ProviderResource
            operationKey
            callDigest
            attempt
            journalVersion
        )

type role PreparedProviderStart nominal nominal nominal nominal nominal nominal nominal

{- | Prepare the real single-effect provider start as @Observed -> Running@.

Direct provider start is structurally dependency-free.  The zero-dependency
precondition is derived here from the exact plan descriptor; if the provider
node declares a prefix, preparation refuses rather than accepting a
caller-assembled snapshot.
-}
withPreparedProviderStart ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedResource scope planId providerResourceId ProviderResource providerFrame ->
    ResourceHandle scope planId providerResourceId ProviderResource Unclassified Observed ->
    Text ->
    PreparedGate ->
    ( forall operationKey callDigest attempt journalVersion.
      PreparedProviderStart
        scope
        planId
        providerResourceId
        operationKey
        callDigest
        attempt
        journalVersion ->
      result
    ) ->
    Either ReconcileError result
withPreparedProviderStart plan planned handle callDigest gate consume = do
    descriptor <- plannedProjectProviderStartOperation plan planned handle callDigest
    withPreparedZeroDependencyOperation descriptor gate $ \operation sealed ->
        consume (PreparedProviderStart handle gate operation sealed)

plannedProjectProviderStartOperation ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedResource scope planId providerResourceId ProviderResource providerFrame ->
    ResourceHandle scope planId providerResourceId ProviderResource Unclassified Observed ->
    Text ->
    Either
        ReconcileError
        (OperationDescriptor scope planId providerResourceId ProviderResource Observed Running)
plannedProjectProviderStartOperation plan =
    plannedOperationFromGraph ReservationEffect plan

{- | Project the prepared journal pair only for a package-private owning
settlement bridge.  The first argument's module is not exposed by Cabal, so an
ordinary client cannot call this eliminator.
-}
withPreparedProviderStartParts ::
    ProviderStartProjectionAuthority ->
    PreparedProviderStart scope planId providerResourceId operationKey callDigest attempt journalVersion ->
    ( PreparedGate ->
      PreparedOperation
        scope
        planId
        providerResourceId
        ProviderResource
        operationKey
        callDigest
        attempt
        journalVersion ->
      PreparedPreconditions
        scope
        planId
        providerResourceId
        ProviderResource
        operationKey
        callDigest
        attempt
        journalVersion ->
      result
    ) ->
    result
withPreparedProviderStartParts
    ProviderStartProjectionAuthority
    (PreparedProviderStart _ gate operation preconditions)
    consume = consume gate operation preconditions

{- | Complete a prepared provider start only from a package-private owning
backend result.  The generic resource generation comes from the retained
observed handle; provider-specific machine identity is deliberately not used
as the journal generation.
-}
completePreparedProviderStart ::
    PreparedProviderStart scope planId providerResourceId operationKey callDigest attempt journalVersion ->
    ProviderStartBackendResult ->
    Either ReconcileError (ReconcileResult scope planId providerResourceId ProviderResource Running)
completePreparedProviderStart
    (PreparedProviderStart handle _ operation preconditions)
    backendResult =
        completeReconcileAt
            handle
            operation
            preconditions
            ( case backendResult of
                ProviderStartBackendCreated -> BackendCreated generation
                ProviderStartBackendRepaired -> BackendRepaired generation
            )
      where
        generation = resourceHandleGeneration handle

{- | Prepare one operation from its complete dependency snapshot.

The local production gate path, @Lifecycle.Session.withPreparedGate@, checks
broker generation, the open project and current permit, the live Open session,
registration, the current fence and the recorded phase. It publishes the unknown
phase transactionally and re-reads the committed record before minting the gate.
Only the committed journal version comes from the store; the producer checks or
selects the other coordinates. A routed child obtains its gate through @gateFor@
in @Lifecycle.FrameExecutor.admitFrameNodeGate@, which verifies the signed
package against the admitted frame, node and requested effect.

Gate identity and coordinates are checked before the owned traversal runs the
complete ordered dependency probes and jointly returns the matching pair.
-}
withPreparedOperation ::
    OperationDescriptor scope planId id resource fromPhase toPhase ->
    DependencySnapshot scope planId ->
    PreparedGate ->
    ( forall operationKey callDigest attempt journalVersion.
      PreparedOperation scope planId id resource operationKey callDigest attempt journalVersion ->
      PreparedPreconditions scope planId id resource operationKey callDigest attempt journalVersion ->
      result
    ) ->
    IO (Either ReconcileError result)
withPreparedOperation descriptor snapshot gate consume =
    case validatePreparedOperationGate descriptor gate of
        Left failure -> pure (Left failure)
        Right () -> do
            observed <- withOperationPreconditions descriptor snapshot
            pure $ do
                preconditions <- observed
                withMatchedPreparedOperation descriptor preconditions gate consume

{- | Prepare an operation whose descriptor declares no plan dependencies.

The gate is checked before verifying the plan's empty dependency set.
-}
withPreparedZeroDependencyOperation ::
    OperationDescriptor scope planId id resource fromPhase toPhase ->
    PreparedGate ->
    ( forall operationKey callDigest attempt journalVersion.
      PreparedOperation scope planId id resource operationKey callDigest attempt journalVersion ->
      PreparedPreconditions scope planId id resource operationKey callDigest attempt journalVersion ->
      result
    ) ->
    Either ReconcileError result
withPreparedZeroDependencyOperation descriptor gate consume = do
    validatePreparedOperationGate descriptor gate
    preconditions <- zeroDependencyPreconditions descriptor
    withMatchedPreparedOperation descriptor preconditions gate consume

-- | Shared checked-set policy for the generic and explicit zero-edge entries.
withMatchedPreparedOperation ::
    OperationDescriptor scope planId id resource fromPhase toPhase ->
    OperationPreconditionSet scope planId id resource ->
    PreparedGate ->
    ( forall operationKey callDigest attempt journalVersion.
      PreparedOperation scope planId id resource operationKey callDigest attempt journalVersion ->
      PreparedPreconditions scope planId id resource operationKey callDigest attempt journalVersion ->
      result
    ) ->
    Either ReconcileError result
withMatchedPreparedOperation
    descriptor@(OperationDescriptor planDigestOfOperation operationKey callDigest _ expectedDependencies)
    (OperationPreconditionSet sealedPlan sealedOperation sealedDigest observations)
    gate
    consume = do
        validatePreparedOperationGate descriptor gate
        match
      where
        match
            | sealedPlan /= planDigestOfOperation =
                Left
                    ( Conflict
                        ( ConflictDetail
                            operationKey
                            ("preconditions sealed for plan " <> planDigestOfOperation)
                            ("preconditions sealed for plan " <> sealedPlan)
                            "seal the precondition set from the same plan operation descriptor"
                        )
                    )
            | sealedOperation /= operationKey || sealedDigest /= callDigest =
                Left
                    ( Conflict
                        ( ConflictDetail
                            operationKey
                            ("preconditions sealed for " <> operationKey <> ":" <> callDigest)
                            ("preconditions sealed for " <> sealedOperation <> ":" <> sealedDigest)
                            "seal the precondition set from the same plan operation descriptor"
                        )
                    )
            | any invalidObservation observations =
                Left (Conflict (ConflictDetail operationKey "fresh managed dependency" "stale dependency" "reprobe the complete dependency set"))
            | observedDependencyKeys /= map fst expectedDependencies =
                Left
                    ( Conflict
                        ( ConflictDetail
                            operationKey
                            ("exact ordered dependency set " <> Text.intercalate "," (map fst expectedDependencies))
                            ("dependency set " <> Text.intercalate "," observedDependencyKeys)
                            "use the plan-owned dependency snapshot traversal"
                        )
                    )
            | otherwise =
                Right
                    ( consume
                        ( PreparedOperation
                            operationKey
                            (operationKey <> ":" <> callDigest)
                            callDigest
                            (preparedGateAttempt gate)
                            (preparedGateJournalVersion gate)
                        )
                        ( PreparedPreconditions
                            operationKey
                            (operationKey <> ":" <> callDigest)
                            callDigest
                            (preparedGateAttempt gate)
                            (preparedGateJournalVersion gate)
                        )
                    )
        invalidObservation (SomeDependencyObservation (DependencyObservation _ generation phaseVersion)) =
            generation == 0 || phaseVersion == 0
        observedDependencyKeys =
            [ key
            | SomeDependencyObservation (DependencyObservation key _ _) <- observations
            ]

-- | Gate identity and coordinates shared by every preparation entry.
validatePreparedOperationGate ::
    OperationDescriptor scope planId id resource fromPhase toPhase ->
    PreparedGate ->
    Either ReconcileError ()
validatePreparedOperationGate (OperationDescriptor planDigestOfOperation operationKey callDigest effect _) gate
    | preparedGatePlan gate /= planDigestOfOperation =
        Left
            ( Conflict
                ( ConflictDetail
                    operationKey
                    ("a prepare gate from plan " <> planDigestOfOperation)
                    ("a prepare gate from plan " <> preparedGatePlan gate)
                    "prepare each operation through its own plan's journal"
                )
            )
    | preparedGateOperation gate /= operationKey =
        Left
            ( Conflict
                ( ConflictDetail
                    operationKey
                    ("a prepare gate recorded for " <> operationKey)
                    ("a prepare gate recorded for " <> preparedGateOperation gate)
                    "record this operation's unknown phase before preparing it"
                )
            )
    | preparedGateAttempt gate == 0 =
        Left (Failure (FailureDetail "prepare operation" "attempt must be positive" DoNotRetry))
    | preparedGateJournalVersion gate == 0 =
        Left (Failure (FailureDetail "prepare operation" "journal version must be positive" DoNotRetry))
    | otherwise = case preparedGateEffect gate of
        Nothing ->
            Left
                ( Conflict
                    ( ConflictDetail
                        operationKey
                        (describeJournalEffect effect)
                        "gate without an effect binding"
                        "record the exact planned effect and call digest before preparing"
                    )
                )
        Just (recordedPhase, GateCallDigest recordedDigest)
            | not (matchesJournalEffect recordedPhase) ->
                Left
                    ( Conflict
                        ( ConflictDetail
                            operationKey
                            (describeJournalEffect effect)
                            (describeRecordedPhase recordedPhase)
                            "prepare the unknown phase for the exact planned effect"
                        )
                    )
            | recordedDigest /= callDigest ->
                Left
                    ( Conflict
                        ( ConflictDetail
                            operationKey
                            ("call digest " <> callDigest)
                            ("call digest " <> recordedDigest)
                            "prepare the exact planned call digest"
                        )
                    )
            | otherwise -> Right ()
  where
    matchesJournalEffect coordinate@(GateUnknownPhase phase) = case managedPhaseCoordinates coordinate of
        Right (Just (fromPhase, toPhase)) -> effect == ManagedPhaseEffect fromPhase toPhase
        Right Nothing -> case effect of
            ManagedPhaseEffect _ _ -> False
            _ -> phase == journalEffectPhase effect
        Left _ -> False

    describeRecordedPhase coordinate@(GateUnknownPhase phase) = case managedPhaseCoordinates coordinate of
        Right (Just (fromPhase, toPhase)) -> describeJournalEffect (ManagedPhaseEffect fromPhase toPhase)
        _ -> phase

{- | The private existential packaging of one sealed dependency observation.  It
never leaves this module, so a caller cannot assemble a heterogeneous dependency
list of its own.
-}
data SomeDependencyObservation scope planId where
    SomeDependencyObservation ::
        DependencyObservation scope planId dependencyId dependency ->
        SomeDependencyObservation scope planId

type role SomeDependencyObservation nominal nominal

data ReconcileResult scope planId id resource phase where
    ManagedResult ::
        ResourceHandle scope planId id resource Managed phase ->
        OwnershipReceipt scope planId id resource ->
        ChangeView ->
        ReconcileResult scope planId id resource phase
    ForeignResult ::
        ResourceHandle scope planId id resource Unmanaged Observed ->
        ForeignObservation ->
        ReconcileResult scope planId id resource phase

type role ReconcileResult nominal nominal nominal nominal nominal

{- | Settle a prepared acquisition using the generation the backend created.
A repaired resource must retain the observed generation; a newly created
resource may report a different positive generation, which both its managed
handle and ownership receipt retain.
-}
completeReconcile ::
    ResourceHandle scope planId id resource Unclassified Observed ->
    PreparedOperation scope planId id resource operationKey callDigest attempt journalVersion ->
    PreparedPreconditions scope planId id resource operationKey callDigest attempt journalVersion ->
    BackendReconcileObservation ->
    Either ReconcileError (ReconcileResult scope planId id resource Provisioned)
completeReconcile = completeReconcileAt

completeReconcileAt ::
    ResourceHandle scope planId id resource Unclassified Observed ->
    PreparedOperation scope planId id resource operationKey callDigest attempt journalVersion ->
    PreparedPreconditions scope planId id resource operationKey callDigest attempt journalVersion ->
    BackendReconcileObservation ->
    Either ReconcileError (ReconcileResult scope planId id resource phase)
completeReconcileAt
    handle
    (PreparedOperation targetKey operationKey callDigest attempt journalVersion)
    (PreparedPreconditions expectedTarget expectedOperation expectedDigest expectedAttempt expectedJournal)
    observation
        | targetKey /= resourceHandleKey handle =
            preparedMismatch "target resource" (resourceHandleKey handle) targetKey
        | (targetKey, operationKey, callDigest, attempt, journalVersion)
            /= (expectedTarget, expectedOperation, expectedDigest, expectedAttempt, expectedJournal) =
            Left
                ( Conflict
                    ( ConflictDetail
                        (resourceHandleKey handle)
                        "preconditions from the exact prepared operation"
                        "preconditions belong to another preparation"
                        "discard both values and prepare the operation again"
                    )
                )
        | nullText operationKey || nullText callDigest || attempt == 0 || journalVersion == 0 =
            Left
                ( Failure
                    (FailureDetail "complete reconcile" "prepared operation is invalid" DoNotRetry)
                )
        | otherwise =
            case observation of
                BackendCreated generation
                    | generation == 0 ->
                        Left
                            (Failure (FailureDetail "reconcile resource" "created generation must be positive" DoNotRetry))
                    | otherwise -> managed Created generation
                BackendRepaired generation
                    | generation /= resourceHandleGeneration handle ->
                        Left
                            ( Conflict
                                ( ConflictDetail
                                    (resourceHandleKey handle)
                                    (showText (resourceHandleGeneration handle))
                                    (showText generation)
                                    "reprobe the resource and resolve replacement ownership"
                                )
                            )
                    | otherwise -> managed Repaired generation
                BackendForeign generation foreignState
                    | generation == 0 ->
                        Left
                            (Failure (FailureDetail "reconcile resource" "foreign generation must be positive" DoNotRetry))
                    | otherwise ->
                        Right
                            ( ForeignResult
                                (ResourceHandle (resourceHandleKey handle) generation (resourceHandleObservationVersion handle))
                                foreignState
                            )
                BackendAbsent ->
                    Left
                        (Failure (FailureDetail "reconcile resource" "resource remained absent" ReprobeBeforeRetry))
                BackendUnsupported reason ->
                    Left (Unsupported (UnsupportedDetail "reconcile resource" reason))
                BackendFailed cause disposition ->
                    Left (Failure (FailureDetail "reconcile resource" cause disposition))
      where
        preparedMismatch field expected observed =
            Left
                ( Conflict
                    ( ConflictDetail
                        (resourceHandleKey handle)
                        (field <> "=" <> expected)
                        (field <> "=" <> observed)
                        "prepare against the exact observed resource"
                    )
                )
        managed change generation =
            Right
                ( ManagedResult
                    (ResourceHandle (resourceHandleKey handle) generation (resourceHandleObservationVersion handle))
                    (OwnershipReceipt (resourceHandleKey handle) generation operationKey)
                    (Changed change)
                )

withReconcileResult ::
    ReconcileResult scope planId id resource phase ->
    ( ResourceHandle scope planId id resource Managed phase ->
      OwnershipReceipt scope planId id resource ->
      ChangeView ->
      result
    ) ->
    ( ResourceHandle scope planId id resource Unmanaged Observed ->
      ForeignObservation ->
      result
    ) ->
    result
withReconcileResult result managed consumeForeign =
    case result of
        ManagedResult handle receipt change -> managed handle receipt change
        ForeignResult handle observation -> consumeForeign handle observation

data PersistedJournalPhase
    = IntentRecorded
    | ReservationOutcomeUnknown
    | ReservationAbsent
    | ReservationRetryFenced
    | Reserved
    | EffectOutcomeUnknown
    | EffectAbsent
    | EffectRetryFenced
    | ObservedManaged
    | ObservedForeign
    | Committed
    | TeardownOutcomeUnknown
    | TeardownObservedForeign
    | Released
    | AdoptionIntentRecorded
    | AdoptionOutcomeUnknown
    | AdoptionObservedManaged
    | AdoptionObservedAbsent
    | AdoptionRetryFenced
    | AdoptionObservedForeign
    | AdoptionRefused
    | AdoptionCommitted
    | AdoptionTeardownOutcomeUnknown
    | AdoptionTeardownObservedForeign
    | AdoptionReleased
    | RepairIntentRecorded
    | RepairEffectOutcomeUnknown
    | RepairObservedOriginal
    | RepairRetryFenced
    | RepairObservedTarget
    | RepairObservedAbsent
    | RepairObservedUnexpected
    | RepairObservedForeign
    | RepairCommitted
    | PhaseIntentRecorded
    | PhaseEffectOutcomeUnknown
    | PhaseObservedFrom
    | PhaseRetryFenced
    | PhaseObservedTo
    | PhaseObservedAbsent
    | PhaseObservedUnexpected
    | PhaseObservedForeign
    | PhaseCommitted
    deriving (Eq, Show)

data PersistedJournalRecord = PersistedJournalRecord
    { persistedPlanDigest :: Text
    , persistedFrameKey :: Text
    , persistedResourceKey :: Text
    , persistedGeneration :: Word64
    , persistedOperation :: Text
    , persistedOperationKey :: Text
    , persistedRecordVersion :: Word64
    , persistedPhase :: PersistedJournalPhase
    }
    deriving (Eq, Show)

{- | The complete durable journal graph. Repair and phase absence, and every
foreign or unexpected observation, are terminal. Reservation, effect and
adoption absence retry only through their explicit fenced state; repair and
phase retry likewise fence their original/from observation first.
-}
legalJournalTransition :: PersistedJournalPhase -> PersistedJournalPhase -> Bool
legalJournalTransition fromPhase toPhase =
    (fromPhase, toPhase)
        `elem` [ (IntentRecorded, ReservationOutcomeUnknown)
               , (ReservationOutcomeUnknown, ReservationAbsent)
               , (ReservationOutcomeUnknown, Reserved)
               , (ReservationOutcomeUnknown, ObservedManaged)
               , (ReservationOutcomeUnknown, ObservedForeign)
               , (ReservationAbsent, ReservationRetryFenced)
               , (ReservationRetryFenced, ReservationOutcomeUnknown)
               , (Reserved, EffectOutcomeUnknown)
               , (EffectOutcomeUnknown, EffectAbsent)
               , (EffectOutcomeUnknown, ObservedManaged)
               , (EffectOutcomeUnknown, ObservedForeign)
               , (EffectAbsent, EffectRetryFenced)
               , (EffectRetryFenced, EffectOutcomeUnknown)
               , (ObservedManaged, Committed)
               , (Committed, TeardownOutcomeUnknown)
               , (TeardownOutcomeUnknown, Committed)
               , (TeardownOutcomeUnknown, Released)
               , (TeardownOutcomeUnknown, TeardownObservedForeign)
               , (AdoptionIntentRecorded, AdoptionOutcomeUnknown)
               , (AdoptionOutcomeUnknown, AdoptionObservedManaged)
               , (AdoptionOutcomeUnknown, AdoptionObservedAbsent)
               , (AdoptionOutcomeUnknown, AdoptionObservedForeign)
               , (AdoptionOutcomeUnknown, AdoptionRefused)
               , (AdoptionObservedAbsent, AdoptionRetryFenced)
               , (AdoptionRetryFenced, AdoptionOutcomeUnknown)
               , (AdoptionObservedManaged, AdoptionCommitted)
               , (AdoptionCommitted, AdoptionTeardownOutcomeUnknown)
               , (AdoptionTeardownOutcomeUnknown, AdoptionCommitted)
               , (AdoptionTeardownOutcomeUnknown, AdoptionReleased)
               , (AdoptionTeardownOutcomeUnknown, AdoptionTeardownObservedForeign)
               , (RepairIntentRecorded, RepairEffectOutcomeUnknown)
               , (RepairEffectOutcomeUnknown, RepairObservedOriginal)
               , (RepairEffectOutcomeUnknown, RepairObservedTarget)
               , (RepairEffectOutcomeUnknown, RepairObservedAbsent)
               , (RepairEffectOutcomeUnknown, RepairObservedUnexpected)
               , (RepairEffectOutcomeUnknown, RepairObservedForeign)
               , (RepairObservedOriginal, RepairRetryFenced)
               , (RepairRetryFenced, RepairEffectOutcomeUnknown)
               , (RepairObservedTarget, RepairCommitted)
               , (PhaseIntentRecorded, PhaseEffectOutcomeUnknown)
               , (PhaseEffectOutcomeUnknown, PhaseObservedFrom)
               , (PhaseEffectOutcomeUnknown, PhaseObservedTo)
               , (PhaseEffectOutcomeUnknown, PhaseObservedAbsent)
               , (PhaseEffectOutcomeUnknown, PhaseObservedUnexpected)
               , (PhaseEffectOutcomeUnknown, PhaseObservedForeign)
               , (PhaseObservedFrom, PhaseRetryFenced)
               , (PhaseRetryFenced, PhaseEffectOutcomeUnknown)
               , (PhaseObservedTo, PhaseCommitted)
               ]

advancePersistedJournalRecord ::
    PersistedJournalRecord ->
    PersistedJournalPhase ->
    Either ReconcileError PersistedJournalRecord
advancePersistedJournalRecord record nextPhase
    | not (legalJournalTransition (persistedPhase record) nextPhase) =
        Left
            ( SafetyRefusal
                ( SafetyDetail
                    (persistedOperation record)
                    ( "illegal journal transition "
                        <> showText (persistedPhase record)
                        <> " -> "
                        <> showText nextPhase
                    )
                )
            )
    | persistedRecordVersion record == maxBound =
        Left
            ( Failure
                (FailureDetail "advance journal" "record version overflow" DoNotRetry)
            )
    | otherwise =
        Right
            record
                { persistedRecordVersion = persistedRecordVersion record + 1
                , persistedPhase = nextPhase
                }

newtype VerifiedJournalRecord scope planId id resource
    = VerifiedJournalRecord PersistedJournalRecord

type role VerifiedJournalRecord nominal nominal nominal nominal

{- | Bind a journal record to the exact plan, projected resource and handle.

The projected witness retains its resource family's frame. An operation key
alone cannot recover that placement when a node projects different families.
-}
verifyPersistedJournalRecord ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedResource scope planId id resource frame ->
    ResourceHandle scope planId id resource ownership phase ->
    Text ->
    PersistedJournalRecord ->
    Either ReconcileError (VerifiedJournalRecord scope planId id resource)
verifyPersistedJournalRecord plan planned handle =
    verifyJournalRecordAt
        plan
        (plannedResourcePlanDigest planned)
        (plannedResourceKey planned)
        (plannedResourceFrame planned)
        handle

{- | The chart resource is not a 'PlannedResource', so its journal record is
bound to the same exact plan digest, resource key, and frame through the
nominal chart value.
-}
verifyChartPersistedJournalRecord ::
    ProjectPlan scope specDigest planId configId cfg ->
    ChartWorkloadResource scope planId chartId chartFrame ->
    ResourceHandle scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) ownership phase ->
    Text ->
    PersistedJournalRecord ->
    Either ReconcileError (VerifiedJournalRecord scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame))
verifyChartPersistedJournalRecord plan chart handle =
    withChartWorkloadResourceDetailsKernel chart $ \_ _ _ _ _ _ _ _ _ _ planDigest _ ->
        verifyJournalRecordAt
            plan
            planDigest
            (chartWorkloadResourceKeyKernel chart)
            (ProjectPlan.chartWorkloadResourceFrame chart)
            handle

verifyJournalRecordAt ::
    ProjectPlan scope specDigest planId configId cfg ->
    Text ->
    Text ->
    Text ->
    ResourceHandle scope planId id resource ownership phase ->
    Text ->
    PersistedJournalRecord ->
    Either ReconcileError (VerifiedJournalRecord scope planId id resource)
verifyJournalRecordAt plan plannedDigest plannedKey plannedFrame handle expectedOperation record
    | plannedDigest /= planDigest =
        mismatch "planned resource plan digest" planDigest plannedDigest
    | plannedKey /= resourceHandleKey handle =
        mismatch "planned resource key" (resourceHandleKey handle) plannedKey
    | persistedPlanDigest record /= planDigest =
        mismatch "plan digest" planDigest (persistedPlanDigest record)
    | persistedResourceKey record /= resourceHandleKey handle =
        mismatch "resource key" (resourceHandleKey handle) (persistedResourceKey record)
    | persistedGeneration record /= resourceHandleGeneration handle =
        mismatch "generation" (showText (resourceHandleGeneration handle)) (showText (persistedGeneration record))
    | persistedOperation record /= expectedOperation =
        mismatch "operation" expectedOperation (persistedOperation record)
    | persistedRecordVersion record == 0 =
        Left (Failure (FailureDetail "verify journal" "record version must be positive" DoNotRetry))
    | nullText (persistedFrameKey record) || nullText (persistedOperationKey record) =
        Left (Failure (FailureDetail "verify journal" "stable frame/operation keys are required" DoNotRetry))
    | persistedFrameKey record /= plannedFrame =
        mismatch "frame key" plannedFrame (persistedFrameKey record)
    | otherwise = Right (VerifiedJournalRecord record)
  where
    planDigest = ProjectPlan.stablePlanSnapshotDigest (ProjectPlan.renderSnapshot plan)
    mismatch field expected observed =
        Left
            ( Conflict
                ( ConflictDetail
                    (resourceHandleKey handle)
                    (field <> "=" <> expected)
                    (field <> "=" <> observed)
                    "load the matching protected journal record"
                )
            )

newtype PriorCommitProof scope planId id resource
    = PriorCommitProof (OwnershipReceipt scope planId id resource)

type role PriorCommitProof nominal nominal nominal nominal

withPriorCommitProof ::
    VerifiedJournalRecord scope planId id resource ->
    (PriorCommitProof scope planId id resource -> result) ->
    Either ReconcileError result
withPriorCommitProof (VerifiedJournalRecord record) consume
    | persistedPhase record `elem` [Committed, AdoptionCommitted] =
        Right
            ( consume
                ( PriorCommitProof
                    ( OwnershipReceipt
                        (persistedResourceKey record)
                        (persistedGeneration record)
                        (persistedOperationKey record)
                    )
                )
            )
    | otherwise =
        Left
            ( Failure
                ( FailureDetail
                    "rebind ownership"
                    "journal record is not committed"
                    OperatorResolutionRequired
                )
            )

completePreparedUnchanged ::
    ResourceHandle scope planId id resource Unclassified Observed ->
    PreparedOperation scope planId id resource operationKey callDigest attempt journalVersion ->
    PreparedPreconditions scope planId id resource operationKey callDigest attempt journalVersion ->
    PriorCommitProof scope planId id resource ->
    Either ReconcileError (ReconcileResult scope planId id resource Provisioned)
completePreparedUnchanged
    handle
    (PreparedOperation targetKey operationKey callDigest attempt journalVersion)
    (PreparedPreconditions expectedTarget expectedOperation expectedDigest expectedAttempt expectedJournal)
    (PriorCommitProof receipt@(OwnershipReceipt receiptKey receiptGeneration receiptOperation))
        | targetKey /= resourceHandleKey handle =
            mismatch "target resource" (resourceHandleKey handle) targetKey
        | (targetKey, operationKey, callDigest, attempt, journalVersion)
            /= (expectedTarget, expectedOperation, expectedDigest, expectedAttempt, expectedJournal) =
            Left
                ( Conflict
                    ( ConflictDetail
                        (resourceHandleKey handle)
                        "preconditions from the exact prepared operation"
                        "preconditions belong to another preparation"
                        "prepare again before rebinding the prior commit"
                    )
                )
        | receiptKey /= resourceHandleKey handle =
            mismatch "receipt resource" (resourceHandleKey handle) receiptKey
        | receiptGeneration /= resourceHandleGeneration handle =
            mismatch
                "receipt generation"
                (showText (resourceHandleGeneration handle))
                (showText receiptGeneration)
        | receiptOperation /= operationKey =
            mismatch "receipt operation key" operationKey receiptOperation
        | otherwise =
            Right
                ( ManagedResult
                    ( ResourceHandle
                        (resourceHandleKey handle)
                        (resourceHandleGeneration handle)
                        (resourceHandleObservationVersion handle)
                    )
                    receipt
                    Unchanged
                )
      where
        mismatch field expected observed =
            Left
                ( Conflict
                    ( ConflictDetail
                        (resourceHandleKey handle)
                        (field <> "=" <> expected)
                        (field <> "=" <> observed)
                        "load the committed record for the exact prepared operation"
                    )
                )

data PhaseTransition scope planId id resource fromPhase toPhase
    = PhaseTransition Text Word64 Text Text

type role PhaseTransition nominal nominal nominal nominal nominal nominal

-- | Request a successor for this step's own planned managed transition.
withStepExecutionPhaseSuccessor ::
    StepExecution scope planId ->
    PhaseTransition scope planId id resource fromPhase toPhase ->
    Text ->
    (PreparedGate -> IO result) ->
    IO (Either Text result)
withStepExecutionPhaseSuccessor execution (PhaseTransition operation _ fromPhase toPhase) digest consume
    | operation /= stepExecutionOperationKey execution =
        pure (Left "the managed phase transition names a different operation")
    | otherwise = case managedPhaseUnknown fromPhase toPhase of
        Left failure -> pure (Left failure)
        Right (GateUnknownPhase phase) -> withStepExecutionEffectSuccessor execution phase digest consume

namedPhaseTransition ::
    ResourceHandle scope planId id resource Managed fromPhase ->
    Text ->
    Text ->
    Either ReconcileError (PhaseTransition scope planId id resource fromPhase toPhase)
namedPhaseTransition handle fromName toName
    | nullText fromName || nullText toName =
        Left (Failure (FailureDetail "plan phase transition" "phase names must not be empty" DoNotRetry))
    | fromName == toName =
        Left (Failure (FailureDetail "plan phase transition" "source and target phases must differ" DoNotRetry))
    | otherwise =
        Right
            ( PhaseTransition
                (resourceHandleKey handle)
                (resourceHandleGeneration handle)
                fromName
                toName
            )

planMarkReady ::
    ResourceHandle scope planId id resource Managed Provisioned ->
    Either ReconcileError (PhaseTransition scope planId id resource Provisioned ReadyPhase)
planMarkReady handle = namedPhaseTransition handle "provisioned" "ready"

planStage ::
    ResourceHandle scope planId id resource Managed ReadyPhase ->
    Either ReconcileError (PhaseTransition scope planId id resource ReadyPhase Staged)
planStage handle = namedPhaseTransition handle "ready" "staged"

planBuild ::
    ResourceHandle scope planId id resource Managed Staged ->
    Either ReconcileError (PhaseTransition scope planId id resource Staged Built)
planBuild handle = namedPhaseTransition handle "staged" "built"

{- | Boot a freshly provisioned provider allocation into its reachable running
phase.  The resource kind is deliberately fixed to 'ProviderResource': the
ordinary staged/built lifecycle for other resources must still pass through
'planStage', 'planBuild', and 'planRun'.  Provider reconciliation narrows this
transition further behind its opaque @ProviderStartable Provisioned@ witness.
-}
planProviderBoot ::
    ResourceHandle scope planId id ProviderResource Managed Provisioned ->
    Either ReconcileError (PhaseTransition scope planId id ProviderResource Provisioned Running)
planProviderBoot handle = namedPhaseTransition handle "provisioned" "running"

planRun ::
    ResourceHandle scope planId id resource Managed Built ->
    Either ReconcileError (PhaseTransition scope planId id resource Built Running)
planRun handle = namedPhaseTransition handle "built" "running"

planStop ::
    ResourceHandle scope planId id resource Managed Running ->
    Either ReconcileError (PhaseTransition scope planId id resource Running Stopped)
planStop handle = namedPhaseTransition handle "running" "stopped"

planRestart ::
    ResourceHandle scope planId id resource Managed Stopped ->
    Either ReconcileError (PhaseTransition scope planId id resource Stopped Running)
planRestart handle = namedPhaseTransition handle "stopped" "running"

planDestroy ::
    ResourceHandle scope planId id resource Managed Stopped ->
    Either ReconcileError (PhaseTransition scope planId id resource Stopped Destroyed)
planDestroy handle = namedPhaseTransition handle "stopped" "destroyed"

{- | The single force-delete effect implemented by direct Colima.

Unlike 'planDestroy', this does not pretend that a stop effect occurred.  It is
restricted to a running provider resource and records the real
@Running -> Destroyed@ transition performed by @colima delete --force --data@.
-}
planProviderForceDestroy ::
    ResourceHandle scope planId id ProviderResource Managed Running ->
    Either ReconcileError (PhaseTransition scope planId id ProviderResource Running Destroyed)
planProviderForceDestroy handle = namedPhaseTransition handle "running" "destroyed-force"

{- | One inseparable managed phase preparation.

The constructor is private.  In particular, a caller cannot pair a prepared
acquisition with a stop/restart/delete observation: the descriptor used by
'withPreparedPhaseTransition' carries the same exact @from@/@to@ indices as
the transition retained here.
-}
data PreparedPhaseTransition scope planId id resource fromPhase toPhase operationKey callDigest attempt journalVersion
    = PreparedPhaseTransition
        (ResourceHandle scope planId id resource Managed fromPhase)
        (OwnershipReceipt scope planId id resource)
        (PhaseTransition scope planId id resource fromPhase toPhase)
        (PreparedOperation scope planId id resource operationKey callDigest attempt journalVersion)
        (PreparedPreconditions scope planId id resource operationKey callDigest attempt journalVersion)

type role PreparedPhaseTransition nominal nominal nominal nominal nominal nominal nominal nominal nominal nominal

{- | Prepare a managed phase descriptor from its complete dependency snapshot.

Receipt and transition binding are checked before canonical fresh operation
preparation validates the gate and runs any dependency probe.
-}
withPreparedPhaseTransition ::
    ResourceHandle scope planId id resource Managed fromPhase ->
    OwnershipReceipt scope planId id resource ->
    PhaseTransition scope planId id resource fromPhase toPhase ->
    OperationDescriptor scope planId id resource fromPhase toPhase ->
    DependencySnapshot scope planId ->
    PreparedGate ->
    ( forall operationKey callDigest attempt journalVersion.
      PreparedPhaseTransition
        scope
        planId
        id
        resource
        fromPhase
        toPhase
        operationKey
        callDigest
        attempt
        journalVersion ->
      result
    ) ->
    IO (Either ReconcileError result)
withPreparedPhaseTransition handle receipt transition descriptor snapshot gate consume =
    case validatePreparedPhaseBinding handle receipt transition descriptor of
        Left failure -> pure (Left failure)
        Right () ->
            withPreparedOperation descriptor snapshot gate $ \prepared sealed ->
                consume
                    ( PreparedPhaseTransition
                        handle
                        receipt
                        transition
                        prepared
                        sealed
                    )

{- | Prepare a managed phase operation with no plan dependencies.

Gate matching precedes the empty-edge check and the receipt and transition
checks.
-}
withPreparedZeroDependencyPhaseTransition ::
    ResourceHandle scope planId id resource Managed fromPhase ->
    OwnershipReceipt scope planId id resource ->
    PhaseTransition scope planId id resource fromPhase toPhase ->
    OperationDescriptor scope planId id resource fromPhase toPhase ->
    PreparedGate ->
    ( forall operationKey callDigest attempt journalVersion.
      PreparedPhaseTransition
        scope
        planId
        id
        resource
        fromPhase
        toPhase
        operationKey
        callDigest
        attempt
        journalVersion ->
      result
    ) ->
    Either ReconcileError result
withPreparedZeroDependencyPhaseTransition handle receipt transition descriptor gate consume = do
    validatePreparedOperationGate descriptor gate
    preconditions <- zeroDependencyPreconditions descriptor
    withMatchedPreparedPhaseTransition handle receipt transition descriptor preconditions gate consume

-- | Shared receipt, transition and pair matching for managed phase preparation.
withMatchedPreparedPhaseTransition ::
    ResourceHandle scope planId id resource Managed fromPhase ->
    OwnershipReceipt scope planId id resource ->
    PhaseTransition scope planId id resource fromPhase toPhase ->
    OperationDescriptor scope planId id resource fromPhase toPhase ->
    OperationPreconditionSet scope planId id resource ->
    PreparedGate ->
    ( forall operationKey callDigest attempt journalVersion.
      PreparedPhaseTransition
        scope
        planId
        id
        resource
        fromPhase
        toPhase
        operationKey
        callDigest
        attempt
        journalVersion ->
      result
    ) ->
    Either ReconcileError result
withMatchedPreparedPhaseTransition handle receipt transition descriptor preconditions gate consume = do
    validatePreparedPhaseBinding handle receipt transition descriptor
    withMatchedPreparedOperation descriptor preconditions gate $ \prepared sealed ->
        consume
            ( PreparedPhaseTransition
                handle
                receipt
                transition
                prepared
                sealed
            )

-- | Shared managed receipt and transition policy for both phase entries.
validatePreparedPhaseBinding ::
    ResourceHandle scope planId id resource Managed fromPhase ->
    OwnershipReceipt scope planId id resource ->
    PhaseTransition scope planId id resource fromPhase toPhase ->
    OperationDescriptor scope planId id resource fromPhase toPhase ->
    Either ReconcileError ()
validatePreparedPhaseBinding handle receipt transition (OperationDescriptor _ operation _ effect _) = do
    validateOwnershipReceipt handle receipt
    validatePhaseTransitionBinding handle transition
    let requested = managedPhaseEffect transition
    if requested == effect
        then Right ()
        else
            Left
                ( Conflict
                    ( ConflictDetail
                        operation
                        (describeJournalEffect effect)
                        (describeJournalEffect requested)
                        "plan the descriptor for the same managed transition"
                    )
                )

-- | The exact managed predecessor handle retained by a prepared phase call.
preparedPhaseTransitionHandle ::
    PreparedPhaseTransition
        scope
        planId
        id
        resource
        fromPhase
        toPhase
        operationKey
        callDigest
        attempt
        journalVersion ->
    ResourceHandle scope planId id resource Managed fromPhase
preparedPhaseTransitionHandle (PreparedPhaseTransition handle _ _ _ _) = handle

{- | Settle an authoritative target-phase observation against the inseparable
prepared package.  The existing receipt is preserved; only its exact managed
generation may advance.
-}
completePreparedPhaseTransition ::
    PreparedPhaseTransition
        scope
        planId
        id
        resource
        fromPhase
        toPhase
        operationKey
        callDigest
        attempt
        journalVersion ->
    Word64 ->
    Either ReconcileError (PhaseAdvance scope planId id resource toPhase)
completePreparedPhaseTransition
    (PreparedPhaseTransition handle receipt transition _prepared _preconditions)
    observedGeneration = do
        validateOwnershipReceipt handle receipt
        validatePhaseTransitionBinding handle transition
        verifyPhaseTransition handle receipt transition observedGeneration

validatePhaseTransitionBinding ::
    ResourceHandle scope planId id resource Managed fromPhase ->
    PhaseTransition scope planId id resource fromPhase toPhase ->
    Either ReconcileError ()
validatePhaseTransitionBinding handle (PhaseTransition transitionKey transitionGeneration _ _) =
    if transitionKey /= resourceHandleKey handle
        then
            Left
                ( Conflict
                    ( ConflictDetail
                        (resourceHandleKey handle)
                        ("transition resource=" <> resourceHandleKey handle)
                        ("transition resource=" <> transitionKey)
                        "plan the phase transition from the exact managed handle"
                    )
                )
        else
            if transitionGeneration /= resourceHandleGeneration handle
                then
                    Left
                        ( Conflict
                            ( ConflictDetail
                                (resourceHandleKey handle)
                                ("transition generation=" <> showText (resourceHandleGeneration handle))
                                ("transition generation=" <> showText transitionGeneration)
                                "replan the phase transition from the current managed generation"
                            )
                        )
                else Right ()

data VerifiedAtPhase scope planId id resource phase = VerifiedAtPhase Text Word64

type role VerifiedAtPhase nominal nominal nominal nominal nominal

data PhaseAdvance scope planId id resource toPhase
    = PhaseAdvance
        (ResourceHandle scope planId id resource Managed toPhase)
        (OwnershipReceipt scope planId id resource)
        (VerifiedAtPhase scope planId id resource toPhase)

type role PhaseAdvance nominal nominal nominal nominal nominal

-- | Private generation check used by the prepared-transition completer.
verifyPhaseTransition ::
    ResourceHandle scope planId id resource Managed fromPhase ->
    OwnershipReceipt scope planId id resource ->
    PhaseTransition scope planId id resource fromPhase toPhase ->
    Word64 ->
    Either ReconcileError (PhaseAdvance scope planId id resource toPhase)
verifyPhaseTransition handle receipt@(OwnershipReceipt receiptKey receiptGeneration _) transition@(PhaseTransition transitionKey transitionGeneration source _) observedGeneration
    | receiptKey /= resourceHandleKey handle =
        Left (Conflict (ConflictDetail (resourceHandleKey handle) "matching ownership receipt" "receipt resource mismatch" "load the matching receipt"))
    | receiptGeneration /= resourceHandleGeneration handle =
        Left (Conflict (ConflictDetail (resourceHandleKey handle) "matching ownership receipt" "receipt generation mismatch" "load the matching receipt"))
    | transitionKey /= resourceHandleKey handle || transitionGeneration /= resourceHandleGeneration handle =
        validatePhaseTransitionBinding handle transition
            >> Left
                ( Failure
                    (FailureDetail "verify phase transition" "unreachable transition mismatch" DoNotRetry)
                )
    | observedGeneration /= resourceHandleGeneration handle =
        Left (Conflict (ConflictDetail (resourceHandleKey handle) (showText (resourceHandleGeneration handle)) (showText observedGeneration) "reprobe the phase transition"))
    | resourceHandleObservationVersion handle == maxBound =
        Left (Failure (FailureDetail "verify phase transition" "observation version overflow" DoNotRetry))
    | otherwise =
        Right
            ( PhaseAdvance
                ( ResourceHandle
                    (resourceHandleKey handle)
                    observedGeneration
                    (resourceHandleObservationVersion handle + 1)
                )
                receipt
                (VerifiedAtPhase source observedGeneration)
            )

withPhaseAdvance ::
    PhaseAdvance scope planId id resource toPhase ->
    ( ResourceHandle scope planId id resource Managed toPhase ->
      OwnershipReceipt scope planId id resource ->
      VerifiedAtPhase scope planId id resource toPhase ->
      result
    ) ->
    result
withPhaseAdvance (PhaseAdvance handle receipt verified) consume =
    consume handle receipt verified

nullText :: Text -> Bool
nullText = (== "")

showText :: (Show value) => value -> Text
showText = Text.pack . show
