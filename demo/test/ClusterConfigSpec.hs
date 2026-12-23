{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TypeApplications #-}

module ClusterConfigSpec (tests) where

import CommandsSpec (hostCfg)
import Control.Monad (unless)
import qualified Data.ByteString.Char8 as ByteStringChar8
import Data.Either (isLeft)
import Data.Foldable (find)
import Data.List (isInfixOf, isPrefixOf)
import Data.List.NonEmpty (NonEmpty ((:|)))
import qualified Data.List.NonEmpty as NonEmpty
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import qualified HostBootstrap.Authority as Authority
import HostBootstrap.Cluster.Backend (
    exposureIntentService,
    exposureIntentTargetHost,
    exposureIntentTargetPort,
 )
import HostBootstrap.Cluster.Budget (ClusterBudgetShape (clusterMinimum, clusterWorkloads), WorkloadQuantity (WorkloadQuantity), admitProviderBudget, clusterBudgetPlanSlice, mkSliceRequest, mkWorkload, verifyPlannedWorkloadFit, withBudgetPartition, withPlannedWorkloadSet, withProviderBudgetCapability, withProviderKeyForBackend, withResourceSliceFor, withValidatedBudget)
import HostBootstrap.Cluster.Cordon (mkResourceBudget)
import HostBootstrap.Cluster.Lifecycle (AcceleratorDaemonPlacement (HostResidentDaemon), ClusterDriver (KindDriver, NvkindDriver), ClusterPlan (clusterName), ClusterProfile (Production), mkTestCaseProfile, planOwnedClusterConfigBytes, planOwnedClusterConfigNodeMappings, planOwnedClusterName, resolvePlanWithDriver, withPlanOwnedCluster)
import HostBootstrap.Config.Class (ProjectCfg (withProductionProjectCodec))
import HostBootstrap.Config.Schema (withValidatedConfig)
import qualified HostBootstrap.Context as Context
import HostBootstrap.Handoff (childConfigDigest)
import HostBootstrap.Lifecycle.Mode (modeErrorMessage, productionActiveMode, productionRootAuthority, productionRootModeLease, productionRootUnboundLease, withProductionLifecycleProfile, withProductionRoot)
import HostBootstrap.Network (portNumber)
import HostBootstrap.ProjectPlan (OperationKey, PlannedResourceKind (ClusterResourceKind, ProviderResourceKind), ProjectPlan, forward, operationKeyText, planDraftsFromValidatedBuilder, plannedResourceFrame, plannedStepOperationKey, topology, withPlannedResourceOfKind)
import HostBootstrap.ProjectPlan.Construct (withProjectPlan)
import HostBootstrap.ProjectRoot (canonicalProjectRootPath, withCanonicalProjectRoot)
import HostBootstrap.Protected (openProtectedStore)
import HostBootstrap.Step (mkStepPlan)
import HostBootstrap.Substrate (Arch (..), Substrate (..), SubstrateName (..))
import HostBootstrapDemo.ClusterConfig (demoClusterBudgetPlan, demoClusterBudgetShape, demoClusterResourceKey, demoDaemonLeafResources, demoInNodeDurablePath, demoOwnedScopeProjection, demoProviderBackend, demoWebReplicaResources, durableDockerHostPath, exactClusterNodeMappings, renderExactClusterConfig, requireHostDurableRoot, scopeHostDurableRoot, scopeInNodePath, verifyExactClusterConfig, withExactPlanOwnedClusterConfig)
import HostBootstrapDemo.Commands (demoChainFor, registryManifestUrl, registryTagsUrl, renderServiceConfigForContext)
import HostBootstrapDemo.Config (ProjectConfig (context, resources), acceleratorPlacementForContext, decodeProjectConfigText, demoDefaultDeployConfig, demoDefaultDockerfile, demoDefaultMessage, demoDefaultResources, memory, mkResources, projectConfigForRole, quantityText, renderProjectConfig)
import System.Directory (createDirectory, doesDirectoryExist)
import System.Environment (getExecutablePath)
import System.FilePath ((</>))
import System.IO (readFile')
import System.IO.Temp (withSystemTempDirectory)
import System.Info (os)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
    testGroup
        "ClusterConfigSpec"
        [ testCase "Kind and nvkind render host-port-free topology and semantic exposure intent" rendersHostPortFreeTopology
        , testCase "a Docker-visible path a YAML scalar would not preserve is refused" refusesUnsafeDockerPaths
        , testCase "the checked-in topology templates agree with the rendered bytes" templatesAgreeWithRender
        , testCase "digest, slice, and paths fail closed" failsClosed
        , testCase "a projected durable target that is not canonical is refused with its role label" refusesNonCanonicalDurableTarget
        , testCase "the rendered containerPath is the projection's in-node path, and every rendering follows it" containerPathFollowsProjection
        , testCase "the host durable root is the frame's project root, refused when the configuration names another" hostDurableRootFollowsFrame
        , testCase "a leaf config carries the leaf's own sized resources, not the parent's envelope" leafCarriesOwnResources
        , testCase "the registry persistence assertion dials the target its registry exposure intent declares" registryDialsDeclaredTarget
        , testCase "the accelerator exposure intent follows the lane's daemon placement" acceleratorIntentFollowsPlacement
        , testCase "every exposure intent relays to the control-plane node of the plan-owned cluster it is rendered for" intentsRelayToControlPlane
        , testCase "the demo wrapper binds the exact canonical render and node mappings to a plan-owned Kind and nvkind cluster" wrapperBindsMappings
        ]
  where
    rendersHostPortFreeTopology = do
        kind@(kindBytes, kindDigest, kindState, kindPath, kindIntents) <- expectRight (renderExactClusterConfig KindDriver hostPlacement productionName "/var/tmp/hostbootstrap-demo-data" demoInNodeDurablePath digest hostCfg [(digest, "vm-project-container-2")])
        nvkind@(nvBytes, nvDigest, nvState, nvPath, nvIntents) <- expectRight (renderExactClusterConfig NvkindDriver hostPlacement productionName "/srv/demo/.data" demoInNodeDurablePath digest hostCfg [(digest, "vm-project-container-1")])
        kindDigest @?= childConfigDigest kindBytes
        nvDigest @?= childConfigDigest nvBytes
        assertBool "Kind contains a wildcard publication" (not ("0.0.0.0" `ByteStringChar8.isInfixOf` kindBytes))
        assertBool "nvkind contains a wildcard publication" (not ("0.0.0.0" `ByteStringChar8.isInfixOf` nvBytes))
        assertBool "Kind rendered host publication" (not ("hostPort:" `ByteStringChar8.isInfixOf` kindBytes || "extraPortMappings:" `ByteStringChar8.isInfixOf` kindBytes))
        assertBool "nvkind rendered host publication" (not ("hostPort:" `ByteStringChar8.isInfixOf` nvBytes || "extraPortMappings:" `ByteStringChar8.isInfixOf` nvBytes))
        kindBytes @?= kindGolden
        nvBytes @?= nvkindGolden
        assertBool "Kind gained an nvkind worker" (not ("nvidia.com/gpu.present" `ByteStringChar8.isInfixOf` kindBytes))
        assertBool "nvkind lost its GPU worker" ("nvidia.com/gpu.present" `ByteStringChar8.isInfixOf` nvBytes)
        kindState @?= "/workspace/demo/.data/cluster/kind/state"
        kindPath @?= "/workspace/demo/.data/cluster/kind/config.yaml"
        nvState @?= "/workspace/demo/.data/cluster/nvkind/state"
        nvPath @?= "/workspace/demo/.data/cluster/nvkind/config.yaml"
        map intentSummary kindIntents @?= kindExpected
        map intentSummary nvIntents @?= nvkindExpected
        verifyExactClusterConfig KindDriver hostPlacement productionName "/var/tmp/hostbootstrap-demo-data" demoInNodeDurablePath digest hostCfg [(digest, "vm-project-container-2")] kindBytes @?= Right ()
        assertBool "changed canonical bytes were accepted" (isLeft (verifyExactClusterConfig KindDriver hostPlacement productionName "/var/tmp/hostbootstrap-demo-data" demoInNodeDurablePath digest hostCfg [(digest, "vm-project-container-2")] (kindBytes <> "unknown: true\n")))
        kind `seq` nvkind `seq` pure ()
    refusesUnsafeDockerPaths = do
        let dockerPath path = renderExactClusterConfig KindDriver hostPlacement productionName path demoInNodeDurablePath digest hostCfg [(digest, "vm-project-container-1")]
        mapM_
            ( \path -> case dockerPath path of
                Left reason -> assertBool ("the refusal names the role: " ++ reason) ("Docker-host data path" `isInfixOf` reason)
                Right _ -> assertFailure ("an unsafe path was rendered: " ++ show path)
            )
            ["/srv/demo #x", "/srv/demo: x", "/srv/demo'x", "/srv/demo\"x", "/srv/demo\\x", "/srv/demo\tx", "/srv/demo "]
    templatesAgreeWithRender =
        mapM_ templateAgrees [("kind.yaml", KindDriver), ("nvkind-in-cluster.yaml", NvkindDriver)]
    templateAgrees (file, driver) = do
        template <- readFile' file
        let body = unlines (dropWhile ("#" `isPrefixOf`) (lines template))
        fmap (\(bytes, _, _, _, _) -> ByteStringChar8.unpack bytes) (renderExactClusterConfig driver hostPlacement productionName durableDockerHostPath demoInNodeDurablePath digest hostCfg [(digest, "vm-project-container-1")])
            @?= Right body
    failsClosed = do
        assertBool "a changed config digest was accepted" (isLeft (renderExactClusterConfig KindDriver hostPlacement productionName "/var/tmp/hostbootstrap-demo-data" demoInNodeDurablePath "changed" hostCfg [(digest, "vm-project-container-2")]))
        assertBool "an empty cluster slice was accepted" (isLeft (renderExactClusterConfig KindDriver hostPlacement productionName "/var/tmp/hostbootstrap-demo-data" demoInNodeDurablePath digest hostCfg []))
        assertBool "a duplicate cluster slice was accepted" (isLeft (renderExactClusterConfig KindDriver hostPlacement productionName "/var/tmp/hostbootstrap-demo-data" demoInNodeDurablePath digest hostCfg [(digest, "a"), (digest, "b")]))
        assertBool "a cluster slice with a different digest was accepted" (isLeft (renderExactClusterConfig KindDriver hostPlacement productionName "/var/tmp/hostbootstrap-demo-data" demoInNodeDurablePath digest hostCfg [("changed", "a")]))
        assertBool "a relative Docker-visible path was accepted" (isLeft (renderExactClusterConfig NvkindDriver hostPlacement productionName "relative/.data" demoInNodeDurablePath digest hostCfg [(digest, "vm-project-container-1")]))
        let dockerPath path = renderExactClusterConfig NvkindDriver hostPlacement productionName path demoInNodeDurablePath digest hostCfg [(digest, "vm-project-container-1")]
            refusal :: FilePath -> String -> Either String ()
            refusal path reason = Left ("demo cluster config: Docker-host data path " ++ show path ++ " " ++ reason)
        fmap (const ()) (dockerPath "relative/.data") @?= refusal "relative/.data" "is not absolute"
        fmap (const ()) (dockerPath "/srv/demo/../.data") @?= refusal "/srv/demo/../.data" "escapes lexically"
        fmap (const ()) (dockerPath "/srv/./demo") @?= refusal "/srv/./demo" "is not lexical-canonical"
        fmap (const ()) (dockerPath "/srv//demo") @?= refusal "/srv//demo" "is not lexical-canonical"
    refusesNonCanonicalDurableTarget = do
        let renderRoot root =
                let cfg = configAtRoot root
                 in renderExactClusterConfig KindDriver hostPlacement productionName durableDockerHostPath demoInNodeDurablePath (configDigest cfg) cfg [(configDigest cfg, "vm-project-container-1")]
            refusal :: Text -> String -> Either String ()
            refusal root reason = Left ("demo cluster config: cluster durable target " ++ quotedTarget root ++ " " ++ reason)
            quotedTarget root = show (Text.unpack root ++ "/.data")
        fmap (const ()) (renderRoot "relative/demo") @?= refusal "relative/demo" "is not absolute"
        fmap (const ()) (renderRoot "/srv/../demo") @?= refusal "/srv/../demo" "escapes lexically"
        fmap (const ()) (renderRoot "/srv/./demo") @?= refusal "/srv/./demo" "is not lexical-canonical"
        fmap (const ()) (renderRoot "/srv//demo") @?= refusal "/srv//demo" "is not lexical-canonical"
        assertBool "a canonical durable target was refused" (either (const False) (const True) (renderRoot "/srv/demo"))
    containerPathFollowsProjection = do
        scope <- expectRight (demoOwnedScopeProjection hostCfg)
        let rendered driver path =
                fmap (\(bytes, _, _, _, _) -> ByteStringChar8.unpack bytes) (renderExactClusterConfig driver hostPlacement productionName durableDockerHostPath path digest hostCfg [(digest, "vm-project-container-1")])
            containerPaths text = [drop (length marker) line | line <- lines text, marker `isPrefixOf` line]
            marker = "        containerPath: "
        defaultKind <- expectRight (rendered KindDriver (scopeInNodePath scope))
        containerPaths defaultKind @?= [scopeInNodePath scope]
        moved <- expectRight (rendered NvkindDriver "/var/lib/moved-node-data")
        assertBool "the nvkind worker mount kept the fixed in-node literal" (not (demoInNodeDurablePath `isInfixOf` moved))
        filter (/= "/var/run/nvidia-container-devices/all") (containerPaths moved) @?= ["/var/lib/moved-node-data", "/var/lib/moved-node-data"]
        assertBool "a relative in-node path was accepted" (isLeft (rendered KindDriver "relative/node"))
    hostDurableRootFollowsFrame = withSystemTempDirectory "hostbootstrap-durable-root" checkDurableRoots
    checkDurableRoots root = do
        let other = root </> "other"
            named = root </> "named"
        createDirectory other
        createDirectory named
        let namedCfg = hostCfg{context = (context hostCfg){Context.sourceRoot = Text.pack named}}
        scope <- expectRight (demoOwnedScopeProjection namedCfg)
        agreed <- requireHostDurableRoot scope named
        agreed @?= Right (named </> ".data")
        created <- doesDirectoryExist (named </> ".data")
        assertBool "the agreed durable root was not created" created
        -- A frame run from another directory refuses before creating its own durable root.
        refused <- requireHostDurableRoot scope other
        assertBool "a root the configuration does not name was accepted" (isLeft refused)
        absent <- doesDirectoryExist (other </> ".data")
        assertBool "a refused root was created anyway" (not absent)
        -- The projection's claim is the configuration's own spelling of the same directory.
        scopeHostDurableRoot scope @?= named ++ "/.data"
    leafCarriesOwnResources = do
        let leafContext = Context.deriveLinuxGpuContainerContext (context hostCfg) "/workspace/demo"
            (serviceText, _) = renderServiceConfigForContext hostCfg leafContext
        serviceCfg <- decodeProjectConfigText serviceText
        -- The web leaf carries the per-replica request the shape's web workload declares.
        resources serviceCfg @?= demoWebReplicaResources
        assertBool "the web leaf kept the parent's whole envelope" (resources serviceCfg /= resources hostCfg)
        shape <- expectRight (demoClusterBudgetShape hostCfg)
        let replicaMemory = quantityText (memory demoWebReplicaResources)
        replicaMemory @?= "1073741824"
        drop 1 (clusterWorkloads shape) @?= [WorkloadQuantity 1 1 1073741824 1073741824]
        -- The daemon is no declared workload, so it carries the cluster slice: the 6 CPU, 10 GiB,
        -- 80 GiB default envelope less the provider's 1 CPU, 1 GiB, 2 GiB overhead.
        expectedSlice <- expectRight (mkResources 5 "9663676416" "83751862272")
        demoDaemonLeafResources hostCfg @?= Right expectedSlice
        assertBool "the daemon leaf kept the parent's whole envelope" (expectedSlice /= resources hostCfg)
    registryDialsDeclaredTarget = do
        -- The assertion phase holds no step execution, so it cannot hold a relay-resolved exposure; it observes the
        -- registry at the semantic target the plan's exposure intent declares, which is the node and NodePort the
        -- cluster config was rendered with.
        (_, _, _, _, intents) <- expectRight (renderExactClusterConfig KindDriver hostPlacement productionName durableDockerHostPath demoInNodeDurablePath digest hostCfg [(digest, "vm-project-container-1")])
        registry <- case [intent | intent <- intents, exposureIntentService intent == "registry"] of
            [intent] -> pure intent
            other -> assertFailure ("expected exactly one registry exposure intent, got " ++ show (length other))
        let authority = Text.unpack (exposureIntentTargetHost registry) ++ ":" ++ show (portNumber (exposureIntentTargetPort registry))
            node = productionName ++ "-control-plane"
        Text.unpack (exposureIntentTargetHost registry) @?= node
        registryManifestUrl node "tag" @?= "http://" ++ authority ++ "/v2/library/hostbootstrap-demo/manifests/tag"
        registryTagsUrl node @?= "http://" ++ authority ++ "/v2/library/hostbootstrap-demo/tags/list"
    acceleratorIntentFollowsPlacement = do
        let incusCtx = Context.deriveContainerContext (Context.deriveVMContextWithProvider Context.IncusVMProvider (context hostCfg) "/vm/demo") "/workspace/demo"
            wslCtx = Context.deriveContainerContext (Context.deriveVMContextWithProvider Context.Wsl2VMProvider (context hostCfg) "/vm/demo") "/workspace/demo"
            limaCtx = Context.deriveContainerContext (Context.deriveVMContextWithProvider Context.LimaVMProvider (context hostCfg) "/vm/demo") "/workspace/demo"
            intentServices sub ctx = do
                let placement = acceleratorPlacementForContext sub ctx
                (_, _, _, _, intents) <- expectRight (renderExactClusterConfig KindDriver placement productionName durableDockerHostPath demoInNodeDurablePath digest hostCfg [(digest, "vm-project-container-1")])
                pure (map exposureIntentService intents)
            windowsCpu = Substrate WindowsCpu Amd64
            windowsGpu = Substrate WindowsGpu Amd64
            appleSilicon = Substrate AppleSilicon Arm64
            linuxCpu = Substrate LinuxCpu Amd64
        acceleratorPlacementForContext windowsCpu wslCtx @?= Nothing
        acceleratorPlacementForContext windowsGpu wslCtx @?= Just HostResidentDaemon
        acceleratorPlacementForContext appleSilicon limaCtx @?= Just HostResidentDaemon
        windowsCpuServices <- intentServices windowsCpu wslCtx
        windowsGpuServices <- intentServices windowsGpu wslCtx
        appleServices <- intentServices appleSilicon limaCtx
        incusServices <- intentServices linuxCpu incusCtx
        assertBool "a windows-cpu Kind render carries an accelerator exposure intent" ("accelerator" `notElem` windowsCpuServices)
        windowsCpuServices @?= ["registry", "web", "object-store"]
        assertBool "a windows-gpu Kind render lost its accelerator exposure intent" ("accelerator" `elem` windowsGpuServices)
        assertBool "an Apple Silicon Kind render lost its accelerator exposure intent" ("accelerator" `elem` appleServices)
        assertBool "the Incus linux-cpu render carries an accelerator exposure intent" ("accelerator" `notElem` incusServices)
    intentsRelayToControlPlane = do
        assertBool "the Harness and Production clusters share a name" (harnessName /= productionName)
        mapM_
            (\(label, name) -> mapM_ (relaysToControlPlane label name) [KindDriver, NvkindDriver])
            [("Production", productionName), ("Harness", harnessName)]
    relaysToControlPlane label name driver = do
        (_, _, _, _, intents) <- expectRight (renderExactClusterConfig driver hostPlacement name durableDockerHostPath demoInNodeDurablePath digest hostCfg [(digest, "vm-project-container-1")])
        let mappings = exactClusterNodeMappings driver name
            controlPlane = lookup "control-plane" mappings
        assertBool (label ++ " produced no intents") (not (null intents))
        controlPlane @?= Just (Text.pack (name ++ "-control-plane"))
        map exposureIntentTargetHost intents @?= map (const (Text.pack (name ++ "-control-plane"))) intents
        mappings
            @?= [("control-plane", Text.pack (name ++ "-control-plane"))]
                ++ [("worker", Text.pack (name ++ "-worker")) | driver == NvkindDriver]
    wrapperBindsMappings = do
        assertBoundWrapper (Substrate LinuxCpu Amd64) KindDriver (\name -> [("control-plane", name <> "-control-plane")])
        assertBoundWrapper (Substrate LinuxGpu Amd64) NvkindDriver (\name -> [("control-plane", name <> "-control-plane"), ("worker", name <> "-worker")])
    hostPlacement = Just HostResidentDaemon
    digest = configDigest hostCfg
    configDigest :: ProjectConfig scope -> Text
    configDigest cfg = childConfigDigest (TextEncoding.encodeUtf8 (renderProjectConfig cfg <> "\n"))
    configAtRoot :: Text -> ProjectConfig ()
    configAtRoot root =
        projectConfigForRole "hostbootstrap-demo" "hostbootstrap-demo" root demoDefaultDockerfile demoDefaultResources demoDefaultDeployConfig demoDefaultMessage Context.HostOrchestrator
    -- The names a Production and a Harness plan-owned base carry for the same project.
    productionName = clusterName (resolvePlanWithDriver "hostbootstrap-demo" "/workspace/demo" Production KindDriver)
    harnessName = either (error . show) (\profile -> clusterName (resolvePlanWithDriver "hostbootstrap-demo" "/workspace/demo" profile KindDriver)) (mkTestCaseProfile "run-1")
    intentSummary intent =
        ( exposureIntentService intent
        , exposureIntentTargetHost intent
        , portNumber (exposureIntentTargetPort intent)
        )
    kindExpected = [("registry", "hostbootstrap-demo-control-plane", 30500), ("web", "hostbootstrap-demo-control-plane", 30080), ("object-store", "hostbootstrap-demo-control-plane", 30900), ("accelerator", "hostbootstrap-demo-control-plane", 30081)]
    nvkindExpected = [("registry", "hostbootstrap-demo-control-plane", 30500), ("web", "hostbootstrap-demo-control-plane", 30080), ("object-store", "hostbootstrap-demo-control-plane", 30900)]
    kindGolden =
        ByteStringChar8.pack . unlines $
            [ "kind: Cluster"
            , "apiVersion: kind.x-k8s.io/v1alpha4"
            , "nodes:"
            , "  - role: control-plane"
            , "    extraMounts:"
            , "      - hostPath: /var/tmp/hostbootstrap-demo-data"
            , "        containerPath: /var/lib/hostbootstrap-demo-data"
            ]
    nvkindGolden =
        ByteStringChar8.pack . unlines $
            [ "kind: Cluster"
            , "apiVersion: kind.x-k8s.io/v1alpha4"
            , "nodes:"
            , "  - role: control-plane"
            , "    extraMounts:"
            , "      - hostPath: /srv/demo/.data"
            , "        containerPath: /var/lib/hostbootstrap-demo-data"
            ]
                ++ [ "  - role: worker"
                   , "    labels:"
                   , "      nvidia.com/gpu.present: \"true\""
                   , "    extraMounts:"
                   , "      - hostPath: /dev/null"
                   , "        containerPath: /var/run/nvidia-container-devices/all"
                   , "      - hostPath: /srv/demo/.data"
                   , "        containerPath: /var/lib/hostbootstrap-demo-data"
                   ]

{- | Assert one driver's bound mappings. A Windows gate host cannot host these
Linux lanes: its project root is not a POSIX path, so the plan or the render
refuses, and exactly those refusals are accepted there.
-}
assertBoundWrapper :: Substrate -> ClusterDriver -> (Text -> [(Text, Text)]) -> IO ()
assertBoundWrapper substrate driver expected = do
    outcome <- boundWrapperMappings substrate driver
    case outcome of
        Right (mappings, name) -> mappings @?= expected name
        Left refusal
            | os == "mingw32" && any (`isInfixOf` refusal) ["InvalidProviderProbeDescription", "InvalidShareProbeDescription", "is not absolute"] -> pure ()
            | otherwise -> assertFailure refusal

{- | Bind the demo wrapper over the demo's own chain, admitted as a Production
plan through the public lifecycle brackets, and return the bound node mappings
with the plan-owned cluster name. The bytes are compared with the pure render
under the same driver and name.
-}
boundWrapperMappings :: Substrate -> ClusterDriver -> IO (Either String ([(Text, Text)], Text))
boundWrapperMappings substrate driver =
    withSystemTempDirectory "hostbootstrap-demo-wrapper" $ \directory -> do
        executable <- Authority.normalizeExecutableIdentity <$> getExecutablePath
        admitted <- Authority.withInstalledProjectIdentity executable (admitProject directory executable)
        expectShown admitted
  where
    -- The installed project identity is admitted: root the fixture under the temporary directory.
    admitProject directory executable project = do
        rooted <- withCanonicalProjectRoot (directory </> "fixture.dhall") directory (admitRoot executable project)
        expectShown rooted
    -- The canonical project root is open: acquire the Production root and run the wrapper inside it.
    admitRoot executable project root = do
        store <- expectShown =<< openProtectedStore (rootPath </> ".hostbootstrap" </> "authority")
        opened <- withProductionRoot store project Authority.ProjectUp inProduction
        either (assertFailure . Text.unpack . modeErrorMessage) pure opened
      where
        rootPath = canonicalProjectRootPath root
        value = projectConfigForRole executable executable (Text.pack rootPath) demoDefaultDockerfile demoDefaultResources demoDefaultDeployConfig demoDefaultMessage Context.HostOrchestrator
        retained = childConfigDigest (TextEncoding.encodeUtf8 (renderProjectConfig value <> "\n"))
        inProduction production = do
            profiled <-
                withProductionLifecycleProfile
                    (Authority.rootScopeAuthority (productionRootAuthority production))
                    (productionActiveMode (productionRootModeLease production))
                    (productionRootUnboundLease production)
                    inProfile
            Right <$> (expectShown profiled >>= (>>= expectShown))
        inProfile profile =
            withProductionProjectCodec @ProjectConfig $ \codec ->
                withValidatedConfig codec value $ \_ config ->
                    pure (planAndBind profile config)
        planAndBind profile config = do
            drafts <- shown (planDraftsFromValidatedBuilder root config (\builderRoot cfg -> mkStepPlan (either error id (demoChainFor substrate builderRoot cfg))))
            joined (withProjectPlan profile root config drafts (bindWrapper value retained))
    bindWrapper ::
        ProjectConfig configScope ->
        Text ->
        ProjectPlan scope specDigest planId configId ProjectConfig ->
        Either String ([(Text, Text)], Text)
    bindWrapper value retained plan = do
        clusterKey <- operationKey plan demoClusterResourceKey
        providerKey <- operationKey plan "core:deploy-vm"
        joined $ withPlannedResourceOfKind plan ClusterResourceKind clusterKey $ \cluster ->
            joined $ withPlannedResourceOfKind plan ProviderResourceKind providerKey (budgetInputs cluster)
      where
        -- The cluster and its provider are planned: size the workloads, the slice request and the provider overhead.
        budgetInputs cluster provider = do
            shape <- demoClusterBudgetShape value
            planned <- demoClusterBudgetPlan value (plannedResourceFrame cluster)
            workloads <-
                shown $
                    traverse
                        (\(WorkloadQuantity replicas cores memoryBytes storageBytes) -> mkWorkload cluster replicas cores memoryBytes storageBytes)
                        (NonEmpty.fromList (clusterWorkloads shape))
            request <- shown (mkSliceRequest cluster (clusterBudgetPlanSlice planned) (clusterMinimum shape))
            overhead <- shown (mkResourceBudget 1 (1024 * 1024 * 1024) (2 * 1024 * 1024 * 1024))
            carveSlice cluster provider workloads request overhead
        -- Carve the cluster's slice out of the provider's admitted budget, then bind the wrapper over it.
        carveSlice cluster provider workloads request overhead =
            withProviderKeyForBackend (demoProviderBackend (driver == NvkindDriver) substrate) admitUnderKey
          where
            admitUnderKey key = joined $ withValidatedBudget plan (admitBudget key)
            admitBudget key budget =
                withProviderBudgetCapability plan provider key $ \capability ->
                    joined $ admitProviderBudget budget capability $ \_ effective -> partitionAdmitted effective
            partitionAdmitted effective =
                joined $ withPlannedWorkloadSet plan (NonEmpty.toList workloads) $ \workloadSet -> do
                    fit <- shown (verifyPlannedWorkloadFit effective workloadSet)
                    joined $ withBudgetPartition effective fit overhead (request :| []) sliceCluster
            sliceCluster _ slices = joined $ withResourceSliceFor cluster slices bindSlice
            bindSlice slice = do
                base <- shown (withPlanOwnedCluster plan cluster provider (topology plan) slice driver)
                let name = planOwnedClusterName base
                    placement = Just HostResidentDaemon
                    clusterSlice = [(retained, plannedResourceFrame cluster)]
                (canonical, _, _, _, _) <- renderExactClusterConfig driver placement name durableDockerHostPath demoInNodeDurablePath retained value clusterSlice
                bound <- withExactPlanOwnedClusterConfig base placement durableDockerHostPath demoInNodeDurablePath retained value clusterSlice ["core:deploy-chart"] $ \configured ->
                    (planOwnedClusterConfigBytes configured, planOwnedClusterConfigNodeMappings configured)
                unless (fst bound == canonical) (Left "the bound bytes are not the canonical render")
                pure (snd bound, Text.pack name)
    joined :: (Show failure) => Either failure (Either String result) -> Either String result
    joined = either (Left . show) id
    operationKey ::
        ProjectPlan scope specDigest planId configId ProjectConfig ->
        Text ->
        Either String OperationKey
    operationKey plan wanted =
        maybe (Left ("the plan has no operation " ++ Text.unpack wanted)) Right $
            find ((== Text.unpack wanted) . operationKeyText) (map plannedStepOperationKey (NonEmpty.toList (forward plan)))
    shown :: (Show failure) => Either failure result -> Either String result
    shown = either (Left . show) Right
    expectShown :: (Show failure) => Either failure result -> IO result
    expectShown = either (assertFailure . show) pure

expectRight :: Either String a -> IO a
expectRight = either assertFailure pure
