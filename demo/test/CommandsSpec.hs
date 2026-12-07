{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE TypeApplications #-}

module CommandsSpec (hostCfg, tests) where

import Control.Concurrent (forkIO, newEmptyMVar, putMVar, takeMVar)
import Control.Exception (AsyncException (UserInterrupt), IOException, SomeException, bracket, finally, fromException, throwIO, try)
import Control.Monad (forM, forM_)
import qualified Crypto.Hash as Hash
import qualified Data.ByteString as ByteString
import Data.Char (isAlphaNum)
import Data.Either (isLeft)
import Data.Function ((&))
import Data.List (findIndex, intercalate, isInfixOf, isPrefixOf, isSuffixOf, tails)
import qualified Data.List.NonEmpty as NonEmpty
import Data.Maybe (fromMaybe)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TextEncoding
import qualified Dhall
import GHC.Exts (fromList)
import HostBootstrap.Activation (
    ActivationError (ActivationManifestInvalid),
    ActivationManifestInput (..),
    activationManifest,
    activationManifestFromWire,
    activationSecretDigestFromBytes,
    manifestConfigDigest,
    manifestFrame,
    manifestPermittedEffects,
    manifestRolePlanDigest,
    manifestService,
    renderActivationManifest,
 )
import HostBootstrap.Build (BuildBinding (..), buildSpecDigestFromText, builderDigestFromText)
import HostBootstrap.CLI (ChildFrameId (ChildFrameId), ParentFrameId (ParentFrameId))
import HostBootstrap.Cluster.Lifecycle (AcceleratorDaemonPlacement (HostResidentDaemon), ClusterDriver (..), ClusterPlan (clusterConfigFile, clusterDriver, clusterName, dataPath), ClusterProfile (Production), acceleratorIngressPlan, clusterNodeNames, ingressKindListenAddress, mkTestCaseProfile, profileDataPath, profileDataSegments, resolvePlanWithDriver)
import HostBootstrap.Cluster.Reconcile (ClusterReadinessResultView (..))
import HostBootstrap.Config.Class (ProjectCfg (withProductionProjectCodec), decodeProjectCodecWithSettings, projectCodecSpecDigest)
import HostBootstrap.Config.Fields (
    ScopeKind (HarnessScope, ProductionScope),
    WireKind (FullProjectWire, ServiceRoleWire),
    decodeRoleWire,
    frameworkEnvelopeCodec,
    frameworkLocalContext,
    frameworkScopeKind,
    frameworkSpecDigest,
    frameworkWireKind,
    inspectFullConfig,
    inspectLocalContext,
    localCurrentFrame,
    renderRoleWire,
    renderValidatedServiceRequest,
    requestFrameworkValidation,
    requestVerifiedDigest,
    roleCodecSpecDigest,
    roleFrameworkValidation,
 )
import HostBootstrap.Config.Vocab (Mount (..))
import HostBootstrap.Context (ContextKind (HostOrchestrator, VMOrchestrator, VMProjectContainer))
import qualified HostBootstrap.Context as Context
import HostBootstrap.Detached (detachedLaunchArguments, detachedLaunchExecutable)
import HostBootstrap.Dhall.Gen (artifactName)
import HostBootstrap.Handoff (childConfigDigest)
import HostBootstrap.Harness (AssertionPhase (..))
import HostBootstrap.HostConfig (HostConfig (..))
import HostBootstrap.HostTool (HostTool (Cabal, Docker, Fourmolu, Hlint), absExePath, mkAbsExe)
import HostBootstrap.Lift (ContainerLift (clExtraArgs, clMounts), LiftLayer (ViaContainer), LiftLeaf (RawCmd), liftLayers, localContext)
import HostBootstrap.ProjectRoot (CanonicalProjectRoot, canonicalProjectRootPath, withCanonicalProjectRoot)
import HostBootstrap.Protected (
    Expectation (ExpectAbsent, ExpectVersion),
    ProtectedStore,
    RecordKey,
    compareAndDeleteProtectedRecord,
    compareAndSwapProtectedRecord,
    mkRecordKey,
    openProtectedStore,
    withProtectedEntry,
 )
import HostBootstrap.Readiness (ProbeConflict (ProbeConflict), ProbeResult (..))
import HostBootstrap.Reconcile (ConflictDetail (ConflictDetail), FailureDetail (FailureDetail), ReconcileError (Conflict, Failure), RecoveryDisposition (ReprobeBeforeRetry))
import HostBootstrap.RoleLifecycle (RoleEffect (DurableStore, NetworkListen, ProcessSpawn), declaredEffectList, roleEffectName, rolePlanDraftDigest)
import HostBootstrap.Service (
    serviceIdText,
    serviceRolePlanDraft,
    serviceRoleSchemaFamilies,
    serviceVariantNames,
    withFinalizedServiceRegistry,
    withSelectedServiceProgram,
 )
import HostBootstrap.Step (Step, StepFrame (..), StepIdentity (..), StepPlan, chainFrames, frameDescent, frameId, mkStepPlan, postHandoffStepsForFrame, projectStepId, providerResourceDeclarationTargetsChild, renderChainPlan, stepFrame, stepIdentity, stepKind, stepKindName, stepLabel, stepPlanSteps, stepProviderResourceDeclarations, stepServiceActivationDeclarations)
import qualified HostBootstrap.Step as Step
import HostBootstrap.Substrate (Arch (Amd64, Arm64), Substrate (Substrate), SubstrateName (AppleSilicon, LinuxCpu, LinuxGpu, WindowsCpu, WindowsGpu))
import HostBootstrap.Substrate.Provider (HostPathShare (..), ProviderKind (..), ProviderWallDecision (..), ProviderWallDimension (..))
import HostBootstrap.Substrate.Provider.Backend (mkDirectHostBackendSpec, withResolvedProviderBinding)
import HostBootstrap.Substrate.Provider.Reconcile (providerProvisionCallDigest)
import HostBootstrapDemo.ClusterConfig (durableDockerHostPath)
import HostBootstrapDemo.Commands (
    DurableReadbackProbes (..),
    HostTeardownRefusal (..),
    absoluteHostAcceleratorDaemonExePath,
    acceleratorDaemonManifest,
    acceleratorHelmValuesForContext,
    admitCheckTool,
    admitDemoAliasDescription,
    admitDemoDirectProviderDescription,
    admitDemoShareDescription,
    admitDemoVmProviderDescription,
    canaryBlobDigest,
    canaryBlobPayload,
    clusterReadinessProbeResult,
    containerPlan,
    demoArtifacts,
    demoAssertionDurableRoot,
    demoBaseImageFor,
    demoChainFor,
    demoDirectParentJoin,
    demoForwardChildPlan,
    demoImageBuildBinding,
    demoImageBuildSpecDigest,
    demoProviderReachAdmission,
    demoServices,
    demoTestFrameContext,
    demoTestSafetyWith,
    dependencyLifetime,
    directClusterPresence,
    directClusterReleaseArgs,
    directContainerCandidates,
    directContainerMountObservation,
    directContainerMountSources,
    directDurableMountSource,
    directHarnessDataRootPermissionArgs,
    dockerBuildArgsWithVerificationKey,
    durableMarker,
    durableReadbackProbes,
    e2eDockerArgs,
    foldDemoOperationRole,
    guestShareRestoreCommand,
    harnessHostArtifactsRefusal,
    hostAcceleratorDaemonArgs,
    hostAcceleratorDaemonLaunch,
    hostAcceleratorDaemonPowerShellScript,
    hostAcceleratorSubstrate,
    hostClusterStateDirectory,
    hostDaemonIdentityMatches,
    hostDaemonLifecycleStateConsistent,
    installDockerCommand,
    installDockerCommands,
    isTransientPushError,
    nvidiaAllocatableProbeResult,
    objectStoreClusterEndpoint,
    pushDiagnosticProbes,
    readHostAcceleratorDaemonPid,
    registryRestartArgs,
    registryRolloutArgs,
    renderActivationConfig,
    renderDirectProviderWallDecision,
    renderRetainedDaemonOutput,
    renderServiceConfigForContext,
    repoRootOfProjectRoot,
    responseStatus,
    serviceConfigMapManifest,
    shareReadinessCommand,
    trySynchronous,
    uploadSessionUrl,
    validateAcceleratorReplicaCount,
    verifyHarnessHostArtifacts,
    withDigestQuery,
    wsl2ImageStoreVerdict,
 )
import HostBootstrapDemo.Config (
    AcceleratorPort (..),
    Port,
    ProjectConfig (..),
    PublicPort (..),
    RunProfile (HarnessRun),
    WebServiceConfig (WebServiceConfig),
    clusterProfileOf,
    demoDefaultDeployConfig,
    demoDefaultDockerfile,
    demoDefaultMessage,
    demoDefaultResources,
    deriveProjectConfigForKind,
    mkHarnessRunKey,
    objectStoreNodePort,
    portFromNatural,
    projectConfigForRole,
    projectConfigFromContext,
    registryNodePort,
 )
import HostBootstrapDemo.Container (
    baseDigestArgs,
    basePullArgs,
    dockerBuildArgs,
    pinnedBaseReference,
 )
import HostBootstrapDemo.Web.Bridge (writeBridge)
import Numeric.Natural (Natural)
import System.Directory (canonicalizePath, createDirectory, createDirectoryIfMissing, doesDirectoryExist, doesFileExist, getPermissions, getTemporaryDirectory, removeFile, removePathForcibly, setOwnerExecutable, setPermissions)
import System.Environment (getExecutablePath)
import System.Exit (ExitCode (..))
import System.FilePath (isAbsolute, (</>))
import System.IO (hClose, hPutStr, openTempFile)
import System.Info (os)
import System.Timeout (timeout)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

expectPlan :: [Step] -> StepPlan
expectPlan = either (error . show) id . mkStepPlan

{- | Admit a substrate's plan on this gate host.

Incus and Lima keep the host share's absolute path as their guest path, so a
Linux CPU or Apple Silicon plan built over a Windows temporary root names a
non-POSIX guest path, and plan admission refuses its VM provider or share probe.
Only those exact refusals are accepted, and only on Windows; those plans'
contents are asserted on POSIX gate hosts.
-}
admitPlanOnHost :: Substrate -> [Step] -> IO (Maybe StepPlan)
admitPlanOnHost substrate steps = case mkStepPlan steps of
    Right plan -> pure (Just plan)
    Left (Step.InvalidProviderProbeDescription (Step.CoreStepIdentity Step.DeployVMId))
        | posixGuestOnWindows -> pure Nothing
    Left (Step.InvalidShareProbeDescription (Step.CoreStepIdentity Step.CopySourceId))
        | posixGuestOnWindows -> pure Nothing
    Left refusal -> assertFailure ("the plan was refused: " ++ show refusal)
  where
    posixGuestOnWindows = os == "mingw32" && substrate `elem` [Substrate LinuxCpu Amd64, Substrate AppleSilicon Arm64]

-- | The demo plan for a substrate, admitted on this gate host as 'admitPlanOnHost' describes.
demoPlanOnHost :: Substrate -> IO (Maybe StepPlan)
demoPlanOnHost substrate = withDemoRoot (\root -> admitPlanOnHost substrate (demoChainFor substrate root hostCfg))

{- | The rendered schema text up to the accelerator entry, i.e. the web role's
own portion. Used to show a field belongs to one role rather than to every one.
-}
webFamilyOnly :: T.Text -> T.Text
webFamilyOnly = fst . T.breakOn "- service: accelerator"

{- | Admit the demo's own canonical project root. The chain is built under it
(§ X), so a test that inspects the plan must go through the same bracket
production does.
-}
withDemoRoot ::
    (forall rootId. CanonicalProjectRoot scope rootId -> IO a) ->
    IO a
withDemoRoot action = do
    outcome <- withCanonicalProjectRoot ".build/hostbootstrap-demo.dhall" "." action
    either (assertFailure . show) pure outcome

validPort :: Natural -> Port
validPort = either (error . ("invalid test port: " ++)) id . portFromNatural

breakOnAll :: String -> String -> [String]
breakOnAll needle haystack = go haystack
  where
    go text = case substringOffset needle text of
        Nothing -> [text]
        Just offset -> take offset text : go (drop (offset + length needle) text)

{- | The text of exactly one top-level declaration: from its type signature to the next
top-level signature, so a source guard cannot be satisfied by a neighbouring declaration.
-}
declarationSlice :: String -> String -> Maybe String
declarationSlice name text =
    case dropWhile (not . isSignature) (lines text) of
        [] -> Nothing
        (signature : rest) -> Just (unlines (signature : takeWhile (not . startsTopLevelSignature) rest))
  where
    isSignature line = (name ++ " ::") `isPrefixOf` line
    startsTopLevelSignature line = case words line of
        (identifier : "::" : _) -> not (isPrefixOf " " line) && all isIdentifierChar identifier
        _ -> False
    isIdentifierChar c = c == '_' || c == '\'' || isAlphaNum c

substringOffset :: String -> String -> Maybe Int
substringOffset needle = findIndex (isInfixOf needle . take (length needle)) . tails

fixtureHarnessProfile :: String -> ClusterProfile
fixtureHarnessProfile = either (error . show) id . mkTestCaseProfile . T.pack

tests :: TestTree
tests =
    testGroup
        "CommandsSpec"
        [ testCase "the e2e and registry-restart probes are argument vectors with no shell" $ do
            let e2e = e2eDockerArgs "kind-control-plane" "hello there" (Just "cuda")
            take 6 e2e @?= ["run", "--rm", "--network", "kind", "--entrypoint", "sh"]
            assertBool "the message is not one whole argument" ("EXPECTED_MESSAGE=hello there" `elem` e2e)
            assertBool "the base URL is not derived from the node" ("BASE_URL=http://kind-control-plane:30080" `elem` e2e)
            assertBool "the accelerator backend is not passed" ("EXPECTED_ACCELERATOR_BACKEND=cuda" `elem` e2e)
            assertBool "no backend should add no backend variable" (not (any ("EXPECTED_ACCELERATOR_BACKEND" `isInfixOf`) (e2eDockerArgs "n" "m" Nothing)))
            assertBool "an interpreter is in the argv" ("bash" `notElem` e2e)
            registryRestartArgs "n" @?= ["exec", "n", "kubectl", "delete", "pod", "-l", "app=registry", "--wait=true"]
            registryRolloutArgs "n" @?= ["exec", "n", "kubectl", "rollout", "status", "deployment/registry", "--timeout=120s"]
        , testCase "only WSL2 installs the overlay2 daemon configuration while every provider enables docker" $ do
            let commands kind = installDockerCommands kind "/repo"
            assertBool "WSL2 does not install its daemon.json" ("sudo install -m 0644 '/repo/demo/docker/wsl2-daemon.json' /etc/docker/daemon.json" `elem` commands ProviderWsl2)
            assertBool "WSL2 does not restart the daemon after configuring it" ("sudo systemctl restart docker" `elem` commands ProviderWsl2)
            forM_ [ProviderLima, ProviderIncus] $ \kind -> do
                assertBool (show kind ++ " enables and starts docker") ("sudo systemctl enable --now docker" `elem` commands kind)
                assertBool (show kind ++ " installs a daemon.json") (not (any ("daemon.json" `isInfixOf`) (commands kind)))
            forM_ [ProviderLima, ProviderIncus, ProviderWsl2] $ \kind ->
                assertBool (show kind ++ " lacks the socket ACL") ("sudo setfacl -m u:$(id -un):rw /var/run/docker.sock" `elem` commands kind)
            assertBool "the single command line does not start by silencing apt prompts" ("export DEBIAN_FRONTEND=noninteractive; sudo -E apt-get update -qq && " `isPrefixOf` installDockerCommand ProviderLima "/repo")
        , testCase "the WSL2 image-store verdict accepts only overlay2" $ do
            wsl2ImageStoreVerdict (Right "overlay2\n" :: Either String String) @?= Right "pristine-bootstrap: WSL2 Docker image store is overlay2"
            assertBool "vfs accepted" (isLeft (wsl2ImageStoreVerdict (Right "vfs\n" :: Either String String)))
            assertBool "a probe failure accepted" (isLeft (wsl2ImageStoreVerdict (Left "boom" :: Either String String)))
            assertBool "overlay2-extra accepted" (isLeft (wsl2ImageStoreVerdict (Right "overlay2 extra" :: Either String String)))
        , testCase "the registry config's store address comes from the plan, not a literal" $ do
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            config <- maybe (assertFailure "registryConfigYaml is not a top-level declaration") pure (declarationSlice "registryConfigYaml" commandsSource)
            assertBool "the regionendpoint is not rendered by renderStorageStoreEndpoint" ("renderStorageStoreEndpoint plan" `isInfixOf` config)
            assertBool "the registry config repeats the store address" (not ("object-store.default.svc" `isInfixOf` config || "regionendpoint" `isInfixOf` config))
        , testCase "the digest joins an upload Location with ? or & as the Location requires" $ do
            withDigestQuery "http://r/v2/x/blobs/uploads/u?_state=a" "sha256:d" @?= "http://r/v2/x/blobs/uploads/u?_state=a&digest=sha256:d"
            withDigestQuery "http://r/v2/x/blobs/uploads/u" "sha256:d" @?= "http://r/v2/x/blobs/uploads/u?digest=sha256:d"
        , testCase "the upload step reads the final HTTP status of a header dump" $ do
            responseStatus "HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 202 Accepted\r\nLocation: /x\r\n" @?= Just 202
            responseStatus "HTTP/1.1 503 Service Unavailable\r\n" @?= Just 503
            responseStatus "HTTP/2 500\r\n" @?= Just 500
            responseStatus "Location: /x\r\n" @?= Nothing
        , testCase "every push diagnostic addresses the demo cluster's own kubeconfig" $ do
            let probes = pushDiagnosticProbes "/state/kubeconfig"
            assertBool "no diagnostics are declared" (not (null probes))
            forM_ probes $ \(label, arguments) ->
                assertBool ("the " ++ label ++ " diagnostic does not start with --kubeconfig") (take 2 arguments == ["--kubeconfig", "/state/kubeconfig"])
        , testCase "the registry bucket credential is in the environment only around its mc run" $ do
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            bucket <- maybe (assertFailure "ensureRegistryBucket is not a top-level declaration") pure (declarationSlice "ensureRegistryBucket" commandsSource)
            assertBool "the credential is not set, or is never unset" (all (`isInfixOf` bucket) ["setEnv", "\"MC_HOST_local\"", "`finally` unsetEnv \"MC_HOST_local\""])
        , testCase "the push retry classifier retries transient registry errors and refuses deterministic ones" $ do
            forM_
                [ "provided digest did not match uploaded content"
                , "blob upload unknown"
                , "blob upload invalid"
                , "connection refused"
                , "connection reset"
                , "i/o timeout"
                , "TLS handshake timeout"
                , "unexpected EOF"
                , "500 Internal Server Error"
                , "502 Bad Gateway"
                , "503 Service Unavailable"
                ]
                $ \marker -> assertBool ("a transient marker was not retried: " ++ marker) (isTransientPushError ("push failed: " ++ marker))
            forM_ ["unauthorized: authentication required", "denied: requested access to the resource is denied", ""] $ \failure ->
                assertBool ("a deterministic failure was retried: " ++ failure) (not (isTransientPushError failure))
        , testCase "the canary digest is the SHA-256 of the canary payload" $
            canaryBlobDigest @?= "sha256:" ++ show (Hash.hash (TextEncoding.encodeUtf8 (T.pack canaryBlobPayload)) :: Hash.Digest Hash.SHA256)
        , testCase "the demo and core workspaces carry the same build memory bound" $ do
            demoProject <- readFile "cabal.project"
            coreProject <- readFile ("../core" ++ "/cabal.project")
            let boundLines project =
                    [ line
                    | line <- lines project
                    , "jobs:" `isPrefixOf` line || "ghc-options: +RTS" `isInfixOf` line
                    ]
            assertBool "the core workspace carries no memory bound to compare" (length (boundLines coreProject) == 2)
            boundLines demoProject @?= boundLines coreProject
        , testCase "an unresolved check-code tool refuses by name and the check resolves nothing through findExecutable" $ do
            admitCheckTool Fourmolu Nothing @?= Left "check-code: fourmolu is not available"
            admitCheckTool Hlint Nothing @?= Left "check-code: hlint is not available"
            admitCheckTool Cabal Nothing @?= Left "check-code: cabal is not available"
            exe <- either (assertFailure . show) pure (mkAbsExe "/usr/bin/hlint")
            admitCheckTool Hlint (Just exe) @?= Right (absExePath exe)
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            let start = maybe commandsSource (`drop` commandsSource) (substringOffset "demoCheckCode ::" commandsSource)
                checkSource = maybe start (`take` start) (substringOffset "runCheck ::" start)
            assertBool "the check-code tools are resolved through findExecutable" (not ("findExecutable" `isInfixOf` checkSource))
        , testCase "a container that departed before inspection is skipped and every other inspect failure stays fatal" $ do
            directContainerMountObservation (Right (ExitFailure 1, "", "Error response from daemon: No such object: abc"))
                @?= Right ""
            directContainerMountObservation (Right (ExitSuccess, "/var/tmp/data\n", ""))
                @?= Right "/var/tmp/data\n"
            assertBool "an unrelated inspect failure was skipped" (isLeft (directContainerMountObservation (Right (ExitFailure 1, "", "permission denied"))))
            assertBool "a failed run was skipped" (isLeft (directContainerMountObservation (Left "docker is absent")))
            assertBool "a malformed listing was accepted" (isLeft (directContainerCandidates (Right (ExitSuccess, "not-a-container\n", ""))))
            directContainerMountSources "/var/lib/data/tést" "[{\"Destination\":\"/var/lib/data/tést\",\"Source\":\"/host/tést\"},{\"Destination\":\"/other\",\"Source\":\"/x\"}]"
                @?= Right ["/host/tést"]
            directContainerMountSources "/var/lib/data" "null" @?= Right []
            directContainerMountSources "/var/lib/data" "" @?= Right []
            assertBool "a malformed mount list was accepted" (isLeft (directContainerMountSources "/var/lib/data" "{"))
            assertBool "a mount without a destination was accepted" (isLeft (directContainerMountSources "/var/lib/data" "[{\"Source\":\"/x\"}]"))
            let profile = fixtureHarnessProfile "mount"
            directDurableMountSource profile "/var/lib/data" (Right (ExitSuccess, "", ""))
                @?= Left "direct nvkind durable bind: the admitted child destination is absent"
            directDurableMountSource profile "/var/lib/data" (Right (ExitSuccess, "/a\n/b\n", ""))
                @?= Left "direct nvkind durable bind: the admitted child destination is duplicated"
        , testCase "dependencyLifetime adds the 1024-version lease or refuses overflow" $ do
            dependencyLifetime 0 @?= Right 1024
            dependencyLifetime (maxBound - 1024) @?= Right maxBound
            dependencyLifetime (maxBound - 1023) @?= Left "dependency lifetime overflows"
            dependencyLifetime maxBound @?= Left "dependency lifetime overflows"
        , testCase "a synchronous probe failure becomes a refusal and a cancellation is rethrown" $ do
            failed <- trySynchronous (ioError (userError "probe failed") :: IO ())
            fmap (const ()) failed `seq` assertBool "a synchronous exception was not converted" (either (const True) (const False) failed)
            succeeded <- trySynchronous (pure (7 :: Int))
            either (const Nothing) Just succeeded @?= Just 7
            interrupted <- try (trySynchronous (throwIO UserInterrupt :: IO ()))
            case interrupted of
                Left raised -> fromException raised @?= Just UserInterrupt
                Right other -> assertFailure ("the cancellation was swallowed: " ++ either (const "Left") (const "Right") other)
        , testCase "direct reservation reports every uncapped outer-host dimension" $ do
            let envelope = Context.ResourceEnvelope 6 "10GiB" "80GiB"
                decision = DirectHostWallsUnsupported envelope [ProviderCpuWall, ProviderMemoryWall, ProviderStorageWall]
            case renderDirectProviderWallDecision decision of
                Nothing -> assertFailure "direct host omitted its wall decision"
                Just report -> do
                    forM_ ["outer build", "project container", "uncapped", "CPU", "memory", "storage"] $ \term ->
                        assertBool ("report omitted " ++ term) (term `isInfixOf` report)
            renderDirectProviderWallDecision ProviderWallsDelegated @?= Nothing
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            let reservation = fromMaybe "" (declarationSlice "runDirectProviderReservation" commandsSource)
            assertBool
                "direct reservation does not consume the planned decision"
                ("renderDirectProviderWallDecision (provisionWallDecision provision)" `isInfixOf` reservation)
        , testCase "provider reachability refuses an absent frame" $
            demoProviderReachAdmission False
                @?= Left (Step.TeardownFailed "provider reverse: managed provider frame is absent; retained children cannot be reached")
        , testCase "provider reachability admits an existing frame for retained-child cleanup" $
            demoProviderReachAdmission True @?= Right ()
        , testCase "provider reverse admits reachability before entering either provider effect branch" $ do
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            let reverseSource = fromMaybe "" (declarationSlice "demoProviderReverse" commandsSource)
                admissionSource = maybe "" (`take` reverseSource) (substringOffset "    reversePresent provider = do" reverseSource)
                admissionStages =
                    [ "if action == ReachFrame"
                    , "demoProviderReachAdmission <$> substrateExists cfg provider"
                    , "either pure (const (reversePresent provider)) admission"
                    ]
            offsets <- maybe (assertFailure "provider reachability bypasses absent-frame admission") pure (traverse (`substringOffset` admissionSource) admissionStages)
            assertBool "provider admission stages are out of order" (and (zipWith (<) offsets (drop 1 offsets)))
            forM_ ["runEffectsBestEffort", "substrateWait", "discoverStrongProviderBackend"] $ \effect ->
                assertBool ("provider effect precedes admission: " ++ effect) (not (effect `isInfixOf` admissionSource))
        , testCase "cluster config is derived only from the exact plan slices" $ do
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            let rendererSource =
                    (fromMaybe "" (declarationSlice "demoExactRenderedClusterConfig" commandsSource))
                exactDerivation =
                    [ "demoExactPlanSlices cfg plan"
                    , "plannedStepFrameId planned"
                    , "frame == T.pack directContainerRuntimeFrameId"
                    , "NvkindDriver"
                    , "KindDriver"
                    , "dockerHostDataPath = case driver of"
                    , "NvkindDriver -> durableRoot"
                    , "renderExactClusterConfig driver dockerHostDataPath digest cfg clusterSlice"
                    ]
                positions = traverse (`substringOffset` rendererSource) exactDerivation
            case positions of
                Nothing -> assertFailure "the command projection lost an exact cluster-config derivation stage"
                Just offsets ->
                    assertBool
                        "cluster config stages are not ordered slice/driver/render"
                        (and (zipWith (<) offsets (drop 1 offsets)))
            assertBool
                "the command projection accepts an independently supplied driver"
                (not ("demoExactRenderedClusterConfig driver" `isInfixOf` rendererSource))
            assertBool
                "the command projection accepts independently supplied ports"
                (not ("demoExactRenderedClusterConfig published" `isInfixOf` rendererSource))
        , testCase "the cluster action adopts exact provider, reconcile, cordon, readiness, and package order" $ do
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            adopter <- maybe (assertFailure "deployKindAction is not a top-level declaration") pure (declarationSlice "deployKindAction" commandsSource)
            let stages =
                    [ "canonicalDemoConfigProjection (stepExecutionConfigDigest execution) projectCfg"
                    , "withFreshCarriedRunningProviderDependency"
                    , "withExecutionOwnedCluster"
                    , "withExactPlanOwnedClusterConfig"
                    , "discoverStrongClusterBackend"
                    , "withPreparedClusterReconcile"
                    , "runClusterReconcileCall"
                    , "carryClusterReconcileSettlement"
                    , "runClusterCordonCall"
                    , "pollUntilReady"
                    , "ensureDirectNvidiaClusterRuntime"
                    , "withPreparedClusterExposure"
                    , "registerClusterRuntimeDependencyPackage"
                    ]
            offsets <- maybe (assertFailure "the exact cluster adopter lost a required stage") pure (traverse (`substringOffset` adopter) stages)
            assertBool "cluster adoption stages are out of order" (and (zipWith (<) offsets (drop 1 offsets)))
            assertBool "the VM provider route is absent" ("core:deploy-vm" `isInfixOf` adopter && "runtime://provider/demo-vm-readiness" `isInfixOf` adopter)
            assertBool "the Direct provider route is absent" ("providerKey = \"core:deploy-vm\"" `isInfixOf` adopter && "runtime://provider/demo-direct-readiness" `isInfixOf` adopter)
            assertBool "the adopted action still calls the compatibility cluster mutator" (not ("clusterCreate cfg" `isInfixOf` adopter))
            assertBool "the adopted action independently derives a descriptive cluster slice" (not ("clusterSliceOfBudget" `isInfixOf` commandsSource))
        , testCase "application-facing host clients open only their semantic resolved exposure" $ do
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            let adopters =
                    [ ("deployObjectStoreAction stepCfg execution", "deploy-object-store", "object-store")
                    , ("deployRegistryAction stepCfg execution", "deploy-registry", "registry")
                    , ("pushImageAction stepCfg execution", "push-image", "registry")
                    , ("exposeAction stepCfg execution", "expose-port", "web")
                    ]
            mapM_
                ( \(function, nonce, service) -> do
                    let body = fromMaybe "" (declarationSlice (takeWhile (/= ' ') function) commandsSource)
                        exactOpen = "withDemoServiceExposure stepCfg execution"
                    assertBool (function ++ " does not open the exact cluster package") (exactOpen `isInfixOf` take 5000 body)
                    assertBool (function ++ " does not select its semantic service") (("\"" ++ nonce ++ "\" \"" ++ service ++ "\"") `isInfixOf` take 5000 body)
                    assertBool (function ++ " constructs a fixed local endpoint") (not ("127.0.0.1:" `isInfixOf` take 5000 body || "localhost:" `isInfixOf` take 5000 body))
                )
                adopters
            let hostHelper = fromMaybe "" (declarationSlice "withHostAcceleratorExposure" commandsSource)
                hostAction = fromMaybe "" (declarationSlice "startHostAcceleratorDaemonAction" commandsSource)
                stages =
                    [ "discoverStrongProviderBackend"
                    , "withFreshRunningProviderHandle"
                    , "withProviderBoundExec"
                    , "discoverProvider"
                    , "observeShippedClusterExposure"
                    ]
            offsets <- maybe (assertFailure "the host accelerator lost a provider-frame observation stage") pure (traverse (`substringOffset` hostHelper) stages)
            assertBool "the host accelerator provider-frame stages are out of order" (and (zipWith (<) offsets (drop 1 offsets)))
            assertBool "the host accelerator does not select its semantic service in the far frame" ("\"accelerator\"" `isInfixOf` take 5000 hostHelper)
            hostClusterStateDirectory @?= "/var/tmp/hostbootstrap-demo-data/cluster/kind/state"
            assertBool "the host accelerator still expects the child cluster package to survive handoff" (not ("withDemoServiceExposure" `isInfixOf` take 5000 hostAction))
            assertBool "the host accelerator does not consume the freshly observed port" ("withHostAcceleratorExposure projectCfg execution" `isInfixOf` take 5000 hostAction && "show hostPort" `isInfixOf` take 5000 hostAction)
        , testCase "the chart action consumes the exact cluster package and generic workload transaction" $ do
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            let adopterTail = fromMaybe "" (declarationSlice "deployChartAction" commandsSource)
                adopter = maybe adopterTail (`take` adopterTail) (substringOffset "{- | The accelerator hub" adopterTail)
                stages =
                    [ "stepExecutionPreparedGate execution"
                    , "prepareDemoServiceActivation projectCfg execution"
                    , "withNodeResourceOfKind execution ClusterResourceKind \"core:deploy-kind\""
                    , "withNodeChartWorkloadResource execution"
                    , "withFreshClusterRuntimeDependency execution"
                    , "withPreparedActivatedChartWorkload chart cluster readiness execution values activationRevision gate"
                    , "runChartWorkloadCall Nothing"
                    ]
            offsets <- maybe (assertFailure "the exact chart adopter lost a required stage") pure (traverse (`substringOffset` adopter) stages)
            assertBool "chart adoption stages are out of order" (and (zipWith (<) offsets (drop 1 offsets)))
            assertBool "the chart adopter still calls the compatibility mutator" (not ("deployChart cfg" `isInfixOf` adopter))
            assertBool "the chart adopter still applies a caller-built ConfigMap" (not ("runOrDieStdin cfg Kubectl [\"apply\"" `isInfixOf` adopter))
            let declarationTail = fromMaybe "" (declarationSlice "declaredChartStep" commandsSource)
                declaration = take 1800 declarationTail
                declarationShape = unwords (words declaration)
            assertBool "the chart declaration does not derive its exact service activation frame" ("serviceFrame = snd (renderServiceConfigForContext cfg (context cfg))" `isInfixOf` declaration)
            assertBool "the exact service activation frame is absent from the chart resource declaration" ("workloadDigest serviceFrame \"web\"" `isInfixOf` declarationShape)
            assertBool
                "the chart resource is missing its pending effect declaration"
                ("Step.declaresEffectPreflight pendingReconcileEffects $ Step.declaresChartWorkloadResource" `isInfixOf` declarationShape)
        , testCase "the reverse command authenticates exact chart ownership without a forward package" $ do
            commandSource <- readFile "../core/hostbootstrap-core/src/HostBootstrap/Command.hs"
            let productionTail = maybe "" (`drop` commandSource) (substringOffset "runProductionTeardown root validated ctx cfg verb = do" commandSource)
                production = maybe productionTail (`take` productionTail) (substringOffset "openAuthorityStore ::" productionTail)
                stages =
                    [ "runRootProjectReverseLifecycleEntry"
                    , "localWorkOperationKey local"
                    , "resourceRecordKey planDigest frame resource"
                    , "readProtectedRecord session recordKey"
                    , "verifyProjectChartResourceRecordBundle plan chart"
                    , "runVerifiedChartWorkloadCleanupCall cfg (planForRoot root ctx) chart bundle"
                    ]
            offsets <- maybe (assertFailure "the reverse chart adopter lost an authenticated stage") pure (traverse (`substringOffset` production) stages)
            assertBool "reverse chart stages are out of order" (and (zipWith (<) offsets (drop 1 offsets)))
            assertBool "reverse adoption reconstructs a forward execution package" (not ("PlanExecutionPackage" `isInfixOf` production))
        , testCase "reverse releases the recorded relay before retained cluster ownership in both routes" $ do
            coreSource <- readFile "../core/hostbootstrap-core/src/HostBootstrap/Command.hs"
            childSource <- readFile "../core/hostbootstrap-core/src/HostBootstrap/Command/Child/Reverse.hs"
            demoSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            let coreReverse = maybe "" (`drop` coreSource) (substringOffset "runProductionTeardown root validated ctx cfg verb = do" coreSource)
                coreRelease = maybe "" (`drop` coreSource) (substringOffset "releaseRetainedClusterLifecycle cfg plan = do" coreSource)
                directReverse = maybe "" (`drop` demoSource) (substringOffset "demoDirectClusterReverseAt profile root cfg" demoSource)
                ordered body first second = case (substringOffset first body, substringOffset second body) of
                    (Just left, Just right) -> left < right
                    _ -> False
            assertBool "core reverse does not enter retained ownership release" ("releaseRetainedClusterLifecycle cfg (planForRoot root ctx)" `isInfixOf` coreReverse)
            assertBool "core reverse does not release exposure before retained cluster ownership" (ordered coreRelease "releaseRecordedClusterExposure cfg plan" "releaseRetainedCluster cfg (retainedClusterProjection plan)")
            assertBool "child reverse does not release exposure before retained cluster ownership" (ordered childSource "releaseRecordedClusterExposureFenced host plan gate" "releaseRetainedClusterFenced host plan gate")
            assertBool "direct reverse does not release exposure before retained nvkind ownership" (ordered directReverse "releaseRecordedClusterExposure cfg directPlan" "directClusterReleaseArgs dockerHostDataPath (dataPath directPlan) profile")
            assertBool "direct reverse no longer bypasses retained ownership with raw kind" (not ("directClusterTeardownArgs" `isInfixOf` directReverse))
            let childRelease = maybe "" (`drop` demoSource) (substringOffset "runDirectClusterReleaseChild rawProfile = do" demoSource)
            assertBool "direct child does not use the closed lifecycle profile parser" ("profileFromPlanName (T.pack rawProfile)" `isInfixOf` childRelease)
            assertBool "direct child does not release the fixed project plan through retained ownership" ("releaseRetainedCluster cfg (retainedClusterProjection directPlan)" `isInfixOf` childRelease)
        , testCase "pristine guest setup uses the closed probe-first bootstrap before post-bootstrap delivery" $ do
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            let bootstrapTail = fromMaybe "" (declarationSlice "runVmBootstrap" commandsSource)
                bootstrap = maybe bootstrapTail (`take` bootstrapTail) (substringOffset "reportGuestBootstrap outcome" bootstrapTail)
                stages =
                    [ "stageSource vmReady cfg provider"
                    , "streamVMConfig vmReady cfg provider parentCfg ctx"
                    , "mkGuestBootstrapTarget"
                    , "runGuestBootstrap cfg (providerLiftContext provider) bootstrapTarget"
                    , "install the verification key and sibling vm-orchestrator-1 config beside the bootstrapped binary"
                    , "install Docker in the VM"
                    ]
            offsets <- maybe (assertFailure "the guest setup lost a required bootstrap/delivery stage") pure (traverse (`substringOffset` bootstrap) stages)
            assertBool "guest bootstrap and post-bootstrap delivery are out of order" (and (zipWith (<) offsets (drop 1 offsets)))
            assertBool "guest setup still carries a manual ghcup installer" (not ("get-ghcup.haskell.org" `isInfixOf` bootstrap))
            assertBool "guest setup still carries a manual pipx project install" (not ("pipx install --force" `isInfixOf` bootstrap))
            assertBool "guest Docker install does not provide the authenticated-build frontend" (any ("docker.io docker-buildx acl" `isInfixOf`) (installDockerCommands ProviderLima "/repo") && "installDockerCommand (providerKind provider) vmRepoRoot" `isInfixOf` bootstrap)
        , testCase "the VM deployment performs exact provider settlement before package registration" $ do
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            let backendSource =
                    fromMaybe "" (declarationSlice "demoVmBackendSpec" commandsSource)
                adopterSource =
                    fromMaybe "" (declarationSlice "runExactVmProvider" commandsSource)
                        ++ fromMaybe "" (declarationSlice "runDemoProviderReadiness" commandsSource)
                exactCallsite =
                    [ "stepExecutionPreparedGate execution"
                    , "withNodeResourceOfKind execution ProviderResourceKind (stepExecutionOperationKey execution)"
                    , "withNodeObservedResource execution planned"
                    , "withPreparedProviderProvision execution"
                    , "runProviderProvisionCall backend preparedProvision"
                    , "settleProviderProvision Nothing preparedProvision provisionCall"
                    , "withPreparedProviderReadinessSuccessor execution planned managed adapterVersion"
                    , "runDemoProviderReadiness backend execution"
                    , "runProviderReadyCall backend prepared"
                    , "settleProviderReady prepared readyCall"
                    , "carryRunningProviderSettlement execution advance adapterVersion"
                    , "registerRunningProviderDependencyPackage backend execution scopeCommitment gate prepared advance"
                    ]
                positions = traverse (`substringOffset` unwords (words adopterSource)) (map (unwords . words) exactCallsite)
            case positions of
                Nothing -> assertFailure "the exact VM provider callsite lost a required lifecycle stage"
                Just offsets ->
                    assertBool
                        "provider lifecycle stages are not ordered prepare/provision/ready/carry/register"
                        (and (zipWith (<) offsets (drop 1 offsets)))
            assertBool
                "the VM action does not receive its exact StepExecution"
                ("changed (runVmUp root description cfg)" `isInfixOf` commandsSource)
            let vmActionTail = fromMaybe "" (declarationSlice "runVmUp" commandsSource)
                vmAction = maybe vmActionTail (`take` vmActionTail) (substringOffset "runCopySource ::" vmActionTail)
                wslAction = maybe "" (`drop` vmAction) (substringOffset "ProviderWsl2 -> do" vmAction)
                wslStages =
                    [ "planProviderProvision sp envelope (Just durableShare)"
                    , "runEffects cfg (wallEffectsOnly (provisionEffects launch))"
                    , "runExactVmProvider expected projectCfg cfg execution sp"
                    ]
            wslOffsets <-
                maybe
                    (assertFailure "the WSL2 action lost its wall or prepared registration stage")
                    pure
                    (traverse (`substringOffset` wslAction) wslStages)
            assertBool "the WSL2 wall precedes prepared registration" (and (zipWith (<) wslOffsets (drop 1 wslOffsets)))
            assertBool
                "the provider package route is no longer the fixed invocation-local readiness route"
                ("\"runtime://provider/demo-vm-readiness\"" `isInfixOf` commandsSource)
            assertBool
                "Lima does not enter the same exact VM provider adopter as Incus"
                ( "ProviderIncus -> runExactVmProvider" `isInfixOf` commandsSource
                    && "runExactVmProvider expected projectCfg cfg execution sp" `isInfixOf` commandsSource
                    && "demoVmBackendSpec description cfg provider" `isInfixOf` adopterSource
                    && "mkLimaBackendSpec cfg provider envelope (HostPathShare host guest Nothing)" `isInfixOf` backendSource
                )
            assertBool
                "the provider adopter reconstructed an operation-name fallback"
                (not ("withNodeResourceOfKind execution ProviderResourceKind \"" `isInfixOf` commandsSource))
        , testCase "Incus reverse re-enters the retained provider ownership record" $ do
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            let reverseSource = fromMaybe "" (declarationSlice "demoProviderReverse" commandsSource)
                incusBranch = maybe reverseSource (`take` reverseSource) (substringOffset "else case action of" reverseSource)
            assertBool "Incus reverse lost strong-backend discovery" ("discoverStrongProviderBackend cfg backendSpec" `isInfixOf` reverseSource)
            assertBool "Incus destroy bypasses retained ownership" ("runRetainedProviderDelete backend" `isInfixOf` reverseSource)
            assertBool "Incus down bypasses retained ownership" ("runRetainedProviderStop backend" `isInfixOf` reverseSource)
            assertBool
                "Incus reverse still reaches the raw provider delete plan"
                (not ("planProviderDelete" `isInfixOf` incusBranch))
        , testCase "the Direct reservation settles exactly before CUDA and package consumers" $ do
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            let bootstrapSource =
                    (fromMaybe "" (declarationSlice "runDirectProviderReservation" commandsSource))
                adopterSource =
                    (fromMaybe "" (declarationSlice "runExactDirectProvider" commandsSource))
                exactCallsite =
                    [ "stepExecutionPreparedGate execution"
                    , "mkDirectHostBackendSpec cfg canonicalRoot (T.unpack image)"
                    , "withNodeResourceOfKind execution ProviderResourceKind (stepExecutionOperationKey execution)"
                    , "withNodeObservedResource execution planned"
                    , "withPreparedProviderProvision execution"
                    , "runProviderProvisionCall backend preparedProvision"
                    , "settleProviderProvision Nothing preparedProvision provisionCall"
                    , "withPreparedProviderReadinessSuccessor execution planned managed \"demo-direct-provider-v1\""
                    , "runDemoProviderReadiness backend execution scopeCommitment \"demo-direct-provider-v1\""
                    ]
                positions = traverse (`substringOffset` unwords (words adopterSource)) (map (unwords . words) exactCallsite)
            case positions of
                Nothing -> assertFailure "the exact Direct provider callsite lost a required lifecycle stage"
                Just offsets ->
                    assertBool
                        "Direct lifecycle stages are not ordered prepare/reserve/ready/carry/register"
                        (and (zipWith (<) offsets (drop 1 offsets)))
            assertBool
                "the Direct build action does not receive its exact StepExecution"
                ("changed (runDirectProviderReservation description cfg)" `isInfixOf` commandsSource)
            assertBool
                "Direct reservation does not settle in its own step apart from the CUDA step"
                ( "runExactDirectProvider parentCfg cfgAfterDocker execution root image" `isInfixOf` bootstrapSource
                    && not ("EnsureCuda" `isInfixOf` bootstrapSource)
                    && "runEnsure EnsureCuda.reconciler" `isInfixOf` fromMaybe "" (declarationSlice "runDirectHostBootstrap" commandsSource)
                )
            assertBool
                "the Direct package route is no longer the fixed invocation-local readiness route"
                ("\"runtime://provider/demo-direct-readiness\"" `isInfixOf` adopterSource)
            assertBool
                "the Direct adopter reconstructed an operation-name fallback"
                (not ("withNodeResourceOfKind execution ProviderResourceKind \"" `isInfixOf` adopterSource))
        , testCase "copy-source keeps the exact writable share lexical before VM descent" $ do
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            let fromShare =
                    (fromMaybe "" (declarationSlice "runExactVmShare" commandsSource))
                adopterSource = maybe fromShare (`take` fromShare) (substringOffset "runExactVmProvider ::" fromShare)
                exactCallsite =
                    [ "stepExecutionPreparedGate execution"
                    , "mkProviderShareSpec (hpsHostPath durableShare) (hpsGuestPath durableShare)"
                    , "withNodeResourceOfKind execution DurableShareResourceKind (stepExecutionOperationKey execution)"
                    , "withFreshRunningProviderHandle"
                    , "withPreparedProviderShare execution plannedShare shareHandle managedProvider reprobe shareSpec gate"
                    , "runProviderShareCall backend preparedShare"
                    , "settleProviderShare Nothing preparedShare shareCall"
                    , "withProviderShareSettlement"
                    , "withProviderBoundExec backend managedProvider"
                    , "reconcileNodeGuestAlias"
                    , "carryProviderShareSettlement execution managedShare \"demo-provider-share-v1\""
                    ]
                positions = traverse (`substringOffset` unwords (words adopterSource)) (map (unwords . words) exactCallsite)
            case positions of
                Nothing -> assertFailure "the exact copy-source adopter lost a required lexical stage"
                Just offsets ->
                    assertBool
                        "copy-source stages are not ordered recover/prepare/attach/settle/use/close"
                        (and (zipWith (<) offsets (drop 1 offsets)))
            vmPlans <- demoPlanOnHost (Substrate LinuxCpu Amd64)
            directPlan <- withDemoRoot (\root -> pure (expectPlan (demoChainFor (Substrate LinuxGpu Amd64) root hostCfg)))
            forM_ vmPlans $ \vmPlan ->
                assertBool
                    "the VM topology does not contain exactly one copy-source action"
                    (length (filter ((== "copy-source") . stepKindName . stepKind) (NonEmpty.toList (stepPlanSteps vmPlan))) == 1)
            assertBool
                "the Direct topology acquired a VM-only copy-source action"
                (all ((/= "copy-source") . stepKindName . stepKind) (NonEmpty.toList (stepPlanSteps directPlan)))
            assertBool
                "the managed share was written into a cross-node carrier"
                (not ("carryManagedResource" `isInfixOf` adopterSource))
            let normalizedAdopter = unwords (words adopterSource)
                carriage = "carryProviderShareSettlement"
                afterCarriage = drop 1 (breakOnAll carriage normalizedAdopter)
            assertBool "the adopter does not carry the share settlement exactly once" (length afterCarriage == 1)
            case afterCarriage of
                [rest] -> do
                    let registration = substringOffset "registerProviderShareDependencyPackage" rest
                        route = substringOffset "\"runtime://provider-share/demo-vm-share-readiness\"" rest
                    case (registration, route) of
                        (Just registered, Just routed) ->
                            assertBool "the share registration does not name its readiness route" (registered < routed)
                        _ -> assertFailure "the share registration after carriage is missing or has no readiness route"
                _ -> pure ()
            let chainSource =
                    (fromMaybe "" (declarationSlice "demoVmBackedStackAt" commandsSource))
            assertBool
                "the pristine guest binary is not installed before the shipped alias transaction"
                ( case (substringOffset "runVmBootstrap cfg" chainSource, substringOffset "runCopySource root shareDescription aliasDescription cfg" chainSource) of
                    (Just bootstrapOffset, Just copyOffset) -> bootstrapOffset < copyOffset
                    _ -> False
                )
            assertBool
                "the VM descent is not owned by the post-bootstrap copy-source node"
                ( "descendsVia\n        providerContext\n        ( reversedBy"
                    `isInfixOf` chainSource
                )
            let copySourceTail =
                    fromMaybe "" (declarationSlice "runCopySource" commandsSource)
                copySourceBody =
                    maybe copySourceTail (`take` copySourceTail) (substringOffset "runExactVmShare ::" copySourceTail)
            assertBool
                "copy-source does not re-mint the ephemeral provider witness after the share settles"
                ( case (substringOffset "runExactVmShare projectCfg cfg execution durableShare" copySourceBody, substringOffset "mintVmProviderWitness cfg sp" copySourceBody) of
                    (Just shareOffset, Just witnessOffset) -> shareOffset < witnessOffset
                    _ -> False
                )
        , testCase "copy-source settles every VM provider's durable alias through the exact route alone" $ do
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            start <- maybe (assertFailure "copy-source declaration is absent") pure (substringOffset "runCopySource ::" commandsSource)
            let copySourceTail = drop start commandsSource
            end <- maybe (assertFailure "provider-witness declaration is absent") pure (substringOffset "mintVmProviderWitness ::" copySourceTail)
            let body = take end copySourceTail
            length (filter (isPrefixOf "runExactVmShare") (tails body)) @?= 1
            assertBool "copy-source has a common VM route" (not ("providerKind" `isInfixOf` body))
            forM_ ["reconcileShippedDurableAlias", "reconcileDurableShare"] $ \retired ->
                assertBool ("copy-source retained " <> retired) (not (retired `isInfixOf` commandsSource))
        , testCase "the guest alias settles inside the managed copy-source continuation" $ do
            mapM_
                ( \substrate -> do
                    admitted <- withDemoRoot (\root -> admitPlanOnHost substrate (demoChainFor substrate root hostCfg))
                    forM_ admitted $ \plan ->
                        case [reverseAction | step <- NonEmpty.toList (stepPlanSteps plan), stepKindName (stepKind step) == "copy-source", Just reverseAction <- [Step.stepReverse step]] of
                            [reverseAction] -> do
                                outcome <- reverseAction (error "alias retention must not inspect a host configuration or perform guest effects") Step.RetainResource
                                outcome @?= Step.TeardownForeignRetained "the owned guest alias persists across provider stop/restart"
                            _ -> assertFailure "the VM plan must retain exactly one guest-alias reverse adapter"
                )
                [Substrate LinuxCpu Amd64, Substrate AppleSilicon Arm64, Substrate WindowsCpu Amd64, Substrate WindowsGpu Amd64]
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            let adopterSource =
                    fromMaybe "" (declarationSlice "runExactVmShare" commandsSource)
            assertBool
                "copy-source no longer declares its exact guest-alias projection"
                ("\"core:deploy-vm/core:copy-source/guest-alias\"" `isInfixOf` commandsSource)
            assertBool
                "the exact alias does not retain the stable path and provider-selected target"
                ("mkGuestAliasSpec durableDockerHostPath (hpsGuestPath durableShare)" `isInfixOf` adopterSource)
            assertBool
                "alias reconciliation escaped the provider/share settlement continuation"
                ( case (substringOffset "\\managedShare _ -> do" adopterSource, substringOffset "reconcileNodeGuestAlias" adopterSource) of
                    (Just shareOffset, Just aliasOffset) -> shareOffset < aliasOffset
                    _ -> False
                )
            assertBool
                "a manual guest alias classifier remains in the demo"
                ( all
                    (\legacy -> not (legacy `isInfixOf` commandsSource))
                    [ "mintDurableAlias"
                    , "gatherVMAliasFacts"
                    , "planAliasEnsure"
                    , "classifyAlias"
                    ]
                    && "demoGuestAliasReverse" `isInfixOf` commandsSource
                    && "ShipGiveBackSymbolicLink" `isInfixOf` commandsSource
                )
            assertBool
                "Harness teardown restores descendants without chmodding the virtiofs mountpoint before giving back the guest alias"
                ( guestShareRestoreCommand "/var/tmp/demo data"
                    == "sudo find '/var/tmp/demo data/' -mindepth 1 ! -type l -exec chmod a+rwX -- {} +"
                    && "guestShareRestoreCommand durableDockerHostPath" `isInfixOf` commandsSource
                    && not ("sudo chmod -R a+rwX" `isInfixOf` commandsSource)
                )
            let readinessSource =
                    fromMaybe "" (declarationSlice "awaitDurableShareMounted" commandsSource)
            assertBool
                "share readiness can be forged by a writable guest-local directory"
                ( all
                    (`isInfixOf` readinessSource)
                    [ "TIO.writeFile hostProbe nonce"
                    , "shareReadinessCommand (providerKind provider)"
                    , "guestProbe"
                    , "guestReturn"
                    , "TIO.readFile hostReturn"
                    , "observed == nonce"
                    , "`finally` cleanup"
                    ]
                )
            assertBool
                "share readiness retained the old guest-writable-only success path"
                (not ("_ -> \"test -d \" ++ q ++ \" && test -w \" ++ q" `isInfixOf` readinessSource))
        , -- The per-provider command is asserted by value in "the share readiness command is asserted per provider".
          testCase "the host daemon's two lifecycle claims are protected-store entries" $ do
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            -- The run-ownership module records, in its own header, that it
            -- exists to replace a bare directory-creation lock: a hard kill
            -- skips the finally, the directory outlives its holder, and every
            -- later run refuses with a message naming a directory an operator
            -- must delete. Both of the demo's claims were that lock.
            assertBool
                "the lifecycle operation is not an OS-released store entry"
                ( "withHostAcceleratorDaemonOperation ctx action =" `isInfixOf` commandsSource
                    && "withProtectedEntry store (\\session -> Right <$> action session)"
                        `isInfixOf` commandsSource
                )
            assertBool
                "the ownership claim is not a compare-and-swapped record"
                ( "compareAndSwapProtectedRecord session key ExpectAbsent hostAcceleratorDaemonOwnerBytes"
                    `isInfixOf` commandsSource
                    && "compareAndDeleteProtectedRecord" `isInfixOf` commandsSource
                    && "ownerExists <- hostAcceleratorDaemonOwned session" `isInfixOf` commandsSource
                )
            assertBool
                "a daemon lifecycle claim is still a created directory"
                ( not ("hostAcceleratorDaemonOwnerPath" `isInfixOf` commandsSource)
                    && not ("hostAcceleratorDaemonOperationPath" `isInfixOf` commandsSource)
                    && not ("lifecycle operation already active at" `isInfixOf` commandsSource)
                )
            -- Nine one-line accessors appended one constant to one directory.
            assertBool
                "the daemon's files are not reached through one suffix function"
                ( "hostAcceleratorDaemonPath ctx suffix =" `isInfixOf` commandsSource
                    && "hostAcceleratorDaemonDir ctx </> (demoProject ++ \".\" ++ suffix)"
                        `isInfixOf` commandsSource
                )
            mapM_
                ( \accessor ->
                    assertBool
                        ("a per-file accessor survives: " ++ accessor)
                        (not ((accessor ++ " ::") `isInfixOf` commandsSource))
                )
                [ "hostAcceleratorDaemonConfigPath"
                , "hostAcceleratorDaemonPidPath"
                , "hostAcceleratorDaemonShutdownPath"
                , "hostAcceleratorDaemonReadyPath"
                , "hostAcceleratorDaemonOutputPath"
                ]
        , testCase "the registry plan consumes only a runtime-resolved exposure" $ do
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            assertBool
                "the demo registry plan is not projected from the exact runtime exposure"
                ( "demoRegistryPlan = registryPlanFromExposure . resolvedLocalExposure" `isInfixOf` commandsSource
                    && "registryConfigYaml plan" `isInfixOf` commandsSource
                    && "blobRouteObservation plan resolved" `isInfixOf` commandsSource
                    && "settleBlobRoute plan observation" `isInfixOf` commandsSource
                )
            objectStoreClusterEndpoint @?= "object-store.default.svc:9000"
        , testCase "the upload session Location is resolved absolute or relative" $ do
            -- registry:2 answers absolute, but the API permits relative, so a
            -- relative Location is resolved against the dialled endpoint.
            uploadSessionUrl
                "localhost:30500"
                "HTTP/1.1 202 Accepted\nLocation: http://localhost:30500/v2/x/blobs/uploads/abc?_state=q\n"
                @?= Just "http://localhost:30500/v2/x/blobs/uploads/abc?_state=q"
            uploadSessionUrl
                "localhost:30500"
                "HTTP/1.1 202 Accepted\nlocation: /v2/x/blobs/uploads/abc?_state=q\n"
                @?= Just "http://localhost:30500/v2/x/blobs/uploads/abc?_state=q"
            -- No Location is an explicit failure, never a guessed URL.
            uploadSessionUrl "localhost:30500" "HTTP/1.1 202 Accepted\n" @?= Nothing
        , testCase "linux-gpu selects the direct host-to-container nvkind chain" $ do
            plan <- withDemoRoot (\root -> pure (expectPlan (demoChainFor (Substrate LinuxGpu Amd64) root hostCfg)))
            let steps = NonEmpty.toList (stepPlanSteps plan)
            map frameId (NonEmpty.toList (chainFrames plan)) @?= ["host-orchestrator-0", "vm-project-container-1"]
            map (stepKindName . stepKind) steps
                @?= [ "deploy-vm"
                    , "build-image"
                    , "context-init"
                    , "deploy-kind"
                    , "deploy-object-store"
                    , "deploy-registry"
                    , "push-image"
                    , "deploy-chart"
                    , "expose-port"
                    , "deploy-accelerator-daemon"
                    ]
            assertBool "direct chain names nvkind" ("nvkind" `isInfixOf` renderChainPlan plan)
        , testCase "validated direct context selects nvkind; ordinary container selects kind" $ do
            let directCtx = Context.deriveLinuxGpuContainerContext (context hostCfg) "/workspace/demo"
                vmCtx = Context.deriveVMContextWithProvider Context.IncusVMProvider (context hostCfg) "/vm/demo"
                ordinaryCtx = Context.deriveContainerContext vmCtx "/workspace/demo"
            clusterDriver (containerPlan Production directCtx) @?= NvkindDriver
            clusterConfigFile (containerPlan Production directCtx) @?= Just "nvkind-in-cluster.yaml"
            clusterDriver (containerPlan Production ordinaryCtx) @?= KindDriver
            clusterConfigFile (containerPlan Production ordinaryCtx) @?= Just "kind.yaml"
        , testCase "every cluster template this project can select is one it ships" $ do
            -- The project owns the choice, so the project owes the proof that
            -- each answer resolves. Core resolves no template at all, which is
            -- why a missing file here can no longer hide behind a default.
            let directCtx = Context.deriveLinuxGpuContainerContext (context hostCfg) "/workspace/demo"
                vmCtx = Context.deriveVMContextWithProvider Context.IncusVMProvider (context hostCfg) "/vm/demo"
                inClusterCtx = Context.deriveContainerContext vmCtx "/workspace/demo"
                wslVmCtx = Context.deriveVMContextWithProvider Context.Wsl2VMProvider (context hostCfg) "/vm/demo"
                hostResidentCtx = Context.deriveContainerContext wslVmCtx "/workspace/demo"
                selected ctx = clusterConfigFile (containerPlan Production ctx)
            -- Two templates, two branches: the in-cluster and host-resident
            -- lanes select the same one, because the same one is what they need.
            selected hostResidentCtx @?= Just "kind.yaml"
            selected inClusterCtx @?= selected hostResidentCtx
            forM_ [directCtx, inClusterCtx, hostResidentCtx] $ \ctx ->
                case selected ctx of
                    Nothing -> assertFailure "the project selected no cluster template"
                    Just template -> do
                        present <- doesFileExist template
                        assertBool ("the selected template " <> template <> " is not shipped") present
        , testCase "VM and Direct topologies author distinct provider resources at their exact target frames" $ do
            vmPlans <- demoPlanOnHost (Substrate LinuxCpu Amd64)
            directPlan <- withDemoRoot (\root -> pure (expectPlan (demoChainFor (Substrate LinuxGpu Amd64) root hostCfg)))
            let declarations plan =
                    [ (frameId (stepFrame step), providerResourceDeclarationTargetsChild declaration)
                    | step <- NonEmpty.toList (stepPlanSteps plan)
                    , declaration <- stepProviderResourceDeclarations step
                    ]
            forM_ vmPlans $ \vmPlan -> declarations vmPlan @?= [("host-orchestrator-0", True)]
            declarations directPlan @?= [("host-orchestrator-0", False)]
        , testCase "VM provider probes retain the canonical root and provider realization" $ do
            withDemoRoot $ \root -> do
                let descriptionsOf plan =
                        [ probe
                        | step <- NonEmpty.toList (stepPlanSteps plan)
                        , probe <- Step.stepProviderProbeDescriptions step
                        ]
                    descriptions substrate = descriptionsOf (expectPlan (demoChainFor substrate root hostCfg))
                    durable = profileDataPath (clusterProfileOf hostCfg) (canonicalProjectRootPath root)
                incus <- admitPlanOnHost (Substrate LinuxCpu Amd64) (demoChainFor (Substrate LinuxCpu Amd64) root hostCfg)
                forM_ incus $ \plan -> case descriptionsOf plan of
                    [probe@(Step.IncusProviderProbe _ _ _ stateRoot _ _ _)] -> do
                        stateRoot @?= durable </> ".provider-state"
                        route <- maybe (assertFailure "missing VM descent") pure (frameDescent "host-orchestrator-0" plan)
                        admitDemoVmProviderDescription hostCfg route (canonicalProjectRootPath root) (Just probe) @?= Right probe
                        assertBool "a changed provider root was accepted" $
                            isLeft (admitDemoVmProviderDescription hostCfg route (canonicalProjectRootPath root </> "other") (Just probe))
                        assertBool "a missing provider description was accepted" $
                            isLeft (admitDemoVmProviderDescription hostCfg route (canonicalProjectRootPath root) Nothing)
                    probes -> assertFailure ("unexpected Incus provider probe: " ++ show probes)
                apple <- admitPlanOnHost (Substrate AppleSilicon Arm64) (demoChainFor (Substrate AppleSilicon Arm64) root hostCfg)
                forM_ apple $ \plan -> case descriptionsOf plan of
                    [Step.LimaProviderProbe _ _ _ _ host _] -> host @?= durable
                    probes -> assertFailure ("unexpected Lima provider probe: " ++ show probes)
                case descriptions (Substrate WindowsCpu Amd64) of
                    [Step.Wsl2ProviderProbe _ _ _ _ host _] -> host @?= durable
                    probes -> assertFailure ("unexpected WSL2 provider probe: " ++ show probes)
        , testCase "the copy-source share declaration binds the backend's exact share" $
            withDemoRoot $ \root -> forM_ [Substrate LinuxCpu Amd64, Substrate AppleSilicon Arm64, Substrate WindowsCpu Amd64, Substrate WindowsGpu Amd64] $ \substrate -> do
                admitted <- admitPlanOnHost substrate (demoChainFor substrate root hostCfg)
                forM_ admitted $ \plan -> do
                    route <- maybe (assertFailure "missing VM descent") pure (frameDescent "host-orchestrator-0" plan)
                    let rootPath = canonicalProjectRootPath root
                    case [ declared
                         | step <- NonEmpty.toList (stepPlanSteps plan)
                         , stepKindName (stepKind step) == "copy-source"
                         , declared <- Step.stepShareProbeDescriptions step
                         ] of
                        [declared@(Step.ShareProbeDescription host guest)] -> do
                            host @?= profileDataPath (clusterProfileOf hostCfg) rootPath
                            share <- either assertFailure pure (admitDemoShareDescription hostCfg route rootPath (Just declared))
                            (hpsHostPath share, hpsGuestPath share) @?= (host, guest)
                            assertBool "a share for another project root was admitted" $
                                isLeft (admitDemoShareDescription hostCfg route (rootPath </> "other") (Just declared))
                            assertBool "a changed guest target was admitted" $
                                isLeft (admitDemoShareDescription hostCfg route rootPath (Just (Step.ShareProbeDescription host (guest <> "-other"))))
                            assertBool "a missing share declaration was admitted" $
                                isLeft (admitDemoShareDescription hostCfg route rootPath Nothing)
                        declarations -> assertFailure ("copy-source must declare exactly one share, got " ++ show declarations)
        , testCase "the copy-source alias declaration binds the backend's exact alias" $
            withDemoRoot $ \root -> forM_ [Substrate LinuxCpu Amd64, Substrate AppleSilicon Arm64, Substrate WindowsCpu Amd64, Substrate WindowsGpu Amd64] $ \substrate -> do
                admitted <- admitPlanOnHost substrate (demoChainFor substrate root hostCfg)
                forM_ admitted $ \plan -> do
                    route <- maybe (assertFailure "missing VM descent") pure (frameDescent "host-orchestrator-0" plan)
                    let rootPath = canonicalProjectRootPath root
                        copySources = [step | step <- NonEmpty.toList (stepPlanSteps plan), stepKindName (stepKind step) == "copy-source"]
                    case (concatMap Step.stepAliasProbeDescriptions copySources, concatMap Step.stepShareProbeDescriptions copySources) of
                        ([declared@(Step.AliasProbeDescription alias linkTarget)], [Step.ShareProbeDescription _ guest]) -> do
                            (alias, linkTarget) @?= (durableDockerHostPath, guest)
                            admitDemoAliasDescription hostCfg route rootPath (Just declared) @?= Right ()
                            assertBool "an alias for another project root was admitted" $
                                isLeft (admitDemoAliasDescription hostCfg route (rootPath </> "other") (Just declared))
                            assertBool "a changed alias path was admitted" $
                                isLeft (admitDemoAliasDescription hostCfg route rootPath (Just (Step.AliasProbeDescription (alias <> "-other") linkTarget)))
                            assertBool "a missing alias declaration was admitted" $
                                isLeft (admitDemoAliasDescription hostCfg route rootPath Nothing)
                        declarations -> assertFailure ("copy-source must declare exactly one alias beside its share, got " ++ show declarations)
        , testCase "the object-store node declares the container cluster's exact object-store Deployment" $
            forM_ [(Substrate LinuxGpu Amd64, False), (Substrate WindowsCpu Amd64, True), (Substrate LinuxCpu Amd64, True)] $ \(substrate, guest) -> do
                admitted <- demoPlanOnHost substrate
                forM_ admitted $ \plan ->
                    case ( guest
                         , [ description
                           | step <- NonEmpty.toList (stepPlanSteps plan)
                           , stepKindName (stepKind step) == "deploy-object-store"
                           , description <- Step.stepClusterObjectProbeDescriptions step
                           ]
                         ) of
                        (False, []) -> pure ()
                        (True, [Step.ClusterObjectProbeDescription state cluster namespace kind name]) -> do
                            state @?= "/var/tmp/hostbootstrap-demo-data/cluster/kind/state"
                            (namespace, kind, name) @?= ("default", "deployment", "object-store")
                            let ctx = Context.deriveContainerContext (Context.deriveVMContextWithProvider Context.IncusVMProvider (context hostCfg) "/vm/demo") "/workspace/demo"
                            cluster @?= T.pack (clusterName (containerPlan (clusterProfileOf hostCfg) ctx))
                        (_, declarations) -> assertFailure ("unexpected object-store declarations: " ++ show declarations)
        , testCase "the cluster node declares its Kind cluster's kube-system namespace identity" $
            forM_ [(Substrate LinuxGpu Amd64, False), (Substrate WindowsCpu Amd64, True), (Substrate LinuxCpu Amd64, True)] $ \(substrate, guest) -> do
                admitted <- demoPlanOnHost substrate
                forM_ admitted $ \plan ->
                    case ( guest
                         , [ description
                           | step <- NonEmpty.toList (stepPlanSteps plan)
                           , stepKindName (stepKind step) == "deploy-kind"
                           , description <- Step.stepClusterObjectProbeDescriptions step
                           ]
                         ) of
                        (False, []) -> pure ()
                        (True, [Step.ClusterObjectProbeDescription state _ namespace kind name]) -> do
                            state @?= "/var/tmp/hostbootstrap-demo-data/cluster/kind/state"
                            (namespace, kind, name) @?= ("kube-system", "namespace", "kube-system")
                        (_, declarations) -> assertFailure ("unexpected cluster declarations: " ++ show declarations)
        , testCase "the chart node declares its own web Deployment" $
            forM_ [(Substrate LinuxGpu Amd64, False), (Substrate WindowsCpu Amd64, True), (Substrate LinuxCpu Amd64, True)] $ \(substrate, guest) -> do
                admitted <- demoPlanOnHost substrate
                forM_ admitted $ \plan ->
                    case ( guest
                         , [ description
                           | step <- NonEmpty.toList (stepPlanSteps plan)
                           , stepKindName (stepKind step) == "deploy-chart"
                           , description <- Step.stepClusterObjectProbeDescriptions step
                           ]
                         ) of
                        (False, []) -> pure ()
                        (True, [Step.ClusterObjectProbeDescription state _ namespace kind name]) -> do
                            state @?= "/var/tmp/hostbootstrap-demo-data/cluster/kind/state"
                            (namespace, kind, name) @?= ("default", "deployment", "hostbootstrap-demo-web")
                        (_, declarations) -> assertFailure ("unexpected chart declarations: " ++ show declarations)
        , testCase "the registry node declares the container cluster's exact registry Deployment" $
            forM_ [(Substrate LinuxGpu Amd64, False), (Substrate WindowsCpu Amd64, True), (Substrate LinuxCpu Amd64, True)] $ \(substrate, guest) -> do
                admitted <- demoPlanOnHost substrate
                forM_ admitted $ \plan ->
                    case ( guest
                         , [ description
                           | step <- NonEmpty.toList (stepPlanSteps plan)
                           , stepKindName (stepKind step) == "deploy-registry"
                           , description <- Step.stepClusterObjectProbeDescriptions step
                           ]
                         ) of
                        (False, []) -> pure ()
                        (True, [Step.ClusterObjectProbeDescription state _ namespace kind name]) -> do
                            state @?= "/var/tmp/hostbootstrap-demo-data/cluster/kind/state"
                            (namespace, kind, name) @?= ("default", "deployment", "registry")
                        (_, declarations) -> assertFailure ("unexpected registry declarations: " ++ show declarations)
        , testCase "Direct provider probe binds the canonical root and configured target image" $ do
            withDemoRoot $ \root -> do
                let substrate = Substrate LinuxGpu Amd64
                    plan = expectPlan (demoChainFor substrate root hostCfg)
                    probes = concatMap Step.stepProviderProbeDescriptions (NonEmpty.toList (stepPlanSteps plan))
                    expected = Step.DirectProviderProbe (canonicalProjectRootPath root) (T.pack (demoBaseImageFor substrate))
                probes @?= [expected]
                admitDemoDirectProviderDescription substrate (Just expected) @?= Right (canonicalProjectRootPath root, T.pack (demoBaseImageFor substrate))
                assertBool "a changed image was accepted" $
                    isLeft (admitDemoDirectProviderDescription substrate (Just (Step.DirectProviderProbe (canonicalProjectRootPath root) "foreign")))
                assertBool "a missing Direct description was accepted" $
                    isLeft (admitDemoDirectProviderDescription substrate Nothing)
                step <- case filter (elem expected . Step.stepProviderProbeDescriptions) (NonEmpty.toList (stepPlanSteps plan)) of
                    [providerStep] -> pure providerStep
                    _ -> assertFailure "the Direct provider step is missing"
                let keys = NonEmpty.singleton "core:deploy-vm"
                case Step.stepEffectPreflight step (HostConfig substrate mempty) keys of
                    Just (Left _) -> pure ()
                    _ -> assertFailure "preflight accepted a missing Docker executable"
                executable <- getExecutablePath >>= either assertFailure pure . mkAbsExe
                let host = HostConfig substrate (fromList [(Docker, executable)])
                    rootPath = canonicalProjectRootPath root
                    image = demoBaseImageFor substrate
                spec <- either (assertFailure . show) pure (mkDirectHostBackendSpec host rootPath image)
                digest <- either (assertFailure . show) pure (withResolvedProviderBinding host spec providerProvisionCallDigest)
                Step.stepEffectPreflight step host keys
                    @?= Just (Right [("core:deploy-vm", "ReservationOutcomeUnknown", digest)])
        , testCase "the exact forward-child projector covers VM, container, Direct, and Harness scopes" $ do
            withDemoRoot $ \root -> do
                let project parent child cfg lift =
                        either assertFailure pure (demoForwardChildPlan cfg (ParentFrameId parent) (ChildFrameId child) lift)
                    requireDescent frame plan =
                        maybe (assertFailure ("missing descent from " ++ frame)) pure (frameDescent frame plan)
                vmRootPlans <- admitPlanOnHost (Substrate LinuxCpu Amd64) (demoChainFor (Substrate LinuxCpu Amd64) root hostCfg)
                vmLifts <- forM vmRootPlans $ \vmRootPlan -> do
                    vmLift <- requireDescent "host-orchestrator-0" vmRootPlan
                    (vmPath, vmCfg, vmPlan) <- project "host-orchestrator-0" "vm-orchestrator-1" hostCfg vmLift
                    vmPath @?= "/root/hostbootstrap/demo"
                    Context.currentFrame (context vmCfg) @?= "vm-orchestrator-1"
                    containerLift <- requireDescent "vm-orchestrator-1" vmPlan
                    (containerPath, containerCfg, _containerPlan) <- project "vm-orchestrator-1" "vm-project-container-2" vmCfg containerLift
                    containerPath @?= "/workspace/demo"
                    Context.currentFrame (context containerCfg) @?= "vm-project-container-2"
                    -- A lift for another edge must not be accepted for the container edge.
                    case demoForwardChildPlan vmCfg (ParentFrameId "vm-orchestrator-1") (ChildFrameId "vm-project-container-2") vmLift of
                        Left refusalText -> assertBool ("refused for another reason: " ++ refusalText) ("VM-to-container lift differs from the canonical projected child" `isInfixOf` refusalText)
                        Right _ -> assertFailure "a perturbed container lift was accepted for vm-orchestrator-1 -> vm-project-container-2"
                    pure vmLift

                directRootPlan <- pure (expectPlan (demoChainFor (Substrate LinuxGpu Amd64) root hostCfg))
                directLift <- requireDescent "host-orchestrator-0" directRootPlan
                (directPath, directCfg, _directPlan) <- project "host-orchestrator-0" "vm-project-container-1" hostCfg directLift
                directPath @?= "/workspace/demo"
                Context.currentFrame (context directCfg) @?= "vm-project-container-1"

                runKey <- either assertFailure pure (mkHarnessRunKey "run-42")
                let harnessCfg = hostCfg{runProfile = HarnessRun runKey}
                harnessPlan <- pure (expectPlan (demoChainFor (Substrate LinuxGpu Amd64) root harnessCfg))
                harnessLift <- requireDescent "host-orchestrator-0" harnessPlan
                (_, projectedHarness, _) <- project "host-orchestrator-0" "vm-project-container-1" harnessCfg harnessLift
                clusterProfileOf projectedHarness @?= fixtureHarnessProfile "run-42"

                let refusedWith reason attempt = case attempt of
                        Left refusalText -> assertBool ("refused for another reason: " ++ refusalText) (reason `isInfixOf` refusalText)
                        Right _ -> assertFailure ("the edge was projected; expected a refusal containing " ++ show reason)
                refusedWith "unsupported parent/child frame, kind, or provider route" (demoForwardChildPlan hostCfg (ParentFrameId "host-orchestrator-0") (ChildFrameId "foreign") directLift)
                forM_ vmLifts $ \vmLift ->
                    case demoForwardChildPlan hostCfg (ParentFrameId "host-orchestrator-0") (ChildFrameId "vm-project-container-1") vmLift of
                        Left refusalText -> assertBool ("a VM lift for the Direct child was refused for another reason: " ++ refusalText) ("demo forward child: " `isPrefixOf` refusalText)
                        Right _ -> assertFailure "a VM lift was accepted for the Direct child"
        , testCase "the provider/cluster join accepts only one exact immediate parent" $ do
            let parents frame
                    | frame == "cluster" = Just "provider"
                    | frame == "provider" = Just "host"
                    | frame == "sibling" = Just "host"
                    | otherwise = Nothing
            demoDirectParentJoin ["provider"] ["cluster"] parents
                @?= Right ("provider", "cluster")
            demoDirectParentJoin [] ["cluster"] parents @?= Left "demo plan join: no provider resource was authored"
            demoDirectParentJoin ["provider", "sibling"] ["cluster"] parents @?= Left "demo plan join: multiple provider resources were authored"
            demoDirectParentJoin ["provider"] [] parents @?= Left "demo plan join: no cluster resource was authored"
            demoDirectParentJoin ["provider"] ["cluster", "sibling"] parents @?= Left "demo plan join: multiple cluster resources were authored"
            let refusedAsNotImmediate attempt =
                    either (isPrefixOf "demo plan join: provider frame ") (const False) attempt
            assertBool "an ancestor provider was not refused as a non-immediate parent" (refusedAsNotImmediate (demoDirectParentJoin ["host"] ["cluster"] parents))
            assertBool "a sibling provider was not refused as a non-immediate parent" (refusedAsNotImmediate (demoDirectParentJoin ["sibling"] ["cluster"] parents))
            demoDirectParentJoin ["provider"] ["root"] parents @?= Left "demo plan join: the cluster frame has no immediate parent"
        , testCase "VM and Direct operations partition by closed identity in exact order" $ do
            vmPlans <- demoPlanOnHost (Substrate LinuxCpu Amd64)
            directPlan <- withDemoRoot (\root -> pure (expectPlan (demoChainFor (Substrate LinuxGpu Amd64) root hostCfg)))
            let roles :: StepPlan -> [String]
                roles = map (roleOf . stepIdentity) . NonEmpty.toList . stepPlanSteps
                roleOf :: StepIdentity -> String
                roleOf identity =
                    either error id (foldDemoOperationRole identity "provider" "cluster" "workload" "service" "assertion")
            forM_ vmPlans $ \vmPlan ->
                roles vmPlan
                    @?= replicate 5 "provider"
                        ++ ["cluster"]
                        ++ replicate 4 "workload"
                        ++ ["assertion", "service"]
            roles directPlan
                @?= replicate 3 "provider"
                    ++ ["cluster"]
                    ++ replicate 4 "workload"
                    ++ ["assertion", "service"]
            unknown <- either assertFailure pure (projectStepId "unknown-demo-operation")
            assertBool
                "an unknown typed project identity was accepted"
                (isLeft (foldDemoOperationRole (ProjectStepIdentity unknown) () () () () ()))
        , {- The profile a container-frame plan resolves under is the run's own,
          so a harness run never takes the production cluster name or the durable
          @.data@ root; neither scope carries a host-port policy (the worked-demo phase). -}
          testCase "a harness run's container plan is scoped to its own run" $ do
            let ctx = Context.deriveContainerContext (Context.deriveVMContextWithProvider Context.IncusVMProvider (context hostCfg) "/vm/demo") "/workspace/demo"
                production = containerPlan Production ctx
                harness = containerPlan (fixtureHarnessProfile "run-42") ctx
            clusterName production @?= "hostbootstrap-demo"
            clusterName harness @?= "hostbootstrap-demo-test-run-42"
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            configSource <- readFile "src/HostBootstrapDemo/Config.hs"
            assertBool
                "plan assembly still contains a caller-selected publication table"
                ( not ("published = case driver" `isInfixOf` commandsSource)
                    && not ("publishesHostPorts" `isInfixOf` commandsSource)
                )
            assertBool
                "demo config vocabulary contains a host-port field"
                ( all
                    (not . (`isInfixOf` configSource))
                    ["hostPort ::", "hostPorts ::", "localPort ::", "publishedPort ::"]
                )
            assertBool
                "the semantic exposure targets repeat a NodePort literal beside its shared definition"
                ( "(\"registry\", registryNodePort)" `isInfixOf` configSource
                    && "(\"object-store\", objectStoreNodePort)" `isInfixOf` configSource
                    && not ("(\"registry\", 30500)" `isInfixOf` configSource)
                    && not ("(\"object-store\", 30900)" `isInfixOf` configSource)
                )
            (registryNodePort, objectStoreNodePort) @?= (30500, 30900)
            -- the durable production root is never the harness run's state
            assertBool
                "the harness run's state is its own generation"
                (dataPath harness /= dataPath production)
        , {- The profile travels in the config, so the frame that resolves the
          plan is the frame the parent handed it to. -}
          testCase "the run profile is decoded from the config and crosses each frame" $ do
            runKey <- either assertFailure pure (mkHarnessRunKey "run-42")
            let harnessCfg = hostCfg{runProfile = HarnessRun runKey}
            clusterProfileOf hostCfg @?= Production
            clusterProfileOf harnessCfg @?= fixtureHarnessProfile "run-42"
            vm <- either assertFailure pure (deriveProjectConfigForKind VMOrchestrator harnessCfg "/vm/demo")
            child <- either assertFailure pure (deriveProjectConfigForKind VMProjectContainer vm "/workspace/demo")
            clusterProfileOf vm @?= fixtureHarnessProfile "run-42"
            clusterProfileOf child @?= fixtureHarnessProfile "run-42"
        , {- The durable host root is the run's own too, and it is the *same*
          directory the resolved plan preserves — both come from
          'profileDataSegments'. That is what keeps the long gate off the
          operator's durable state (the worked-demo phase). -}
          testCase "the durable host root is the run's own, and is the path teardown preserves" $ do
            profileDataSegments Production @?= [".data"]
            profileDataSegments (fixtureHarnessProfile "run-42") @?= [".test_data", "run-42"]
            profileDataPath Production "host-root" @?= "host-root" </> ".data"
            profileDataPath (fixtureHarnessProfile "run-42") "host-root" @?= "host-root" </> ".test_data" </> "run-42"
            -- the mount and the preserved path are one directory by construction
            let ctx = Context.deriveContainerContext (Context.deriveVMContextWithProvider Context.IncusVMProvider (context hostCfg) "/vm/demo") "/workspace/demo"
            dataPath (containerPlan (fixtureHarnessProfile "run-42") ctx)
                @?= "/workspace/demo/.test_data/run-42"
            dataPath (containerPlan Production ctx)
                @?= "/workspace/demo/.data"
        , testCase "accelerator Helm values follow validated daemon placement" $ do
            let directCtx = Context.deriveLinuxGpuContainerContext (context hostCfg) "/workspace/demo"
                incusCtx = Context.deriveContainerContext (Context.deriveVMContextWithProvider Context.IncusVMProvider (context hostCfg) "/vm/demo") "/workspace/demo"
                wslCtx = Context.deriveContainerContext (Context.deriveVMContextWithProvider Context.Wsl2VMProvider (context hostCfg) "/vm/demo") "/workspace/demo"
                clusterIpValues =
                    [ ("service.port", "8080")
                    , ("service.accelerator.type", "ClusterIP")
                    , ("service.accelerator.port", "8081")
                    , ("service.accelerator.targetPort", "8081")
                    ]
            acceleratorHelmValuesForContext hostCfg directCtx @?= Right clusterIpValues
            acceleratorHelmValuesForContext hostCfg incusCtx @?= Right clusterIpValues
            acceleratorHelmValuesForContext hostCfg wslCtx
                @?= Right
                    [ ("service.port", "8080")
                    , ("service.accelerator.type", "NodePort")
                    , ("service.accelerator.port", "8081")
                    , ("service.accelerator.targetPort", "8081")
                    , ("service.accelerator.nodePort", "30081")
                    ]
            let customWebConfig = WebServiceConfig (PublicPort (validPort 9090)) (AcceleratorPort (validPort 9091))
                customPorts =
                    hostCfg
                        { webServiceConfig = customWebConfig
                        }
            acceleratorHelmValuesForContext customPorts directCtx
                @?= Right
                    [ ("service.port", "9090")
                    , ("service.accelerator.type", "ClusterIP")
                    , ("service.accelerator.port", "9091")
                    , ("service.accelerator.targetPort", "9091")
                    ]
            assertBool "invalid configured ports cannot be constructed before Helm" $
                case portFromNatural 0 of
                    Left err -> "between 1 and 65535" `isInfixOf` err
                    Right _ -> False
        , testCase "service ConfigMaps derive the actual parent topology and frame" $ do
            let directCtx = Context.deriveLinuxGpuContainerContext (context hostCfg) "/workspace/demo"
                incusCtx = Context.deriveContainerContext (Context.deriveVMContextWithProvider Context.IncusVMProvider (context hostCfg) "/vm/demo") "/workspace/demo"
                wslCtx = Context.deriveContainerContext (Context.deriveVMContextWithProvider Context.Wsl2VMProvider (context hostCfg) "/vm/demo") "/workspace/demo"
                (directConfig, directFrame) = renderServiceConfigForContext hostCfg directCtx
                (incusConfig, incusFrame) = renderServiceConfigForContext hostCfg incusCtx
                (wslConfig, wslFrame) = renderServiceConfigForContext hostCfg wslCtx
                manifest = serviceConfigMapManifest "hostbootstrap-demo-test-case" directConfig
            directFrame @?= "cluster-service-2"
            incusFrame @?= "cluster-service-3"
            wslFrame @?= "cluster-service-3"
            assertBool "direct service has no invented VM frame" (not ("topologyFrameId = \"vm-orchestrator-1\"" `T.isInfixOf` directConfig))
            assertBool "Incus provider survives into the service projection" ("IncusVMProvider" `T.isInfixOf` incusConfig)
            assertBool "WSL2 provider survives into the service projection" ("Wsl2VMProvider" `T.isInfixOf` wslConfig)
            assertBool "manifest carries every derived config line" $
                all (\line -> ("    " ++ line) `isInfixOf` manifest) (filter (not . null) (lines (T.unpack directConfig)))
        , testCase "activation rendering projects orchestration once and preserves service leaves" $ do
            let vmCtx = Context.deriveVMContextWithProvider Context.IncusVMProvider (context hostCfg) "/vm/demo"
                containerCtx = Context.deriveContainerContext vmCtx "/workspace/demo"
                containerCfg = projectConfigFromContext hostCfg containerCtx
                daemonCtx = Context.deriveClusterDaemonContext containerCtx "/workspace/demo"
                daemonCfg = projectConfigFromContext containerCfg daemonCtx
                serviceCtx = Context.deriveServiceContext containerCtx "/workspace/demo"
                serviceCfg = projectConfigFromContext containerCfg serviceCtx
                (_, projectedWebFrame) = renderActivationConfig containerCfg
                (daemonWire, preservedDaemonFrame) = renderActivationConfig daemonCfg
                (serviceWire, preservedServiceFrame) = renderActivationConfig serviceCfg
            projectedWebFrame @?= "cluster-service-3"
            preservedDaemonFrame @?= "daemon-3"
            preservedServiceFrame @?= "cluster-service-3"
            assertBool "daemon activation was reprojected as a cluster service" ("Daemon" `T.isInfixOf` daemonWire && not ("cluster-service-4" `T.isInfixOf` daemonWire))
            assertBool "service activation changed its admitted frame" ("cluster-service-3" `T.isInfixOf` serviceWire && not ("cluster-service-4" `T.isInfixOf` serviceWire))
        , testCase "durable-readback declares restart-spanning lifecycle-free readback" $ do
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            let casesTail = fromMaybe "" (declarationSlice "demoCases" commandsSource)
                cases = maybe casesTail (`take` casesTail) (substringOffset "literalCaseId ::" casesTail)
                assertionTail = fromMaybe "" (declarationSlice "assertDurableReadback" commandsSource)
                assertion = maybe assertionTail (`take` assertionTail) (substringOffset "demoProjectImage ::" assertionTail)
                onceCases = length (filter (isInfixOf "AssertOnce") (lines cases))
            assertBool "durable-readback must span the Harness restart" ("Case (literalCaseId \"durable-readback\") AssertAcrossRestart" `isInfixOf` cases)
            onceCases @?= 4
            let before = durableReadbackProbes BeforeRestart "n" "/root"
                after = durableReadbackProbes AfterRestart "n" "/root"
                postArgs probe = case probe of
                    RawCmd "docker" arguments -> arguments
                    _ -> []
            assertBool "the first assertion phase must POST the marker" (any (("-X" `elem`) . postArgs) (durableMarkerWrite before) && any (("http://n:30080/api/durable/marker" `elem`) . postArgs) (durableMarkerWrite before))
            assertBool "the second assertion phase must only read" (null (durableMarkerWrite after))
            assertBool "both phases read the same service URL" (postArgs (durableMarkerRead before) == postArgs (durableMarkerRead after) && "http://n:30080/api/durable/marker" `elem` postArgs (durableMarkerRead after))
            durableMarkerFile after @?= "/root/web/marker"
            durableMarker @?= "hostbootstrap-destroy-up-v1"
            assertBool "the readback still runs through an interpreter" (not ("RawCmd \"bash\"" `isInfixOf` assertion))
            assertBool "project-owned assertion code must not invoke lifecycle" (not ("[\"project\", \"destroy\"]" `isInfixOf` assertion || "[\"project\", \"up\"]" `isInfixOf` assertion))
        , testCase "chart and kind configs consume the placement-specific exposure" $ do
            serviceTemplate <- readFile ("chart" ++ "/templates/service.yaml")
            deploymentTemplate <- readFile ("chart" ++ "/templates/deployment.yaml")
            runtimeRbac <- readFile ("chart" ++ "/templates/runtime-rbac.yaml")
            staticConfigMap <- doesFileExist ("chart" ++ "/templates/configmap.yaml")
            playwrightConfig <- readFile ("playwright" ++ "/playwright.config.ts")
            nvkindTemplate <- readFile "nvkind-in-cluster.yaml"
            -- One kind template serves both the in-cluster and the
            -- host-resident lane, because neither reserves a host port.
            hostKind <- readFile "kind.yaml"
            let hostListenAddress = ingressKindListenAddress (acceleratorIngressPlan HostResidentDaemon 8081 30081)
                countLines fragment = length . filter (isInfixOf fragment) . lines
            assertBool "chart renders the configured accelerator Service type" (".Values.service.accelerator.type" `isInfixOf` serviceTemplate)
            assertBool "accelerator Service targets its isolated listener" (".Values.service.accelerator.targetPort" `isInfixOf` serviceTemplate)
            assertBool "chart omits nodePort unless the plan selects NodePort" ("if eq .Values.service.accelerator.type \"NodePort\"" `isInfixOf` serviceTemplate)
            assertBool "chart consumes the derived service frame" (".Values.service.currentFrame" `isInfixOf` deploymentTemplate)
            assertBool "chart rolls when the applied service config changes" (".Values.service.configHash" `isInfixOf` deploymentTemplate)
            assertBool "the chart exposes the exact deployment readiness target" ("kind: Deployment" `isInfixOf` deploymentTemplate)
            assertBool "the chart consumes the exact planned image identity" (".Values.image.identity" `isInfixOf` deploymentTemplate)
            assertBool "web pod mounts the kind-node durable host path" ("path: /var/lib/hostbootstrap-demo-data/web" `isInfixOf` deploymentTemplate && "type: DirectoryOrCreate" `isInfixOf` deploymentTemplate && "mountPath: /var/lib/hostbootstrap-demo-data/web" `isInfixOf` deploymentTemplate)
            assertBool "web pod mounts the immutable activation and shared authority roots" (all (`isInfixOf` deploymentTemplate) ["/var/lib/hostbootstrap-demo-data/activation/revisions", "/run/hostbootstrap/activation/revisions", "/var/lib/hostbootstrap-demo-data/service-authority", "/run/hostbootstrap/authority"])
            assertBool "web pod receives the activation coordinates and measured pod UID" (all (`isInfixOf` deploymentTemplate) ["HOSTBOOTSTRAP_SERVICE_ACTIVATION", "HOSTBOOTSTRAP_ACTIVATION_KEY", "HOSTBOOTSTRAP_AUTHORITY_STORE", "HOSTBOOTSTRAP_SERVICE_DURABLE_ROOT", "HOSTBOOTSTRAP_POD_UID", "fieldPath: metadata.uid"])
            assertBool "web pod reads the controller's actual restart count" ("containerStatuses" `isInfixOf` deploymentTemplate && "restartCount" `isInfixOf` deploymentTemplate && not ("HOSTBOOTSTRAP_CONTAINER_RESTART_COUNT\n              value: \"0\"" `isInfixOf` deploymentTemplate))
            assertBool "the runtime identity reader has only pod-get authority" (all (`isInfixOf` runtimeRbac) ["kind: ServiceAccount", "resources: [\"pods\"]", "verbs: [\"get\"]"] && not ("list" `isInfixOf` runtimeRbac || "watch" `isInfixOf` runtimeRbac))
            assertBool "the service config is owned by the chart transaction" staticConfigMap
            assertBool "browser engines serialize against the single accelerator session" ("workers: 1" `isInfixOf` playwrightConfig)
            assertBool "nvkind template injects all GPUs into its worker" ("/var/run/nvidia-container-devices/all" `isInfixOf` nvkindTemplate)
            assertBool "nvkind GPU worker is selected by the device-plugin chart" ("nvidia.com/gpu.present: \"true\"" `isInfixOf` nvkindTemplate)
            assertBool "nvkind config has no host mappings" (not ("hostPort:" `isInfixOf` nvkindTemplate || "extraPortMappings:" `isInfixOf` nvkindTemplate))
            countLines "hostPath: /var/tmp/hostbootstrap-demo-data" hostKind @?= 1
            countLines "containerPath: /var/lib/hostbootstrap-demo-data" hostKind @?= 1
            countLines "hostPath: /var/tmp/hostbootstrap-demo-data" nvkindTemplate @?= 2
            countLines "containerPath: /var/lib/hostbootstrap-demo-data" nvkindTemplate @?= 2
            assertBool "host config has no host mappings" (not ("hostPort:" `isInfixOf` hostKind || "extraPortMappings:" `isInfixOf` hostKind))
            hostListenAddress @?= Just "127.0.0.1"
        , testCase "base image flavor follows the metal lane" $ do
            demoBaseImageFor (Substrate LinuxGpu Amd64)
                @?= "docker.io/tuee22/hostbootstrap:basecontainer-cuda-amd64"
            demoBaseImageFor (Substrate LinuxCpu Amd64)
                @?= "docker.io/tuee22/hostbootstrap:basecontainer-cpu-amd64"
            demoBaseImageFor (Substrate AppleSilicon Arm64)
                @?= "docker.io/tuee22/hostbootstrap:basecontainer-cpu-arm64"
            demoBaseImageFor (Substrate WindowsGpu Amd64)
                @?= "docker.io/tuee22/hostbootstrap:basecontainer-cpu-amd64"
        , testCase "a derived build always pulls, so a stale local base cannot be used" $ do
            let argv =
                    dockerBuildArgs
                        ( projectConfigForRole
                            "hostbootstrap-demo"
                            "hostbootstrap-demo"
                            "/srv"
                            "docker/Dockerfile"
                            demoDefaultResources
                            demoDefaultDeployConfig
                            demoDefaultMessage
                            Context.HostOrchestrator
                        )
                        "docker.io/tuee22/hostbootstrap:basecontainer-cpu-arm64"
            -- Without this a host that once built the rolling tag locally would
            -- build FROM that stale image and never notice (94w FF).
            assertBool "the build pulls its base" ("--pull" `elem` argv)
            assertBool
                "the base still reaches the Dockerfile as a build arg"
                ( "BASE_IMAGE=docker.io/tuee22/hostbootstrap:basecontainer-cpu-arm64"
                    `elem` argv
                )
        , testCase "the derived image receives the independently provisioned verification key" $ do
            let keyHex = replicate 64 'a'
                activationKeyHex = replicate 64 'b'
                argv =
                    dockerBuildArgsWithVerificationKey
                        ( projectConfigForRole
                            "hostbootstrap-demo"
                            "hostbootstrap-demo"
                            "/srv"
                            "docker/Dockerfile"
                            demoDefaultResources
                            demoDefaultDeployConfig
                            demoDefaultMessage
                            Context.HostOrchestrator
                        )
                        "docker.io/tuee22/hostbootstrap:basecontainer-cpu-amd64"
                        keyHex
                        activationKeyHex
            assertBool "the public key is a build argument" ("HANDOFF_VERIFICATION_KEY_HEX=" ++ keyHex `elem` argv)
            assertBool "the activation public key is a build argument" ("ACTIVATION_VERIFICATION_KEY_HEX=" ++ activationKeyHex `elem` argv)
            last argv @?= "."
        , testCase "a published digest pins the repository, not the tag text" $ do
            pinnedBaseReference
                "docker.io/tuee22/hostbootstrap:basecontainer-cpu-arm64"
                "sha256:abc123"
                @?= Right "docker.io/tuee22/hostbootstrap@sha256:abc123"
            -- A registry port is not a tag separator.
            pinnedBaseReference "localhost:5000/base:rolling" "sha256:def456"
                @?= Right "localhost:5000/base@sha256:def456"
            -- A reference with no tag is already a repository.
            pinnedBaseReference "docker.io/tuee22/hostbootstrap" "sha256:abc123"
                @?= Right "docker.io/tuee22/hostbootstrap@sha256:abc123"
        , testCase "a digest that is not a sha256 reference is refused, not concatenated" $
            case pinnedBaseReference "repo/base:tag" "not-a-digest" of
                Left reason ->
                    assertBool
                        ("the refusal names the digest: " ++ reason)
                        ("not-a-digest" `isInfixOf` reason)
                Right value ->
                    assertFailure ("a malformed digest produced " ++ show value)
        , testCase "the pull and inspect argv name the published tag" $ do
            basePullArgs "repo/base:tag" @?= ["pull", "repo/base:tag"]
            let inspectArgv = baseDigestArgs "repo/base:tag"
            assertBool "inspect targets the tag" ("repo/base:tag" `elem` inspectArgv)
            assertBool "inspect asks for repository digests" $
                any ("RepoDigests" `isInfixOf`) inspectArgv
        , testCase "project-container handoffs carry no plan-authored Docker arguments" $ do
            canonicalDemo <- canonicalizePath "."
            -- Both descents are read off the plan itself: the direct lane's is
            -- declared by its metal @context-init@ node, the VM-backed lane's by
            -- the in-VM @context-init@ node (§ W).
            vmPlans <- demoPlanOnHost (Substrate LinuxCpu Amd64)
            directPlan <- withDemoRoot (\root -> pure (expectPlan (demoChainFor (Substrate LinuxGpu Amd64) root hostCfg)))
            forM_ vmPlans $ \vmPlan -> case (frameDescent "host-orchestrator-0" directPlan, frameDescent "vm-orchestrator-1" vmPlan) of
                (Just directContext, Just ordinaryContext)
                    | [ViaContainer directLift] <- liftLayers directContext
                    , [ViaContainer ordinaryLift] <- liftLayers ordinaryContext -> do
                        let directArgs = clExtraArgs directLift
                            ordinaryArgs = clExtraArgs ordinaryLift
                            durableMount = Mount (T.pack (canonicalDemo </> ".data")) "/workspace/demo/.data" False
                            guestDurableMount = Mount "/var/tmp/hostbootstrap-demo-data" "/workspace/demo/.data" False
                        directArgs @?= []
                        ordinaryArgs @?= []
                        assertBool "direct handoff carries the canonical host durable root" (durableMount `elem` clMounts directLift)
                        assertBool "VM-backed handoff carries the provider-shared durable root" (guestDurableMount `elem` clMounts ordinaryLift)
                other -> assertBool ("unexpected frame contexts: " ++ show other) False
        , testCase "Linux GPU assertions stay local instead of entering Incus" $
            demoTestFrameContext (Substrate LinuxGpu Amd64) @?= localContext
        , testCase "direct-cluster safety checks every planned node and fails closed" $ do
            let nodes = ["demo-control-plane", "demo-worker"]
            directClusterPresence nodes (Right (ExitSuccess, "demo-worker\n", "")) @?= Right True
            directClusterPresence nodes (Right (ExitSuccess, "unrelated\n", "")) @?= Right False
            assertBool "Docker probe errors must refuse the run" $
                case directClusterPresence nodes (Right (ExitFailure 1, "", "daemon unavailable")) of
                    Left _ -> True
                    Right _ -> False
        , testCase "Direct cluster readiness retries only same-identity startup latency" $ do
            clusterReadinessProbeResult
                (ClusterReadinessResultReady 1 "managed-id")
                (Right ())
                @?= ProbeReady ()
            clusterReadinessProbeResult
                (ClusterReadinessResultNotReady "managed-id")
                (Left (Failure (FailureDetail "settle" "not ready" ReprobeBeforeRetry)) :: Either ReconcileError ())
                @?= NotReady "managed cluster identity is not ready: managed-id"
            clusterReadinessProbeResult
                (ClusterReadinessResultNotReady "replacement-id")
                (Left (Conflict (ConflictDetail "cluster" "managed-id" "replacement-id" "remove the replacement")) :: Either ReconcileError ())
                @?= ProbeConflicted (ProbeConflict "managed-id" "replacement-id" "remove the replacement")
            clusterReadinessProbeResult
                (ClusterReadinessResultProbeFailed "kubectl did not answer")
                (Left (Failure (FailureDetail "probe" "kubectl did not answer" ReprobeBeforeRetry)) :: Either ReconcileError ())
                @?= Unavailable "kubectl did not answer"
        , testCase "Direct NVIDIA allocation retries only a successful zero-capacity observation" $ do
            nvidiaAllocatableProbeResult (Right (ExitSuccess, "1\n", "")) @?= ProbeReady ()
            nvidiaAllocatableProbeResult (Right (ExitSuccess, "0\n", ""))
                @?= NotReady "nvidia.com/gpu is not yet allocatable"
            nvidiaAllocatableProbeResult (Right (ExitFailure 1, "", "API unavailable"))
                @?= Unavailable "kubectl exited 1: API unavailable"
            nvidiaAllocatableProbeResult (Left "kubectl missing") @?= Unavailable "kubectl missing"
        , testCase "assertions retain the exact canonical durable profile on Direct, Lima, and Incus" $
            withCommandsTempDirectory $ \root -> do
                let projectDirectory = root </> "demo project"
                createDirectory projectDirectory
                canonicalRoot <- canonicalizePath projectDirectory
                forM_
                    [Substrate LinuxGpu Amd64, Substrate LinuxCpu Amd64, Substrate AppleSilicon Arm64]
                    ( \sub -> do
                        demoAssertionDurableRoot sub Production canonicalRoot
                            @?= Right (canonicalRoot </> ".data")
                        demoAssertionDurableRoot sub (fixtureHarnessProfile "run-123") canonicalRoot
                            @?= Right (canonicalRoot </> ".test_data" </> "run-123")
                        demoAssertionDurableRoot sub (fixtureHarnessProfile "run-456") canonicalRoot
                            @?= Right (canonicalRoot </> ".test_data" </> "run-456")
                    )
        , testCase "assertions project the exact Windows durable profile into WSL2" $
            forM_ [Substrate WindowsCpu Amd64, Substrate WindowsGpu Amd64] $ \sub -> do
                demoAssertionDurableRoot sub Production "D:\\repo\\demo project"
                    @?= Right "/mnt/d/repo/demo project/.data"
                demoAssertionDurableRoot sub (fixtureHarnessProfile "run-123") "C:\\Users\\Matt\\demo project"
                    @?= Right "/mnt/c/Users/Matt/demo project/.test_data/run-123"
                demoAssertionDurableRoot sub (fixtureHarnessProfile "run-456") "C:/Users/Matt/demo project"
                    @?= Right "/mnt/c/Users/Matt/demo project/.test_data/run-456"
        , testCase "Direct durable bind selects one exact Docker-visible source for the run profile" $ do
            directContainerCandidates
                (Right (ExitSuccess, "0123456789ab\nabcdef012345\n", ""))
                @?= Right ["0123456789ab", "abcdef012345"]
            assertBool "a malformed Docker-owned candidate identity was accepted" $
                isLeft (directContainerCandidates (Right (ExitSuccess, "metal-hostname\n", "")))
            assertBool "an empty current-container listing was accepted" $
                isLeft (directContainerCandidates (Right (ExitSuccess, "", "")))
            directDurableMountSource
                (fixtureHarnessProfile "run-123")
                "/workspace/demo/.test_data/run-123"
                (Right (ExitSuccess, "/srv/demo/.test_data/run-123\n", ""))
                @?= Right "/srv/demo/.test_data/run-123"
            assertBool "an absent exact destination was accepted" $
                isLeft
                    ( directDurableMountSource
                        (fixtureHarnessProfile "run-123")
                        "/workspace/demo/.test_data/run-123"
                        (Right (ExitSuccess, "", ""))
                    )
            assertBool "a duplicate exact destination was accepted" $
                isLeft
                    ( directDurableMountSource
                        (fixtureHarnessProfile "run-123")
                        "/workspace/demo/.test_data/run-123"
                        (Right (ExitSuccess, "/srv/one/.test_data/run-123\n/srv/two/.test_data/run-123\n", ""))
                    )
            assertBool "a cross-profile source was accepted" $
                isLeft
                    ( directDurableMountSource
                        (fixtureHarnessProfile "run-123")
                        "/workspace/demo/.test_data/run-123"
                        (Right (ExitSuccess, "/srv/demo/.test_data/run-456\n", ""))
                    )
            assertBool "a failed Docker inspection was accepted" $
                isLeft
                    ( directDurableMountSource
                        Production
                        "/workspace/demo/.data"
                        (Right (ExitFailure 1, "", "daemon unavailable"))
                    )
        , testCase "direct teardown re-enters retained ownership through the exact durable bind" $ do
            let productionArgs = directClusterReleaseArgs "/srv/demo/.data" "/workspace/demo/.data" Production
                harnessArgs = directClusterReleaseArgs "/srv/demo/.test_data/run-123" "/workspace/demo/.test_data/run-123" (fixtureHarnessProfile "run-123")
            assertBool "teardown mounts the Docker socket" ("/var/run/docker.sock:/var/run/docker.sock" `elem` productionArgs)
            assertBool "production teardown mounts only its exact durable profile" ("/srv/demo/.data:/workspace/demo/.data" `elem` productionArgs)
            assertBool "Harness teardown mounts only its exact durable profile" ("/srv/demo/.test_data/run-123:/workspace/demo/.test_data/run-123" `elem` harnessArgs)
            assertBool "production teardown enters the closed retained-release route" $
                ["--hostbootstrap-direct-cluster-release-v1", "production"] `isSuffixOf` productionArgs
            assertBool "Harness teardown enters the exact run-scoped retained-release route" $
                ["--hostbootstrap-direct-cluster-release-v1", "harness:run-123"] `isSuffixOf` harnessArgs
            assertBool "teardown does not bypass retained ownership with raw kind" ("/usr/local/bin/kind" `notElem` harnessArgs)
        , testCase "direct Harness cleanup restores only non-symlink descendants through an argument vector" $ do
            let args = directHarnessDataRootPermissionArgs "/tmp/exact-run-root"
            assertBool "permission restoration starts at only the exact child-visible run root" (["/tmp/exact-run-root", "-mindepth", "1"] `isPrefixOf` args)
            assertBool "permission restoration does not ask Docker to reinterpret the child path" ("hostbootstrap-demo:local" `notElem` args)
            assertBool "permission restoration skips symlinks" (["-mindepth", "1", "!", "-type", "l", "-exec", "chmod", "a+rwX", "--", "{}", "+"] `isSuffixOf` args)
        , testCase "the direct Docker build context is the repository root" $
            -- Build the expectation with the same separator the input uses:
            -- 'repoRootOfProjectRoot' is 'takeDirectory', so on Windows both
            -- sides are backslash-joined and a hardcoded POSIX literal would
            -- assert the platform rather than the parent-of-project-root rule.
            repoRootOfProjectRoot ("/workspace" </> "hostbootstrap" </> "demo")
                @?= ("/workspace" </> "hostbootstrap")
        , testCase "accelerator daemon manifest requests a GPU only in the CUDA lane" $ do
            let cpuManifest = acceleratorDaemonManifest False "daemon-3" "activation-7" "config" 8081
                gpuManifest = acceleratorDaemonManifest True "daemon-3" "activation-7" "config" 8081
                customPortManifest = acceleratorDaemonManifest False "daemon-3" "activation-7" "config" 9091
            assertBool "CPU pod has no GPU request" (not ("nvidia.com/gpu" `isInfixOf` cpuManifest))
            assertBool "GPU pod requests one GPU" ("nvidia.com/gpu: 1" `isInfixOf` gpuManifest)
            assertBool "GPU pod selects nvkind's NVIDIA runtime" ("runtimeClassName: nvidia" `isInfixOf` gpuManifest)
            assertBool "CPU pod stays on the default runtime" (not ("runtimeClassName:" `isInfixOf` cpuManifest))
            assertBool "daemon dials the stable Helm ClusterIP service" ("hostbootstrap-demo-accelerator:8081" `isInfixOf` gpuManifest)
            assertBool "daemon dials a configured accelerator port" ("hostbootstrap-demo-accelerator:9091" `isInfixOf` customPortManifest)
            assertBool "daemon config changes roll its subPath-mounted pod" ("hostbootstrap.io/config-hash" `isInfixOf` gpuManifest)
            assertBool "daemon rollout cannot overlap reconnecting peers" ("type: Recreate" `isInfixOf` gpuManifest)
            assertBool "daemon rollout waits for its connection readiness marker" ("HOSTBOOTSTRAP_ACCELERATOR_READY_FILE" `isInfixOf` gpuManifest && "readinessProbe:" `isInfixOf` gpuManifest)
            assertBool "daemon adopts its exact activation revision" ("/run/hostbootstrap/activation/revisions/activation-7" `isInfixOf` gpuManifest)
            assertBool "daemon mounts the activation and authority roots" ("/var/lib/hostbootstrap-demo-data/activation/revisions" `isInfixOf` gpuManifest && "/var/lib/hostbootstrap-demo-data/service-authority" `isInfixOf` gpuManifest)
            assertBool "daemon measures its Kubernetes restart-qualified instance under the stable chart RBAC identity" ("HOSTBOOTSTRAP_POD_UID" `isInfixOf` gpuManifest && "HOSTBOOTSTRAP_CONTAINER_RESTART_COUNT" `isInfixOf` gpuManifest && "serviceAccountName: hostbootstrap-demo-runtime" `isInfixOf` gpuManifest)
        , testCase "accelerator topology rejects process-local HA routing" $ do
            validateAcceleratorReplicaCount 1 @?= Right ()
            forM_ [(0, "haReplicas=0"), (2, "haReplicas=2")] $ \(count, fragment) ->
                case validateAcceleratorReplicaCount count of
                    Left refusal -> assertBool ("the refusal omits " ++ fragment ++ ": " ++ refusal) (fragment `isInfixOf` refusal)
                    Right () -> assertFailure ("replica count " ++ show count ++ " was accepted")
        , testCase "linux-cpu runs the accelerator daemon as an in-cluster pod (no host hook)" $ do
            admitted <- demoPlanOnHost (Substrate LinuxCpu Amd64)
            forM_ admitted $ \plan -> do
                let steps = NonEmpty.toList (stepPlanSteps plan)
                map frameId (NonEmpty.toList (chainFrames plan)) @?= ["host-orchestrator-0", "vm-orchestrator-1", "vm-project-container-2"]
                -- Incus does not forward the guest NodePort to the host, so the Linux CPU
                -- accelerator daemon is an in-cluster pod (dialing the web ClusterIP), NOT a
                -- host-resident post-handoff process as on Apple/Windows.
                map stepLabel (postHandoffStepsForFrame "host-orchestrator-0" plan) @?= []
                stepKindName (stepKind (last steps)) @?= "deploy-accelerator-daemon"
                case stepServiceActivationDeclarations (last steps) of
                    [(activationFrame, "accelerator", ["network-listen", "process"])] ->
                        assertBool "the in-cluster activation frame is empty" (not (T.null activationFrame))
                    declarations -> assertFailure ("unexpected in-cluster activation declarations: " ++ show declarations)
        , testCase "apple/windows keep the host-resident accelerator daemon post-handoff hook" $ do
            admitted <- withDemoRoot (\root -> admitPlanOnHost (Substrate AppleSilicon Arm64) (demoChainFor (Substrate AppleSilicon Arm64) root hostCfg))
            forM_ admitted $ \plan -> do
                let hostSteps = postHandoffStepsForFrame "host-orchestrator-0" plan
                map stepLabel hostSteps
                    @?= ["start the host-resident accelerator daemon after ingress is reachable"]
                case concatMap stepServiceActivationDeclarations hostSteps of
                    [(activationFrame, "accelerator", ["network-listen", "process"])] ->
                        assertBool "the host activation frame is empty" (not (T.null activationFrame))
                    declarations -> assertFailure ("unexpected host activation declarations: " ++ show declarations)
            hostAcceleratorSubstrate (Substrate AppleSilicon Arm64) @?= True
            hostAcceleratorSubstrate (Substrate WindowsGpu Amd64) @?= True
        , testCase "windows-cpu has no accelerator worker or host-daemon hook" $ do
            plan <- withDemoRoot (\root -> pure (expectPlan (demoChainFor (Substrate WindowsCpu Amd64) root hostCfg)))
            map stepLabel (postHandoffStepsForFrame "host-orchestrator-0" plan) @?= []
            concatMap stepServiceActivationDeclarations (NonEmpty.toList (stepPlanSteps plan)) @?= []
            hostAcceleratorSubstrate (Substrate WindowsCpu Amd64) @?= False
        , -- The POSIX daemon's invocation *shape* is not asserted here. It is
          -- not this module's to assert: the shape is sealed in
          -- @HostBootstrap.Detached@ and proved behaviourally by the core
          -- suite's @DetachedSpec@ plus its compile-fail fixtures (§ HH). The
          -- assertion this replaced read the current value of an unsealed
          -- @CreateProcess@ field, so it certified the disposition that closed
          -- the daemon's descriptors. What remains here is what the *call site*
          -- owns: the operands it supplies to the boundary.
          testCase "the host daemon launch supplies only absolute operands" $ do
            let daemonEnv = [("HOSTBOOTSTRAP_ACCELERATOR_WS_URL", "ws://127.0.0.1:30081")]
                buildLaunch exe workDir sink =
                    hostAcceleratorDaemonLaunch exe hostAcceleratorDaemonArgs daemonEnv workDir sink
                absExe = if os == "mingw32" then "C:\\repo\\.build\\accelerator-daemon\\hostbootstrap-demo.exe" else "/repo/.build/accelerator-daemon/hostbootstrap-demo"
                absDir = if os == "mingw32" then "C:\\repo\\.build\\accelerator-daemon" else "/repo/.build/accelerator-daemon"
                absSink = absDir </> "hostbootstrap-demo.accelerator.output"
            hostAcceleratorDaemonArgs @?= ["service", "run"]
            case buildLaunch absExe absDir absSink of
                Left err -> assertFailure ("an absolute launch was refused: " ++ err)
                Right launch -> do
                    absExePath (detachedLaunchExecutable launch) @?= absExe
                    detachedLaunchArguments launch @?= hostAcceleratorDaemonArgs
            assertBool
                "a bare daemon command name was accepted"
                (isLeft (buildLaunch "hostbootstrap-demo" absDir absSink))
            assertBool
                "a relative working directory was accepted"
                (isLeft (buildLaunch absExe "accelerator-daemon" absSink))
            assertBool
                "a relative output sink was accepted"
                (isLeft (buildLaunch absExe absDir "accelerator.output"))
        , testCase "a failed host daemon startup quotes the child's own output" $ do
            assertBool
                "an empty retention produced a banner"
                (null (renderRetainedDaemonOutput (T.pack "   \n")))
            let quoted = renderRetainedDaemonOutput (T.pack "metal: no usable device\n")
            assertBool
                ("the daemon's cause was dropped: " ++ quoted)
                ("metal: no usable device" `isInfixOf` quoted)
        , testCase "the Windows host daemon launches hidden and tracks its pid" $ do
            let daemonEnv = [("HOSTBOOTSTRAP_ACCELERATOR_WS_URL", "ws://127.0.0.1:30081")]
                windowsScript =
                    hostAcceleratorDaemonPowerShellScript
                        "C:\\demo's\\hostbootstrap-demo"
                        "C:\\demo's\\hostbootstrap-demo.accelerator.pid"
                        daemonEnv
            assertBool "Windows launches into an independent hidden process" ("Start-Process" `isInfixOf` windowsScript && "-WindowStyle Hidden" `isInfixOf` windowsScript)
            assertBool "Windows persists the PID before reporting launch success" ("WriteAllText" `isInfixOf` windowsScript && "[Console]::WriteLine($p.Id)" `isInfixOf` windowsScript)
            assertBool "Windows launch failure force-stops an otherwise untracked child" ("Stop-Process -Id $p.Id -Force" `isInfixOf` windowsScript)
            assertBool "PowerShell literals escape apostrophes" ("'C:\\demo''s\\hostbootstrap-demo'" `isInfixOf` windowsScript)
        , testCase "host accelerator identity resolves relative source roots absolutely" $ do
            let relativeCfg =
                    projectConfigForRole
                        "hostbootstrap-demo"
                        "hostbootstrap-demo"
                        "."
                        demoDefaultDockerfile
                        demoDefaultResources
                        demoDefaultDeployConfig
                        demoDefaultMessage
                        HostOrchestrator
            daemonExe <- absoluteHostAcceleratorDaemonExePath (context relativeCfg)
            assertBool "daemon identity path is absolute" (isAbsolute daemonExe)
            assertBool "Windows copied daemons retain the executable extension" (os /= "mingw32" || ".exe" `isSuffixOf` daemonExe)
        , testCase "host accelerator lifecycle requires matching pid and owner witnesses" $ do
            hostDaemonLifecycleStateConsistent False False @?= True
            hostDaemonLifecycleStateConsistent True True @?= True
            hostDaemonLifecycleStateConsistent True False @?= False
            hostDaemonLifecycleStateConsistent False True @?= False
        , testCase "host teardown accepts never-used stores without creating them" $
            withCommandsTempDirectory $ \root -> do
                verifyHarnessHostArtifacts root (Just root)
                doesDirectoryExist (root </> ".build") >>= (@?= False)
                doesDirectoryExist (root </> ".hostbootstrap") >>= (@?= False)
        , testCase "host teardown refuses a retained PID without an ownership store" $
            withCommandsTempDirectory $ \root -> do
                let daemonDirectory = root </> ".build" </> "accelerator-daemon"
                createDirectoryIfMissing True daemonDirectory
                writeFile (daemonDirectory </> "hostbootstrap-demo.accelerator.pid") "1234\n"
                assertHostTeardownRefused "PID remains" root Nothing
        , testCase "host teardown refuses the current daemon owner without obsolete claims or PID" $
            withCommandsTempDirectory $ \root -> do
                (store, key) <- openTeardownDaemonStore root
                claimed <- withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session key ExpectAbsent "hostbootstrap-demo/accelerator-daemon\n"
                _ <- either (assertFailure . show) pure claimed
                let daemonDirectory = root </> ".build" </> "accelerator-daemon"
                doesFileExist (daemonDirectory </> "hostbootstrap-demo.accelerator.pid") >>= (@?= False)
                doesDirectoryExist (daemonDirectory </> "hostbootstrap-demo.accelerator.owner") >>= (@?= False)
                doesDirectoryExist (daemonDirectory </> "hostbootstrap-demo.accelerator.operation") >>= (@?= False)
                assertHostTeardownRefusedAs ["ownership remains"] root Nothing
        , testCase "host teardown refuses a held daemon lifecycle entry and accepts its release" $
            withCommandsTempDirectory $ \root -> do
                (store, _) <- openTeardownDaemonStore root
                held <- withProtectedEntry store $ \_ -> do
                    -- The holder is this very thread, so the entry is not re-entrant.
                    assertHostTeardownRefused "cannot inspect host accelerator daemon" root Nothing
                    -- Another thread meets a held entry as a live lifecycle operation.
                    outcome <- newEmptyMVar
                    _ <- forkIO (try (assertHostTeardownRefused "lifecycle operation remains active" root Nothing) >>= putMVar outcome)
                    seen <- timeout 10000000 (takeMVar outcome)
                    maybe (assertFailure "the cross-thread teardown check did not finish") (either (\failure -> assertFailure (show (failure :: SomeException))) pure) seen
                    pure (Right ())
                either (assertFailure . show) pure held
                verifyHarnessHostArtifacts root Nothing
        , testCase "host teardown accepts a released daemon owner in the retained store" $
            withCommandsTempDirectory $ \root -> do
                (store, key) <- openTeardownDaemonStore root
                released <- withProtectedEntry store $ \session -> do
                    claimed <- compareAndSwapProtectedRecord session key ExpectAbsent "hostbootstrap-demo/accelerator-daemon\n"
                    case claimed of
                        Left failure -> pure (Left failure)
                        Right version -> compareAndDeleteProtectedRecord session key (ExpectVersion version)
                either (assertFailure . show) pure released
                verifyHarnessHostArtifacts root Nothing
        , testCase "host teardown refuses the current wall receipt and accepts its release" $
            withCommandsTempDirectory $ \root -> do
                (store, key) <- openTeardownWallStore root
                claimed <- withProtectedEntry store $ \session ->
                    compareAndSwapProtectedRecord session key ExpectAbsent "retained-wall-receipt"
                version <- either (assertFailure . show) pure claimed
                doesFileExist (root </> ".hostbootstrap" </> "global-wall.record") >>= (@?= False)
                assertHostTeardownRefusedAs ["global WSL2 wall ownership remains"] root (Just root)
                removed <- withProtectedEntry store $ \session ->
                    compareAndDeleteProtectedRecord session key (ExpectVersion version)
                either (assertFailure . show) pure removed
                verifyHarnessHostArtifacts root (Just root)
        , testCase "host teardown refuses a held wall entry even without an active receipt" $
            withCommandsTempDirectory $ \root -> do
                (store, _) <- openTeardownWallStore root
                held <- withProtectedEntry store $ \_ -> do
                    assertHostTeardownRefused "cannot inspect global WSL2 wall" root (Just root)
                    pure (Right ())
                either (assertFailure . show) pure held
                verifyHarnessHostArtifacts root (Just root)
        , testCase "host teardown does not mistake failed store opens for absent ownership" $
            withCommandsTempDirectory $ \root -> do
                let daemonDirectory = root </> ".build" </> "accelerator-daemon"
                    wallDirectory = root </> ".hostbootstrap"
                createDirectoryIfMissing True daemonDirectory
                writeFile (daemonDirectory </> ".claims") "not a store directory"
                assertHostTeardownRefused "cannot inspect" root Nothing
                removeFile (daemonDirectory </> ".claims")
                createDirectory wallDirectory
                writeFile (wallDirectory </> "global-wall") "not a store directory"
                assertHostTeardownRefused "cannot inspect the global WSL2 wall" root (Just root)
        , testCase "host accelerator pid read releases the file before teardown removal" $ do
            tmp <- getTemporaryDirectory
            (pidPath, handle) <- openTempFile tmp "hostbootstrap-accelerator.pid"
            hPutStr handle "1234\n"
            hClose handle
            readHostAcceleratorDaemonPid pidPath >>= (@?= "1234")
            removeFile pidPath
            doesFileExist pidPath >>= (@?= False)
        , testCase "host accelerator pid parser rejects numeric prefixes" $ do
            tmp <- getTemporaryDirectory
            (pidPath, handle) <- openTempFile tmp "hostbootstrap-accelerator-invalid.pid"
            hPutStr handle "1234junk\n"
            hClose handle
            parsed <- try (readHostAcceleratorDaemonPid pidPath `finally` removeFile pidPath) :: IO (Either IOException String)
            case parsed of
                Left failure -> assertBool ("the refusal does not name the invalid pid file: " ++ show failure) ("invalid pid file" `isInfixOf` show failure)
                Right pid -> assertFailure ("an invalid pid was truncated into another process id: " ++ pid)
        , testCase "host daemon teardown requires executable identity before a forced stop" $ do
            let exe = "C:\\repo\\.build\\accelerator-daemon\\hostbootstrap-demo"
                validWindows = map toUpperAscii exe ++ "\r\n\"" ++ map toUpperAscii exe ++ "\" service run\r\n"
                validCimWindows = exe ++ "\r\n\"" ++ exe ++ "\" \"service\" \"run\"\r\n"
            hostDaemonIdentityMatches True exe (Right (ExitSuccess, validWindows, "")) @?= True
            hostDaemonIdentityMatches True exe (Right (ExitSuccess, validCimWindows, "")) @?= True
            hostDaemonIdentityMatches True exe (Right (ExitSuccess, exe ++ "\r\n\"" ++ exe ++ "\" project up\r\n", "")) @?= False
            hostDaemonIdentityMatches True exe (Right (ExitSuccess, "C:\\Windows\\System32\\notepad.exe\r\nnotepad.exe\r\n", "")) @?= False
            hostDaemonIdentityMatches False "/repo/daemon" (Right (ExitSuccess, "/repo/daemon service run\n", "")) @?= True
            hostDaemonIdentityMatches False "/repo/daemon" (Right (ExitSuccess, "/repo/daemon project up\n", "")) @?= False
            hostDaemonIdentityMatches False "/repo/daemon" (Right (ExitSuccess, "/repo/daemon-old service run\n", "")) @?= False
        , testCase "web bridge maps Haskell Float into the PureScript numeric primitive" $
            withCommandsTempDirectory $ \dir -> do
                writeBridge dir
                generated <- readFile (dir </> "HostBootstrapDemo" </> "Web" </> "Api.purs")
                assertBool "Float fields use PureScript Number" ("result :: Number" `isInfixOf` generated)
                assertBool "the generated module has no Haskell-only GHC.Types import" (not ("GHC.Types" `isInfixOf` generated))
        , testCase "demo registers web and accelerator service variants" $
            serviceVariantNames demoServices @?= ["web", "accelerator"]
        , testCase "demo registers separately named Production and Harness full-config artifacts" $
            map artifactName demoArtifacts
                @?= ["demoWeb", "demoWebApp", "demoProjectProduction", "demoProjectHarness"]
        , testCase "full and role codecs retain one jointly finalized specification digest" $ do
            let (digest, schemas) =
                    withProductionProjectCodec @ProjectConfig @() $ \baseCodec ->
                        withFinalizedServiceRegistry
                            baseCodec
                            demoServices
                            (\codec registry -> (projectCodecSpecDigest codec, serviceRoleSchemaFamilies registry))
            assertBool "finalized digest is populated" (not (T.null digest))
            assertBool "Production family is named" ("service schema family Production:" `T.isInfixOf` schemas)
            assertBool "only the registry's own family is rendered" (not ("service schema family Harness:" `T.isInfixOf` schemas))
            assertBool "Web role fields are reflected" ("servedMessage" `T.isInfixOf` schemas && "webParameters" `T.isInfixOf` schemas)
            assertBool "Accelerator role fields are reflected" ("acceleratorParameters" `T.isInfixOf` schemas)
            -- The source root the accelerator handler needs is a field of its own
            -- role wire, because a handler receives only its role's bundle and
            -- never a framework view (§ AA).
            assertBool
                "the accelerator's own source root is a role field"
                ("acceleratorSourceRoot" `T.isInfixOf` schemas)
            assertBool
                "the web role does not carry it"
                (not ("acceleratorSourceRoot" `T.isInfixOf` webFamilyOnly schemas))
        , testCase "selected role wires contain only framework validation and that role's fields" $ do
            let webCfg =
                    projectConfigForRole
                        "hostbootstrap-demo"
                        "hostbootstrap-demo"
                        "/srv"
                        "docker/Dockerfile"
                        demoDefaultResources
                        demoDefaultDeployConfig
                        demoDefaultMessage
                        Context.ClusterService
                acceleratorCfg =
                    projectConfigForRole
                        "hostbootstrap-demo"
                        "hostbootstrap-demo"
                        "/srv"
                        "docker/Dockerfile"
                        demoDefaultResources
                        demoDefaultDeployConfig
                        demoDefaultMessage
                        Context.Daemon
                selectedWire cfg =
                    withProductionProjectCodec @ProjectConfig @() $ \baseCodec ->
                        withFinalizedServiceRegistry
                            baseCodec
                            demoServices
                            ( \_ registry ->
                                withSelectedServiceProgram
                                    "verified-config-digest"
                                    (inspectLocalContext (context cfg))
                                    cfg
                                    registry
                                    ( \identity codec request _ _ _ _ ->
                                        ( serviceIdText identity
                                        , requestVerifiedDigest request
                                        , renderValidatedServiceRequest codec request
                                        )
                                    )
                            )
            (webIdentity, webDigest, webWire) <- either (fail . show) pure (selectedWire webCfg)
            webIdentity @?= "web"
            webDigest @?= "verified-config-digest"
            assertBool "web wire retains its fields" ("servedMessage" `T.isInfixOf` webWire && "webParameters" `T.isInfixOf` webWire)
            assertBool "web wire excludes accelerator fields" (not ("acceleratorParameters" `T.isInfixOf` webWire))
            assertBool "web wire excludes plan-only fields" (all (not . (`T.isInfixOf` webWire)) ["dockerfile", "resources", "deploy"])
            (acceleratorIdentity, _, acceleratorWire) <- either (fail . show) pure (selectedWire acceleratorCfg)
            acceleratorIdentity @?= "accelerator"
            assertBool "accelerator wire retains only its service fields" ("acceleratorParameters" `T.isInfixOf` acceleratorWire)
            assertBool "accelerator wire excludes web fields" (all (not . (`T.isInfixOf` acceleratorWire)) ["servedMessage", "webParameters"])
        , testCase "each role declares its own effect row, not the union of both" $ do
            let webCfg =
                    projectConfigForRole
                        "hostbootstrap-demo"
                        "hostbootstrap-demo"
                        "/srv"
                        "docker/Dockerfile"
                        demoDefaultResources
                        demoDefaultDeployConfig
                        demoDefaultMessage
                        Context.ClusterService
                acceleratorCfg =
                    projectConfigForRole
                        "hostbootstrap-demo"
                        "hostbootstrap-demo"
                        "/srv"
                        "docker/Dockerfile"
                        demoDefaultResources
                        demoDefaultDeployConfig
                        demoDefaultMessage
                        Context.Daemon
                declaredFor cfg =
                    withProductionProjectCodec @ProjectConfig @() $ \baseCodec ->
                        withFinalizedServiceRegistry
                            baseCodec
                            demoServices
                            ( \_ registry ->
                                withSelectedServiceProgram
                                    "verified-config-digest"
                                    (inspectLocalContext (context cfg))
                                    cfg
                                    registry
                                    (\_ _ _ declared _ _ _ -> declaredEffectList declared)
                            )
            webDeclared <- either (fail . show) pure (declaredFor webCfg)
            acceleratorDeclared <- either (fail . show) pure (declaredFor acceleratorCfg)
            -- The web role reaches the durable root; the accelerator does not.
            webDeclared @?= [NetworkListen, DurableStore]
            -- The accelerator runs a worker process; the web role does not.
            acceleratorDeclared @?= [NetworkListen, ProcessSpawn]
            -- Neither is the union: least authority is a property of the
            -- declaration, so a widening shows up as a diff here.
            assertBool
                "the web role does not declare process spawn"
                (ProcessSpawn `notElem` webDeclared)
            assertBool
                "the accelerator does not declare durable store"
                (DurableStore `notElem` acceleratorDeclared)
        , testCase "common envelope agrees across full and role wires and rejects changed tags" $ do
            let webCfg =
                    projectConfigForRole
                        "hostbootstrap-demo"
                        "hostbootstrap-demo"
                        "/srv"
                        "docker/Dockerfile"
                        demoDefaultResources
                        demoDefaultDeployConfig
                        demoDefaultMessage
                        Context.ClusterService
            withProductionProjectCodec @ProjectConfig @() $ \baseCodec ->
                withFinalizedServiceRegistry
                    baseCodec
                    demoServices
                    ( \codec registry -> do
                        let fullValidation =
                                inspectFullConfig
                                    (frameworkEnvelopeCodec codec)
                                    webCfg
                        frameworkWireKind fullValidation @?= FullProjectWire
                        frameworkScopeKind fullValidation @?= ProductionScope
                        withSelectedServiceProgram
                            "verified-config-digest"
                            (inspectLocalContext (context webCfg))
                            webCfg
                            registry
                            ( \_ roleCodec request _ _ _ _ -> do
                                let roleValidation = requestFrameworkValidation request
                                    rendered = renderValidatedServiceRequest roleCodec request
                                frameworkWireKind roleValidation @?= ServiceRoleWire
                                frameworkScopeKind roleValidation @?= ProductionScope
                                frameworkLocalContext roleValidation
                                    @?= frameworkLocalContext fullValidation
                                frameworkSpecDigest roleValidation
                                    @?= roleCodecSpecDigest roleCodec
                                frameworkSpecDigest fullValidation
                                    @?= roleCodecSpecDigest roleCodec
                                fullValidation @?= roleValidation{frameworkWireKind = FullProjectWire}
                                accepted <- decodeRoleWire roleCodec Dhall.defaultInputSettings rendered
                                role <- either (assertFailure . ("matching role wire was rejected: " ++)) pure accepted
                                roleFrameworkValidation role @?= roleValidation
                                let changedDigest =
                                        renderRoleWire roleCodec $
                                            role
                                                { roleFrameworkValidation =
                                                    roleValidation{frameworkSpecDigest = "ffffffffffffffff"}
                                                }
                                    changedScope =
                                        renderRoleWire roleCodec $
                                            role
                                                { roleFrameworkValidation =
                                                    roleValidation{frameworkScopeKind = HarnessScope}
                                                }
                                    fullWire =
                                        renderRoleWire roleCodec $
                                            role{roleFrameworkValidation = fullValidation}
                                assertBool "the digest mutation did not change the wire" (changedDigest /= rendered)
                                assertBool "the scope mutation did not change the wire" (changedScope /= rendered)
                                assertBool "the full-project validation did not change the wire" (fullWire /= rendered)
                                rejectedDigest <- decodeRoleWire roleCodec Dhall.defaultInputSettings changedDigest
                                fmap (const ()) rejectedDigest
                                    @?= Left "role wire specification digest disagrees with its selected codec"
                                rejectedScope <- decodeRoleWire roleCodec Dhall.defaultInputSettings changedScope
                                fmap (const ()) rejectedScope
                                    @?= Left "role wire scope kind disagrees with its selected codec"
                                rejectedKind <- decodeRoleWire roleCodec Dhall.defaultInputSettings fullWire
                                fmap (const ()) rejectedKind
                                    @?= Left "role wire declares a non-service wire kind"
                            )
                            & either (assertFailure . show) id
                    )
        , testCase "the Direct derived build uses only the authenticated BuildKit channel" $ do
            commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
            dockerfileSource <- readFile "docker/Dockerfile"
            dockerIgnoreSource <- readFile "../.dockerignore"
            coreCommandSource <- readFile "../core/hostbootstrap-core/src/HostBootstrap/Command.hs"
            let coordinatorTail = fromMaybe "" (declarationSlice "runAuthenticatedDirectImageBuild" commandsSource)
                coordinator = maybe coordinatorTail (`take` coordinatorTail) (substringOffset "copyBuildTree ::" coordinatorTail)
                coordinatorStages =
                    [ "copyStyleContract repoRoot staged"
                    , "installedBuildSigningKey"
                    , "measureBinaryDigest executable"
                    , "measureSourceDigest (staged </> \"demo\")"
                    , "BuildBinding"
                    , "signBuildGrant coordinator binding"
                    , "renderBuildChannel channel"
                    , "--secret"
                    ]
                dockerStages =
                    [ "COPY demo /workspace/demo"
                    , "COPY fourmolu.yaml /workspace/fourmolu.yaml"
                    , "COPY .hlint.yaml /workspace/.hlint.yaml"
                    , "COPY --from=hostbootstrap-builder hostbootstrap-demo /usr/local/libexec/hostbootstrap-demo"
                    , "id=hostbootstrap-build-channel,required=true"
                    , "/usr/local/libexec/hostbootstrap-demo check-code"
                    , "cabal build -j1 --enable-tests --enable-benchmarks all --ghc-options=-Werror"
                    , "test -s \"${built_binary}\""
                    , "esbuild --bundle --minify"
                    , "dd if=/usr/local/libexec/hostbootstrap-demo of=/usr/local/bin/hostbootstrap-demo bs=4M status=none"
                    , "dd if=/usr/local/libexec/hostbootstrap-demo.dhall of=/usr/local/bin/hostbootstrap-demo.dhall status=none"
                    , "dd if=/usr/local/libexec/hostbootstrap-demo.handoff.pub of=/usr/local/bin/hostbootstrap-demo.handoff.pub status=none"
                    , "dd if=/usr/local/libexec/hostbootstrap-demo.activation.pub of=/usr/local/bin/hostbootstrap-demo.activation.pub status=none"
                    , "dd if=web/public/app.js of=web/public/app.runtime.js status=none"
                    , "chmod 0755 /usr/local/bin/hostbootstrap-demo"
                    , "rm /usr/local/libexec/hostbootstrap-demo"
                    , "rm /usr/local/libexec/hostbootstrap-demo.dhall"
                    , "test -s /usr/local/bin/hostbootstrap-demo"
                    ]
            coordinatorOffsets <- maybe (assertFailure "the authenticated coordinator lost a required stage") pure (traverse (`substringOffset` coordinator) coordinatorStages)
            dockerOffsets <- maybe (assertFailure "the Dockerfile lost a required authenticated stage") pure (traverse (`substringOffset` dockerfileSource) dockerStages)
            assertBool "coordinator stages are out of order" (and (zipWith (<) coordinatorOffsets (drop 1 coordinatorOffsets)))
            assertBool "Dockerfile stages are out of order" (and (zipWith (<) dockerOffsets (drop 1 dockerOffsets)))
            assertBool "the Dockerfile still mints its own image-build config" (not ("hostbootstrap-demo project init" `isInfixOf` dockerfileSource))
            assertBool "the transient builder still occupies the runtime entrypoint path" (not ("hostbootstrap-demo /usr/local/bin/hostbootstrap-demo\n" `isInfixOf` dockerfileSource))
            assertBool "the runtime entrypoint still aliases the build-only authority" (not ("ln -s /usr/local/libexec/hostbootstrap-demo /usr/local/bin/hostbootstrap-demo" `isInfixOf` dockerfileSource))
            assertBool "the exported image is not verified after the VM build" ("verifyVmProjectImage cfg provider" `isInfixOf` commandsSource)
            assertBool "the exported image is not verified after the Direct build" ("verifyDirectProjectImage cfg" `isInfixOf` coordinator)
            assertBool "image-build check-code does not require the fixed channel" ("/run/secrets/hostbootstrap-build-channel" `isInfixOf` coreCommandSource)
            assertBool "the Direct call site still invokes raw docker build" ("runAuthenticatedDirectImageBuild parentCfg cfg repoRoot repoRootCfg pinnedBase verificationKeyHex" `isInfixOf` commandsSource)
            assertBool "the measured builder is not delivered by named context" ("hostbootstrap-builder=" `isInfixOf` coordinator)
            assertBool "the VM call site omits published-base digest resolution" ("resolvePublishedBaseInVM cfg provider mAuth" `isInfixOf` commandsSource)
            assertBool "the VM call site omits authenticated BuildKit secrets" ("withAuthenticatedVmBuildSecrets parentCfg cfg provider" `isInfixOf` commandsSource)
            assertBool "authority state is still admitted to the Docker context" (".hostbootstrap/" `isInfixOf` dockerIgnoreSource)
            assertBool "the measured source still admits authority state" ("\".hostbootstrap\"" `isInfixOf` commandsSource)
            assertBool "VM source staging still carries host authority state" ("--exclude=.hostbootstrap" `isInfixOf` commandsSource)
            assertBool "the VM build still hashes and builds two independently filtered trees" ("$ \\guestBuildContext secretArgs ->" `isInfixOf` commandsSource)
            assertBool "the exact VM build context omits the core source" ("copyBuildTree (repoRoot </> \"core\" </> \"hostbootstrap-core\")" `isInfixOf` commandsSource)
            assertBool
                "the VM Docker build uses the transferred context and Dockerfile"
                ( isInfixOf "guestBuildContext Posix.</> T.unpack (dockerfile repoRootCfg)" commandsSource
                    && isInfixOf "secretArgs <> [guestBuildContext]" commandsSource
                    && isInfixOf "(RegistryDockerBuild arguments)" commandsSource
                )
            assertBool "the VM builder digest still adds a non-canonical sha256 prefix" (not ("remoteDigest = \"sha256:\"" `isInfixOf` commandsSource))
        , testCase "the demo's harness safety check refuses a running production cluster and admits a clean host" $
            withCommandsTempDirectory $ \root -> do
                let substrate = Substrate LinuxGpu Amd64
                    productionPlan = resolvePlanWithDriver "hostbootstrap-demo" root Production NvkindDriver
                    fakeDocker :: String -> IO HostConfig
                    fakeDocker listing = do
                        let path = root </> "docker"
                        writeFile path ("#!/bin/sh\nprintf '%s\\n' " ++ show listing ++ "\n")
                        perms <- getPermissions path
                        setPermissions path (setOwnerExecutable True perms)
                        exe <- either (assertFailure . show) pure (mkAbsExe path)
                        pure (HostConfig substrate (fromList [(Docker, exe)]))
                running <- fakeDocker (concat (take 1 (clusterNodeNames productionPlan)))
                demoTestSafetyWith running root
                    >>= (@?= Left "a production cluster is already running; refusing to touch production state")
                clean <- fakeDocker "unrelated-container"
                demoTestSafetyWith clean root >>= (@?= Right ())
        , testCase "the share readiness command is asserted per provider" $ do
            let command kind = shareReadinessCommand kind "/mnt/share" "/mnt/share/.host-probe" "/mnt/share/.guest-return" "nonce-1"
                identity =
                    "test -d '/mnt/share' && test -w '/mnt/share' && test \"$(cat '/mnt/share/.host-probe')\" = 'nonce-1'"
                        ++ " && printf %s 'nonce-1' > '/mnt/share/.guest-return'"
            command ProviderLima @?= identity
            command ProviderWsl2 @?= identity
            command ProviderIncus @?= identity ++ " && test \"$(findmnt -n -o FSTYPE --mountpoint '/mnt/share')\" = virtiofs"
        , testCase "the build binding carries the pinned runtime specification digest on both routes" $ do
            let binding = demoImageBuildBinding "config" "build" "source" "coordinator" "builder"
            -- A golden, independent of how the digest is derived: a change to the runtime
            -- specification must be a deliberate edit of this value, not a silent drift.
            buildSpecDigest binding @?= buildSpecDigestFromText "b15dfb85d20e43c7"
            buildBuilderDigest (demoImageBuildBinding "config" "build" "source" "coordinator" "other")
                @?= builderDigestFromText "other"
        , testCase "image-build grants name the finalized Production runtime specification" $
            withProductionProjectCodec @ProjectConfig @() $ \baseCodec ->
                withFinalizedServiceRegistry baseCodec demoServices $ \codec _registry ->
                    demoImageBuildSpecDigest @?= projectCodecSpecDigest codec
        , testGroup "checked activation DATA" checkedActivationTests
        ]

openTeardownDaemonStore :: FilePath -> IO (ProtectedStore, RecordKey)
openTeardownDaemonStore root = do
    opened <- openProtectedStore (root </> ".build" </> "accelerator-daemon" </> ".claims")
    store <- either (assertFailure . show) pure opened
    key <- either (assertFailure . show) pure (mkRecordKey "hostbootstrap-demo.accelerator.owner")
    pure (store, key)

-- Independent canonical-key fixture: production receives only presence.
openTeardownWallStore :: FilePath -> IO (ProtectedStore, RecordKey)
openTeardownWallStore root = do
    opened <- openProtectedStore (root </> ".hostbootstrap" </> "global-wall")
    store <- either (assertFailure . show) pure opened
    key <- either (assertFailure . show) pure (mkRecordKey "wall.hostbootstrap-global.active")
    pure (store, key)

assertHostTeardownRefused :: String -> FilePath -> Maybe FilePath -> IO ()
assertHostTeardownRefused expected = assertHostTeardownRefusedAs [expected]

-- | Like 'assertHostTeardownRefused', for a case whose reason is any of several named refusals.
assertHostTeardownRefusedAs :: [String] -> FilePath -> Maybe FilePath -> IO ()
assertHostTeardownRefusedAs expected root windowsHome = do
    result <- timeout 5000000 (harnessHostArtifactsRefusal root windowsHome)
    case result of
        Nothing -> assertFailure "host teardown waited on a live lifecycle entry instead of refusing it"
        Just (Right ()) -> assertFailure "host teardown accepted retained or unobservable host state"
        Just (Left (HostTeardownRefusal reason)) ->
            assertBool ("host teardown refused for another reason: " ++ reason) (any (`isInfixOf` reason) expected)

withCommandsTempDirectory :: (FilePath -> IO a) -> IO a
withCommandsTempDirectory = bracket create removePathForcibly
  where
    create = do
        tmp <- getTemporaryDirectory
        (path, handle) <- openTempFile tmp "hostbootstrap-purescript-bridge"
        hClose handle
        removeFile path
        createDirectory path
        pure path

toUpperAscii :: Char -> Char
toUpperAscii c
    | c >= 'a' && c <= 'z' = toEnum (fromEnum c - 32)
    | otherwise = c

hostCfg :: ProjectConfig ()
hostCfg =
    projectConfigForRole
        "hostbootstrap-demo"
        "hostbootstrap-demo"
        "/workspace/demo"
        demoDefaultDockerfile
        demoDefaultResources
        demoDefaultDeployConfig
        demoDefaultMessage
        HostOrchestrator

checkedActivationTests :: [TestTree]
checkedActivationTests =
    [ testCase "the activation adopter source checks every input before signing or installation" $ do
        commandsSource <- readFile "src/HostBootstrapDemo/Commands.hs"
        start <-
            maybe
                (assertFailure "the activation adopter signature is absent")
                pure
                (substringOffset "prepareDemoServiceActivationFor ::" commandsSource)
        let tailSource = drop start commandsSource
        end <-
            maybe
                (assertFailure "the activation adopter boundary is absent")
                pure
                (substringOffset "exactProjectBinaryDigest ::" tailSource)
        let body = unwords (words (take end tailSource))
        constructionStart <-
            maybe
                (assertFailure "the checked manifest binding is absent")
                pure
                (substringOffset "manifest <-" body)
        let construction = drop constructionStart body
            fields =
                [ "manifestInputScope = \"Production\""
                , "manifestInputPlanDigest = stepExecutionPlanDigest execution"
                , "manifestInputSpecDigest = projectCodecSpecDigest codec"
                , "manifestInputBinaryDigest = binaryDigest"
                , "manifestInputFrame = localCurrentFrame (inspectLocalContext (context serviceCfg))"
                , "manifestInputRevision = rolloutRevision"
                , "manifestInputConfigDigest = sha256HexBytes roleWire"
                , "manifestInputSecretDigest = activationSecretDigestFromBytes BS.empty"
                , "manifestInputService = serviceName"
                , "manifestInputRolePlanDigest = roleDraftDigest"
                , "manifestInputPermittedEffects = permittedEffects"
                , "manifestInputSecretChannel = \"/run/hostbootstrap/activation/secret.bundle\""
                ]
            stages =
                [ "manifest <- either (die . activationErrorMessage) pure ( activationManifest ( ActivationManifestInput"
                ]
                    ++ fields
                    ++ [ "signature <- stepExecutionSignActivationManifest execution (renderActivationManifest manifest) >>= either (die . T.unpack) pure"
                       , "installed <- installRelayedServiceActivationRevision verification (adoptRelayedActivationGrant signature) activationRoot manifest roleWire BS.empty"
                       , "revision <- either (die . serviceActivationErrorMessage) pure installed"
                       ]
        positions <-
            maybe
                (assertFailure "the activation adopter lost a checked input or consuming stage")
                pure
                (traverse (`substringOffset` construction) stages)
        assertBool
            "checked activation construction and consumers are out of order"
            (and (zipWith (<) positions (drop 1 positions)))
        length fields @?= 12
        assertBool
            "the checked input's complete twelve expressions changed"
            (("{ " ++ intercalate " , " fields ++ " }") `isInfixOf` construction)
        forM_ ["ActivationManifest", "fromRight", "fromMaybe", "error", "undefined"] $ \fallback ->
            assertBool
                ("the activation adopter contains a raw fallback: " ++ fallback)
                (fallback `notElem` words construction)
        length (filter (== "activationManifest") (words construction)) @?= 1
    , testCase "finalized service projection feeds checked activation DATA and an exact rollout refusal"
        $ forM_
            [ (Context.ClusterService, "web", ["network-listen", "durable-store"])
            , (Context.Daemon, "accelerator", ["network-listen", "process"])
            ]
        $ \(kind, expectedService, expectedEffects) -> do
            let projectCfg =
                    projectConfigForRole
                        "hostbootstrap-demo"
                        "hostbootstrap-demo"
                        "/srv"
                        "docker/Dockerfile"
                        demoDefaultResources
                        demoDefaultDeployConfig
                        demoDefaultMessage
                        kind
                (serviceCfgWire, expectedFrame) = renderActivationConfig projectCfg
            withProductionProjectCodec @ProjectConfig @() $ \baseCodec ->
                withFinalizedServiceRegistry baseCodec demoServices $ \codec registry -> do
                    serviceCfg <- decodeProjectCodecWithSettings codec Dhall.defaultInputSettings serviceCfgWire
                    let selected =
                            withSelectedServiceProgram
                                "verified-config-DATA"
                                (inspectLocalContext (context serviceCfg))
                                serviceCfg
                                registry
                                ( \identity roleCodec request effects roleResources _backend _program ->
                                    ( T.pack (serviceIdText identity)
                                    , renderValidatedServiceRequest roleCodec request
                                    , map roleEffectName (declaredEffectList effects)
                                    , rolePlanDraftDigest (serviceRolePlanDraft roleResources)
                                    )
                                )
                    (serviceName, roleWireText, effects, roleDigest) <- either assertFailure pure selected
                    let roleWire = TextEncoding.encodeUtf8 roleWireText
                        input =
                            ActivationManifestInput
                                { manifestInputScope = "Production"
                                , manifestInputPlanDigest = "demo-plan-DATA"
                                , manifestInputSpecDigest = projectCodecSpecDigest codec
                                , manifestInputBinaryDigest = "demo-binary-DATA"
                                , manifestInputFrame = localCurrentFrame (inspectLocalContext (context serviceCfg))
                                , manifestInputRevision = "demo-rollout-DATA"
                                , manifestInputConfigDigest = childConfigDigest roleWire
                                , manifestInputSecretDigest = activationSecretDigestFromBytes ByteString.empty
                                , manifestInputService = serviceName
                                , manifestInputRolePlanDigest = roleDigest
                                , manifestInputPermittedEffects = effects
                                , manifestInputSecretChannel = "/run/hostbootstrap/activation/secret.bundle"
                                }
                    manifest <- either (assertFailure . show) pure (activationManifest input)
                    manifestService manifest @?= expectedService
                    manifestFrame manifest @?= expectedFrame
                    manifestPermittedEffects manifest @?= expectedEffects
                    manifestConfigDigest manifest @?= childConfigDigest roleWire
                    manifestRolePlanDigest manifest @?= roleDigest
                    activationManifestFromWire (renderActivationManifest manifest) @?= Right manifest
                    activationManifest input{manifestInputRevision = ""}
                        @?= Left (ActivationManifestInvalid "the rollout revision is empty")
    ]
