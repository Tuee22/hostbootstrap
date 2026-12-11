{-# LANGUAGE OverloadedStrings #-}

-- | Pure, canonical cluster configuration for the worked demo.
module HostBootstrapDemo.ClusterConfig (
    DemoScopeProjection,
    demoScopeProjection,
    demoOwnedScopeProjection,
    demoAuthoredScopeProjection,
    scopeClusterProfile,
    scopeExplicitGpu,
    scopeSourceRoot,
    scopeHostDurableRoot,
    scopeGuestAliasTarget,
    scopeInNodePath,
    requireHostDurableRoot,
    demoScopeCommitment,
    demoInNodeDurablePath,
    durableDockerHostPath,
    demoClusterBudgetShape,
    demoClusterBudgetPlan,
    demoClusterResourceKey,
    demoWebReplicaResources,
    demoDaemonLeafResources,
    demoProviderBackend,
    exactClusterNodeMappings,
    renderExactClusterConfig,
    verifyExactClusterConfig,
    withExactPlanOwnedClusterConfig,
) where

import Data.ByteString (ByteString)
import Data.Char (isControl, isSpace)
import Data.List (dropWhileEnd)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import HostBootstrap.Cluster.Backend (
    ExposureIntent,
    mkExposureIntent,
 )
import HostBootstrap.Cluster.Budget (
    ClusterBudgetPlan,
    ClusterBudgetShape (..),
    ProviderBackend (..),
    WorkloadQuantity (..),
    clusterBudgetPlan,
    clusterBudgetPlanSlice,
    providerKeepsBack,
 )
import HostBootstrap.Cluster.Cordon (budgetCpu, budgetFromResources, budgetMemoryBytes, budgetStorageBytes, mkResourceBudget, renderQuantityError)
import HostBootstrap.Cluster.Lifecycle (
    AcceleratorDaemonPlacement (HostResidentDaemon),
    ClusterDriver (KindDriver, NvkindDriver),
    ClusterProfile,
    PlanOwnedCluster,
    PlanOwnedClusterConfig,
    clusterProfileRunKey,
    ensureProfileDataPath,
    planOwnedClusterDriver,
    planOwnedClusterName,
    profileDataPath,
    withPlanOwnedClusterConfig,
 )
import qualified HostBootstrap.Context as Context
import HostBootstrap.Handoff (childConfigDigest)
import HostBootstrap.Substrate (Substrate)
import HostBootstrap.Substrate.Provider (ProviderKind (..), providerKindForSubstrate)
import HostBootstrapDemo.Config (
    DeployConfig (haReplicas),
    ProjectConfig (context, deploy, resources),
    Resources,
    canonicalDemoConfigProjection,
    clusterProfileOf,
    demoHostDurableRoot,
    envelopeOfResources,
    haReplicasNat,
    mkResources,
    renderProjectConfig,
 )
import Numeric.Natural (Natural)
import System.Directory (canonicalizePath)
import System.FilePath (equalFilePath)
import qualified System.FilePath.Posix as Posix

{- | Stable path interpreted by the Docker daemon when it creates Kind nodes.

The project container sees the same durable root at its own plan-derived path,
but that child-frame path is not meaningful to the sibling daemon.  Provider
lanes publish this alias to the exact shared root before cluster reconciliation.
-}
durableDockerHostPath :: FilePath
durableDockerHostPath = "/var/tmp/hostbootstrap-demo-data"

{- | The kind node's durable path, where the host durable root is bind-mounted and
where the web pods mount it again.

It is the one value the Kind @extraMounts@ @containerPath@, the chart's durable
@hostPath@ and mount values, the accelerator daemon's pod volumes, and the node
readback probes render from: every rendering reads 'scopeInNodePath', so changing
it changes all of them together.
-}
demoInNodeDurablePath :: FilePath
demoInNodeDurablePath = "/var/lib/hostbootstrap-demo-data"

{- | The cluster profile and every path a cluster consumer of one executing scope
uses, projected from the exact configuration its plan retained.

The constructor is private: 'demoScopeProjection' is the only way to obtain one,
and it refuses a configuration that does not re-render to the retained digest.
That digest covers the run profile, so a projection requested for a scope other
than the retained plan's refuses before any effect.
-}
data DemoScopeProjection = DemoScopeProjection
    { scopeClusterProfile :: ClusterProfile
    , scopeExplicitGpu :: Bool
    , scopeSourceRoot :: FilePath
    , scopeHostDurableRoot :: FilePath
    , scopeGuestAliasTarget :: FilePath
    , scopeInNodePath :: FilePath
    }
    deriving (Eq, Show)

-- | Project one executing scope from the configuration its retained plan names.
demoScopeProjection :: Text -> ProjectConfig scope -> Either String DemoScopeProjection
demoScopeProjection retainedDigest cfg = do
    (_resources, _replicas, _public, _accelerator, _targets, hostDurable) <-
        canonicalDemoConfigProjection retainedDigest cfg
    pure (projectedScope hostDurable cfg)

projectedScope :: FilePath -> ProjectConfig scope -> DemoScopeProjection
projectedScope hostDurable cfg =
    DemoScopeProjection
        { scopeClusterProfile = clusterProfileOf cfg
        , scopeExplicitGpu = Context.isExplicitLinuxGpuContainer (context cfg)
        , scopeSourceRoot = Text.unpack (Context.sourceRoot (context cfg))
        , scopeHostDurableRoot = hostDurable
        , scopeGuestAliasTarget = durableDockerHostPath
        , scopeInNodePath = demoInNodeDurablePath
        }

{- | The projection of the configuration a plan is being authored from, for the
code that declares plan nodes, probes, and reverse callbacks before any plan is
retained, so there is no retained digest to check against.

It is the one authoring-time constructor, total because the configuration it
reads is the one the plan will retain: when that plan is admitted, every
execution-time consumer takes the digest-checked 'demoScopeProjection' of the
same configuration, which refuses any other. A site that holds a step execution
must not use this; it reads 'demoScopeProjection' through the execution.
-}
demoAuthoredScopeProjection :: ProjectConfig scope -> DemoScopeProjection
demoAuthoredScopeProjection cfg = projectedScope (demoHostDurableRoot cfg) cfg

{- | The host durable root a host-frame consumer creates and shares, taken from the
project root its frame actually runs in and proven to be the one the plan's
configuration names.

The authority is the project root of the executing frame: the canonical root the
plan admits for a forward step (core resolves it from the configuration's own
source root), or the process working directory for a reverse callback, which holds
no root.  The projection's 'scopeHostDurableRoot' is the configuration's claim about
the same directory, spelled from a source root that may be relative or unresolved,
so it is never the path a filesystem effect uses.  The two are compared after
canonicalisation and a disagreement is a refusal before the directory is created,
so a frame run from a directory other than its configuration's project root cannot
create or share a durable root the plan does not describe.  On agreement the path is
exactly 'ensureProfileDataPath' of the given root, which is also what the plan's
share and provider descriptions are built from.
-}
requireHostDurableRoot :: DemoScopeProjection -> FilePath -> IO (Either String FilePath)
requireHostDurableRoot scope root = do
    let effectRoot = profileDataPath (scopeClusterProfile scope) root
    resolvedEffect <- canonicalizePath effectRoot
    resolvedClaim <- canonicalizePath (scopeHostDurableRoot scope)
    if equalFilePath resolvedEffect resolvedClaim
        then Right <$> ensureProfileDataPath (scopeClusterProfile scope) root
        else
            pure
                ( Left
                    ( "host durable root: the frame's project root names "
                        ++ resolvedEffect
                        ++ " but the plan's configuration names "
                        ++ resolvedClaim
                    )
                )

{- | The scope commitment a runtime dependency package of this scope carries:
@production@, or @harness:@ followed by the run key.
-}
demoScopeCommitment :: DemoScopeProjection -> Text
demoScopeCommitment scope = case clusterProfileRunKey (scopeClusterProfile scope) of
    Nothing -> "production"
    Just runKey -> "harness:" <> runKey

{- | The projection of a run's still-owned generated configuration, for a consumer
that reads that file rather than holding a step execution (the assertion and
teardown readers). It retains the configuration's own digest, so it refuses
nothing a step-bound 'demoScopeProjection' would not, and is named apart so a
step cannot reach for it.
-}
demoOwnedScopeProjection :: ProjectConfig scope -> Either String DemoScopeProjection
demoOwnedScopeProjection cfg =
    demoScopeProjection (childConfigDigest (TextEncoding.encodeUtf8 (renderProjectConfig cfg <> "\n"))) cfg

{- | Render the canonical config for one plan-owned cluster name.

The name is the base package's own ('planOwnedClusterName'), never one resolved
from the config's project and profile: a Harness base names a cluster the
config's own profile does not.
-}
renderExactClusterConfig ::
    ClusterDriver ->
    Maybe AcceleratorDaemonPlacement ->
    String ->
    FilePath ->
    FilePath ->
    Text ->
    ProjectConfig scope ->
    [(Text, Text)] ->
    Either String (ByteString, Text, FilePath, FilePath, [ExposureIntent])
renderExactClusterConfig driver placement planName dockerHostDataPath inNodePath retainedDigest cfg clusterSlice = do
    (_resources, _replicas, _public, _accelerator, semanticTargets, durableTarget) <-
        canonicalDemoConfigProjection retainedDigest cfg
    require (length clusterSlice == 1) "cluster slice is not singular"
    require (all ((== retainedDigest) . fst) clusterSlice) "cluster slice digest disagrees with the retained config"
    requireCanonicalPath "cluster durable target" durableTarget
    requireCanonicalPath "Docker-host data path" dockerHostDataPath
    requireCanonicalPath "in-node durable path" inNodePath
    intents <- exposureIntents driver placement planName semanticTargets
    let bytes = TextEncoding.encodeUtf8 (renderYaml driver dockerHostDataPath inNodePath)
        driverName = case driver of
            KindDriver -> "kind"
            NvkindDriver -> "nvkind"
        statePath = durableTarget Posix.</> "cluster" Posix.</> driverName Posix.</> "state"
        configPath = durableTarget Posix.</> "cluster" Posix.</> driverName Posix.</> "config.yaml"
    pure (bytes, childConfigDigest bytes, statePath, configPath, intents)

verifyExactClusterConfig ::
    ClusterDriver ->
    Maybe AcceleratorDaemonPlacement ->
    String ->
    FilePath ->
    FilePath ->
    Text ->
    ProjectConfig scope ->
    [(Text, Text)] ->
    ByteString ->
    Either String ()
verifyExactClusterConfig driver placement planName dockerHostDataPath inNodePath retainedDigest cfg clusterSlice observed = do
    (canonical, _, _, _, _) <- renderExactClusterConfig driver placement planName dockerHostDataPath inNodePath retainedDigest cfg clusterSlice
    require (observed == canonical) "cluster config bytes are not canonical"

withExactPlanOwnedClusterConfig ::
    PlanOwnedCluster scope specDigest planId configId ProjectConfig clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId ->
    Maybe AcceleratorDaemonPlacement ->
    FilePath ->
    FilePath ->
    Text ->
    ProjectConfig configScope ->
    [(Text, Text)] ->
    [Text] ->
    (PlanOwnedClusterConfig scope specDigest planId configId ProjectConfig clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId -> result) ->
    Either String result
withExactPlanOwnedClusterConfig base placement dockerHostDataPath inNodePath retainedDigest cfg clusterSlice workload consume = do
    let driver = planOwnedClusterDriver base
        planName = planOwnedClusterName base
    (bytes, digest, statePath, configPath, intents) <-
        renderExactClusterConfig driver placement planName dockerHostDataPath inNodePath retainedDigest cfg clusterSlice
    let mappings = exactClusterNodeMappings driver planName
    either
        (Left . ("demo cluster config: " ++) . show)
        Right
        (withPlanOwnedClusterConfig base bytes digest statePath configPath intents mappings workload consume)

{- | The closed driver's node mappings under one plan-owned cluster name.

The wrapper's node mappings and every exposure intent's relay target come from
this one function, so they cannot name different nodes.
-}
exactClusterNodeMappings :: ClusterDriver -> String -> [(Text, Text)]
exactClusterNodeMappings driver planName = case driver of
    KindDriver -> [("control-plane", node "control-plane")]
    NvkindDriver -> [("control-plane", node "control-plane"), ("worker", node "worker")]
  where
    node role = Text.pack (planName ++ "-" ++ role)

{- | The exposure intents for one cluster. The @accelerator@ intent is kept only for a Kind
cluster whose lane runs a host-resident daemon ('Just' 'HostResidentDaemon'); an in-cluster
daemon dials the ClusterIP, and a lane with no daemon ('Nothing') publishes nothing.
-}
exposureIntents :: ClusterDriver -> Maybe AcceleratorDaemonPlacement -> String -> [(Text, Int)] -> Either String [ExposureIntent]
exposureIntents driver placement planName semanticTargets = do
    target <- maybe (Left "demo cluster config: the driver names no control-plane node") Right (lookup "control-plane" (exactClusterNodeMappings driver planName))
    let makeIntent (service, port) = either (Left . ("demo cluster config: " ++) . show) Right (mkExposureIntent service target port)
    traverse makeIntent services
  where
    services = case (driver, placement) of
        (KindDriver, Just HostResidentDaemon) -> semanticTargets
        _ -> filter ((/= "accelerator") . fst) semanticTargets

renderYaml :: ClusterDriver -> FilePath -> FilePath -> Text
renderYaml driver dockerHostDataPath inNodePath =
    Text.pack . unlines $
        [ "kind: Cluster"
        , "apiVersion: kind.x-k8s.io/v1alpha4"
        , "nodes:"
        , "  - role: control-plane"
        , "    extraMounts:"
        , "      - hostPath: " ++ dockerHostDataPath
        , "        containerPath: " ++ inNodePath
        ]
            ++ worker
  where
    worker = case driver of
        KindDriver -> []
        NvkindDriver ->
            [ "  - role: worker"
            , "    labels:"
            , "      nvidia.com/gpu.present: \"true\""
            , "    extraMounts:"
            , "      - hostPath: /dev/null"
            , "        containerPath: /var/run/nvidia-container-devices/all"
            , "      - hostPath: " ++ dockerHostDataPath
            , "        containerPath: " ++ inNodePath
            ]

requireCanonicalPath :: String -> FilePath -> Either String ()
requireCanonicalPath role path = do
    require (Posix.isAbsolute path) (named "is not absolute")
    require (Posix.normalise path == path) (named "is not lexical-canonical")
    require (all (`notElem` ["..", ".", ""]) (Posix.splitDirectories path)) (named "escapes lexically")
    require (not (any (`elem` ("#:'\"\\" :: String)) path || any isControl path)) (named "holds a character a YAML scalar would not preserve")
    require (path == dropWhileEnd isSpace (dropWhile isSpace path)) (named "has leading or trailing whitespace")
  where
    named reason = role ++ " " ++ show path ++ " " ++ reason

require :: Bool -> String -> Either String ()
require True _ = Right ()
require False reason = Left ("demo cluster config: " ++ reason)

{- | The operation key of the cluster resource the demo's budget partition names.
It is the key core gives the executing cluster's planned resource, and the chart
declaration's workload key and digest are derived against it.
-}
demoClusterResourceKey :: Text
demoClusterResourceKey = "core:deploy-kind"

{- | The demo's declared cluster budget shape. The provider keeps 1 CPU, 1 GiB of
memory, and 2 GiB of storage back for the guest operating system and the
container daemons, so the cluster's own slice is the configured envelope less
that overhead and never the whole of it. The cluster must keep at least 1 CPU,
1 GiB, and 1 GiB. The workloads it hosts are the bundled object store and
registry (one replica of 1 CPU, 1 GiB, and 4 GiB together) and the web service
(the configured HA replicas, each 1 CPU, 1 GiB, and 1 GiB).
-}
demoClusterBudgetShape :: ProjectConfig scope -> Either String ClusterBudgetShape
demoClusterBudgetShape cfg = do
    overhead <- budget "provider overhead" 1 gib (2 * gib)
    minimumSlice <- budget "cluster minimum" 1 gib gib
    pure
        ClusterBudgetShape
            { clusterOverhead = providerKeepsBack overhead
            , clusterMinimum = minimumSlice
            , clusterWorkloads =
                [ WorkloadQuantity 1 1 gib (4 * gib)
                , WorkloadQuantity (haReplicasNat (haReplicas (deploy cfg))) webReplicaCpu webReplicaMemoryBytes webReplicaStorageBytes
                ]
            }
  where
    gib = 1024 * 1024 * 1024
    budget label cores memoryBytes storageBytes =
        either (\err -> Left (label <> ": " <> renderQuantityError err)) Right (mkResourceBudget cores memoryBytes storageBytes)

-- | One web replica's request: the quantity the shape's web workload declares per replica and the web leaf carries.
webReplicaCpu :: Natural
webReplicaCpu = 1

webReplicaMemoryBytes, webReplicaStorageBytes :: Integer
webReplicaMemoryBytes = 1024 * 1024 * 1024
webReplicaStorageBytes = 1024 * 1024 * 1024

{- | The resources the web service leaf carries: the per-replica request of the web
workload the cluster partition admitted for it.  The shape ('demoClusterBudgetShape')
builds its web workload from the same three constants, and the partition's fit
check proves the replicas' requests sit inside the cluster slice, so a replica's
share is bounded by construction.  It is a constant, not a function of the parent's
envelope, so the leaf projection stays total.
-}
demoWebReplicaResources :: Resources
demoWebReplicaResources =
    either
        (error . ("invalid web replica resources: " ++))
        id
        (mkResources webReplicaCpu (bytesText webReplicaMemoryBytes) (bytesText webReplicaStorageBytes))

{- | The resources the accelerator daemon leaf carries: the cluster slice of the
parent configuration's partition.  The daemon is not a workload the shape declares,
so no request was admitted for it and the only partition-derived bound that contains
it is the slice of the cluster it dials.  The parent must be the frame's own,
full-envelope configuration, never an already-sized leaf.
-}
demoDaemonLeafResources :: ProjectConfig scope -> Either String Resources
demoDaemonLeafResources cfg = do
    planned <- demoClusterBudgetPlan cfg (Context.currentFrame (context cfg))
    let slice = clusterBudgetPlanSlice planned
    mkResources (budgetCpu slice) (bytesText (budgetMemoryBytes slice)) (bytesText (budgetStorageBytes slice))

bytesText :: Integer -> Text
bytesText = Text.pack . show

{- | The plan-free derivation of the demo's cluster partition: the cluster slice
and the workload key and digest a chart declaration for the cluster in the named
frame must carry. 'HostBootstrap.Cluster.Budget.withExecutionClusterBudget' runs
this same derivation over the executing plan's indexed resources.
-}
demoClusterBudgetPlan :: ProjectConfig scope -> Text -> Either String ClusterBudgetPlan
demoClusterBudgetPlan cfg frame = do
    shape <- demoClusterBudgetShape cfg
    effective <- either (Left . renderQuantityError) Right (budgetFromResources (envelopeOfResources (resources cfg)))
    either (Left . show) Right (clusterBudgetPlan effective shape demoClusterResourceKey frame)

{- | The provider backend whose wall the executing cluster's budget is admitted
against: the Direct lane keeps its cluster nodes on the host Docker daemon, and
every other lane is the VM provider its substrate selects.
-}
demoProviderBackend :: Bool -> Substrate -> ProviderBackend
demoProviderBackend direct sub
    | direct = DockerNodeBackend
    | otherwise = case providerKindForSubstrate sub of
        ProviderIncus -> IncusBackend
        ProviderLima -> LimaBackend
        ProviderWsl2 -> Wsl2Backend
        ProviderDirectHost -> DockerNodeBackend
