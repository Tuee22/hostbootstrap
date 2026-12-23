{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE TypeApplications #-}

module CommandsSpec (hostCfg, tests) where

import Control.Concurrent (forkFinally, forkIO, newEmptyMVar, putMVar, takeMVar, throwTo)
import Control.Exception (AsyncException (UserInterrupt), IOException, SomeException, bracket, displayException, finally, fromException, onException, throwIO, toException, try)
import Control.Monad (forM, forM_)
import qualified Crypto.Hash as Hash
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Char8 as ByteString8
import qualified Data.ByteString.Lazy.Char8 as LazyChar8
import Data.Char (isAlphaNum, toLower)
import Data.Either (isLeft)
import Data.Function ((&))
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.List (findIndex, inits, intercalate, isInfixOf, isPrefixOf, isSuffixOf, nub, sort, tails)
import qualified Data.List.NonEmpty as NonEmpty
import Data.Maybe (fromMaybe, isNothing)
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
import HostBootstrap.Cluster.Budget (BudgetError (WorkloadOverflow), clusterBudgetPlanSlice, clusterBudgetPlanWorkloadDigest, clusterBudgetPlanWorkloadKey)
import HostBootstrap.Cluster.Cordon (budgetCpu, budgetMemoryBytes, budgetStorageBytes)
import HostBootstrap.Cluster.Lifecycle (AcceleratorDaemonPlacement (HostResidentDaemon), ClusterDriver (..), ClusterPlan (clusterConfigFile, clusterDriver, clusterName, dataPath), ClusterProfile (Production), acceleratorIngressPlan, clusterNodeNames, clusterRuntimeStateDirectory, ingressKindListenAddress, mkTestCaseProfile, profileDataPath, profileDataSegments, resolvePlanWithDriver)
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
import HostBootstrap.Effect (powerShellQuoteArg)
import HostBootstrap.Handoff (childConfigDigest)
import HostBootstrap.Harness (AssertionPhase (..), AssertionVerdict (..), Case (caseId), LifecycleFailure (LifecycleFailure), SafetyRefusal (..), TestSuite (ScopedTestSuite, TestSuite), caseIdText)
import HostBootstrap.HostConfig (HostConfig (..))
import HostBootstrap.HostTool (HostTool (Cabal, Docker, Fourmolu, Hlint, Incus), absExePath, mkAbsExe)
import HostBootstrap.Lift (ContainerLift (clExtraArgs, clMounts, clPlacement), ContainerPlacement (ProviderGuestContainer), LiftLayer (ViaContainer), LiftLeaf (RawCmd), emptyVMStack, inContainer, liftLayers, localContext, mapTerminalContainer)
import HostBootstrap.Network (endpointAuthority)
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
import HostBootstrap.Readiness (ProbeConflict (ProbeConflict), ProbeFailure (..), ProbeResult (..), vmBootPoll, withAttempts)
import HostBootstrap.Reconcile (ConflictDetail (ConflictDetail), FailureDetail (FailureDetail), ReconcileError (Conflict, Failure), RecoveryDisposition (ReprobeBeforeRetry))
import HostBootstrap.Registry (dockerHubAuthFromConfig, registryConfigPayload)
import HostBootstrap.RoleLifecycle (RoleAcquireOutcome (AcquireFailed, Acquired), RoleEffect (DurableStore, NetworkConnect, NetworkListen, ProcessSpawn), RoleProbeOutcome (ProbeReadyNow), RoleReleaseOutcome (Released), declaredEffectList, mkRoleResourceRequest, roleEffectName, rolePlanDraftDigest)
import HostBootstrap.Service (
    ServiceResourceBackend (..),
    serviceIdText,
    serviceRoleSchemaFamilies,
    serviceVariantNames,
    withFinalizedServiceRegistry,
    withSelectedServiceProgram,
 )
import HostBootstrap.Service.Program (ServiceBackend (..))
import HostBootstrap.Step (Step, StepFrame (..), StepIdentity (..), StepPlan, chainFrames, frameDescent, frameId, mkStepPlan, postHandoffStepsForFrame, projectStepId, providerResourceDeclarationTargetsChild, renderChainPlan, stepFrame, stepIdentity, stepKind, stepKindName, stepLabel, stepPlanSteps, stepProviderResourceDeclarations, stepServiceActivationDeclarations)
import qualified HostBootstrap.Step as Step
import HostBootstrap.Substrate (Arch (Amd64, Arm64), Substrate (Substrate), SubstrateName (AppleSilicon, LinuxCpu, LinuxGpu, WindowsCpu, WindowsGpu), substrateName)
import HostBootstrap.Substrate.Provider (HostPathShare (..), Membership (..), ProviderKind (..), ProviderWallDecision (..), ProviderWallDimension (..), StagedFile (..), selectProviderKind)
import HostBootstrap.Substrate.Provider.Backend (mkDirectHostBackendSpec, withResolvedProviderBinding)
import HostBootstrap.Substrate.Provider.Reconcile (providerProvisionCallDigest)
import HostBootstrapDemo.Accelerator.Daemon (acceleratorBackendForSubstrate)
import HostBootstrapDemo.ClusterConfig (DemoScopeProjection, demoAuthoredScopeProjection, demoClusterBudgetPlan, demoInNodeDurablePath, demoOwnedScopeProjection, demoScopeProjection, durableDockerHostPath, scopeClusterProfile, scopeGuestAliasTarget, scopeHostDurableRoot, scopeInNodePath)
import HostBootstrapDemo.Commands (
    AcceleratorLaunch (..),
    ChildDurableSource (..),
    DemoDurableBind (..),
    DurableReadbackProbes (..),
    GuestDescriptorRoot (..),
    HostDaemonPidFile (..),
    HostDaemonStopFacts (..),
    HostDaemonStopStep (..),
    HostTeardownRefusal (..),
    VmBuildGuest (..),
    WebRoleFields (..),
    absoluteHostAcceleratorDaemonExePath,
    acceleratorDaemonManifest,
    acceleratorHelmValuesForContext,
    admitDemoAliasDescription,
    admitDemoDirectProviderDescription,
    admitDemoShareDescription,
    admitDemoVmProviderDescription,
    awaitDemoReadiness,
    canaryBlobDigest,
    canaryBlobPayload,
    chartValues,
    classifyExitZeroProbe,
    clusterAcceleratorReadyFile,
    clusterDependencyAdmission,
    clusterReadinessProbeResult,
    clusterServiceProbeResult,
    containerPlan,
    declaredChartStep,
    demoArtifacts,
    demoAssertionDurableRoot,
    demoBaseImageFor,
    demoCases,
    demoChainFor,
    demoClusterObjectDescription,
    demoDeployImage,
    demoDirectDataRootReverse,
    demoDirectParentJoin,
    demoDockerResourceKey,
    demoForwardChildPlan,
    demoImageBuildBinding,
    demoImageBuildConfig,
    demoImageBuildSpecDigest,
    demoObjectStoreEndpoint,
    demoProviderReachAdmission,
    demoProviderReachSteps,
    demoProviderStopOutcome,
    demoRegistryResourceKey,
    demoServices,
    demoServicesFor,
    demoTestFrameContext,
    demoTestSafetyWith,
    demoTestSuite,
    demoVMHandles,
    dependencyLifetime,
    directClusterPresence,
    directContainerCandidates,
    directContainerMountObservation,
    directContainerMountSources,
    directDurableMountSource,
    directHarnessDataRootPermissionArgs,
    directImageBuildArgs,
    discardCorruptImageCommands,
    dockerBuildArgsWithVerificationKey,
    dockerInfoArgs,
    durableMarker,
    durableReadbackDiagnostics,
    durableReadbackProbes,
    e2eRunnerArgs,
    exportedProjectImageHelpArgv,
    exportedProjectImageStatArgv,
    exportedProjectImageVerdict,
    finishDaemonStartup,
    foldDemoOperationRole,
    guestProfileDataPath,
    guestShareRestoreCommand,
    harnessHostArtifactsRefusal,
    hostAcceleratorDaemonArgs,
    hostAcceleratorDaemonLaunch,
    hostAcceleratorDaemonPowerShellScript,
    hostAcceleratorSubstrate,
    hostClusterStateDirectory,
    hostDaemonIdentityMatches,
    hostDaemonScanMatches,
    hostDaemonStopStep,
    ignoredBuildEntry,
    installDockerCommands,
    isTransientPushError,
    liftAssertionLeaf,
    limaListReportsRunning,
    networkCloudInitArgs,
    networkDnsArgs,
    nvidiaAllocatableProbeResult,
    objectStoreClusterEndpoint,
    preflightDemoLifecycleHost,
    projectImageArchiveProbeArgv,
    projectImageBuildArgv,
    providerExistenceDecision,
    publishedBasePullArgv,
    pushDiagnosticProbes,
    pushedDigestOf,
    readHostAcceleratorDaemonPid,
    registryManifestDigest,
    registryManifestProbeArgs,
    registryManifestUrl,
    registryPodUidArgs,
    registryPullContinuity,
    registryPullVerdict,
    registryRestartArgs,
    registryRestartVerdict,
    registryRolloutArgs,
    registryTagList,
    registryTagsProbeArgs,
    registryTagsUrl,
    renderActivationConfig,
    renderDirectProviderWallDecision,
    renderRetainedDaemonOutput,
    renderServiceConfigForContext,
    repeatedPushVerdict,
    repoRootOfProjectRoot,
    responseStatus,
    serviceConfigMapManifest,
    sha256sumDigest,
    shareFilesystemArgs,
    shareFilesystemVerdict,
    shareProbeRoutes,
    shareReadinessLeaves,
    tarExitIsFatal,
    trimGuestOutput,
    trySynchronous,
    untrackedCleanupRefusal,
    uploadSessionUrl,
    validateAcceleratorReplicaCount,
    verifyHarnessHostArtifacts,
    vmBuildContextCommands,
    vmBuilderContextCommands,
    vmConfigDeliverySteps,
    vmKeyInstallCommands,
    vmProviderWitnessSteps,
    vmSourceCompletenessArgs,
    vmSourceExtractCommands,
    webRoleBackends,
    withDigestQuery,
    withRegistryBucketCredential,
    withVmBuildGuest,
    withWsl2SwapStorage,
    wsl2ImageStoreVerdict,
 )
import HostBootstrapDemo.Config (
    AcceleratorPort (..),
    Port,
    ProjectConfig (..),
    PublicPort (..),
    RunProfile (HarnessRun),
    WebServiceConfig (WebServiceConfig),
    acceleratorPlacementForContext,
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
import qualified HostBootstrapDemo.Config as DemoConfig
import HostBootstrapDemo.Container (
    baseDigestArgs,
    basePullArgs,
    dockerBuildArgs,
    pinnedBaseReference,
    publishedReferenceFromInspect,
 )
import HostBootstrapDemo.Journeys (AcceleratorLane (DaemonLane, NoDaemonLane), E2EInputs (E2EInputs), E2EMode (ListCases, RunCases))
import HostBootstrapDemo.Quality (AuditMode (Audit), QualityStep (stepArgs, stepTool), admitCheckTool, demoQualityPlan)
import HostBootstrapDemo.Web.Bridge (writeBridge)
import qualified Network.Socket as Socket
import Network.Wai.Handler.Warp (openFreePort)
import Numeric.Natural (Natural)
import RootSelection (outerPath, requireOuterCheckout)
import qualified SourceGuard
import System.Directory (canonicalizePath, createDirectory, createDirectoryIfMissing, doesDirectoryExist, doesFileExist, getPermissions, getTemporaryDirectory, listDirectory, removeFile, removePathForcibly, setOwnerExecutable, setPermissions)
import System.Environment (getExecutablePath, lookupEnv, setEnv, unsetEnv)
import System.Exit (ExitCode (..))
import System.FilePath (isAbsolute, takeFileName, (</>))
import System.IO (hClose, hPutStr, openTempFile, readFile')
import System.Info (os)
import System.Timeout (timeout)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

-- | The demo chain for a configuration that must admit one, failing with the plan-construction message otherwise.
demoPlanSteps :: Substrate -> CanonicalProjectRoot scope rootId -> ProjectConfig scope -> [Step]
demoPlanSteps substrate root cfg = either error id (demoChainFor substrate root cfg)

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
demoPlanOnHost substrate = withDemoRoot (\root -> admitPlanOnHost substrate (demoPlanSteps substrate root hostCfg))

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

{- | The tokens of a source that hand an interpreter an argument vector: a string
literal whose whole content is a shell or PowerShell word, or the identifier of an
interpreter tool or guest shell vector. Matching is whole-token, so an interpreter
word inside a larger literal does not match, and comments are not tokens.
-}
interpreterArgvTokens :: String -> [String]
interpreterArgvTokens text =
    [ unquoted token
    | token <- SourceGuard.haskellTokens text
    , token `elem` map show interpreterWords || token `elem` interpreterIdentifiers
    ]
  where
    unquoted token = case token of
        '"' : _ -> read token
        _ -> token
    interpreterWords =
        ["bash", "/bin/bash", "sh", "/bin/sh", "-lc", "-ec", "-Command", "-EncodedCommand", "powershell", "powershell.exe", "pwsh"] :: [String]
    interpreterIdentifiers = ["PowerShell", "demoGuestShellArgs"]

{- | Why one demo production text reaches a launch primitive the sealed
detached-launch module owns. Only the accelerator worker session module spells
the pipe-backed process API, because a worker session is not a detached child.
-}
launchBoundaryViolations :: FilePath -> String -> [String]
launchBoundaryViolations path text =
    [ path ++ " names " ++ identifier
    | identifier <- ["close_fds", "new_session", "detach_console", "create_group", "delegate_ctlc"] ++ unlessWorker ["createProcess", "CreateProcess"]
    , SourceGuard.countHaskellIdentifier identifier text > 0
    ]
        ++ [ path ++ " imports System.Process"
           | not isWorkerSession
           , SourceGuard.countHaskellTokenSequence ["System", ".", "Process"] text > 0
           ]
  where
    isWorkerSession = takeFileName path == "Daemon.hs"
    unlessWorker names = if isWorkerSession then [] else names

{- | The top-level definitions whose names say they quote a command, so a copied
quoter cannot enter demo production code under a name the retired list lacks.
-}
ownQuoterDefinitions :: String -> [String]
ownQuoterDefinitions text =
    [ identifier
    | line <- lines text
    , (identifier : "::" : _) <- [words line]
    , take 1 line /= " "
    , "quot" `isInfixOf` map toLower identifier
    ]

{- | The text of exactly one top-level declaration: from its type signature to the next
top-level signature, so a text guard cannot be satisfied by a neighbouring declaration.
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

-- | Every Haskell source under a directory, recursively, in a stable order.
haskellSourcesUnder :: FilePath -> IO [FilePath]
haskellSourcesUnder directory = do
    entries <- sort <$> listDirectory directory
    fmap concat . forM entries $ \entry -> do
        let path = directory </> entry
        isDirectory <- doesDirectoryExist path
        if isDirectory then haskellSourcesUnder path else pure [path | ".hs" `isSuffixOf` entry]

-- | Split a text into its lines, each keeping its newline.
lines' :: String -> [String]
lines' = map (++ "\n") . lines

substringOffset :: String -> String -> Maybe Int
substringOffset needle = findIndex (isInfixOf needle . take (length needle)) . tails

-- | The exact-plan scope projection of one fixture configuration under a validated context.
scopeIn :: ProjectConfig () -> Context.BinaryContext -> DemoScopeProjection
scopeIn cfg ctx = either error id (demoOwnedScopeProjection cfg{context = ctx})

fixtureHarnessProfile :: String -> ClusterProfile
fixtureHarnessProfile = either (error . show) id . mkTestCaseProfile . T.pack

tests :: TestTree
tests =
    testGroup
        "CommandsSpec"
        [ testCase "the host budget preflight refuses before acquisition instead of failing the lifecycle" assertHostBudgetPreflightRefuses
        , testCase "the e2e and registry-restart probes are argument vectors with no shell" assertProbesAreArgumentVectors
        , testCase "the registry pod UID is read as one jsonpath argument with no shell" assertRegistryPodUidIsOneArgument
        , testCase "registry persistence fails on a failed restart, an unchanged pod, or lost tags and passes only on a replaced served pod" assertRegistryPersistenceVerdict
        , testCase "the registry pull proof resolves the tag, pulls by that digest, and holds exactly one tag" assertRegistryPullProof
        , testCase "a repeated push settles without an upload and at the same digest" assertRepeatedPushSettles
        , testCase "a cluster service probe fails at once on a lift or docker run failure and retries a refused connection" assertClusterServiceProbeResults
        , testCase "every nonzero tar exit is fatal even when a tarball was written" assertEveryNonzeroTarExitIsFatal
        , testCase "only WSL2 installs the overlay2 daemon configuration while every provider enables docker" assertOnlyWsl2InstallsDaemonConfiguration
        , testCase "the WSL2 image-store verdict accepts only overlay2" assertWsl2ImageStoreVerdict
        , testCase "the demo TestConfig has no dead suite list and its TestSuite owns no lifecycle callback" assertTestSuiteOwnsNoLifecycleCallback
        , testCase "the consumer uses one host-compatible Cabal project and allows online cache misses" assertConsumerUsesOneCabalProject
        , testCase "the demo chain refuses an invalid retained topology as a plan-construction error" assertChainRefusesInvalidRetainedTopology
        , testCase "the demo chain refuses a nested frame with no supported provider route as a plan-construction error" assertChainRefusesNestedFrameWithoutRoute
        , testCase "the guest-bootstrap toolchain pin is the core compiler pin" assertGuestToolchainPinIsCoreCompilerPin
        , testCase "the registry config's store address comes from the plan, not a literal" assertRegistryStoreAddressComesFromPlan
        , testCase "the object-store authority is minted once and the plan and the announced authority both read that mint" assertObjectStoreAuthorityMintedOnce
        , testCase "the digest joins an upload Location with ? or & as the Location requires" assertDigestJoinsUploadLocation
        , testCase "the upload step reads the final HTTP status of a header dump" assertUploadReadsFinalStatus
        , testCase "every push diagnostic addresses the demo cluster's own kubeconfig" assertPushDiagnosticsUseOwnKubeconfig
        , testCase "the registry bucket credential is in the environment only around its mc run" assertBucketCredentialScopedToMcRun
        , testCase "the VM and Docker waiters report their last readiness failure" assertWaitersPreserveReadinessFailures
        , testCase "the push retry classifier retries transient registry errors and refuses deterministic ones" assertPushRetryClassifier
        , testCase "the canary digest is the SHA-256 of the canary payload" assertCanaryDigestIsPayloadHash
        , testCase "the demo and core workspaces carry the same build memory bound" assertWorkspacesShareMemoryBound
        , testCase "an unresolved check-code tool refuses by name and the check resolves nothing through findExecutable" assertUnresolvedCheckToolRefuses
        , testCase "a container that departed before inspection is skipped and every other inspect failure stays fatal" assertDepartedContainerIsSkipped
        , testCase "dependencyLifetime adds the 1024-version lease or refuses overflow" assertDependencyLifetimeLease
        , testCase "a synchronous probe failure becomes a refusal and a cancellation is rethrown" assertSynchronousProbeFailure
        , testCase "direct reservation reports every uncapped outer-host dimension" assertDirectReservationReportsUncappedDimensions
        , testCase "provider reachability refuses an absent frame" assertReachabilityRefusesAbsentFrame
        , testCase "provider reachability admits an existing frame for retained-child cleanup" assertReachabilityAdmitsExistingFrame
        , testCase "WSL2 reachability requires the prepared root provider route" assertWsl2ReachabilityRequiresPreparedRoute
        , testCase "Lima reachability starts the instance with no wall or cordon" assertLimaReachabilityHasNoWall
        , testCase "a provider stop is released only when the post-stop probe sees the frame stopped" assertProviderStopReleasedWhenStopped
        , testCase "the provider existence probe reports an absent distribution on a host with no distribution" assertExistenceProbeWithoutDistributions
        , testCase "provider reverse admits reachability before entering either provider effect branch" assertReverseAdmitsReachabilityFirst
        , testCase "the cluster action admits exact provider and share dependency keys" assertClusterActionAdmitsDependencyKeys
        , testCase "the cluster action adopts exact provider, reconcile, cordon, readiness, and package order" assertClusterActionStageOrder
        , testCase "application-facing host clients open only their semantic resolved exposure" assertHostClientsOpenSemanticExposure
        , testCase "the chart action consumes the exact cluster package and generic workload transaction" assertChartActionConsumesClusterPackage
        , testCase "the reverse command authenticates exact chart ownership without a forward package" assertReverseAuthenticatesChartOwnership
        , testCase "reverse releases the recorded relay before retained cluster ownership in both routes" assertReverseReleasesRelayFirst
        , testCase "pristine guest setup uses the closed probe-first bootstrap before post-bootstrap delivery" assertPristineGuestSetupOrder
        , testCase "the in-VM Docker daemon is a planned resource and the image build consumes its plan-indexed Ready" assertVmDockerDaemonIsPlanned
        , testCase "the VM deployment performs exact provider settlement before package registration" assertVmDeploymentSettlesBeforeRegistration
        , testCase "Incus reverse re-enters the retained provider ownership record" assertIncusReverseReentersOwnership
        , testCase "the Direct reservation settles exactly before CUDA and package consumers" assertDirectReservationSettlesBeforeConsumers
        , testCase "copy-source keeps the exact writable share lexical before VM descent" assertCopySourceKeepsShareLexical
        , testCase "copy-source settles every VM provider's durable alias through the exact route alone" assertCopySourceSettlesAliasByOneRoute
        , testCase "the guest alias settles inside the managed copy-source continuation" assertGuestAliasSettlesInsideContinuation
        , -- The per-provider leaves are asserted by value in "the share readiness leaves are asserted per provider".
          testCase "the host daemon's two lifecycle claims are protected-store entries" assertDaemonClaimsAreStoreEntries
        , testCase "the registry plan consumes only a runtime-resolved exposure" assertRegistryPlanConsumesResolvedExposure
        , testCase "the upload session Location is resolved absolute or relative" assertUploadSessionLocationResolves
        , testCase "linux-gpu selects the direct host-to-container nvkind chain" assertLinuxGpuSelectsNvkindChain
        , testCase "validated direct context selects nvkind; ordinary container selects kind" assertContextSelectsClusterDriver
        , testCase "the exact plan projection yields the scope's profile, cluster, and durable paths" assertPlanProjectionYieldsScopePaths
        , testCase "the demo cluster slice is the envelope less the provider overhead and the chart declares that partition" assertClusterSliceIsEnvelopeLessOverhead
        , testCase "the demo cluster budget refuses a workload set that exceeds the envelope, naming the exceeded resource" assertClusterBudgetRefusesOverflow
        , testCase "deployKindAction names no action-local resource slice" assertDeployKindNamesNoActionSlice
        , testCase "the chart and daemon manifest render their durable paths from the projection's in-node path" assertManifestsRenderInNodePath
        , testCase "the authoring-time projection is the digest-checked projection of the same configuration" assertAuthoredProjectionIsDigestChecked
        , testCase "no demo consumer reads the run profile or a durable path outside the projection" assertNoConsumerReadsProfileOutsideProjection
        , testCase "the node readback diagnostics render from the supplied in-node path" assertReadbackDiagnosticsUseInNodePath
        , testCase "every cluster template this project can select is one it ships" assertEverySelectableTemplateIsShipped
        , testCase "VM and Direct topologies author distinct provider resources at their exact target frames" assertTopologiesAuthorDistinctProviderResources
        , testCase "VM provider probes retain the canonical root and provider realization" assertVmProviderProbesRetainRoot
        , testCase "the copy-source share declaration binds the backend's exact share" assertCopySourceShareDeclaration
        , testCase "the copy-source alias declaration binds the backend's exact alias" assertCopySourceAliasDeclaration
        , testCase "the object-store node declares the container cluster's exact object-store Deployment" assertObjectStoreNodeDeclaration
        , testCase "the cluster node declares its Kind cluster's kube-system namespace identity" assertClusterNodeDeclaration
        , testCase "the chart node declares its own web Deployment" assertChartNodeDeclaration
        , testCase "the registry node declares the container cluster's exact registry Deployment" assertRegistryNodeDeclaration
        , testCase "the web role's marker path is a durable path the engine's durable root minted" assertWebMarkerPathIsMinted
        , testCase "the image push consumes a plan-indexed registry Ready minted for the plan's registry resource" assertImagePushConsumesRegistryReady
        , testCase "Direct provider probe binds the canonical root and configured target image" assertDirectProviderProbeBindsRootAndImage
        , testCase "the exact forward-child projector covers VM, container, Direct, and Harness scopes" assertForwardChildProjectorCoversScopes
        , testCase "a projected durable mount keeps its descriptor root and child source distinct" assertProjectedMountKeepsRootAndSourceDistinct
        , testCase "the VM build removes every pushed guest path on every exit path and runs each removal independently" assertVmBuildRemovesPushedGuestPaths
        , testCase "the provider/cluster join accepts only one exact immediate parent" assertProviderClusterJoinNeedsImmediateParent
        , testCase "VM and Direct operations partition by closed identity in exact order" assertOperationsPartitionByClosedIdentity
        , {- The profile a container-frame plan resolves under is the run's own,
          so a harness run never takes the production cluster name or the durable
          @.data@ root; neither scope carries a host-port policy (the worked-demo phase). -}
          testCase "a harness run's container plan is scoped to its own run" assertHarnessContainerPlanIsRunScoped
        , {- The profile travels in the config, so the frame that resolves the
          plan is the frame the parent handed it to. -}
          testCase "the run profile is decoded from the config and crosses each frame" assertRunProfileCrossesEachFrame
        , {- The durable host root is the run's own too, and it is the *same*
          directory the resolved plan preserves — both come from
          'profileDataSegments'. That is what keeps the long gate off the
          operator's durable state (the worked-demo phase). -}
          testCase "the durable host root is the run's own, and is the path teardown preserves" assertDurableHostRootIsRunsOwn
        , testCase "a lane with no accelerator daemon renders a ClusterIP accelerator Service with no node port" assertDaemonlessLaneRendersClusterIpService
        , testCase "accelerator Helm values follow validated daemon placement" assertHelmValuesFollowDaemonPlacement
        , testCase "service ConfigMaps derive the actual parent topology and frame" assertServiceConfigMapsDeriveTopology
        , testCase "a Harness run's service leaf is readable by the Production codec" assertHarnessServiceLeafIsReadable
        , testCase "activation rendering projects orchestration once and preserves service leaves" assertActivationRenderingProjectsOnce
        , testCase "durable-readback declares restart-spanning lifecycle-free readback" assertDurableReadbackSpansRestart
        , testCase "chart and kind configs consume the placement-specific exposure" assertChartAndKindConfigsConsumeExposure
        , testCase "the web Deployment recreates rather than rolling two hubs side by side" assertWebDeploymentRecreates
        , testCase "chart values refuse equal listener ports with the typed configuration refusal" assertChartValuesRefuseEqualPorts
        , testCase "base image flavor follows the metal lane" assertBaseImageFlavorFollowsLane
        , testCase "a derived build always pulls, so a stale local base cannot be used" assertDerivedBuildAlwaysPulls
        , testCase "the image build config of a Harness parent is one the runtime Production codec admits" assertHarnessImageBuildConfigIsAdmitted
        , testCase "the derived image receives the independently provisioned verification key" assertDerivedImageReceivesVerificationKey
        , testCase "a published digest pins the repository, not the tag text" assertPublishedDigestPinsRepository
        , testCase "the WSL2 swap reservation adds the memory size in whole GiB to storage" assertWsl2SwapReservation
        , testCase "published reference selection keeps only the tag's own repository digest" assertPublishedReferenceSelection
        , testCase "a digest that is not a sha256 reference is refused, not concatenated" assertMalformedDigestIsRefused
        , testCase "the pull and inspect argv name the published tag" assertPullAndInspectNameTag
        , testCase "project-container handoffs carry no plan-authored Docker arguments" assertHandoffsCarryNoDockerArguments
        , testCase "Linux GPU assertions stay local instead of entering Incus" assertLinuxGpuAssertionsStayLocal
        , testCase "direct-cluster safety checks every planned node and fails closed" assertDirectClusterSafetyFailsClosed
        , testCase "Direct cluster readiness retries only same-identity startup latency" assertDirectClusterReadinessRetries
        , testCase "Direct NVIDIA allocation retries only a successful zero-capacity observation" assertNvidiaAllocationRetries
        , testCase "an assertion file read in the outer host frame is made natively and a crossed frame still goes through the interpreter" assertAssertionFileReadStaysNativeOnlyOnTheOuterHost
        , testCase "assertions retain the exact canonical durable profile on Direct, Lima, and Incus" assertAssertionsRetainCanonicalProfile
        , testCase "assertions project the exact Windows durable profile into WSL2" assertAssertionsProjectWindowsProfile
        , testCase "Direct durable bind selects one exact Docker-visible source for the run profile" assertDirectDurableBindSelectsOneSource
        , testCase "the Direct deploy-kind node declares no reverse and its release is the authenticated reverse child's" assertDeployKindDeclaresNoReverse
        , testCase "demo declares no second internal argv marker and no project-image re-entry for the cluster release" assertNoSecondArgvMarker
        , testCase "the Direct Harness data-root reverse releases Production without touching a root and refuses nothing" assertDataRootReverseReleasesProduction
        , testCase "direct Harness cleanup restores only non-symlink descendants through an argument vector" assertHarnessCleanupRestoresNonSymlinks
        , testCase "the direct Docker build context is the repository root" assertDirectBuildContextIsRepositoryRoot
        , testCase "accelerator daemon manifest requests a GPU only in the CUDA lane" assertDaemonManifestRequestsGpuOnlyInCuda
        , testCase "accelerator topology rejects process-local HA routing" assertTopologyRejectsLocalHaRouting
        , testCase "linux-cpu runs the accelerator daemon as an in-cluster pod (no host hook)" assertLinuxCpuRunsDaemonInCluster
        , testCase "apple/windows keep the host-resident accelerator daemon post-handoff hook" assertHostResidentDaemonHook
        , testCase "windows-cpu has no accelerator worker or host-daemon hook" assertWindowsCpuHasNoDaemonHook
        , -- The POSIX daemon's invocation *shape* is not asserted here. It is
          -- not this module's to assert: the shape is sealed in
          -- @HostBootstrap.Detached@ and proved behaviourally by the core
          -- suite's @DetachedSpec@ plus its compile-fail fixtures (§ HH). The
          -- assertion this replaced read the current value of an unsealed
          -- @CreateProcess@ field, so it certified the disposition that closed
          -- the daemon's descriptors. What remains here is what the *call site*
          -- owns: the operands it supplies to the boundary.
          testCase "the host daemon launch supplies only absolute operands" assertDaemonLaunchSuppliesAbsoluteOperands
        , testCase "a failed host daemon startup quotes the child's own output" assertFailedStartupQuotesChildOutput
        , testCase "the Windows host daemon launches hidden and tracks its pid" assertWindowsDaemonLaunchesHidden
        , testCase "host accelerator identity resolves relative source roots absolutely" assertIdentityResolvesRelativeRoots
        , testCase "the host daemon stop decision table" assertStopDecisionTable
        , testCase "no step of the stop decision signals before the identity probe matches" assertNoSignalBeforeIdentityMatch
        , testCase "the POSIX identity scan matches only the daemon's own command" assertPosixIdentityScanMatchesOwnCommand
        , testCase "host teardown accepts never-used stores without creating them" assertTeardownAcceptsNeverUsedStores
        , testCase "host teardown refuses a retained PID without an ownership store" assertTeardownRefusesRetainedPid
        , testCase "host teardown refuses the current daemon owner without obsolete claims or PID" assertTeardownRefusesCurrentDaemonOwner
        , testCase "host teardown refuses a held daemon lifecycle entry and accepts its release" assertTeardownRefusesHeldDaemonEntry
        , testCase "host teardown accepts a released daemon owner in the retained store" assertTeardownAcceptsReleasedDaemonOwner
        , testCase "host teardown refuses the current wall receipt and accepts its release" assertTeardownRefusesCurrentWallReceipt
        , testCase "host teardown refuses a held wall entry even without an active receipt" assertTeardownRefusesHeldWallEntry
        , testCase "host teardown does not mistake failed store opens for absent ownership" assertTeardownDoesNotMistakeFailedOpens
        , testCase "host accelerator pid read releases the file before teardown removal" assertPidReadReleasesFile
        , testCase "host accelerator pid parser rejects numeric prefixes" assertPidParserRejectsNumericPrefixes
        , testCase "host daemon teardown requires executable identity before a forced stop" assertTeardownRequiresExecutableIdentity
        , testCase "web bridge maps Haskell Float into the PureScript numeric primitive" assertBridgeMapsFloatToNumber
        , testCase "demo registers web and accelerator service variants" assertDemoRegistersServiceVariants
        , testCase "the web role binds its two declared listeners at acquire and serves each application once on its own socket" assertWebRoleBindsListenersAtAcquire
        , testCase "an occupied port refuses at acquire and an unacquired listener name is refused at serve" assertOccupiedPortRefusesAtAcquire
        , testCase "the accelerator role's fields carry its readiness path, shutdown path, substrate, and ingress, and it reads no ambient state" assertAcceleratorRoleFields
        , testCase "demo registers separately named Production and Harness full-config artifacts" assertDemoRegistersFullConfigArtifacts
        , testCase "full and role codecs retain one jointly finalized specification digest" assertCodecsRetainOneSpecificationDigest
        , testCase "selected role wires contain only framework validation and that role's fields" assertSelectedWiresContainOnlyRoleFields
        , testCase "each role declares its own effect row, not the union of both" assertEachRoleDeclaresOwnEffectRow
        , testCase "common envelope agrees across full and role wires and rejects changed tags" assertCommonEnvelopeAgrees
        , testCase "a provider, its share and its guest alias report one generation for every incarnation" assertProviderFamilyReportsOneGeneration
        , testCase "the Direct derived build uses only the authenticated BuildKit channel" assertDirectBuildUsesAuthenticatedChannel
        , testCase "both build-context stagers carry every repository path the Dockerfile copies from the context" assertStagersCarryEveryDockerfileCopy
        , testCase "the Direct docker build argv carries the builder context and every BuildKit secret" assertDirectBuildArgvCarriesSecrets
        , testCase "the staged build context excludes generated, cache and authority entries and keeps source" assertStagedContextExcludesGeneratedEntries
        , testCase "the demo's harness safety check refuses a running production cluster and admits a clean host" assertHarnessSafetyCheckRefusesProduction
        , testCase "the share readiness leaves are asserted per provider" assertShareReadinessLeavesPerProvider
        , testCase "every VM provider routes the whole share probe" assertEveryProviderRoutesShareProbe
        , testCase "the guest probes and helpers hand the route one argument vector each" assertGuestProbesAreArgumentVectors
        , testCase "build #3 and the published-base pull are argument vectors rooted at the guest build buildContext" assertBuildAndPullArgvAreRooted
        , testCase "the exported image probes are stat and help argument vectors with no entrypoint shell" assertExportedImageProbesAreArgumentVectors
        , testCase "the exported image verdict names the path it refuses" assertExportedImageVerdictNamesPath
        , testCase "the demo hands no interpreter text to any guest route" assertNoInterpreterTextReachesGuest
        , testCase "interpreterArgvTokens reports an interpreter handed an argument vector and nothing else" assertInterpreterArgvTokens
        , testCase "the demo's check-code formats app, src, and test and lints app and src" assertCheckCodeRoots
        , testCase "demo production code reaches no launch primitive of its own" assertNoOwnLaunchPrimitive
        , testCase "a consumer source that assembles its own launch is refused by the launch guard" assertLaunchGuardRefusesOwnLaunch
        , testCase "demo production code carries no pre-binary check and no command quoter of its own" assertNoPreBinaryCheckOrQuoter
        , testCase "the guest compiler pin agrees with every readable spelling of the family pin" assertGuestCompilerPinAgrees
        , testCase "the teardown observes the global wall through the read-only presence projection" assertWallObservedThroughPresenceProjection
        , testCase "the demo's provider commands take their argument vectors from the owned provider interfaces" assertProviderCommandsUseOwnedInterfaces
        , testCase "the demo's release call sites take their authority from stored ownership evidence" assertReleaseSitesUseStoredEvidence
        , testCase "the demo registers its suite and test configuration through the harness seams" assertSuiteRegisteredThroughHarnessSeams
        , testCase "the build binding carries the pinned runtime specification digest on both routes" assertBuildBindingCarriesPinnedDigest
        , testCase "image-build grants name the finalized Production runtime specification" assertGrantsNameFinalizedSpecification
        , testGroup "checked activation DATA" checkedActivationTests
        ]

assertHostBudgetPreflightRefuses :: IO ()
assertHostBudgetPreflightRefuses =
    forM_ [("1GiB", "below the lifecycle floor"), ("1000000GiB", "beyond any host's storage")] assertBudgetRefused
  where
    assertBudgetRefused (storageText, label) = do
        budget <- either assertFailure pure (DemoConfig.mkResources 6 "10GiB" storageText)
        outcome <- try (preflightDemoLifecycleHost (HostConfig (Substrate LinuxCpu Amd64) mempty) budget)
        case outcome of
            Left (SafetyRefusal _) -> pure ()
            Right () -> assertFailure ("a budget " ++ label ++ " was admitted")

assertProbesAreArgumentVectors :: IO ()
assertProbesAreArgumentVectors = do
    let inputs = E2EInputs "kind-control-plane" "hello there" "hello-world" "run-1"
        client = ["run", "--rm", "--network", "kind", "--workdir", "/workspace/demo/playwright", "--entrypoint", "playwright"]
        environment backend =
            ["-e", "BASE_URL=http://kind-control-plane:30080", "-e", "EXPECTED_MESSAGE=hello there", "-e", "ROUTED_RUN=run-1", "-e", "ROUTED_ROW=hello-world"]
                ++ concat [["-e", "EXPECTED_ACCELERATOR_BACKEND=" ++ name] | name <- backend]
                ++ ["-e", "NODE_PATH=/opt/build/node/global/lib/node_modules"]
        listing = e2eRunnerArgs ListCases (inputs (DaemonLane "cuda"))
        running = e2eRunnerArgs RunCases (inputs NoDaemonLane)
    listing @?= client ++ environment ["cuda"] ++ ["hostbootstrap-demo:local", "test", "--list", "--reporter=json"]
    running @?= client ++ environment [] ++ ["hostbootstrap-demo:local", "test", "--reporter=json"]
    assertBool "an interpreter is in the argv" (all (`notElem` listing ++ running) ["bash", "sh", "-lc", "-c"])
    registryRestartArgs "n" @?= ["exec", "n", "kubectl", "delete", "pod", "-l", "app=registry", "--wait=true"]
    registryRolloutArgs "n" @?= ["exec", "n", "kubectl", "rollout", "status", "deployment/registry", "--timeout=120s"]

assertRegistryPodUidIsOneArgument :: IO ()
assertRegistryPodUidIsOneArgument =
    registryPodUidArgs "n" @?= ["exec", "n", "kubectl", "get", "pod", "-l", "app=registry", "-o", "jsonpath={.items[0].metadata.uid}"]

assertRegistryPersistenceVerdict :: IO ()
assertRegistryPersistenceVerdict = do
    let restarted = Right (ExitSuccess, "", "")
        failedRestart = Right (ExitFailure 1, "deployment rollout timed out", "kubectl: timed out")
        verdict restart = registryRestartVerdict restart (Just "uid-old") (Just "uid-new") True
    case verdict failedRestart of
        AssertionFail reason ->
            assertBool "the failure does not carry the captured restart output" ("deployment rollout timed out" `isInfixOf` reason && "kubectl: timed out" `isInfixOf` reason)
        AssertionPass -> assertFailure "a failed restart passed"
    case verdict (Left "docker exec: no such container") of
        AssertionFail reason -> assertBool "the lift failure is not carried" ("no such container" `isInfixOf` reason)
        AssertionPass -> assertFailure "a restart that could not run passed"
    case registryRestartVerdict restarted (Just "uid-same") (Just "uid-same") True of
        AssertionFail reason -> assertBool "the unchanged UID is not named" ("uid-same" `isInfixOf` reason)
        AssertionPass -> assertFailure "an unchanged registry pod UID passed"
    case registryRestartVerdict restarted (Nothing) (Just "uid-new") True of
        AssertionFail _ -> pure ()
        AssertionPass -> assertFailure "an unreadable UID before the restart passed"
    case registryRestartVerdict restarted (Just "uid-old") Nothing True of
        AssertionFail _ -> pure ()
        AssertionPass -> assertFailure "an unreadable UID after the restart passed"
    case registryRestartVerdict restarted (Just "uid-old") (Just "uid-new") False of
        AssertionFail reason -> assertBool "the lost image is not reported" ("LOST" `isInfixOf` reason)
        AssertionPass -> assertFailure "an unreachable tags list passed"
    registryRestartVerdict restarted (Just "uid-old") (Just "uid-new") True @?= AssertionPass

assertRegistryPullProof :: IO ()
assertRegistryPullProof = do
    let digestA = "sha256:" ++ replicate 64 'a'
        digestB = "sha256:" ++ replicate 64 'b'
        answer status digest = "HTTP/1.1 " ++ status ++ "\r\nDocker-Content-Digest: " ++ digest ++ "\r\nContent-Length: 1\r\n\r\n"
    registryManifestUrl "n" "demo" @?= "http://n:30500/v2/library/hostbootstrap-demo/manifests/demo"
    registryManifestUrl "n" digestA @?= "http://n:30500/v2/library/hostbootstrap-demo/manifests/" ++ digestA
    registryTagsUrl "n" @?= "http://n:30500/v2/library/hostbootstrap-demo/tags/list"
    let manifestArgs = registryManifestProbeArgs (registryManifestUrl "n" digestA)
    take 6 manifestArgs @?= ["run", "--rm", "--network", "kind", "--entrypoint", "curl"]
    last manifestArgs @?= registryManifestUrl "n" digestA
    assertBool "the manifest probe does not accept an OCI index" (any ("application/vnd.oci.image.index.v1+json" `isInfixOf`) manifestArgs)
    assertBool "the manifest probe is not a HEAD" ("--head" `elem` manifestArgs)
    assertBool "an interpreter is in the manifest argv" (all (`notElem` manifestArgs) ["bash", "sh", "-lc", "-c"])
    last (registryTagsProbeArgs "http://n/tags") @?= "http://n/tags"
    registryManifestDigest (answer "200 OK" digestA) @?= Right digestA
    registryManifestDigest ("HTTP/1.1 200 OK\r\ndocker-content-digest: " ++ digestA ++ "\r\n") @?= Right digestA
    assertBool "a 404 was read as a digest" (isLeft (registryManifestDigest (answer "404 Not Found" digestA)))
    assertBool "a malformed digest was admitted" (isLeft (registryManifestDigest (answer "200 OK" "sha256:abc")))
    assertBool "an answer with no status was admitted" (isLeft (registryManifestDigest ""))
    registryTagList "{\"name\":\"library/hostbootstrap-demo\",\"tags\":[\"demo\"]}" @?= Just ["demo"]
    registryTagList "{\"name\":\"library/hostbootstrap-demo\",\"tags\":null}" @?= Nothing
    registryTagList "not json" @?= Nothing
    registryPullVerdict "before the restart" (Right digestA) (Right digestA) (Just ["demo"]) @?= Right digestA
    case registryPullVerdict "after the restart" (Right digestA) (Right digestB) (Just ["demo"]) of
        Left reason -> assertBool "the served digest is not named" (digestB `isInfixOf` reason && "after the restart" `isInfixOf` reason)
        Right _ -> assertFailure "a different digest served for the pushed one passed"
    case registryPullVerdict "after the restart" (Right digestA) (Left "the registry answered HTTP 404") (Just ["demo"]) of
        Left reason -> assertBool "the lost manifest is not carried" ("HTTP 404" `isInfixOf` reason)
        Right _ -> assertFailure "an unpullable digest passed"
    assertBool "an unresolvable tag passed" (isLeft (registryPullVerdict "w" (Left "no tag") (Right digestA) (Just ["demo"])))
    assertBool "two tags passed" (isLeft (registryPullVerdict "w" (Right digestA) (Right digestA) (Just ["demo", "other"])))
    assertBool "an unreadable tag list passed" (isLeft (registryPullVerdict "w" (Right digestA) (Right digestA) Nothing))
    registryPullContinuity (Right digestA) (Right digestA) @?= AssertionPass
    assertBool "a changed digest across the restart passed" (registryPullContinuity (Right digestA) (Right digestB) /= AssertionPass)
    assertBool "a failed pull before the restart passed" (registryPullContinuity (Left "x") (Right digestA) /= AssertionPass)
    assertBool "a failed pull after the restart passed" (registryPullContinuity (Right digestA) (Left "x") /= AssertionPass)

assertRepeatedPushSettles :: IO ()
assertRepeatedPushSettles = do
    let digestA = "sha256:" ++ replicate 64 'a'
        digestB = "sha256:" ++ replicate 64 'b'
        firstPush = unlines ["The push refers to repository [x/library/hostbootstrap-demo]", "1111: Pushed", "2222: Pushed", "demo: digest: " ++ digestA ++ " size: 1234"]
        repeatPush digest = unlines ["1111: Layer already exists", "2222: Layer already exists", "demo: digest: " ++ digest ++ " size: 1234"]
    pushedDigestOf firstPush @?= Just digestA
    pushedDigestOf "no digest line" @?= Nothing
    pushedDigestOf ("demo: digest: sha256:short size: 1\n") @?= Nothing
    repeatedPushVerdict firstPush (repeatPush digestA) @?= Right ()
    case repeatedPushVerdict firstPush (repeatPush digestB) of
        Left reason -> assertBool "the moved tag is not named" (digestA `isInfixOf` reason && digestB `isInfixOf` reason)
        Right () -> assertFailure "a repeated push that moved the tag passed"
    case repeatedPushVerdict firstPush firstPush of
        Left reason -> assertBool "the new upload is not named" ("uploaded" `isInfixOf` reason)
        Right () -> assertFailure "a repeated push that uploaded a layer passed"
    assertBool "a first push with no digest passed" (isLeft (repeatedPushVerdict "" (repeatPush digestA)))
    assertBool "a repeated push with no digest passed" (isLeft (repeatedPushVerdict firstPush ""))

assertClusterServiceProbeResults :: IO ()
assertClusterServiceProbeResults = do
    clusterServiceProbeResult (Right (ExitSuccess, "", "")) @?= ProbeReady ()
    case clusterServiceProbeResult (Right (ExitFailure 7, "", "curl: (7) Failed to connect")) of
        NotReady _ -> pure ()
        other -> assertFailure ("curl exit 7 was not NotReady: " ++ show other)
    mapM_ assertDockerRunExitFails [125, 126, 127]
    case clusterServiceProbeResult (Left "lift refused the frame") of
        Failed failure -> assertBool "the lift error is not carried" ("lift refused the frame" `isInfixOf` failureCause failure)
        other -> assertFailure ("a lift error was not Failed: " ++ show other)
  where
    assertDockerRunExitFails code = case clusterServiceProbeResult (Right (ExitFailure code, "", "docker: error")) of
        Failed failure -> assertBool ("exit " ++ show code ++ " does not carry its cause") ("docker: error" `isInfixOf` failureCause failure)
        other -> assertFailure ("docker run exit " ++ show code ++ " was not Failed: " ++ show other)

assertEveryNonzeroTarExitIsFatal :: IO ()
assertEveryNonzeroTarExitIsFatal = do
    tarExitIsFatal ExitSuccess @?= False
    tarExitIsFatal (ExitFailure 1) @?= True
    tarExitIsFatal (ExitFailure 2) @?= True

assertOnlyWsl2InstallsDaemonConfiguration :: IO ()
assertOnlyWsl2InstallsDaemonConfiguration = do
    assertBool "WSL2 does not install its daemon.json" (["sudo", "install", "-m", "0644", "/repo/demo/docker/wsl2-daemon.json", "/etc/docker/daemon.json"] `elem` commands ProviderWsl2)
    assertBool "WSL2 does not restart the daemon after configuring it" (["sudo", "systemctl", "restart", "docker"] `elem` commands ProviderWsl2)
    forM_ [ProviderLima, ProviderIncus] assertEnablesDockerWithoutDaemonJson
    forM_ [ProviderLima, ProviderIncus, ProviderWsl2] $ \kind ->
        assertBool (show kind ++ " lacks the socket ACL for the guest user") (["sudo", "setfacl", "-m", "u:guest-user:rw", "/var/run/docker.sock"] `elem` commands kind)
    take 1 (commands ProviderLima) @?= [["sudo", "env", "DEBIAN_FRONTEND=noninteractive", "apt-get", "update", "-qq"]]
    assertBool "an install command is interpreter text" (all (\argv -> all (`notElem` argv) ["bash", "sh", "-lc", "-c", "&&"]) (commands ProviderWsl2))
  where
    commands kind = installDockerCommands kind "/repo" "guest-user"
    assertEnablesDockerWithoutDaemonJson kind = do
        assertBool (show kind ++ " enables and starts docker") (["sudo", "systemctl", "enable", "--now", "docker"] `elem` commands kind)
        assertBool (show kind ++ " installs a daemon.json") (not (any (any ("daemon.json" `isInfixOf`)) (commands kind)))

assertWsl2ImageStoreVerdict :: IO ()
assertWsl2ImageStoreVerdict = do
    wsl2ImageStoreVerdict (Right "overlay2\n" :: Either String String) @?= Right "pristine-bootstrap: WSL2 Docker image store is overlay2"
    assertBool "vfs accepted" (isLeft (wsl2ImageStoreVerdict (Right "vfs\n" :: Either String String)))
    assertBool "a probe failure accepted" (isLeft (wsl2ImageStoreVerdict (Left "boom" :: Either String String)))
    assertBool "overlay2-extra accepted" (isLeft (wsl2ImageStoreVerdict (Right "overlay2 extra" :: Either String String)))

assertTestSuiteOwnsNoLifecycleCallback :: IO ()
assertTestSuiteOwnsNoLifecycleCallback = do
    config <- readFile' "src/HostBootstrapDemo/Config.hs"
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    assertBool "demo TestConfig has no dead suite list" (not (("test" ++ "Suites") `isInfixOf` config))
    forM_
        [ "demoTestUp"
        , "demoTestDown"
        , "runSelfOrDie"
        , "withHarnessMutationGuard"
        , "[\"project\", \"up\"]"
        , "[\"project\", \"destroy\"]"
        ]
        $ \forbidden ->
            assertBool ("demo TestSuite still owns a lifecycle callback: " ++ forbidden) (not (forbidden `isInfixOf` commandsSource))

assertConsumerUsesOneCabalProject :: IO ()
assertConsumerUsesOneCabalProject = do
    project <- readFile' "cabal.project"
    containerFile <- readFile' "docker/Dockerfile"
    assertBool "the project names the demo package" ("hostbootstrap-demo.cabal" `isInfixOf` project)
    assertBool "the project names the local core package" ("../core/hostbootstrap-core/hostbootstrap-core.cabal" `isInfixOf` project)
    assertBool "the project imports no container-only freeze" (not ("/opt/basecontainer/" `isInfixOf` project || "import:" `isInfixOf` project))
    assertBool "the Dockerfile builds no container-only project" (not ("container.cabal.project" `isInfixOf` containerFile || "RUN cp " `isInfixOf` containerFile))
    assertBool "the Dockerfile builds online" ("cabal build" `isInfixOf` containerFile && not ("--offline" `isInfixOf` containerFile))

assertChainRefusesInvalidRetainedTopology :: IO ()
assertChainRefusesInvalidRetainedTopology = withDemoRoot assertEmptyTopologyRefused
  where
    assertEmptyTopologyRefused root =
        case demoChainFor (Substrate LinuxGpu Amd64) root hostCfg{context = (context hostCfg){Context.topologyFrames = []}} of
            Left failure -> failure @?= "demo chain: invalid retained topology: " ++ Context.contextErrorMessage (Context.ContextTopologyRootCount 0)
            Right _ -> assertFailure "an empty retained topology admitted a chain"

assertChainRefusesNestedFrameWithoutRoute :: IO ()
assertChainRefusesNestedFrameWithoutRoute =
    withDemoRoot $ \root -> do
        let gpu = projectConfigFromContext hostCfg (Context.deriveLinuxGpuContainerContext (context hostCfg) "/workspace/demo")
            service = projectConfigFromContext gpu (Context.deriveServiceContext (context gpu) "/srv/demo")
        case demoChainFor (Substrate LinuxCpu Amd64) root service of
            Left failure -> failure @?= "demo chain: validated nested topology has no supported provider route"
            Right _ -> assertFailure "a nested frame with no provider route admitted a chain"

assertGuestToolchainPinIsCoreCompilerPin :: IO ()
assertGuestToolchainPinIsCoreCompilerPin = do
    outer <- requireOuterCheckout
    coreProject <- readFile' (outerPath outer ["core", "cabal.project"])
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    let prefix = "with-compiler: ghc-" :: String
        withCompiler = [drop (length prefix) line | line <- lines coreProject, prefix `isPrefixOf` line]
    case withCompiler of
        [version] -> assertBool "the guest pin differs from the core compiler pin" (("PinnedToolchain \"" ++ version ++ "\"") `isInfixOf` commandsSource)
        other -> assertFailure ("the core project does not name exactly one compiler: " ++ show other)

assertRegistryStoreAddressComesFromPlan :: IO ()
assertRegistryStoreAddressComesFromPlan = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    config <- maybe (assertFailure "registryConfigYaml is not a top-level declaration") pure (declarationSlice "registryConfigYaml" commandsSource)
    assertBool "the regionendpoint is not rendered by renderStorageStoreEndpoint" ("renderStorageStoreEndpoint plan" `isInfixOf` config)
    assertBool "the registry config repeats the store address" (not ("object-store.default.svc" `isInfixOf` config || "regionendpoint" `isInfixOf` config))

assertObjectStoreAuthorityMintedOnce :: IO ()
assertObjectStoreAuthorityMintedOnce = do
    -- The exposure a plan is built from is sealed, so a plan cannot be forged in this suite: the
    -- plan producer is checked at its source and the announced authority by value.
    sources <- haskellSourcesUnder "src" >>= mapM (\path -> (,) path <$> readFile' path)
    let authority = "\"object-store.default.svc:9000\""
    [path | (path, text) <- sources, line <- lines text, authority `isInfixOf` line] @?= ["src/HostBootstrapDemo/Commands.hs"]
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    mint <- maybe (assertFailure "demoObjectStoreEndpoint is not a top-level declaration") pure (declarationSlice "demoObjectStoreEndpoint" commandsSource)
    assertBool "the one mint does not build the endpoint with clusterOnlyEndpoint" ("clusterOnlyEndpoint" `isInfixOf` mint && authority `isInfixOf` mint)
    planProducer <- maybe (assertFailure "registryPlanFromExposure is not a top-level declaration") pure (declarationSlice "registryPlanFromExposure" commandsSource)
    assertBool "the registry plan does not take its store from the one mint" ("demoObjectStoreEndpoint" `isInfixOf` planProducer && not ("clusterOnlyEndpoint" `isInfixOf` planProducer))
    announced <- maybe (assertFailure "objectStoreClusterEndpoint is not a top-level declaration") pure (declarationSlice "objectStoreClusterEndpoint" commandsSource)
    assertBool "the announced authority is not a projection of the one mint" ("endpointAuthority demoObjectStoreEndpoint" `isInfixOf` announced && not ("clusterOnlyEndpoint" `isInfixOf` announced))
    T.unpack (endpointAuthority demoObjectStoreEndpoint) @?= objectStoreClusterEndpoint

assertDigestJoinsUploadLocation :: IO ()
assertDigestJoinsUploadLocation = do
    withDigestQuery "http://r/v2/x/blobs/uploads/u?_state=a" "sha256:d" @?= "http://r/v2/x/blobs/uploads/u?_state=a&digest=sha256:d"
    withDigestQuery "http://r/v2/x/blobs/uploads/u" "sha256:d" @?= "http://r/v2/x/blobs/uploads/u?digest=sha256:d"

assertUploadReadsFinalStatus :: IO ()
assertUploadReadsFinalStatus = do
    responseStatus "HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 202 Accepted\r\nLocation: /x\r\n" @?= Just 202
    responseStatus "HTTP/1.1 503 Service Unavailable\r\n" @?= Just 503
    responseStatus "HTTP/2 500\r\n" @?= Just 500
    responseStatus "Location: /x\r\n" @?= Nothing

assertPushDiagnosticsUseOwnKubeconfig :: IO ()
assertPushDiagnosticsUseOwnKubeconfig = do
    let probes = pushDiagnosticProbes "/state/kubeconfig"
    assertBool "no diagnostics are declared" (not (null probes))
    forM_ probes $ \(label, arguments) ->
        assertBool ("the " ++ label ++ " diagnostic does not start with --kubeconfig") (take 2 arguments == ["--kubeconfig", "/state/kubeconfig"])

assertBucketCredentialScopedToMcRun :: IO ()
assertBucketCredentialScopedToMcRun = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    bucket <- maybe (assertFailure "ensureRegistryBucket is not a top-level declaration") pure (declarationSlice "ensureRegistryBucket" commandsSource)
    assertBool
        "the bucket command bypasses the credential scope"
        (all (`isInfixOf` bucket) ["withRegistryBucketCredential credentialUrl", "stdoutProbe Mc"])
    bracket (lookupEnv alias) restoreAlias testCommands
  where
    alias = "MC_HOST_local"
    ambient = "http://previous.example.invalid"
    temporary = "http://fixture:synthetic@store.example.invalid"
    restoreAlias = maybe (unsetEnv alias) (setEnv alias)
    testCommands _ = do
        unsetEnv alias
        withRegistryBucketCredential temporary (lookupEnv alias) >>= (@?= Just temporary)
        lookupEnv alias >>= (@?= Nothing)

        setEnv alias ambient
        installed <- newEmptyMVar
        blocked <- newEmptyMVar @()
        finished <- newEmptyMVar
        let command = withRegistryBucketCredential temporary $ do
                lookupEnv alias >>= putMVar installed
                takeMVar blocked
        running <- forkFinally command (putMVar finished)
        observed <- timeout 5000000 (takeMVar installed) `finally` throwTo running UserInterrupt
        observed @?= Just (Just temporary)
        outcome <- takeMVar finished
        either (\failure -> fromException failure @?= Just UserInterrupt) (const (assertFailure "bucket interruption was swallowed")) outcome
        lookupEnv alias >>= (@?= Just ambient)

assertWaitersPreserveReadinessFailures :: IO ()
assertWaitersPreserveReadinessFailures = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    assertUsesWait commandsSource "substrateWait" "awaitDemoReadiness vmBootPoll"
    assertUsesWait commandsSource "waitDockerReady" "awaitDemoReadiness dockerPoll"
    let provider = classifyExitZeroProbe Incus (Right (ExitFailure 1, "instance starting", "guest agent is not connected\n"))
        daemon = classifyExitZeroProbe Docker (Left "could not open the Docker socket")
    assertReadinessRefusal
        "vm up: demo-vm"
        provider
        "vm up: demo-vm: did not become ready within the poll budget (incus failed (exit 1)\nguest agent is not connected\ninstance starting)"
    assertReadinessRefusal
        "pristine-bootstrap: docker daemon in demo-vm"
        daemon
        "pristine-bootstrap: docker daemon in demo-vm: did not become ready within the poll budget (docker: could not open the Docker socket)"
  where
    assertUsesWait commandsSource name waiter = do
        body <- maybe (assertFailure (name ++ " is missing")) pure (declarationSlice name commandsSource)
        assertBool (name ++ " bypasses the structured readiness refusal") (waiter `isInfixOf` body)
    assertReadinessRefusal label probe expected = do
        policy <- either (assertFailure . show) pure (withAttempts vmBootPoll 1)
        let host = HostConfig (Substrate LinuxCpu Amd64) mempty
        outcome <- try (awaitDemoReadiness policy label (const (pure probe)) host)
        case outcome of
            Left (LifecycleFailure detail) -> detail @?= expected
            Right _ -> assertFailure (label ++ " reported ready")

assertPushRetryClassifier :: IO ()
assertPushRetryClassifier = do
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

assertCanaryDigestIsPayloadHash :: IO ()
assertCanaryDigestIsPayloadHash =
    canaryBlobDigest @?= "sha256:" ++ show (Hash.hash (TextEncoding.encodeUtf8 (T.pack canaryBlobPayload)) :: Hash.Digest Hash.SHA256)

assertWorkspacesShareMemoryBound :: IO ()
assertWorkspacesShareMemoryBound = do
    outer <- requireOuterCheckout
    demoProject <- readFile' "cabal.project"
    coreProject <- readFile' (outerPath outer ["core", "cabal.project"])
    let boundLines project =
            [ line
            | line <- lines project
            , "jobs:" `isPrefixOf` line || "ghc-options: +RTS" `isInfixOf` line
            ]
    assertBool "the core workspace carries no memory bound to compare" (length (boundLines coreProject) == 2)
    boundLines demoProject @?= boundLines coreProject

assertUnresolvedCheckToolRefuses :: IO ()
assertUnresolvedCheckToolRefuses = do
    admitCheckTool Fourmolu Nothing @?= Left "check-code: fourmolu is not available"
    admitCheckTool Hlint Nothing @?= Left "check-code: hlint is not available"
    admitCheckTool Cabal Nothing @?= Left "check-code: cabal is not available"
    exe <- either (assertFailure . show) pure (mkAbsExe "/usr/bin/hlint")
    admitCheckTool Hlint (Just exe) @?= Right (absExePath exe)
    qualitySource <- readFile' "src/HostBootstrapDemo/Quality.hs"
    assertBool "the check-code tools are resolved through findExecutable" (SourceGuard.countHaskellIdentifier "findExecutable" qualitySource == 0)

assertDepartedContainerIsSkipped :: IO ()
assertDepartedContainerIsSkipped = do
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

assertDependencyLifetimeLease :: IO ()
assertDependencyLifetimeLease = do
    dependencyLifetime 0 @?= Right 1024
    dependencyLifetime (maxBound - 1024) @?= Right maxBound
    dependencyLifetime (maxBound - 1023) @?= Left "dependency lifetime overflows"
    dependencyLifetime maxBound @?= Left "dependency lifetime overflows"

assertSynchronousProbeFailure :: IO ()
assertSynchronousProbeFailure = do
    failed <- trySynchronous (ioError (userError "probe failed") :: IO ())
    fmap (const ()) failed `seq` assertBool "a synchronous exception was not converted" (either (const True) (const False) failed)
    succeeded <- trySynchronous (pure (7 :: Int))
    either (const Nothing) Just succeeded @?= Just 7
    interrupted <- try (trySynchronous (throwIO UserInterrupt :: IO ()))
    case interrupted of
        Left raised -> fromException raised @?= Just UserInterrupt
        Right other -> assertFailure ("the cancellation was swallowed: " ++ either (const "Left") (const "Right") other)

assertDirectReservationReportsUncappedDimensions :: IO ()
assertDirectReservationReportsUncappedDimensions = do
    let envelope = Context.ResourceEnvelope 6 "10GiB" "80GiB"
        decision = DirectHostWallsUnsupported envelope [ProviderCpuWall, ProviderMemoryWall, ProviderStorageWall]
    case renderDirectProviderWallDecision decision of
        Nothing -> assertFailure "direct host omitted its wall decision"
        Just report -> do
            forM_ ["outer build", "project container", "uncapped", "CPU", "memory", "storage"] $ \term ->
                assertBool ("report omitted " ++ term) (term `isInfixOf` report)
    renderDirectProviderWallDecision ProviderWallsDelegated @?= Nothing
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    let reservation = fromMaybe "" (declarationSlice "runDirectProviderReservation" commandsSource)
    assertBool
        "direct reservation does not consume the planned decision"
        ("renderDirectProviderWallDecision (provisionWallDecision provision)" `isInfixOf` reservation)

assertReachabilityRefusesAbsentFrame :: IO ()
assertReachabilityRefusesAbsentFrame =
    demoProviderReachAdmission False
        @?= Left (Step.TeardownFailed "provider reverse: managed provider frame is absent; retained children cannot be reached")

assertReachabilityAdmitsExistingFrame :: IO ()
assertReachabilityAdmitsExistingFrame =
    demoProviderReachAdmission True @?= Right ()

assertWsl2ReachabilityRequiresPreparedRoute :: IO ()
assertWsl2ReachabilityRequiresPreparedRoute = do
    demoProviderReachSteps (selectProviderKind ProviderWsl2 demoVMHandles)
        @?= Left "provider reverse: only Lima uses the demo's local reachability path"
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    forM_ ["applyCurrentUserGlobalWall", "restoreCurrentUserGlobalWall", "ApplyGlobalWslWall", "ReleaseGlobalWslWall"] $ \wallBypass ->
        SourceGuard.countHaskellIdentifier wallBypass commandsSource @?= 0

assertLimaReachabilityHasNoWall :: IO ()
assertLimaReachabilityHasNoWall = do
    case demoProviderReachSteps (selectProviderKind ProviderLima demoVMHandles) of
        Left failure -> assertFailure ("the Lima reachability plan was refused: " ++ failure)
        Right steps -> length steps @?= 1

assertProviderStopReleasedWhenStopped :: IO ()
assertProviderStopReleasedWhenStopped = do
    demoProviderStopOutcome "vm" False @?= Step.TeardownReleased
    demoProviderStopOutcome "vm" True @?= Step.TeardownFailed "provider reverse: vm still runs after its stop"
    limaListReportsRunning "{\"name\":\"vm\",\"status\":\"Running\"}\n" @?= True
    limaListReportsRunning "{\"name\":\"vm\", \"status\": \"Running\"}\n" @?= True
    limaListReportsRunning "{\"name\":\"vm\",\"status\":\"Stopped\"}\n" @?= False
    limaListReportsRunning "" @?= False

assertExistenceProbeWithoutDistributions :: IO ()
assertExistenceProbeWithoutDistributions = do
    let managed = "hostbootstrap-demo-vm"
        noDistributions = "Windows Subsystem for Linux has no installed distributions.\r\n"
    providerExistenceDecision managed WslQuietMember (ExitSuccess, managed ++ "\n", "") @?= Right True
    providerExistenceDecision managed WslQuietMember (ExitSuccess, "Ubuntu\n", "") @?= Right False
    providerExistenceDecision managed WslQuietMember (ExitFailure 1, noDistributions, "") @?= Right False
    providerExistenceDecision managed WslQuietMember (ExitFailure 1, "", noDistributions) @?= Right False
    providerExistenceDecision managed WslQuietMember (ExitFailure 1, "", "access denied")
        @?= Left ("provider existence probe failed for " ++ managed ++ " (exit 1): access denied")

assertReverseAdmitsReachabilityFirst :: IO ()
assertReverseAdmitsReachabilityFirst = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    let reverseSource = fromMaybe "" (declarationSlice "demoProviderReverse" commandsSource)
        admissionSource = maybe "" (`take` reverseSource) (substringOffset "    reversePresent provider = case" reverseSource)
        admissionStages =
            [ "if action == ReachFrame"
            , "demoProviderReachAdmission <$> substrateExists cfg provider"
            , "either pure (const (reversePresent provider)) admission"
            ]
    offsets <- maybe (assertFailure "provider reachability bypasses absent-frame admission") pure (traverse (`substringOffset` admissionSource) admissionStages)
    assertBool "provider admission stages are out of order" (and (zipWith (<) offsets (drop 1 offsets)))
    forM_ ["runEffectsBestEffort", "substrateWait", "discoverStrongProviderBackend"] $ \effect ->
        assertBool ("provider effect precedes admission: " ++ effect) (not (effect `isInfixOf` admissionSource))

assertClusterActionAdmitsDependencyKeys :: IO ()
assertClusterActionAdmitsDependencyKeys = do
    let providerKey = "core:deploy-vm"
        shareKey = "core:copy-source"
    clusterDependencyAdmission False [providerKey, shareKey] @?= Right ()
    clusterDependencyAdmission False [providerKey]
        @?= Left "cluster reconcile: the exact provider share is absent from the cluster node's admitted prefix"
    clusterDependencyAdmission False [shareKey]
        @?= Left "cluster reconcile: the exact provider is absent from the cluster node's admitted prefix"
    clusterDependencyAdmission False []
        @?= Left "cluster reconcile: the exact provider is absent from the cluster node's admitted prefix"
    clusterDependencyAdmission True [providerKey] @?= Right ()
    clusterDependencyAdmission True []
        @?= Left "cluster reconcile: the exact provider is absent from the cluster node's admitted prefix"

assertClusterActionStageOrder :: IO ()
assertClusterActionStageOrder = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    adopter <- maybe (assertFailure "deployKindAction is not a top-level declaration") pure (declarationSlice "deployKindAction" commandsSource)
    let stages =
            [ "demoClusterBudgetPlan projectCfg (stepExecutionFrame execution)"
            , "withFreshCarriedRunningProviderDependency"
            , "withExecutionClusterBudget execution plannedProvider"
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
    assertBool "the VM provider route is absent" ("providerKey = clusterProviderDependencyKey" `isInfixOf` adopter && "runtime://provider/demo-vm-readiness" `isInfixOf` adopter)
    assertBool "the Direct provider route is absent" ("providerKey = clusterProviderDependencyKey" `isInfixOf` adopter && "runtime://provider/demo-direct-readiness" `isInfixOf` adopter)
    assertBool "the adopted action still calls the compatibility cluster mutator" (not ("clusterCreate cfg" `isInfixOf` adopter))
    assertBool "the adopted action independently derives a descriptive cluster slice" (not ("clusterSliceOfBudget" `isInfixOf` commandsSource))

assertHostClientsOpenSemanticExposure :: IO ()
assertHostClientsOpenSemanticExposure = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    let adopters =
            [ ("deployObjectStoreAction stepCfg execution", "deploy-object-store", "object-store")
            , ("deployRegistryAction stepCfg execution", "deploy-registry", "registry")
            , ("pushImageAction stepCfg execution", "push-image", "registry")
            , ("exposeAction stepCfg execution", "expose-port", "web")
            ]
    mapM_ (assertAdopterOpensSemanticExposure commandsSource) adopters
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
    hostClusterStateDirectory (demoAuthoredScopeProjection hostCfg) @?= "/var/tmp/hostbootstrap-demo-data/cluster/kind/state"
    assertBool "the host accelerator still expects the child cluster package to survive handoff" (not ("withDemoServiceExposure" `isInfixOf` take 5000 hostAction))
    assertBool "the host accelerator does not consume the freshly observed port" ("withHostAcceleratorExposure projectCfg execution" `isInfixOf` take 5000 hostAction && "show hostPort" `isInfixOf` take 5000 hostAction)
  where
    assertAdopterOpensSemanticExposure commandsSource (function, nonce, service) = do
        let body = fromMaybe "" (declarationSlice (takeWhile (/= ' ') function) commandsSource)
            extracted = concatMap (\helper -> fromMaybe "" (declarationSlice helper commandsSource)) (extractedHelpers (takeWhile (/= ' ') function))
            exactOpen = "withDemoServiceExposure stepCfg execution"
            semanticSelection = "\"" ++ nonce ++ "\" \"" ++ service ++ "\""
            scanned = take 5000 body ++ extracted
        assertBool (function ++ " does not open the exact cluster package") (exactOpen `isInfixOf` take 5000 body)
        assertBool (function ++ " does not select its semantic service") (semanticSelection `isInfixOf` take 5000 body)
        assertBool (function ++ " constructs a fixed local endpoint") (not ("127.0.0.1:" `isInfixOf` scanned || "localhost:" `isInfixOf` scanned))
    extractedHelpers name = case name of
        "deployObjectStoreAction" -> ["installObjectStore"]
        "deployRegistryAction" -> ["deployExposedRegistry"]
        _ -> []

assertChartActionConsumesClusterPackage :: IO ()
assertChartActionConsumesClusterPackage = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    let adopterTail = fromMaybe "" (declarationSlice "deployChartAction" commandsSource)
        adopter = maybe adopterTail (`take` adopterTail) (substringOffset "{- | The accelerator hub" adopterTail)
        stages =
            [ "stepExecutionPreparedGate execution"
            , "prepareDemoServiceActivation Nothing scope projectCfg execution"
            , "withNodeResourceOfKind execution ClusterResourceKind demoClusterResourceKey"
            , "withNodeChartWorkloadResource execution"
            , "withExecutionClusterBudget execution provider providerKey cluster budgetShape"
            , "withMatchingChartWorkloadDeclaration chart cluster workloads partition"
            , "withFreshClusterRuntimeDependency execution"
            , "withPreparedActivatedChartWorkload binding chart cluster readiness execution values activationRevision gate"
            , "runChartWorkloadCall Nothing"
            ]
    offsets <- maybe (assertFailure "the exact chart adopter lost a required stage") pure (traverse (`substringOffset` adopter) stages)
    assertBool "chart adoption stages are out of order" (and (zipWith (<) offsets (drop 1 offsets)))
    assertBool "the chart adopter still calls the compatibility mutator" (not ("deployChart cfg" `isInfixOf` adopter))
    assertBool "the chart adopter still applies a caller-built ConfigMap" (not ("runOrDieStdin cfg Kubectl [\"apply\"" `isInfixOf` adopter))
    let declarationTail = fromMaybe "" (declarationSlice "declaredChartStep" commandsSource)
        declaration = take 2800 declarationTail
        declarationShape = unwords (words declaration)
    assertBool "the chart declaration does not derive its exact service activation frame" ("serviceFrame = snd (renderServiceConfigForContext cfg (context cfg))" `isInfixOf` declaration)
    assertBool "the exact service activation frame is absent from the chart resource declaration" ("(Step.ActivationFrame serviceFrame) (Step.ServiceRole \"web\")" `isInfixOf` declarationShape)
    assertBool
        "the chart resource is missing its pending effect declaration"
        ("Step.declaresEffectPreflight pendingReconcileEffects $ Step.declaresChartWorkloadResource" `isInfixOf` declarationShape)

assertReverseAuthenticatesChartOwnership :: IO ()
assertReverseAuthenticatesChartOwnership = do
    outer <- requireOuterCheckout
    commandSource <- readFile' (outerPath outer ["core", "hostbootstrap-core", "src", "HostBootstrap", "Command.hs"])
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

assertReverseReleasesRelayFirst :: IO ()
assertReverseReleasesRelayFirst = do
    outer <- requireOuterCheckout
    coreSource <- readFile' (outerPath outer ["core", "hostbootstrap-core", "src", "HostBootstrap", "Command.hs"])
    childSource <- readFile' (outerPath outer ["core", "hostbootstrap-core", "src", "HostBootstrap", "Command", "Child", "Reverse.hs"])
    demoSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    let coreReverse = maybe "" (`drop` coreSource) (substringOffset "runProductionTeardown root validated ctx cfg verb = do" coreSource)
        coreRelease = maybe "" (`drop` coreSource) (substringOffset "releaseRetainedClusterLifecycle cfg plan = do" coreSource)
        directReverse = maybe "" (`drop` demoSource) (substringOffset "demoDirectDataRootReverse profile root _cfg _action" demoSource)
        ordered body first second = case (substringOffset first body, substringOffset second body) of
            (Just left, Just right) -> left < right
            _ -> False
    assertBool "core reverse does not enter retained ownership release" ("releaseRetainedClusterLifecycle cfg (planForRoot root ctx)" `isInfixOf` coreReverse)
    assertBool "core reverse does not release exposure before retained cluster ownership" (ordered coreRelease "releaseRecordedClusterExposure cfg plan" "releaseRetainedCluster cfg (retainedClusterProjection plan)")
    assertBool "child reverse does not release exposure before retained cluster ownership" (ordered childSource "releaseRecordedClusterExposureFenced host plan gate" "releaseRetainedClusterFenced host plan gate")
    assertBool "the Direct reverse callback that re-entered the project image survives" (not ("demoDirectClusterReverseAt" `isInfixOf` demoSource))
    assertBool "direct reverse no longer bypasses retained ownership with raw kind" (not ("directClusterTeardownArgs" `isInfixOf` directReverse))

assertPristineGuestSetupOrder :: IO ()
assertPristineGuestSetupOrder = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    let bootstrapTail = fromMaybe "" (declarationSlice "runVmBootstrap" commandsSource)
        bootstrap = maybe bootstrapTail (`take` bootstrapTail) (substringOffset "reportGuestBootstrap outcome" bootstrapTail)
        stages =
            [ "stageSource vmReady cfg provider"
            , "streamVMConfig vmReady cfg provider parentCfg ctx"
            , "mkGuestBootstrapTarget"
            , "runGuestBootstrap cfg (providerLiftContext provider) bootstrapTarget"
            , "install the verification key and sibling vm-orchestrator-1 config beside the bootstrapped binary"
            ]
        dockerInstall = maybe "" (\slice -> maybe slice (`take` slice) (substringOffset "{- | The plan's @core:build-image@ node" slice)) (declarationSlice "runVmDockerInstall" commandsSource)
    offsets <- maybe (assertFailure "the guest setup lost a required bootstrap/delivery stage") pure (traverse (`substringOffset` bootstrap) stages)
    assertBool "guest bootstrap and post-bootstrap delivery are out of order" (and (zipWith (<) offsets (drop 1 offsets)))
    assertBool "guest setup still carries a manual ghcup installer" (not ("get-ghcup.haskell.org" `isInfixOf` bootstrap))
    assertBool "guest setup still carries a manual pipx project install" (not ("pipx install --force" `isInfixOf` bootstrap))
    assertBool "guest Docker install does not provide the authenticated-build frontend" (["sudo", "env", "DEBIAN_FRONTEND=noninteractive", "apt-get", "install", "-y", "-qq", "docker.io", "docker-buildx", "acl"] `elem` installDockerCommands ProviderLima "/repo" "guest" && "installDockerCommands (providerKind provider) vmRepoRoot guestUser" `isInfixOf` dockerInstall)
    assertBool "the bootstrap node still installs Docker" (not ("installDockerCommands" `isInfixOf` bootstrap))

assertVmDockerDaemonIsPlanned :: IO ()
assertVmDockerDaemonIsPlanned = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    let chainSource = fromMaybe "" (declarationSlice "demoVmBackedStackAt" commandsSource)
        build = fromMaybe "" (declarationSlice "runVmImageBuild" commandsSource)
        buildSignature = fromMaybe "" (declarationSlice "buildProjectImage" commandsSource)
        nodes =
            [ "runVmBootstrap cfg"
            , "ensureStep \"docker\""
            , "buildImageStep"
            , "runCopySource root shareDescription aliasDescription cfg"
            ]
    offsets <- maybe (assertFailure "the VM chain lost a bootstrap, docker, or image-build node") pure (traverse (`substringOffset` chainSource) nodes)
    assertBool "the docker node and image build are not between bootstrap and copy-source in order" (and (zipWith (<) offsets (drop 1 offsets)))
    demoDockerResourceKey @?= "core:ensure-docker"
    forM_ ["withNodeResourceOfKind execution DockerResourceKind demoDockerResourceKey", "withCarriedManagedResourceOfKind execution docker", "withPlanProbe DockerDaemonProbe", "awaitManagedPlanReady dockerPoll"] $ \required ->
        assertBool ("the image build node lost " ++ required) (required `isInfixOf` build)
    let install = fromMaybe "" (declarationSlice "runVmDockerInstall" commandsSource)
        acquisition = ["readDockerDaemon", "withPreparedDockerDaemon", "installDockerCommands", "readDockerDaemon", "settleDockerDaemon", "carryManagedResourceSettlement execution managed receipt dockerDaemonResourceAdapter"]
        inOrder _ [] = True
        inOrder rest (wanted : more) = case substringOffset wanted rest of
            Nothing -> False
            Just at -> inOrder (drop (at + length wanted) rest) more
    assertBool "the install node does not read the daemon's start around the install and carry the settlement" (inOrder install acquisition)
    assertBool "the install node declares no effect preflight" ("declaresEffectPreflight pendingReconcileEffects $\n        ensureStep \"docker\"" `isInfixOf` chainSource)
    assertBool "buildProjectImage does not take the plan-indexed Docker Ready" ("Ready scope planId dockerId DockerResource DockerDaemonReady" `isInfixOf` take 400 buildSignature)
    assertBool "a non-authorizing Docker observation survives" (not ("DockerDaemon\n" `isInfixOf` commandsSource) && not ("ObservedReady DockerDaemon" `isInfixOf` commandsSource))
    -- the key the build names is the key core gives the ensure-docker node, which precedes the image build in the plan
    forM_ [Substrate LinuxCpu Amd64, Substrate WindowsCpu Amd64] $ \substrate -> do
        admitted <- demoPlanOnHost substrate
        forM_ admitted assertDockerNodePrecedesImageBuild
  where
    assertDockerNodePrecedesImageBuild plan = do
        let kinds = [(Step.operationKeyText (Step.stepOperationKey step), stepKindName (stepKind step)) | step <- NonEmpty.toList (stepPlanSteps plan)]
            position key = findIndex ((== key) . fst) kinds
        assertBool "the demo's Docker resource key is not an ensure-docker node's operation key" (T.unpack demoDockerResourceKey `elem` map fst kinds)
        case (position (T.unpack demoDockerResourceKey), findIndex ((== "build-image") . snd) kinds) of
            (Just dockerAt, Just buildAt) -> assertBool "the Docker node does not precede the image build" (dockerAt < buildAt)
            _ -> assertFailure "the plan lacks a Docker node or an image-build node"

assertVmDeploymentSettlesBeforeRegistration :: IO ()
assertVmDeploymentSettlesBeforeRegistration = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    let backendSource =
            fromMaybe "" (declarationSlice "demoVmBackendSpec" commandsSource)
        adopterSource =
            fromMaybe "" (declarationSlice "runExactVmProvider" commandsSource)
                ++ fromMaybe "" (declarationSlice "runDemoVmProviderNode" commandsSource)
                ++ fromMaybe "" (declarationSlice "runDemoProviderReadiness" commandsSource)
        exactCallsite =
            [ "stepExecutionPreparedGate execution"
            , "operation = stepExecutionOperationKey execution"
            , "withNodeResourceOfKind execution ProviderResourceKind operation"
            , "withNodeObservedResource execution planned"
            , "withPreparedProviderProvision execution"
            , "runDemoVmProvision kind backend preparedProvision"
            , "provision >>= settleProviderProvision Nothing preparedProvision"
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
    assertBool
        "the WSL2 provision does not use its prepared wall adapter"
        ("runDemoVmProvision ProviderWsl2 backend prepared = runWsl2ProviderProvisionCall backend prepared" `isInfixOf` commandsSource)
    vmAction <- maybe (assertFailure "runVmUp is not a top-level declaration") (pure . SourceGuard.haskellTokens) (declarationSlice "runVmUp" commandsSource)
    assertBool
        "WSL2 must enter the exact provider adopter"
        (["ProviderWsl2", "->", "do", "discloseWslShutdown", "runExactVmProvider"] `isInfixOf` vmAction)
    forM_ ["runEffects", "runOrDie", "planProviderProvision", "applyCurrentUserGlobalWall"] $ \unprepared ->
        assertBool ("VM provisioning calls " ++ unprepared ++ " outside the prepared provider") (unprepared `notElem` vmAction)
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

assertIncusReverseReentersOwnership :: IO ()
assertIncusReverseReentersOwnership = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    let reverseSource = fromMaybe "" (declarationSlice "demoProviderReverse" commandsSource)
        fromIncusHelpers = maybe "" (`drop` reverseSource) (substringOffset "reverseIncus name durableRoot" reverseSource)
        incusHelpers = maybe fromIncusHelpers (`take` fromIncusHelpers) (substringOffset "deleteProvider provider name envelope" fromIncusHelpers)
    assertBool "the Incus arm no longer enters the retained-provider helper" $
        "ProviderIncus -> withAuthoredHostDurableRoot projectCfg (reverseIncus name)" `isInfixOf` reverseSource
    assertBool "Incus reverse lost strong-backend discovery" ("discoverStrongProviderBackend cfg backendSpec" `isInfixOf` reverseSource)
    assertBool "Incus destroy bypasses retained ownership" ("runRetainedProviderDelete backend" `isInfixOf` reverseSource)
    assertBool "Incus down bypasses retained ownership" ("runRetainedProviderStop backend" `isInfixOf` reverseSource)
    assertBool
        "the Incus branch slice no longer reaches the retained delete it guards"
        ("runRetainedProviderDelete backend" `isInfixOf` incusHelpers)
    assertBool
        "Incus reverse still reaches the raw provider delete plan"
        (not ("planProviderDelete" `isInfixOf` incusHelpers))

assertDirectReservationSettlesBeforeConsumers :: IO ()
assertDirectReservationSettlesBeforeConsumers = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    let bootstrapSource =
            (fromMaybe "" (declarationSlice "runDirectProviderReservation" commandsSource))
        adopterSource =
            (fromMaybe "" (declarationSlice "runExactDirectProvider" commandsSource))
        directHostBootstrapSource = fromMaybe "" (declarationSlice "runDirectHostBootstrap" commandsSource)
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
            && "runEnsure EnsureCuda.reconciler" `isInfixOf` directHostBootstrapSource
        )
    assertBool
        "the Direct package route is no longer the fixed invocation-local readiness route"
        ("\"runtime://provider/demo-direct-readiness\"" `isInfixOf` adopterSource)
    assertBool
        "the Direct adopter reconstructed an operation-name fallback"
        (not ("withNodeResourceOfKind execution ProviderResourceKind \"" `isInfixOf` adopterSource))

assertCopySourceKeepsShareLexical :: IO ()
assertCopySourceKeepsShareLexical = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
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
    directPlan <- withDemoRoot (\root -> pure (expectPlan (demoPlanSteps (Substrate LinuxGpu Amd64) root hostCfg)))
    forM_ vmPlans $ \vmPlan ->
        assertBool
            "the VM topology does not contain exactly one copy-source action"
            (length (copySourceActions vmPlan) == 1)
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
        "copy-source re-mints the ephemeral provider witness only after the share settles"
        ( case (substringOffset "runExactVmShare projectCfg cfg execution durableShare" copySourceBody, substringOffset "mintVmProviderWitness cfg sp" copySourceBody) of
            (Just shareOffset, Just witnessOffset) -> shareOffset < witnessOffset
            _ -> False
        )
  where
    copySourceActions plan = filter ((== "copy-source") . stepKindName . stepKind) (NonEmpty.toList (stepPlanSteps plan))

assertCopySourceSettlesAliasByOneRoute :: IO ()
assertCopySourceSettlesAliasByOneRoute = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    start <- maybe (assertFailure "copy-source declaration is absent") pure (substringOffset "runCopySource ::" commandsSource)
    let copySourceTail = drop start commandsSource
    end <- maybe (assertFailure "provider-witness declaration is absent") pure (substringOffset "mintVmProviderWitness ::" copySourceTail)
    let body = take end copySourceTail
    length (filter (isPrefixOf "runExactVmShare") (tails body)) @?= 1
    assertBool "copy-source has a common VM route" (not ("providerKind" `isInfixOf` body))
    forM_ ["reconcileShippedDurableAlias", "reconcileDurableShare"] $ \retired ->
        assertBool ("copy-source retained " <> retired) (not (retired `isInfixOf` commandsSource))
    adopter <- maybe (assertFailure "runExactVmShare is not a top-level declaration") pure (declarationSlice "runExactVmShare" commandsSource)
    let observeAlias =
            "case aliasResult of Left providerFailure -> failLifecycle (show providerFailure) "
                ++ "Right (Left aliasFailure) -> pure (Left aliasFailure) "
                ++ "Right (Right _settledAlias) -> carryAndRegisterShare managedShare"
    assertBool "only a settled alias can carry and register share readiness" $
        SourceGuard.haskellTokens observeAlias `isInfixOf` SourceGuard.haskellTokens adopter

assertGuestAliasSettlesInsideContinuation :: IO ()
assertGuestAliasSettlesInsideContinuation = do
    mapM_ assertGuestAliasReverseRetained [Substrate LinuxCpu Amd64, Substrate AppleSilicon Arm64, Substrate WindowsCpu Amd64, Substrate WindowsGpu Amd64]
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    let adopterSource =
            fromMaybe "" (declarationSlice "runExactVmShare" commandsSource)
    assertBool
        "copy-source no longer declares its exact guest-alias projection"
        ("\"core:deploy-vm/core:copy-source/guest-alias\"" `isInfixOf` commandsSource)
    assertBool
        "the exact alias does not retain the stable path and provider-selected target"
        ("mkGuestAliasSpec (scopeGuestAliasTarget scope) (hpsGuestPath durableShare)" `isInfixOf` adopterSource)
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
            == ["sudo", "find", "/var/tmp/demo data/", "-mindepth", "1", "!", "-type", "l", "-exec", "chmod", "a+rwX", "--", "{}", "+"]
            && "guestShareRestoreCommand (scopeGuestAliasTarget authoredScope)" `isInfixOf` commandsSource
            && not ("sudo chmod -R a+rwX" `isInfixOf` commandsSource)
        )
    let readinessSource =
            fromMaybe "" (declarationSlice "awaitDurableShareMounted" commandsSource)
    assertBool
        "share readiness can be forged by a writable guest-local directory"
        ( all
            (`isInfixOf` readinessSource)
            [ "TIO.writeFile hostProbe nonce"
            , "shareReadinessLeaves (hpsGuestPath share) guestProbe guestReturn"
            , "guestProbe"
            , "guestReturn"
            , "TIO.readFile hostReturn"
            , "observed == nonce"
            , "`finally` cleanup"
            ]
        )
    assertBool
        "share readiness retained the old guest-writable-only success path"
        (not ("shareReadinessCommand" `isInfixOf` readinessSource))
  where
    assertGuestAliasReverseRetained substrate = do
        admitted <- withDemoRoot (\root -> admitPlanOnHost substrate (demoPlanSteps substrate root hostCfg))
        forM_ admitted assertCopySourceReverseRetainsAlias
    assertCopySourceReverseRetainsAlias plan =
        case [reverseAction | step <- NonEmpty.toList (stepPlanSteps plan), stepKindName (stepKind step) == "copy-source", Just reverseAction <- [Step.stepReverse step]] of
            [reverseAction] -> do
                outcome <- reverseAction (error "alias retention must not inspect a host configuration or perform guest effects") Step.RetainResource
                outcome @?= Step.TeardownForeignRetained "the owned guest alias persists across provider stop/restart"
            _ -> assertFailure "the VM plan must retain exactly one guest-alias reverse adapter"

assertDaemonClaimsAreStoreEntries :: IO ()
assertDaemonClaimsAreStoreEntries = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    -- The run-ownership module records, in its own header, that it
    -- exists to replace a bare directory-creation lock: a hard kill
    -- skips the finally, the directory outlives its holder, and every
    -- later run refuses with a message naming a directory an operator
    -- must delete. Both of the demo's claims were that lock.
    assertBool
        "the lifecycle operation is not an OS-released store entry"
        ( "withHostAcceleratorDaemonOperation ctx action =" `isInfixOf` commandsSource
            && "withProtectedEntry store (\\session -> Right <$> tryIOError (action session))"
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

assertRegistryPlanConsumesResolvedExposure :: IO ()
assertRegistryPlanConsumesResolvedExposure = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    assertBool
        "the demo registry plan is not projected from the exact runtime exposure"
        ( "demoRegistryPlan = registryPlanFromExposure . resolvedLocalExposure" `isInfixOf` commandsSource
            && "registryConfigYaml plan" `isInfixOf` commandsSource
            && "blobRouteObservation plan resolved" `isInfixOf` commandsSource
            && "settleBlobRoute plan observation" `isInfixOf` commandsSource
        )
    objectStoreClusterEndpoint @?= "object-store.default.svc:9000"

assertUploadSessionLocationResolves :: IO ()
assertUploadSessionLocationResolves = do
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

assertLinuxGpuSelectsNvkindChain :: IO ()
assertLinuxGpuSelectsNvkindChain = do
    plan <- withDemoRoot (\root -> pure (expectPlan (demoPlanSteps (Substrate LinuxGpu Amd64) root hostCfg)))
    let steps = NonEmpty.toList (stepPlanSteps plan)
    map frameId (NonEmpty.toList (chainFrames plan)) @?= ["host-orchestrator-0", "vm-project-container-1"]
    map (stepKindName . stepKind) steps
        @?= [ "deploy-vm"
            , "build-image"
            , "context-init"
            , "direct-data-root"
            , "deploy-kind"
            , "deploy-object-store"
            , "deploy-registry"
            , "push-image"
            , "deploy-chart"
            , "expose-port"
            , "deploy-accelerator-daemon"
            ]
    assertBool "direct chain names nvkind" ("nvkind" `isInfixOf` renderChainPlan plan)

assertContextSelectsClusterDriver :: IO ()
assertContextSelectsClusterDriver = do
    let directCtx = Context.deriveLinuxGpuContainerContext (context hostCfg) "/workspace/demo"
        vmCtx = Context.deriveVMContextWithProvider Context.IncusVMProvider (context hostCfg) "/vm/demo"
        ordinaryCtx = Context.deriveContainerContext vmCtx "/workspace/demo"
    clusterDriver (containerPlan (scopeIn hostCfg directCtx)) @?= NvkindDriver
    clusterConfigFile (containerPlan (scopeIn hostCfg directCtx)) @?= Just "nvkind-in-cluster.yaml"
    clusterDriver (containerPlan (scopeIn hostCfg ordinaryCtx)) @?= KindDriver
    clusterConfigFile (containerPlan (scopeIn hostCfg ordinaryCtx)) @?= Just "kind.yaml"

assertPlanProjectionYieldsScopePaths :: IO ()
assertPlanProjectionYieldsScopePaths = do
    runKey <- either assertFailure pure (mkHarnessRunKey "run-42")
    let ctx = Context.deriveContainerContext (Context.deriveVMContextWithProvider Context.IncusVMProvider (context hostCfg) "/vm/demo") "/workspace/demo"
        harnessCfg = hostCfg{runProfile = HarnessRun runKey, context = ctx}
        productionCfg = hostCfg{context = ctx}
        digestOf cfg = childConfigDigest (TextEncoding.encodeUtf8 (DemoConfig.renderProjectConfig cfg <> "\n"))
    production <- either assertFailure pure (demoScopeProjection (digestOf productionCfg) productionCfg)
    harness <- either assertFailure pure (demoScopeProjection (digestOf harnessCfg) harnessCfg)
    scopeClusterProfile production @?= Production
    scopeClusterProfile harness @?= fixtureHarnessProfile "run-42"
    clusterName (containerPlan production) @?= "hostbootstrap-demo"
    clusterName (containerPlan harness) @?= "hostbootstrap-demo-test-run-42"
    scopeHostDurableRoot production @?= "/workspace/demo/.data"
    scopeHostDurableRoot harness @?= "/workspace/demo/.test_data/run-42"
    map scopeGuestAliasTarget [production, harness] @?= replicate 2 durableDockerHostPath
    map scopeInNodePath [production, harness] @?= replicate 2 demoInNodeDurablePath
    -- the cluster the projection names is the one the plan declares for its probe
    let Step.ClusterObjectProbeDescription _ declaredCluster _ _ _ = demoClusterObjectDescription harness ""
    declaredCluster @?= T.pack (clusterName (containerPlan harness))
    -- a projection requested for another scope than the retained plan's refuses
    assertBool "a Production configuration was admitted under a Harness plan's digest" (isLeft (demoScopeProjection (digestOf harnessCfg) productionCfg))
    assertBool "a Harness configuration was admitted under a Production plan's digest" (isLeft (demoScopeProjection (digestOf productionCfg) harnessCfg))

assertClusterSliceIsEnvelopeLessOverhead :: IO ()
assertClusterSliceIsEnvelopeLessOverhead = do
    let frameText = "vm-project-container-2"
        gib = 1024 ^ (3 :: Integer) :: Integer
    planned <- either assertFailure pure (demoClusterBudgetPlan hostCfg frameText)
    let slice = clusterBudgetPlanSlice planned
    (budgetCpu slice, budgetMemoryBytes slice, budgetStorageBytes slice) @?= (5, 9 * gib, 78 * gib)
    -- the plan authoring path declares the key and digest that same derivation yields
    case Step.stepChartWorkloadResourceDeclarations (declaredChartStep linuxSubstrate hostCfg (StepFrame (T.unpack frameText) "Container")) of
        [declaration] -> do
            Step.chartDeclarationWorkloadKey declaration @?= Step.WorkloadKey (clusterBudgetPlanWorkloadKey planned)
            Step.chartDeclarationWorkloadDigest declaration @?= Step.WorkloadDigest (clusterBudgetPlanWorkloadDigest planned)
        other -> assertFailure ("expected one chart declaration, got " <> show (length other))
    assertBool "the declared digest is not bare-hex SHA-256" (T.length (clusterBudgetPlanWorkloadDigest planned) == 64 && T.all (`elem` ("0123456789abcdef" :: String)) (clusterBudgetPlanWorkloadDigest planned))

assertClusterBudgetRefusesOverflow :: IO ()
assertClusterBudgetRefusesOverflow = do
    small <- either assertFailure pure (DemoConfig.mkResources 1 "4GiB" "40GiB")
    demoClusterBudgetPlan hostCfg{resources = small} "vm-project-container-2" @?= Left (show (WorkloadOverflow "cpu" 2 1))

assertDeployKindNamesNoActionSlice :: IO ()
assertDeployKindNamesNoActionSlice = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    adopter <- maybe (assertFailure "deployKindAction is not a top-level declaration") pure (declarationSlice "deployKindAction" commandsSource)
    assertBool "deployKindAction names withActionResourceSlice" (not ("withActionResourceSlice" `isInfixOf` adopter))
    assertBool "the demo names withActionResourceSlice" (not ("withActionResourceSlice" `isInfixOf` commandsSource))

assertManifestsRenderInNodePath :: IO ()
assertManifestsRenderInNodePath = do
    scope <- either assertFailure pure (demoOwnedScopeProjection hostCfg)
    values <- either assertFailure pure (chartValues linuxSubstrate scope hostCfg)
    assertBool "the chart values omit the in-node durable path" (("nodePath: \"" <> scopeInNodePath scope <> "\"") `isInfixOf` ByteString8.unpack values)
    let moved = acceleratorDaemonManifest "/var/lib/moved-node-data" False "daemon-3" "activation-7" "config"
    assertBool "the daemon manifest ignores the supplied in-node path" (all (`isInfixOf` moved) ["path: /var/lib/moved-node-data/activation/revisions", "path: /var/lib/moved-node-data/service-authority", "value: /var/lib/moved-node-data"])
    assertBool "the daemon manifest kept the fixed in-node literal" (not (demoInNodeDurablePath `isInfixOf` moved))

assertAuthoredProjectionIsDigestChecked :: IO ()
assertAuthoredProjectionIsDigestChecked = do
    runKey <- either assertFailure pure (mkHarnessRunKey "run-42")
    let ctx = Context.deriveContainerContext (Context.deriveVMContextWithProvider Context.IncusVMProvider (context hostCfg) "/vm/demo") "/workspace/demo"
        harnessCfg = hostCfg{runProfile = HarnessRun runKey, context = ctx}
        digestOf cfg = childConfigDigest (TextEncoding.encodeUtf8 (DemoConfig.renderProjectConfig cfg <> "\n"))
    forM_ [hostCfg, harnessCfg] $ \cfg -> do
        checked <- either assertFailure pure (demoScopeProjection (digestOf cfg) cfg)
        demoAuthoredScopeProjection cfg @?= checked
    scopeClusterProfile (demoAuthoredScopeProjection harnessCfg) @?= fixtureHarnessProfile "run-42"

assertNoConsumerReadsProfileOutsideProjection :: IO ()
assertNoConsumerReadsProfileOutsideProjection = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    assertBool "Commands.hs names clusterProfileOf" (not ("clusterProfileOf" `isInfixOf` commandsSource))
    assertBool "Commands.hs names the guest alias literal" (not ("durableDockerHostPath" `isInfixOf` commandsSource))
    assertBool "Commands.hs names the in-node durable literal" (not ("/var/lib/hostbootstrap-demo-data" `isInfixOf` commandsSource))
    assertBool "Commands.hs creates a host durable root without the scope agreement" (not ("ensureProfileDataPath" `isInfixOf` commandsSource))
    -- a declaration that holds a step execution reads the digest-checked projection, never the authoring one
    forM_
        [ "runVmUp"
        , "runCopySource"
        , "runExactVmShare"
        , "runExactVmProvider"
        , "runDirectProviderReservation"
        , "runExactDirectProvider"
        , "withDemoResolvedExposure"
        , "withHostAcceleratorExposure"
        , "startHostAcceleratorDaemonAction"
        , "prepareDemoServiceActivationFor"
        , "deployKindAction"
        , "deployChartAction"
        ]
        (assertReadsCheckedProjection commandsSource)
  where
    assertReadsCheckedProjection commandsSource name = do
        body <- maybe (assertFailure (name <> " is not a top-level declaration")) pure (declarationSlice name commandsSource)
        assertBool (name <> " reads the authoring-time projection") (not ("demoAuthoredScopeProjection" `isInfixOf` body || "authoredProfile" `isInfixOf` body))

assertReadbackDiagnosticsUseInNodePath :: IO ()
assertReadbackDiagnosticsUseInNodePath = do
    let rendered = show (map snd (durableReadbackDiagnostics "node" "/root" "/moved/node/path"))
    assertBool "the diagnostics ignore the supplied in-node path" ("/moved/node/path/web/marker" `isInfixOf` rendered && "/moved/node/path" `isInfixOf` rendered)
    assertBool "the diagnostics kept the fixed in-node literal" (not (demoInNodeDurablePath `isInfixOf` rendered))

assertEverySelectableTemplateIsShipped :: IO ()
assertEverySelectableTemplateIsShipped = do
    -- The project owns the choice, so the project owes the proof that
    -- each answer resolves. Core resolves no template at all, which is
    -- why a missing file here can no longer hide behind a default.
    let directCtx = Context.deriveLinuxGpuContainerContext (context hostCfg) "/workspace/demo"
        vmCtx = Context.deriveVMContextWithProvider Context.IncusVMProvider (context hostCfg) "/vm/demo"
        inClusterCtx = Context.deriveContainerContext vmCtx "/workspace/demo"
        wslVmCtx = Context.deriveVMContextWithProvider Context.Wsl2VMProvider (context hostCfg) "/vm/demo"
        hostResidentCtx = Context.deriveContainerContext wslVmCtx "/workspace/demo"
        selected ctx = clusterConfigFile (containerPlan (scopeIn hostCfg ctx))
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

assertTopologiesAuthorDistinctProviderResources :: IO ()
assertTopologiesAuthorDistinctProviderResources = do
    vmPlans <- demoPlanOnHost (Substrate LinuxCpu Amd64)
    directPlan <- withDemoRoot (\root -> pure (expectPlan (demoPlanSteps (Substrate LinuxGpu Amd64) root hostCfg)))
    let declarations plan =
            [ (frameId (stepFrame step), providerResourceDeclarationTargetsChild declaration)
            | step <- NonEmpty.toList (stepPlanSteps plan)
            , declaration <- stepProviderResourceDeclarations step
            ]
    forM_ vmPlans $ \vmPlan -> declarations vmPlan @?= [("host-orchestrator-0", True)]
    declarations directPlan @?= [("host-orchestrator-0", False)]

assertVmProviderProbesRetainRoot :: IO ()
assertVmProviderProbesRetainRoot = withDemoRoot assertProbesRetainRoot
  where
    descriptionsOf plan =
        [ probe
        | step <- NonEmpty.toList (stepPlanSteps plan)
        , probe <- Step.stepProviderProbeDescriptions step
        ]
    assertProbesRetainRoot root = do
        let descriptions substrate = descriptionsOf (expectPlan (demoPlanSteps substrate root hostCfg))
            durable = profileDataPath (clusterProfileOf hostCfg) (canonicalProjectRootPath root)
        incus <- admitPlanOnHost (Substrate LinuxCpu Amd64) (demoPlanSteps (Substrate LinuxCpu Amd64) root hostCfg)
        forM_ incus (assertIncusProbeRetainsRoot root durable)
        apple <- admitPlanOnHost (Substrate AppleSilicon Arm64) (demoPlanSteps (Substrate AppleSilicon Arm64) root hostCfg)
        forM_ apple $ \plan -> case descriptionsOf plan of
            [Step.LimaProviderProbe _ _ _ _ host _] -> host @?= durable
            probes -> assertFailure ("unexpected Lima provider probe: " ++ show probes)
        case descriptions (Substrate WindowsCpu Amd64) of
            [Step.Wsl2ProviderProbe _ _ _ _ host _] -> host @?= durable
            probes -> assertFailure ("unexpected WSL2 provider probe: " ++ show probes)
    assertIncusProbeRetainsRoot root durable plan = case descriptionsOf plan of
        [probe@(Step.IncusProviderProbe _ _ _ stateRoot _ _ _)] -> do
            stateRoot @?= durable </> ".provider-state"
            route <- maybe (assertFailure "missing VM descent") pure (frameDescent "host-orchestrator-0" plan)
            admitDemoVmProviderDescription hostCfg route (canonicalProjectRootPath root) (Just probe) @?= Right probe
            assertBool "a changed provider root was accepted" $
                isLeft (admitDemoVmProviderDescription hostCfg route (canonicalProjectRootPath root </> "other") (Just probe))
            assertBool "a missing provider description was accepted" $
                isLeft (admitDemoVmProviderDescription hostCfg route (canonicalProjectRootPath root) Nothing)
        probes -> assertFailure ("unexpected Incus provider probe: " ++ show probes)

assertCopySourceShareDeclaration :: IO ()
assertCopySourceShareDeclaration = withDemoRoot assertSharesDeclaredUnderRoot
  where
    assertSharesDeclaredUnderRoot root = forM_ [Substrate LinuxCpu Amd64, Substrate AppleSilicon Arm64, Substrate WindowsCpu Amd64, Substrate WindowsGpu Amd64] $ \substrate -> do
        admitted <- admitPlanOnHost substrate (demoPlanSteps substrate root hostCfg)
        forM_ admitted (assertPlanDeclaresShare root)
    assertPlanDeclaresShare root plan = do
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
                let changedGuestTarget = Step.ShareProbeDescription host (guest <> "-other")
                assertBool "a share for another project root was admitted" $
                    isLeft (admitDemoShareDescription hostCfg route (rootPath </> "other") (Just declared))
                assertBool "a changed guest target was admitted" $
                    isLeft (admitDemoShareDescription hostCfg route rootPath (Just changedGuestTarget))
                assertBool "a missing share declaration was admitted" $
                    isLeft (admitDemoShareDescription hostCfg route rootPath Nothing)
            declarations -> assertFailure ("copy-source must declare exactly one share, got " ++ show declarations)

assertCopySourceAliasDeclaration :: IO ()
assertCopySourceAliasDeclaration = withDemoRoot assertAliasesDeclaredUnderRoot
  where
    assertAliasesDeclaredUnderRoot root = forM_ [Substrate LinuxCpu Amd64, Substrate AppleSilicon Arm64, Substrate WindowsCpu Amd64, Substrate WindowsGpu Amd64] $ \substrate -> do
        admitted <- admitPlanOnHost substrate (demoPlanSteps substrate root hostCfg)
        forM_ admitted (assertPlanDeclaresAlias root)
    assertPlanDeclaresAlias root plan = do
        route <- maybe (assertFailure "missing VM descent") pure (frameDescent "host-orchestrator-0" plan)
        let rootPath = canonicalProjectRootPath root
            copySources = [step | step <- NonEmpty.toList (stepPlanSteps plan), stepKindName (stepKind step) == "copy-source"]
        case (concatMap Step.stepAliasProbeDescriptions copySources, concatMap Step.stepShareProbeDescriptions copySources) of
            ([declared@(Step.AliasProbeDescription alias linkTarget)], [Step.ShareProbeDescription _ guest]) -> do
                (alias, linkTarget) @?= (durableDockerHostPath, guest)
                admitDemoAliasDescription hostCfg route rootPath (Just declared) @?= Right ()
                let changedAliasPath = Step.AliasProbeDescription (alias <> "-other") linkTarget
                assertBool "an alias for another project root was admitted" $
                    isLeft (admitDemoAliasDescription hostCfg route (rootPath </> "other") (Just declared))
                assertBool "a changed alias path was admitted" $
                    isLeft (admitDemoAliasDescription hostCfg route rootPath (Just changedAliasPath))
                assertBool "a missing alias declaration was admitted" $
                    isLeft (admitDemoAliasDescription hostCfg route rootPath Nothing)
            declarations -> assertFailure ("copy-source must declare exactly one alias beside its share, got " ++ show declarations)

assertObjectStoreNodeDeclaration :: IO ()
assertObjectStoreNodeDeclaration =
    forM_ [(Substrate LinuxGpu Amd64, False), (Substrate WindowsCpu Amd64, True), (Substrate LinuxCpu Amd64, True)] $ \(substrate, guest) -> do
        admitted <- demoPlanOnHost substrate
        forM_ admitted (assertPlanDeclaresObjectStore guest)
  where
    assertPlanDeclaresObjectStore guest plan =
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
                let vmCtx = Context.deriveVMContextWithProvider Context.IncusVMProvider (context hostCfg) "/vm/demo"
                    ctx = Context.deriveContainerContext vmCtx "/workspace/demo"
                cluster @?= T.pack (clusterName (containerPlan (scopeIn hostCfg ctx)))
            (_, declarations) -> assertFailure ("unexpected object-store declarations: " ++ show declarations)

assertClusterNodeDeclaration :: IO ()
assertClusterNodeDeclaration =
    forM_ [(Substrate LinuxGpu Amd64, False), (Substrate WindowsCpu Amd64, True), (Substrate LinuxCpu Amd64, True)] $ \(substrate, guest) -> do
        admitted <- demoPlanOnHost substrate
        forM_ admitted (assertPlanDeclaresCluster guest)
  where
    assertPlanDeclaresCluster guest plan =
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

assertChartNodeDeclaration :: IO ()
assertChartNodeDeclaration =
    forM_ [(Substrate LinuxGpu Amd64, False), (Substrate WindowsCpu Amd64, True), (Substrate LinuxCpu Amd64, True)] $ \(substrate, guest) -> do
        admitted <- demoPlanOnHost substrate
        forM_ admitted (assertPlanDeclaresChart guest)
  where
    assertPlanDeclaresChart guest plan =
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

assertRegistryNodeDeclaration :: IO ()
assertRegistryNodeDeclaration =
    forM_ [(Substrate LinuxGpu Amd64, False), (Substrate WindowsCpu Amd64, True), (Substrate LinuxCpu Amd64, True)] $ \(substrate, guest) -> do
        admitted <- demoPlanOnHost substrate
        forM_ admitted (assertPlanDeclaresRegistry guest)
  where
    assertPlanDeclaresRegistry guest plan = do
        let declarations =
                [ description
                | step <- NonEmpty.toList (stepPlanSteps plan)
                , stepKindName (stepKind step) == "deploy-registry"
                , description <- Step.stepClusterObjectProbeDescriptions step
                ]
        case (guest, declarations) of
            -- The Direct chain names the registry where its container sees
            -- the cluster, which is where its release runs.
            (False, [Step.ClusterObjectProbeDescription state cluster namespace kind name]) -> do
                let direct = containerPlan (scopeIn hostCfg (Context.deriveLinuxGpuContainerContext (context hostCfg) "/workspace/demo"))
                state @?= clusterRuntimeStateDirectory direct
                cluster @?= T.pack (clusterName direct)
                (namespace, kind, name) @?= ("default", "deployment", "registry")
            (True, [Step.ClusterObjectProbeDescription state _ namespace kind name]) -> do
                state @?= "/var/tmp/hostbootstrap-demo-data/cluster/kind/state"
                (namespace, kind, name) @?= ("default", "deployment", "registry")
            _ -> assertFailure ("unexpected registry declarations: " ++ show declarations)

assertWebMarkerPathIsMinted :: IO ()
assertWebMarkerPathIsMinted = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    services <- maybe (assertFailure "demoServicesFor is not a top-level declaration") pure (declarationSlice "demoServicesFor" commandsSource)
    forM_
        [ "withServiceDurableRoot $ \\root ->"
        , "serviceDurablePath root segments"
        , "durablePathValue (durable [\"marker\"])"
        , "writeDurable (durable [\"ready\"])"
        ]
        $ \required -> assertBool ("the web role lost " <> required) (required `isInfixOf` services)

assertImagePushConsumesRegistryReady :: IO ()
assertImagePushConsumesRegistryReady = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    push <- maybe (assertFailure "pushImageAction is not a top-level declaration") pure (declarationSlice "pushImageAction" commandsSource)
    route <- maybe (assertFailure "awaitBlobRoute is not a top-level declaration") pure (declarationSlice "awaitBlobRoute" commandsSource)
    forM_
        [ "withNodeResourceOfKind execution RegistryResourceKind demoRegistryResourceKey"
        , "withCarriedManagedResourceOfKind execution registry"
        , "withPlanProbe RegistryServingProbe"
        , "awaitManagedPlanReady"
        ]
        $ \required -> assertBool ("the image push lost " <> required) (required `isInfixOf` push)
    acquire <- maybe (assertFailure "acquireDemoRegistry is not a top-level declaration") pure (declarationSlice "acquireDemoRegistry" commandsSource)
    forM_
        [ "withPreparedReadyRegistryDeployment"
        , "settleRegistryDeployment"
        , "carryManagedResourceSettlement"
        ]
        $ \required -> assertBool ("the registry acquisition lost " <> required) (required `isInfixOf` acquire)
    assertBool "the image push is still gated by a non-authorizing observation" (not ("ObservedReady" `isInfixOf` push || "awaitObservedReady" `isInfixOf` push))
    assertBool "the blob route does not require the plan-indexed registry readiness" ("Ready scope planId registryId RegistryResource RegistryReady" `isInfixOf` route)
    assertBool "the blob route still takes an ObservedReady" (not ("ObservedReady" `isInfixOf` takeWhile (/= '=') route))
    -- the key the push names is the key core gives the deploy-registry node
    forM_ [Substrate LinuxCpu Amd64, Substrate WindowsCpu Amd64] $ \substrate -> do
        admitted <- demoPlanOnHost substrate
        forM_ admitted $ \plan ->
            assertBool
                "the demo's registry resource key is not a deploy-registry node's operation key"
                (T.unpack demoRegistryResourceKey `elem` deployRegistryKeys plan)
  where
    deployRegistryKeys plan =
        [ Step.operationKeyText (Step.stepOperationKey step)
        | step <- NonEmpty.toList (stepPlanSteps plan)
        , stepKindName (stepKind step) == "deploy-registry"
        ]

assertDirectProviderProbeBindsRootAndImage :: IO ()
assertDirectProviderProbeBindsRootAndImage = withDemoRoot assertDirectProbeBindsRootAndImage
  where
    assertDirectProbeBindsRootAndImage root = do
        let substrate = Substrate LinuxGpu Amd64
            plan = expectPlan (demoPlanSteps substrate root hostCfg)
            probes = concatMap Step.stepProviderProbeDescriptions (NonEmpty.toList (stepPlanSteps plan))
            expected = Step.DirectProviderProbe (canonicalProjectRootPath root) (T.pack (demoBaseImageFor substrate))
            foreignImage = Step.DirectProviderProbe (canonicalProjectRootPath root) "foreign"
        probes @?= [expected]
        admitDemoDirectProviderDescription substrate (Just expected) @?= Right (canonicalProjectRootPath root, T.pack (demoBaseImageFor substrate))
        assertBool "a changed image was accepted" $
            isLeft (admitDemoDirectProviderDescription substrate (Just foreignImage))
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

assertForwardChildProjectorCoversScopes :: IO ()
assertForwardChildProjectorCoversScopes = withDemoRoot assertProjectorCoversScopes
  where
    project parent child cfg lift =
        either assertFailure pure (demoForwardChildPlan linuxSubstrate cfg (ParentFrameId parent) (ChildFrameId child) lift)
    requireDescent frame plan =
        maybe (assertFailure ("missing descent from " ++ frame)) pure (frameDescent frame plan)
    assertProjectorCoversScopes root = do
        vmRootPlans <- admitPlanOnHost (Substrate LinuxCpu Amd64) (demoPlanSteps (Substrate LinuxCpu Amd64) root hostCfg)
        vmLifts <- forM vmRootPlans projectVmEdges

        directRootPlan <- pure (expectPlan (demoPlanSteps (Substrate LinuxGpu Amd64) root hostCfg))
        directLift <- requireDescent "host-orchestrator-0" directRootPlan
        (directPath, directCfg, _directPlan) <- project "host-orchestrator-0" "vm-project-container-1" hostCfg directLift
        directPath @?= "/workspace/demo"
        Context.currentFrame (context directCfg) @?= "vm-project-container-1"
        -- Placement alone decides whether the process route injects the direct-container witness.
        let guestPlacedLift = mapTerminalContainer (\container -> container{clPlacement = ProviderGuestContainer}) directLift
            guestPlaced = demoForwardChildPlan linuxSubstrate hostCfg (ParentFrameId "host-orchestrator-0") (ChildFrameId "vm-project-container-1") guestPlacedLift
        fmap (const ()) guestPlaced @?= Left "demo forward child: direct lift placement differs from the canonical child route"

        runKey <- either assertFailure pure (mkHarnessRunKey "run-42")
        let harnessCfg = hostCfg{runProfile = HarnessRun runKey}
        harnessPlan <- pure (expectPlan (demoPlanSteps (Substrate LinuxGpu Amd64) root harnessCfg))
        harnessLift <- requireDescent "host-orchestrator-0" harnessPlan
        (_, projectedHarness, _) <- project "host-orchestrator-0" "vm-project-container-1" harnessCfg harnessLift
        clusterProfileOf projectedHarness @?= fixtureHarnessProfile "run-42"

        let refusedWith reason attempt = case attempt of
                Left refusalText -> assertBool ("refused for another reason: " ++ refusalText) (reason `isInfixOf` refusalText)
                Right _ -> assertFailure ("the edge was projected; expected a refusal containing " ++ show reason)
        refusedWith "unsupported parent/child frame, kind, or provider route" (demoForwardChildPlan linuxSubstrate hostCfg (ParentFrameId "host-orchestrator-0") (ChildFrameId "foreign") directLift)
        forM_ vmLifts assertDirectChildRefusesVmLift
    projectVmEdges vmRootPlan = do
        vmLift <- requireDescent "host-orchestrator-0" vmRootPlan
        (vmPath, vmCfg, vmPlan) <- project "host-orchestrator-0" "vm-orchestrator-1" hostCfg vmLift
        vmPath @?= "/root/hostbootstrap/demo"
        Context.currentFrame (context vmCfg) @?= "vm-orchestrator-1"
        containerLift <- requireDescent "vm-orchestrator-1" vmPlan
        (containerPath, containerCfg, _containerPlan) <- project "vm-orchestrator-1" "vm-project-container-2" vmCfg containerLift
        containerPath @?= "/workspace/demo"
        Context.currentFrame (context containerCfg) @?= "vm-project-container-2"
        -- A lift for another edge must not be accepted for the container edge.
        case demoForwardChildPlan linuxSubstrate vmCfg (ParentFrameId "vm-orchestrator-1") (ChildFrameId "vm-project-container-2") vmLift of
            Left refusalText -> assertBool ("refused for another reason: " ++ refusalText) ("VM-to-container lift differs from the canonical projected child" `isInfixOf` refusalText)
            Right _ -> assertFailure "a perturbed container lift was accepted for vm-orchestrator-1 -> vm-project-container-2"
        pure vmLift
    assertDirectChildRefusesVmLift vmLift =
        case demoForwardChildPlan linuxSubstrate hostCfg (ParentFrameId "host-orchestrator-0") (ChildFrameId "vm-project-container-1") vmLift of
            Left refusalText -> assertBool ("a VM lift for the Direct child was refused for another reason: " ++ refusalText) ("demo forward child: " `isPrefixOf` refusalText)
            Right _ -> assertFailure "a VM lift was accepted for the Direct child"

assertProjectedMountKeepsRootAndSourceDistinct :: IO ()
assertProjectedMountKeepsRootAndSourceDistinct = do
    let lift = demoDeployImage (demoAuthoredScopeProjection hostCfg) (ProjectedDurable (GuestDescriptorRoot "/descriptor") (ChildDurableSource "/child/source")) "frame" True "payload"
    case liftLayers (inContainer lift emptyVMStack) of
        [ViaContainer container] ->
            clMounts container
                @?= [ Mount "/var/run/docker.sock" "/var/run/docker.sock" False
                    , Mount "/child/source" (T.pack (guestProfileDataPath Production "/descriptor")) False
                    ]
        _ -> assertFailure "the projected image is not exactly one container layer"
    assertBool "the descriptor expansion collapsed into the source" (guestProfileDataPath Production "/descriptor" /= "/child/source")

assertVmBuildRemovesPushedGuestPaths :: IO ()
assertVmBuildRemovesPushedGuestPaths = do
    let secrets =
            [ ("channel-id", "/host/channel", "/tmp/guest-channel")
            , ("verification-id", "/host/verification", "/tmp/guest-verification")
            , ("coordinator-id", "/host/coordinator", "/tmp/guest-coordinator")
            , ("config-id", "/host/config", "/tmp/guest-config")
            ]
        secretGuestPaths = ["/tmp/guest-channel", "/tmp/guest-verification", "/tmp/guest-coordinator", "/tmp/guest-config"]
        archiveGuestPath = "/tmp/hostbootstrap-build-context.tgz"
        -- Run the lane against a recording fake; the failing steps are named by a substring of the push target or guest command.
        drive failingPush failingRun failingBuild failingRemoval = do
            journal <- newIORef []
            let note entry = modifyIORef' journal (entry :)
                pushRecorded staged = do
                    note ("push " <> sfGuestPath staged)
                    if any (`isInfixOf` sfGuestPath staged) failingPush then ioError (userError "push refused") else pure ()
                runRecorded argv = do
                    let command = unwords argv
                    note ("run " <> command)
                    if any (`isInfixOf` command) failingRun || ("rm " `isPrefixOf` command && any (`isInfixOf` command) failingRemoval)
                        then ioError (userError "guest command refused")
                        else pure ()
                guest =
                    VmBuildGuest
                        { vmBuildStage = \_ guestTarget -> StagedFile [] guestTarget True
                        , vmBuildPush = pushRecorded
                        , vmBuildRun = runRecorded
                        }
            outcome <- try (withVmBuildGuest guest secrets "/host/context.tgz" (\_ _ -> if failingBuild then ioError (userError "build refused") else pure ())) :: IO (Either SomeException ())
            entries <- reverse <$> readIORef journal
            pure (outcome, entries)
        -- Only the cleanup tail counts: the removals after the last step that is not itself an @rm@,
        -- so the extraction's own pre-clean never stands in for a cleanup.
        removals entries = [command | entry <- afterLastWork entries, Just command <- [stripPrefixText "run " entry], "rm " `isPrefixOf` command]
        afterLastWork entries = reverse (takeWhile isRemoval (reverse entries))
        isRemoval entry = maybe False ("rm " `isPrefixOf`) (stripPrefixText "run " entry)
        stripPrefixText prefix text = if prefix `isPrefixOf` text then Just (drop (length prefix) text) else Nothing
        -- A removal counts only as a standalone @rm@ naming exactly the path, never the extraction chain or a longer path.
        removesPath entries path = any ((== path) . filter (/= '\'') . last . words) (removals entries)
    (completed, completedEntries) <- drive [] [] False []
    assertBool "a successful lane failed" (either (const False) (const True) completed)
    forM_ (secretGuestPaths <> [archiveGuestPath, "/tmp/hostbootstrap-build-context", "/tmp/hostbootstrap-builder-context"]) $ \path ->
        assertBool ("a successful lane left " <> path) (removesPath completedEntries path)
    -- A failure at the third secret push removes every already-pushed secret.
    (thirdPush, thirdEntries) <- drive ["guest-coordinator"] [] False []
    assertBool "the third push did not fail the lane" (isLeft thirdPush)
    forM_ (take 3 secretGuestPaths) $ \path -> assertBool ("a third-push failure left " <> path) (removesPath thirdEntries path)
    assertBool "the lane pushed a fourth secret after the third failed" (not (any ("push /tmp/guest-config" ==) thirdEntries))
    -- A failure during extraction removes all secrets, the archive, and the context.
    (extraction, extractionEntries) <- drive [] ["tar -xzf"] False []
    assertBool "the extraction failure did not fail the lane" (isLeft extraction)
    forM_ (secretGuestPaths <> [archiveGuestPath, "/tmp/hostbootstrap-build-context"]) $ \path ->
        assertBool ("an extraction failure left " <> path) (removesPath extractionEntries path)
    -- A failure at the builder install removes every secret, the archive, the context, and the builder context.
    (installation, installationEntries) <- drive [] ["install -m 0755"] False []
    assertBool "the builder install failure did not fail the lane" (isLeft installation)
    forM_ (secretGuestPaths <> [archiveGuestPath, "/tmp/hostbootstrap-build-context", "/tmp/hostbootstrap-builder-context"]) $ \path ->
        assertBool ("a builder install failure left " <> path) (removesPath installationEntries path)
    -- A failure in the build itself removes everything and surfaces the build's own exception.
    (building, buildingEntries) <- drive [] [] True []
    fmap show (either Just (const Nothing) building) @?= Just "user error (build refused)"
    forM_ (secretGuestPaths <> [archiveGuestPath, "/tmp/hostbootstrap-build-context", "/tmp/hostbootstrap-builder-context"]) $ \path ->
        assertBool ("a build failure left " <> path) (removesPath buildingEntries path)
    -- A failed first removal does not skip the others, and the failure is raised after all ran.
    (removal, removalEntries) <- drive [] [] False ["guest-channel"]
    assertBool "a failed removal was swallowed" (isLeft removal)
    forM_ (drop 1 secretGuestPaths <> [archiveGuestPath, "/tmp/hostbootstrap-build-context", "/tmp/hostbootstrap-builder-context"]) $ \path ->
        assertBool ("a failed first removal skipped " <> path) (removesPath removalEntries path)

assertProviderClusterJoinNeedsImmediateParent :: IO ()
assertProviderClusterJoinNeedsImmediateParent = do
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

assertOperationsPartitionByClosedIdentity :: IO ()
assertOperationsPartitionByClosedIdentity = do
    vmPlans <- demoPlanOnHost (Substrate LinuxCpu Amd64)
    directPlan <- withDemoRoot (\root -> pure (expectPlan (demoPlanSteps (Substrate LinuxGpu Amd64) root hostCfg)))
    let roles :: StepPlan -> [String]
        roles = map (roleOf . stepIdentity) . NonEmpty.toList . stepPlanSteps
        roleOf :: StepIdentity -> String
        roleOf identity =
            either error id (foldDemoOperationRole identity "provider" "cluster" "workload" "service" "assertion")
    forM_ vmPlans $ \vmPlan ->
        roles vmPlan
            @?= replicate 7 "provider"
                ++ ["cluster"]
                ++ replicate 4 "workload"
                ++ ["assertion", "service"]
    roles directPlan
        @?= replicate 4 "provider"
            ++ ["cluster"]
            ++ replicate 4 "workload"
            ++ ["assertion", "service"]
    unknown <- either assertFailure pure (projectStepId "unknown-demo-operation")
    assertBool
        "an unknown typed project identity was accepted"
        (isLeft (foldDemoOperationRole (ProjectStepIdentity unknown) () () () () ()))

assertHarnessContainerPlanIsRunScoped :: IO ()
assertHarnessContainerPlanIsRunScoped = do
    runKey <- either assertFailure pure (mkHarnessRunKey "run-42")
    let ctx = Context.deriveContainerContext (Context.deriveVMContextWithProvider Context.IncusVMProvider (context hostCfg) "/vm/demo") "/workspace/demo"
        production = containerPlan (scopeIn hostCfg ctx)
        harness = containerPlan (scopeIn (hostCfg{runProfile = HarnessRun runKey}) ctx)
    clusterName production @?= "hostbootstrap-demo"
    clusterName harness @?= "hostbootstrap-demo-test-run-42"
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    configSource <- readFile' "src/HostBootstrapDemo/Config.hs"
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
    let namesSharedDefinitions =
            "(\"registry\", registryNodePort)" `isInfixOf` configSource
                && "(\"object-store\", objectStoreNodePort)" `isInfixOf` configSource
        repeatsNoLiteral =
            not ("(\"registry\", 30500)" `isInfixOf` configSource)
                && not ("(\"object-store\", 30900)" `isInfixOf` configSource)
    assertBool
        "the semantic exposure targets repeat a NodePort literal beside its shared definition"
        (namesSharedDefinitions && repeatsNoLiteral)
    (registryNodePort, objectStoreNodePort) @?= (30500, 30900)
    -- the durable production root is never the harness run's state
    assertBool
        "the harness run's state is its own generation"
        (dataPath harness /= dataPath production)

assertRunProfileCrossesEachFrame :: IO ()
assertRunProfileCrossesEachFrame = do
    runKey <- either assertFailure pure (mkHarnessRunKey "run-42")
    let harnessCfg = hostCfg{runProfile = HarnessRun runKey}
    clusterProfileOf hostCfg @?= Production
    clusterProfileOf harnessCfg @?= fixtureHarnessProfile "run-42"
    vm <- either assertFailure pure (deriveProjectConfigForKind VMOrchestrator harnessCfg "/vm/demo")
    child <- either assertFailure pure (deriveProjectConfigForKind VMProjectContainer vm "/workspace/demo")
    clusterProfileOf vm @?= fixtureHarnessProfile "run-42"
    clusterProfileOf child @?= fixtureHarnessProfile "run-42"

assertDurableHostRootIsRunsOwn :: IO ()
assertDurableHostRootIsRunsOwn = do
    runKey <- either assertFailure pure (mkHarnessRunKey "run-42")
    profileDataSegments Production @?= [".data"]
    profileDataSegments (fixtureHarnessProfile "run-42") @?= [".test_data", "run-42"]
    profileDataPath Production "host-root" @?= "host-root" </> ".data"
    profileDataPath (fixtureHarnessProfile "run-42") "host-root" @?= "host-root" </> ".test_data" </> "run-42"
    -- the mount and the preserved path are one directory by construction
    let ctx = Context.deriveContainerContext (Context.deriveVMContextWithProvider Context.IncusVMProvider (context hostCfg) "/vm/demo") "/workspace/demo"
    dataPath (containerPlan (scopeIn (hostCfg{runProfile = HarnessRun runKey}) ctx))
        @?= "/workspace/demo/.test_data/run-42"
    dataPath (containerPlan (scopeIn hostCfg ctx))
        @?= "/workspace/demo/.data"

assertDaemonlessLaneRendersClusterIpService :: IO ()
assertDaemonlessLaneRendersClusterIpService = do
    let windowsCpu = Substrate WindowsCpu Amd64
        windowsGpu = Substrate WindowsGpu Amd64
        wslCtx = Context.deriveContainerContext (Context.deriveVMContextWithProvider Context.Wsl2VMProvider (context hostCfg) "/vm/demo") "/workspace/demo"
        scope = scopeIn hostCfg (context hostCfg)
        renderedValues sub = either assertFailure (pure . ByteString8.unpack) (chartValues sub scope hostCfg)
    cpuValues <- renderedValues windowsCpu
    gpuValues <- renderedValues windowsGpu
    assertBool "the windows-cpu chart values do not set the accelerator Service to ClusterIP" ("    type: ClusterIP" `isInfixOf` cpuValues)
    assertBool "the windows-cpu chart values carry an accelerator node port" (not ("nodePort: 30081" `isInfixOf` cpuValues))
    assertBool "the windows-gpu chart values lost the NodePort accelerator Service" ("    type: NodePort" `isInfixOf` gpuValues && "    nodePort: 30081" `isInfixOf` gpuValues)
    acceleratorHelmValuesForContext windowsCpu hostCfg wslCtx
        @?= Right
            [ ("service.port", "8080")
            , ("service.accelerator.type", "ClusterIP")
            , ("service.accelerator.port", "8081")
            , ("service.accelerator.targetPort", "8081")
            ]
    fmap (lookup "service.accelerator.nodePort") (acceleratorHelmValuesForContext windowsGpu hostCfg wslCtx) @?= Right (Just "30081")
    -- the placement is absent exactly where the backend refuses the substrate
    mapM_
        ( \sub ->
            assertBool
                ("the placement and the backend disagree on " ++ show (substrateName sub))
                (isNothing (acceleratorPlacementForContext sub wslCtx) == isLeft (acceleratorBackendForSubstrate sub))
        )
        [Substrate AppleSilicon Arm64, Substrate LinuxCpu Amd64, Substrate LinuxGpu Amd64, windowsCpu, windowsGpu]

assertHelmValuesFollowDaemonPlacement :: IO ()
assertHelmValuesFollowDaemonPlacement = do
    let directCtx = Context.deriveLinuxGpuContainerContext (context hostCfg) "/workspace/demo"
        incusCtx = Context.deriveContainerContext (Context.deriveVMContextWithProvider Context.IncusVMProvider (context hostCfg) "/vm/demo") "/workspace/demo"
        wslCtx = Context.deriveContainerContext (Context.deriveVMContextWithProvider Context.Wsl2VMProvider (context hostCfg) "/vm/demo") "/workspace/demo"
        clusterIpValues =
            [ ("service.port", "8080")
            , ("service.accelerator.type", "ClusterIP")
            , ("service.accelerator.port", "8081")
            , ("service.accelerator.targetPort", "8081")
            ]
    acceleratorHelmValuesForContext linuxSubstrate hostCfg directCtx @?= Right clusterIpValues
    acceleratorHelmValuesForContext linuxSubstrate hostCfg incusCtx @?= Right clusterIpValues
    acceleratorHelmValuesForContext linuxSubstrate hostCfg wslCtx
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
    acceleratorHelmValuesForContext linuxSubstrate customPorts directCtx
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

assertServiceConfigMapsDeriveTopology :: IO ()
assertServiceConfigMapsDeriveTopology = do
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
    assertBool "the delivered service config carries the replica request, not the parent's envelope" $
        "1073741824" `isInfixOf` manifest && not ("10GiB" `isInfixOf` manifest)

assertHarnessServiceLeafIsReadable :: IO ()
assertHarnessServiceLeafIsReadable = do
    runKey <- either assertFailure pure (mkHarnessRunKey "run-42")
    let harnessParent = projectConfigForRole "hostbootstrap-demo" "hostbootstrap-demo" "/srv" "docker/Dockerfile" demoDefaultResources demoDefaultDeployConfig demoDefaultMessage Context.HostOrchestrator
        vmCtx = Context.deriveVMContextWithProvider Context.IncusVMProvider (context harnessParent) "/vm/demo"
        containerCtx = Context.deriveContainerContext vmCtx "/workspace/demo"
        (serviceWire, _) = renderServiceConfigForContext harnessParent{runProfile = HarnessRun runKey} containerCtx
    withProductionProjectCodec @ProjectConfig @() $ \baseCodec ->
        withFinalizedServiceRegistry baseCodec (demoServicesFor (Just testAcceleratorLaunch)) $ \codec _registry -> do
            decoded <- decodeProjectCodecWithSettings codec Dhall.defaultInputSettings serviceWire
            clusterProfileOf decoded @?= Production

assertActivationRenderingProjectsOnce :: IO ()
assertActivationRenderingProjectsOnce = do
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

assertDurableReadbackSpansRestart :: IO ()
assertDurableReadbackSpansRestart = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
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

assertChartAndKindConfigsConsumeExposure :: IO ()
assertChartAndKindConfigsConsumeExposure = do
    serviceTemplate <- readFile' ("chart" ++ "/templates/service.yaml")
    deploymentTemplate <- readFile' ("chart" ++ "/templates/deployment.yaml")
    runtimeRbac <- readFile' ("chart" ++ "/templates/runtime-rbac.yaml")
    staticConfigMap <- doesFileExist ("chart" ++ "/templates/configmap.yaml")
    playwrightConfig <- readFile' ("playwright" ++ "/playwright.config.ts")
    nvkindTemplate <- readFile' "nvkind-in-cluster.yaml"
    -- One kind template serves both the in-cluster and the
    -- host-resident lane, because neither reserves a host port.
    hostKind <- readFile' "kind.yaml"
    let hostListenAddress = ingressKindListenAddress (acceleratorIngressPlan HostResidentDaemon 8081 30081)
        countLines fragment = length . filter (isInfixOf fragment) . lines
    assertBool "chart renders the configured accelerator Service type" (".Values.service.accelerator.type" `isInfixOf` serviceTemplate)
    assertBool "accelerator Service targets its isolated listener" (".Values.service.accelerator.targetPort" `isInfixOf` serviceTemplate)
    assertBool "chart omits nodePort unless the plan selects NodePort" ("if eq .Values.service.accelerator.type \"NodePort\"" `isInfixOf` serviceTemplate)
    assertBool "chart consumes the derived service frame" (".Values.service.currentFrame" `isInfixOf` deploymentTemplate)
    assertBool "chart rolls when the applied service config changes" (".Values.service.configHash" `isInfixOf` deploymentTemplate)
    assertBool "the chart exposes the exact deployment readiness target" ("kind: Deployment" `isInfixOf` deploymentTemplate)
    assertBool "the chart consumes the exact planned image identity" (".Values.image.identity" `isInfixOf` deploymentTemplate)
    let mountsDurableHostPath = "path: {{ .Values.durable.nodePath }}/web" `isInfixOf` deploymentTemplate && "type: DirectoryOrCreate" `isInfixOf` deploymentTemplate && "mountPath: {{ .Values.durable.nodePath }}/web" `isInfixOf` deploymentTemplate
    assertBool "web pod mounts the kind-node durable host path" (mountsDurableHostPath && not ("/var/lib/hostbootstrap-demo-data" `isInfixOf` deploymentTemplate))
    assertBool "web pod mounts the immutable activation and shared authority roots" (all (`isInfixOf` deploymentTemplate) ["{{ .Values.durable.nodePath }}/activation/revisions", "/run/hostbootstrap/activation/revisions", "{{ .Values.durable.nodePath }}/service-authority", "/run/hostbootstrap/authority"])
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

assertWebDeploymentRecreates :: IO ()
assertWebDeploymentRecreates = do
    deploymentTemplate <- readFile' "chart/templates/deployment.yaml"
    let specLines = takeWhile (/= "  selector:") (drop 1 (dropWhile (/= "spec:") (lines deploymentTemplate)))
    assertBool "the Deployment spec does not declare the Recreate strategy" ("  strategy:" `elem` specLines && "    type: Recreate" `elem` specLines)
    assertBool "the Deployment never selects the default RollingUpdate" (not ("RollingUpdate" `isInfixOf` deploymentTemplate))

assertChartValuesRefuseEqualPorts :: IO ()
assertChartValuesRefuseEqualPorts = do
    let equalPorts = hostCfg{webServiceConfig = WebServiceConfig (PublicPort (validPort 8080)) (AcceleratorPort (validPort 8080))}
    chartValues linuxSubstrate (scopeIn hostCfg (context hostCfg)) equalPorts @?= Left "Web publicPort and acceleratorPort must be distinct"
    assertBool "distinct listener ports still render the chart values" (either (const False) (not . ByteString.null) (chartValues linuxSubstrate (scopeIn hostCfg (context hostCfg)) hostCfg))

assertBaseImageFlavorFollowsLane :: IO ()
assertBaseImageFlavorFollowsLane = do
    demoBaseImageFor (Substrate LinuxGpu Amd64)
        @?= "docker.io/tuee22/hostbootstrap:basecontainer-cuda-amd64"
    demoBaseImageFor (Substrate LinuxCpu Amd64)
        @?= "docker.io/tuee22/hostbootstrap:basecontainer-cpu-amd64"
    demoBaseImageFor (Substrate AppleSilicon Arm64)
        @?= "docker.io/tuee22/hostbootstrap:basecontainer-cpu-arm64"
    demoBaseImageFor (Substrate WindowsGpu Amd64)
        @?= "docker.io/tuee22/hostbootstrap:basecontainer-cpu-amd64"

assertDerivedBuildAlwaysPulls :: IO ()
assertDerivedBuildAlwaysPulls = do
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

assertHarnessImageBuildConfigIsAdmitted :: IO ()
assertHarnessImageBuildConfigIsAdmitted = do
    runKey <- either assertFailure pure (mkHarnessRunKey "run-42")
    let parent =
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
                { runProfile = HarnessRun runKey
                }
    admitted <-
        withProductionProjectCodec @ProjectConfig @() $ \codec ->
            decodeProjectCodecWithSettings codec Dhall.defaultInputSettings (DemoConfig.renderProjectConfig (demoImageBuildConfig parent))
    Context.contextKind (context admitted) @?= Context.ImageBuildContainer

assertDerivedImageReceivesVerificationKey :: IO ()
assertDerivedImageReceivesVerificationKey = do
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

assertPublishedDigestPinsRepository :: IO ()
assertPublishedDigestPinsRepository = do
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

assertWsl2SwapReservation :: IO ()
assertWsl2SwapReservation = do
    let figures budget =
            ( DemoConfig.cpu budget
            , DemoConfig.quantityText (DemoConfig.memory budget)
            , DemoConfig.quantityText (DemoConfig.storage budget)
            )
        reserved budget = fmap figures (withWsl2SwapStorage budget)
    -- the default budget: 10GiB of memory reserves 10GiB beside the 80GiB disk
    reserved demoDefaultResources @?= Right (6, "10GiB", "90GiB")
    -- a memory figure that is not whole GiB rounds the swap up (1500MiB is 2GiB)
    fractional <- either assertFailure pure (DemoConfig.mkResources 4 "1500MiB" "80GiB")
    reserved fractional @?= Right (4, "1500MiB", "82GiB")
    -- the same rule holds in another unit (10240MiB is exactly 10GiB, 10241MiB rounds to 11GiB)
    exact <- either assertFailure pure (DemoConfig.mkResources 4 "10240MiB" "80GiB")
    reserved exact @?= Right (4, "10240MiB", "90GiB")
    above <- either assertFailure pure (DemoConfig.mkResources 4 "10241MiB" "80GiB")
    reserved above @?= Right (4, "10241MiB", "91GiB")

assertPublishedReferenceSelection :: IO ()
assertPublishedReferenceSelection = do
    let tag = "docker.io/tuee22/hostbootstrap:basecontainer-cpu-amd64"
        own = "docker.io/tuee22/hostbootstrap@sha256:aaa111"
        otherRepo = "registry.example.com/mirror/hostbootstrap@sha256:bbb222"
        pinned = Right "docker.io/tuee22/hostbootstrap@sha256:aaa111"
        refused out = either (const True) (const False) (publishedReferenceFromInspect tag out)
    assertBool "empty output was accepted" (refused "")
    assertBool "whitespace-only output was accepted" (refused " \n\t\n  \n")
    publishedReferenceFromInspect tag (own ++ "\n") @?= pinned
    -- a otherRepo repository listed first never wins over the matching one
    publishedReferenceFromInspect tag (otherRepo ++ "\n" ++ own ++ "\n") @?= pinned
    -- the implicit Docker Hub host is normalised on both sides
    publishedReferenceFromInspect tag "tuee22/hostbootstrap@sha256:aaa111\n" @?= pinned
    publishedReferenceFromInspect "tuee22/hostbootstrap:rolling" (own ++ "\n")
        @?= Right "tuee22/hostbootstrap@sha256:aaa111"
    publishedReferenceFromInspect "docker.io/library/base:rolling" "base@sha256:ccc333\n"
        @?= Right "docker.io/library/base@sha256:ccc333"
    -- the same digest listed twice is not ambiguous
    publishedReferenceFromInspect tag (own ++ "\n" ++ own ++ "\n") @?= pinned
    assertBool "a otherRepo-only listing was accepted" (refused (otherRepo ++ "\n"))
    case publishedReferenceFromInspect tag (otherRepo ++ "\n") of
        Left reason -> assertBool ("the stale-local refusal names the base: " ++ reason) ("no repository digest" `isInfixOf` reason)
        Right value -> assertFailure ("a otherRepo repository pinned " ++ show value)
    case publishedReferenceFromInspect tag (own ++ "\ndocker.io/tuee22/hostbootstrap@sha256:ddd444\n") of
        Left reason -> assertBool ("the ambiguity refusal names both digests: " ++ reason) ("sha256:aaa111" `isInfixOf` reason && "sha256:ddd444" `isInfixOf` reason)
        Right value -> assertFailure ("two distinct digests pinned " ++ show value)
    assertBool "a non-sha256 digest was accepted" (refused "docker.io/tuee22/hostbootstrap@md5:aaa111\n")

assertMalformedDigestIsRefused :: IO ()
assertMalformedDigestIsRefused =
    case pinnedBaseReference "repo/base:tag" "not-a-digest" of
        Left reason ->
            assertBool
                ("the refusal names the digest: " ++ reason)
                ("not-a-digest" `isInfixOf` reason)
        Right value ->
            assertFailure ("a malformed digest produced " ++ show value)

assertPullAndInspectNameTag :: IO ()
assertPullAndInspectNameTag = do
    basePullArgs "repo/base:tag" @?= ["pull", "repo/base:tag"]
    let inspectArgv = baseDigestArgs "repo/base:tag"
    assertBool "inspect targets the tag" ("repo/base:tag" `elem` inspectArgv)
    assertBool "inspect asks for repository digests" $
        any ("RepoDigests" `isInfixOf`) inspectArgv

assertHandoffsCarryNoDockerArguments :: IO ()
assertHandoffsCarryNoDockerArguments = do
    canonicalDemo <- canonicalizePath "."
    -- Both descents are read off the plan itself: the direct lane's is
    -- declared by its metal @context-init@ node, the VM-backed lane's by
    -- the in-VM @context-init@ node (§ W).
    vmPlans <- demoPlanOnHost (Substrate LinuxCpu Amd64)
    directPlan <- withDemoRoot (\root -> pure (expectPlan (demoPlanSteps (Substrate LinuxGpu Amd64) root hostCfg)))
    forM_ vmPlans (assertHandoffsOmitDockerArguments canonicalDemo directPlan)
  where
    assertHandoffsOmitDockerArguments canonicalDemo directPlan vmPlan =
        case (frameDescent "host-orchestrator-0" directPlan, frameDescent "vm-orchestrator-1" vmPlan) of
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

assertLinuxGpuAssertionsStayLocal :: IO ()
assertLinuxGpuAssertionsStayLocal =
    demoTestFrameContext (Substrate LinuxGpu Amd64) @?= localContext

assertDirectClusterSafetyFailsClosed :: IO ()
assertDirectClusterSafetyFailsClosed = do
    let nodes = ["demo-control-plane", "demo-worker"]
    directClusterPresence nodes (Right (ExitSuccess, "demo-worker\n", "")) @?= Right True
    directClusterPresence nodes (Right (ExitSuccess, "unrelated\n", "")) @?= Right False
    assertBool "Docker probe errors must refuse the run" $
        case directClusterPresence nodes (Right (ExitFailure 1, "", "daemon unavailable")) of
            Left _ -> True
            Right _ -> False

assertDirectClusterReadinessRetries :: IO ()
assertDirectClusterReadinessRetries = do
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

assertNvidiaAllocationRetries :: IO ()
assertNvidiaAllocationRetries = do
    nvidiaAllocatableProbeResult (Right (ExitSuccess, "1\n", "")) @?= ProbeReady ()
    nvidiaAllocatableProbeResult (Right (ExitSuccess, "0\n", ""))
        @?= NotReady "nvidia.com/gpu is not yet allocatable"
    nvidiaAllocatableProbeResult (Right (ExitFailure 1, "", "API unavailable"))
        @?= Unavailable "kubectl exited 1: API unavailable"
    nvidiaAllocatableProbeResult (Left "kubectl missing") @?= Unavailable "kubectl missing"

assertAssertionFileReadStaysNativeOnlyOnTheOuterHost :: IO ()
assertAssertionFileReadStaysNativeOnlyOnTheOuterHost = withCommandsTempDirectory assertReadsUnder
  where
    host = HostConfig (Substrate LinuxGpu Amd64) mempty
    assertReadsUnder root = do
        writeFile (root </> "marker") "durable-marker"
        assertOuterHostReadsNatively root
        assertMissingFileFailsTheRead root
        assertCrossedFrameUsesTheInterpreter root
    assertOuterHostReadsNatively root =
        liftAssertionLeaf host localContext (RawCmd "cat" [root </> "marker"])
            >>= (@?= Right (ExitSuccess, "durable-marker", ""))
    assertMissingFileFailsTheRead root = do
        missing <- liftAssertionLeaf host localContext (RawCmd "cat" [root </> "absent"])
        case missing of
            Right (ExitFailure 1, "", diagnostic) -> assertBool "the read failure names the missing file" ("absent" `isInfixOf` diagnostic)
            other -> assertFailure ("a missing file did not fail the read: " ++ show other)
    assertCrossedFrameUsesTheInterpreter root = do
        through <- liftAssertionLeaf host crossedFrame (RawCmd "cat" [root </> "marker"])
        assertBool ("a crossed frame read the host file natively: " ++ show through) (through /= Right (ExitSuccess, "durable-marker", ""))
    crossedFrame = inContainer deployed emptyVMStack
    deployed = demoDeployImage (demoAuthoredScopeProjection hostCfg) durableBind "frame" True "payload"
    durableBind = ProjectedDurable (GuestDescriptorRoot "/descriptor") (ChildDurableSource "/child/source")

assertAssertionsRetainCanonicalProfile :: IO ()
assertAssertionsRetainCanonicalProfile = withCommandsTempDirectory assertProfilesUnderRoot
  where
    assertProfilesUnderRoot root = do
        let projectDirectory = root </> "demo project"
        createDirectory projectDirectory
        canonicalRoot <- canonicalizePath projectDirectory
        forM_
            [Substrate LinuxGpu Amd64, Substrate LinuxCpu Amd64, Substrate AppleSilicon Arm64]
            (assertDurableRootFollowsProfile canonicalRoot)
    assertDurableRootFollowsProfile canonicalRoot sub = do
        demoAssertionDurableRoot sub Production canonicalRoot
            @?= Right (canonicalRoot </> ".data")
        demoAssertionDurableRoot sub (fixtureHarnessProfile "run-123") canonicalRoot
            @?= Right (canonicalRoot </> ".test_data" </> "run-123")
        demoAssertionDurableRoot sub (fixtureHarnessProfile "run-456") canonicalRoot
            @?= Right (canonicalRoot </> ".test_data" </> "run-456")

assertAssertionsProjectWindowsProfile :: IO ()
assertAssertionsProjectWindowsProfile =
    forM_ [Substrate WindowsCpu Amd64, Substrate WindowsGpu Amd64] assertWindowsDurableRoots
  where
    assertWindowsDurableRoots sub = do
        demoAssertionDurableRoot sub Production "D:\\repo\\demo project"
            @?= Right "/mnt/d/repo/demo project/.data"
        demoAssertionDurableRoot sub (fixtureHarnessProfile "run-123") "C:\\Users\\Matt\\demo project"
            @?= Right "/mnt/c/Users/Matt/demo project/.test_data/run-123"
        demoAssertionDurableRoot sub (fixtureHarnessProfile "run-456") "C:/Users/Matt/demo project"
            @?= Right "/mnt/c/Users/Matt/demo project/.test_data/run-456"

assertDirectDurableBindSelectsOneSource :: IO ()
assertDirectDurableBindSelectsOneSource = do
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

assertDeployKindDeclaresNoReverse :: IO ()
assertDeployKindDeclaresNoReverse = do
    plan <- withDemoRoot (\root -> pure (expectPlan (demoPlanSteps (Substrate LinuxGpu Amd64) root hostCfg)))
    let steps = NonEmpty.toList (stepPlanSteps plan)
        reverseCallbacks kind = [() | step <- steps, stepKindName (stepKind step) == kind, Just _ <- [Step.stepReverse step]]
    reverseCallbacks "deploy-kind" @?= []
    length (reverseCallbacks "direct-data-root") @?= 1

assertNoSecondArgvMarker :: IO ()
assertNoSecondArgvMarker = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    mainSource <- readFile' "app/Main.hs"
    let marker = "--hostbootstrap-direct-cluster-release" ++ "-v1"
    forM_ [commandsSource, mainSource] $ \text -> do
        assertBool "the Direct cluster-release marker is named" (not (marker `isInfixOf` text))
        assertBool "the Direct release child entry survives" (not ("runDirectClusterReleaseChild" `isInfixOf` text))
    assertBool "Main intercepts argv before the core parser" (not ("getArgs" `isInfixOf` mainSource))

assertDataRootReverseReleasesProduction :: IO ()
assertDataRootReverseReleasesProduction = do
    outcome <- demoDirectDataRootReverse Production "/nonexistent/demo/root" (error "the reverse needs no host config") Step.DeleteCluster
    outcome @?= Step.TeardownReleased

assertHarnessCleanupRestoresNonSymlinks :: IO ()
assertHarnessCleanupRestoresNonSymlinks = do
    let args = directHarnessDataRootPermissionArgs "/tmp/exact-run-root"
    assertBool "permission restoration starts at only the exact child-visible run root" (["/tmp/exact-run-root", "-mindepth", "1"] `isPrefixOf` args)
    assertBool "permission restoration does not ask Docker to reinterpret the child path" ("hostbootstrap-demo:local" `notElem` args)
    assertBool "permission restoration skips symlinks" (["-mindepth", "1", "!", "-type", "l", "-exec", "chmod", "a+rwX", "--", "{}", "+"] `isSuffixOf` args)

assertDirectBuildContextIsRepositoryRoot :: IO ()
assertDirectBuildContextIsRepositoryRoot =
    -- Build the expectation with the same separator the input uses:
    -- 'repoRootOfProjectRoot' is 'takeDirectory', so on Windows both
    -- sides are backslash-joined and a hardcoded POSIX literal would
    -- assert the platform rather than the parent-of-project-root rule.
    repoRootOfProjectRoot ("/workspace" </> "hostbootstrap" </> "demo")
        @?= ("/workspace" </> "hostbootstrap")

assertDaemonManifestRequestsGpuOnlyInCuda :: IO ()
assertDaemonManifestRequestsGpuOnlyInCuda = do
    let cpuManifest = acceleratorDaemonManifest demoInNodeDurablePath False "daemon-3" "activation-7" "config"
        gpuManifest = acceleratorDaemonManifest demoInNodeDurablePath True "daemon-3" "activation-7" "config"
    assertBool "CPU pod has no GPU request" (not ("nvidia.com/gpu" `isInfixOf` cpuManifest))
    assertBool "GPU pod requests one GPU" ("nvidia.com/gpu: 1" `isInfixOf` gpuManifest)
    assertBool "GPU pod selects nvkind's NVIDIA runtime" ("runtimeClassName: nvidia" `isInfixOf` gpuManifest)
    assertBool "CPU pod stays on the default runtime" (not ("runtimeClassName:" `isInfixOf` cpuManifest))
    assertBool "the pod carries no ingress endpoint or readiness path in its environment; the role wire does" (not (any (`isInfixOf` gpuManifest) ["HOSTBOOTSTRAP_ACCELERATOR_WS_URL", "HOSTBOOTSTRAP_ACCELERATOR_READY_FILE", "HOSTBOOTSTRAP_ACCELERATOR_SHUTDOWN_FILE"]))
    assertBool "daemon config changes roll its subPath-mounted pod" ("hostbootstrap.io/config-hash" `isInfixOf` gpuManifest)
    assertBool "daemon rollout cannot overlap reconnecting peers" ("type: Recreate" `isInfixOf` gpuManifest)
    assertBool "daemon rollout waits for its connection readiness marker" (clusterAcceleratorReadyFile `isInfixOf` gpuManifest && "readinessProbe:" `isInfixOf` gpuManifest)
    assertBool "daemon adopts its exact activation revision" ("/run/hostbootstrap/activation/revisions/activation-7" `isInfixOf` gpuManifest)
    assertBool "daemon mounts the activation and authority roots" ("/var/lib/hostbootstrap-demo-data/activation/revisions" `isInfixOf` gpuManifest && "/var/lib/hostbootstrap-demo-data/service-authority" `isInfixOf` gpuManifest)
    assertBool "daemon measures its Kubernetes restart-qualified instance under the stable chart RBAC identity" ("HOSTBOOTSTRAP_POD_UID" `isInfixOf` gpuManifest && "HOSTBOOTSTRAP_CONTAINER_RESTART_COUNT" `isInfixOf` gpuManifest && "serviceAccountName: hostbootstrap-demo-runtime" `isInfixOf` gpuManifest)

assertTopologyRejectsLocalHaRouting :: IO ()
assertTopologyRejectsLocalHaRouting = do
    validateAcceleratorReplicaCount 1 @?= Right ()
    forM_ [(0, "haReplicas=0"), (2, "haReplicas=2")] assertReplicaCountRefused
  where
    assertReplicaCountRefused (count, fragment) =
        case validateAcceleratorReplicaCount count of
            Left refusal -> assertBool ("the refusal omits " ++ fragment ++ ": " ++ refusal) (fragment `isInfixOf` refusal)
            Right () -> assertFailure ("replica count " ++ show count ++ " was accepted")

assertLinuxCpuRunsDaemonInCluster :: IO ()
assertLinuxCpuRunsDaemonInCluster = do
    admitted <- demoPlanOnHost (Substrate LinuxCpu Amd64)
    forM_ admitted assertDaemonIsInClusterPod
  where
    assertDaemonIsInClusterPod plan = do
        let steps = NonEmpty.toList (stepPlanSteps plan)
            ownRecord step = [Step.stepOperationKey step | Step.stepHasOwnResourceRecord step]
            members step = ownRecord step <> Step.stepProjectedOperations step
        map Step.operationKeyText (concatMap members steps)
            @?= ["core:deploy-vm", "core:copy-source", "core:deploy-vm/core:copy-source/guest-alias", "core:deploy-kind", "project:deploy-registry"]
        map (Step.operationKeyText . Step.stepOperationKey) (filter Step.stepUsesNativeProviderReverse steps)
            @?= ["core:deploy-vm", "core:copy-source"]
        map frameId (NonEmpty.toList (chainFrames plan)) @?= ["host-orchestrator-0", "vm-orchestrator-1", "vm-project-container-2"]
        -- Incus does not forward the guest NodePort to the host, so the Linux CPU
        -- accelerator daemon is an in-cluster pod (dialing the web ClusterIP), NOT a
        -- host-resident post-handoff process as on Apple/Windows.
        map stepLabel (postHandoffStepsForFrame "host-orchestrator-0" plan) @?= []
        stepKindName (stepKind (last steps)) @?= "deploy-accelerator-daemon"
        case stepServiceActivationDeclarations (last steps) of
            [(activationFrame, Step.ServiceRole "accelerator", ["network-connect", "process"])] ->
                assertBool "the in-cluster activation frame is empty" (not (T.null (Step.activationFrameText activationFrame)))
            declarations -> assertFailure ("unexpected in-cluster activation declarations: " ++ show declarations)

assertHostResidentDaemonHook :: IO ()
assertHostResidentDaemonHook = do
    admitted <- withDemoRoot (\root -> admitPlanOnHost (Substrate AppleSilicon Arm64) (demoPlanSteps (Substrate AppleSilicon Arm64) root hostCfg))
    forM_ admitted assertDaemonHookRunsOnHost
    hostAcceleratorSubstrate (Substrate AppleSilicon Arm64) @?= True
    hostAcceleratorSubstrate (Substrate WindowsGpu Amd64) @?= True
  where
    assertDaemonHookRunsOnHost plan = do
        let hostSteps = postHandoffStepsForFrame "host-orchestrator-0" plan
        map stepLabel hostSteps
            @?= ["start the host-resident accelerator daemon after ingress is reachable"]
        case concatMap stepServiceActivationDeclarations hostSteps of
            [(activationFrame, Step.ServiceRole "accelerator", ["network-connect", "process"])] ->
                assertBool "the host activation frame is empty" (not (T.null (Step.activationFrameText activationFrame)))
            declarations -> assertFailure ("unexpected host activation declarations: " ++ show declarations)

assertWindowsCpuHasNoDaemonHook :: IO ()
assertWindowsCpuHasNoDaemonHook = do
    plan <- withDemoRoot (\root -> pure (expectPlan (demoPlanSteps (Substrate WindowsCpu Amd64) root hostCfg)))
    map stepLabel (postHandoffStepsForFrame "host-orchestrator-0" plan) @?= []
    concatMap stepServiceActivationDeclarations (NonEmpty.toList (stepPlanSteps plan)) @?= []
    hostAcceleratorSubstrate (Substrate WindowsCpu Amd64) @?= False

assertDaemonLaunchSuppliesAbsoluteOperands :: IO ()
assertDaemonLaunchSuppliesAbsoluteOperands = do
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

assertFailedStartupQuotesChildOutput :: IO ()
assertFailedStartupQuotesChildOutput = do
    assertBool
        "an empty retention produced a banner"
        (null (renderRetainedDaemonOutput (T.pack "   \n")))
    let quoted = renderRetainedDaemonOutput (T.pack "metal: no usable device\n")
    assertBool
        ("the daemon's cause was dropped: " ++ quoted)
        ("metal: no usable device" `isInfixOf` quoted)
    attempts <- newIORef ([] :: [String])
    let capture = modifyIORef' attempts (++ ["capture"]) >> pure (Right "daemon could not open its device")
        cleanup = modifyIORef' attempts (++ ["cleanup"]) >> pure (Left (toException (userError "cleanup could not stop process")))
        failWith cause = try (finishDaemonStartup id capture cleanup (Left cause)) :: IO (Either SomeException ())
    failed <- failWith (toException (userError "daemon never answered readiness"))
    diagnostic <- either (pure . displayException) (const (assertFailure "startup failure was swallowed")) failed
    forM_ ["daemon never answered readiness", "daemon could not open its device", "cleanup could not stop process"] $ \detail ->
        assertBool diagnostic (detail `isInfixOf` diagnostic)
    readIORef attempts >>= (@?= ["capture", "cleanup"])
    cancelled <- failWith (toException UserInterrupt)
    either (\failure -> fromException failure @?= Just UserInterrupt) (const (assertFailure "startup cancellation was swallowed")) cancelled
    readIORef attempts >>= (@?= ["capture", "cleanup", "cleanup"])

    let untracked = untrackedCleanupRefusal (Right ()) (Right ()) (Left (toException (userError "terminate refused"))) (Right Nothing)
    assertBool untracked ("terminate refused" `isInfixOf` untracked)

assertWindowsDaemonLaunchesHidden :: IO ()
assertWindowsDaemonLaunchesHidden = do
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
    forM_ hostAcceleratorDaemonArgs $ \element ->
        assertBool
            ("the Windows launch drops the daemon argument " ++ element)
            (powerShellQuoteArg element `isInfixOf` windowsScript)
    let argumentList = "-ArgumentList @(" ++ intercalate ", " (map powerShellQuoteArg hostAcceleratorDaemonArgs) ++ ")"
    assertBool
        "the Windows launch argument list is the identity matcher's argv"
        (argumentList `isInfixOf` windowsScript)

assertIdentityResolvesRelativeRoots :: IO ()
assertIdentityResolvesRelativeRoots = do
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

assertStopDecisionTable :: IO ()
assertStopDecisionTable = do
    let facts pidFile owner = HostDaemonStopFacts pidFile owner Nothing Nothing Nothing Nothing
        recorded = PidFileRecorded "4242"
    -- Nothing recorded: no action.
    hostDaemonStopStep (facts PidFileAbsent False) @?= StopNothing
    -- A claim with no pid, left by a kill between the claim and the pid write.
    hostDaemonStopStep (facts PidFileAbsent True) @?= StopScan
    hostDaemonStopStep ((facts PidFileAbsent True){factUnrecordedRunning = Just False}) @?= StopRelease
    hostDaemonStopStep ((facts PidFileAbsent True){factUnrecordedRunning = Just True}) @?= StopRefuseUnrecorded
    -- The same claim with an empty pid file.
    hostDaemonStopStep (facts PidFileEmpty True) @?= StopScan
    hostDaemonStopStep ((facts PidFileEmpty True){factUnrecordedRunning = Just False}) @?= StopRelease
    hostDaemonStopStep ((facts PidFileEmpty True){factUnrecordedRunning = Just True}) @?= StopRefuseUnrecorded
    -- A recorded pid asks for a graceful exit first.
    hostDaemonStopStep (facts recorded True) @?= StopGraceful "4242"
    hostDaemonStopStep ((facts recorded True){factGracefulExit = Just True}) @?= StopRemovePid
    hostDaemonStopStep ((facts recorded True){factGracefulExit = Just False}) @?= StopProbe "4242"
    -- A dead or reused pid is removed without a signal.
    let survived = (facts recorded True){factGracefulExit = Just False}
    hostDaemonStopStep (survived{factIdentityOurs = Just False}) @?= StopRemovePid
    -- Only a pid whose identity is still ours is forced.
    hostDaemonStopStep (survived{factIdentityOurs = Just True}) @?= StopForce "4242"
    hostDaemonStopStep (survived{factIdentityOurs = Just True, factForcedExit = Just True}) @?= StopRemovePid
    -- A survivor of the forced stop preserves the pid file and refuses.
    hostDaemonStopStep (survived{factIdentityOurs = Just True, factForcedExit = Just False}) @?= StopRefuseSurvivor "4242"
    -- A pid with no owner, or an empty pid file with no owner, refuses.
    hostDaemonStopStep (facts recorded False) @?= StopRefuseDisagreement
    hostDaemonStopStep (facts PidFileEmpty False) @?= StopRefuseDisagreement

assertNoSignalBeforeIdentityMatch :: IO ()
assertNoSignalBeforeIdentityMatch = do
    let facts pidFile owner graceful identity forcedExit =
            hostDaemonStopStep (HostDaemonStopFacts pidFile owner graceful identity forcedExit Nothing)
        forced step = case step of StopForce _ -> True; _ -> False
    assertBool "a forced stop before any identity probe" $
        not (any forced [facts (PidFileRecorded "7") True graceful Nothing force | graceful <- [Nothing, Just False, Just True], force <- [Nothing, Just False, Just True]])
    assertBool "a forced stop against a mismatched identity" $
        not (any forced [facts (PidFileRecorded "7") True graceful (Just False) force | graceful <- [Nothing, Just False, Just True], force <- [Nothing, Just False, Just True]])

assertPosixIdentityScanMatchesOwnCommand :: IO ()
assertPosixIdentityScanMatchesOwnCommand = do
    let listing = "  101 /usr/bin/ssh-agent\n  202 /repo/daemon service run\n  303 /repo/daemon project up\n"
    hostDaemonScanMatches "/repo/daemon" listing @?= True
    hostDaemonScanMatches "/repo/daemon" "  101 /usr/bin/ssh-agent\n  303 /repo/daemon project up\n  404 /repo/daemon-old service run\n" @?= False
    hostDaemonScanMatches "/repo/daemon" "" @?= False

assertTeardownAcceptsNeverUsedStores :: IO ()
assertTeardownAcceptsNeverUsedStores = withCommandsTempDirectory assertNeverUsedStoresPass
  where
    assertNeverUsedStoresPass root = do
        verifyHarnessHostArtifacts root (Just root)
        doesDirectoryExist (root </> ".build") >>= (@?= False)
        doesDirectoryExist (root </> ".hostbootstrap") >>= (@?= False)

assertTeardownRefusesRetainedPid :: IO ()
assertTeardownRefusesRetainedPid =
    withCommandsTempDirectory $ \root -> do
        let daemonDirectory = root </> ".build" </> "accelerator-daemon"
        createDirectoryIfMissing True daemonDirectory
        writeFile (daemonDirectory </> "hostbootstrap-demo.accelerator.pid") "1234\n"
        assertHostTeardownRefused "PID remains" root Nothing

assertTeardownRefusesCurrentDaemonOwner :: IO ()
assertTeardownRefusesCurrentDaemonOwner = withCommandsTempDirectory assertCurrentDaemonOwnerRefused
  where
    assertCurrentDaemonOwnerRefused root = do
        (store, key) <- openTeardownDaemonStore root
        claimed <- withProtectedEntry store $ \session ->
            compareAndSwapProtectedRecord session key ExpectAbsent "hostbootstrap-demo/accelerator-daemon\n"
        _ <- either (assertFailure . show) pure claimed
        let daemonDirectory = root </> ".build" </> "accelerator-daemon"
        doesFileExist (daemonDirectory </> "hostbootstrap-demo.accelerator.pid") >>= (@?= False)
        doesDirectoryExist (daemonDirectory </> "hostbootstrap-demo.accelerator.owner") >>= (@?= False)
        doesDirectoryExist (daemonDirectory </> "hostbootstrap-demo.accelerator.operation") >>= (@?= False)
        assertHostTeardownRefusedAs ["ownership remains"] root Nothing

assertTeardownRefusesHeldDaemonEntry :: IO ()
assertTeardownRefusesHeldDaemonEntry = withCommandsTempDirectory assertHeldDaemonEntryRefused
  where
    assertHeldDaemonEntryRefused root = do
        (store, _) <- openTeardownDaemonStore root
        held <- withProtectedEntry store (assertRefusedWhileHeld root)
        either (assertFailure . show) pure held
        verifyHarnessHostArtifacts root Nothing
    assertRefusedWhileHeld root _ = do
        -- The holder is this very thread, so the entry is not re-entrant.
        assertHostTeardownRefused "cannot inspect host accelerator daemon" root Nothing
        -- Another thread meets a held entry as a live lifecycle operation.
        outcome <- newEmptyMVar
        _ <- forkIO (try (assertHostTeardownRefused "lifecycle operation remains active" root Nothing) >>= putMVar outcome)
        seen <- timeout 10000000 (takeMVar outcome)
        maybe (assertFailure "the cross-thread teardown check did not finish") (either (\failure -> assertFailure (show (failure :: SomeException))) pure) seen
        pure (Right ())

assertTeardownAcceptsReleasedDaemonOwner :: IO ()
assertTeardownAcceptsReleasedDaemonOwner = withCommandsTempDirectory assertReleasedDaemonOwnerAccepted
  where
    assertReleasedDaemonOwnerAccepted root = do
        (store, key) <- openTeardownDaemonStore root
        released <- withProtectedEntry store (claimThenRelease key)
        either (assertFailure . show) pure released
        verifyHarnessHostArtifacts root Nothing
    claimThenRelease key session = do
        claimed <- compareAndSwapProtectedRecord session key ExpectAbsent "hostbootstrap-demo/accelerator-daemon\n"
        case claimed of
            Left failure -> pure (Left failure)
            Right version -> compareAndDeleteProtectedRecord session key (ExpectVersion version)

assertTeardownRefusesCurrentWallReceipt :: IO ()
assertTeardownRefusesCurrentWallReceipt = withCommandsTempDirectory assertCurrentWallReceiptRefused
  where
    assertCurrentWallReceiptRefused root = do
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

assertTeardownRefusesHeldWallEntry :: IO ()
assertTeardownRefusesHeldWallEntry = withCommandsTempDirectory assertHeldWallEntryRefused
  where
    assertHeldWallEntryRefused root = do
        (store, _) <- openTeardownWallStore root
        held <- withProtectedEntry store $ \_ -> do
            assertHostTeardownRefused "cannot inspect global WSL2 wall" root (Just root)
            pure (Right ())
        either (assertFailure . show) pure held
        verifyHarnessHostArtifacts root (Just root)

assertTeardownDoesNotMistakeFailedOpens :: IO ()
assertTeardownDoesNotMistakeFailedOpens = withCommandsTempDirectory assertFailedOpensAreRefused
  where
    assertFailedOpensAreRefused root = do
        let daemonDirectory = root </> ".build" </> "accelerator-daemon"
            wallDirectory = root </> ".hostbootstrap"
        createDirectoryIfMissing True daemonDirectory
        writeFile (daemonDirectory </> ".claims") "not a store directory"
        assertHostTeardownRefused "cannot inspect" root Nothing
        removeFile (daemonDirectory </> ".claims")
        createDirectory wallDirectory
        writeFile (wallDirectory </> "global-wall") "not a store directory"
        assertHostTeardownRefused "cannot inspect the global WSL2 wall" root (Just root)

assertPidReadReleasesFile :: IO ()
assertPidReadReleasesFile = do
    tmp <- getTemporaryDirectory
    (pidPath, handle) <- openTempFile tmp "hostbootstrap-accelerator.pid"
    hPutStr handle "1234\n"
    hClose handle
    readHostAcceleratorDaemonPid pidPath >>= (@?= "1234")
    removeFile pidPath
    doesFileExist pidPath >>= (@?= False)

assertPidParserRejectsNumericPrefixes :: IO ()
assertPidParserRejectsNumericPrefixes = do
    tmp <- getTemporaryDirectory
    (pidPath, handle) <- openTempFile tmp "hostbootstrap-accelerator-invalid.pid"
    hPutStr handle "1234junk\n"
    hClose handle
    parsed <- try (readHostAcceleratorDaemonPid pidPath `finally` removeFile pidPath) :: IO (Either IOException String)
    case parsed of
        Left failure -> assertBool ("the refusal does not name the invalid pid file: " ++ show failure) ("invalid pid file" `isInfixOf` show failure)
        Right pid -> assertFailure ("an invalid pid was truncated into another process id: " ++ pid)

assertTeardownRequiresExecutableIdentity :: IO ()
assertTeardownRequiresExecutableIdentity = do
    let exe = "C:\\repo\\.build\\accelerator-daemon\\hostbootstrap-demo"
        validWindows = map toUpperAscii exe ++ "\r\n\"" ++ map toUpperAscii exe ++ "\" service run\r\n"
        validCimWindows = exe ++ "\r\n\"" ++ exe ++ "\" \"service\" \"run\"\r\n"
        projectUpWindows = exe ++ "\r\n\"" ++ exe ++ "\" project up\r\n"
    hostDaemonIdentityMatches True exe (Right (ExitSuccess, validWindows, "")) @?= True
    hostDaemonIdentityMatches True exe (Right (ExitSuccess, validCimWindows, "")) @?= True
    hostDaemonIdentityMatches True exe (Right (ExitSuccess, projectUpWindows, "")) @?= False
    hostDaemonIdentityMatches True exe (Right (ExitSuccess, "C:\\Windows\\System32\\notepad.exe\r\nnotepad.exe\r\n", "")) @?= False
    hostDaemonIdentityMatches True exe (Right (ExitSuccess, "C:\\other\\impostor.exe\r\n\"" ++ exe ++ "\" service run\r\n", "")) @?= False
    hostDaemonIdentityMatches True exe (Right (ExitSuccess, exe ++ "\r\n", "")) @?= False
    hostDaemonIdentityMatches False "/repo/daemon" (Right (ExitSuccess, "/repo/daemon service run\n", "")) @?= True
    hostDaemonIdentityMatches False "/repo/daemon" (Right (ExitSuccess, "/repo/daemon project up\n", "")) @?= False
    hostDaemonIdentityMatches False "/repo/daemon" (Right (ExitSuccess, "/repo/daemon-old service run\n", "")) @?= False

assertBridgeMapsFloatToNumber :: IO ()
assertBridgeMapsFloatToNumber = withCommandsTempDirectory assertFloatBecomesNumber
  where
    assertFloatBecomesNumber dir = do
        writeBridge dir
        generated <- readFile' (dir </> "HostBootstrapDemo" </> "Web" </> "Api.purs")
        assertBool "Float fields use PureScript Number" ("result :: Number" `isInfixOf` generated)
        assertBool "the generated module has no Haskell-only GHC.Types import" (not ("GHC.Types" `isInfixOf` generated))

assertDemoRegistersServiceVariants :: IO ()
assertDemoRegistersServiceVariants =
    serviceVariantNames demoServices @?= ["web", "accelerator"]

assertWebRoleBindsListenersAtAcquire :: IO ()
assertWebRoleBindsListenersAtAcquire = do
    (publicNumber, publicHeld) <- openFreePort
    (ingressNumber, ingressHeld) <- openFreePort
    Socket.close publicHeld
    Socket.close ingressHeld
    publicRole <- either assertFailure (pure . PublicPort) (portFromNatural (fromIntegral publicNumber))
    ingressRole <- either assertFailure (pure . AcceleratorPort) (portFromNatural (fromIntegral ingressNumber))
    let request name = either (error . show) id (mkRoleResourceRequest name False)
        names = ["public-listener", "accelerator-ingress-listener"]
        loopback number = Socket.SockAddrInet (fromIntegral number) (Socket.tupleToHostAddress (127, 0, 0, 1))
        connectOnce number = bracket (Socket.socket Socket.AF_INET Socket.Stream Socket.defaultProtocol) Socket.close $ \client -> Socket.connect client (loopback number)
    served <- newIORef ([] :: [(T.Text, Int)])
    (roleBackend, backend) <- webRoleBackends (WebRoleFields "message" (WebServiceConfig publicRole ingressRole))
    acquired <- traverse (serviceAcquireResource roleBackend . request) names
    acquired @?= [Acquired, Acquired]
    probed <- traverse (serviceProbeResource roleBackend . request) names
    probed @?= [ProbeReadyNow, ProbeReadyNow]
    -- Both listeners already accept connections before anything is served on them.
    forM_ [publicNumber, ingressNumber] connectOnce
    let record name _hub socket = do
            bound <- Socket.getSocketName socket
            modifyIORef' served ((name, case bound of Socket.SockAddrInet number _ -> fromIntegral number; _ -> -1) :)
    outcome <- backendServe backend [(n, record n) | n <- names]
    released <- traverse (serviceReleaseResource roleBackend . request) names
    refused <- try (connectOnce publicNumber) :: IO (Either IOException ())
    recorded <- readIORef served
    sort recorded @?= sort [("public-listener", fromIntegral publicNumber), ("accelerator-ingress-listener", fromIntegral ingressNumber)]
    -- The fake applications return at once, which the linked lifetime reports rather than hides.
    assertBool ("serving returns a linked-listener failure, saw " ++ show outcome) (either ("stopped unexpectedly" `T.isInfixOf`) (const False) outcome)
    released @?= [Released, Released]
    assertBool "release closed the public listener" (either (const True) (const False) refused)

assertOccupiedPortRefusesAtAcquire :: IO ()
assertOccupiedPortRefusesAtAcquire = do
    (occupiedNumber, occupied) <- openWildcardHeldPort
    publicRole <- either assertFailure (pure . PublicPort) (portFromNatural (fromIntegral occupiedNumber))
    ingressRole <- either assertFailure (pure . AcceleratorPort) (portFromNatural 9091)
    let request name = either (error . show) id (mkRoleResourceRequest name False)
    (roleBackend, backend) <- webRoleBackends (WebRoleFields "message" (WebServiceConfig publicRole ingressRole))
    acquired <- serviceAcquireResource roleBackend (request "public-listener")
    unknown <- serviceAcquireResource roleBackend (request "elsewhere")
    missing <- backendServe backend [("public-listener", \_ _ -> pure ())]
    Socket.close occupied
    case acquired of
        AcquireFailed detail -> assertBool ("the refusal names the listener, saw " ++ show detail) ("cannot bind public-listener" `T.isInfixOf` detail)
        other -> assertFailure ("an occupied port was acquired: " ++ show other)
    case unknown of
        AcquireFailed _ -> pure ()
        other -> assertFailure ("an undeclared listener was acquired: " ++ show other)
    missing @?= Left "no socket was acquired for public-listener"

assertAcceleratorRoleFields :: IO ()
assertAcceleratorRoleFields = do
    let acceleratorCfg =
            projectConfigForRole "hostbootstrap-demo" "hostbootstrap-demo" "/srv" "docker/Dockerfile" demoDefaultResources demoDefaultDeployConfig demoDefaultMessage Context.Daemon
        selectedWire registryFor =
            withProductionProjectCodec @ProjectConfig @() $ \baseCodec ->
                withFinalizedServiceRegistry baseCodec registryFor $ \_ registry ->
                    withSelectedServiceProgram "verified-config-digest" (inspectLocalContext (context acceleratorCfg)) acceleratorCfg registry $
                        \_ roleCodec role _ _ -> renderValidatedServiceRequest roleCodec role
    wire <- either assertFailure pure (selectedWire (demoServicesFor (Just testAcceleratorLaunch)))
    forM_ ["/work/accelerator.ready", "/work/accelerator.shutdown", "linux-cpu", "amd64", "ws://127.0.0.1:30081/api/accelerator/daemon"] $ \expected ->
        assertBool ("the accelerator wire omits " ++ expected) (T.pack expected `T.isInfixOf` wire)
    -- Without a launch there is nothing to carry, so the projection refuses instead of inventing a value.
    case selectedWire (demoServicesFor Nothing) of
        Left refusal -> assertBool ("the refusal names the launch, saw " ++ refusal) ("launch" `isInfixOf` refusal)
        Right _ -> assertFailure "the accelerator role was projected without a launch"
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    services <- maybe (assertFailure "demoServicesFor is not a top-level declaration") pure (declarationSlice "demoServicesFor" commandsSource)
    let accelerator = snd (breakOn "    runAccelerator _params" services)
    forM_ ["lookupEnv", "getEnv", "detect", "NetworkListenName", "bindListenerSocket", "\"listener\""] $ \forbidden ->
        assertBool ("the accelerator role names " ++ forbidden) (not (forbidden `isInfixOf` accelerator))
    forM_ ["NetworkConnectName", "call (demoRequiredHandle", "work (demoRequiredHandle"] $ \required ->
        assertBool ("the accelerator role lost " ++ required) (required `isInfixOf` services)

assertDemoRegistersFullConfigArtifacts :: IO ()
assertDemoRegistersFullConfigArtifacts =
    map artifactName demoArtifacts
        @?= ["demoWeb", "demoWebApp", "demoProjectProduction", "demoProjectHarness"]

assertCodecsRetainOneSpecificationDigest :: IO ()
assertCodecsRetainOneSpecificationDigest = do
    let roleConfig context' =
            projectConfigForRole
                "hostbootstrap-demo"
                "hostbootstrap-demo"
                "/srv"
                "docker/Dockerfile"
                demoDefaultResources
                demoDefaultDeployConfig
                demoDefaultMessage
                context'
        roleFacts codec registry =
            ( projectCodecSpecDigest codec
            , serviceRoleSchemaFamilies registry
            , map (selectedRoleDigest codec registry) [roleConfig Context.ClusterService, roleConfig Context.Daemon]
            )
        selectedRoleDigest codec registry cfg =
            either (Left . show) Right $
                withSelectedServiceProgram
                    "verified-config-digest"
                    (inspectLocalContext (context cfg))
                    cfg
                    registry
                    (\identity roleCodec _ _ _ -> (serviceIdText identity, roleCodecSpecDigest roleCodec == projectCodecSpecDigest codec))
        (digest, schemas, roleDigests) =
            withProductionProjectCodec @ProjectConfig @() $ \baseCodec ->
                withFinalizedServiceRegistry baseCodec (demoServicesFor (Just testAcceleratorLaunch)) roleFacts
    assertBool "finalized digest is populated" (not (T.null digest))
    roleDigests @?= [Right ("web", True), Right ("accelerator", True)]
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

assertSelectedWiresContainOnlyRoleFields :: IO ()
assertSelectedWiresContainOnlyRoleFields = do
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
                withFinalizedServiceRegistry baseCodec (demoServicesFor (Just testAcceleratorLaunch)) (selectedRoleWire cfg)
        selectedRoleWire cfg _ registry =
            withSelectedServiceProgram
                "verified-config-digest"
                (inspectLocalContext (context cfg))
                cfg
                registry
                ( \identity codec request _ _ ->
                    ( serviceIdText identity
                    , requestVerifiedDigest request
                    , renderValidatedServiceRequest codec request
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

assertEachRoleDeclaresOwnEffectRow :: IO ()
assertEachRoleDeclaresOwnEffectRow = do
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
                    (demoServicesFor (Just testAcceleratorLaunch))
                    ( \_ registry ->
                        withSelectedServiceProgram
                            "verified-config-digest"
                            (inspectLocalContext (context cfg))
                            cfg
                            registry
                            (\_ _ _ declared _ -> declaredEffectList declared)
                    )
    webDeclared <- either (fail . show) pure (declaredFor webCfg)
    acceleratorDeclared <- either (fail . show) pure (declaredFor acceleratorCfg)
    -- The web role reaches the durable root; the accelerator does not.
    webDeclared @?= [NetworkListen, DurableStore]
    -- The accelerator dials the web ingress and runs a worker process; it binds no listener,
    -- and the web role neither dials nor spawns.
    acceleratorDeclared @?= [NetworkConnect, ProcessSpawn]
    -- Neither is the union: least authority is a property of the
    -- declaration, so a widening shows up as a diff here.
    assertBool
        "the web role does not declare process spawn"
        (ProcessSpawn `notElem` webDeclared)
    assertBool
        "the accelerator does not declare durable store"
        (DurableStore `notElem` acceleratorDeclared)
    assertBool
        "the accelerator does not declare a listener"
        (NetworkListen `notElem` acceleratorDeclared)

assertCommonEnvelopeAgrees :: IO ()
assertCommonEnvelopeAgrees = do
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
        withFinalizedServiceRegistry baseCodec demoServices (assertEnvelopeAgreesFor webCfg)
  where
    assertEnvelopeAgreesFor webCfg codec registry = do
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
            (assertRoleWireAgrees fullValidation)
            & either (assertFailure . show) id
    assertRoleWireAgrees fullValidation _ roleCodec request _ _ = do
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

assertProviderFamilyReportsOneGeneration :: IO ()
assertProviderFamilyReportsOneGeneration = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    let observing = filter (isInfixOf "withNodeObservedResource execution") (lines commandsSource)
    assertBool
        "the exact VM provider, the exact VM share and the Direct provider each observe their resource once"
        (length observing == 3)
    assertBool
        "every provider-family observation names the one stable generation"
        (all (isInfixOf "providerFamilyGeneration") observing)
    assertBool
        "the guest alias observes the same generation"
        ("(providerFamilyGeneration, resourceHandleObservationVersion" `isInfixOf` commandsSource)
    assertBool
        "the gate fence rotates between lifecycle commands and is never read as a resource generation"
        (not ("preparedGateFence" `isInfixOf` commandsSource))

assertDirectBuildUsesAuthenticatedChannel :: IO ()
assertDirectBuildUsesAuthenticatedChannel = do
    outer <- requireOuterCheckout
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    dockerfileSource <- readFile' "docker/Dockerfile"
    dockerIgnoreSource <- readFile' (outerPath outer [".dockerignore"])
    coreCommandSource <- readFile' (outerPath outer ["core", "hostbootstrap-core", "src", "HostBootstrap", "Command.hs"])
    let coordinatorTail = fromMaybe "" (declarationSlice "runAuthenticatedDirectImageBuild" commandsSource)
        coordinator = maybe coordinatorTail (`take` coordinatorTail) (substringOffset "withAuthenticatedVmBuildSecrets ::" coordinatorTail)
        vmBootstrap = fromMaybe "" (declarationSlice "runVmImageBuild" commandsSource) ++ fromMaybe "" (declarationSlice "buildVmProjectImage" commandsSource)
        coordinatorStages =
            [ "stageBuildContext repoRoot staged"
            , "installedBuildSigningKey"
            , "measureBinaryDigest executable"
            , "measureSourceDigest (staged </> \"demo\")"
            , "BuildBinding"
            , "signBuildGrant coordinator binding"
            , "renderBuildChannel channel"
            , "directImageBuildArgs"
            ]
        dockerStages =
            [ "COPY quality /workspace/quality"
            , "COPY demo /workspace/demo"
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
    assertBool "the exported image is not verified after the Direct build" ("verifyDirectProjectImage cfg" `isInfixOf` coordinator)
    assertBool "image-build check-code does not require the fixed channel" ("/run/secrets/hostbootstrap-build-channel" `isInfixOf` coreCommandSource)
    assertBool "the Direct call site still invokes raw docker build" ("runAuthenticatedDirectImageBuild parentCfg cfg repoRoot repoRootCfg pinnedBase verificationKeyHex" `isInfixOf` commandsSource)
    assertBool "the Direct coordinator does not delegate its argv to the value-level builder" ("directImageBuildArgs repoRootCfg pinnedBase handoffKeyHex activationKeyHex builderContext" `isInfixOf` unwords (words coordinator))
    assertBool "the VM call site omits published-base digest resolution" ("pinnedBase <- resolvePublishedBaseInVM cfg provider mAuth" `isInfixOf` vmBootstrap)
    assertBool "the VM call site omits authenticated BuildKit secrets" ("withAuthenticatedVmBuildSecrets parentCfg cfg provider (repoRootOfProjectRoot cwd)" `isInfixOf` vmBootstrap)
    assertBool "the exported image is not verified after the VM build" ("    verifyVmProjectImage cfg provider\n    putStrLn" `isInfixOf` vmBootstrap)
    assertBool "authority state is still admitted to the Docker context" (".hostbootstrap/" `isInfixOf` dockerIgnoreSource)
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

assertStagersCarryEveryDockerfileCopy :: IO ()
assertStagersCarryEveryDockerfileCopy = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    dockerfileSource <- readFile' "docker/Dockerfile"
    let contextEntries =
            [ entry
            | line <- lines dockerfileSource
            , "COPY " `isPrefixOf` line
            , not ("--from" `isInfixOf` line)
            , entry <- take 1 (drop 1 (words line))
            ]
        segments = words . fmap (\character -> if character == '/' then ' ' else character)
        occurrences needle haystack = length (filter (needle `isPrefixOf`) (tails haystack))
        styleContract = fromMaybe "" (declarationSlice "copyStyleContract" commandsSource)
        isTree entry = '/' `elem` entry || '.' `notElem` entry
        treeCopy entry = "copyBuildTree (repoRoot </> " <> intercalate " </> " (fmap show (segments entry)) <> ") (staged </> "
        assertEntryIsStaged entry =
            if isTree entry
                then
                    assertBool
                        ("the build context must copy the tree the Dockerfile takes: " <> entry)
                        (occurrences (treeCopy entry) commandsSource == 1)
                else do
                    assertBool ("the style contract stage does not name the file the Dockerfile takes: " <> entry) (show entry `isInfixOf` styleContract)
                    assertBool "the build context must stage the style contract" (occurrences "copyStyleContract repoRoot staged\n" commandsSource == 1)
    assertBool "the Dockerfile copies nothing from the build context" (not (null contextEntries))
    assertBool "each of the two stagers must stage the one build context" (occurrences "stageBuildContext repoRoot staged\n" commandsSource == 2)
    forM_ contextEntries assertEntryIsStaged

assertDirectBuildArgvCarriesSecrets :: IO ()
assertDirectBuildArgvCarriesSecrets = do
    let secrets =
            [ ("hostbootstrap-build-channel", "/secrets/channel")
            , ("hostbootstrap-build-verification", "/secrets/verification")
            , ("hostbootstrap-build-coordinator", "/secrets/coordinator")
            , ("hostbootstrap-build-config", "/secrets/config")
            ]
        args = directImageBuildArgs hostCfg "registry.example/base@sha256:0" (replicate 64 'a') (replicate 64 'b') "/builder-context" secrets
        adjacent pair = any (\suffix -> take 2 suffix == pair) (tails args)
        assertSecretIsPassed (secretId, path) = do
            let secretArgument = "id=" <> secretId <> ",src=" <> path
            assertBool ("the BuildKit secret is absent: " <> secretId) (adjacent ["--secret", secretArgument])
    take 1 args @?= ["build"]
    last args @?= "."
    assertBool "the builder named context is absent" (adjacent ["--build-context", "hostbootstrap-builder=/builder-context"])
    assertBool "the build cache is not disabled" ("--no-cache" `elem` args)
    mapM_ assertSecretIsPassed secrets
    assertBool "the build channel secret is absent" (adjacent ["--secret", "id=hostbootstrap-build-channel,src=/secrets/channel"])
    assertBool "the handoff key argument is absent" (adjacent ["--build-arg", "HANDOFF_VERIFICATION_KEY_HEX=" <> replicate 64 'a'])
    assertBool "the activation key argument is absent" (adjacent ["--build-arg", "ACTIVATION_VERIFICATION_KEY_HEX=" <> replicate 64 'b'])
    length (filter (== "--secret") args) @?= length secrets

assertStagedContextExcludesGeneratedEntries :: IO ()
assertStagedContextExcludesGeneratedEntries = do
    mapM_
        (\entry -> assertBool ("a generated entry is staged: " <> entry) (ignoredBuildEntry entry))
        [".git", ".build", ".data", ".hostbootstrap", ".spago", ".coverage", ".mypy_cache", ".ruff_cache", ".pytest_cache", ".tox", ".nox", "dist-newstyle", "node_modules", "output", "public", "test-output", "test-results", "__pycache__", "coverage", "htmlcov", "playwright-report", "target", "build.log", "cabal.lock", "module.pyc"]
    mapM_
        (\entry -> assertBool ("a source entry is excluded: " <> entry) (not (ignoredBuildEntry entry)))
        ["src", "docker", "web", "demo.cabal", "cabal.project"]

assertHarnessSafetyCheckRefusesProduction :: IO ()
assertHarnessSafetyCheckRefusesProduction = withCommandsTempDirectory assertProductionClusterRefused
  where
    assertProductionClusterRefused root = do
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

assertShareReadinessLeavesPerProvider :: IO ()
assertShareReadinessLeavesPerProvider = do
    shareReadinessLeaves "/mnt/share" "/mnt/share/.host-probe" "/mnt/share/.guest-return"
        @?= [ ["test", "-d", "/mnt/share"]
            , ["test", "-w", "/mnt/share"]
            , ["cp", "/mnt/share/.host-probe", "/mnt/share/.guest-return"]
            ]
    shareFilesystemArgs "/mnt/share" @?= ["findmnt", "-n", "-o", "FSTYPE", "--mountpoint", "/mnt/share"]
    shareFilesystemVerdict ProviderIncus "virtiofs\n" @?= True
    shareFilesystemVerdict ProviderIncus "ext4\n" @?= False
    shareFilesystemVerdict ProviderIncus "" @?= False
    shareFilesystemVerdict ProviderLima "9p\n" @?= True
    shareFilesystemVerdict ProviderWsl2 "drvfs\n" @?= True

assertEveryProviderRoutesShareProbe :: IO ()
assertEveryProviderRoutesShareProbe =
    forM_ [ProviderIncus, ProviderLima, ProviderWsl2] $ \kind ->
        fmap length (shareProbeRoutes (selectProviderKind kind demoVMHandles) "/mnt/share" "/mnt/share/.host-probe" "/mnt/share/.guest-return")
            @?= Right 4

assertGuestProbesAreArgumentVectors :: IO ()
assertGuestProbesAreArgumentVectors = do
    networkCloudInitArgs @?= ["timeout", "90", "sudo", "cloud-init", "status", "--wait"]
    networkDnsArgs @?= ["getent", "hosts", "archive.ubuntu.com"]
    dockerInfoArgs @?= ["docker", "info"]
    vmProviderWitnessSteps "vm"
        @?= [(["sudo", "mkdir", "-p", "/run/hostbootstrap"], ""), (["sudo", "tee", "/run/hostbootstrap/vm-provider"], "vm")]
    vmConfigDeliverySteps "vm" "/root/hostbootstrap/demo/.build/hostbootstrap-demo.dhall" "payload"
        @?= [(["mkdir", "-p", "/root/hostbootstrap/demo/.build"], "")]
            ++ vmProviderWitnessSteps "vm"
            ++ [(["tee", "/root/hostbootstrap/demo/.build/hostbootstrap-demo.dhall"], "payload")]
    vmKeyInstallCommands "/tmp/h.pub" "/tmp/a.pub"
        @?= [ ["sudo", "install", "-m", "0644", "/tmp/h.pub", "/usr/local/bin/hostbootstrap-demo.handoff.pub"]
            , ["sudo", "install", "-m", "0644", "/tmp/a.pub", "/usr/local/bin/hostbootstrap-demo.activation.pub"]
            , ["sudo", "cp", "/root/hostbootstrap/demo/.build/hostbootstrap-demo.dhall", "/usr/local/bin/hostbootstrap-demo.dhall"]
            ]
    vmSourceExtractCommands "/root/hostbootstrap" "/tmp/src.tgz" True
        @?= [["rm", "-rf", "/root/hostbootstrap"], ["mkdir", "-p", "/root/hostbootstrap"], ["tar", "-xzf", "/tmp/src.tgz", "-C", "/root/hostbootstrap"], ["rm", "-f", "/tmp/src.tgz"]]
    length (vmSourceExtractCommands "/root/hostbootstrap" "/mnt/c/src.tgz" False) @?= 3
    vmSourceCompletenessArgs "/root/hostbootstrap" @?= ["test", "-f", "/root/hostbootstrap/pyproject.toml"]
    vmBuildContextCommands "/tmp/ctx" "/tmp/ctx.tgz" True
        @?= [["rm", "-rf", "/tmp/ctx"], ["mkdir", "-p", "/tmp/ctx"], ["tar", "-xzf", "/tmp/ctx.tgz", "-C", "/tmp/ctx"], ["rm", "-f", "/tmp/ctx.tgz"]]
    vmBuilderContextCommands "/tmp/builder"
        @?= [["mkdir", "-p", "/tmp/builder"], ["install", "-m", "0755", "/usr/local/bin/hostbootstrap-demo", "/tmp/builder/hostbootstrap-demo"]]
    sha256sumDigest "abc123  /usr/local/bin/hostbootstrap-demo\n" @?= Just "abc123"
    sha256sumDigest "" @?= Nothing
    trimGuestOutput "  guest\n" @?= "guest"
    discardCorruptImageCommands "base:tag"
        @?= [ ["docker", "image", "rm", "--force", "hostbootstrap-demo:local"]
            , ["docker", "image", "rm", "--force", "base:tag"]
            , ["docker", "builder", "prune", "--all", "--force"]
            , ["docker", "image", "prune", "--all", "--force"]
            ]

assertBuildAndPullArgvAreRooted :: IO ()
assertBuildAndPullArgvAreRooted = do
    let buildContext = "/tmp/hostbootstrap-build-buildContext"
        cfg =
            projectConfigForRole
                "hostbootstrap-demo"
                "hostbootstrap-demo"
                "/srv"
                (T.pack (buildContext ++ "/demo/docker/Dockerfile"))
                demoDefaultResources
                demoDefaultDeployConfig
                demoDefaultMessage
                Context.HostOrchestrator
        base = "docker.io/tuee22/hostbootstrap:basecontainer-cpu-amd64"
        baseArgs = dockerBuildArgsWithVerificationKey cfg base (replicate 64 'a') (replicate 64 'b')
        secrets = ["--build-buildContext", "hostbootstrap-builder=/tmp/builder", "--secret", "id=channel,src=/tmp/guest-channel"]
        argv = projectImageBuildArgv buildContext baseArgs secrets
    argv
        @?= [ "--pull"
            , "-f"
            , buildContext ++ "/demo/docker/Dockerfile"
            , "--build-arg"
            , "BASE_IMAGE=" ++ base
            , "-t"
            , "hostbootstrap-demo:local"
            , "--build-arg"
            , "HANDOFF_VERIFICATION_KEY_HEX=" ++ replicate 64 'a'
            , "--build-arg"
            , "ACTIVATION_VERIFICATION_KEY_HEX=" ++ replicate 64 'b'
            , "--no-cache"
            ]
            ++ secrets
            ++ [buildContext]
    assertBool "the build argv carries interpreter text" (all (`notElem` argv) ["cd", "&&", "bash", "sh", "-lc"])
    last argv @?= buildContext
    let secretIndex = length argv - 1 - length secrets
    take (length secrets) (drop secretIndex argv) @?= secrets
    assertBool "--no-cache does not precede the secrets" ("--no-cache" `elem` take secretIndex argv)
    publishedBasePullArgv base @?= ["docker", "pull", base]
    let fixture = LazyChar8.pack "{\"auths\":{\"https://index.docker.io/v1/\":{\"auth\":\"c2VjcmV0LXRva2Vu\"}}}"
    case dockerHubAuthFromConfig fixture of
        Nothing -> assertFailure "the Docker Hub credential fixture was not recognised"
        Just credential -> do
            let payload = registryConfigPayload credential
            assertBool "the payload fixture is empty" (not (T.null payload))
            forM_ [argv, publishedBasePullArgv base] $ \vector ->
                assertBool "an argument carries the registry payload" (not (any (T.unpack payload `isInfixOf`) vector))

assertExportedImageProbesAreArgumentVectors :: IO ()
assertExportedImageProbesAreArgumentVectors = do
    let image = "hostbootstrap-demo:local"
        statArgv = exportedProjectImageStatArgv image
        paths =
            [ "/usr/local/bin/hostbootstrap-demo"
            , "/usr/local/bin/hostbootstrap-demo.dhall"
            , "/usr/local/bin/hostbootstrap-demo.handoff.pub"
            , "/usr/local/bin/hostbootstrap-demo.activation.pub"
            , "/workspace/demo/web/public/app.js"
            ]
    statArgv @?= ["run", "--rm", "--entrypoint", "stat", image, "--format=%s\t%n"] ++ paths
    exportedProjectImageHelpArgv image @?= ["run", "--rm", image, "--help"]
    assertBool "an entrypoint interpreter is in the stat argv" (all (`notElem` statArgv) ["/bin/sh", "sh", "bash", "-ec", "-c"])
    projectImageArchiveProbeArgv image
        @?= ( ["docker", "save", "--output", "/var/tmp/hostbootstrap-demo-image-probe.tar", image]
            , ["rm", "-f", "/var/tmp/hostbootstrap-demo-image-probe.tar"]
            )

assertExportedImageVerdictNamesPath :: IO ()
assertExportedImageVerdictNamesPath = do
    let line size path = size ++ "\t" ++ path ++ "\n"
        good =
            concat
                [ line "1048576" "/usr/local/bin/hostbootstrap-demo"
                , line "512" "/usr/local/bin/hostbootstrap-demo.dhall"
                , line "32" "/usr/local/bin/hostbootstrap-demo.handoff.pub"
                , line "32" "/usr/local/bin/hostbootstrap-demo.activation.pub"
                , line "9000" "/workspace/demo/web/public/app.js"
                ]
        refusedNaming path output = case exportedProjectImageVerdict output of
            Left reason -> assertBool ("the refusal does not name " ++ path ++ ": " ++ reason) (path `isInfixOf` reason)
            Right () -> assertFailure ("the verdict admitted a bad image for " ++ path)
        oversizedHandoffListing = concat (take 2 (lines' good)) ++ line "33" "/usr/local/bin/hostbootstrap-demo.handoff.pub" ++ concat (drop 3 (lines' good))
    exportedProjectImageVerdict good @?= Right ()
    refusedNaming "/workspace/demo/web/public/app.js" (concat (take 4 (lines' good)))
    refusedNaming "/usr/local/bin/hostbootstrap-demo" (line "0" "/usr/local/bin/hostbootstrap-demo" ++ concat (drop 1 (lines' good)))
    refusedNaming "hostbootstrap-demo.activation.pub" (concat (take 3 (lines' good)) ++ line "31" "/usr/local/bin/hostbootstrap-demo.activation.pub" ++ line "9000" "/workspace/demo/web/public/app.js")
    refusedNaming "hostbootstrap-demo.handoff.pub" oversizedHandoffListing

assertNoInterpreterTextReachesGuest :: IO ()
assertNoInterpreterTextReachesGuest = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    forM_ ["\"bash\"", "\"-lc\"", "demoGuestShellArgs", "shellQuoteArg", "shareReadinessCommand"] $ \forbidden ->
        assertBool ("the demo still carries " ++ forbidden) (not (forbidden `isInfixOf` commandsSource))

assertInterpreterArgvTokens :: IO ()
assertInterpreterArgvTokens = do
    interpreterArgvTokens "run = RawCmd \"bash\" [\"-lc\", \"x\"]" @?= ["bash", "-lc"]
    interpreterArgvTokens "stop = runTool cfg PowerShell [\"-NoProfile\", \"-Command\", \"Stop-Process\"]"
        @?= ["PowerShell", "-Command"]
    interpreterArgvTokens "\"          command: [\\\"/bin/sh\\\", \\\"-c\\\"]\"" @?= []
    interpreterArgvTokens "-- RawCmd \"bash\" [\"-lc\", \"x\"]" @?= []
    interpreterArgvTokens "{- RawCmd \"sh\" [\"-ec\"] -}\nx = demoGuestShellArgs" @?= ["demoGuestShellArgs"]

assertCheckCodeRoots :: IO ()
assertCheckCodeRoots = do
    outer <- requireOuterCheckout
    let plan = demoQualityPlan (outerPath outer []) Audit
        argumentsOf tool = [stepArgs step | step <- plan, stepTool step == tool]
    argumentsOf Fourmolu @?= [["--mode", "check", "app", "src", "test"]]
    argumentsOf Hlint @?= [["app", "src"]]
    forM_ ["app", "src", "test"] $ \root -> do
        present <- doesDirectoryExist root
        assertBool ("the formatter root " ++ root ++ " is not a directory of the demo project") present

assertNoOwnLaunchPrimitive :: IO ()
assertNoOwnLaunchPrimitive = do
    sources <- (++) <$> SourceGuard.readHaskellSources "src" <*> SourceGuard.readHaskellSources "app"
    assertBool "no demo production sources were found" (length sources > 1)
    forM_ sources $ \(path, text) -> launchBoundaryViolations path text @?= []
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    assertBool
        "the host daemon launch does not go through the sealed detached launch"
        (SourceGuard.countHaskellIdentifier "withDetachedChild" commandsSource >= 1 && SourceGuard.countHaskellIdentifier "hostAcceleratorDaemonLaunch" commandsSource >= 1)

assertLaunchGuardRefusesOwnLaunch :: IO ()
assertLaunchGuardRefusesOwnLaunch = do
    let own = "launch = createProcess (proc exe args) {close_fds = True, new_session = True}"
    launchBoundaryViolations "src/HostBootstrapDemo/Commands.hs" own
        @?= [ "src/HostBootstrapDemo/Commands.hs names close_fds"
            , "src/HostBootstrapDemo/Commands.hs names new_session"
            , "src/HostBootstrapDemo/Commands.hs names createProcess"
            ]
    launchBoundaryViolations "src/HostBootstrapDemo/Commands.hs" "import System.Process (proc)"
        @?= ["src/HostBootstrapDemo/Commands.hs imports System.Process"]
    launchBoundaryViolations "src/HostBootstrapDemo/Commands.hs" "-- createProcess (proc exe args) {close_fds = True}" @?= []
    launchBoundaryViolations "src/HostBootstrapDemo/Accelerator/Daemon.hs" "import System.Process (createProcess)\nx = createProcess" @?= []

assertNoPreBinaryCheckOrQuoter :: IO ()
assertNoPreBinaryCheckOrQuoter = do
    sources <- (++) <$> SourceGuard.readHaskellSources "src" <*> SourceGuard.readHaskellSources "app"
    forM_ sources assertSourceHasNoRetiredQuoter
    ownQuoterDefinitions "shellQuoteArg :: String -> String\nshellQuoteArg = id\n" @?= ["shellQuoteArg"]
    ownQuoterDefinitions "renderQuoted :: String -> String\nfine :: Int\n" @?= ["renderQuoted"]
    ownQuoterDefinitions "-- quoteArg :: String\nfine :: Int\n" @?= []
  where
    assertSourceHasNoRetiredQuoter (path, text) = do
        SourceGuard.countHaskellIdentifier "checkHostMinimums" text @?= 0
        SourceGuard.countHaskellTokenSequence ["module", "HostBootstrap", ".", "HostPrereqs"] text @?= 0
        forM_ ["quoteShell", "psQuote", "shellQuote", "powerShellQuote", "shellQuoteArg"] $ \spelling ->
            assertBool (path ++ " names the retired quoter " ++ spelling) (SourceGuard.countHaskellIdentifier spelling text == 0)
        ownQuoterDefinitions text @?= []

assertGuestCompilerPinAgrees :: IO ()
assertGuestCompilerPinAgrees = do
    outer <- requireOuterCheckout
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    coreProject <- readFile' (outerPath outer ["core", "cabal.project"])
    demoProjectFile <- readFile' "cabal.project"
    bootstrapper <- readFile' (outerPath outer ["hostbootstrap", "bootstrap.py"])
    coreCabal <- readFile' (outerPath outer ["core", "hostbootstrap-core", "hostbootstrap-core.cabal"])
    demoCabal <- readFile' "hostbootstrap-demo.cabal"
    let tokens = SourceGuard.haskellTokens commandsSource
        guestPins = [read quoted | (name : quoted : _) <- tails tokens, name == "PinnedToolchain", take 1 quoted == "\""] :: [String]
        lineValues prefix text = [drop (length prefix) line | line <- lines text, prefix `isPrefixOf` line]
        bootstrapPins = [takeWhile (/= '"') (drop 1 (dropWhile (/= '"') line)) | line <- lines bootstrapper, "GHC_VERSION: str" `isPrefixOf` line]
    version <- case guestPins of
        [pin] -> pure pin
        other -> assertFailure ("the demo does not spell exactly one guest compiler pin: " ++ show other)
    lineValues "with-compiler: ghc-" coreProject @?= [version]
    lineValues "with-compiler: ghc-" demoProjectFile @?= [version]
    bootstrapPins @?= [version]
    lineValues "tested-with: GHC ==" coreCabal @?= [version]
    lineValues "tested-with: GHC ==" demoCabal @?= [version]

assertWallObservedThroughPresenceProjection :: IO ()
assertWallObservedThroughPresenceProjection = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    observer <- maybe (assertFailure "checkHarnessHostArtifacts is not a top-level declaration") pure (declarationSlice "checkHarnessHostArtifacts" commandsSource)
    SourceGuard.countHaskellIdentifier "hostWallOwnershipPresent" observer @?= 1
    forM_ ["applyCurrentUserGlobalWall", "restoreCurrentUserGlobalWall", "compareAndSwapProtectedRecord", "compareAndDeleteProtectedRecord", "withProtectedEntry"] $ \mutator ->
        assertBool ("the wall teardown observation reaches the mutating " ++ mutator) (SourceGuard.countHaskellIdentifier mutator observer == 0)

assertProviderCommandsUseOwnedInterfaces :: IO ()
assertProviderCommandsUseOwnedInterfaces = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    -- The Lima status read is the only direct provider-tool invocation.
    SourceGuard.countHaskellTokenSequence ["cfg", "Lima"] commandsSource @?= 1
    SourceGuard.countHaskellTokenSequence ["cfg", "Wsl"] commandsSource @?= 0
    SourceGuard.countHaskellTokenSequence ["runTool", "cfg", "Lima", "(", "statusVMArgs"] commandsSource @?= 1
    forM_ ["Lima", "Wsl"] $ \tool ->
        SourceGuard.countHaskellTokenSequence [tool, "["] commandsSource @?= 0
    -- The provider plans and retained-record operations are adopted, not restated.
    forM_
        [ "planProviderStop"
        , "planProviderDelete"
        , "runRetainedProviderStop"
        , "runRetainedProviderDelete"
        , "runRetainedProviderReady"
        , "discoverStrongProviderBackend"
        , "statusVMArgs"
        , "runWsl2ProviderProvisionCall"
        ]
        (assertOwnedInterfaceIsAdopted commandsSource)
  where
    assertOwnedInterfaceIsAdopted commandsSource owned = do
        assertBool (owned ++ " is not used by the demo") (SourceGuard.countHaskellIdentifier owned commandsSource >= 2)
        assertBool (owned ++ " is defined again in the demo") (SourceGuard.countHaskellTokenSequence [owned, "::"] commandsSource == 0)

assertReleaseSitesUseStoredEvidence :: IO ()
assertReleaseSitesUseStoredEvidence = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
    provider <- maybe (assertFailure "demoProviderReverse is not a top-level declaration") pure (declarationSlice "demoProviderReverse" commandsSource)
    -- The Incus branch reaches each release through the retained provider record.
    forM_
        [ ["DeleteFrame", "->", "runRetainedProviderDelete", "backend"]
        , ["ReachFrame", "->", "runRetainedProviderReady", "backend"]
        , ["_", "->", "runRetainedProviderStop", "backend"]
        ]
        $ \route -> SourceGuard.countHaskellTokenSequence route provider @?= 1
    alias <- maybe (assertFailure "demoGuestAliasReverse is not a top-level declaration") pure (declarationSlice "demoGuestAliasReverse" commandsSource)
    -- The guest alias is released only by the shipped ownership transaction's give-back.
    SourceGuard.countHaskellTokenSequence ["guestAliasOwnershipTransaction", "spec", "(", "ShipGiveBackSymbolicLink"] alias @?= 1
    SourceGuard.countHaskellTokenSequence ["Right", "ShippedObjectGivenBack", "->", "Step", ".", "TeardownReleased"] alias @?= 1
    SourceGuard.countHaskellIdentifier "TeardownReleased" alias @?= 2

assertSuiteRegisteredThroughHarnessSeams :: IO ()
assertSuiteRegisteredThroughHarnessSeams = do
    mainSource <- readFile' "app/Main.hs"
    SourceGuard.countHaskellTokenSequence ["projectSpec", "demoTestSuite", "demoCommonQuality", "(", "projectActionExtension", "demoCheckCode", ")", "demoArtifacts", "testConfigCodec", "demoTestInit", "demoAssemble"] mainSource @?= 1
    -- The roots the shared check requires of a checkout: the sources, the suites, the web front end and the browser suite.
    SourceGuard.countHaskellTokenSequence ["commonQualitySourceRoots", "=", "[", "\"app\"", ",", "\"src\"", ",", "\"test\"", ",", "\"web/src\"", ",", "\"playwright/tests\"", "]"] mainSource @?= 1
    case demoTestSuite of
        TestSuite _ _ registered _ _ -> do
            map caseId registered @?= map caseId demoCases
            assertBool "the demo declares a duplicate case id" (length (nub (map caseId registered)) == length registered)
            commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
            dispatcher <- maybe (assertFailure "demoAssert is not a top-level declaration") pure (declarationSlice "demoAssert" commandsSource)
            forM_ registered (assertDemoAssertDispatches dispatcher)
        ScopedTestSuite{} -> assertFailure "the demo suite is scoped, not an assertion-only suite"
  where
    assertDemoAssertDispatches dispatcher registeredCase = do
        let dispatchedId = show (T.unpack (caseIdText (caseId registeredCase)))
        assertBool
            ("demoAssert does not dispatch " ++ show (caseId registeredCase))
            (SourceGuard.countHaskellTokenSequence [dispatchedId, "->"] dispatcher == 1)

assertBuildBindingCarriesPinnedDigest :: IO ()
assertBuildBindingCarriesPinnedDigest = do
    let binding = demoImageBuildBinding "config" "build" "source" "coordinator" "builder"
    -- A golden, independent of how the digest is derived: a change to the runtime
    -- specification must be a deliberate edit of this value, not a silent drift.
    buildSpecDigest binding @?= buildSpecDigestFromText "9cbf93d03abf879c"
    buildBuilderDigest (demoImageBuildBinding "config" "build" "source" "coordinator" "other")
        @?= builderDigestFromText "other"

assertGrantsNameFinalizedSpecification :: IO ()
assertGrantsNameFinalizedSpecification =
    withProductionProjectCodec @ProjectConfig @() $ \baseCodec ->
        withFinalizedServiceRegistry baseCodec demoServices $ \codec _registry ->
            demoImageBuildSpecDigest @?= projectCodecSpecDigest codec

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

linuxSubstrate :: Substrate
linuxSubstrate = Substrate LinuxCpu Amd64

-- | The facts an accelerator launch states, as a fixed fixture.
testAcceleratorLaunch :: AcceleratorLaunch
testAcceleratorLaunch =
    AcceleratorLaunch
        { launchSubstrate = Substrate LinuxCpu Amd64
        , launchReadyFile = "/work/accelerator.ready"
        , launchShutdownFile = Just "/work/accelerator.shutdown"
        , launchIngressEndpoint = "ws://127.0.0.1:30081/api/accelerator/daemon"
        }

-- | Split a text at the first occurrence of a marker; the marker starts the second half.
breakOn :: String -> String -> (String, String)
breakOn marker text = case [length before | (before, rest) <- zip (inits text) (tails text), marker `isPrefixOf` rest] of
    (position : _) -> splitAt position text
    [] -> (text, "")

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
    [ testCase "the activation adopter source checks every input before signing or installation" assertActivationAdopterChecksEveryInput
    , testCase "finalized service projection feeds checked activation DATA and an exact rollout refusal" assertFinalizedProjectionFeedsActivationData
    ]

assertActivationAdopterChecksEveryInput :: IO ()
assertActivationAdopterChecksEveryInput = do
    commandsSource <- readFile' "src/HostBootstrapDemo/Commands.hs"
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

assertFinalizedProjectionFeedsActivationData :: IO ()
assertFinalizedProjectionFeedsActivationData =
    forM_
        [ (Context.ClusterService, "web", ["network-listen", "durable-store"])
        , (Context.Daemon, "accelerator", ["network-connect", "process"])
        ]
        assertActivationDataForRole
  where
    assertActivationDataForRole (kind, expectedService, expectedEffects) = do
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
            withFinalizedServiceRegistry
                baseCodec
                (demoServicesFor (Just testAcceleratorLaunch))
                (assertCheckedActivationFor expectedService expectedEffects expectedFrame serviceCfgWire)
    assertCheckedActivationFor expectedService expectedEffects expectedFrame serviceCfgWire codec registry = do
        serviceCfg <- decodeProjectCodecWithSettings codec Dhall.defaultInputSettings serviceCfgWire
        let selected =
                withSelectedServiceProgram
                    "verified-config-DATA"
                    (inspectLocalContext (context serviceCfg))
                    serviceCfg
                    registry
                    ( \identity roleCodec request effects roleDraft ->
                        ( T.pack (serviceIdText identity)
                        , renderValidatedServiceRequest roleCodec request
                        , map roleEffectName (declaredEffectList effects)
                        , rolePlanDraftDigest roleDraft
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

{- | Hold a listening port on every IPv4 interface, the way the role engine binds it.

Warp's 'openFreePort' holds a specific address, and BSD sockets (macOS) let a wildcard bind with
@SO_REUSEADDR@ share a port with a specific-address holder, so an occupant of the production bind
must itself hold the wildcard address for both hosts to refuse the second bind.
-}
openWildcardHeldPort :: IO (Int, Socket.Socket)
openWildcardHeldPort = do
    sock <- Socket.socket Socket.AF_INET Socket.Stream Socket.defaultProtocol
    ( do
            Socket.setSocketOption sock Socket.ReuseAddr 1
            Socket.bind sock (Socket.SockAddrInet 0 0)
            Socket.listen sock 16
            name <- Socket.getSocketName sock
            case name of
                Socket.SockAddrInet number _ -> pure (fromIntegral number, sock)
                other -> fail ("unexpected socket name " <> show other)
        )
        `onException` Socket.close sock
