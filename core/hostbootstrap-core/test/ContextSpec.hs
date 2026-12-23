{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE TypeApplications #-}

module ContextSpec (tests) where

import Control.Exception (bracket, finally, try)
import Control.Monad (forM_)
import qualified Data.ByteString as ByteString
import Data.Foldable (traverse_)
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.List (isPrefixOf, sort)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import qualified Data.Text.IO as TIO
import qualified Dhall
import qualified Fixture
import GHC.IO.Handle (hDuplicate, hDuplicateTo)
import HostBootstrap.Authority (
    InstalledProjectIdentity,
    ProjectVerb (ProjectUp),
    installedProjectName,
    normalizeExecutableIdentity,
    rootScopeAuthority,
 )
import HostBootstrap.CLI (
    ProjectSpec,
    addForwardChildPlan,
    addSteps,
    finalizeProjectSpec,
    projectActionExtension,
    projectSpec,
 )
import qualified HostBootstrap.CLI as CLI
import HostBootstrap.Config.Class (
    AssemblyRequest (..),
    ProjectCfg (withProductionProjectCodec),
    pureConfigAssembly,
 )
import HostBootstrap.Config.Fields (
    decodeRoleWire,
    inspectLocalContext,
    renderRoleWire,
    renderValidatedServiceRequest,
 )
import qualified HostBootstrap.Config.Schema as Schema
import HostBootstrap.Config.Vocab (Production)
import HostBootstrap.Context
import HostBootstrap.DocValidator (findRepoRoot)
import HostBootstrap.Harness (AssertionVerdict (AssertionPass), Case (Case), CaseLifecycle (AssertOnce), TestSuite (TestSuite), mkCaseId)
import HostBootstrap.Lifecycle.Context (
    LifecycleContextError (..),
    lifecycleContextErrorMessage,
    withValidatedLifecycleContext,
 )
import HostBootstrap.Lifecycle.Mode (
    ModeError (ModeAuthorityFailure),
    productionActiveMode,
    productionRootAuthority,
    productionRootModeLease,
    productionRootUnboundLease,
    withProductionLifecycleProfile,
    withProductionRoot,
 )
import HostBootstrap.Lift (localContext)
import HostBootstrap.ProjectPlan (
    ProjectPlan,
    planDraftsFromValidatedBuilder,
 )
import HostBootstrap.ProjectPlan.Construct (withProjectPlan)
import HostBootstrap.ProjectPlan.Frame (
    FrameError (..),
    currentFrameId,
    projectFrameId,
    validatedContextValue,
    withCurrentFrame,
 )
import HostBootstrap.ProjectRoot (
    CanonicalProjectRoot,
    canonicalProjectRootPath,
    withCanonicalProjectRoot,
 )
import HostBootstrap.Protected (
    ProtectedRecord,
    ProtectedStore,
    listProtectedRecords,
    openProtectedStore,
    protectedStoreIdentity,
    protectedStoreIdentityText,
    protectedStoreRoot,
    readProtectedRecord,
    recordKeyText,
    withProtectedEntry,
 )
import HostBootstrap.RoleLifecycle (
    DeclaredEffects (NoEffects),
    RoleAcquireOutcome (Acquired),
    RolePrereqOutcome (PrereqSatisfied),
    RoleProbeOutcome (ProbeReadyNow),
    RoleReleaseOutcome (Released),
    mkRoleResourceRequest,
    rolePlanDraft,
 )
import HostBootstrap.Service (
    ServiceResourceBackend (..),
    serviceId,
    serviceProgramDefinition,
    singletonServiceRegistry,
    withFinalizedServiceRegistry,
    withSelectedServiceProgram,
 )
import HostBootstrap.Service.Program (ServiceBackend (..))
import HostBootstrap.Step (
    Step,
    StepFrame (StepFrame),
    StepObservation (StepChanged),
    StepPlan,
    buildImageStep,
    contextInitStep,
    deployVMStep,
    descendsVia,
    ensureStep,
    mkStepPlan,
 )
import PrivateFile (writePrivateFile)
import qualified SourceGuard
import System.Directory (doesFileExist, getCurrentDirectory, removeFile, withCurrentDirectory)
import System.Environment (getExecutablePath, lookupEnv, setEnv, unsetEnv, withArgs)
import System.Exit (ExitCode (ExitFailure))
import System.FilePath (takeDirectory, (</>))
import System.IO (SeekMode (AbsoluteSeek), hClose, hFlush, hSeek, readFile', stderr)
import System.IO.Temp (withSystemTempDirectory, withSystemTempFile)
import Test.Tasty (TestTree, localOption, mkTimeout, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

{- | Run @project init@ at the executable's own sibling path under one @--role@
spelling, and assert whether the root identities were provisioned.

The identities and the config are the executable's siblings, so the bracket
restores whatever was there before: another case's expectation must not depend
on the order this one ran in.
-}
assertRootInitProvisions :: Bool -> String -> IO ()
assertRootInitProvisions expected role = do
    projectName <- executableProjectName
    sibling <- Schema.siblingProjectConfigPath projectName
    executable <- getExecutablePath
    let identityPaths =
            map
                (executable <>)
                [".handoff.key", ".handoff.pub", ".build.key", ".activation.key", ".activation.pub"]
    withRestoredFiles (sibling : identityPaths) $ do
        mapM_ removeIfPresent (sibling : identityPaths)
        withArgs
            ["project", "init", "--role", role, "--output", sibling, "--source-root", "/workspace/demo"]
            (runHostBootstrapCLI (fixtureSpec (T.unpack projectName)))
        present <- traverse doesFileExist identityPaths
        assertBool
            ( "--role "
                <> show role
                <> ": expected the root identities "
                <> (if expected then "provisioned" else "untouched")
                <> ", observed "
                <> show (zip identityPaths present)
            )
            (present == map (const expected) identityPaths)

-- | Run an action with the current contents of *paths* restored afterwards.
withRestoredFiles :: [FilePath] -> IO () -> IO ()
withRestoredFiles paths action = do
    saved <- traverse save paths
    action `finally` traverse_ restore saved
  where
    save path = do
        present <- doesFileExist path
        bytes <- if present then Just <$> ByteString.readFile path else pure Nothing
        pure (path, bytes)
    restore (path, Nothing) = removeIfPresent path
    restore (path, Just bytes) = writePrivateFile path bytes

removeIfPresent :: FilePath -> IO ()
removeIfPresent path = do
    present <- doesFileExist path
    if present then removeFile path else pure ()

restoredSiblingFixturePaths :: FilePath -> [FilePath]
restoredSiblingFixturePaths directory =
    (directory </> "fixture-test.dhall")
        : map
            ((directory </> "fixture-test") <>)
            [".handoff.key", ".handoff.pub", ".build.key", ".activation.key", ".activation.pub"]

sampleContext :: BinaryContext
sampleContext =
    BinaryContext
        { project = "demo"
        , binary = "demo"
        , sourceRoot = "/workspace/demo"
        , contextKind = VMProjectContainer
        , roleName = "vm-project-container"
        , parentChain =
            [ ContextFrame{frameKind = HostOrchestrator, frameBinary = "demo"}
            , ContextFrame{frameKind = VMOrchestrator, frameBinary = "demo"}
            ]
        , topologyFrames =
            [ TopologyFrame "host-orchestrator-0" "" HostProvider HostOrchestrator "host-orchestrator"
            , TopologyFrame "vm-orchestrator-1" "host-orchestrator-0" LimaVMProvider VMOrchestrator "vm-orchestrator"
            , TopologyFrame "vm-project-container-2" "vm-orchestrator-1" DockerContainerProvider VMProjectContainer "vm-project-container"
            ]
        , currentFrame = "vm-project-container-2"
        , -- exactly the set the VM-backed project-container placement requires
          -- (§ 15.9); an empty list is no longer a context that validates.
          runtimeWitnesses =
            [ RuntimeWitness WitnessUnixSocket "/var/run/docker.sock" ""
            , RuntimeWitness WitnessFileExists "/run/hostbootstrap/vm-provider" ""
            , RuntimeWitness WitnessEnvEquals "HOSTBOOTSTRAP_CURRENT_FRAME" "vm-project-container-2"
            ]
        , capabilities = [DockerSocket, ContainerRuntime, KindNetwork]
        , allowedCommandClasses = [TestWorkflowCommand, CheckCodeCommand, ConfigGenerationCommand]
        , childContextKinds = [ClusterService]
        }

testRequirement :: ContextRequirement
testRequirement =
    ContextRequirement
        { requiredProject = "demo"
        , requiredBinary = "demo"
        , requiredCommandClass = TestWorkflowCommand
        , requiredCapabilities = [DockerSocket, KindNetwork]
        }

{- | A fixture-backed project spec for the CLI-driving tests: the init builders
write/read a concrete 'Fixture.ProjectConfig' shape (so a written config
decodes back), and the suite is a trivial passing one (these tests never run
@test run@).
-}
fixtureSpec ::
    String ->
    ProjectSpec Fixture.ProjectConfig Fixture.TestConfig
fixtureSpec progName =
    fixtureSpecWithCheckCode progName (pure ())

fixtureSpecWithCheckCode ::
    String ->
    IO () ->
    ProjectSpec Fixture.ProjectConfig Fixture.TestConfig
fixtureSpecWithCheckCode progName checkAction =
    either (error . show) id $
        finalizeProjectSpec $
            addSteps
                (\_ _ -> [deployVMStep "fixture step" (StepFrame "host-orchestrator-0" "metal") (const (pure StepChanged))])
                ( addForwardChildPlan Fixture.refusingForwardChildPlan $
                    projectSpec
                        passingSuite
                        Fixture.fixtureCommonQuality
                        (projectActionExtension checkAction)
                        []
                        Fixture.testConfigCodec
                        (const (Fixture.defaultTestConfig (Fixture.Resources 4 "8GiB" "20GiB")))
                        ( \request ->
                            case request of
                                ProductionAssembly args ->
                                    Fixture.projectInit (T.pack progName) args
                                HarnessAssembly _ _ _ _ ->
                                    pureConfigAssembly
                                        ( Fixture.defaultProjectConfig
                                            (T.pack progName)
                                            "/workspace/demo"
                                            HostOrchestrator
                                        )
                        )
                )

runHostBootstrapCLI ::
    ProjectSpec Fixture.ProjectConfig Fixture.TestConfig ->
    IO ()
runHostBootstrapCLI spec = do
    projectName <- executableProjectName
    CLI.runHostBootstrapCLI (T.unpack projectName) spec

executableProjectName :: IO T.Text
executableProjectName = normalizeExecutableIdentity <$> getExecutablePath

passingSuite :: TestSuite
passingSuite =
    TestSuite (pure (Right ())) (\_ _ -> pure ()) [Case (either (error . show) id (mkCaseId "ok")) AssertOnce] (\_ _ -> pure AssertionPass) (pure ())

tests :: TestTree
tests =
    testGroup
        "ContextSpec"
        [ testCase "renderComposition renders the lift chain with the current frame highlighted" $
            renderComposition sampleContext
                @?= unlines
                    [ "composition (3 frames; current = vm-project-container-2):"
                    , "   . host-orchestrator-0  [HostProvider / HostOrchestrator]"
                    , "   . vm-orchestrator-1  [LimaVMProvider / VMOrchestrator]  (parent: host-orchestrator-0)"
                    , "  -> vm-project-container-2  [DockerContainerProvider / VMProjectContainer]  (parent: vm-orchestrator-1)"
                    ]
        , testCase "renderComposition marks only the host frame when it is current" $
            renderComposition sampleContext{currentFrame = "host-orchestrator-0"}
                @?= unlines
                    [ "composition (3 frames; current = host-orchestrator-0):"
                    , "  -> host-orchestrator-0  [HostProvider / HostOrchestrator]"
                    , "   . vm-orchestrator-1  [LimaVMProvider / VMOrchestrator]  (parent: host-orchestrator-0)"
                    , "   . vm-project-container-2  [DockerContainerProvider / VMProjectContainer]  (parent: vm-orchestrator-1)"
                    ]
        , testCase "renderComposition marks only the VM frame when it is current" $
            renderComposition sampleContext{currentFrame = "vm-orchestrator-1"}
                @?= unlines
                    [ "composition (3 frames; current = vm-orchestrator-1):"
                    , "   . host-orchestrator-0  [HostProvider / HostOrchestrator]"
                    , "  -> vm-orchestrator-1  [LimaVMProvider / VMOrchestrator]  (parent: host-orchestrator-0)"
                    , "   . vm-project-container-2  [DockerContainerProvider / VMProjectContainer]  (parent: vm-orchestrator-1)"
                    ]
        , testCase "projectConfigPathForExecutable uses the executable directory" $ do
            let exe = "/tmp/bin/demo"
            Schema.projectConfigPathForExecutable "demo" exe @?= takeDirectory exe </> "demo.dhall"
        , testCase "validateContext accepts a matching command context" $
            validateContext testRequirement sampleContext @?= Right sampleContext
        , testCase "validateContext rejects a project mismatch" $
            validateContext testRequirement{requiredProject = "other"} sampleContext
                @?= Left (ContextProjectMismatch "other" "demo")
        , testCase "validateContext rejects a binary mismatch" $
            validateContext testRequirement{requiredBinary = "other"} sampleContext
                @?= Left (ContextBinaryMismatch "other" "demo")
        , testCase "validateContext rejects a command not allowed in this context" $
            validateContext testRequirement{requiredCommandClass = HostOrchestratorCommand} sampleContext
                @?= Left (ContextCommandNotAllowed HostOrchestratorCommand VMProjectContainer)
        , testCase "validateContext rejects a missing capability" $
            validateContext testRequirement{requiredCapabilities = [KubernetesAPI]} sampleContext
                @?= Left (ContextCapabilityMissing KubernetesAPI)
        , testCase "hostOrchestratorContext records host capabilities and child context rules" $ do
            let host =
                    hostOrchestratorContext
                        "demo"
                        "demo"
                        "/workspace/demo"
            contextKind host @?= HostOrchestrator
            roleName host @?= "host-orchestrator"
            capabilities host @?= [HostTools, IncusProvider]
            childContextKinds host @?= [VMOrchestrator, ClusterService, Daemon, OneShotJob, TestHarness]
        , testCase "a cyclic parent chain is refused instead of diverging" $ do
            -- Root cardinality precedes ancestry, so this cycle is rootless.
            let cyclic =
                    sampleContext
                        { topologyFrames =
                            [ TopologyFrame "a" "b" HostProvider HostOrchestrator "a"
                            , TopologyFrame "b" "a" HostProvider VMOrchestrator "b"
                            ]
                        , currentFrame = "a"
                        , contextKind = HostOrchestrator
                        , parentChain = []
                        }
            validateTopology cyclic @?= Left (ContextTopologyRootCount 0)
        , localOption (mkTimeout 5000000) $ testCase "a cycle below a real root is refused, not walked forever" $ do
            let cyclic =
                    sampleContext
                        { topologyFrames =
                            [ TopologyFrame "host-orchestrator-0" "" HostProvider HostOrchestrator "host-orchestrator"
                            , TopologyFrame "x" "y" LimaVMProvider VMOrchestrator "x"
                            , TopologyFrame "y" "x" LimaVMProvider VMOrchestrator "y"
                            ]
                        , currentFrame = "host-orchestrator-0"
                        , contextKind = HostOrchestrator
                        , parentChain = []
                        }
            validateTopology cyclic @?= Left (ContextTopologyCycle "x")
        , testCase "a missing topology parent is refused before walking ancestry" $ do
            let dangling =
                    sampleContext
                        { topologyFrames =
                            [ TopologyFrame "root" "" HostProvider HostOrchestrator "root"
                            , TopologyFrame "child" "ghost" IncusVMProvider VMOrchestrator "child"
                            ]
                        , currentFrame = "root"
                        , contextKind = HostOrchestrator
                        , parentChain = []
                        }
            validateTopology dangling @?= Left (ContextTopologyParentMissing "child" "ghost")
        , testCase "duplicate frame identifiers are refused" $ do
            let duplicated =
                    sampleContext
                        { topologyFrames =
                            topologyFrames sampleContext
                                ++ [TopologyFrame "vm-orchestrator-1" "host-orchestrator-0" LimaVMProvider VMOrchestrator "again"]
                        }
            validateTopology duplicated
                @?= Left (ContextTopologyDuplicateFrame "vm-orchestrator-1")
        , testCase "an empty frame identifier is refused" $ do
            let empty =
                    sampleContext
                        { topologyFrames =
                            TopologyFrame "" "host-orchestrator-0" HostProvider VMOrchestrator "blank"
                                : topologyFrames sampleContext
                        }
            validateTopology empty @?= Left ContextTopologyEmptyFrameId
        , testCase "a topology with two roots is refused" $ do
            let twoRoots =
                    sampleContext
                        { topologyFrames =
                            topologyFrames sampleContext
                                ++ [TopologyFrame "other-root" "" HostProvider HostOrchestrator "other"]
                        }
            validateTopology twoRoots @?= Left (ContextTopologyRootCount 2)
        , localOption (mkTimeout 5000000) $ testCase "a detached two-frame cycle is refused" $ do
            let orphaned =
                    sampleContext
                        { topologyFrames =
                            topologyFrames sampleContext
                                ++ [ TopologyFrame "island-a" "island-b" HostProvider ClusterService "a"
                                   , TopologyFrame "island-b" "island-a" HostProvider ClusterService "b"
                                   ]
                        }
            validateTopology orphaned @?= Left (ContextTopologyCycle "island-a")
        , testCase "an illegal child kind is refused" $ do
            let illegal =
                    sampleContext
                        { topologyFrames =
                            topologyFrames sampleContext
                                ++ [TopologyFrame "build-3" "vm-project-container-2" DockerContainerProvider ImageBuildContainer "build"]
                        }
            validateTopology illegal
                @?= Left
                    ( ContextTopologyIllegalChild
                        "build-3"
                        VMProjectContainer
                        ImageBuildContainer
                    )
        , testCase "a parentChain that disagrees with the edges is refused" $ do
            let lying =
                    sampleContext
                        { parentChain =
                            [ContextFrame{frameKind = HostOrchestrator, frameBinary = "demo"}]
                        }
            case validateTopology lying of
                Left (ContextParentChainMismatch declared derived) -> do
                    declared @?= [HostOrchestrator]
                    derived @?= [HostOrchestrator, VMOrchestrator]
                other ->
                    assertFailure ("expected a parentChain mismatch, got " ++ show other)
        , testCase "the well-formed demo topology validates" $
            validateTopology sampleContext @?= Right ()
        , testCase "a non-leaf primary cannot union service-run authority" $ do
            -- The former behaviour unioned any role into any primary, so an
            -- operator could name an extra role and self-grant authority the
            -- placement cannot hold (§ 15.9).
            let host =
                    hostOrchestratorContext
                        "demo"
                        "demo"
                        "/workspace/demo"
            case addRole ClusterService host of
                Left (ContextRoleAdditionRefused HostOrchestrator ClusterService) -> pure ()
                other ->
                    assertFailure
                        ("expected a refused role addition, got " ++ show (fmap contextKind other))
        , testCase "a daemon primary cannot union project or host-orchestrator authority" $ do
            let daemon =
                    contextForKind "demo" "demo" "/workspace/demo" Daemon
            case addRole HostOrchestrator daemon of
                Left (ContextRoleAdditionRefused Daemon HostOrchestrator) -> pure ()
                other ->
                    assertFailure
                        ("expected a refused role addition, got " ++ show (fmap contextKind other))
            addRole OneShotJob daemon @?= Left (ContextRoleAdditionRefused Daemon OneShotJob)
            addRole VMProjectContainer daemon @?= Left (ContextRoleAdditionRefused Daemon VMProjectContainer)
        , testCase "an image-build container cannot union cluster-lifecycle authority" $ do
            let build =
                    contextForKind "demo" "demo" "/workspace/demo" ImageBuildContainer
            case addRole VMProjectContainer build of
                Left (ContextRoleAdditionRefused ImageBuildContainer VMProjectContainer) -> pure ()
                other ->
                    assertFailure
                        ("expected a refused role addition, got " ++ show (fmap contextKind other))
        , testCase "a leaf service placement may also serve another service role" $ do
            let service =
                    contextForKind "demo" "demo" "/workspace/demo" ClusterService
            case addRole Daemon service of
                Right dual -> do
                    contextKind dual @?= ClusterService
                    commandAllowed dual ServiceCommand @?= True
                    commandAllowed dual DaemonCommand @?= True
                    commandAllowed dual ProjectCommand @?= False
                Left err ->
                    assertFailure ("expected a permitted role addition, got " ++ show err)
        , testCase "adding the primary's own role is an identity" $ do
            let service =
                    contextForKind "demo" "demo" "/workspace/demo" ClusterService
            addRole ClusterService service @?= Right service
        , testCase "roleAdditionAllowed is closed over every kind pair" $ do
            let permitted =
                    [ (primary, role)
                    | primary <- allContextKinds
                    , role <- allContextKinds
                    , roleAdditionAllowed primary role
                    ]
            -- Exactly the leaf-to-leaf service pairs, and nothing else.
            permitted
                @?= [ (ClusterService, ClusterService)
                    , (ClusterService, Daemon)
                    , (Daemon, ClusterService)
                    , (Daemon, Daemon)
                    ]
        , testCase "deriveContainerContext appends the VM frame without duplicating project resources" $ do
            let host =
                    hostOrchestratorContext
                        "demo"
                        "demo"
                        "/workspace/demo"
                vm = deriveVMContextWithProvider LimaVMProvider host "/vm/demo"
                ctr = deriveContainerContext vm "/workspace/demo"
            contextKind ctr @?= VMProjectContainer
            roleName ctr @?= "vm-project-container"
            parentChain ctr @?= [ContextFrame HostOrchestrator "demo", ContextFrame VMOrchestrator "demo"]
            currentFrame ctr @?= "vm-project-container-2"
            topologyFrames ctr
                @?= [ TopologyFrame "host-orchestrator-0" "" HostProvider HostOrchestrator "host-orchestrator"
                    , TopologyFrame "vm-orchestrator-1" "host-orchestrator-0" LimaVMProvider VMOrchestrator "vm-orchestrator"
                    , TopologyFrame "vm-project-container-2" "vm-orchestrator-1" DockerContainerProvider VMProjectContainer "vm-project-container"
                    ]
            commandAllowed ctr CheckCodeCommand @?= True
            validateContext testRequirement ctr @?= Right ctr
        , testCase "deriveVMContext and deriveServiceContext preserve identity and enforce narrower roles" $ do
            let host =
                    hostOrchestratorContext
                        "demo"
                        "demo"
                        "/workspace/demo"
                vm = deriveVMContext host "/workspace/demo"
                svc = deriveServiceContext vm "/srv/demo"
            contextKind vm @?= VMOrchestrator
            roleName vm @?= "vm-orchestrator"
            parentChain vm @?= [ContextFrame HostOrchestrator "demo"]
            contextKind svc @?= ClusterService
            roleName svc @?= "cluster-service"
            parentChain svc @?= [ContextFrame HostOrchestrator "demo", ContextFrame VMOrchestrator "demo"]
            commandAllowed svc ServiceCommand @?= True
            commandAllowed svc HostOrchestratorCommand @?= False
        , testCase "daemon contexts are leaf service authorities, not project lifecycle authorities" $ do
            let host =
                    hostOrchestratorContext
                        "demo"
                        "demo"
                        "/workspace/demo"
                daemon = deriveHostDaemonContext host "/workspace/demo"
                serviceReq = contextRequirement "demo" ServiceCommand []
                projectReq = contextRequirement "demo" ClusterLifecycleCommand []
            contextKind daemon @?= Daemon
            roleName daemon @?= "daemon"
            commandAllowed daemon ServiceCommand @?= True
            commandAllowed daemon DaemonCommand @?= True
            commandAllowed daemon ClusterLifecycleCommand @?= False
            validateContext serviceReq daemon @?= Right daemon
            validateContext projectReq daemon @?= Left (ContextCommandNotAllowed ClusterLifecycleCommand Daemon)
        , testCase "daemon placement constructors distinguish host-resident and in-cluster configs" $ do
            let host =
                    hostOrchestratorContext
                        "demo"
                        "demo"
                        "/workspace/demo"
                vm = deriveVMContextWithProvider LimaVMProvider host "/vm/demo"
                ctr = deriveContainerContext vm "/workspace/demo"
                hostDaemon = deriveHostDaemonContext host "/workspace/daemon"
                clusterDaemon = deriveClusterDaemonContext ctr "/srv/daemon"
            providerOf hostDaemon @?= Just HostProvider
            providerOf clusterDaemon @?= Just KubernetesProvider
            assertBool
                "host daemon has a frame witness"
                (RuntimeWitness WitnessEnvEquals "HOSTBOOTSTRAP_CURRENT_FRAME" (currentFrame hostDaemon) `elem` runtimeWitnesses hostDaemon)
            assertBool
                "cluster daemon has the service-account witness"
                ( RuntimeWitness WitnessFileExists "/var/run/secrets/kubernetes.io/serviceaccount/token" ""
                    `elem` runtimeWitnesses clusterDaemon
                )
        , testCase "only a cluster daemon may acquire cluster-service authority" $ do
            let host =
                    hostOrchestratorContext
                        "demo"
                        "demo"
                        "/workspace/demo"
                vm = deriveVMContextWithProvider LimaVMProvider host "/vm/demo"
                container = deriveContainerContext vm "/workspace/demo"
                hostDaemon = deriveHostDaemonContext host "/workspace/daemon"
                clusterDaemon = deriveClusterDaemonContext container "/srv/daemon"
            validateTopology hostDaemon @?= Right ()
            validateTopology clusterDaemon @?= Right ()
            providerOf hostDaemon @?= Just HostProvider
            providerOf clusterDaemon @?= Just KubernetesProvider
            addRole ClusterService hostDaemon
                @?= Left (ContextRoleAdditionRefused Daemon ClusterService)
            case addRole ClusterService clusterDaemon of
                Left failure -> assertFailure ("expected cluster-service authority, got " ++ show failure)
                Right granted -> do
                    contextKind granted @?= Daemon
                    contextPlacement granted @?= Right ClusterDaemonPlacement
                    commandAllowed granted ServiceCommand @?= True
                    assertBool "cluster-service authority includes the Kubernetes API" $
                        KubernetesAPI `elem` capabilities granted
        , testCase "wrong-frame daemon witness fails before daemon dispatch" $
            withEnvironmentValue "HOSTBOOTSTRAP_CURRENT_FRAME" (Just "host-orchestrator-0") $ do
                let host =
                        hostOrchestratorContext
                            "demo"
                            "demo"
                            "/workspace/demo"
                    daemon = deriveHostDaemonContext host "/workspace/daemon"
                    expectedWitness = RuntimeWitness WitnessEnvEquals "HOSTBOOTSTRAP_CURRENT_FRAME" (currentFrame daemon)
                    req = contextRequirement "demo" ServiceCommand []
                contextRequiredWitnesses daemon @?= Right (runtimeWitnesses daemon)
                result <- validateRuntimeContext req daemon
                case result of
                    Left (ContextRuntimeWitnessFailed witness detail) -> do
                        witness @?= expectedWitness
                        assertBool
                            "env witness reports the actual wrong frame"
                            ("environment HOSTBOOTSTRAP_CURRENT_FRAME was \"host-orchestrator-0\"" `isInfixOfS` detail)
                    other -> assertFailure ("expected runtime witness failure, got " ++ show other)
        , testCase "standaloneContainerContext is the Dockerfile bootstrap context" $ do
            let ctr = standaloneContainerContext "demo" "demo" "/workspace/demo"
            contextKind ctr @?= ImageBuildContainer
            roleName ctr @?= "image-build-container"
            parentChain ctr @?= []
            commandAllowed ctr CheckCodeCommand @?= True
            commandAllowed ctr TestWorkflowCommand @?= False
        , testCase "image-build context rejects direct test workflow execution" $ do
            let img = imageBuildContainerContext "demo" "demo" "/workspace/demo"
            validateContext testRequirement img
                @?= Left (ContextCommandNotAllowed TestWorkflowCommand ImageBuildContainer)
        , testCase "standalone VM-project-container config cannot authorize a VM-scoped workflow" $ do
            let ctr =
                    contextForKind
                        "demo"
                        "demo"
                        "/workspace/demo"
                        VMProjectContainer
            validateContext testRequirement ctr
                @?= Left (ContextRequiredAncestorMissing VMProjectContainer VMOrchestrator)
        , testCase "explicit Linux GPU direct project-container context skips only the VM ancestor" $ do
            let host =
                    hostOrchestratorContext
                        "demo"
                        "demo"
                        "/workspace/demo"
                direct = deriveLinuxGpuContainerContext host "/workspace/demo"
            contextKind direct @?= VMProjectContainer
            roleName direct @?= "linux-gpu-project-container"
            parentChain direct @?= [ContextFrame HostOrchestrator "demo"]
            currentFrame direct @?= "vm-project-container-1"
            topologyFrames direct
                @?= [ TopologyFrame "host-orchestrator-0" "" HostProvider HostOrchestrator "host-orchestrator"
                    , TopologyFrame "vm-project-container-1" "host-orchestrator-0" DockerContainerProvider VMProjectContainer "linux-gpu-project-container"
                    ]
            assertBool
                "direct topology is explicitly marked Linux GPU"
                (RuntimeWitness WitnessEnvEquals "HOSTBOOTSTRAP_DIRECT_CONTAINER" "linux-gpu" `elem` runtimeWitnesses direct)
            validateContext testRequirement direct @?= Right direct
        , testCase "host-backed project-container that drops the Linux GPU witness is rejected" $ do
            let host =
                    hostOrchestratorContext
                        "demo"
                        "demo"
                        "/workspace/demo"
                direct = deriveLinuxGpuContainerContext host "/workspace/demo"
                gpuWitness = RuntimeWitness WitnessEnvEquals "HOSTBOOTSTRAP_DIRECT_CONTAINER" "linux-gpu"
                missingExplicitWitness =
                    direct{runtimeWitnesses = filter (/= gpuWitness) (runtimeWitnesses direct)}
            -- The placement is structural, so dropping the witness no longer
            -- changes which lane the frame is in; it makes the declared set
            -- incomplete for that lane.
            validateContext testRequirement missingExplicitWitness
                @?= Left (ContextWitnessSetMismatch [gpuWitness] [])
        , testCase "declaring the Linux GPU witness cannot fabricate the direct placement" $ do
            let host =
                    hostOrchestratorContext
                        "demo"
                        "demo"
                        "/workspace/demo"
                vm = deriveVMContextWithProvider LimaVMProvider host "/vm/demo"
                gpuWitness = RuntimeWitness WitnessEnvEquals "HOSTBOOTSTRAP_DIRECT_CONTAINER" "linux-gpu"
                -- A VM-backed container asserting the direct-lane fact.
                ctr = deriveContainerContext vm "/workspace/demo"
                selfAsserted = ctr{runtimeWitnesses = gpuWitness : runtimeWitnesses ctr}
            isExplicitLinuxGpuContainer selfAsserted @?= False
            validateContext testRequirement selfAsserted
                @?= Left (ContextWitnessSetMismatch [] [gpuWitness])
        , testCase "a placement's required witness set is exact" $ do
            let host = hostOrchestratorContext "demo" "demo" "/workspace/demo"
                vm = deriveVMContextWithProvider LimaVMProvider host "/vm/demo"
                ctr = deriveContainerContext vm "/workspace/demo"
                req = contextRequirement "demo" CheckCodeCommand []
                frameWitness = RuntimeWitness WitnessEnvEquals "HOSTBOOTSTRAP_CURRENT_FRAME" (currentFrame ctr)
                dockerWitness = RuntimeWitness WitnessUnixSocket "/var/run/docker.sock" ""
            contextPlacement ctr @?= Right VMBackedProjectContainerPlacement
            contextRequiredWitnesses ctr @?= Right (runtimeWitnesses ctr)
            -- omitted
            validateContext req ctr{runtimeWitnesses = filter (/= dockerWitness) (runtimeWitnesses ctr)}
                @?= Left (ContextWitnessSetMismatch [dockerWitness] [])
            -- empty
            case validateContext req ctr{runtimeWitnesses = []} of
                Left (ContextWitnessSetMismatch missing []) -> length missing @?= 3
                other -> assertFailure ("expected a set mismatch, got " ++ show other)
            -- duplicated
            validateContext req ctr{runtimeWitnesses = frameWitness : runtimeWitnesses ctr}
                @?= Left (ContextWitnessDuplicate frameWitness)
            -- contradictory: the same key required to hold two different values
            let contradictory =
                    RuntimeWitness WitnessEnvEquals "HOSTBOOTSTRAP_CURRENT_FRAME" "somewhere-else"
            validateContext req ctr{runtimeWitnesses = contradictory : runtimeWitnesses ctr}
                @?= Left (ContextWitnessDuplicate contradictory)
            -- irrelevant
            let irrelevant = RuntimeWitness WitnessExecutable "sudo" ""
            validateContext req ctr{runtimeWitnesses = irrelevant : runtimeWitnesses ctr}
                @?= Left (ContextWitnessSetMismatch [] [irrelevant])
        , testCase "a stale frame witness diagnostic names the expected and declared values" $ do
            let host = hostOrchestratorContext "demo" "demo" "/workspace/demo"
                daemon = deriveHostDaemonContext host "/workspace/daemon"
                expectedWitness = RuntimeWitness WitnessEnvEquals "HOSTBOOTSTRAP_CURRENT_FRAME" (currentFrame daemon)
                declaredWitness = RuntimeWitness WitnessEnvEquals "HOSTBOOTSTRAP_CURRENT_FRAME" "retired-daemon-frame"
                stale = daemon{runtimeWitnesses = [declaredWitness]}
                expectedFailure = ContextWitnessSetMismatch [expectedWitness] [declaredWitness]
            validateContext (contextRequirement "demo" ServiceCommand []) stale @?= Left expectedFailure
            let diagnostic = contextErrorMessage expectedFailure
            assertBool "diagnostic identifies the frame witness kind and name" $
                "WitnessEnvEquals \"HOSTBOOTSTRAP_CURRENT_FRAME\"" `isInfixOfS` diagnostic
            assertBool "diagnostic includes the expected frame" $
                T.unpack (currentFrame daemon) `isInfixOfS` diagnostic
            assertBool "diagnostic includes the declared stale frame" $
                "retired-daemon-frame" `isInfixOfS` diagnostic
        , testCase "a forged leaf config cannot self-declare orchestration authority" $ do
            -- `allowedCommandClasses` is a DECLARED list: `addRole` refuses the
            -- pair, but the bytes on disk are the operator's. The placement the
            -- validated topology derives is what decides (§ X).
            let host = hostOrchestratorContext "demo" "demo" "/workspace/demo"
                daemon = deriveHostDaemonContext host "/workspace/daemon"
                forged =
                    daemon
                        { allowedCommandClasses =
                            allowedCommandClasses daemon
                                ++ [ClusterLifecycleCommand, HostOrchestratorCommand]
                        }
                upReq = contextRequirement "demo" ClusterLifecycleCommand []
                downReq = contextRequirement "demo" HostOrchestratorCommand []
            -- the declared list now says yes
            commandAllowed forged ClusterLifecycleCommand @?= True
            commandAllowed forged HostOrchestratorCommand @?= True
            -- and the placement still says no, for both verbs
            validateContext upReq forged
                @?= Left
                    (ContextPlacementRefusesCommand ClusterLifecycleCommand HostDaemonPlacement False)
            validateContext downReq forged
                @?= Left
                    (ContextPlacementRefusesCommand HostOrchestratorCommand HostDaemonPlacement False)
        , testCase "down/destroy require the chain root, not merely an orchestration frame" $ do
            let host = hostOrchestratorContext "demo" "demo" "/workspace/demo"
                vm = deriveVMContextWithProvider LimaVMProvider host "/vm/demo"
                forged =
                    vm{allowedCommandClasses = allowedCommandClasses vm ++ [HostOrchestratorCommand]}
                upReq = contextRequirement "demo" ClusterLifecycleCommand []
                downReq = contextRequirement "demo" HostOrchestratorCommand []
            isRootFrame host @?= True
            isRootFrame vm @?= False
            -- a VM orchestrator interprets the chain, so `up` is its verb …
            validateContext upReq vm @?= Right vm
            -- … but the unwind belongs to the root frame alone.
            validateContext downReq forged
                @?= Left
                    ( ContextPlacementRefusesCommand
                        HostOrchestratorCommand
                        (VMOrchestratorPlacement LimaVMProvider)
                        False
                    )
        , testCase "a root frame that is not the host orchestrator cannot unwind the chain" $ do
            -- A single-frame topology rooted at a VM orchestrator is structurally
            -- legal, so the empty-parent half alone would authorize `destroy`.
            -- The root-KIND half is what refuses it.
            let rooted =
                    (contextForKind "demo" "demo" "/workspace/demo" VMOrchestrator)
                        { allowedCommandClasses =
                            allowedCommandClasses
                                (contextForKind "demo" "demo" "/workspace/demo" VMOrchestrator)
                                ++ [HostOrchestratorCommand]
                        }
                downReq = contextRequirement "demo" HostOrchestratorCommand []
            isRootFrame rooted @?= True
            validateTopology rooted @?= Right ()
            validateContext downReq rooted
                @?= Left
                    ( ContextPlacementRefusesCommand
                        HostOrchestratorCommand
                        (VMOrchestratorPlacement IncusVMProvider)
                        True
                    )
        , testCase "the host orchestrator at the chain root hosts every lifecycle verb" $ do
            let host = hostOrchestratorContext "demo" "demo" "/workspace/demo"
            validateContext (contextRequirement "demo" ClusterLifecycleCommand []) host
                @?= Right host
            validateContext (contextRequirement "demo" HostOrchestratorCommand []) host
                @?= Right host
        , testCase "placementAllowsCommand is closed over every placement and class" $ do
            let placements =
                    [ HostOrchestratorPlacement
                    , VMOrchestratorPlacement IncusVMProvider
                    , VMOrchestratorPlacement LimaVMProvider
                    , VMOrchestratorPlacement Wsl2VMProvider
                    , VMBackedProjectContainerPlacement
                    , DirectLinuxGpuContainerPlacement
                    , ImageBuildContainerPlacement
                    , ClusterServicePlacement
                    , ClusterDaemonPlacement
                    , HostDaemonPlacement
                    , OneShotJobPlacement
                    , TestHarnessPlacement
                    ]
                classes =
                    [ EnsureCommand
                    , ConfigInspectionCommand
                    , ConfigGenerationCommand
                    , ContextCreationCommand
                    , ClusterLifecycleCommand
                    , TestWorkflowCommand
                    , CheckCodeCommand
                    , HostOrchestratorCommand
                    , DaemonCommand
                    , ServiceCommand
                    , ProjectCommand
                    ]
                refused atRoot =
                    [ (placement, cls)
                    | placement <- placements
                    , cls <- classes
                    , not (placementAllowsCommand placement atRoot cls)
                    ]
                host = hostOrchestratorContext "demo" "demo" "/workspace/demo"
            forM_ [IncusVMProvider, LimaVMProvider, Wsl2VMProvider] $ \provider ->
                contextPlacement (deriveVMContextWithProvider provider host "/vm/demo")
                    @?= Right (VMOrchestratorPlacement provider)
            forM_ [False, True] $ \atRoot -> do
                let actualRefusals = refused atRoot
                -- The five leaves cannot interpret `up` at either root-ness.
                map fst (filter ((== ClusterLifecycleCommand) . snd) actualRefusals)
                    @?= [ ImageBuildContainerPlacement
                        , ClusterServicePlacement
                        , ClusterDaemonPlacement
                        , HostDaemonPlacement
                        , OneShotJobPlacement
                        ]
                map fst (filter ((== HostOrchestratorCommand) . snd) actualRefusals)
                    @?= (if atRoot then filter (/= HostOrchestratorPlacement) placements else placements)
                filter (\(_, cls) -> cls `notElem` [ClusterLifecycleCommand, HostOrchestratorCommand]) actualRefusals
                    @?= []
            placementAllowsCommand HostOrchestratorPlacement False HostOrchestratorCommand @?= False
            placementAllowsCommand HostOrchestratorPlacement True HostOrchestratorCommand @?= True
        , testCase "a kind its provider cannot own is refused before authorization" $ do
            let host = hostOrchestratorContext "demo" "demo" "/workspace/demo"
                svc = deriveServiceContext host "/srv/demo"
                relabelled =
                    svc
                        { topologyFrames =
                            map
                                ( \f ->
                                    if topologyFrameId f == currentFrame svc
                                        then f{topologyProvider = HostProvider}
                                        else f
                                )
                                (topologyFrames svc)
                        }
                req = contextRequirement "demo" ConfigInspectionCommand []
            validateContext req relabelled
                @?= Left (ContextTopologyIllegalProvider (currentFrame svc) ClusterService HostProvider)
        , testCase "validateRuntimeContext verifies the derived witness set, not a declared one" $
            withSystemTempDirectory "hostbootstrap-witness" $ \dir -> do
                let host = hostOrchestratorContext "demo" "demo" "/workspace/demo"
                    daemon = deriveHostDaemonContext host "/workspace/daemon"
                    req = contextRequirement "demo" ServiceCommand []
                    marker = dir </> "marker"
                    plantedWitness = RuntimeWitness WitnessFileExists (T.pack marker) ""
                TIO.writeFile marker "ok"
                -- A satisfiable witness the placement does not require cannot be
                -- added to stand in for one it does.
                validateRuntimeContext req daemon{runtimeWitnesses = [plantedWitness]}
                    >>= ( @?=
                            Left
                                ( ContextWitnessSetMismatch
                                    (runtimeWitnesses daemon)
                                    [plantedWitness]
                                )
                        )
                -- With the exact required set declared, the environment decides.
                withEnvironmentValue "HOSTBOOTSTRAP_CURRENT_FRAME" Nothing $ do
                    result <- validateRuntimeContext req daemon
                    case result of
                        Left (ContextRuntimeWitnessFailed witness detail) -> do
                            witness @?= RuntimeWitness WitnessEnvEquals "HOSTBOOTSTRAP_CURRENT_FRAME" (currentFrame daemon)
                            assertBool
                                "reports the unset frame variable"
                                ("HOSTBOOTSTRAP_CURRENT_FRAME is unset" `isInfixOfS` detail)
                        other -> assertFailure ("expected a runtime witness failure, got " ++ show other)
        , testCase "normal CLI commands fail fast when the sibling context is absent" $ do
            projectName <- executableProjectName
            path <- Schema.siblingProjectConfigPath projectName
            withRestoredFiles [path] $ do
                removeIfPresent path
                doesFileExist path >>= (@?= False)
                assertSiblingGateRefuses
                    projectName
                    CheckCodeCommand
                    ("project config: missing " <> path <> "; run `" <> T.unpack projectName <> " project init`")
        , testCase "the sibling gate refuses invalid UTF-8 before running its callback" $ do
            projectName <- executableProjectName
            path <- Schema.siblingProjectConfigPath projectName
            let invalidBytes = ByteString.pack [0xff]
            case TE.decodeUtf8' invalidBytes of
                Right _ -> assertFailure "the invalid UTF-8 fixture decoded successfully"
                Left decodeFailure ->
                    withRestoredFiles [path] $ do
                        ByteString.writeFile path invalidBytes
                        assertSiblingGateRefuses
                            projectName
                            CheckCodeCommand
                            ("project config: failed to decode UTF-8 in " <> path <> ": " <> takeWhile (/= '\n') (show decodeFailure))
        , testCase "the sibling gate refuses an unauthorized context before running its callback" $ do
            projectName <- executableProjectName
            path <- Schema.siblingProjectConfigPath projectName
            let cfg = Fixture.defaultProjectConfig projectName "." HostOrchestrator
            withRestoredFiles [path] $ do
                Schema.writeProjectConfigFile Fixture.projectConfigCodec path cfg
                assertSiblingGateRefuses
                    projectName
                    ServiceCommand
                    "binary context: command ServiceCommand is not allowed in HostOrchestrator"
        , testCase "normal CLI commands run when the sibling project config authorizes them" $ do
            projectName <- executableProjectName
            let spec = fixtureSpec (T.unpack projectName)
            Fixture.withCheckCodeProject HostOrchestrator ["src"] $ \_ -> do
                result <-
                    try (withArgs ["check-code"] (runHostBootstrapCLI spec)) ::
                        IO (Either ExitCode ())
                result @?= Right ()
        , testCase "check-code refuses before any check when the sibling config is absent" $ do
            projectName <- executableProjectName
            path <- Schema.siblingProjectConfigPath projectName
            checked <- newIORef False
            let spec = fixtureSpecWithCheckCode (T.unpack projectName) (writeIORef checked True)
            withRestoredFiles [path] $ do
                removeIfPresent path
                (result, diagnostic) <-
                    captureSiblingGateStderr $
                        withArgs ["check-code"] (runHostBootstrapCLI spec)
                result @?= Left (ExitFailure 1)
                T.unpack diagnostic @?= "project config: missing " <> path <> "; run `" <> T.unpack projectName <> " project init`\n"
                readIORef checked >>= (@?= False)
        , testCase "service-role siblings refuse project gates and check-code before callbacks" $ do
            projectName <- executableProjectName
            path <- Schema.siblingProjectConfigPath projectName
            roleWire <- renderSiblingServiceWire projectName
            let bytes = TE.encodeUtf8 roleWire
            withRestoredFiles [path] $ do
                ByteString.writeFile path bytes
                withProductionProjectCodec @Fixture.ProjectConfig $ \codec -> do
                    called <- newIORef False
                    (result, diagnostic) <-
                        captureSiblingGateStderr $
                            Schema.withSiblingProjectConfigContext codec projectName CheckCodeCommand [] $ \_ _ ->
                                writeIORef called True
                    result @?= Left (ExitFailure 1)
                    readIORef called >>= (@?= False)
                    assertServiceWireRefusal path diagnostic
                checked <- newIORef False
                let spec = fixtureSpecWithCheckCode (T.unpack projectName) (writeIORef checked True)
                (result, diagnostic) <-
                    captureSiblingGateStderr $
                        withArgs ["check-code"] (runHostBootstrapCLI spec)
                result @?= Left (ExitFailure 1)
                readIORef checked >>= (@?= False)
                assertServiceWireRefusal path diagnostic
                ByteString.readFile path >>= (@?= bytes)
        , testCase "project init writes a project-local config before sibling context gating" $
            withSystemTempDirectory "hostbootstrap-config-init" $ \dir -> do
                projectName <- executableProjectName
                let path = dir </> T.unpack projectName <> ".dhall"
                withArgs
                    [ "project"
                    , "init"
                    , "--role"
                    , "image-build-container"
                    , "--output"
                    , path
                    , "--source-root"
                    , "/workspace/demo"
                    , "--dockerfile"
                    , "demo/docker/Dockerfile"
                    , "--cpu"
                    , "6"
                    , "--memory"
                    , "10GiB"
                    , "--storage"
                    , "80GiB"
                    , "--ha-replicas"
                    , "3"
                    ]
                    (runHostBootstrapCLI (fixtureSpec (T.unpack projectName)))
                decoded <- Fixture.decodeProjectConfigFile path
                let Fixture.ProjectConfig cfgDockerfile cfgResources cfgContext cfgDeploy = decoded
                cfgDockerfile @?= "demo/docker/Dockerfile"
                cfgResources @?= Fixture.Resources 6 "10GiB" "80GiB"
                cfgDeploy @?= Fixture.DeployConfig 3
                project cfgContext @?= projectName
                binary cfgContext @?= projectName
                contextKind cfgContext @?= ImageBuildContainer
                sourceRoot cfgContext @?= "/workspace/demo"
        , testCase "project init refuses incompatible roles without publishing a config" $
            withSystemTempDirectory "hostbootstrap-config-init-role-refusal" $ \dir -> do
                projectName <- executableProjectName
                let path = dir </> T.unpack projectName <> ".dhall"
                (result, diagnostic) <-
                    captureSiblingGateStderr $
                        withArgs
                            ["project", "init", "--role", "daemon", "--also-role", "one-shot", "--output", path]
                            (runHostBootstrapCLI (fixtureSpec (T.unpack projectName)))
                result @?= Left (ExitFailure 1)
                assertBool "the assembler's role refusal is reported" $
                    T.pack (contextErrorMessage (ContextRoleAdditionRefused Daemon OneShotJob)) `T.isInfixOf` diagnostic
                doesFileExist path >>= (@?= False)
        , testCase "project init supplies the project defaults for omitted knobs" $
            withSystemTempDirectory "hostbootstrap-config-init-defaults" $ \dir -> do
                projectName <- executableProjectName
                let path = dir </> T.unpack projectName <> ".dhall"
                withArgs
                    [ "project"
                    , "init"
                    , "--output"
                    , path
                    , "--source-root"
                    , "/workspace/demo"
                    ]
                    (runHostBootstrapCLI (fixtureSpec (T.unpack projectName)))
                decoded <- Fixture.decodeProjectConfigFile path
                let Fixture.ProjectConfig cfgDockerfile cfgResources _ cfgDeploy = decoded
                -- The fixture's projectInit defaults: cpu 4 / 8GiB / 20GiB,
                -- haReplicas 1, dockerfile docker/Dockerfile (none came from flags).
                cfgDockerfile @?= "docker/Dockerfile"
                cfgResources @?= Fixture.Resources 4 "8GiB" "20GiB"
                cfgDeploy @?= Fixture.DeployConfig 1
        , testCase "project init leaves an omitted source-root to the project assembler" $
            withSystemTempDirectory "hostbootstrap-config-init-root" $ \dir ->
                withSystemTempDirectory "hostbootstrap-config-init-source" $ \source -> do
                    projectName <- executableProjectName
                    let path = dir </> "demo.dhall"
                    withCurrentDirectory source $
                        withArgs
                            [ "project"
                            , "init"
                            , "--output"
                            , path
                            ]
                            (runHostBootstrapCLI (fixtureSpec (T.unpack projectName)))
                    Fixture.ProjectConfig _ _ cfgContext _ <- Fixture.decodeProjectConfigFile path
                    sourceRoot cfgContext @?= "."
        , testCase "withRestoredFiles removes all six siblings that were originally absent" $
            withSystemTempDirectory "hostbootstrap-restored-absent" $ \directory -> do
                let paths = restoredSiblingFixturePaths directory
                traverse doesFileExist paths >>= (@?= replicate 6 False)
                ran <- newIORef False
                withRestoredFiles paths $ do
                    writeIORef ran True
                    traverse_ (\path -> ByteString.writeFile path (ByteString.pack [0, 255, 13, 10])) paths
                    traverse doesFileExist paths >>= (@?= replicate 6 True)
                readIORef ran >>= (@?= True)
                traverse doesFileExist paths >>= (@?= replicate 6 False)
        , testCase "withRestoredFiles restores each existing sibling's exact binary bytes" $
            withSystemTempDirectory "hostbootstrap-restored-existing" $ \directory -> do
                let paths = restoredSiblingFixturePaths directory
                    originals =
                        [ (path, ByteString.pack [0, 255, index, 13, 10, 128])
                        | (path, index) <- zip paths [1 .. 6]
                        ]
                traverse_ (uncurry ByteString.writeFile) originals
                ran <- newIORef False
                withRestoredFiles paths $ do
                    writeIORef ran True
                    traverse_ (\path -> ByteString.writeFile path "replacement bytes") paths
                readIORef ran >>= (@?= True)
                traverse ByteString.readFile paths >>= (@?= map snd originals)
        , testCase "project init provisions the root identity under every spelling of the default role" $
            -- The provisioning decision is about the role, and --role accepts
            -- aliases and normalises case and separators. A config written
            -- under an accepted alias is byte-identical to one written under
            -- the canonical spelling, so a decision taken on the raw text
            -- silently provisions nothing.
            mapM_
                (assertRootInitProvisions True)
                ["host-orchestrator", "host", "  HOST_Orchestrator  "]
        , testCase "project init at the sibling path provisions nothing for another role" $
            assertRootInitProvisions False "image-build-container"
        , testCase "project init --if-missing writes when absent and is a no-op when present" $
            withSystemTempDirectory "hostbootstrap-config-init-if-missing" $ \dir -> do
                projectName <- executableProjectName
                let path = dir </> T.unpack projectName <> ".dhall"
                    initArgs root =
                        [ "project"
                        , "init"
                        , "--output"
                        , path
                        , "--if-missing"
                        , "--source-root"
                        , root
                        ]
                -- Absent: --if-missing writes the default config.
                withArgs
                    (initArgs "/workspace/demo")
                    (runHostBootstrapCLI (fixtureSpec (T.unpack projectName)))
                before <- TIO.readFile path
                Fixture.ProjectConfig _ _ ctx0 _ <- Fixture.decodeProjectConfigFile path
                sourceRoot ctx0 @?= "/workspace/demo"
                -- Present: --if-missing is a no-op even with a different source-root, so the
                -- user-owned file is left byte-for-byte untouched.
                withArgs
                    (initArgs "/somewhere/else")
                    (runHostBootstrapCLI (fixtureSpec (T.unpack projectName)))
                after <- TIO.readFile path
                after @?= before
        , testCase "project init resolves one existing-output policy and refuses the pair" $
            withSystemTempDirectory "hostbootstrap-config-init-policy" $ \dir -> do
                projectName <- executableProjectName
                let path = dir </> T.unpack projectName <> ".dhall"
                    initArgs extra root =
                        ["project", "init", "--output", path, "--source-root", root] ++ extra
                    spec = fixtureSpec (T.unpack projectName)
                -- Refuse: the no-flag default will not overwrite what is there.
                withArgs (initArgs [] "/workspace/demo") (runHostBootstrapCLI spec)
                refused <-
                    try (withArgs (initArgs [] "/somewhere/else") (runHostBootstrapCLI spec)) ::
                        IO (Either ExitCode ())
                refused @?= Left (ExitFailure 1)
                Fixture.ProjectConfig _ _ afterRefusal _ <- Fixture.decodeProjectConfigFile path
                sourceRoot afterRefusal @?= "/workspace/demo"
                -- Overwrite: --force replaces it.
                withArgs (initArgs ["--force"] "/somewhere/else") (runHostBootstrapCLI spec)
                Fixture.ProjectConfig _ _ afterForce _ <- Fixture.decodeProjectConfigFile path
                sourceRoot afterForce @?= "/somewhere/else"
                -- The contradiction has no spelling: asking for both no longer parses.
                contradiction <-
                    try
                        ( withArgs
                            (initArgs ["--force", "--if-missing"] "/third/place")
                            (runHostBootstrapCLI spec)
                        ) ::
                        IO (Either ExitCode ())
                contradiction @?= Left (ExitFailure 1)
                Fixture.ProjectConfig _ _ afterBoth _ <- Fixture.decodeProjectConfigFile path
                sourceRoot afterBoth @?= "/somewhere/else"
        , frameAdmissionTests
        , lifecycleContextAdmissionTests
        ]

frameAdmissionTests :: TestTree
frameAdmissionTests =
    testGroup
        "plan-local current frame"
        [ testCase "admits the exact root prefix and jointly exposes semantic evidence" $
            withFramePlan hostFrameContext twoFramePlan $ \plan ->
                withCurrentFrame
                    plan
                    hostFrameContext
                    ( \current projectFrame validated ->
                        ( currentFrameId current
                        , projectFrameId projectFrame
                        , validatedContextValue validated
                        )
                    )
                    @?= Right
                        ( "host-orchestrator-0"
                        , "host-orchestrator-0"
                        , hostFrameContext
                        )
        , testCase "admits the exact deeper topology prefix at its endpoint" $
            withFramePlan vmFrameContext twoFramePlan $ \plan ->
                withCurrentFrame
                    plan
                    vmFrameContext
                    ( \current projectFrame validated ->
                        ( currentFrameId current
                        , projectFrameId projectFrame
                        , currentFrame (validatedContextValue validated)
                        )
                    )
                    @?= Right
                        ( "vm-orchestrator-1"
                        , "vm-orchestrator-1"
                        , "vm-orchestrator-1"
                        )
        , testCase "rejects context other than the exact plan-retained config context" $
            withFramePlan hostFrameContext twoFramePlan $ \plan -> do
                let supplied = hostFrameContext{binary = "other-binary"}
                case withCurrentFrame plan supplied (\_ _ _ -> ()) of
                    Left (FrameConfigContextMismatch expected observed) -> do
                        expected @?= hostFrameContext
                        observed @?= supplied
                    other ->
                        assertFailure
                            ("expected exact config-context mismatch, got " <> show other)
        , testCase "wraps the total context-topology validator's refusal" $ do
            let duplicate =
                    case topologyFrames hostFrameContext of
                        [rootFrame] ->
                            hostFrameContext
                                { topologyFrames = [rootFrame, rootFrame]
                                }
                        _ -> error "host frame fixture invariant violated"
            withFramePlan duplicate twoFramePlan $ \plan ->
                withCurrentFrame plan duplicate (\_ _ _ -> ())
                    @?= Left
                        ( FrameContextTopologyError
                            (ContextTopologyDuplicateFrame "host-orchestrator-0")
                        )
        , testCase "rejects a current frame absent from the validated context topology" $ do
            let absent = hostFrameContext{currentFrame = "absent"}
            withFramePlan absent twoFramePlan $ \plan ->
                withCurrentFrame plan absent (\_ _ _ -> ())
                    @?= Left
                        ( FrameContextTopologyError
                            (ContextCurrentFrameMissing "absent")
                        )
        , testCase "rejects a context current kind that disagrees with its topology frame" $ do
            let wrongKind = hostFrameContext{contextKind = VMOrchestrator}
            withFramePlan wrongKind twoFramePlan $ \plan ->
                withCurrentFrame plan wrongKind (\_ _ _ -> ())
                    @?= Left
                        ( FrameContextTopologyError
                            ( ContextCurrentFrameKindMismatch
                                "host-orchestrator-0"
                                VMOrchestrator
                                HostOrchestrator
                            )
                        )
        , testCase "rejects context frame identifiers outside the plan prefix" $ do
            let renamed =
                    case topologyFrames hostFrameContext of
                        [rootFrame] ->
                            hostFrameContext
                                { topologyFrames =
                                    [rootFrame{topologyFrameId = "other-root"}]
                                , currentFrame = "other-root"
                                }
                        _ -> error "host frame fixture invariant violated"
            withFramePlan renamed twoFramePlan $ \plan ->
                withCurrentFrame plan renamed (\_ _ _ -> ())
                    @?= Left
                        ( FrameTopologyIdsMismatch
                            ["host-orchestrator-0"]
                            ["other-root"]
                        )
        , testCase "rejects valid context parent edges outside the plan prefix" $
            withFramePlan branchedContainerContext threeFramePlan $ \plan ->
                withCurrentFrame plan branchedContainerContext (\_ _ _ -> ())
                    @?= Left
                        ( FrameTopologyParentEdgesMismatch
                            [ ("host-orchestrator-0", "vm-orchestrator-1")
                            , ("vm-orchestrator-1", "vm-project-container-2")
                            ]
                            [ ("host-orchestrator-0", "vm-orchestrator-1")
                            , ("host-orchestrator-0", "vm-project-container-2")
                            ]
                        )
        , testCase "rejects a current frame that is not the topology-prefix endpoint" $
            withFramePlan nonEndpointContext threeFramePlan $ \plan ->
                withCurrentFrame plan nonEndpointContext (\_ _ _ -> ())
                    @?= Left
                        ( FrameCurrentFrameEndpointMismatch
                            "vm-project-container-2"
                            "vm-orchestrator-1"
                        )
        , testCase "admission yields the exact current frame id" $
            withFramePlan hostFrameContext twoFramePlan $ \plan ->
                withCurrentFrame
                    plan
                    hostFrameContext
                    (\current _ _ -> currentFrameId current)
                    @?= Right "host-orchestrator-0"
        ]

lifecycleContextAdmissionTests :: TestTree
lifecycleContextAdmissionTests =
    testGroup
        "exact lifecycle context"
        [ testCase "admits the exact root context without exposing root authority" $
            withLifecycleContextPlan id twoFramePlan $ \root store plan context -> do
                admitted <-
                    withValidatedLifecycleContext
                        root
                        store
                        plan
                        context
                        (const (pure (1 :: Int)))
                admitted @?= Right 1
        , testCase "admits the exact nested context without a caller-selected child frame" $
            withLifecycleContextPlan
                (\rootContext -> deriveTestHarnessContext rootContext (sourceRoot rootContext))
                harnessFramePlan
                ( \root store plan context -> do
                    admitted <-
                        withValidatedLifecycleContext
                            root
                            store
                            plan
                            context
                            (const (pure (2 :: Int)))
                    admitted @?= Right 2
                )
        , testCase "command classes and capabilities do not participate in lifecycle-context admission" $
            withLifecycleContextPlan
                (\context -> context{allowedCommandClasses = [], capabilities = []})
                twoFramePlan
                ( \root store plan context -> do
                    admitted <-
                        withValidatedLifecycleContext
                            root
                            store
                            plan
                            context
                            (const (pure ()))
                    admitted @?= Right ()
                )
        , testCase "command independence does not weaken the topology-derived witness set" $
            let unexpected = RuntimeWitness WitnessFileExists "/not/a/root/witness" ""
             in withLifecycleContextPlan
                    ( \context ->
                        context
                            { allowedCommandClasses = []
                            , capabilities = []
                            , runtimeWitnesses = [unexpected]
                            }
                    )
                    twoFramePlan
                    ( \root store plan context -> do
                        admitted <-
                            withValidatedLifecycleContext
                                root
                                store
                                plan
                                context
                                (const (pure ()))
                        admitted
                            @?= Left
                                ( LifecycleContextBinaryContextError
                                    (ContextWitnessSetMismatch [] [unexpected])
                                )
                    )
        , testCase "fresh runtime witnesses admit only while the exact observation remains true" $
            withEnvironmentValue "HOSTBOOTSTRAP_CURRENT_FRAME" (Just "daemon-1") $
                withLifecycleContextPlan
                    (\rootContext -> deriveHostDaemonContext rootContext (sourceRoot rootContext))
                    daemonFramePlan
                    ( \root store plan context -> do
                        admitted <-
                            withValidatedLifecycleContext
                                root
                                store
                                plan
                                context
                                (const (pure True))
                        admitted @?= Right True
                        setEnv "HOSTBOOTSTRAP_CURRENT_FRAME" "replacement-frame"
                        drifted <-
                            withValidatedLifecycleContext
                                root
                                store
                                plan
                                context
                                (const (pure False))
                        case drifted of
                            Left
                                ( LifecycleContextBinaryContextError
                                        (ContextRuntimeWitnessFailed witness _)
                                    ) ->
                                    witness
                                        @?= RuntimeWitness
                                            WitnessEnvEquals
                                            "HOSTBOOTSTRAP_CURRENT_FRAME"
                                            "daemon-1"
                            other ->
                                assertFailure
                                    ("expected fresh witness refusal, got " ++ show other)
                    )
        , testCase "refuses a context project identity outside the admitted profile" $
            withLifecycleContextPlan
                (\context -> context{project = "other-project"})
                twoFramePlan
                ( \root store plan context -> do
                    admitted <-
                        withValidatedLifecycleContext root store plan context (const (pure ()))
                    admitted
                        @?= Left
                            ( LifecycleContextBinaryContextError
                                (ContextProjectMismatch (binary context) "other-project")
                            )
                )
        , testCase "refuses a context binary identity outside the admitted profile" $
            withLifecycleContextPlan
                (\context -> context{binary = "other-binary"})
                twoFramePlan
                ( \root store plan context -> do
                    admitted <-
                        withValidatedLifecycleContext root store plan context (const (pure ()))
                    admitted
                        @?= Left
                            ( LifecycleContextBinaryContextError
                                (ContextBinaryMismatch (project context) "other-binary")
                            )
                )
        , testCase "refuses a noncanonical context source root" $
            withLifecycleContextPlan
                (\context -> context{sourceRoot = sourceRoot context <> "/."})
                twoFramePlan
                ( \root store plan context -> do
                    admitted <-
                        withValidatedLifecycleContext root store plan context (const (pure ()))
                    admitted
                        @?= Left
                            ( LifecycleContextSourceRootMismatch
                                (canonicalProjectRootPath root)
                                (T.unpack (sourceRoot context))
                            )
                )
        , testCase "refuses a canonical root other than the plan-retained root before the callback" $
            withLifecycleContextPlan id twoFramePlan $
                \(_root :: CanonicalProjectRoot (Production projectId) rootId) store plan context ->
                    withSystemTempDirectory "hostbootstrap-lifecycle-other-root" $ \directory -> do
                        called <- newIORef False
                        rooted <-
                            withCanonicalProjectRoot
                                (directory </> "fixture.dhall")
                                directory
                                ( \(otherRoot :: CanonicalProjectRoot (Production projectId) otherRootId) ->
                                    withValidatedLifecycleContext
                                        otherRoot
                                        store
                                        plan
                                        context
                                        (\_ -> writeIORef called True)
                                )
                        case rooted of
                            Left failure -> assertFailure ("could not admit other root: " ++ show failure)
                            Right
                                ( Left
                                        (LifecycleContextPlanRootMismatch expected observed)
                                    ) -> do
                                    expected @?= directory
                                    observed @?= T.unpack (sourceRoot context)
                            Right other ->
                                assertFailure
                                    ("expected exact plan-root refusal, got " ++ show other)
                        readIORef called >>= (@?= False)
        , testCase "refuses a protected store opened at the wrong path" $
            withLifecycleContextPlan id twoFramePlan $ \root _store plan context -> do
                wrongStore <-
                    openProtectedStore (canonicalProjectRootPath root </> "wrong-store")
                        >>= either (fail . show) pure
                admitted <-
                    withValidatedLifecycleContext
                        root
                        wrongStore
                        plan
                        context
                        (const (pure ()))
                case admitted of
                    Left (LifecycleContextStoreRootMismatch expected actual) -> do
                        expected
                            @?= canonicalProjectRootPath root
                                </> ".hostbootstrap"
                                </> "authority"
                                </> T.unpack (project context)
                        actual @?= protectedStoreRoot wrongStore
                    other ->
                        assertFailure ("expected protected-store path refusal, got " ++ show other)
        , testCase "refuses a same-path protected store with another durable identity" $
            withLifecycleContextPlan id twoFramePlan $ \root store plan context -> do
                let storeRoot = protectedStoreRoot store
                ByteString.writeFile (storeRoot </> "store.identity") "hbps2 replacement-store-origin\n"
                replacement <-
                    openProtectedStore storeRoot >>= either (fail . show) pure
                protectedStoreRoot replacement @?= storeRoot
                assertBool
                    "fixture did not replace the durable store identity"
                    ( protectedStoreIdentity replacement
                        /= protectedStoreIdentity store
                    )
                admitted <-
                    withValidatedLifecycleContext
                        root
                        replacement
                        plan
                        context
                        (const (pure ()))
                admitted
                    @?= Left
                        ( LifecycleContextStoreIdentityMismatch
                            (protectedStoreIdentityText (protectedStoreIdentity store))
                            (protectedStoreIdentityText (protectedStoreIdentity replacement))
                        )
        , testCase "refuses context bytes other than the exact plan-retained configuration" $
            withLifecycleContextPlan id twoFramePlan $ \root store plan context -> do
                let substituted = context{roleName = "substituted-role"}
                admitted <-
                    withValidatedLifecycleContext
                        root
                        store
                        plan
                        substituted
                        (const (pure ()))
                case admitted of
                    Left
                        ( LifecycleContextFrameError
                                (FrameConfigContextMismatch expected observed)
                            ) -> do
                            expected @?= context
                            observed @?= substituted
                    other ->
                        assertFailure ("expected retained-config refusal, got " ++ show other)
        , testCase "wraps topology, placement, and current-frame refusals before the callback" $ do
            let duplicate context =
                    case topologyFrames context of
                        [frame] -> context{topologyFrames = [frame, frame]}
                        _ -> error "root lifecycle-context fixture invariant violated"
                illegalPlacement context =
                    context
                        { topologyFrames =
                            [ frame{topologyProvider = ExternalProvider}
                            | frame <- topologyFrames context
                            ]
                        }
                absentFrame context = context{currentFrame = "absent-frame"}
                expectWrapped selector expected =
                    withLifecycleContextPlan selector twoFramePlan $ \root store plan context -> do
                        called <- newIORef False
                        admitted <-
                            withValidatedLifecycleContext
                                root
                                store
                                plan
                                context
                                (\_ -> writeIORef called True)
                        admitted @?= Left (LifecycleContextFrameError expected)
                        readIORef called >>= (@?= False)
            expectWrapped
                duplicate
                (FrameContextTopologyError (ContextTopologyDuplicateFrame "host-orchestrator-0"))
            expectWrapped
                illegalPlacement
                ( FrameContextTopologyError
                    ( ContextTopologyIllegalProvider
                        "host-orchestrator-0"
                        HostOrchestrator
                        ExternalProvider
                    )
                )
            expectWrapped
                absentFrame
                (FrameContextTopologyError (ContextCurrentFrameMissing "absent-frame"))
        , testCase "admission retains but does not transition the already-open store" $
            withLifecycleContextPlan id twoFramePlan $ \root store plan context -> do
                before <- observeProtectedStore store
                admitted <-
                    withValidatedLifecycleContext
                        root
                        store
                        plan
                        context
                        (const (pure ()))
                admitted @?= Right ()
                after <- observeProtectedStore store
                after @?= before
        , testGroup
            "lifecycle context diagnostics"
            [ testCase label $ lifecycleContextErrorMessage failure @?= expected
            | (label, failure, expected) <- lifecycleContextErrorRows
            ]
        , testCase "joint frame admission leaves no redundant private refusal vocabulary" $
            -- See DEVELOPMENT_PLAN/rationale.md#lifecycle-context-retains-jointly-admitted-frame-evidence.
            SourceGuard.withPackageSourceIn [] $ \packageRoot _ -> do
                description <- SourceGuard.readPackageDescription
                sources <- SourceGuard.readLibrarySources packageRoot description
                case [source | (name, _, source) <- sources, name == "HostBootstrap.Lifecycle.Context.Internal"] of
                    [internal] -> do
                        definitions <- either assertFailure pure (SourceGuard.haskellDefinitionNames internal)
                        let constructors =
                                filter
                                    (\name -> "LifecycleContext" `isPrefixOf` name && name /= "LifecycleContextError")
                                    definitions
                        sort [label | (label, _, _) <- lifecycleContextErrorRows] @?= sort constructors
                    _ -> assertFailure "the lifecycle-context representation has no unique library source"
                forM_ sources $ \(name, _, source) -> do
                    let tokens = SourceGuard.haskellTokens source
                    forM_
                        [ "LifecycleContextFrameEvidenceMismatch"
                        , "LifecycleContextFrameOutsidePlan"
                        , "LifecycleContextPlanRootCount"
                        ]
                        ( \removed ->
                            assertBool (name <> " retains " <> removed) (removed `notElem` tokens)
                        )
        , testCase "private source refines root evidence without a public projection or nested eliminator" $ do
            cwd <- getCurrentDirectory
            repoRoot <-
                findRepoRoot cwd
                    >>= maybe
                        (assertFailure ("could not locate repository root from " ++ cwd))
                        pure
            let packageRoot = repoRoot </> "core" </> "hostbootstrap-core"
            description <- SourceGuard.readPackageDescription
            internalPath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Lifecycle.Context.Internal"
            facadePath <- SourceGuard.libraryModulePath packageRoot description "HostBootstrap.Lifecycle.Context"
            internal <- unwords . words <$> readFile' internalPath
            facade <- unwords . words <$> readFile' facadePath
            let require label fragment source =
                    assertBool
                        ("lifecycle-context source lost " ++ label)
                        (fragment `isInfixOfS` source)
                forbid label fragment source =
                    assertBool
                        ("lifecycle-context facade exposes " ++ label)
                        (not (fragment `isInfixOfS` source))
            require
                "all five nominal roles"
                "type role ValidatedLifecycleContext nominal nominal nominal nominal nominal"
                internal
            require
                "total retained-evidence construction"
                ( unwords
                    [ "mintValidatedLifecycleContext ::"
                    , "ProjectPlan scope specDigest planId configId cfg ->"
                    , "CanonicalProjectRoot scope rootId -> ProtectedStore ->"
                    , "CurrentFrame scope planId frame ->"
                    , "ProjectFrame scope specDigest planId configId frame ->"
                    , "ValidatedContext scope planId frame ->"
                    , "ValidatedLifecycleContext scope specDigest planId configId frame"
                    ]
                )
                internal
            require
                "root membership from the admitted nonempty chain"
                "rootFrame = fst (NonEmpty.head (topologyFrameOrder (topology plan)))"
                internal
            require
                "direct construction after public frame admission"
                "Right <$> use (mintValidatedLifecycleContext plan root store current projectFrame validated)"
                facade
            require
                "root-only evidence branch"
                "LifecycleRootFrame -> Right (use root store current projectFrame validated)"
                internal
            require
                "root refusal of nested evidence"
                "LifecycleNestedFrame -> Left (LifecycleContextRootFrameRequired (currentFrameId current))"
                internal
            forbid "root eliminator" "withValidatedRootLifecycleContext" facade
            forbid "nested eliminator" "withValidatedNestedLifecycleContext" facade
            forbid "path-only protected-store reopen" "openProtectedStore" facade
        ]

lifecycleContextErrorRows :: [(String, LifecycleContextError, String)]
lifecycleContextErrorRows =
    [
        ( "LifecycleContextBinaryContextError"
        , LifecycleContextBinaryContextError (ContextProjectMismatch "expected-project" "observed-project")
        , "lifecycle context: binary context: project mismatch (expected expected-project, got observed-project)"
        )
    ,
        ( "LifecycleContextPlanRootMismatch"
        , LifecycleContextPlanRootMismatch "expected-root" "observed-root"
        , "lifecycle context: plan root mismatch (expected \"expected-root\", got \"observed-root\")"
        )
    ,
        ( "LifecycleContextSourceRootMismatch"
        , LifecycleContextSourceRootMismatch "expected-root" "observed-root"
        , "lifecycle context: context source root mismatch (expected \"expected-root\", got \"observed-root\")"
        )
    ,
        ( "LifecycleContextStoreRootMismatch"
        , LifecycleContextStoreRootMismatch "expected-store" "observed-store"
        , "lifecycle context: protected-store root mismatch (expected \"expected-store\", got \"observed-store\")"
        )
    ,
        ( "LifecycleContextStoreIdentityMismatch"
        , LifecycleContextStoreIdentityMismatch "expected-identity" "observed-identity"
        , "lifecycle context: protected-store identity mismatch (expected \"expected-identity\", got \"observed-identity\")"
        )
    ,
        ( "LifecycleContextFrameError"
        , LifecycleContextFrameError (FrameCurrentFrameEndpointMismatch "expected-frame" "observed-frame")
        , "lifecycle context: frame admission failed: FrameCurrentFrameEndpointMismatch \"expected-frame\" \"observed-frame\""
        )
    ,
        ( "LifecycleContextRootFrameRequired"
        , LifecycleContextRootFrameRequired "nested-frame"
        , "lifecycle context: root frame required, got \"nested-frame\""
        )
    ]

withLifecycleContextPlan ::
    (BinaryContext -> BinaryContext) ->
    StepPlan ->
    ( forall projectId rootId specDigest planId configId.
      CanonicalProjectRoot (Production projectId) rootId ->
      ProtectedStore ->
      ProjectPlan
        (Production projectId)
        specDigest
        planId
        configId
        Fixture.ProjectConfig ->
      BinaryContext ->
      IO result
    ) ->
    IO result
withLifecycleContextPlan selectContext stepPlan use =
    withSystemTempDirectory "hostbootstrap-lifecycle-context" $ \directory ->
        Fixture.withFixtureInstalledProject $ \installed -> do
            rooted <-
                withCanonicalProjectRoot
                    (directory </> "fixture.dhall")
                    directory
                    ( \root -> do
                        let projectName = installedProjectName installed
                            storePath =
                                canonicalProjectRootPath root
                                    </> ".hostbootstrap"
                                    </> "authority"
                                    </> T.unpack projectName
                            rootValue =
                                Fixture.defaultProjectConfig
                                    projectName
                                    (T.pack (canonicalProjectRootPath root))
                                    HostOrchestrator
                            exactContext = selectContext (Fixture.context rootValue)
                            value = rootValue{Fixture.context = exactContext}
                        store <-
                            openProtectedStore storePath >>= either (fail . show) pure
                        withProductionRoot store installed ProjectUp $ \productionRoot -> do
                            opened <-
                                withProductionLifecycleProfile
                                    (rootScopeAuthority (productionRootAuthority productionRoot))
                                    (productionActiveMode (productionRootModeLease productionRoot))
                                    (productionRootUnboundLease productionRoot)
                                    ( \profile ->
                                        withProductionProjectCodec @Fixture.ProjectConfig $ \codec -> do
                                            validated <-
                                                Schema.withValidatedConfig codec value $ \_wire config -> do
                                                    drafts <-
                                                        either
                                                            (fail . show)
                                                            pure
                                                            ( planDraftsFromValidatedBuilder
                                                                root
                                                                config
                                                                (\_ _ -> Right stepPlan)
                                                            )
                                                    action <-
                                                        either
                                                            (fail . show)
                                                            pure
                                                            ( withProjectPlan
                                                                profile
                                                                root
                                                                config
                                                                drafts
                                                                (\plan -> use root store plan exactContext)
                                                            )
                                                    action
                                            either fail pure validated
                                    )
                            case opened of
                                Left failure ->
                                    pure (Left (ModeAuthorityFailure failure))
                                Right action -> Right <$> action
                    )
            admitted <- either (fail . show) pure rooted
            either (fail . show) pure admitted

harnessFramePlan :: StepPlan
harnessFramePlan =
    expectFrameStepPlan
        [ descendsVia
            localContext
            ( contextInitStep
                "context"
                (StepFrame "host-orchestrator-0" "Host")
                (const (pure StepChanged))
            )
        , ensureStep
            "harness"
            "test harness"
            (StepFrame "test-harness-1" "Harness")
            (const (pure StepChanged))
        ]

daemonFramePlan :: StepPlan
daemonFramePlan =
    expectFrameStepPlan
        [ descendsVia
            localContext
            ( contextInitStep
                "context"
                (StepFrame "host-orchestrator-0" "Host")
                (const (pure StepChanged))
            )
        , ensureStep
            "daemon"
            "host daemon"
            (StepFrame "daemon-1" "Daemon")
            (const (pure StepChanged))
        ]

withEnvironmentValue :: String -> Maybe String -> IO result -> IO result
withEnvironmentValue name value action = do
    previous <- lookupEnv name
    install value
    action `finally` install previous
  where
    install Nothing = unsetEnv name
    install (Just selected) = setEnv name selected

hostFrameContext :: BinaryContext
hostFrameContext =
    hostOrchestratorContext "demo" "demo" "/workspace/demo"

vmFrameContext :: BinaryContext
vmFrameContext =
    deriveVMContext hostFrameContext "/workspace/demo-vm"

containerFrameContext :: BinaryContext
containerFrameContext =
    deriveContainerContext vmFrameContext "/workspace/demo-container"

branchedContainerContext :: BinaryContext
branchedContainerContext =
    containerFrameContext
        { topologyFrames = map reparentContainer (topologyFrames containerFrameContext)
        , parentChain =
            [ ContextFrame
                { frameKind = HostOrchestrator
                , frameBinary = "demo"
                }
            ]
        }
  where
    reparentContainer frame
        | topologyFrameId frame == "vm-project-container-2" =
            frame{topologyParentId = "host-orchestrator-0"}
        | otherwise = frame

nonEndpointContext :: BinaryContext
nonEndpointContext =
    containerFrameContext
        { contextKind = VMOrchestrator
        , roleName = "vm-orchestrator"
        , parentChain =
            [ ContextFrame
                { frameKind = HostOrchestrator
                , frameBinary = "demo"
                }
            ]
        , currentFrame = "vm-orchestrator-1"
        }

twoFramePlan :: StepPlan
twoFramePlan =
    expectFrameStepPlan
        [ descendsVia
            localContext
            ( contextInitStep
                "context"
                (StepFrame "host-orchestrator-0" "Host")
                (const (pure StepChanged))
            )
        , ensureStep
            "ghc"
            "ensure ghc"
            (StepFrame "vm-orchestrator-1" "VM")
            (const (pure StepChanged))
        ]

threeFramePlan :: StepPlan
threeFramePlan =
    expectFrameStepPlan
        [ descendsVia
            localContext
            ( contextInitStep
                "context"
                (StepFrame "host-orchestrator-0" "Host")
                (const (pure StepChanged))
            )
        , descendsVia
            localContext
            ( ensureStep
                "ghc"
                "ensure ghc"
                (StepFrame "vm-orchestrator-1" "VM")
                (const (pure StepChanged))
            )
        , buildImageStep
            "build image"
            (StepFrame "vm-project-container-2" "Container")
            (const (pure StepChanged))
        ]

expectFrameStepPlan :: [Step] -> StepPlan
expectFrameStepPlan = either (error . show) id . mkStepPlan

withFramePlan ::
    BinaryContext ->
    StepPlan ->
    ( forall scope specDigest planId configId.
      ProjectPlan scope specDigest planId configId Fixture.ProjectConfig ->
      IO result
    ) ->
    IO result
withFramePlan context plan use =
    withFramePlanAndStore context plan (\_store admittedPlan -> use admittedPlan)

withFramePlanAndStore ::
    BinaryContext ->
    StepPlan ->
    ( forall scope specDigest planId configId.
      ProtectedStore ->
      ProjectPlan scope specDigest planId configId Fixture.ProjectConfig ->
      IO result
    ) ->
    IO result
withFramePlanAndStore context plan use =
    withSystemTempDirectory "hostbootstrap-current-frame" $ \directory -> do
        store <-
            openProtectedStore (directory </> "protected")
                >>= either (fail . show) pure
        Fixture.withFixtureInstalledProject $
            \(installed :: InstalledProjectIdentity projectId) -> do
                rooted <-
                    withCanonicalProjectRoot
                        (directory </> "fixture.dhall")
                        directory
                        ( \(root :: CanonicalProjectRoot (Production projectId) rootId) ->
                            withProductionRoot store installed ProjectUp $ \productionRoot -> do
                                opened <-
                                    withProductionLifecycleProfile
                                        (rootScopeAuthority (productionRootAuthority productionRoot))
                                        (productionActiveMode (productionRootModeLease productionRoot))
                                        (productionRootUnboundLease productionRoot)
                                        ( \profile ->
                                            withProductionProjectCodec @Fixture.ProjectConfig @projectId $ \codec -> do
                                                let value =
                                                        ( Fixture.defaultProjectConfig
                                                            (project context)
                                                            (T.pack (canonicalProjectRootPath root))
                                                            HostOrchestrator
                                                        )
                                                            { Fixture.context = context
                                                            }
                                                admitted <-
                                                    Schema.withValidatedConfig codec value $ \_wire config -> do
                                                        drafts <-
                                                            either
                                                                (fail . show)
                                                                pure
                                                                ( planDraftsFromValidatedBuilder
                                                                    root
                                                                    config
                                                                    (\_ _ -> Right plan)
                                                                )
                                                        action <-
                                                            either
                                                                (fail . show)
                                                                pure
                                                                ( withProjectPlan
                                                                    profile
                                                                    root
                                                                    config
                                                                    drafts
                                                                    (use store)
                                                                )
                                                        action
                                                either fail pure admitted
                                        )
                                case opened of
                                    Left failure ->
                                        pure (Left (ModeAuthorityFailure failure))
                                    Right action -> Right <$> action
                        )
                admitted <- either (fail . show) pure rooted
                either (fail . show) pure admitted

observeProtectedStore :: ProtectedStore -> IO [(T.Text, Maybe ProtectedRecord)]
observeProtectedStore store = do
    observed <-
        withProtectedEntry store $ \session -> do
            listed <- listProtectedRecords session
            case listed of
                Left failure -> pure (Left failure)
                Right keys -> do
                    records <-
                        traverse
                            ( \key ->
                                fmap
                                    (fmap (\record -> (recordKeyText key, record)))
                                    (readProtectedRecord session key)
                            )
                            keys
                    pure (sequence records)
    either (fail . show) pure observed

assertSiblingGateRefuses :: T.Text -> CommandClass -> String -> IO ()
assertSiblingGateRefuses projectName command expectedDiagnostic =
    withProductionProjectCodec @Fixture.ProjectConfig $ \codec -> do
        ran <- newIORef False
        (result, diagnostic) <-
            captureSiblingGateStderr $
                Schema.withSiblingProjectConfigContext codec projectName command [] $ \_ _ ->
                    writeIORef ran True
        result @?= Left (ExitFailure 1)
        readIORef ran >>= (@?= False)
        T.unpack diagnostic @?= expectedDiagnostic <> "\n"

renderSiblingServiceWire :: T.Text -> IO T.Text
renderSiblingServiceWire projectName = do
    identity <- either assertFailure pure (serviceId "context-fixture")
    request <- either (assertFailure . show) pure (mkRoleResourceRequest "fixture" False)
    draft <- either (assertFailure . show) pure (rolePlanDraft [request])
    let resources =
            ServiceResourceBackend
                { serviceRolePlanDraft = draft
                , servicePrerequisite = pure PrereqSatisfied
                , serviceAcquireResource = \_ -> pure Acquired
                , serviceProbeResource = \_ -> pure ProbeReadyNow
                , serviceReleaseResource = \_ -> pure Released
                }
        backend :: ServiceBackend ()
        backend =
            ServiceBackend
                { backendServe = \_ -> pure (Left "context fixture declares no effects")
                , backendCallDigest = \_ _ -> Nothing
                , backendWorkDigest = \_ _ -> Nothing
                , backendCall = \_ _ -> pure (Left "context fixture declares no effects")
                , backendWork = \_ _ -> pure (Left "context fixture declares no effects")
                }
        registry =
            singletonServiceRegistry $
                serviceProgramDefinition
                    identity
                    (\_ -> Right (Just ("fixture service fields" :: T.Text)))
                    NoEffects
                    resources
                    backend
                    (\_ -> pure ())
        cfg = Fixture.defaultProjectConfig projectName "." ClusterService
    withProductionProjectCodec @Fixture.ProjectConfig @Fixture.FixtureProject $ \baseCodec ->
        withFinalizedServiceRegistry baseCodec registry $ \_ finalized ->
            case withSelectedServiceProgram
                "projection-only"
                (inspectLocalContext (Fixture.context cfg))
                cfg
                finalized
                ( \_ codec selected _ _ -> do
                    decoded <- decodeRoleWire codec Dhall.defaultInputSettings (renderValidatedServiceRequest codec selected)
                    wire <- either assertFailure pure decoded
                    pure (renderRoleWire codec wire)
                ) of
                Left failure -> assertFailure failure
                Right rendered -> rendered

assertServiceWireRefusal :: FilePath -> T.Text -> IO ()
assertServiceWireRefusal path diagnostic = do
    diagnostic
        @?= T.pack ("project config: " <> path <> " holds a service role wire; this command requires a full project config\n")
    assertBool "the role-wire refusal precedes the full-config decoder" $
        not ("failed to decode" `T.isInfixOf` diagnostic)

captureSiblingGateStderr :: IO () -> IO (Either ExitCode (), T.Text)
captureSiblingGateStderr action =
    withSystemTempFile "hostbootstrap-context-stderr" $ \_ captured -> do
        hFlush stderr
        result <-
            bracket
                (hDuplicate stderr)
                (\saved -> hFlush stderr `finally` (hDuplicateTo saved stderr `finally` hClose saved))
                (\_ -> hDuplicateTo captured stderr >> try action)
        hSeek captured AbsoluteSeek 0
        diagnostic <- TIO.hGetContents captured
        pure (result, diagnostic)

providerOf :: BinaryContext -> Maybe ProviderKind
providerOf ctx =
    topologyProvider <$> findCurrent (currentFrame ctx) (topologyFrames ctx)

findCurrent :: T.Text -> [TopologyFrame] -> Maybe TopologyFrame
findCurrent _ [] = Nothing
findCurrent frame (candidate : rest)
    | topologyFrameId candidate == frame = Just candidate
    | otherwise = findCurrent frame rest

isInfixOfS :: String -> String -> Bool
isInfixOfS needle hay =
    T.pack needle `T.isInfixOf` T.pack hay
