{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}

{- | Opaque provider-exact budget admission and constructive partitioning.

These values are pure planning evidence. They do not authorize a provider
mutation; downstream lifecycle code must journal and acquire the matching wall
before an adapter call.
-}
module HostBootstrap.Cluster.Budget (
    ProviderBackend (..),
    ColimaProvider,
    LimaProvider,
    IncusProvider,
    Wsl2Provider,
    DockerNodeProvider,
    BareLinuxProvider,
    ProviderKey (..),
    providerBackend,
    withProviderKeyForBackend,
    BudgetError (..),
    BudgetCfg (..),
    ValidatedBudget,
    withValidatedBudget,
    withExecutionValidatedBudget,
    validatedBudgetValue,
    ProviderBudgetCapability,
    withProviderBudgetCapability,
    withExecutionProviderBudgetCapability,
    ProviderWallSpec,
    EffectiveBudget,
    admitProviderBudget,
    effectiveBudgetValue,
    Workload,
    mkWorkload,
    workloadName,
    workloadFrame,
    PlannedWorkloadSet,
    withPlannedWorkloadSet,
    withExecutionPlannedWorkloadSet,
    plannedWorkloadSetDeclarationKey,
    plannedWorkloadSetDigest,
    VerifiedWorkloadFit,
    verifyPlannedWorkloadFit,
    SliceRequest,
    mkSliceRequest,
    BudgetPartition,
    budgetPartitionDigest,
    workloadPartitionDigest,
    ResourceSlice,
    SomeResourceSlice,
    withBudgetPartition,
    forResourceSlices,
    withResourceSliceFor,
    WorkloadShape (..),
    workloadShape,
    workloadSetIdentity,
    workloadShapesFit,
    budgetPartitionIdentity,
    chartDeclarationIdentity,
    WorkloadQuantity (..),
    ProviderOverhead,
    providerKeepsBack,
    providerKeepsNothing,
    ClusterBudgetShape (..),
    ClusterBudgetPlan,
    clusterBudgetPlan,
    clusterBudgetPlanSlice,
    clusterBudgetPlanWorkloadKey,
    clusterBudgetPlanWorkloadDigest,
    withExecutionClusterBudget,
    resourceSliceName,
    resourceSliceFrame,
    resourceSliceBudget,
    ProviderWallReservation,
    withProviderWallReservation,
    withStepProviderWallReservation,
    PreparedProviderWallCall,
    prepareProviderWallCall,
    preparePlanOwnedProviderWallCall,
    providerWallCallArgs,
    providerWallCallFence,
    WallAcquireObservation (..),
    ProviderWallSettlementPermit,
    ProviderWallAuthority,
    providerWallEpoch,
    providerWallFence,
    WslGlobalWallLease,
    LiveProviderWall,
    settleProviderWallCall,
    withLiveProviderWall,
    PreparedStorageWallCall,
    prepareStorageWallCall,
    storageWallCallArgs,
    storageWallCallMechanism,
    storageWallCeilingBytes,
    StorageWallSettlementPermit,
    AppliedStorageWall,
    appliedStorageWallChange,
    settleStorageWallCall,
)
where

import Control.Monad (join)
import qualified Crypto.Hash as Hash
import Data.List.NonEmpty (NonEmpty ((:|)))
import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64)
import HostBootstrap.Cluster.Budget.Internal (
    BareLinuxProvider,
    ColimaProvider,
    DockerNodeProvider,
    IncusProvider,
    LimaProvider,
    PreparedProviderWallCall (..),
    PreparedStorageWallCall (..),
    ProviderBackend (..),
    ProviderKey (..),
    ProviderWallAuthority (..),
    ProviderWallReservation (..),
    ProviderWallSettlementPermit,
    SettledWallObservation (..),
    StorageWallObservation (..),
    StorageWallSettlementPermit,
    WallAcquireObservation (..),
    Wsl2Provider,
    providerBackend,
    samePreparedProviderWallCall,
    samePreparedStorageWallCall,
    withProviderKeyForBackend,
    withProviderWallSettlementPermit,
    withStorageWallSettlementPermit,
 )
import HostBootstrap.Cluster.Cordon (budgetFromResources)
import HostBootstrap.Cluster.Cordon.Foundation (
    ResourceBudget,
    budgetCpu,
    budgetMemoryBytes,
    budgetStorageBytes,
 )
import qualified HostBootstrap.Cluster.Cordon.Foundation as Cordon
import HostBootstrap.Config.Schema (validatedConfigValue)
import HostBootstrap.Context (ResourceEnvelope)
import HostBootstrap.Lifecycle.Execution.Internal (StepExecution, stepExecutionBudgetEnvelope)
import HostBootstrap.Lifecycle.Execution (stepExecutionOperationKey, stepExecutionPlanDigest)
import HostBootstrap.Lifecycle.Plan (projectPlanValidatedConfigKernel)
import HostBootstrap.Lifecycle.Prepared (
    PreparedGate,
    preparedGateAttempt,
    preparedGateFence,
    preparedGateJournalVersion,
    preparedGateOperation,
    preparedGatePlan,
    preparedGateSession,
 )
import HostBootstrap.ProjectPlan (
    ClusterResource,
    DerivedTopology,
    PlannedResource,
    ProjectPlan,
    ProviderResource,
    plannedResourceFrame,
    plannedResourceKey,
    renderSnapshot,
    stablePlanSnapshotDigest,
    topology,
    topologyContainsFrame,
    topologyDescentEdges,
    topologyFrameOrder,
    topologyParentEdges,
 )
import HostBootstrap.Reconcile (
    ChangeView (..),
    ChangedKind (..),
    ConflictDetail (..),
    FailureDetail (..),
    ReconcileError (..),
    RecoveryDisposition (..),
    UnsupportedDetail (..),
    plannedResourcePlanDigest,
 )
import Numeric.Natural (Natural)

data BudgetError
    = {- | a descriptive envelope did not resolve to a canonical budget; the
      refusal names the dimension and the bound, not a sentence
      -}
      InvalidQuantity Cordon.QuantityError
    | InvalidBudget String
    | InexactProviderQuantity ProviderBackend String Integer
    | UnsupportedBudgetWall ProviderBackend String
    | EmptyWorkloadSet
    | WorkloadOverflow String Integer Integer
    | InvalidWorkload String
    | InvalidSlice String
    | PartitionOverflow String Integer Integer
    | InvalidWallReservation String
    | InvalidProviderPackage String
    deriving (Eq, Show)

{- | Optional resource projection for configuration families that admit budgets.

The universal project codec/context interface needs no resource fields. This
domain projection describes the configuration already retained by a project plan;
budget admission accepts no independently supplied envelope.
-}
class BudgetCfg cfg where
    budgetResourceEnvelope :: cfg scope -> ResourceEnvelope

data ValidatedBudget scope planId budgetId = ValidatedBudget ResourceBudget

type role ValidatedBudget nominal nominal nominal

withValidatedBudget ::
    (BudgetCfg cfg) =>
    ProjectPlan scope specDigest planId configId cfg ->
    (forall budgetId. ValidatedBudget scope planId budgetId -> result) ->
    Either BudgetError result
withValidatedBudget plan consume =
    validatedFromEnvelope (budgetResourceEnvelope (validatedConfigValue (projectPlanValidatedConfigKernel plan))) consume

{- | The execution-bound counterpart of 'withValidatedBudget'. A step action
holds a 'StepExecution' and no plan; core projected the retained configuration's
resource envelope into that execution when it minted it from the exact admitted
plan, so the budget is the plan's own and carries the execution's indices. A
configuration family that retains no envelope refuses.
-}
withExecutionValidatedBudget ::
    StepExecution scope planId ->
    (forall budgetId. ValidatedBudget scope planId budgetId -> result) ->
    Either BudgetError result
withExecutionValidatedBudget execution consume =
    case stepExecutionBudgetEnvelope execution of
        Nothing -> Left (InvalidBudget "the admitted configuration retains no resource envelope")
        Just envelope -> validatedFromEnvelope envelope consume

validatedFromEnvelope ::
    ResourceEnvelope ->
    (forall budgetId. ValidatedBudget scope planId budgetId -> result) ->
    Either BudgetError result
validatedFromEnvelope envelope consume =
    case budgetFromResources envelope of
        Left err -> Left (InvalidQuantity err)
        Right budget -> Right (consume (ValidatedBudget budget))

validatedBudgetValue :: ValidatedBudget scope planId budgetId -> ResourceBudget
validatedBudgetValue (ValidatedBudget budget) = budget

data ProviderBudgetCapability scope planId provider capabilityId where
    ProviderBudgetCapability ::
        PlannedResource scope planId resourceId ProviderResource frame ->
        ProviderKey provider ->
        ProviderBudgetCapability scope planId provider capabilityId

type role ProviderBudgetCapability nominal nominal nominal nominal

withProviderBudgetCapability ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedResource scope planId resourceId ProviderResource frame ->
    ProviderKey provider ->
    (forall capabilityId. ProviderBudgetCapability scope planId provider capabilityId -> result) ->
    result
withProviderBudgetCapability _plan resource key consume =
    consume (ProviderBudgetCapability resource key)

{- | The provider capability for the executing node's own planned provider
resource. The execution fixes the plan indices and the resource shares them, so
a provider of another plan has no route in.
-}
withExecutionProviderBudgetCapability ::
    StepExecution scope planId ->
    PlannedResource scope planId resourceId ProviderResource frame ->
    ProviderKey provider ->
    (forall capabilityId. ProviderBudgetCapability scope planId provider capabilityId -> result) ->
    result
withExecutionProviderBudgetCapability _execution resource key consume =
    consume (ProviderBudgetCapability resource key)

data ProviderWallSpec scope planId budgetId provider capabilityId wallSpecId
    = ProviderWallSpec (ProviderKey provider) ResourceBudget

type role ProviderWallSpec nominal nominal nominal nominal nominal nominal

data EffectiveBudget scope planId budgetId provider capabilityId wallSpecId
    = EffectiveBudget ResourceBudget

type role EffectiveBudget nominal nominal nominal nominal nominal nominal

admitProviderBudget ::
    ValidatedBudget scope planId budgetId ->
    ProviderBudgetCapability scope planId provider capabilityId ->
    ( forall wallSpecId.
      ProviderWallSpec scope planId budgetId provider capabilityId wallSpecId ->
      EffectiveBudget scope planId budgetId provider capabilityId wallSpecId ->
      result
    ) ->
    Either BudgetError result
admitProviderBudget (ValidatedBudget budget) (ProviderBudgetCapability _resource providerKey) consume = do
    let backend = providerBackend providerKey
    validateBackendExactness backend budget
    pure
        ( consume
            (ProviderWallSpec providerKey budget)
            (EffectiveBudget budget)
        )

effectiveBudgetValue ::
    EffectiveBudget scope planId budgetId provider capabilityId wallSpecId ->
    ResourceBudget
effectiveBudgetValue (EffectiveBudget budget) = budget

{- | Whether one backend admits this budget at its provider wall.

Every constructor answers for itself. A wildcard here would be the case nobody
considered: three backends inherited the whole-unit check with no sizing check
of their own, and a seventh would have joined them without anyone deciding it
should (§ O). Adding a backend is now a compile error at this site.
-}
validateBackendExactness :: ProviderBackend -> ResourceBudget -> Either BudgetError ()
validateBackendExactness backend budget =
    case backend of
        -- No quota or image-GC wall exists to size against, so there is nothing to
        -- admit rather than a budget that trivially fits.
        BareLinuxBackend ->
            case backendStorageCordon backend of
                Cordon.StorageCordonSupported _ -> Right ()
                Cordon.StorageCordonUnsupported reason ->
                    Left (UnsupportedBudgetWall backend (storageUnsupportedMessage backend reason))
        -- A kind node uses the runtime renderer's signed bounds, daemon minimum,
        -- and CLI precision checks before its wall or effective budget exists.
        DockerNodeBackend ->
            case Cordon.kindNodeCordonLimitsForBudget budget of
                Left reason -> Left (InvalidBudget reason)
                Right _ -> Right ()
        -- Colima additionally reserves a fixed writable root disk inside the
        -- declared ceiling, so its own renderer is part of admission.
        ColimaBackend -> do
            wholeGibibytes
            case Cordon.colimaSizingArgsForBudget "provider-admission" budget of
                Left reason -> Left (InvalidBudget reason)
                Right _ -> Right ()
        -- Lima's wall is `--memory`/`--disk` in whole gibibytes, so a budget with a
        -- finer memory or storage figure has no argv that expresses it.
        LimaBackend -> wholeGibibytes
        -- Incus renders `limits.memory` and the root volume size as `<n>GiB`
        -- strings, so the same whole-unit limit applies to both dimensions.
        IncusBackend -> wholeGibibytes
        -- WSL2's `.wslconfig` takes `memory=<n>GB` and nothing finer. Its storage
        -- figure is not a `.wslconfig` key at all — the VHDX cap is applied at
        -- install time — but it is checked here anyway, because the install
        -- argument it does reach takes the same whole unit.
        Wsl2Backend -> wholeGibibytes
  where
    wholeGibibytes = do
        exact "memory" (budgetMemoryBytes budget)
        exact "storage" (budgetStorageBytes budget)
    gib = 1024 ^ (3 :: Integer)
    exact dimension value
        | value `mod` gib == 0 = Right ()
        | otherwise = Left (InexactProviderQuantity backend dimension value)

providerWallArgs ::
    String ->
    ProviderWallSpec scope planId budgetId provider capabilityId wallSpecId ->
    Either BudgetError [String]
providerWallArgs name (ProviderWallSpec providerKey budget) =
    case providerKey of
        ColimaProviderKey ->
            render (Cordon.colimaSizingArgsForBudget name budget)
        LimaProviderKey ->
            render (Cordon.limaSizingArgsForBudget budget)
        IncusProviderKey ->
            render (Cordon.incusSizingArgsForBudget budget)
        Wsl2ProviderKey ->
            render (Cordon.wsl2SizingArgsForBudget budget)
        DockerNodeProviderKey ->
            render (Cordon.kindNodeCordonArgsForBudget name budget)
        BareLinuxProviderKey ->
            case backendStorageCordon BareLinuxBackend of
                Cordon.StorageCordonSupported mechanism ->
                    render (storageWallMechanismArgs name budget mechanism)
                Cordon.StorageCordonUnsupported reason ->
                    Left (UnsupportedBudgetWall BareLinuxBackend (storageUnsupportedMessage BareLinuxBackend reason))
  where
    render = either (Left . InvalidBudget) Right

data Workload scope planId where
    Workload ::
        PlannedResource scope planId resourceId resource frame ->
        Natural ->
        Natural ->
        Integer ->
        Integer ->
        Workload scope planId

type role Workload nominal nominal

instance Eq (Workload scope planId) where
    left == right =
        workloadName left == workloadName right
            && workloadFrame left == workloadFrame right
            && workloadReplicas left == workloadReplicas right
            && workloadCpuPerReplica left == workloadCpuPerReplica right
            && workloadMemoryPerReplica left == workloadMemoryPerReplica right
            && workloadStoragePerReplica left == workloadStoragePerReplica right

instance Show (Workload scope planId) where
    show workload =
        "Workload {workloadName = "
            ++ show (workloadName workload)
            ++ ", workloadFrame = "
            ++ show (workloadFrame workload)
            ++ ", workloadReplicas = "
            ++ show (workloadReplicas workload)
            ++ ", workloadCpuPerReplica = "
            ++ show (workloadCpuPerReplica workload)
            ++ ", workloadMemoryPerReplica = "
            ++ show (workloadMemoryPerReplica workload)
            ++ ", workloadStoragePerReplica = "
            ++ show (workloadStoragePerReplica workload)
            ++ "}"

workloadName :: Workload scope planId -> String
workloadName (Workload resource _ _ _ _) =
    Text.unpack (plannedResourceKey resource)

workloadFrame :: Workload scope planId -> String
workloadFrame (Workload resource _ _ _ _) =
    Text.unpack (plannedResourceFrame resource)

workloadReplicas :: Workload scope planId -> Natural
workloadReplicas (Workload _resource replicas _ _ _) = replicas

workloadCpuPerReplica :: Workload scope planId -> Natural
workloadCpuPerReplica (Workload _resource _ cores _ _) = cores

workloadMemoryPerReplica :: Workload scope planId -> Integer
workloadMemoryPerReplica (Workload _resource _ _ memoryBytes _) = memoryBytes

workloadStoragePerReplica :: Workload scope planId -> Integer
workloadStoragePerReplica (Workload _resource _ _ _ storageBytes) = storageBytes

mkWorkload ::
    PlannedResource scope planId resourceId resource frame ->
    Natural ->
    Natural ->
    Integer ->
    Integer ->
    Either BudgetError (Workload scope planId)
mkWorkload resource replicas cores memoryBytes storageBytes =
    checkWorkloadQuantities name frame replicas cores memoryBytes storageBytes
        >> Right (Workload resource replicas cores memoryBytes storageBytes)
  where
    name = Text.unpack (plannedResourceKey resource)
    frame = Text.unpack (plannedResourceFrame resource)

-- | The one validity rule for a workload's identity and quantities.
checkWorkloadQuantities :: String -> String -> Natural -> Natural -> Integer -> Integer -> Either BudgetError ()
checkWorkloadQuantities name frame replicas cores memoryBytes storageBytes
    | null name = Left (InvalidWorkload "workload name must not be empty")
    | null frame = Left (InvalidWorkload (name ++ ": frame must not be empty"))
    | replicas == 0 = Left (InvalidWorkload (name ++ ": replicas must be positive"))
    | cores == 0 = Left (InvalidWorkload (name ++ ": CPU must be positive"))
    | memoryBytes <= 0 = Left (InvalidWorkload (name ++ ": memory must be positive"))
    | storageBytes <= 0 = Left (InvalidWorkload (name ++ ": storage must be positive"))
    | otherwise = Right ()

{- | One planned workload as plain, plan-free data: the owning planned resource's
key and frame and its per-replica quantities. The generative 'Workload' reduces
to it ('workloadShape') and every digest below is computed from it, so a
declaration authored before any plan exists and the set derived from the admitted
plan are one computation.
-}
data WorkloadShape = WorkloadShape
    { shapeName :: Text.Text
    , shapeFrame :: Text.Text
    , shapeReplicas :: Natural
    , shapeCpu :: Natural
    , shapeMemory :: Integer
    , shapeStorage :: Integer
    }
    deriving (Eq, Show)

workloadShape :: Workload scope planId -> WorkloadShape
workloadShape workload =
    WorkloadShape
        (Text.pack (workloadName workload))
        (Text.pack (workloadFrame workload))
        (workloadReplicas workload)
        (workloadCpuPerReplica workload)
        (workloadMemoryPerReplica workload)
        (workloadStoragePerReplica workload)

-- | The declaration key and digest of one workload set, from plain shapes.
workloadSetIdentity :: [WorkloadShape] -> (Text.Text, Text.Text)
workloadSetIdentity shapes =
    ( "workload-set:" <> canonicalDigest ("workload-key" : concatMap identityFields shapes)
    , canonicalDigest ("workloads" : concatMap shapeFields shapes)
    )
  where
    identityFields shape = [shapeName shape, shapeFrame shape]
    shapeFields shape =
        [ shapeName shape
        , shapeFrame shape
        , Text.pack (show (shapeReplicas shape))
        , Text.pack (show (shapeCpu shape))
        , Text.pack (show (shapeMemory shape))
        , Text.pack (show (shapeStorage shape))
        ]

-- | Whether the shapes' summed quantities fit one budget, naming the first dimension that does not.
workloadShapesFit :: ResourceBudget -> [WorkloadShape] -> Either BudgetError ()
workloadShapesFit budget shapes = do
    fits "cpu" totalCpu (toInteger (budgetCpu budget))
    fits "memory" totalMemory (budgetMemoryBytes budget)
    fits "storage" totalStorage (budgetStorageBytes budget)
  where
    totalCpu = sum [toInteger (shapeReplicas shape) * toInteger (shapeCpu shape) | shape <- shapes]
    totalMemory = sum [toInteger (shapeReplicas shape) * shapeMemory shape | shape <- shapes]
    totalStorage = sum [toInteger (shapeReplicas shape) * shapeStorage shape | shape <- shapes]
    fits dimension wanted allowed
        | wanted <= allowed = Right ()
        | otherwise = Left (WorkloadOverflow dimension wanted allowed)

{- | The digest of one partition from its overhead and its requested slices
(planned resource key, frame, budget).
-}
budgetPartitionIdentity :: ProviderOverhead -> [(Text.Text, Text.Text, ResourceBudget)] -> Text.Text
budgetPartitionIdentity overhead requests =
    canonicalDigest ("partition" : overheadFields overhead <> concatMap requestFields requests)
  where
    -- A kept overhead encodes as its three decimal quantities and no overhead as one non-numeric
    -- field, so the two encodings cannot collide.
    overheadFields (KeptByProvider budget) = budgetFields budget
    overheadFields KeptByNoProvider = ["overhead:none"]
    requestFields (key, frame, budget) = key : frame : budgetFields budget

{- | The key and digest a chart declaration carries for one workload set and one
partition digest: the digest 'HostBootstrap.Cluster.Workload.Binding' compares.
-}
chartDeclarationIdentity :: [WorkloadShape] -> Text.Text -> (Text.Text, Text.Text)
chartDeclarationIdentity shapes partitionDigest =
    ( key
    , canonicalDigest ["workload-partition", digest, partitionDigest]
    )
  where
    (key, digest) = workloadSetIdentity shapes

data PlannedWorkloadSet scope planId workloadSetId
    = PlannedWorkloadSet (NonEmpty (Workload scope planId)) Text.Text Text.Text

type role PlannedWorkloadSet nominal nominal nominal

withPlannedWorkloadSet ::
    ProjectPlan scope specDigest planId configId cfg ->
    [Workload scope planId] ->
    (forall workloadSetId. PlannedWorkloadSet scope planId workloadSetId -> result) ->
    Either BudgetError result
withPlannedWorkloadSet plan workloads consume =
    case NonEmpty.nonEmpty workloads of
        Nothing -> Left EmptyWorkloadSet
        Just nonEmpty -> do
            mapM_ validateFrame (NonEmpty.toList nonEmpty)
            Right (consumeWorkloadSet consume nonEmpty)
  where
    derivedTopology = topology plan
    validateFrame workload
        | topologyContainsFrame derivedTopology (Text.pack (workloadFrame workload)) = Right ()
        | otherwise =
            Left
                ( InvalidWorkload
                    ( workloadName workload
                        ++ ": frame "
                        ++ workloadFrame workload
                        ++ " is not part of the admitted plan topology"
                    )
                )

consumeWorkloadSet ::
    (forall workloadSetId. PlannedWorkloadSet scope planId workloadSetId -> result) ->
    NonEmpty (Workload scope planId) ->
    result
consumeWorkloadSet consume nonEmpty =
    consume (PlannedWorkloadSet nonEmpty key digest)
  where
    (key, digest) = workloadSetIdentity (map workloadShape (NonEmpty.toList nonEmpty))

{- | The execution-bound counterpart of 'withPlannedWorkloadSet'. Every
'Workload' is built from a planned resource of the execution's own plan
(nominal indices), so its frame is already one of that plan's frames and no
topology is needed here.
-}
withExecutionPlannedWorkloadSet ::
    StepExecution scope planId ->
    [Workload scope planId] ->
    (forall workloadSetId. PlannedWorkloadSet scope planId workloadSetId -> result) ->
    Either BudgetError result
withExecutionPlannedWorkloadSet _execution workloads consume =
    case NonEmpty.nonEmpty workloads of
        Nothing -> Left EmptyWorkloadSet
        Just nonEmpty -> Right (consumeWorkloadSet consume nonEmpty)

plannedWorkloadSetDeclarationKey :: PlannedWorkloadSet scope planId workloadSetId -> Text.Text
plannedWorkloadSetDeclarationKey (PlannedWorkloadSet _ key _) = key

plannedWorkloadSetDigest :: PlannedWorkloadSet scope planId workloadSetId -> Text.Text
plannedWorkloadSetDigest (PlannedWorkloadSet _ _ digest) = digest

data VerifiedWorkloadFit scope planId budgetId provider capabilityId wallSpecId workloadSetId
    = VerifiedWorkloadFit

type role VerifiedWorkloadFit nominal nominal nominal nominal nominal nominal nominal

verifyPlannedWorkloadFit ::
    EffectiveBudget scope planId budgetId provider capabilityId wallSpecId ->
    PlannedWorkloadSet scope planId workloadSetId ->
    Either
        BudgetError
        (VerifiedWorkloadFit scope planId budgetId provider capabilityId wallSpecId workloadSetId)
verifyPlannedWorkloadFit (EffectiveBudget budget) (PlannedWorkloadSet workloads _ _) =
    workloadShapesFit budget (map workloadShape (NonEmpty.toList workloads)) >> pure VerifiedWorkloadFit

data SliceRequest scope planId where
    SliceRequest ::
        PlannedResource scope planId resourceId resource frame ->
        ResourceBudget ->
        SliceRequest scope planId

type role SliceRequest nominal nominal

mkSliceRequest ::
    PlannedResource scope planId resourceId resource frame ->
    ResourceBudget ->
    ResourceBudget ->
    Either BudgetError (SliceRequest scope planId)
mkSliceRequest resource budget requiredMinimum =
    checkSliceBudget name frame budget requiredMinimum >> Right (SliceRequest resource budget)
  where
    name = Text.unpack (plannedResourceKey resource)
    frame = Text.unpack (plannedResourceFrame resource)

-- | The one validity rule for a requested slice against its provider minimum.
checkSliceBudget :: String -> String -> ResourceBudget -> ResourceBudget -> Either BudgetError ()
checkSliceBudget name frame budget requiredMinimum
    | null name = Left (InvalidSlice "slice name must not be empty")
    | null frame = Left (InvalidSlice (name ++ ": frame must not be empty"))
    | budgetCpu budget < budgetCpu requiredMinimum =
        Left (InvalidSlice (name ++ ": CPU is below the provider minimum"))
    | budgetMemoryBytes budget < budgetMemoryBytes requiredMinimum =
        Left (InvalidSlice (name ++ ": memory is below the provider minimum"))
    | budgetStorageBytes budget < budgetStorageBytes requiredMinimum =
        Left (InvalidSlice (name ++ ": storage is below the provider minimum"))
    | otherwise = Right ()

requestedBudget :: SliceRequest scope planId -> ResourceBudget
requestedBudget (SliceRequest _resource budget) = budget

data BudgetPartition scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId
    = BudgetPartition Text.Text

type role BudgetPartition nominal nominal nominal nominal nominal nominal nominal nominal

data ResourceSlice scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId frame resourceId where
    ResourceSlice ::
        PlannedResource scope planId resourceId resource frame ->
        ResourceBudget ->
        ResourceSlice scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId frame resourceId

type role ResourceSlice nominal nominal nominal nominal nominal nominal nominal nominal nominal nominal

data SomeResourceSlice scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId where
    SomeResourceSlice ::
        ResourceSlice scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId frame resourceId ->
        SomeResourceSlice scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId

type role SomeResourceSlice nominal nominal nominal nominal nominal nominal nominal nominal

withBudgetPartition ::
    EffectiveBudget scope planId budgetId provider capabilityId wallSpecId ->
    VerifiedWorkloadFit scope planId budgetId provider capabilityId wallSpecId workloadSetId ->
    ResourceBudget ->
    NonEmpty (SliceRequest scope planId) ->
    ( forall partitionId.
      BudgetPartition scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId ->
      [SomeResourceSlice scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId] ->
      result
    ) ->
    Either BudgetError result
withBudgetPartition effective fit overhead =
    withBudgetPartitionKeeping effective fit (KeptByProvider overhead)

{- | The partition kernel over a declared 'ProviderOverhead'. 'withBudgetPartition'
is this kernel with an overhead that is always a positive 'ResourceBudget'; the
no-overhead case is reachable only through 'withExecutionClusterBudget', which
first checks the provider backend admits it.
-}
withBudgetPartitionKeeping ::
    EffectiveBudget scope planId budgetId provider capabilityId wallSpecId ->
    VerifiedWorkloadFit scope planId budgetId provider capabilityId wallSpecId workloadSetId ->
    ProviderOverhead ->
    NonEmpty (SliceRequest scope planId) ->
    ( forall partitionId.
      BudgetPartition scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId ->
      [SomeResourceSlice scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId] ->
      result
    ) ->
    Either BudgetError result
withBudgetPartitionKeeping (EffectiveBudget effective) VerifiedWorkloadFit overhead requests consume = do
    check "cpu" totalCpu (toInteger (budgetCpu effective))
    check "memory" totalMemory (budgetMemoryBytes effective)
    check "storage" totalStorage (budgetStorageBytes effective)
    pure
        ( consume
            (BudgetPartition (budgetPartitionIdentity overhead (map requestIdentity (NonEmpty.toList requests))))
            [ SomeResourceSlice
                ( ResourceSlice
                    resource
                    budget
                )
            | SliceRequest resource budget <- NonEmpty.toList requests
            ]
        )
  where
    budgets = fmap requestedBudget (NonEmpty.toList requests)
    (keptCpu, keptMemory, keptStorage) = providerOverheadQuantities overhead
    totalCpu = keptCpu + sum (fmap (toInteger . budgetCpu) budgets)
    totalMemory = keptMemory + sum (fmap budgetMemoryBytes budgets)
    totalStorage = keptStorage + sum (fmap budgetStorageBytes budgets)
    check dimension wanted allowed
        | wanted <= allowed = Right ()
        | otherwise = Left (PartitionOverflow dimension wanted allowed)
    requestIdentity (SliceRequest resource budget) =
        (plannedResourceKey resource, plannedResourceFrame resource, budget)

budgetPartitionDigest :: BudgetPartition scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId -> Text.Text
budgetPartitionDigest (BudgetPartition digest) = digest

workloadPartitionDigest ::
    PlannedWorkloadSet scope planId workloadSetId ->
    BudgetPartition scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId ->
    Text.Text
workloadPartitionDigest workloads partition =
    canonicalDigest ["workload-partition", plannedWorkloadSetDigest workloads, budgetPartitionDigest partition]

budgetFields :: ResourceBudget -> [Text.Text]
budgetFields budget =
    [ Text.pack (show (budgetCpu budget))
    , Text.pack (show (budgetMemoryBytes budget))
    , Text.pack (show (budgetStorageBytes budget))
    ]

canonicalDigest :: [Text.Text] -> Text.Text
canonicalDigest fields =
    Text.pack (show (Hash.hash (TextEncoding.encodeUtf8 framed) :: Hash.Digest Hash.SHA256))
  where
    framed = Text.concat [Text.pack (show (Text.length field)) <> ":" <> field | field <- fields]

forResourceSlices ::
    [SomeResourceSlice scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId] ->
    ( forall frame resourceId.
      ResourceSlice scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId frame resourceId ->
      result
    ) ->
    [result]
forResourceSlices slices consume =
    [consume slice | SomeResourceSlice slice <- slices]

{- | Select the one partition slice minted for an exact planned resource.

The returned slice carries the resource's actual @frame@ and @resourceId@
indices, so a final consumer can require that exact resource rather than
accepting an existential slice and re-attaching identity from text.  Missing
and duplicate projections fail closed.
-}
withResourceSliceFor ::
    PlannedResource scope planId resourceId resource frame ->
    [SomeResourceSlice scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId] ->
    ( ResourceSlice
        scope
        planId
        budgetId
        provider
        capabilityId
        wallSpecId
        workloadSetId
        partitionId
        frame
        resourceId ->
      result
    ) ->
    Either BudgetError result
withResourceSliceFor planned slices consume =
    case [ budget
         | SomeResourceSlice (ResourceSlice resource budget) <- slices
         , plannedResourceKey resource == plannedResourceKey planned
         , plannedResourceFrame resource == plannedResourceFrame planned
         ] of
        [] -> Left (InvalidSlice (name ++ ": the budget partition has no slice for this planned resource"))
        [budget] -> Right (consume (ResourceSlice planned budget))
        _ -> Left (InvalidSlice (name ++ ": the budget partition contains duplicate slices for this planned resource"))
  where
    name = Text.unpack (plannedResourceKey planned)

-- | One workload's per-replica quantities, attributed to a cluster resource.
data WorkloadQuantity = WorkloadQuantity
    { quantityReplicas :: Natural
    , quantityCpu :: Natural
    , quantityMemoryBytes :: Integer
    , quantityStorageBytes :: Integer
    }
    deriving (Eq, Show)

{- | What the provider keeps back from the effective budget before the cluster
takes its slice. It is either a positive 'ResourceBudget' ('providerKeepsBack';
a zero quantity is unrepresentable there) or the explicitly declared absence of
an overhead ('providerKeepsNothing'), which the chain admits only for a provider
whose backend has no guest operating system of its own (see
'backendKeepsNoGuestOverhead'). The constructors are private, so an overhead is
never an unchecked zero and never a flag.
-}
data ProviderOverhead
    = KeptByProvider ResourceBudget
    | KeptByNoProvider
    deriving (Eq, Show)

-- | A provider that keeps this positive budget back for its guest.
providerKeepsBack :: ResourceBudget -> ProviderOverhead
providerKeepsBack = KeptByProvider

-- | A provider with no guest to keep anything back; refused for any backend that has one.
providerKeepsNothing :: ProviderOverhead
providerKeepsNothing = KeptByNoProvider

providerOverheadQuantities :: ProviderOverhead -> (Integer, Integer, Integer)
providerOverheadQuantities (KeptByProvider budget) =
    (toInteger (budgetCpu budget), budgetMemoryBytes budget, budgetStorageBytes budget)
providerOverheadQuantities KeptByNoProvider = (0, 0, 0)

{- | Whether a backend runs the cluster's nodes directly on a host daemon, with
no VM guest to keep resources back. Every constructor answers for itself, so
adding a backend is a compile error here.
-}
backendKeepsNoGuestOverhead :: ProviderBackend -> Bool
backendKeepsNoGuestOverhead backend =
    case backend of
        ColimaBackend -> False
        LimaBackend -> False
        IncusBackend -> False
        Wsl2Backend -> False
        DockerNodeBackend -> True
        BareLinuxBackend -> True

-- | The refusal for an overhead the backend cannot honestly omit.
admitProviderOverhead :: ProviderBackend -> ProviderOverhead -> Either BudgetError ()
admitProviderOverhead backend KeptByNoProvider
    | backendKeepsNoGuestOverhead backend = Right ()
    | otherwise = Left (InvalidBudget (show backend ++ " runs a guest that keeps an overhead back; a zero overhead is not admitted"))
admitProviderOverhead _ (KeptByProvider _) = Right ()

{- | What a project declares about the one cluster it deploys: the overhead
its provider keeps back, the provider minimum its slice must meet, and the
workloads the cluster hosts. The cluster's own slice is what the admitted
effective budget leaves after the overhead, so nothing here restates a quantity
the plan already holds.
-}
data ClusterBudgetShape = ClusterBudgetShape
    { clusterOverhead :: ProviderOverhead
    , clusterMinimum :: ResourceBudget
    , clusterWorkloads :: [WorkloadQuantity]
    }
    deriving (Eq, Show)

-- | The plan-free result of 'clusterBudgetPlan'.
data ClusterBudgetPlan = ClusterBudgetPlan ResourceBudget Text.Text Text.Text
    deriving (Eq, Show)

-- | The cluster's share of the effective budget.
clusterBudgetPlanSlice :: ClusterBudgetPlan -> ResourceBudget
clusterBudgetPlanSlice (ClusterBudgetPlan slice _ _) = slice

-- | The workload-set key a chart declaration for this cluster must carry.
clusterBudgetPlanWorkloadKey :: ClusterBudgetPlan -> Text.Text
clusterBudgetPlanWorkloadKey (ClusterBudgetPlan _ key _) = key

-- | The workload-partition digest a chart declaration for this cluster must carry.
clusterBudgetPlanWorkloadDigest :: ClusterBudgetPlan -> Text.Text
clusterBudgetPlanWorkloadDigest (ClusterBudgetPlan _ _ digest) = digest

{- | The pure derivation of one cluster's partition: validate the workloads,
verify they fit the effective budget, take the slice the overhead leaves, and
check it against the provider minimum. The cluster is named by its planned
resource's key and frame as plain text, so a declaration authored before a plan
exists and 'withExecutionClusterBudget' (which runs this same function) agree by
construction.
-}
clusterBudgetPlan ::
    ResourceBudget ->
    ClusterBudgetShape ->
    Text.Text ->
    Text.Text ->
    Either BudgetError ClusterBudgetPlan
clusterBudgetPlan effective shape clusterKey clusterFrame = do
    shapes <- traverse toShape (clusterWorkloads shape)
    case shapes of
        [] -> Left EmptyWorkloadSet
        _ -> workloadShapesFit effective shapes
    let overhead = clusterOverhead shape
        (keptCpu, keptMemory, keptStorage) = providerOverheadQuantities overhead
    cpu <- remainder "cpu" (toInteger (budgetCpu effective)) keptCpu
    memory <- remainder "memory" (budgetMemoryBytes effective) keptMemory
    storage <- remainder "storage" (budgetStorageBytes effective) keptStorage
    slice <- either (Left . InvalidQuantity) Right (Cordon.mkResourceBudget (fromInteger cpu) memory storage)
    checkSliceBudget (Text.unpack clusterKey) (Text.unpack clusterFrame) slice (clusterMinimum shape)
    let (key, digest) = chartDeclarationIdentity shapes (budgetPartitionIdentity overhead [(clusterKey, clusterFrame, slice)])
    pure (ClusterBudgetPlan slice key digest)
  where
    toShape (WorkloadQuantity replicas cores memoryBytes storageBytes) =
        checkWorkloadQuantities (Text.unpack clusterKey) (Text.unpack clusterFrame) replicas cores memoryBytes storageBytes
            >> Right (WorkloadShape clusterKey clusterFrame replicas cores memoryBytes storageBytes)
    remainder dimension total kept
        | kept < total = Right (total - kept)
        | otherwise = Left (PartitionOverflow dimension kept total)

{- | Derive the executing cluster's whole budget chain from its execution: the
validated budget the execution's admitted plan retained, the provider's
admission, the verified workload set, the partition, and the cluster's own
slice. Nothing is chosen by the caller beyond the declared 'ClusterBudgetShape'
and the two planned resources, whose indices are the execution's. A workload
set that does not fit, or a slice that is missing or duplicated, refuses before
the continuation runs.
-}
withExecutionClusterBudget ::
    StepExecution scope planId ->
    PlannedResource scope planId providerId ProviderResource providerFrame ->
    ProviderKey provider ->
    PlannedResource scope planId clusterId ClusterResource clusterFrame ->
    ClusterBudgetShape ->
    ( forall budgetId capabilityId wallSpecId workloadSetId partitionId.
      PlannedWorkloadSet scope planId workloadSetId ->
      BudgetPartition scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId ->
      ResourceSlice scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId clusterFrame clusterId ->
      result
    ) ->
    Either BudgetError result
withExecutionClusterBudget execution providerResource providerKey cluster shape consume = do
    admitProviderOverhead (providerBackend providerKey) (clusterOverhead shape)
    join $
        withExecutionValidatedBudget execution $ \validated ->
            withExecutionProviderBudgetCapability execution providerResource providerKey $ \capability ->
                join $
                    admitProviderBudget validated capability $ \_wall effective -> do
                        planned <-
                            clusterBudgetPlan
                                (effectiveBudgetValue effective)
                                shape
                                (plannedResourceKey cluster)
                                (plannedResourceFrame cluster)
                        workloads <-
                            traverse
                                (\(WorkloadQuantity replicas cores memoryBytes storageBytes) -> mkWorkload cluster replicas cores memoryBytes storageBytes)
                                (clusterWorkloads shape)
                        request <- mkSliceRequest cluster (clusterBudgetPlanSlice planned) (clusterMinimum shape)
                        join $
                            withExecutionPlannedWorkloadSet execution workloads $ \workloadSet -> do
                                fit <- verifyPlannedWorkloadFit effective workloadSet
                                join $
                                    withBudgetPartitionKeeping effective fit (clusterOverhead shape) (request :| []) $ \partition slices ->
                                        withResourceSliceFor cluster slices (consume workloadSet partition)

resourceSliceName ::
    ResourceSlice scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId frame resourceId ->
    String
resourceSliceName (ResourceSlice resource _) =
    Text.unpack (plannedResourceKey resource)

resourceSliceFrame ::
    ResourceSlice scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId frame resourceId ->
    String
resourceSliceFrame (ResourceSlice resource _) =
    Text.unpack (plannedResourceFrame resource)

resourceSliceBudget ::
    ResourceSlice scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId frame resourceId ->
    ResourceBudget
resourceSliceBudget (ResourceSlice _resource budget) = budget

{- | Mint the pre-call reservation only from the exact plan/provider operation's
durable prepare gate.  The descriptive budget algebra alone cannot produce
authority to enter a backend.

The reservation binds a wall call to one plan, provider operation, journal gate,
and wall spec.  It names no workload partition: a provider node precedes its
cluster and cannot construct one, and the wall spec already retains the budget.
-}
withProviderWallReservation ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedResource scope planId providerResourceId ProviderResource providerFrame ->
    ProviderWallSpec scope planId budgetId provider capabilityId wallSpecId ->
    PreparedGate ->
    ( forall reservationId fence.
      ProviderWallReservation scope planId budgetId provider capabilityId wallSpecId reservationId fence ->
      result
    ) ->
    Either BudgetError result
withProviderWallReservation plan =
    reserveProviderWall (stablePlanSnapshotDigest (renderSnapshot plan))

{- | The same reservation for a running step, from the plan digest its execution
already carries.  The provider resource must be the executing node's own.
-}
withStepProviderWallReservation ::
    StepExecution scope planId ->
    PlannedResource scope planId providerResourceId ProviderResource providerFrame ->
    ProviderWallSpec scope planId budgetId provider capabilityId wallSpecId ->
    PreparedGate ->
    ( forall reservationId fence.
      ProviderWallReservation scope planId budgetId provider capabilityId wallSpecId reservationId fence ->
      result
    ) ->
    Either BudgetError result
withStepProviderWallReservation execution providerResource wall gate consume
    | plannedResourceKey providerResource /= stepExecutionOperationKey execution =
        Left (InvalidWallReservation "the provider resource is not the executing node's own operation")
    | otherwise = reserveProviderWall (stepExecutionPlanDigest execution) providerResource wall gate consume

reserveProviderWall ::
    Text.Text ->
    PlannedResource scope planId providerResourceId ProviderResource providerFrame ->
    ProviderWallSpec scope planId budgetId provider capabilityId wallSpecId ->
    PreparedGate ->
    ( forall reservationId fence.
      ProviderWallReservation scope planId budgetId provider capabilityId wallSpecId reservationId fence ->
      result
    ) ->
    Either BudgetError result
reserveProviderWall planDigest providerResource _wall gate consume
    | plannedResourcePlanDigest providerResource /= planDigest =
        invalid "the provider resource does not retain this project's stable plan digest"
    | preparedGatePlan gate /= planDigest =
        invalid "the prepare gate belongs to another project plan"
    | preparedGateOperation gate /= operationKey =
        invalid "the prepare gate belongs to another provider operation"
    | Text.null (preparedGateSession gate) =
        invalid "the prepare gate session must be non-empty"
    | preparedGateFence gate == 0 =
        invalid "the prepare gate fence must be positive"
    | preparedGateAttempt gate == 0 =
        invalid "the prepare gate attempt must be positive"
    | preparedGateJournalVersion gate == 0 =
        invalid "the prepare gate journal version must be positive"
    | otherwise =
        Right
            ( consume
                ( ProviderWallReservation
                    planDigest
                    operationKey
                    (preparedGateSession gate)
                    (preparedGateFence gate)
                    (preparedGateAttempt gate)
                    (preparedGateJournalVersion gate)
                )
            )
  where
    operationKey = plannedResourceKey providerResource
    invalid = Left . InvalidWallReservation

prepareProviderWallCall ::
    String ->
    ProviderWallSpec scope planId budgetId provider capabilityId wallSpecId ->
    ProviderWallReservation scope planId budgetId provider capabilityId wallSpecId reservationId fence ->
    Either
        BudgetError
        (PreparedProviderWallCall scope planId budgetId provider capabilityId wallSpecId reservationId fence)
prepareProviderWallCall
    name
    wall@(ProviderWallSpec providerKey _)
    (ProviderWallReservation plan operation session fenceValue attemptValue journalVersion) = do
        args <- providerWallArgs name wall
        pure
            ( PreparedProviderWallCall
                providerKey
                args
                plan
                operation
                session
                fenceValue
                attemptValue
                journalVersion
            )

{- | Prepare a provider call only after joining the complete plan-owned budget
package at the final consumer boundary.

The phantom indices already reject a resource, topology, budget, workload-fit,
partition, or reservation from another admitted plan.  The term checks below
also defend the internal boundary: the supplied topology must be the exact
projection retained by the plan, the provider frame must belong to it, the
capability must have been minted for the supplied provider resource, and the
wall must retain the validated budget byte-for-byte. The reservation must retain
this plan digest and this provider operation key from its journal gate.
-}
preparePlanOwnedProviderWallCall ::
    ProjectPlan scope specDigest planId configId cfg ->
    PlannedResource scope planId providerResourceId ProviderResource providerFrame ->
    DerivedTopology scope planId ->
    ValidatedBudget scope planId budgetId ->
    ProviderBudgetCapability scope planId provider capabilityId ->
    ProviderWallSpec scope planId budgetId provider capabilityId wallSpecId ->
    VerifiedWorkloadFit scope planId budgetId provider capabilityId wallSpecId workloadSetId ->
    BudgetPartition scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId ->
    ProviderWallReservation scope planId budgetId provider capabilityId wallSpecId reservationId fence ->
    String ->
    Either
        BudgetError
        (PreparedProviderWallCall scope planId budgetId provider capabilityId wallSpecId reservationId fence)
preparePlanOwnedProviderWallCall
    plan
    providerResource
    suppliedTopology
    (ValidatedBudget validated)
    (ProviderBudgetCapability capabilityResource _providerKey)
    wall@(ProviderWallSpec _wallProviderKey wallBudget)
    VerifiedWorkloadFit
    (BudgetPartition _)
    reservation@(ProviderWallReservation reservedPlan reservedOperation _session _fenceValue _attempt _journalVersion)
    name = do
        requirePackage
            "the reservation was journaled under another project plan"
            (reservedPlan == stablePlanSnapshotDigest (renderSnapshot plan))
        requirePackage
            "the reservation was journaled for another provider operation"
            (reservedOperation == plannedResourceKey providerResource)
        requirePackage
            "the supplied topology is not the exact topology projected by the project plan"
            (sameTopology suppliedTopology (topology plan))
        requirePackage
            "the provider resource frame is outside the supplied plan topology"
            (topologyContainsFrame suppliedTopology (plannedResourceFrame providerResource))
        requirePackage
            "the provider capability was minted for another provider resource"
            (sameResource providerResource capabilityResource)
        requirePackage
            "the provider wall does not retain the exact validated budget"
            (validated == wallBudget)
        prepareProviderWallCall name wall reservation
      where
        sameTopology left right =
            topologyFrameOrder left == topologyFrameOrder right
                && topologyParentEdges left == topologyParentEdges right
                && topologyDescentEdges left == topologyDescentEdges right
        sameResource left right =
            plannedResourceKey left == plannedResourceKey right
                && plannedResourceFrame left == plannedResourceFrame right
        requirePackage detail condition
            | condition = Right ()
            | otherwise = Left (InvalidProviderPackage detail)

providerWallCallArgs ::
    PreparedProviderWallCall scope planId budgetId provider capabilityId wallSpecId reservationId fence ->
    [String]
providerWallCallArgs (PreparedProviderWallCall _ args _ _ _ _ _ _) = args

{- | The descriptive durable fence retained by the exact reservation that
prepared this call.  It identifies the ownership record namespace but does
not itself grant mutation or settlement authority.
-}
providerWallCallFence ::
    PreparedProviderWallCall scope planId budgetId provider capabilityId wallSpecId reservationId fence ->
    Word64
providerWallCallFence (PreparedProviderWallCall _ _ _ _ _ fenceValue _ _) = fenceValue

providerWallEpoch ::
    ProviderWallAuthority scope planId provider wallSpecId wallEpoch fence ->
    Word64
providerWallEpoch (ProviderWallAuthority epoch _) = epoch

providerWallFence ::
    ProviderWallAuthority scope planId provider wallSpecId wallEpoch fence ->
    Word64
providerWallFence (ProviderWallAuthority _ fenceValue) = fenceValue

data WslGlobalWallLease scope planId wallSpecId wallEpoch fence
    = WslGlobalWallLease Word64 Word64

type role WslGlobalWallLease nominal nominal nominal nominal nominal

data WallReceipt scope planId provider wallSpecId wallEpoch fence
    = WallReceipt String

type role WallReceipt nominal nominal nominal nominal nominal nominal

data LiveProviderWall scope planId provider wallSpecId wallEpoch fence where
    LiveProviderWall ::
        ProviderWallAuthority scope planId provider wallSpecId wallEpoch fence ->
        WallReceipt scope planId provider wallSpecId wallEpoch fence ->
        ChangeView ->
        LiveProviderWall scope planId provider wallSpecId wallEpoch fence
    LiveWslProviderWall ::
        ProviderWallAuthority scope planId Wsl2Provider wallSpecId wallEpoch fence ->
        WslGlobalWallLease scope planId wallSpecId wallEpoch fence ->
        WallReceipt scope planId Wsl2Provider wallSpecId wallEpoch fence ->
        ChangeView ->
        LiveProviderWall scope planId Wsl2Provider wallSpecId wallEpoch fence

type role LiveProviderWall nominal nominal nominal nominal nominal nominal

settleProviderWallCall ::
    PreparedProviderWallCall scope planId budgetId provider capabilityId wallSpecId reservationId fence ->
    ProviderWallSettlementPermit
        scope
        planId
        providerResourceId
        budgetId
        provider
        capabilityId
        wallSpecId
        reservationId
        fence
        operationKey
        callDigest
        attempt
        journalVersion ->
    ( forall wallEpoch.
      LiveProviderWall scope planId provider wallSpecId wallEpoch fence ->
      result
    ) ->
    Either ReconcileError result
settleProviderWallCall prepared permit consume =
    withProviderWallSettlementPermit permit $ \authorized observation ->
        if samePreparedProviderWallCall prepared authorized
            then settleAuthorized prepared observation
            else
                Left
                    ( Conflict
                        ( ConflictDetail
                            "settle provider wall"
                            "the exact journal reservation and provider call enclosed by the backend permit"
                            "a different prepared provider call"
                            "settle only the call whose closed backend result produced this permit"
                        )
                    )
  where
    settleAuthorized
        (PreparedProviderWallCall providerKey _ _ _ _ fenceValue _ _)
        observation =
            case observation of
                SettledApplied epoch -> successful providerKey fenceValue epoch (Changed Created) "applied"
                SettledAlreadyExact epoch -> successful providerKey fenceValue epoch Unchanged "unchanged"
                SettledMigrated epoch receipt -> successful providerKey fenceValue epoch (Changed Repaired) receipt
    successful providerKey fenceValue epoch change receipt =
        let authority = ProviderWallAuthority epoch fenceValue
            wallReceipt = WallReceipt receipt
            ordinary = Right (consume (LiveProviderWall authority wallReceipt change))
         in case providerKey of
                Wsl2ProviderKey ->
                    Right
                        ( consume
                            (LiveWslProviderWall authority (WslGlobalWallLease epoch fenceValue) wallReceipt change)
                        )
                ColimaProviderKey -> ordinary
                LimaProviderKey -> ordinary
                IncusProviderKey -> ordinary
                DockerNodeProviderKey -> ordinary
                BareLinuxProviderKey -> ordinary

withLiveProviderWall ::
    LiveProviderWall scope planId provider wallSpecId wallEpoch fence ->
    ( ProviderWallAuthority scope planId provider wallSpecId wallEpoch fence ->
      ChangeView ->
      result
    ) ->
    ( ProviderWallAuthority scope planId Wsl2Provider wallSpecId wallEpoch fence ->
      WslGlobalWallLease scope planId wallSpecId wallEpoch fence ->
      ChangeView ->
      result
    ) ->
    result
withLiveProviderWall live ordinary wsl =
    case live of
        LiveProviderWall authority _receipt change ->
            ordinary authority change
        LiveWslProviderWall authority lease _receipt change ->
            wsl authority lease change

-- The storage wall ------------------------------------------------------------

-- | Resolve the canonical storage decision at each provider's actual boundary.
backendStorageCordon :: ProviderBackend -> Cordon.StorageCordonResult
backendStorageCordon backend =
    Cordon.storageCordonPolicy $ case backend of
        ColimaBackend -> Cordon.ColimaVmStorage
        LimaBackend -> Cordon.LimaVmStorage
        IncusBackend -> Cordon.IncusVmStorage
        Wsl2Backend -> Cordon.Wsl2DistroStorage
        DockerNodeBackend -> Cordon.DockerNodeStorage
        BareLinuxBackend -> Cordon.BareLinuxStorage

{- | Prepare the storage-wall call from already-validated budget inputs: the
admitted wall spec, the proved partition, and the journaled reservation. A
provider that cannot enforce the ceiling returns a typed 'Unsupported' rather
than a silent success — the whole point of this operation is that "we did not
apply your storage ceiling" is never indistinguishable from "applied".
-}
prepareStorageWallCall ::
    String ->
    ProviderWallSpec scope planId budgetId provider capabilityId wallSpecId ->
    BudgetPartition scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId ->
    ProviderWallReservation scope planId budgetId provider capabilityId wallSpecId reservationId fence ->
    Either
        ReconcileError
        (PreparedStorageWallCall scope planId budgetId provider capabilityId wallSpecId reservationId fence)
prepareStorageWallCall
    name
    (ProviderWallSpec providerKey budget)
    _partition
    reservation =
        case backendStorageCordon backend of
            Cordon.StorageCordonUnsupported reason ->
                unsupportedStorageWall backend reason
            Cordon.StorageCordonSupported mechanism ->
                case storageWallMechanismArgs name budget mechanism of
                    Left reason ->
                        Left
                            ( Failure
                                ( FailureDetail
                                    "apply storage wall"
                                    (Text.pack reason)
                                    DoNotRetry
                                )
                            )
                    Right args ->
                        exactStorageWall
                            mechanism
                            args
                            storageBytes
                            reservation
      where
        backend = providerBackend providerKey
        storageBytes = budgetStorageBytes budget

{- | Render the mechanism selected by the canonical policy, with no second
provider-to-mechanism decision.
-}
storageWallMechanismArgs :: String -> ResourceBudget -> Cordon.StorageCordonMechanism -> Either String [String]
storageWallMechanismArgs name budget mechanism =
    case mechanism of
        Cordon.ColimaDiskFlag -> Cordon.colimaSizingArgsForBudget name budget
        Cordon.LimaDiskFlag -> do
            rendered <- Cordon.limaSizingArgsForBudget budget
            case rendered of
                ["--cpus", _, "--memory", _, "--disk", storage] -> Right ["--disk", storage]
                _ -> Left "the Lima sizing renderer returned an unexpected storage token"
        Cordon.IncusRootDiskLimit -> do
            rendered <- Cordon.incusSizingArgsForBudget budget
            case rendered of
                [_, _, storage] | take 10 storage == "root,size=" -> Right ["-d", storage]
                _ -> Left "the Incus sizing renderer returned an unexpected storage token"
        Cordon.Wsl2VhdSize -> do
            storage <- Cordon.wsl2VhdSizeArgForBudget budget
            Right ["--vhd-size", storage]

storageGibibyte :: Integer
storageGibibyte = 1024 ^ (3 :: Integer)

{- | A supported mechanism still refuses a ceiling it cannot represent exactly,
because rounding a hard ceiling upward is the failure § O forbids.
-}
exactStorageWall ::
    Cordon.StorageCordonMechanism ->
    [String] ->
    Integer ->
    ProviderWallReservation scope planId budgetId provider capabilityId wallSpecId reservationId fence ->
    Either
        ReconcileError
        (PreparedStorageWallCall scope planId budgetId provider capabilityId wallSpecId reservationId fence)
exactStorageWall mechanism args storageBytes reservation
    | (storageBytes `div` storageGibibyte) * storageGibibyte /= storageBytes =
        Left
            ( Failure
                ( FailureDetail
                    "apply storage wall"
                    ( "the declared storage ceiling is not exactly representable in whole GiB: "
                        <> Text.pack (show storageBytes)
                    )
                    DoNotRetry
                )
            )
    | otherwise =
        Right (PreparedStorageWallCall mechanism args storageBytes reservation)

unsupportedStorageWall ::
    ProviderBackend ->
    Cordon.StorageCordonUnsupportedReason ->
    Either ReconcileError result
unsupportedStorageWall backend reason =
    Left
        ( Unsupported
            ( UnsupportedDetail
                "apply storage wall"
                (Text.pack (storageUnsupportedMessage backend reason))
            )
        )

storageUnsupportedMessage :: ProviderBackend -> Cordon.StorageCordonUnsupportedReason -> String
storageUnsupportedMessage backend reason =
    "the " <> show backend <> " backend cannot enforce a storage ceiling (" <> show reason <> ")"

storageWallCallArgs ::
    PreparedStorageWallCall scope planId budgetId provider capabilityId wallSpecId reservationId fence ->
    [String]
storageWallCallArgs (PreparedStorageWallCall _ args _ _) = args

storageWallCallMechanism ::
    PreparedStorageWallCall scope planId budgetId provider capabilityId wallSpecId reservationId fence ->
    Cordon.StorageCordonMechanism
storageWallCallMechanism (PreparedStorageWallCall mechanism _ _ _) = mechanism

-- | The exact declared ceiling in bytes the observation must reproduce.
storageWallCeilingBytes ::
    PreparedStorageWallCall scope planId budgetId provider capabilityId wallSpecId reservationId fence ->
    Integer
storageWallCeilingBytes (PreparedStorageWallCall _ _ ceiling_ _) = ceiling_

{- | Proof that the exact declared storage ceiling is in force, with the change
view that produced it.
-}
data AppliedStorageWall scope planId provider wallSpecId wallEpoch fence
    = AppliedStorageWall ChangeView

type role AppliedStorageWall nominal nominal nominal nominal nominal nominal

appliedStorageWallChange ::
    AppliedStorageWall scope planId provider wallSpecId wallEpoch fence ->
    ChangeView
appliedStorageWallChange (AppliedStorageWall change) = change

{- | Settle the storage-wall call. An observed ceiling that differs from the
declared one is a 'Conflict' even when the provider reported success: a
silently rounded hard ceiling is exactly the failure this operation exists to
make impossible (§ O).
-}
settleStorageWallCall ::
    PreparedStorageWallCall scope planId budgetId provider capabilityId wallSpecId reservationId fence ->
    ProviderWallAuthority scope planId provider wallSpecId wallEpoch fence ->
    StorageWallSettlementPermit scope planId budgetId provider capabilityId wallSpecId reservationId fence wallEpoch ->
    (AppliedStorageWall scope planId provider wallSpecId wallEpoch fence -> result) ->
    Either ReconcileError result
settleStorageWallCall prepared authority permit consume =
    withStorageWallSettlementPermit permit $ \authorized retained observation ->
        if not (samePreparedStorageWallCall prepared authorized)
            || providerWallEpoch authority /= providerWallEpoch retained
            || providerWallFence authority /= providerWallFence retained
            then Left (Conflict (ConflictDetail "storage-wall" "the exact prepared call and live wall" "a different call or wall" "settle only the authorized storage call"))
            else case observation of
                StorageWallApplied epoch observed -> settled epoch observed (Changed Created)
                StorageWallAlreadyExact epoch observed -> settled epoch observed Unchanged
                StorageWallRefused detail -> Left (Conflict detail)
                StorageWallFailed detail -> Left (Failure detail)
                StorageWallUncertain detail ->
                    Left (Failure (FailureDetail "apply storage wall" (Text.pack detail) ReprobeBeforeRetry))
  where
    declared = storageWallCeilingBytes prepared
    settled epoch observed change
        | epoch == 0 =
            Left
                ( Failure
                    (FailureDetail "apply storage wall" "wall epoch must be positive" DoNotRetry)
                )
        | epoch /= providerWallEpoch authority =
            Left (Conflict (ConflictDetail "storage-wall" "the live provider wall epoch" (Text.pack (show epoch)) "observe the exact live provider wall"))
        | observed /= declared =
            Left
                ( Conflict
                    ( ConflictDetail
                        "storage-wall"
                        (Text.pack (show declared) <> " bytes")
                        (Text.pack (show observed) <> " bytes")
                        "the provider did not apply the declared storage ceiling exactly; a rounded hard ceiling is never accepted"
                    )
                )
        | otherwise = Right (consume (AppliedStorageWall change))
