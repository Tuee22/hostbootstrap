{-# LANGUAGE CPP #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}

module RecursiveLifecycleSpec (
    fixtureSteps,
    fixtureAuthorityImage,
    fixtureToolEnvironment,
    projectChild,
    runLifecycleChild,
    runLifecycleChildWithRegistryAuth,
    registryCredentialRouteCase,
    runLifecycleFrameChild,
    runLifecycleFixtureClient,
    runLifecycleRoot,
    runCancellationProbe,
    runAdoptedInterruptionProbe,
    runRoutedLiveProbe,
    runExposureObservationProbe,
    nativeReleaseInterruptionCases,
    nativeDestroyTerminalInterruptionCase,
    nativeHarnessClosingInterruptionCases,
    nativeProductionMigrationResourcesCase,
    nativeProductionRegistryMigrationCase,
    nativeProductionProviderGroupCase,
    productionSnapshotRearmCase,
    spawnAdoptedInterruptionProbe,
    runPublicProcess,
    runCrashReverseProcess,
    withFixtureEnvironment,
    withLocalGuestFrame,
    tests,
) where

import ConditionalCase (conditionalAction, conditionalCase)
import Control.Concurrent (forkFinally, forkIO, killThread, threadDelay)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, readMVar, takeMVar, tryPutMVar)
import qualified Control.Exception as Exception
import Control.Monad (join, when)
#if defined(linux_HOST_OS)
import Control.Monad (forM_)
#endif
import Crypto.Error (CryptoFailable (CryptoFailed, CryptoPassed))
import qualified Crypto.PubKey.Ed25519 as Ed25519
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Builder as Builder
import qualified Data.ByteString.Char8 as ByteStringChar8
import qualified Data.ByteString.Lazy as LazyByteString
import Data.Char (toUpper)
import Data.List (elemIndex, findIndex, isInfixOf, isPrefixOf, sortOn)
import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.Map.Strict as Map
import Data.IORef (modifyIORef', newIORef, readIORef, writeIORef)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import qualified Data.Text.IO as TextIO
import qualified FakeCluster
import qualified FakeProvider
import qualified Fixture
import Expect (expectRight)
import qualified HostBootstrap.Activation as Activation
import HostBootstrap.Registry (registryAuthEnvVar, registryHandoffArgument)
import HostBootstrap.Authority (normalizeExecutableIdentity)
#if defined(linux_HOST_OS)
import qualified HostBootstrap.Authority.Kernel as AuthorityKernel
#endif
import qualified HostBootstrap.CLI as CLI
import HostBootstrap.Config.Class (AssemblyRequest (..), ConfigAssembly, ProjectCfg (cfgContext), pureConfigAssembly)
import HostBootstrap.Config.Schema (writeProjectConfigFile)
import HostBootstrap.Cluster.Lifecycle (ClusterDriver (KindDriver), ClusterProfile (Production), clusterKubeconfigPath, clusterName, clusterRuntimeStateDirectory, resolvePlan)
import qualified HostBootstrap.Cluster.Lifecycle as Cluster
import qualified HostBootstrap.Cluster.Ownership as Owned
import HostBootstrap.Context (ContextKind (HostOrchestrator, VMOrchestrator, VMProjectContainer), currentFrame)
import qualified HostBootstrap.Context as Context
import HostBootstrap.Handoff (
    frameWire,
    providerDependencyProbeRequestFields,
    providerDependencyProbeResponseFromFields,
    takeHandoffFrame,
    withProviderDependencyReprobeKernel,
 )
import qualified HostBootstrap.Handoff as Handoff
import qualified HostBootstrap.Handoff.Protocol as Protocol
import qualified HostBootstrap.Handoff.Rooted as RootedWire
import HostBootstrap.Harness (Case (Case), AssertionVerdict (AssertionPass), CaseLifecycle (AssertOnce), LifecycleFailure (LifecycleFailure), SafetyRefusal (SafetyRefusal), TestSuite (TestSuite), mkCaseId)
import HostBootstrap.Digest (sha256Hex)
import HostBootstrap.HostConfig (HostConfig (HostConfig), buildHostConfig, resolveInstalled)
import HostBootstrap.HostTool (HostTool (Docker, Kind), absExePath, mkAbsExe)
import HostBootstrap.Identity.Install (provisionInstalledIdentity)
import HostBootstrap.Lifecycle.Execution (StepExecution, stepExecutionOperationKey, stepExecutionPlanDigest, stepExecutionPreparedGate, stepExecutionSignActivationManifest, stepExecutionTakeProjectedGate, withStepExecutionEffectSuccessor)
#if defined(linux_HOST_OS)
import qualified HostBootstrap.Lifecycle.Session as Session
#endif
import HostBootstrap.Cluster.Shipped (observeShippedClusterExposureAt)
import HostBootstrap.Lift (InVMSelfPath (InVMSelfPath), LocalSelfPath (LocalSelfPath), localContext, mkSelfRef)
import HostBootstrap.Lift.Context (
    ConfigDelivery (ConfigDelivery),
    ContainerLift (ContainerLift),
    ContainerPlacement (ProviderGuestContainer),
    IncusVM (IncusVM),
    LiftContext,
    emptyVMStack,
    inContainer,
    inVM,
    vmContext,
 )
import HostBootstrap.Ownership.Object (OwnershipFault (OwnershipUnsupported))
import HostBootstrap.Ownership.Posix (posixOwnershipRow, posixOwnershipSupported)
import HostBootstrap.Ownership.Primitive (OwnershipPrimitive (rowObserveIdentity), withOwnershipRow)
import HostBootstrap.Protected (Expectation (ExpectAbsent, ExpectVersion), ProtectedRecord, ProtectedStore, RecordKey, compareAndDeleteProtectedRecord, compareAndSwapProtectedRecord, listProtectedRecords, mkRecordKey, mkRecordName, mkRecordSegment, openProtectedStore, protectedRecordBytes, protectedRecordVersion, protectedStoreIdentity, protectedStoreIdentityText, readProtectedRecord, recordKeyText, recordNameIdentity, recordTupleSeparator, recordVersionWord, withProtectedEntry)
import HostBootstrap.Reconcile (PlannedResourceKind (ClusterResourceKind, ProviderResourceKind, RegistryResourceKind))
import qualified HostBootstrap.Reconcile as Reconcile
import HostBootstrap.Step (DelayedEffectGuarantee (NoDelayedEffect), RecoveryObservation (RecoveryEffectAbsent, RecoveryInconclusive), RecoveryObserver, mkRecoveryObserver, observesRecoveryWith)
import HostBootstrap.Step (
    ActivationFrame (..),
    ServiceRole (..),
    ProjectStepId,
    ReversePolicy (ProjectManagedReverse),
    Step,
    StepFrame (StepFrame),
    StepObservation (StepChanged, StepConflict),
    StepPlan,
    TeardownOutcome (TeardownFailed, TeardownRefused, TeardownReleased),
    declaresChartWorkloadResource,
    ClusterObjectProbeDescription (ClusterObjectProbeDescription),
    declaresClusterObjectProbe,
    deployChartStep,
    deployKindStep,
    deployVMStep,
    contextInitStep,
    copySourceStep,
    declaresProviderProbe,
    declaresProviderResource,
    providerResourceAtCurrentFrame,
    ProviderProbeDescription (DirectProviderProbe, IncusProviderProbe),
    declaresServiceActivation,
    declaresEmptyChildFrame,
    declaresEffectPreflight,
    descendsVia,
    descendsTo,
    mkStepPlan,
    postHandoffStep,
    projectStep,
    projectStepId,
    projectsOperation,
    reversedBy,
    withNativeProviderReverse,
    withoutOwnResourceRecord,
 )
import HostBootstrap.Substrate (Arch (Amd64), Substrate (Substrate), SubstrateName (LinuxCpu), detect)
import HostBootstrap.Substrate.Provider.Command (ProviderSizing (ProviderSizing))
import qualified HostBootstrap.Substrate.Provider.Ownership as NativeProvider
import PlatformPath (hostPathAsPosixDescriptor)
import qualified TestDependency as Dependency
import qualified TestExecutionInternal as ExecutionInternal
import qualified HostBootstrap.Readiness.Kernel as ProbeKernel
import TestExecutionInternal (requestStepPendingEffectKernel)
import qualified TestPreparedGate as Prepared
import qualified HostBootstrap.Lifecycle.Session as SessionKernel
import qualified TestRootedPlan as RootedPlan
import System.IO.Unsafe (unsafePerformIO)
import System.Directory (copyFile, createDirectory, createDirectoryIfMissing, doesFileExist, removeFile, renameFile, withCurrentDirectory)
#if defined(linux_HOST_OS)
import System.Directory (findExecutable)
#endif
import System.Environment (getArgs, getEnv, getEnvironment, getExecutablePath, lookupEnv, setEnv, withArgs)
import System.Exit (ExitCode (ExitFailure, ExitSuccess), exitSuccess, exitWith)
import System.FilePath (searchPathSeparator, takeFileName, (<.>), (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Info (os)
import System.IO (hGetContents, hPutStrLn, readFile', stderr, stdin, stdout)
import System.Process (CreateProcess (env, std_in, std_out), ProcessHandle, StdStream (CreatePipe), createProcess, proc, rawSystem, readCreateProcessWithExitCode, readProcessWithExitCode, terminateProcess, waitForProcess, withCreateProcess)
import System.Timeout (timeout)
import Test.Tasty (TestName, TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase, (@?=))
import Text.Read (readMaybe)
#if !defined(mingw32_HOST_OS)
import System.IO.Error (isDoesNotExistError)
import System.Posix.Process (exitImmediately, getProcessGroupIDOf, getProcessID)
import System.Posix.Signals (Handler (Catch, Ignore), installHandler, nullSignal, sigINT, sigKILL, sigTERM, sigUSR1, signalProcess, signalProcessGroup)
import System.Process (getPid, getProcessExitCode)
#endif

tests :: TestTree
tests =
    testGroup
        "RecursiveLifecycleSpec (root/VM/container process-transport fixture)"
        [ testCase "public up crosses two real authenticated process boundaries" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironmentNamed "hostbootstrap-recursive-effect-request" False False $ \root _ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    readFile' (root </> "stdio-probe") >>= (@?= "stdout redirected; stdin EOF\n")
                    lines <$> readFile' (root </> "forward-frames") >>= (@?= ["vm-orchestrator-1", "vm-project-container-2"])
                    executable <- fixtureExecutable root
                    let projectName = normalizeExecutableIdentity executable
                    store <- expectRight =<< openProtectedStore (root </> ".hostbootstrap" </> "authority" </> Text.unpack projectName)
                    rows <- expectRight =<< withProtectedEntry store (\entry -> do
                        keys <- expectRight =<< listProtectedRecords entry
                        records <- mapM (\key -> do
                            record <- expectRight =<< readProtectedRecord entry key
                            pure (recordKeyText key, record)) keys
                        pure (Right records))
                    projectionSuffix <- expectRight (mkRecordName pendingProjectionKey)
                    mapM_ (\suffix -> assertBool ("missing committed child operation " <> Text.unpack suffix)
                        (any (\(key, record) -> "op." `Text.isPrefixOf` key && suffix `Text.isSuffixOf` key
                            && maybe False (ByteStringChar8.isInfixOf "Committed" . protectedRecordBytes) record) rows))
                        ["project.vm", "project.vm-extra", "project.vm-pending", projectionSuffix, "project.container"]
                    let guestBinary = "/usr/local/bin/" <> Text.unpack (normalizeExecutableIdentity executable)
                    readCrossingEvents root
                        >>= ( @?= [ ( "incus"
                                    , ["exec", "fixture-vm", "--cwd", "/", "-T", "--", guestBinary, "--hostbootstrap-lifecycle-child"]
                                    )
                                  , ( "docker"
                                    , [ "run", "--rm", "-i", "--network=host"
                                      , "-e", "HOSTBOOTSTRAP_CURRENT_FRAME=vm-project-container-2"
                                      , "-w", "/"
                                      , "fixture:image", "--hostbootstrap-lifecycle-child"
                                      ]
                                    )
                                  ]
                            )
                    let retainedRows = [(name, record) | (name, Just record) <- rows]
                        catalogs = [protectedRecordBytes row | (_, row) <- retainedRows, isRootedCatalog (protectedRecordBytes row)]
                    length catalogs @?= 1
                    removeFile (root </> Text.unpack projectName <> ".dhall")
                    mapM_ (verifyRetainedChildSnapshots projectName store retainedRows) catalogs
        , testCase "a Harness test run crosses two real authenticated process boundaries and reverses them child-first" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironmentNamed "hostbootstrap-recursive-harness" False False $ \root _ -> do
                    -- The fixture seeds a Production config; a Harness run refuses to overwrite it.
                    seeded <- normalizeExecutableIdentity <$> fixtureExecutable root
                    removeFile (root </> Text.unpack seeded <> ".dhall")
                    runPublicProcess root False "harness" >>= (@?= ExitSuccess)
                    Text.lines <$> TextIO.readFile (root </> "reverse-attempts")
                        >>= -- The matrix has two variants; each unwinds child-first.
                        (@?= concat (replicate 2 ["container", "vm-extra", "vm", "root"]))
                    executable <- fixtureExecutable root
                    let projectName = normalizeExecutableIdentity executable
                    store <- expectRight =<< openProtectedStore (root </> ".hostbootstrap" </> "authority" </> Text.unpack projectName)
                    rows <- expectRight =<< withProtectedEntry store (\entry -> do
                        keys <- expectRight =<< listProtectedRecords entry
                        records <- mapM (\key -> (,) (recordKeyText key) <$> (expectRight =<< readProtectedRecord entry key)) keys
                        pure (Right [(name, record) | (name, Just record) <- records]))
                    let names = map fst rows
                        catalogs = [protectedRecordBytes row | (_, row) <- rows, isRootedCatalog (protectedRecordBytes row)]
                    assertBool ("a mode record survived: " <> show names) (not (any ("mode." `Text.isPrefixOf`) names))
                    doesFileExist (root </> Text.unpack projectName <> ".dhall") >>= (@?= False)
                    length catalogs @?= 4
                    mapM_ (verifyRetainedChildSnapshots projectName store rows) catalogs
        , testCase "the next Harness run releases an externally killed run child-first" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironmentNamed "hostbootstrap-recursive-native-recovery-step-declared" False False $ \root _ -> do
                    executable <- fixtureExecutable root
                    let config = root </> Text.unpack (normalizeExecutableIdentity executable) <.> "dhall"
                    removeFile config
                    _ <- FakeProvider.newProviderFixture (root </> "native-provider") "backend" FakeProvider.ProviderAnswers
                    _ <- FakeCluster.newClusterFixture (root </> "native-cluster") []
                    killLiveHarness root
                    abandoned <- boundFixtureLeases <$> fixtureAuthorityImage root executable
                    abandonedKey <- case abandoned of
                        [(key, _)] -> pure key
                        _ -> assertFailure ("expected one abandoned bound lease, found " <> show abandoned)
                    owned <- recoveredFixtureResources root executable
                    length owned @?= 2
                    mapM_ (\(_, bytes) -> assertBool "the predecessor is owned" (frameWire "owned" `ByteStringChar8.isSuffixOf` bytes)) owned
                    doesFileExist config >>= (@?= True)
                    runPublicProcess root False "recover-harness-reinit" >>= (@?= ExitSuccess)
                    released <- recoveredFixtureResources root executable
                    released @?= map (\(key, bytes) -> (key, ByteStringChar8.take (ByteStringChar8.length bytes - 13) bytes <> frameWire "released")) owned
                    doesFileExist config >>= (@?= False)
                    FakeProvider.recordedProviderMutations (root </> "native-provider") >>= (@?= ["launch", "stop", "delete"])
                    FakeCluster.readNodes (root </> "native-cluster") >>= (@?= [])
                    events <- readCrossingEvents root
                    let selected = [(tool, args) | (tool, args) <- events, ("container" : "rm" : []) == take 2 args || (tool == "incus" && take 2 args == ["delete", "fixture-vm"])]
                    case selected of
                        [("docker", ["container", "rm", "--force", "--volumes", _]), ("incus", _)] -> pure ()
                        _ -> assertFailure ("the retained VM must settle before the provider is deleted: " <> show selected)
                    final <- fixtureAuthorityImage root executable
                    assertBool "the project mode was released" $ all (not . Text.isPrefixOf "mode." . fst) final
                    let leases = [(key, bytes) | (key, Just (_, bytes)) <- final, "lease." `Text.isPrefixOf` key]
                        closed = ("closed\t" `ByteStringChar8.isPrefixOf`)
                    assertBool "the same abandoned lease reached Closed" $
                        maybe False closed (lookup abandonedKey leases)
                    assertBool "no incomplete run lease survived" (all (closed . snd) leases)
        , testCase "an abandoned run's recovered batch releases its hosted registry record" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironmentNamed "hostbootstrap-recursive-native-recovery-managed-registry" False False $ \root _ -> do
                    executable <- fixtureExecutable root
                    let registry = filter (frameWire "project:deploy-registry" `ByteStringChar8.isInfixOf`) . map snd
                    removeFile (root </> Text.unpack (normalizeExecutableIdentity executable) <.> "dhall")
                    _ <- FakeProvider.newProviderFixture (root </> "native-provider") "backend" FakeProvider.ProviderAnswers
                    _ <- FakeCluster.newClusterFixture (root </> "native-cluster") []
                    createDirectoryIfMissing True (root </> "registry-state")
                    writeFile (root </> "registry-state" </> "cluster.kubeconfig") "fixture\n"
                    killLiveHarness root
                    owned <- registry <$> recoveredFixtureResources root executable
                    map (frameWire "owned" `ByteStringChar8.isSuffixOf`) owned @?= [True]
                    runPublicProcess root False "recover-harness-reinit" >>= (@?= ExitSuccess)
                    released <- registry <$> recoveredFixtureResources root executable
                    map (frameWire "released" `ByteStringChar8.isSuffixOf`) released @?= [True]
                    removals <- lines <$> readFile' (root </> "kubectl-calls")
                    assertBool ("the batch did not remove the retained Deployment once: " <> show removals) $
                        case removals of
                            [removal] -> "delete deployment/registry" `isInfixOf` removal
                            _ -> False
        , testCase "an unresolved VM release prevents its abandoned host provider and run from closing" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironmentNamed "hostbootstrap-recursive-native-recovery" False False $ \root _ -> do
                    executable <- fixtureExecutable root
                    let config = root </> Text.unpack (normalizeExecutableIdentity executable) <.> "dhall"
                        nativeCluster = root </> "native-cluster"
                    removeFile config
                    _ <- FakeProvider.newProviderFixture (root </> "native-provider") "backend" FakeProvider.ProviderAnswers
                    _ <- FakeCluster.newClusterFixture nativeCluster []
                    runPublicProcess root False "abandon-harness" >>= (@?= ExitFailure 91)
                    owned <- recoveredFixtureResources root executable
                    original <- fixtureAuthorityImage root executable
                    let leases = boundFixtureLeases original
                    length leases @?= 1
                    nodes <- FakeCluster.readNodes nativeCluster
                    unexpected <- case nodes of
                        (name, _) : _ -> pure (name <> "-foreign")
                        _ -> assertFailure "the abandoned VM has no native owned node"
                    let stranger = (unexpected, FakeCluster.ClusterNode (FakeCluster.fixtureNodeIdentity unexpected) True [])
                    FakeCluster.writeNodes nativeCluster (stranger : nodes)
                    removeFile config
                    runPublicProcess root False "recover-harness" >>= (@?= ExitFailure 1)
                    recoveredFixtureResources root executable >>= (@?= owned)
                    FakeCluster.readNodes nativeCluster >>= (@?= (stranger : nodes))
                    FakeProvider.recordedProviderMutations (root </> "native-provider") >>= (@?= ["launch"])
                    final <- fixtureAuthorityImage root executable
                    boundFixtureLeases final @?= leases
                    assertBool "the already prepared VM session needs an outcome" $
                        any (\(key, value) -> "op." `Text.isPrefixOf` key && maybe False (ByteStringChar8.isInfixOf "EffectOutcomeUnknown" . snd) value) final
        , testCase "two sibling VM frames use their named forward and reverse routes" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironmentNamed "hostbootstrap-recursive-siblings" False False $ \root _ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    Text.lines <$> TextIO.readFile (root </> "forward-frames")
                        >>= (@?= ["vm-orchestrator-1", "vm-orchestrator-secondary"])
                    runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
                    released <- lines <$> readFile' (root </> "reverse-attempts")
                    drop 2 released @?= ["root-secondary", "root"]
                    sortOn id (take 2 released) @?= ["vm-1", "vm-secondary"]
        , testCase "an admitted empty container frame settles from the root and completes" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironmentNamed "hostbootstrap-recursive-empty-container" False False $ \root _ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    -- The container frame ran its own authenticated child, which executed no node.
                    lines <$> readFile' (root </> "forward-frames") >>= (@?= ["vm-orchestrator-1"])
                    crossings <- readCrossingEvents root
                    map fst crossings @?= ["incus", "docker"]
                    executable <- fixtureExecutable root
                    rows <- fixtureAuthorityImage root executable
                    let completedReports =
                            [ report
                            | (key, Just (_, row)) <- rows
                            , "lifecycle-child." `Text.isPrefixOf` key
                            , Just report <- [durableLifecycleReport row]
                            , lifecycleReportTag report == Just "forward-completed"
                            ]
                    assertBool ("every frame, the empty one included, published a completed report: " <> show (length completedReports))
                        (length completedReports >= 2)
                    assertBool "the empty frame committed no operation"
                        (not (any (\(key, _) -> "op." `Text.isPrefixOf` key && "project.container" `Text.isSuffixOf` key) rows))
                    runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
        , testCase "the coordinator replays an opening after the frame advances" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
              mapM_ (\mode -> withFixtureEnvironment False $ \root _ -> do
                    executable <- fixtureExecutable root
                    childEnvironment <- recursiveFixtureEnvironment root False False
                    result <- timeout (45 * 1000000) $
                        readCreateProcessWithExitCode
                            (proc executable ["--hostbootstrap-recursive-lifecycle-root", "up"])
                                {env = Just (("HOSTBOOTSTRAP_RECURSIVE_REPLAY_OPEN", mode) : childEnvironment)} ""
                    case result of
                        Nothing -> assertFailure "the coordinator replay fixture timed out"
                        Just (status, output, diagnostic) ->
                            if mode == "1" then assertEqual (output <> diagnostic) ExitSuccess status
                                else assertBool (output <> diagnostic) (status /= ExitSuccess)
                    readFile' (root </> "opening-replay") >>= (@?= (mode <> "\n"))) ["1", "nonce", "path", "foreign", "domain", "unsolicited", "descent-domain"]
        , testCase "the installed root signer admits only the child's declared activation" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
              mapM_ (\mode -> withFixtureEnvironmentNamed "hostbootstrap-recursive-activation" False False $ \root _ -> do
                    executable <- fixtureExecutable root
                    childEnvironment <- recursiveFixtureEnvironment root False False
                    result <- timeout (45 * 1000000) $
                        readCreateProcessWithExitCode
                            (proc executable ["--hostbootstrap-recursive-lifecycle-root", "up"])
                                {env = Just (("HOSTBOOTSTRAP_RECURSIVE_ACTIVATION", mode) : childEnvironment)} ""
                    (status, output, diagnostic) <- maybe (assertFailure "the activation fixture timed out") pure result
                    if mode == "valid"
                        then do
                            assertEqual (output <> diagnostic) ExitSuccess status
                            manifest <- ByteStringChar8.readFile (root </> "activation-manifest")
                            signatureBytes <- ByteStringChar8.readFile (root </> "activation-signature")
                            publicBytes <- ByteStringChar8.readFile (executable <> ".activation.pub")
                            publicKey <- case Ed25519.publicKey publicBytes of
                                CryptoPassed value -> pure value
                                CryptoFailed failure -> assertFailure (show failure)
                            signature <- case Ed25519.signature signatureBytes of
                                CryptoPassed value -> pure value
                                CryptoFailed failure -> assertFailure (show failure)
                            assertBool "the installed activation key verifies the child's manifest"
                                (Ed25519.verify publicKey (frameWire "hostbootstrap/activation/v1" <> frameWire manifest) signature)
                        else do
                            assertEqual (output <> diagnostic) (ExitFailure 1) status
                            let expected = case mode of
                                    "frame" -> "activation: the manifest frame is absent from the admitted rooted plan catalog"
                                    "plan" -> "activation: the manifest plan digest differs from its admitted frame plan"
                                    _ -> "activation: the manifest service/effect placement is absent from the admitted root plan"
                            assertBool (output <> diagnostic) (expected `isInfixOf` (output <> diagnostic)))
                ["valid", "frame", "plan", "service", "effects"]
        , testCase "reverse-relay-refusal: config and activation over the child pipe" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                mapM_ (\mode -> withFixtureEnvironment False $ \root _ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    executable <- fixtureExecutable root
                    childEnvironment <- recursiveFixtureEnvironment root False False
                    result <- timeout (60 * 1000000) $
                        readCreateProcessWithExitCode
                            (proc executable ["--hostbootstrap-recursive-lifecycle-root", "down"])
                                {env = Just (("HOSTBOOTSTRAP_RECURSIVE_REVERSE_REFUSAL", mode) : childEnvironment)} ""
                    (status, output, diagnostic) <- maybe (assertFailure "the reverse relay refusal timed out") pure result
                    assertBool (output <> diagnostic) (status /= ExitSuccess)
                    let reason = if mode == "activation" then "the reverse coordinator carries no activation signer"
                            else "the reverse coordinator admits no config edge"
                    assertBool (output <> diagnostic) (("handoff relay: the plan names no such edge: " <> reason) `isInfixOf` (output <> diagnostic))
                    readFile' (root </> "reverse-relay-injected") >>= (@?= (mode <> "\n"))
                    before <- readFile' (root </> "reverse-relay-token-keys")
                    after <- fixtureAuthorityImage root executable
                    show (reverseRelayTokenKeys after) @?= before) ["config", "activation"]
        , testCase "public down unwinds the same two real process boundaries child-first" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironment False $ \root _ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    forwardCrossings <- readCrossingEvents root
                    runPublicProcess root False "down" >>= (@?= ExitSuccess)
                    assertRecordedChildOperations root "Released" ["project.vm", "project.vm-extra", "project.container"]
                    allCrossings <- readCrossingEvents root
                    take (length forwardCrossings) allCrossings @?= forwardCrossings
                    executable <- fixtureExecutable root
                    let targetBinary = "/usr/local/bin/" <> Text.unpack (normalizeExecutableIdentity executable)
                        vmArguments = ["exec", "fixture-vm", "--cwd", "/", "-T", "--", targetBinary, "--hostbootstrap-lifecycle-child"]
                        composedArguments =
                            [ "exec", "fixture-vm", "--cwd", "/", "-T", "--"
                            , "docker", "run", "--rm", "-i", "--network=host"
                            , "-e", "HOSTBOOTSTRAP_CURRENT_FRAME=vm-project-container-2"
                            , "-w", "/"
                            , "fixture:image", "--hostbootstrap-lifecycle-child"
                            ]
                    -- These are the arguments the existing native proxies
                    -- actually received, not a second call to the route fold.
                    drop (length forwardCrossings) allCrossings
                        @?= [("incus", vmArguments), ("incus", composedArguments)]
                    Text.lines <$> TextIO.readFile (root </> "reverse-attempts")
                        >>= (@?= ["container", "vm-extra", "vm", "root"])
        , testCase "successful child processes finish their post-protocol work naturally" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironment False $ \root _ -> do
                    executable <- fixtureExecutable root
                    childEnvironment <- recursiveFixtureEnvironment root False False
                    result <- timeout (30 * 1000000) $
                        readCreateProcessWithExitCode
                            (proc executable ["--hostbootstrap-recursive-lifecycle-root", "up"])
                                {env = Just (("HOSTBOOTSTRAP_RECURSIVE_FIXTURE_NATURAL_EXIT", "1") : childEnvironment)}
                            ""
                    case result of
                        Nothing -> assertFailure "the natural-exit fixture timed out"
                        Just (status, _, diagnostic) -> assertEqual diagnostic ExitSuccess status
                    lines <$> readFile' (root </> "natural-exits") >>= (@?= ["child exited", "child exited"])
        , testCase "public destroy unwinds the same two real process boundaries child-first" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironment False $ \root _ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
                    assertRecordedChildOperations root "Released" ["project.vm", "project.vm-extra", "project.container"]
                    Text.lines <$> TextIO.readFile (root </> "reverse-attempts")
                        >>= (@?= ["container", "vm-extra", "vm", "root"])
        , testCase "public down then destroy preserves the recursive source across separate root processes" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironment False $ \root _ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    runPublicProcess root False "down" >>= (@?= ExitSuccess)
                    let first = ["container", "vm-extra", "vm", "root"]
                    Text.lines <$> TextIO.readFile (root </> "reverse-attempts") >>= (@?= first)
                    runPublicProcess root False "down" >>= (@?= ExitSuccess)
                    Text.lines <$> TextIO.readFile (root </> "reverse-attempts") >>= (@?= first)
                    runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
                    Text.lines <$> TextIO.readFile (root </> "reverse-attempts") >>= (@?= first <> first)
                    runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
                    Text.lines <$> TextIO.readFile (root </> "reverse-attempts") >>= (@?= first <> first)
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
                    Text.lines <$> TextIO.readFile (root </> "reverse-attempts") >>= (@?= concat (replicate 3 first))
                    -- A down retains the run for the destroy that may continue it, and an up after that down rebinds it.
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    runPublicProcess root False "down" >>= (@?= ExitSuccess)
                    Text.lines <$> TextIO.readFile (root </> "reverse-attempts") >>= (@?= concat (replicate 4 first))
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    runPublicProcess root False "down" >>= (@?= ExitSuccess)
                    Text.lines <$> TextIO.readFile (root </> "reverse-attempts") >>= (@?= concat (replicate 5 first))
                    runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
                    Text.lines <$> TextIO.readFile (root </> "reverse-attempts") >>= (@?= concat (replicate 6 first))
        , testCase "failed up preserves its failure and admits exact reverse recovery" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironment True $ \root _ -> do
                    executable <- fixtureExecutable root
                    childEnvironment <- recursiveFixtureEnvironment root True False
                    (status, output, diagnostic) <- readCreateProcessWithExitCode
                        (proc executable ["--hostbootstrap-recursive-lifecycle-root", "up"]){env = Just childEnvironment} ""
                    status @?= ExitFailure 1
                    assertBool (output <> diagnostic) (not ("is not an ordered subset of the admitted plan" `isInfixOf` diagnostic))
                    crossings <- readCrossingEvents root
                    attemptsExist <- doesFileExist (root </> "reverse-attempts")
                    attempts <- if attemptsExist then Text.lines <$> TextIO.readFile (root </> "reverse-attempts") else pure []
                    assertEqual ("crossings: " <> show crossings <> "; reverse attempts: " <> show attempts)
                        ["incus", "docker", "incus", "incus"] (map fst crossings)
                    attempts @?= ["vm-extra", "vm", "root"]
                    records <- fixtureAuthorityImage root executable
                    let reports =
                            [ (tag, report)
                            | (key, Just (_, row)) <- records
                            , "lifecycle-child." `Text.isPrefixOf` key
                            , Just report <- [durableLifecycleReport row]
                            , Just tag <- [lifecycleReportTag report]
                            ]
                        failedReports = [report | ("forward-failed", report) <- reports]
                        completedReports = [report | ("reverse-completed", report) <- reports]
                    assertBool "the failed Up published a canonical forward-failed report" (not (null failedReports))
                    assertBool "the unwind published a canonical reverse-completed report" (not (null completedReports))
                    assertBool "forward failure and reverse completion are distinct records"
                        (and [failed /= completed | failed <- failedReports, completed <- completedReports])
                    runPublicProcess root True "destroy" >>= (@?= ExitSuccess)
        , testCase "root failure report retains the failing root operation after child observations" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironmentNamed "hostbootstrap-recursive-root-failure" False False $ \root _ -> do
                    executable <- fixtureExecutable root
                    runPublicProcess root False "up" >>= (@?= ExitFailure 1)
                    records <- fixtureAuthorityImage root executable
                    let forwardRows =
                            [ bytes
                            | (key, Just (_, bytes)) <- records
                            , "lifecycle-child." `Text.isPrefixOf` key
                            , (frameWire "core:post-handoff-root-failure" <> frameWire "failed") `ByteStringChar8.isInfixOf` bytes
                            ]
                    case forwardRows of
                        [report] -> mapM_
                            (\operation -> assertBool ("missing successful child observation: " <> show operation)
                                ((frameWire operation <> frameWire "succeeded") `ByteStringChar8.isInfixOf` report))
                            ["project:vm", "project:vm-extra", "project:container"]
                        other -> assertFailure ("expected one root failure report, got " <> show (length other))
        , testCase "failed up reports both the child failure and failed unwind" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironmentFor True True $ \root _ -> do
                    executable <- fixtureExecutable root
                    childEnvironment <- recursiveFixtureEnvironment root True True
                    finished <- timeout 30000000 $
                        readCreateProcessWithExitCode
                            (proc executable ["--hostbootstrap-recursive-lifecycle-root", "up"]){env = Just childEnvironment} ""
                    case finished of
                        Nothing -> assertFailure "failed-Up cleanup fixture did not exit"
                        Just (status, output, diagnostic) -> do
                            status @?= ExitFailure 1
                            assertBool (output <> diagnostic) ("fixture failure" `isInfixOf` diagnostic)
                            assertBool (output <> diagnostic) ("left unsettled work" `isInfixOf` diagnostic)
        , testCase "failed up refuses cleanup after its Execute reservation changes" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
              mapM_ (\mode ->
                withFixtureEnvironment True $ \root _ -> do
                    executable <- fixtureExecutable root
                    childEnvironment <- recursiveFixtureEnvironment root True False
                    finished <- timeout 30000000 $
                        readCreateProcessWithExitCode
                            (proc executable ["--hostbootstrap-recursive-lifecycle-root", "up"])
                                {env = Just (("HOSTBOOTSTRAP_RECURSIVE_FIXTURE_REPLACE_RESERVATION", mode) : childEnvironment)} ""
                    details <- case finished of
                        Nothing -> assertFailure "reservation replacement fixture did not exit"
                        Just (status, output, diagnostic) -> do
                            status @?= ExitFailure 1
                            assertBool (output <> diagnostic) ("the exact command reservation is stale" `isInfixOf` (output <> diagnostic))
                            pure (output <> diagnostic)
                    attemptsExist <- doesFileExist (root </> "reverse-attempts")
                    attempts <- if attemptsExist then Text.lines <$> TextIO.readFile (root </> "reverse-attempts") else pure []
                    replaced <- doesFileExist (root </> "reservation-replaced")
                    assertBool ("reservation fixture did not replace the record: " <> details) replaced
                    reservationKey <- TextIO.readFile (root </> "reservation-replaced")
                    assertBool ("cleanup reached a child despite the replaced reservation: " <> show attempts <> "; " <> details) ("container" `notElem` attempts)
                    rows <- fixtureAuthorityImage root executable
                    case mode of
                        "replace" -> length [() | (key, Just (version, bytes)) <- rows, key == reservationKey, version == "RecordVersion 2", bytes == "foreign reservation"] @?= 1
                        "same-bytes" -> length [() | (key, Just (version, bytes)) <- rows, key == reservationKey, version == "RecordVersion 2", "2:up7:execute" `ByteStringChar8.isSuffixOf` bytes] @?= 1
                        "delete" -> lookup reservationKey rows @?= Nothing
                        _ -> assertFailure "unknown reservation mutation"
              ) ["replace", "same-bytes", "delete"]
        , testCase "a throwing forward child settles its failed operation" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
              mapM_ (\(crashMode, expected) ->
                withFixtureEnvironment False $ \root _ -> do
                    executable <- fixtureExecutable root
                    childEnvironment <- recursiveFixtureEnvironment root False False
                    finished <- timeout 30000000 $
                        readCreateProcessWithExitCode
                            (proc executable ["--hostbootstrap-recursive-lifecycle-root", "up"])
                                {env = Just (("HOSTBOOTSTRAP_RECURSIVE_FIXTURE_CRASH", crashMode) : childEnvironment)} ""
                    case finished of
                        Nothing -> assertFailure "throwing forward fixture did not exit"
                        Just (status, output, diagnostic) -> do
                            status @?= ExitFailure 1
                            assertBool (output <> diagnostic) (expected `isInfixOf` (output <> diagnostic))
                    let projectName = normalizeExecutableIdentity executable
                    store <- expectRight =<< openProtectedStore (root </> ".hostbootstrap" </> "authority" </> Text.unpack projectName)
                    rows <- expectRight =<< withProtectedEntry store (\entry -> do
                        keys <- expectRight =<< listProtectedRecords entry
                        records <- mapM (\key -> do
                            record <- expectRight =<< readProtectedRecord entry key
                            pure (recordKeyText key, record)) keys
                        pure (Right records))
                    assertBool "the throwing child has a settled operation"
                        (any (\(key, record) -> "op." `Text.isPrefixOf` key && "project.container" `Text.isSuffixOf` key
                            && maybe False (not . ByteStringChar8.isInfixOf "EffectOutcomeUnknown" . protectedRecordBytes) record) rows)
                    assertBool "the container child published and received its failed terminal report"
                        (any (\(key, record) -> "lifecycle-child." `Text.isPrefixOf` key
                            && maybe False (\bytes -> ByteStringChar8.isInfixOf (frameWire "project:container" <> frameWire "failed") bytes
                                && ByteStringChar8.isInfixOf (frameWire "received") bytes
                                && ByteStringChar8.isInfixOf (ByteStringChar8.pack expected) bytes) (protectedRecordBytes <$> record)) rows))
                [("1", "fixture interrupted after preparation"), ("refusal", "refused: fixture safety refusal")]
        , testCase "cancelling the root owner rethrows and reaps its active child" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironment False $ \root _ -> do
                    executable <- fixtureExecutable root
                    childEnvironment <- recursiveFixtureEnvironment root False False
                    result <- timeout (45 * 1000000) $
                        readCreateProcessWithExitCode
                            (proc executable ["--hostbootstrap-recursive-cancellation-probe"])
                                {env = Just (("HOSTBOOTSTRAP_RECURSIVE_FIXTURE_BLOCK", "1") : childEnvironment)}
                            ""
                    case result of
                        Nothing -> assertFailure "the cancellation fixture timed out"
                        Just (status, _, diagnostic) -> assertEqual diagnostic ExitSuccess status
        , testCase "a child that dies mid-exchange fails the root and leaves no process" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironment False $ \root _ -> crashedChildFixture root
        , testCase "an interrupted root aborts and reaps its children" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironment False $ \root _ -> interruptedRootFixture root
        , testCase "a routed managed reverse action records its foreign outcome" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironmentNamed "hostbootstrap-recursive-managed" False False $ \root _ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
                    assertRecordedChildOperations root "ObservedForeign" ["core.deploy-chart"]
        , testCase "a routed release settles its exact resource before acknowledgement" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironment False $ \root _ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    (store, key, previous) <- seedChildResource root "project.container" "project:container"
                    runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
                    saved <- expectRight =<< withProtectedEntry store (\entry -> readProtectedRecord entry key)
                    fmap protectedRecordBytes saved @?= Just (ByteStringChar8.take (ByteStringChar8.length previous - 13) previous <> frameWire "released")
                    attempts <- Text.lines <$> TextIO.readFile (root </> "reverse-attempts")
                    assertBool "the child executed its release" ("container" `elem` attempts)
                    assertRecordedChildOperations root "Released" ["project.container"]
        , testCase "a routed foreign observation retains its resource evidence" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironmentNamed "hostbootstrap-recursive-managed" False False $ \root _ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    (store, key, previous) <- seedChildResource root "core.deploy-chart" "core:deploy-chart"
                    runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
                    saved <- expectRight =<< withProtectedEntry store (\entry -> readProtectedRecord entry key)
                    fmap protectedRecordBytes saved @?= Just previous
                    assertRecordedChildOperations root "ObservedForeign" ["core.deploy-chart"]
        , testCase "a released prerequisite refuses the next grant and failed-Up cleanup refuses the foreign release" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironmentNamed "hostbootstrap-recursive-managed-kind-stale" False False $ \root _ -> do
                    -- DEVELOPMENT_PLAN/rationale.md#a-reverse-child-reports-a-refusal-made-before-its-effect
                    executable <- fixtureExecutable root
                    childEnvironment <- recursiveFixtureEnvironment root False False
                    finished <- timeout 60000000 $
                        readCreateProcessWithExitCode (proc executable ["--hostbootstrap-recursive-lifecycle-root", "up"]){env = Just childEnvironment} ""
                    (status, output, diagnostic) <- maybe (assertFailure "stale prerequisite fixture did not exit") pure finished
                    released <- doesFileExist (root </> "cluster-released")
                    attemptsExist <- doesFileExist (root </> "reverse-attempts")
                    attempts <- if attemptsExist then Text.lines <$> TextIO.readFile (root </> "reverse-attempts") else pure []
                    let details = show status <> "; attempts " <> show attempts <> "\n" <> output <> diagnostic
                    status @?= ExitFailure 1
                    assertBool ("the fixture did not release the cluster record: " <> details) released
                    assertBool ("the released prerequisite was not refused at the root: " <> details)
                        ("rooted probe prerequisite: resource is released" `isInfixOf` diagnostic)
                    assertBool ("the chart effect ran despite the refusal: " <> details) ("chart" `notElem` attempts)
                    -- The refusal fails the frame in protocol order, so failed-Up cleanup opens
                    -- rather than meeting the forward session still open.
                    assertBool ("failed-Up cleanup did not run: " <> details) ("failed-Up cleanup" `isInfixOf` diagnostic)
                    assertBool ("the refused frame left its session open: " <> details) (not ("is still open" `isInfixOf` diagnostic))
                    -- Cleanup must not release what an outside writer released: it refuses that
                    -- node before its effect and leaves the record exactly as written. The failed
                    -- node blocks only its parent, so the sibling nobody released is reversed.
                    assertBool ("cleanup released a foreign-released cluster: " <> details) ("release predecessor is not owned" `isInfixOf` diagnostic)
                    attempts @?= ["container"]
                    keyText <- TextIO.readFile (root </> "cluster-released")
                    rows <- fixtureAuthorityImage root executable
                    case lookup keyText rows of
                        Just (Just (_, bytes)) -> assertBool "the released cluster record changed" (frameWire "released" `ByteStringChar8.isInfixOf` bytes)
                        other -> assertFailure ("the released cluster record disappeared: " <> show (fmap (fmap fst) other))
                    -- The child reports the refusal it made before its effect, so the root
                    -- settles the operation it had already prepared instead of leaving it unknown.
                    let unknownOperations image =
                            [ key
                            | (key, Just (_, bytes)) <- image
                            , "op." `Text.isPrefixOf` key
                            , "EffectOutcomeUnknown" `ByteStringChar8.isInfixOf` bytes
                            ]
                    assertBool ("the refused cleanup left operations unknown: " <> show (unknownOperations rows)) (null (unknownOperations rows))
                    assertRecordedChildOperations root "StepObservedTerminal" ["core.deploy-kind"]
                    -- The next verb retries the refused node. A destroy meets the record already
                    -- released, which has no transition left, and settles it.
                    runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
                    afterDestroy <- fixtureAuthorityImage root executable
                    assertBool ("the destroy left operations unknown: " <> show (unknownOperations afterDestroy)) (null (unknownOperations afterDestroy))
                    assertRecordedChildOperations root "Released" ["core.deploy-kind"]
        , testCase "a routed cluster cleanup releases its root lease after backend refusal" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironmentNamed "hostbootstrap-recursive-managed-kind" False False $ \root _ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    executable <- fixtureExecutable root
                    childEnvironment <- recursiveFixtureEnvironment root False False
                    (_, _, _, child) <- createProcess (proc executable ["--hostbootstrap-recursive-lifecycle-root", "destroy"])
                        {env = Just childEnvironment}
                    finished <- timeout 30000000 (waitForProcess child)
                    case finished of
                        Nothing -> do
                            terminateProcess child
                            _ <- waitForProcess child
                            assertFailure "routed cluster cleanup did not release its root lease"
                        Just status -> assertBool "the missing cluster record refused cleanup" (status /= ExitSuccess)
                    assertRecordedChildOperations root "StepObservedTerminal" ["core.deploy-kind"]
        , testCase "a routed core-managed cluster delete releases the recorded exposure before the retained cluster" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironmentNamed "hostbootstrap-recursive-managed-kind-native-reverse" False False $ \root _ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    (nativeRoot, _, _) <- seedNativeClusterExposure root
                    before <- FakeCluster.recordedClusterMutations nativeRoot
                    runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
                    mutations <- drop (length before) <$> FakeCluster.recordedClusterMutations nativeRoot
                    case (elemIndex "relay-delete" mutations, findIndex ("delete" `isPrefixOf`) mutations) of
                        (Just relayRemoval, Just clusterDeletion) ->
                            assertBool ("the cluster was deleted before the exposure relay: " <> show mutations) (relayRemoval < clusterDeletion)
                        observed -> assertFailure ("the reverse child did not release the exposure and then the cluster: " <> show (observed, mutations))
                    FakeCluster.readRelays nativeRoot >>= (@?= [])
                    FakeCluster.readNodes nativeRoot >>= (@?= [])
                    assertRecordedChildOperations root "Released" ["core.deploy-kind"]
                    assertRecordedChildOperations root "ObservedForeign" ["core.deploy-chart"]
        , testCase "a routed hosted registry record is acquired, released, and acquired again over one store" $
            registryCycle "hostbootstrap-recursive-managed-registry-native-reverse" True
        , testCase "a Direct plan's hosted registry record cycles without a root read of its container" $
            registryCycle "hostbootstrap-recursive-managed-registry-direct-native-reverse" False
        , testCase "a destroy after down finds its cluster and registry records already released" $
            registryDownThenDestroy "hostbootstrap-recursive-managed-registry-down-native-reverse"
        , testCase "a root provider is recorded released by destroy and recorded again by the next up" $
            withFixtureEnvironmentNamed "hostbootstrap-recursive-root-provider" False False $ \root _ -> do
                executable <- fixtureExecutable root
                let assertProvider disposition = do
                        records <- filter (frameWire "fixture-provider-v1" `ByteStringChar8.isInfixOf`) . map snd <$> recoveredFixtureResources root executable
                        assertBool ("the provider record is not " <> ByteStringChar8.unpack disposition <> ": " <> show records) $
                            case records of
                                [bytes] -> frameWire disposition `ByteStringChar8.isSuffixOf` bytes
                                _ -> False
                forM_ [1 :: Int, 2] $ \_ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    assertProvider "owned"
                    runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
                    assertProvider "released"
                -- A down keeps the provider recorded owned, and an up after that down records it owned again.
                runPublicProcess root False "up" >>= (@?= ExitSuccess)
                runPublicProcess root False "down" >>= (@?= ExitSuccess)
                assertProvider "owned"
                runPublicProcess root False "up" >>= (@?= ExitSuccess)
                assertProvider "owned"
                runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
                assertProvider "released"
        , testCase "a recorded cluster exposure is re-observed through a local frame child" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironmentNamed "hostbootstrap-recursive-managed-kind-native-reverse" False False $ \root _ -> do
                    (_, state, cluster) <- seedNativeClusterExposure root
                    executable <- fixtureExecutable root
                    childEnvironment <- recursiveFixtureEnvironment root False False
                    (status, output, diagnostic) <-
                        readCreateProcessWithExitCode
                            (proc executable ["--hostbootstrap-cluster-exposure-probe", state, cluster]){env = Just childEnvironment}
                            ""
                    assertEqual diagnostic ExitSuccess status
                    output @?= "41000\n"
        , testCase "a failed routed exposure release retains the cluster and fails the teardown observation" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironmentNamed "hostbootstrap-recursive-managed-kind-native-reverse" False False $ \root _ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    (nativeRoot, _, _) <- seedNativeClusterExposure root
                    before <- FakeCluster.recordedClusterMutations nativeRoot
                    FakeCluster.armRelayRemovalRefusal nativeRoot
                    status <- runPublicProcess root False "destroy"
                    assertBool "the failed exposure release was reported as a successful destroy" (status /= ExitSuccess)
                    mutations <- drop (length before) <$> FakeCluster.recordedClusterMutations nativeRoot
                    assertBool ("the cluster was deleted after its exposure release failed: " <> show mutations) (not (any ("delete" `isPrefixOf`) mutations))
                    length <$> FakeCluster.readRelays nativeRoot >>= (@?= 1)
                    nodes <- FakeCluster.readNodes nativeRoot
                    assertBool "the cluster's nodes were removed" (not (null nodes))
                    assertRecordedChildOperations root "StepObservedTerminal" ["core.deploy-kind"]
        , testCase "an interrupted reverse child leaves its operation unknown" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironment False $ \root _ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    executable <- fixtureExecutable root
                    childEnvironment <- recursiveFixtureEnvironment root False False
                    (_, _, _, child) <- createProcess (proc executable ["--hostbootstrap-recursive-lifecycle-root", "destroy"])
                        {env = Just (("HOSTBOOTSTRAP_RECURSIVE_FIXTURE_CRASH_REVERSE", "1") : childEnvironment)}
                    finished <- timeout 30000000 (waitForProcess child)
                    case finished of
                        Nothing -> do
                            terminateProcess child
                            _ <- waitForProcess child
                            assertFailure "interrupted reverse fixture did not exit"
                        Just status -> assertBool "interrupted reverse run failed" (status /= ExitSuccess)
                    assertRecordedChildOperations root "EffectOutcomeUnknown" ["project.container"]
        , testCase "an interrupted root reverse refuses to repeat its unknown effect" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironment False $ \root _ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    executable <- fixtureExecutable root
                    childEnvironment <- recursiveFixtureEnvironment root False False
                    (first, _, _) <- readCreateProcessWithExitCode
                        (proc executable ["--hostbootstrap-recursive-lifecycle-root", "destroy"])
                            {env = Just (("HOSTBOOTSTRAP_RECURSIVE_FIXTURE_CRASH_ROOT", "1") : childEnvironment)}
                        ""
                    assertBool "the root exited during its effect" (first /= ExitSuccess)
                    assertRecordedChildOperations root "EffectOutcomeUnknown" ["project.root"]
                    before <- fixtureAuthorityImage root executable
                    (second, _, stderrText) <- readCreateProcessWithExitCode
                        (proc executable ["--hostbootstrap-recursive-lifecycle-root", "destroy"])
                            {env = Just childEnvironment}
                        ""
                    assertBool ("recovery refuses the unknown root effect: " <> show second <> " " <> take 1200 stderrText)
                        (second /= ExitSuccess && "EffectOutcomeUnknown" `isInfixOf` stderrText)
                    fixtureAuthorityImage root executable >>= (@?= before)
                    attempts <- lines <$> readFile' (root </> "reverse-attempts")
                    length (filter (== "root") attempts) @?= 1
                    assertRecordedChildOperations root "EffectOutcomeUnknown" ["project.root"]
        , testGroup "root-settlement-interruption"
          [ testCase "an interrupted settled root reverse resumes without repeating its release" $
#if defined(linux_HOST_OS)
            conditionalAction ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)", "root-settlement-interruption"] posixOwnershipSupported
              (
                withFixtureEnvironment False $ \root _ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    executable <- fixtureExecutable root
                    childEnvironment <- recursiveFixtureEnvironment root False False
                    interceptor <- compileRootCloseInterceptor root
                    let instrumented = ("LD_PRELOAD", interceptor) : filter ((/= "LD_PRELOAD") . fst) childEnvironment
                    (first, _, diagnostic) <- readCreateProcessWithExitCode
                        (proc executable ["--hostbootstrap-recursive-lifecycle-root", "destroy"]){env = Just instrumented} ""
                    assertBool ("the root stopped before its session closed: " <> diagnostic) (first /= ExitSuccess)
                    assertRecordedChildOperations root "Released" ["project.root"]
                    image <- fixtureAuthorityImage root executable
                    assertBool "the released root operation still belongs to an open session"
                        (any (\(key, row) -> "session." `Text.isPrefixOf` key
                            && maybe False (\(_, bytes) -> "\nopen\t" `ByteStringChar8.isInfixOf` bytes
                                && "project:root" `ByteStringChar8.isInfixOf` bytes) row) image)
                    (second, _, retryDiagnostic) <- readCreateProcessWithExitCode
                        (proc executable ["--hostbootstrap-recursive-lifecycle-root", "destroy"]){env = Just childEnvironment} ""
                    assertBool ("settled root reverse resumes: " <> retryDiagnostic) (second == ExitSuccess)
                    attempts <- lines <$> readFile' (root </> "reverse-attempts")
                    length (filter (== "root") attempts) @?= 1
              )
              (assertBool "the native POSIX ownership row is unavailable" (not posixOwnershipSupported))
#else
            conditionalAction ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)", "root-settlement-interruption"] False
              (assertFailure "the Linux publication interceptor is unavailable")
              (assertBool "the Linux publication interceptor is unavailable" (os /= "linux"))
#endif
          ]
        , testCase "a failed reverse operation is settled once and terminates the child" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironmentFor False True $ \root _ -> do
                    runPublicProcessFor root False True "up" >>= (@?= ExitSuccess)
                    runPublicProcessFor root False True "destroy" >>= (@?= ExitFailure 1)
                    attempts <- lines <$> readFile' (root </> "reverse-attempts")
                    attempts @?= ["container"]
                    assertRecordedChildOperations root "StepObservedTerminal" ["project.container"]
        , testCase "a throwing child reverse settles as failed and closes the frame" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironment False $ \root _ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    executable <- fixtureExecutable root
                    childEnvironment <- recursiveFixtureEnvironment root False False
                    (status, _, stderrText) <- readCreateProcessWithExitCode
                        (proc executable ["--hostbootstrap-recursive-lifecycle-root", "destroy"])
                            {env = Just (("HOSTBOOTSTRAP_RECURSIVE_FIXTURE_THROW_REVERSE", "1") : childEnvironment)}
                        ""
                    status @?= ExitFailure 1
                    assertBool "the unsettled detail contains the callback exception" ("fixture reverse exception" `isInfixOf` stderrText)
                    attempts <- lines <$> readFile' (root </> "reverse-attempts")
                    length (filter (== "container") attempts) @?= 1
                    assertRecordedChildOperations root "StepObservedTerminal" ["project.container"]
                    before <- filter (Text.isPrefixOf "rooted-node-settlement." . fst) <$> fixtureAuthorityImage root executable
                    assertBool "the failed attempt has durable settlements" (not (null before))
                    runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
                    after <- fixtureAuthorityImage root executable
                    mapM_ (\(key, value) -> lookup key after @?= Just value) before
        , testCase "a completed legacy child failure permits one separately addressed retry" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironmentFor False True $ \root _ -> do
                    runPublicProcessFor root False True "up" >>= (@?= ExitSuccess)
                    runPublicProcessFor root False True "destroy" >>= (@?= ExitFailure 1)
                    assertRecordedChildOperations root "StepObservedTerminal" ["project.container"]
                    executable <- fixtureExecutable root
                    image <- fixtureAuthorityImage root executable
                    (scoped, failed) <- case
                        [ (key, payload)
                        | (key, Just (_, payload)) <- image
                        , Text.isPrefixOf "rooted-node-settlement." key
                        , ByteStringChar8.isInfixOf "fixture cleanup failure" payload
                        ] of
                        [row] -> pure row
                        rows -> assertFailure ("expected one rooted failure settlement: " <> show (map fst rows))
                    fields <- settlementFields failed
                    (legacy, raw, duplicate, duplicateBytes) <- case fields of
                        [domain, version, phase, lineage, catalog, frame, attached, operation, rawOrdinal, observation] -> do
                            let token = ByteStringChar8.take 64 attached
                                ordinal = ByteString.foldl' (\acc byte -> acc * 256 + fromIntegral byte) 0 rawOrdinal
                            [lineageText, catalogText, frameText, tokenText, operationText] <- mapM
                                (expectRight . TextEncoding.decodeUtf8') [lineage, catalog, frame, token, operation]
                            key <- expectRight (SessionKernel.rootedSettlementKeyKernel lineageText catalogText frameText tokenText operationText ordinal)
                            let otherOrdinal = ordinal + 1
                                otherRaw = LazyByteString.toStrict (Builder.toLazyByteString (Builder.word64BE otherOrdinal))
                                at ordinalBytes =
                                    ByteString.concat (map frameWire [domain, version, phase, lineage, catalog, frame, token, operation, ordinalBytes, observation])
                            other <- expectRight (SessionKernel.rootedSettlementKeyKernel lineageText catalogText frameText tokenText operationText otherOrdinal)
                            pure (key, at rawOrdinal, other, at otherRaw)
                        _ -> assertFailure "the failed rooted settlement has a different canonical shape"
                    store <- expectRight =<< openProtectedStore (root </> ".hostbootstrap" </> "authority" </> Text.unpack (normalizeExecutableIdentity executable))
                    scopedKey <- expectRight (mkRecordKey scoped)
                    _ <- expectRight =<< withProtectedEntry store (\entry -> do
                        observed <- expectRight =<< readProtectedRecord entry scopedKey
                        original <- maybe (assertFailure "the scoped failure disappeared") pure observed
                        _ <- expectRight =<< compareAndSwapProtectedRecord entry legacy ExpectAbsent raw
                        compareAndDeleteProtectedRecord entry scopedKey (ExpectVersion (protectedRecordVersion original)))
                    ambiguousVersion <- expectRight =<< withProtectedEntry store (\entry -> compareAndSwapProtectedRecord entry duplicate ExpectAbsent duplicateBytes)
                    ambiguousImage <- fixtureAuthorityImage root executable
                    runPublicProcess root False "destroy" >>= (@?= ExitFailure 1)
                    lines <$> readFile' (root </> "reverse-attempts") >>= (@?= ["container"])
                    afterRefusal <- fixtureAuthorityImage root executable
                    let allKeys = map fst (ambiguousImage <> afterRefusal)
                        changed = [key | key <- allKeys, lookup key ambiguousImage /= lookup key afterRefusal]
                    changed @?= []
                    _ <- expectRight =<< withProtectedEntry store (\entry -> compareAndDeleteProtectedRecord entry duplicate (ExpectVersion ambiguousVersion))
                    runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
                    lines <$> readFile' (root </> "reverse-attempts") >>= (@?= ["container", "container", "vm-extra", "vm", "root"])
                    _ <- expectRight =<< withProtectedEntry store (\entry -> do
                        observed <- expectRight =<< readProtectedRecord entry legacy
                        original <- maybe (assertFailure "the legacy failure disappeared") pure observed
                        recordVersionWord (protectedRecordVersion original) @?= 1
                        protectedRecordBytes original @?= raw
                        pure (Right ()))
                    pure ()
        , testCase "an empty child reverse refusal settles with a usable detail" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironment False $ \root _ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    executable <- fixtureExecutable root
                    childEnvironment <- recursiveFixtureEnvironment root False False
                    (status, _, _) <- readCreateProcessWithExitCode
                        (proc executable ["--hostbootstrap-recursive-lifecycle-root", "destroy"])
                            {env = Just (("HOSTBOOTSTRAP_RECURSIVE_FIXTURE_EMPTY_REFUSAL", "1") : childEnvironment)}
                        ""
                    status @?= ExitSuccess
                    attempts <- lines <$> readFile' (root </> "reverse-attempts")
                    length (filter (== "container") attempts) @?= 1
                    assertRecordedChildOperations root "StepObservedTerminal" ["project.container"]
                    image <- fixtureAuthorityImage root executable
                    assertBool "the durable refusal carries a nonempty detail" $
                        any (maybe False (ByteStringChar8.isInfixOf "no detail given" . snd) . snd) image
        , testCase "an oversized child reverse detail settles at a UTF-8 boundary" $
            withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
                withFixtureEnvironment False $ \root _ -> do
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    executable <- fixtureExecutable root
                    childEnvironment <- recursiveFixtureEnvironment root False False
                    (status, _, stderrText) <- readCreateProcessWithExitCode
                        (proc executable ["--hostbootstrap-recursive-lifecycle-root", "destroy"])
                            {env = Just (("HOSTBOOTSTRAP_RECURSIVE_FIXTURE_LARGE_DETAIL", "1") : childEnvironment)}
                        ""
                    status @?= ExitFailure 1
                    let (_, oversized) = Text.breakOn "oversized" (Text.pack stderrText)
                    assertBool ("the observation exceeds a later bound: " <> Text.unpack (Text.take 240 oversized)) (Text.null oversized)
                    attempts <- lines <$> readFile' (root </> "reverse-attempts")
                    length (filter (== "container") attempts) @?= 1
                    assertRecordedChildOperations root "StepObservedTerminal" ["project.container"]
        , testCase "the local provider reprobe kernel returns only nonce-bound observation data" $ do
            let package = ByteStringChar8.pack "35:hostbootstrap/runtime-dependency/v18:provider4:plan5:scope8:resource5:frame6:origin1:77:journal7:receipt26:runtime://provider/reprobe3:100"
            request <- either (assertFailure . Text.unpack) pure (providerDependencyProbeRequestFields package "recursive-nonce")
            withProviderDependencyReprobeKernel
                package
                (Dependency.MintedPlanBinding "plan" "scope")
                "resource"
                "frame"
                "origin"
                7
                "journal"
                "receipt"
                "runtime://provider/reprobe"
                99
                (pure (Right 7))
                $ \answer -> do
                    response <- answer request >>= either (assertFailure . Text.unpack) pure
                    providerDependencyProbeResponseFromFields package "recursive-nonce" response @?= Right (Right 7)
                    case providerDependencyProbeResponseFromFields package "different-nonce" response of
                        Left _ -> pure ()
                        Right value -> assertFailure ("response accepted under a different nonce: " <> show value)
        , testCase "a replayed provider nonce refuses before another live observation" $ do
            calls <- newIORef (0 :: Int)
            let package = ByteStringChar8.pack "35:hostbootstrap/runtime-dependency/v18:provider4:plan5:scope8:resource5:frame6:origin1:77:journal7:receipt26:runtime://provider/reprobe3:100"
            request <- either (assertFailure . Text.unpack) pure (providerDependencyProbeRequestFields package "one-use-nonce")
            withProviderDependencyReprobeKernel
                package
                (Dependency.MintedPlanBinding "plan" "scope")
                "resource"
                "frame"
                "origin"
                7
                "journal"
                "receipt"
                "runtime://provider/reprobe"
                99
                (modifyIORef' calls (+ 1) >> pure (Right 7))
                $ \answer -> do
                    first <- answer request >>= either (assertFailure . Text.unpack) pure
                    providerDependencyProbeResponseFromFields package "one-use-nonce" first @?= Right (Right 7)
                    second <- answer request >>= either (assertFailure . Text.unpack) pure
                    providerDependencyProbeResponseFromFields package "one-use-nonce" second
                        @?= Right (Left "provider dependency probe nonce was replayed")
                    readIORef calls >>= (@?= 1)
        , genuinePackageCase
        , unforwardedPackageCase
        , testGroup "a live child descent refuses a foreign provider package before any local node runs" $
            [ foreignPackageCase variant detail
            | (variant, detail) <-
                [ ("plan", "names another plan commitment")
                , ("scope", "names another authenticated scope")
                , ("frame", "names a frame outside the authenticated edge's ancestry")
                ]
            ]
        ]

{- | The root registers one provider package in its invocation carrier before it
descends, stamped exactly as a producer in the root frame stamps it: with the root
frame's own plan digest. The admissible package is the one the descent below
admits; each variant differs from it in the named field only. The plan variant
names the VM frame's digest, which a first run records, against the root frame.
The descent forwards the carrier's package unchanged, the child's admission
refuses it before the frame executor opens, no child node ever writes its marker,
and the root's public command fails with the child's refusal.
-}
foreignPackageCase :: String -> String -> TestTree
foreignPackageCase variant detail =
    testCase ("a provider package with another " <> variant <> " is refused by the descent") $
        withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
            withFixtureEnvironment False $ \root _ -> do
                executable <- fixtureExecutable root
                childEnvironment <- recursiveFixtureEnvironment root False False
                let digestFile = root </> "child-plan-digest"
                    up extra =
                        readCreateProcessWithExitCode
                            (proc executable ["--hostbootstrap-recursive-lifecycle-root", "up"])
                                {env = Just (extra <> childEnvironment)}
                            ""
                (recorded, _, recordedDiagnostic) <- up [("HOSTBOOTSTRAP_RECURSIVE_FIXTURE_DIGEST_FILE", digestFile)]
                assertBool ("the recording run failed: " <> recordedDiagnostic) (recorded == ExitSuccess)
                runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
                removeFile (root </> "forward-frames")
                (status, _, diagnostic) <- up [("HOSTBOOTSTRAP_RECURSIVE_FIXTURE_FOREIGN_PACKAGE", variant)]
                assertBool ("the descent did not fail: " <> show status <> diagnostic) (status /= ExitSuccess)
                assertBool ("the child did not name the mismatched field " <> show detail <> ": " <> take 2400 diagnostic)
                    (detail `isInfixOf` diagnostic)
                doesFileExist (root </> "forward-frames") >>= assertBool "a child node ran before admission refused" . not

{- | A provider package a producer in the root frame stamps, which the VM child's
authenticated edge must admit: the root frame's own plan digest, the production
scope, the root frame, and the root operation every descendant node depends on.
Its descent must succeed, and both descendants must run behind the admitted package:
the VM against the edge's one-pair lineage, and the container, through a second
descent that forwards the same canonical package, against its two-pair lineage.
-}
genuinePackageCase :: TestTree
genuinePackageCase =
    testCase "a provider package stamped by the parent frame is admitted by the descent" $
        withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
            withFixtureEnvironment False $ \root _ -> do
                executable <- fixtureExecutable root
                childEnvironment <- recursiveFixtureEnvironment root False False
                (status, _, diagnostic) <-
                    readCreateProcessWithExitCode
                        (proc executable ["--hostbootstrap-recursive-lifecycle-root", "up"])
                            {env = Just ([("HOSTBOOTSTRAP_RECURSIVE_FIXTURE_FOREIGN_PACKAGE", "genuine")] <> childEnvironment)}
                        ""
                assertBool ("the descent refused a genuine parent-stamped package: " <> take 2400 diagnostic) (status == ExitSuccess)
                assertBool ("a child refused the admitted package: " <> take 2400 diagnostic)
                    (not ("the admitted dependency package" `isInfixOf` diagnostic))
                lines <$> readFile' (root </> "forward-frames") >>= (@?= ["vm-orchestrator-1", "vm-project-container-2"])
                lines <$> readFile' (root </> "admitted-packages") >>= (@?= ["vm: project:root", "container: project:root"])
                runPublicProcess root False "destroy" >>= (@?= ExitSuccess)

{- | A provider package whose resource no descendant node depends on is never
forwarded: the parent carries only what the child's subtree needs, because the
child's own admission refuses every other resource. The descent succeeds and no
descendant sees the package.
-}
unforwardedPackageCase :: TestTree
unforwardedPackageCase =
    testCase "a provider package no descendant depends on is not forwarded by the descent" $
        withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
            withFixtureEnvironment False $ \root _ -> do
                executable <- fixtureExecutable root
                childEnvironment <- recursiveFixtureEnvironment root False False
                (status, _, diagnostic) <-
                    readCreateProcessWithExitCode
                        (proc executable ["--hostbootstrap-recursive-lifecycle-root", "up"])
                            {env = Just ([("HOSTBOOTSTRAP_RECURSIVE_FIXTURE_FOREIGN_PACKAGE", "resource")] <> childEnvironment)}
                        ""
                assertBool ("the descent failed: " <> take 2400 diagnostic) (status == ExitSuccess)
                lines <$> readFile' (root </> "admitted-packages") >>= (@?= ["vm: ", "container: "])
                runPublicProcess root False "destroy" >>= (@?= ExitSuccess)

-- | Register the named provider package in the root's invocation carrier.
registerForeignFixturePackage :: StepExecution scope planId -> String -> IO ()
registerForeignFixturePackage execution variant = do
    root <- getEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_ROOT"
    let rootPlan = stepExecutionPlanDigest execution
        build planCommitment scope frame resource =
            Dependency.mkProviderRuntimeDependencyPackage (Dependency.MintedPlanBinding planCommitment scope) resource frame "origin" 9 "journal" "receipt" "runtime://provider/foreign" 100
    package <-
        expectRight =<< case variant of
            "plan" -> (\childPlan -> build childPlan "production" "host-orchestrator-0" "project:root") . Text.pack <$> readFile' (root </> "child-plan-digest")
            "scope" -> pure (build rootPlan "harness:another-run" "host-orchestrator-0" "project:root")
            "frame" -> pure (build rootPlan "production" "another-frame" "project:root")
            "resource" -> pure (build rootPlan "production" "host-orchestrator-0" "core:unplanned")
            _ -> pure (build rootPlan "production" "host-orchestrator-0" "project:root")
    ExecutionInternal.registerStepRuntimeDependencyPackage (ExecutionInternal.stepExecutionRuntime execution) package
        >>= expectRight

-- | The actual test executable is also the installed child binary.
runLifecycleChild :: IO ()
runLifecycleChild = runLifecycleChildWithArguments []

runLifecycleChildWithRegistryAuth :: IO ()
runLifecycleChildWithRegistryAuth = runLifecycleChildWithArguments [registryHandoffArgument]

runLifecycleChildWithArguments :: [String] -> IO ()
runLifecycleChildWithArguments registryArguments = do
    project <- normalizeExecutableIdentity <$> getExecutablePath
    root <- getEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_ROOT"
    installFixtureCrashHandler root
    failContainer <- (== Just "1") <$> lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_FAIL"
    failCleanup <- (== Just "1") <$> lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_CLEANUP_FAIL"
    withArgs ("--hostbootstrap-lifecycle-child" : registryArguments) $
        CLI.runHostBootstrapCLI (Text.unpack project) (fixtureSpec root failContainer failCleanup)
    naturalExit <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_NATURAL_EXIT"
    when (naturalExit == Just "1") $ do
        threadDelay 300000
        appendFile (root </> "natural-exits") "child exited\n"

{- | The same installed binary entered as a frame child: a shipped frame
transaction (such as a recovery observation) reaches the fixture project's own
interpreter, exactly as a project binary dispatches it.
-}
runLifecycleFrameChild :: IO ()
runLifecycleFrameChild = do
    project <- normalizeExecutableIdentity <$> getExecutablePath
    root <- getEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_ROOT"
    failContainer <- (== Just "1") <$> lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_FAIL"
    failCleanup <- (== Just "1") <$> lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_CLEANUP_FAIL"
    withArgs ["--hostbootstrap-frame-child"] $
        CLI.runHostBootstrapCLI (Text.unpack project) (fixtureSpec root failContainer failCleanup)

productionSnapshotRearmCase :: TestTree
productionSnapshotRearmCase =
    testCase "Production re-arms a closed snapshot in its installed encoding" $ do
        let snapshotRows root executable =
                filter (Text.isPrefixOf "snapshot." . fst) <$> fixtureAuthorityImage root executable
            formatBytes version = LazyByteString.toStrict (Builder.toLazyByteString (Builder.word64BE version))
            assertFormat version rows = case rows of
                [(_, Just (_, bytes))] ->
                    assertBool "the recorded snapshot uses the expected plan encoding"
                        (("HOSTBOOTSTRAP-PLAN" <> formatBytes version) `ByteString.isInfixOf` bytes)
                _ -> assertFailure ("expected one Production snapshot, found " <> show (map fst rows))
        withFixtureEnvironmentNamed "hostbootstrap-closed-snapshot-rearm" False False $ \root _ -> do
            executable <- fixtureExecutable root
            runPublicProcess root False "rearm-legacy-up" >>= (@?= ExitSuccess)
            original <- snapshotRows root executable
            assertFormat 11 original
            runPublicProcess root False "rearm-destroy" >>= (@?= ExitSuccess)
            closed <- fixtureAuthorityImage root executable
            assertBool "Destroy closed the Production lease" $
                any (\(key, row) -> "lease." `Text.isPrefixOf` key && maybe False (ByteString.isPrefixOf "closed\t" . snd) row) closed
            runPublicProcess root False "rearm-declared-up" >>= (@?= ExitSuccess)
            snapshotRows root executable >>= (@?= original)
            runPublicProcess root False "rearm-destroy" >>= (@?= ExitSuccess)
        withFixtureEnvironmentNamed "hostbootstrap-fresh-snapshot-rearm" False False $ \root _ -> do
            executable <- fixtureExecutable root
            runPublicProcess root False "rearm-declared-up" >>= (@?= ExitSuccess)
            snapshotRows root executable >>= assertFormat 12
            runPublicProcess root False "rearm-destroy" >>= (@?= ExitSuccess)

{- | Re-enter the public command in a process whose host-tool discovery sees
only the fixture's explicit environment, leaving the suite process alone.
-}
runLifecycleRoot :: String -> IO ()
runLifecycleRoot verb = do
    project <- normalizeExecutableIdentity <$> getExecutablePath
    root <- getEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_ROOT"
    failContainer <- (== Just "1") <$> lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_FAIL"
    failCleanup <- (== Just "1") <$> lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_CLEANUP_FAIL"
    let spec = fixtureSpec root failContainer failCleanup
        runRearmFixture declaration action =
            withArgs ["project", action] $
                CLI.runHostBootstrapCLI (Text.unpack project) (snapshotRearmFixtureSpec root declaration)
    case verb of
        "rearm-legacy-up" -> runRearmFixture id "up"
        "rearm-declared-up" -> runRearmFixture withoutOwnResourceRecord "up"
        "rearm-destroy" -> runRearmFixture withoutOwnResourceRecord "destroy"
        "seed-production-migration" -> do
            withArgs ["project", "up"] $ CLI.runHostBootstrapCLI (Text.unpack project) spec
            seedNativeRecoveryFixture root
        -- The Harness route: generate the test config, then run every case against the same
        -- root/VM/container plan, so each child frame admits the Harness root-scope capsule.
        "harness" -> do
            withCurrentDirectory root $ do
                withArgs ["test", "init", "--replace"] $ CLI.runHostBootstrapCLI (Text.unpack project) spec
                withArgs Fixture.fixtureFullRunArgs $ CLI.runHostBootstrapCLI (Text.unpack project) spec
        "abandon-harness" ->
            withCurrentDirectory root $ do
                let abandoned = fixtureSpecWith (abandonedFixtureSuite root) root failContainer failCleanup
                withArgs ["test", "init", "--replace"] $ CLI.runHostBootstrapCLI (Text.unpack project) abandoned
                withArgs Fixture.fixtureFullRunArgs $ CLI.runHostBootstrapCLI (Text.unpack project) abandoned
        "recover-harness" ->
            withCurrentDirectory root $ withArgs Fixture.fixtureFullRunArgs $
                CLI.runHostBootstrapCLI (Text.unpack project) (recoveredFixtureSuccessorSpec root)
        "recover-harness-reinit" ->
            withCurrentDirectory root $ do
                let successor = recoveredFixtureSuccessorSpec root
                withArgs ["test", "init", "--replace"] $ CLI.runHostBootstrapCLI (Text.unpack project) successor
                withArgs Fixture.fixtureFullRunArgs $ CLI.runHostBootstrapCLI (Text.unpack project) successor
        _ ->
            withArgs ["project", verb] $
                CLI.runHostBootstrapCLI (Text.unpack project) spec

runCancellationProbe :: IO ()
runCancellationProbe = do
    root <- getEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_ROOT"
    completed <- newEmptyMVar
    worker <- forkIO $ do
        result <- Exception.try (runLifecycleRoot "up") :: IO (Either Exception.SomeException ())
        putMVar completed result
    let marker = root </> "cancellation-child.pid"
        waitMarker = do
            present <- doesFileExist marker
            bytes <- if present then ByteStringChar8.readFile marker else pure ByteStringChar8.empty
            case if ByteStringChar8.null bytes || ByteStringChar8.last bytes /= '\n'
                    then Nothing else readMaybe (ByteStringChar8.unpack bytes) of
                Just identity -> pure identity
                Nothing -> threadDelay 25000 >> waitMarker
    ready <- timeout (20 * 1000000) waitMarker
    identity <- case ready of
        Nothing -> killThread worker >> assertFailure "the lifecycle child never entered its controlled wait"
        Just identity -> pure identity
    killThread worker
    result <- timeout (20 * 1000000) (takeMVar completed)
    case result of
        Just (Left failure) -> (Exception.fromException failure :: Maybe Exception.AsyncException) @?= Just Exception.ThreadKilled
        Just (Right ()) -> assertFailure "the cancelled lifecycle command returned normally"
        Nothing -> assertFailure "the lifecycle cancellation did not finish cleanup"
    gone <- timeout (5 * 1000000) (awaitFixtureProcessGone identity)
    gone @?= Just ()

installFixtureCrashHandler :: FilePath -> IO ()
#if defined(mingw32_HOST_OS)
installFixtureCrashHandler _ = pure ()
#else
installFixtureCrashHandler root = do
    enabled <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_CRASH_CHILD"
    when (enabled == Just "1") $ do
        _ <- installHandler sigUSR1 (Catch (exitImmediately (ExitFailure 9))) Nothing
        identity <- currentFixtureProcessId
        writeFile (root </> "child-pid") (show identity <> "\n")
#endif

crashedChildFixture :: FilePath -> IO ()
crashedChildFixture root = do
    executable <- fixtureExecutable root
    childEnvironment <- recursiveFixtureEnvironment root False False
    result <- timeout (45 * 1000000) $
        readCreateProcessWithExitCode
            (proc executable ["--hostbootstrap-recursive-lifecycle-root", "up"])
                {env = Just (("HOSTBOOTSTRAP_RECURSIVE_CRASH_AFTER_SETTLE", "1") : childEnvironment)} ""
    case result of
        Nothing -> assertFailure "child crash did not fail the root within the bound"
        Just (status, _, diagnostic) -> assertEqual diagnostic (ExitFailure 1) status
    marker <- readFile' (root </> "child-pid")
    identity <- maybe (assertFailure "child pid is malformed") pure (readMaybe marker)
    gone <- timeout (5 * 1000000) (awaitFixtureProcessGone identity)
    gone @?= Just ()
    runPublicProcess root False "destroy" >>= (@?= ExitSuccess)

interruptedRootFixture :: FilePath -> IO ()
#if defined(mingw32_HOST_OS)
interruptedRootFixture _ = ioError (userError "POSIX root interruption is unavailable on Windows")
#else
interruptedRootFixture root = do
    executable <- fixtureExecutable root
    childEnvironment <- recursiveFixtureEnvironment root False False
    withCreateProcess (proc executable ["--hostbootstrap-recursive-lifecycle-root", "up"])
        {env = Just (("HOSTBOOTSTRAP_RECURSIVE_BLOCK_CONTAINER", "1") : childEnvironment)} $
        \_ _ _ rootProcess -> do
            let marker = root </> "interrupt-container.pid"
                waitMarker = do
                    present <- doesFileExist marker
                    bytes <- if present then ByteStringChar8.readFile marker else pure ByteStringChar8.empty
                    case if ByteStringChar8.null bytes || ByteStringChar8.last bytes /= '\n'
                            then Nothing else readMaybe (ByteStringChar8.unpack bytes) of
                        Just identity -> pure identity
                        Nothing -> threadDelay 25000 >> waitMarker
            identity <- timeout (20 * 1000000) waitMarker >>= maybe (assertFailure "container never entered its controlled wait") pure
            rootPid <- getPid rootProcess >>= maybe (assertFailure "root process exited before interruption") pure
            signalProcess sigINT rootPid
            status <- timeout (20 * 1000000) (waitForProcess rootProcess)
            case status of
                Just (ExitFailure _) -> pure ()
                Just ExitSuccess -> assertFailure "interrupted root exited successfully"
                Nothing -> terminateProcess rootProcess >> assertFailure "interrupted root did not exit"
            gone <- timeout (5 * 1000000) (awaitFixtureProcessGone identity)
            when (gone == Nothing) $ do
                _ <- Exception.try (getProcessGroupIDOf (fromIntegral identity) >>= signalProcessGroup sigTERM)
                    :: IO (Either Exception.IOException ())
                pure ()
            gone @?= Just ()
            doesFileExist (root </> "reverse-attempts") >>= (@?= False)
    before <- fixtureAuthorityImage root executable
    (status, _, diagnostic) <- readCreateProcessWithExitCode
        (proc executable ["--hostbootstrap-recursive-lifecycle-root", "destroy"])
            {env = Just childEnvironment} ""
    status @?= ExitFailure 1
    assertBool "destroy refuses the interrupted unknown effect" ("EffectOutcomeUnknown" `isInfixOf` diagnostic)
    after <- fixtureAuthorityImage root executable
    let operationRows = filter (Text.isPrefixOf "op." . fst)
        childSessions =
            [ key
            | (key, Just (_, bytes)) <- before
            , "session." `Text.isPrefixOf` key
            , any (`ByteStringChar8.isInfixOf` bytes) ["project:vm", "project:container"]
            ]
        childFence key = "fence." <> fst (Text.breakOn "..." (Text.drop 8 key))
    operationRows after @?= operationRows before
    assertBool "the interrupted VM and container sessions were recorded" (length childSessions >= 2)
    mapM_ (\key -> do
        let fence = childFence key
        assertBool ("missing child fence " <> Text.unpack fence) (lookup fence before /= Nothing)
        lookup fence after @?= lookup fence before) childSessions
    doesFileExist (root </> "reverse-attempts") >>= (@?= False)
    -- Once the container's own observer verifies the effect absent, the root
    -- records that absence over the exact row and the requested Destroy completes.
    (observedStatus, _, observedDiagnostic) <- readCreateProcessWithExitCode
        (proc executable ["--hostbootstrap-recursive-lifecycle-root", "destroy"])
            {env = Just (("HOSTBOOTSTRAP_RECURSIVE_OBSERVE_ABSENT", "1") : childEnvironment)} ""
    assertEqual ("destroy after the verified absence; diagnostic: " <> observedDiagnostic) ExitSuccess observedStatus
    settled <- fixtureAuthorityImage root executable
    -- The container's observation crossed its composed route from the root: through
    -- the VM's incus layer with the container's docker layer nested inside it, never
    -- along the container's single edge from the root.
    crossingLines <- lines <$> readFile' (root </> "crossings")
    let crossings = [crossing | Just crossing <- map readMaybe crossingLines] :: [(String, [String])]
    let frameChild (_, arguments) = "--hostbootstrap-frame-child" `elem` arguments
        observations = filter frameChild crossings
    assertBool ("the container observation crossed the VM then the container: " <> show observations)
        (any (\(tool, arguments) -> tool == "incus" && "docker" `elem` arguments) observations)
    assertBool ("a frame child was reached along a bare container edge: " <> show observations)
        (not (any ((== "docker") . fst) observations))
    assertBool "no operation remains outcome-unknown"
        (not (any (\(_, record) -> maybe False (ByteStringChar8.isInfixOf "OutcomeUnknown" . snd) record) (operationRows settled)))
#endif

awaitFixtureProcessGone :: Int -> IO ()
#if defined(mingw32_HOST_OS)
awaitFixtureProcessGone _ = ioError (userError "POSIX cancellation observation is unavailable on Windows")
#else
awaitFixtureProcessGone identity = do
    observed <- Exception.try (signalProcess nullSignal (fromIntegral identity)) :: IO (Either Exception.IOException ())
    case observed of
        Left failure | isDoesNotExistError failure -> pure ()
        Left failure -> Exception.throwIO failure
        Right () -> threadDelay 25000 >> awaitFixtureProcessGone identity
#endif

-- | Opt-in live confirmation: the recursive child releases a real cluster
-- whose origin and container identity were established by the ownership row.
runRoutedLiveProbe :: IO ()
runRoutedLiveProbe =
    withFixtureEnvironmentNamed "hostbootstrap-recursive-managed-kind-live" False False $ \root _ -> do
        lookupEnv "HOSTBOOTSTRAP_RECURSIVE_REAL_DOCKER" >>= (@?= Just "1")
        executable <- fixtureExecutable root
        let project = Text.unpack (normalizeExecutableIdentity executable)
            plan = resolvePlan project (root </> "container") Production
            name = clusterName plan
            config = ByteStringChar8.pack "kind: Cluster\napiVersion: kind.x-k8s.io/v1alpha4\nnodes:\n- role: control-plane\n  image: kindest/node:v1.36.1@sha256:3489c7674813ba5d8b1a9977baea8a6e553784dab7b84759d1014dbd78f7ebd5\n"
            owned = Owned.OwnedCluster name (name <> "-control-plane") [] (Just (config, sha256Hex config)) (clusterKubeconfigPath plan) "routed-live-fixture"
        substrate <- either assertFailure pure =<< detect
        host <- buildHostConfig substrate
        kind <- maybe (assertFailure "kind is not installed") pure =<< resolveInstalled host Kind
        (listStatus, clusters, _) <- readProcessWithExitCode (absExePath kind) ["get", "clusters"] ""
        listStatus @?= ExitSuccess
        assertBool "the live fixture cluster name must be absent" (name `notElem` lines clusters)
        store <- expectRight =<< openProtectedStore (clusterRuntimeStateDirectory plan)
        key <- either (assertFailure . show) pure (Owned.ownedClusterRecordKey owned)
        let cleanup = do
                outcome <- withProtectedEntry store $ \entry -> Right <$> Owned.releaseRetainedOwnedCluster host entry key owned
                either (assertFailure . show) (either (assertFailure . show) (const (pure ()))) outcome
        (do
            runPublicProcess root False "up" >>= (@?= ExitSuccess)
            created <- withProtectedEntry store $ \entry -> Right <$> Owned.reconcileOwnedCluster KindDriver host entry key owned
            assertBool ("the fixture created and bound its cluster: " <> show created)
                (case created of Right (Right (Owned.ClusterCreated _)) -> True; _ -> False)
            runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
            assertRecordedChildOperations root "Released" ["core.deploy-kind"]
            fenceKey <- either (assertFailure . show) pure (mkRecordKey "routed-cluster-cleanup-fence")
            rows <- expectRight =<< withProtectedEntry store (\entry -> do
                fence <- readProtectedRecord entry fenceKey
                cluster <- readProtectedRecord entry key
                pure ((,) <$> fence <*> cluster))
            assertBool "the routed cleanup recorded its fence and retired the cluster origin"
                (case rows of (Just _, Nothing) -> True; _ -> False)
            (afterStatus, afterClusters, _) <- readProcessWithExitCode (absExePath kind) ["get", "clusters"] ""
            afterStatus @?= ExitSuccess
            assertBool "the routed cleanup removed its cluster" (name `notElem` lines afterClusters)
            putStrLn "routed live cleanup released its owned Kind cluster"
            ) `Exception.finally` cleanup

{- | The far-frame exposure observation, run as its own process so that the frame
child it crosses into resolves its tools from the fixture environment.
-}
runExposureObservationProbe :: FilePath -> String -> IO ()
runExposureObservationProbe state cluster = do
    executable <- getExecutablePath
    observed <-
        observeShippedClusterExposureAt
            (HostConfig (Substrate LinuxCpu Amd64) Map.empty)
            (mkSelfRef (LocalSelfPath executable) (InVMSelfPath executable))
            localContext
            state
            cluster
            "web"
    case observed of
        Right port -> print port
        Left failure -> hPutStrLn stderr (Text.unpack failure) >> exitWith (ExitFailure 1)

runAdoptedInterruptionProbe :: FilePath -> IO ()
runAdoptedInterruptionProbe readyPath = do
    setEnv "HOSTBOOTSTRAP_RECURSIVE_PAUSE_ADOPTED" readyPath
    runLifecycleRoot "destroy"
    assertFailure "destroy returned before the adopted interruption"

spawnAdoptedInterruptionProbe :: FilePath -> FilePath -> IO ProcessHandle
spawnAdoptedInterruptionProbe root readyPath = do
    executable <- fixtureExecutable root
    childEnvironment <- recursiveFixtureEnvironment root False False
    (_, _, _, child) <-
        createProcess
            (proc executable ["--hostbootstrap-adopted-interruption-probe", readyPath])
                { env = Just childEnvironment
                }
    pure child

withFixtureEnvironment :: Bool -> (FilePath -> CLI.ProjectSpec Fixture.ProjectConfig Fixture.TestConfig -> IO result) -> IO result
withFixtureEnvironment failContainer = withFixtureEnvironmentFor failContainer False

withFixtureEnvironmentFor :: Bool -> Bool -> (FilePath -> CLI.ProjectSpec Fixture.ProjectConfig Fixture.TestConfig -> IO result) -> IO result
withFixtureEnvironmentFor = withFixtureEnvironmentNamed "hostbootstrap-recursive"

withFixtureEnvironmentNamed :: String -> Bool -> Bool -> (FilePath -> CLI.ProjectSpec Fixture.ProjectConfig Fixture.TestConfig -> IO result) -> IO result
withFixtureEnvironmentNamed prefix failContainer failCleanup use = do
    source <- getExecutablePath
    -- Keep the installed fixture and its project root together, outside the
    -- deeply nested Cabal output path and within every child's native anchor.
    withSystemTempDirectory prefix $ \root -> do
        executable <- fixtureExecutable root
        copyFile source executable
        provisionInstalledIdentity executable >>= either assertFailure pure
        let project = normalizeExecutableIdentity executable
            configPath = root </> Text.unpack project <.> "dhall"
        fixtureTools <- prepareRecursiveFixtureTools root
        createDirectory (root </> "vm")
        createDirectory (root </> "container")
        writeProjectConfigFile Fixture.projectConfigCodec configPath (Fixture.defaultProjectConfig project (Text.pack root) HostOrchestrator)
        let suffix = if os == "mingw32" then ".exe" else ""
        mapM_ (\tool -> doesFileExist (fixtureTools </> (tool <> suffix)) >>= assertBool ("missing fixture tool " <> tool)) ["incus", "docker"]
        use root (fixtureSpec root failContainer failCleanup)

{- | Seed the retained cluster's ownership record, its recorded exposure, and the one
relay that exposure names, in the native fake cluster the fixture's docker and kind
tools serve. The cluster and its exposure are the exact ones the child frame derives
from its own plan, so the reverse action finds them without any caller-supplied name.
-}
seedNativeClusterExposure :: FilePath -> IO (FilePath, FilePath, String)
seedNativeClusterExposure root = do
    executable <- fixtureExecutable root
    let project = Text.unpack (normalizeExecutableIdentity executable)
        plan = resolvePlan project (root </> "container") Production
        retained = Cluster.retainedClusterProjection plan
        nativeRoot = root </> "native-cluster"
        name = clusterName plan
        digest = Text.replicate 64 "a"
        nonce = Text.replicate 64 "b"
        identity = Text.replicate 64 "c"
        relay = "hostbootstrap-exposure-" <> Text.take 32 (sha256Hex (TextEncoding.encodeUtf8 (digest <> nonce)))
        record =
            TextEncoding.encodeUtf8 . Text.pack $
                unwords ["ExposureManaged", show digest, show nonce, show relay, show identity, show [("web" :: Text.Text, 20000 :: Int, 41000 :: Int)]]
    _ <- FakeCluster.newClusterFixture nativeRoot []
    (control, workers) <- case Cluster.retainedClusterNodeNames retained of
        first : rest -> pure (first, rest)
        [] -> assertFailure "the retained cluster has no node"
    FakeCluster.declareNodes nativeRoot (control : workers)
    self <- FakeCluster.prepareFixtureExecutables nativeRoot
    let tool toolName = either (error . show) id (mkAbsExe (FakeCluster.fixtureToolPath self toolName))
        host = HostConfig (Substrate LinuxCpu Amd64) (Map.fromList [(Kind, tool "kind"), (Docker, tool "docker")])
        owned = Owned.OwnedCluster name control workers Nothing (Cluster.retainedClusterKubeconfigPath retained) "routed-native-fixture"
    store <- expectRight =<< openProtectedStore (Cluster.retainedClusterStateDirectory retained)
    clusterKey <- expectRight (Owned.ownedClusterRecordKey owned)
    segment <- expectRight (mkRecordSegment ("cluster:" <> Text.pack name))
    exposureKey <- expectRight (mkRecordKey (segment <> recordTupleSeparator <> "exposure"))
    FakeCluster.withFakeClusterClient nativeRoot $ do
        _ <- expectRight =<< expectRight =<< withProtectedEntry store (\entry -> Right <$> Owned.reconcileOwnedCluster KindDriver host entry clusterKey owned)
        pure ()
    FakeCluster.writeRelays
        nativeRoot
        [ FakeCluster.FakeRelay
            (Text.unpack identity)
            (Text.unpack relay)
            [ ("io.hostbootstrap.owner", "fixture-owner")
            , ("io.hostbootstrap.cluster", "fixture-cluster")
            , ("io.hostbootstrap.generation", "1")
            , ("io.hostbootstrap.operation", Text.unpack nonce)
            , ("io.hostbootstrap.spec", Text.unpack digest)
            ]
            [(20000, "127.0.0.1", 41000)]
            True
            [("web", 20000, "fixture-target", 80)]
            []
        ]
    _ <- expectRight =<< withProtectedEntry store (\entry -> compareAndSwapProtectedRecord entry exposureKey ExpectAbsent record)
    pure (nativeRoot, Cluster.retainedClusterStateDirectory retained, name)

fixtureExecutable :: FilePath -> IO FilePath
fixtureExecutable root = (root </>) . takeFileName <$> getExecutablePath

#if defined(linux_HOST_OS)
-- Kill the real fixture at the publication boundary after root settlement but
-- before its session-close rename. This is a temporary test-only shared object;
-- it does not add a failpoint or an environment switch to production code.
compileRootCloseInterceptor :: FilePath -> IO FilePath
compileRootCloseInterceptor root = do
    let source = root </> "root-close-interceptor.c"
        library = root </> "root-close-interceptor.so"
    writeFile source $ unlines
        [ "#define _GNU_SOURCE"
        , "#include <dlfcn.h>"
        , "#include <fcntl.h>"
        , "#include <signal.h>"
        , "#include <string.h>"
        , "#include <unistd.h>"
        , "int rename(const char *source, const char *target) {"
        , "  static int (*real_rename)(const char *, const char *);"
        , "  if (!real_rename) real_rename = dlsym(RTLD_NEXT, \"rename\");"
        , "  if (strstr(target, \"/session.\")) {"
        , "    char bytes[16384]; int fd = open(source, O_RDONLY);"
        , "    if (fd >= 0) {"
        , "      ssize_t size = read(fd, bytes, sizeof(bytes) - 1); close(fd);"
        , "      if (size > 0) { bytes[size] = 0;"
        , "        if (strstr(bytes, \"\\nclosed\\t\") && strstr(bytes, \"project:root\")) {"
        , "          kill(getpid(), SIGKILL); _exit(99);"
        , "        }"
        , "      }"
        , "    }"
        , "  }"
        , "  return real_rename(source, target);"
        , "}"
        ]
    compiler <- findExecutable "gcc" >>= maybe (assertFailure "the C compiler is unavailable") pure
    (status, _, diagnostic) <- readProcessWithExitCode compiler ["-shared", "-fPIC", "-O2", "-o", library, source, "-ldl"] ""
    assertBool ("could not compile the root interruption fixture: " <> diagnostic) (status == ExitSuccess)
    pure library
#endif

runPublicProcess :: FilePath -> Bool -> String -> IO ExitCode
runPublicProcess root failContainer = runPublicProcessFor root failContainer False

crashReverseFixture :: IO ()
#if defined(mingw32_HOST_OS)
crashReverseFixture = ioError (userError "fixture interrupted during reverse")
#else
crashReverseFixture = exitImmediately (ExitFailure 91)
#endif

runCrashReverseProcess :: FilePath -> IO ExitCode
runCrashReverseProcess root = do
    executable <- fixtureExecutable root
    childEnvironment <- recursiveFixtureEnvironment root False False
    (_, _, _, child) <- createProcess (proc executable ["--hostbootstrap-recursive-lifecycle-root", "destroy"])
        {env = Just (("HOSTBOOTSTRAP_RECURSIVE_FIXTURE_CRASH_REVERSE", "1") : childEnvironment)}
    waitForProcess child

runPublicProcessFor :: FilePath -> Bool -> Bool -> String -> IO ExitCode
runPublicProcessFor root failContainer failCleanup verb = do
    executable <- fixtureExecutable root
    childEnvironment <- recursiveFixtureEnvironment root failContainer failCleanup
    (_, _, _, child) <- createProcess (proc executable ["--hostbootstrap-recursive-lifecycle-root", verb]){env = Just childEnvironment}
    waitForProcess child

registryCredentialRouteCase :: Maybe (String, String) -> IO ()
registryCredentialRouteCase credential =
    withLocalGuestFrame ["RegistrySpec", "registry credential across real process boundaries"] $
        withFixtureEnvironment False $ \root _ -> do
            let config = root </> "fixture-docker-config"
            case credential of
                Nothing -> pure ()
                Just (raw, _) -> do
                    createDirectory config
                    writeFile (config </> "config.json") raw
            executable <- fixtureExecutable root
            environment <- recursiveFixtureEnvironment root False False
            (status, output, diagnostic) <-
                readCreateProcessWithExitCode
                    (proc executable ["--hostbootstrap-recursive-lifecycle-root", "up"])
                        {env = Just (("HOSTBOOTSTRAP_RECURSIVE_REGISTRY_CASE", "1") : environment)}
                    ""
            assertBool (output <> diagnostic) (status == ExitSuccess)
            let target = "/usr/local/bin/" <> Text.unpack (normalizeExecutableIdentity executable)
                providerArgs =
                    ["exec", "fixture-vm", "--cwd", "/", "-T", "--", target, "--hostbootstrap-lifecycle-child"]
                        <> [registryHandoffArgument | maybe False (const True) credential]
                dockerArgs =
                    ["run", "--rm", "-i", "--network=host", "-e", "HOSTBOOTSTRAP_CURRENT_FRAME=vm-project-container-2"]
                        <> maybe [] (const ["-e", registryAuthEnvVar]) credential
                        <> ["-w", "/", "fixture:image", "--hostbootstrap-lifecycle-child"]
            readCrossingEvents root >>= (@?= [("incus", providerArgs), ("docker", dockerArgs)])
            readFile' (root </> "registry-docker-environment")
                >>= (@?= show (fmap snd credential) <> "\n")

recursiveFixtureEnvironment :: FilePath -> Bool -> Bool -> IO [(String, String)]
recursiveFixtureEnvironment root failContainer failCleanup = do
    executable <- fixtureExecutable root
    fixtureTools <- prepareRecursiveFixtureTools root
    filter ((/= registryAuthEnvVar) . map toUpper . fst) <$> fixtureToolEnvironment fixtureTools
        ( [ ("DOCKER_CONFIG", root </> "fixture-docker-config")
        , ("HOSTBOOTSTRAP_RECURSIVE_FIXTURE_EXE", executable)
        , ("HOSTBOOTSTRAP_RECURSIVE_FIXTURE_ROOT", root)
        , ("HOSTBOOTSTRAP_RECURSIVE_FIXTURE_FAIL", if failContainer then "1" else "0")
        , ("HOSTBOOTSTRAP_RECURSIVE_FIXTURE_CLEANUP_FAIL", if failCleanup then "1" else "0")
        ] <> concat
            [ [("HOSTBOOTSTRAP_HOST_SUBSTRATE", "linux-cpu"), ("HOSTBOOTSTRAP_HOST_ARCH", "amd64")]
            | nativeClusterFixture root
            ]
        )

{- | Two up and destroy cycles over one store for a plan whose container frame
hosts a registry record. @rootReads@ says whether the root reads the declared
object before the node that depends on it.
-}
registryCycle :: String -> Bool -> IO ()
registryCycle name rootReads =
    withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
        withFixtureEnvironmentNamed name False False $ \root _ -> do
            executable <- fixtureExecutable root
            let stateDirectory = fixtureRegistryStateDirectory (Text.unpack (normalizeExecutableIdentity executable)) root
                calls = root </> "kubectl-calls"
                assertRegistry generation disposition = do
                    records <- filter (frameWire "project:deploy-registry" `ByteStringChar8.isInfixOf`) . map snd <$> recoveredFixtureResources root executable
                    let coordinate = frameWire "project:deploy-registry" <> frameWire (ByteStringChar8.pack (show (generation :: Int)))
                    assertBool ("the registry record is not " <> show (disposition, generation) <> ": " <> show records) $
                        case records of
                            [bytes] -> coordinate `ByteStringChar8.isInfixOf` bytes && frameWire disposition `ByteStringChar8.isSuffixOf` bytes
                            _ -> False
                cycleAt generation = do
                    writeFile (root </> "registry-generation") (show generation)
                    runPublicProcess root False "up" >>= (@?= ExitSuccess)
                    assertRegistry generation "owned"
                    runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
                    assertRegistry generation "released"
            createDirectoryIfMissing True stateDirectory
            writeFile (stateDirectory </> "cluster.kubeconfig") "fixture\n"
            cycleAt 1
            cycleAt 2
            removals <- lines <$> readFile' calls
            observed <- doesFileExist (root </> "kubectl-observations")
            assertEqual "whether the root read the declared object" rootReads observed
            when rootReads $ do
                queries <- readFile' (root </> "kubectl-observations")
                assertBool ("the root did not read the unrecorded object store: " <> queries) ("deployment/object-store" `isInfixOf` queries)
            length removals @?= 2
            assertBool ("the removal did not name the retained Deployment: " <> show removals) (all ("deployment/registry" `isInfixOf`) removals)

{- | @down@ releases the container frame's records and the retained cluster; the
@destroy@ that continues it has nothing left to release or delete there.
-}
registryDownThenDestroy :: String -> IO ()
registryDownThenDestroy name =
    withLocalGuestFrame ["RecursiveLifecycleSpec (root/VM/container process-transport fixture)"] $
        withFixtureEnvironmentNamed name False False $ \root _ -> do
            executable <- fixtureExecutable root
            let stateDirectory = fixtureRegistryStateDirectory (Text.unpack (normalizeExecutableIdentity executable)) root
                assertReleased = do
                    records <- filter (frameWire "project:deploy-registry" `ByteStringChar8.isInfixOf`) . map snd <$> recoveredFixtureResources root executable
                    assertBool ("the registry record is not released: " <> show records) $
                        case records of
                            [bytes] -> frameWire "released" `ByteStringChar8.isSuffixOf` bytes
                            _ -> False
            createDirectoryIfMissing True stateDirectory
            writeFile (stateDirectory </> "cluster.kubeconfig") "fixture\n"
            writeFile (root </> "registry-generation") "1"
            runPublicProcess root False "up" >>= (@?= ExitSuccess)
            (nativeRoot, _, _) <- seedNativeClusterExposure root
            runPublicProcess root False "down" >>= (@?= ExitSuccess)
            assertReleased
            released <- length <$> FakeCluster.recordedClusterMutations nativeRoot
            runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
            assertReleased
            mutations <- drop released <$> FakeCluster.recordedClusterMutations nativeRoot
            assertBool ("destroy deleted the released cluster again: " <> show mutations) (not (any ("delete" `isPrefixOf`) mutations))
            registryRebindAfterDown "hostbootstrap-recursive-managed-registry-rebind-native-reverse"
            registryDownAfterRefusedUp "hostbootstrap-recursive-managed-registry-down-refused-rearm-native-reverse"

registryDownAfterRefusedUp :: String -> IO ()
registryDownAfterRefusedUp name =
    withFixtureEnvironmentNamed name False False $ \root _ -> do
        executable <- fixtureExecutable root
        let stateDirectory = fixtureRegistryStateDirectory (Text.unpack (normalizeExecutableIdentity executable)) root
        createDirectoryIfMissing True stateDirectory
        writeFile (stateDirectory </> "cluster.kubeconfig") "fixture\n"
        writeFile (root </> "registry-generation") "1"
        runPublicProcess root False "up" >>= (@?= ExitSuccess)
        (nativeRoot, _, _) <- seedNativeClusterExposure root
        runPublicProcess root False "down" >>= (@?= ExitSuccess)
        settled <- fixtureAuthorityImage root executable
        runPublicProcess root False "down" >>= (@?= ExitSuccess)
        fixtureAuthorityImage root executable >>= (@?= settled)

        released <- recoveredFixtureResources root executable
        assertBool "the terminal Down released the cluster and registry" $
            length released == 2 && all (ByteStringChar8.isSuffixOf (frameWire "released") . snd) released
        writeFile (root </> "refuse-renewed-up") "fixture\n"
        runPublicProcess root False "up" >>= (@?= ExitFailure 1)
        recoveredFixtureResources root executable >>= (@?= released)
        reverseMutations <- FakeCluster.recordedClusterMutations nativeRoot
        crossings <- readCrossingEvents root
        runPublicProcess root False "down" >>= (@?= ExitSuccess)
        readCrossingEvents root >>= (@?= crossings)
        recoveredFixtureResources root executable >>= (@?= released)
        FakeCluster.recordedClusterMutations nativeRoot >>= (@?= reverseMutations)
        failedUpDown <- fixtureAuthorityImage root executable
        runPublicProcess root False "down" >>= (@?= ExitSuccess)
        fixtureAuthorityImage root executable >>= (@?= failedUpDown)
        runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
        final <- fixtureAuthorityImage root executable
        assertBool "the Destroy closed Production mode" (all (not . Text.isPrefixOf "mode." . fst) final)

{- | @down@ releases the container frame's records and the retained cluster; the
@up@ that follows rebinds the run the @down@ retained and records the registry
again at a later generation, and the @destroy@ after it settles that run. The
caller holds the local guest frame.
-}
registryRebindAfterDown :: String -> IO ()
registryRebindAfterDown name =
    withFixtureEnvironmentNamed name False False $ \root _ -> do
        executable <- fixtureExecutable root
        let stateDirectory = fixtureRegistryStateDirectory (Text.unpack (normalizeExecutableIdentity executable)) root
            assertRegistry generation disposition = do
                records <- filter (frameWire "project:deploy-registry" `ByteStringChar8.isInfixOf`) . map snd <$> recoveredFixtureResources root executable
                let coordinate = frameWire "project:deploy-registry" <> frameWire (ByteStringChar8.pack (show (generation :: Int)))
                assertBool ("the registry record is not " <> show (disposition, generation) <> ": " <> show records) $
                    case records of
                        [bytes] -> coordinate `ByteStringChar8.isInfixOf` bytes && frameWire disposition `ByteStringChar8.isSuffixOf` bytes
                        _ -> False
        createDirectoryIfMissing True stateDirectory
        writeFile (stateDirectory </> "cluster.kubeconfig") "fixture\n"
        writeFile (root </> "registry-generation") "1"
        runPublicProcess root False "up" >>= (@?= ExitSuccess)
        assertRegistry 1 "owned"
        _ <- seedNativeClusterExposure root
        runPublicProcess root False "down" >>= (@?= ExitSuccess)
        assertRegistry 1 "released"
        writeFile (root </> "registry-generation") "2"
        runPublicProcess root False "up" >>= (@?= ExitSuccess)
        assertRegistry 2 "owned"
        runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
        assertRegistry 2 "released"

-- | The fixture whose container frame holds a hosted registry record.
registryFixture :: FilePath -> Bool
registryFixture root = "managed-registry" `isInfixOf` root

fixtureRegistryStateDirectory :: String -> FilePath -> FilePath
fixtureRegistryStateDirectory project root =
    Cluster.retainedClusterStateDirectory (Cluster.retainedClusterProjection (resolvePlan project (root </> "container") Production))

{- | Acquire the container frame's cluster record the way a node does: bind the
pending gate to the prepared call, settle at the fixture's current generation,
and carry the managed record. No cluster is created or probed.
-}
acquireFixtureCluster :: FilePath -> StepExecution scope planId -> IO StepObservation
acquireFixtureCluster root execution = do
    generation <- read <$> readFile' (root </> "registry-generation")
    resolved <-
        either (assertFailure . show) pure $
            Reconcile.withNodeResourceOfKind execution ClusterResourceKind "core:deploy-kind" $ \cluster ->
                either (assertFailure . show) id $
                    Reconcile.withNodeObservedResource execution cluster generation 1 $ \observed -> do
                        descriptor <- either (assertFailure . show) pure (Reconcile.plannedNodeOperation execution cluster observed "cluster:create")
                        bound <- Reconcile.withStepExecutionOperationEffect execution descriptor $ \active ->
                            pure $
                                join $
                                    Reconcile.withPreparedZeroDependencyOperation descriptor active $ \operation preconditions -> do
                                        settled <- Reconcile.completeReconcile observed operation preconditions (Reconcile.BackendCreated generation)
                                        Reconcile.withReconcileResult
                                            settled
                                            (\managed receipt _ -> Right (Reconcile.carryManagedResourceSettlement execution managed receipt "cluster-reconcile-v1"))
                                            (\_ _ -> error "the fixture cluster became foreign")
                        either (assertFailure . show) (>>= either (assertFailure . show) pure) bound
    resolved
    pure StepChanged

{- | Record the root frame's provider as a real provider does: its generation is
the same for every incarnation.
-}
acquireFixtureProvider :: StepExecution scope planId -> IO StepObservation
acquireFixtureProvider execution = do
    resolved <-
        either (assertFailure . show) pure $
            Reconcile.withNodeResourceOfKind execution ProviderResourceKind "core:deploy-vm" $ \provider ->
                either (assertFailure . show) id $
                    Reconcile.withNodeObservedResource execution provider 1 1 $ \observed -> do
                        descriptor <- either (assertFailure . show) pure (Reconcile.plannedNodeOperation execution provider observed "provider:create")
                        bound <- Reconcile.withStepExecutionOperationEffect execution descriptor $ \active ->
                            pure $
                                join $
                                    Reconcile.withPreparedZeroDependencyOperation descriptor active $ \operation preconditions -> do
                                        settled <- Reconcile.completeReconcile observed operation preconditions (Reconcile.BackendCreated 1)
                                        Reconcile.withReconcileResult
                                            settled
                                            (\managed receipt _ -> Right (Reconcile.carryManagedResourceSettlement execution managed receipt "fixture-provider-v1"))
                                            (\_ _ -> error "the fixture provider became foreign")
                        either (assertFailure . show) (>>= either (assertFailure . show) pure) bound
    resolved
    pure StepChanged

{- | Acquire the registry record through the registry's own prepared acquisition,
over the cluster handle the cluster node carried. The cluster probe is a fixture
answer; the settlement and its record are the production ones.
-}
acquireFixtureRegistry :: FilePath -> StepExecution scope planId -> IO StepObservation
acquireFixtureRegistry root execution = do
    generation <- read <$> readFile' (root </> "registry-generation")
    gate <- stepExecutionPreparedGate execution >>= maybe (assertFailure "the registry node has no gate") pure
    resolved <-
        either (assertFailure . show) pure $
            Reconcile.withNodeResourceOfKind execution RegistryResourceKind "project:deploy-registry" $ \registry ->
                either (assertFailure . show) id $
                    Reconcile.withNodeResourceOfKind execution ClusterResourceKind "core:deploy-kind" $ \cluster -> do
                        carried <- Reconcile.withCarriedManagedResourceOfKind execution cluster $ \handle -> do
                            let probe = Dependency.dependencyProbeWithKind ProbeKernel.ClusterApiKind (pure (Right generation))
                            prepared <- Reconcile.withPreparedRegistryDeployment execution registry cluster handle probe Nothing "registry:apply" gate $ \observed operation preconditions -> do
                                settled <- either (assertFailure . show) pure (Reconcile.completeReconcile observed operation preconditions (Reconcile.BackendCreated generation))
                                Reconcile.withReconcileResult
                                    settled
                                    (\managed receipt _ -> Reconcile.carryManagedResourceSettlement execution managed receipt "registry-deployment-v1" >>= either (assertFailure . show) pure)
                                    (\_ _ -> assertFailure "the fixture registry became foreign")
                            either (assertFailure . show) id prepared
                        either (assertFailure . show) id carried
    resolved
    pure StepChanged

-- | Fixtures whose docker and kind tools answer from one native fake cluster.
nativeClusterFixture :: FilePath -> Bool
nativeClusterFixture root = any (`isInfixOf` root) ["recursive-native-recovery", "native-reverse"]

fixtureToolEnvironment :: FilePath -> [(String, String)] -> IO [(String, String)]
fixtureToolEnvironment fixtureTools overrides = do
    inherited <- getEnvironment
    let inheritedPath = maybe "" id (lookup "PATH" [(map toUpper name, value) | (name, value) <- inherited])
        selected = ("PATH", fixtureTools <> [searchPathSeparator] <> inheritedPath) : overrides
        names = map (map toUpper . fst) selected
    pure (selected <> filter ((`notElem` names) . map toUpper . fst) inherited)

prepareRecursiveFixtureTools :: FilePath -> IO FilePath
prepareRecursiveFixtureTools root = do
    let tools = root </> "fixture-tools"
        suffix = if os == "mingw32" then ".exe" else ""
    createDirectoryIfMissing True tools
    executable <- getExecutablePath
    mapM_
        ( \tool -> do
            let path = tools </> (tool <> suffix)
            present <- doesFileExist path
            if present then pure () else copyFile executable path
        )
        (["incus", "docker"] <> ["kind" | nativeClusterFixture root] <> ["kubectl" | registryFixture root])
    pure tools

{- | A native client proxy keeps the installed binary's identity and inherited
protocol pipes intact. It exercises transport, not a live provider substrate.
-}
runLifecycleFixtureClient :: IO ()
runLifecycleFixtureClient = do
    executable <- getEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_EXE"
    root <- getEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_ROOT"
    tool <- takeFileName <$> getExecutablePath
    arguments <- getArgs
    let nativeRecovery = "recursive-native-recovery" `isInfixOf` root
        nativeCluster = nativeClusterFixture root
    liveDocker <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_REAL_DOCKER"
    replayOpen <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_REPLAY_OPEN"
    reverseRefusal <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_REVERSE_REFUSAL"
    pauseAdopted <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_PAUSE_ADOPTED"
    crashAfterSettle <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_CRASH_AFTER_SETTLE"
    registryCase <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_REGISTRY_CASE"
    -- The root observes the declared object by its identity; only removals are recorded.
    when (tool == "kubectl") $ do
        if "get" `elem` arguments
            then do
                appendFile (root </> "kubectl-observations") (unwords arguments <> "\n")
                putStr "fixture-registry-uid 1"
            else appendFile (root </> "kubectl-calls") (unwords arguments <> "\n")
        exitSuccess
    when (tool == "docker" && registryCase == Just "1") $ do
        forwarded <- lookupEnv registryAuthEnvVar
        writeFile (root </> "registry-docker-environment") (show forwarded <> "\n")
    if tool == "docker" && liveDocker == Just "1" && "--hostbootstrap-lifecycle-child" `notElem` arguments
        then rawSystem "/usr/bin/docker" arguments >>= exitWith
        else do
            appendFile (root </> "crossings") (show (tool, arguments) <> "\n")
            case (tool, replayOpen) of
                ("docker", _) | crashAfterSettle == Just "1" -> crashAfterSettleProxy root executable >>= exitWith
                ("incus", Just mode) | mode `elem` ["1", "nonce", "path", "foreign", "domain", "unsolicited", "descent-domain"] -> replayOpeningProxy root executable mode >>= exitWith
                ("incus", _) | Just mode <- reverseRefusal, mode `elem` ["config", "activation"] -> reverseRefusalProxy root executable mode >>= exitWith
                ("incus", _) | "docker" `elem` arguments, Just readyPath <- pauseAdopted -> adoptedInterruptionProxy root executable readyPath >>= exitWith
                _ | "--hostbootstrap-frame-child" `elem` arguments ->
                    rawSystem executable ["--hostbootstrap-recursive-frame-child"] >>= exitWith
                _ | "--hostbootstrap-lifecycle-child" `elem` arguments ->
                    rawSystem executable
                        (["--hostbootstrap-recursive-lifecycle-child"] <> [registryHandoffArgument | registryHandoffArgument `elem` arguments])
                        >>= exitWith
                ("incus", _) | nativeRecovery ->
                    FakeProvider.runFakeProviderClient FakeProvider.aliasGuest (root </> "native-provider") arguments
                _ | nativeCluster -> FakeCluster.runFakeClusterClient (root </> "native-cluster") arguments
                _ -> rawSystem executable ["--hostbootstrap-recursive-lifecycle-child"] >>= exitWith


-- Relay the actual container protocol until the first settlement response, then
-- ask the fixture child to exit from its own signal handler with status 9.
crashAfterSettleProxy :: FilePath -> FilePath -> IO ExitCode
#if defined(mingw32_HOST_OS)
crashAfterSettleProxy _ _ = ioError (userError "POSIX child crash is unavailable on Windows")
#else
crashAfterSettleProxy _ executable = do
    inherited <- getEnvironment
    withCreateProcess (proc executable ["--hostbootstrap-recursive-lifecycle-child"])
        {env = Just (("HOSTBOOTSTRAP_RECURSIVE_CRASH_CHILD", "1") : inherited), std_in = CreatePipe, std_out = CreatePipe} $
        \maybeInput maybeOutput _ child -> do
            childInput <- maybe (assertFailure "crash child stdin is absent") pure maybeInput
            childOutput <- maybe (assertFailure "crash child stdout is absent") pure maybeOutput
            parent <- Protocol.handoffChannel stdin stdout
            nested <- Protocol.handoffChannel childOutput childInput
            pending <- newIORef Nothing
            let send channel message = Protocol.channelSend channel message >>= either (assertFailure . show) pure
                upward = do
                    received <- Protocol.channelReceive nested
                    case received of
                        Left _ -> pure ()
                        Right message -> do
                            when (Protocol.protocolMessageTag message == Protocol.RootedLifecycleRequestTag
                                && any (ByteStringChar8.isInfixOf "settle-node") (Protocol.protocolMessageFields message)) $
                                writeIORef pending (Just (Protocol.protocolMessageRequestId message))
                            send parent message
                            upward
                downward = do
                    received <- Protocol.channelReceive parent
                    case received of
                        Left _ -> pure ()
                        Right message -> do
                            send nested message
                            expected <- readIORef pending
                            if expected == Just (Protocol.protocolMessageRequestId message)
                                && Protocol.protocolMessageTag message == Protocol.RootedLifecycleResponseTag
                                then do
                                    threadDelay 50000
                                    identity <- getPid child >>= maybe (assertFailure "crash child exited before settlement") pure
                                    signalProcess sigUSR1 identity
                                else downward
            upThread <- forkIO upward
            downThread <- forkIO downward
            status <- waitForProcess child
            killThread upThread
            killThread downThread
            pure status
#endif

-- Inject one protocol request over the actual reverse child's handoff pipes.
reverseRefusalProxy :: FilePath -> FilePath -> String -> IO ExitCode
reverseRefusalProxy root executable mode =
    withCreateProcess (proc executable ["--hostbootstrap-recursive-lifecycle-child"]){std_in = CreatePipe, std_out = CreatePipe} $
        \maybeInput maybeOutput _ child -> do
            childInput <- maybe (assertFailure "reverse child stdin is absent") pure maybeInput
            childOutput <- maybe (assertFailure "reverse child stdout is absent") pure maybeOutput
            parent <- Protocol.handoffChannel stdin stdout
            nested <- Protocol.handoffChannel childOutput childInput
            before <- newEmptyMVar
            awaiting <- newIORef False
            finished <- newEmptyMVar
            downFinished <- newEmptyMVar
            let send channel message = Protocol.channelSend channel message >>= either (assertFailure . show) pure
                upward = do
                    received <- Protocol.channelReceive nested
                    case received of
                        Left _ -> pure ()
                        Right message -> do
                            if Protocol.protocolMessageTag message /= Protocol.RootedLifecycleRequestTag
                                then send parent message >> upward
                                else do
                                    envelope <- case Protocol.protocolMessageFields message of
                                        [value] -> pure value
                                        _ -> assertFailure "rooted request has no unique envelope"
                                    (domain, afterDomain) <- expectRight (takeHandoffFrame envelope)
                                    (path, _) <- expectRight (takeHandoffFrame afterDomain)
                                    (childFrame, _) <- expectRight (takeHandoffFrame path)
                                    payload <- if mode == "activation"
                                        then do
                                            manifest <- expectRight $ Activation.activationManifest $
                                                Activation.ActivationManifestInput
                                                    { Activation.manifestInputScope = "Production"
                                                    , Activation.manifestInputPlanDigest = "reverse-plan"
                                                    , Activation.manifestInputSpecDigest = "reverse-spec"
                                                    , Activation.manifestInputBinaryDigest = "reverse-binary"
                                                    , Activation.manifestInputFrame = "reverse-frame"
                                                    , Activation.manifestInputRevision = "reverse-revision"
                                                    , Activation.manifestInputConfigDigest = "reverse-config"
                                                    , Activation.manifestInputSecretDigest = Activation.activationSecretDigestFromBytes "reverse-secret"
                                                    , Activation.manifestInputService = "reverse-service"
                                                    , Activation.manifestInputRolePlanDigest = "reverse-role"
                                                    , Activation.manifestInputPermittedEffects = ["reverse-effect"]
                                                    , Activation.manifestInputSecretChannel = "reverse-secret-channel"
                                                    }
                                            pure (Activation.renderActivationManifest manifest)
                                        else pure $ Handoff.renderHandoffBindingInput Handoff.HandoffBindingInput
                                            { Handoff.requestedSpecDigest = "reverse-spec"
                                            , Handoff.requestedPayloadKind = Handoff.NarrowedProjectConfig
                                            , Handoff.requestedPlanRevision = "reverse-plan"
                                            , Handoff.requestedParentLineage = []
                                            , Handoff.requestedParentFrame = TextEncoding.decodeUtf8 childFrame
                                            , Handoff.requestedChildFrame = "reverse-grandchild"
                                            , Handoff.requestedChildConfigDigest = Handoff.childConfigDigest "reverse-config"
                                            , Handoff.requestedPhase = "execute"
                                            }
                                    original <- fixtureAuthorityImage root executable
                                    writeFile (root </> "reverse-relay-token-keys") (show (reverseRelayTokenKeys original))
                                    writeFile (root </> "reverse-relay-injected") (mode <> "\n")
                                    putMVar before original
                                    writeIORef awaiting True
                                    injected <- expectRight $ Protocol.protocolMessage
                                        (if mode == "activation" then Protocol.ActivationSignRequestTag else Protocol.OfferRequestTag)
                                        (Protocol.protocolMessageRequestId message)
                                        [frameWire domain <> frameWire path <> frameWire payload]
                                    send parent injected
                downward = do
                    received <- Protocol.channelReceive parent
                    case received of
                        Left _ -> pure ()
                        Right message -> do
                            injected <- readIORef awaiting
                            if injected then do
                                Protocol.protocolMessageTag message @?= Protocol.RefusedTag
                                let detail = if mode == "activation"
                                        then "the reverse coordinator carries no activation signer"
                                        else "the reverse coordinator admits no config edge"
                                Protocol.protocolMessageFields message @?= ["edge-not-planned", "handoff relay: the plan names no such edge: " <> detail]
                                original <- readMVar before
                                fixtureAuthorityImage root executable >>= (@?= original)
                                writeFile (root </> "reverse-relay-refusal") (mode <> "\n")
                                send nested message
                            else send nested message >> downward
            upThread <- forkFinally upward (putMVar finished)
            downThread <- forkFinally downward (putMVar downFinished)
            status <- waitForProcess child
            completed <- timeout (5 * 1000000) (takeMVar finished)
            downResult <- timeout (5 * 1000000) (takeMVar downFinished)
            killThread upThread
            killThread downThread
            case downResult of
                Just (Right ()) -> pure ()
                Just (Left failure) -> Exception.throwIO failure
                Nothing -> assertFailure "the reverse refusal response did not finish"
            case completed of
                Just (Right ()) -> pure status
                Just (Left failure) -> Exception.throwIO failure
                Nothing -> assertFailure "the reverse refusal proxy did not finish"

reverseRelayTokenKeys :: [(Text.Text, value)] -> [Text.Text]
reverseRelayTokenKeys = map fst . filter (Text.isPrefixOf "handoff-token." . fst)

-- Hold the child's acknowledgement after root adoption until the root process dies.
adoptedInterruptionProxy :: FilePath -> FilePath -> FilePath -> IO ExitCode
adoptedInterruptionProxy root executable readyPath =
    withCreateProcess (proc executable ["--hostbootstrap-recursive-lifecycle-child"]){std_in = CreatePipe, std_out = CreatePipe} $
        \maybeInput maybeOutput _ child -> do
            childInput <- maybe (assertFailure "adoption child stdin is absent") pure maybeInput
            childOutput <- maybe (assertFailure "adoption child stdout is absent") pure maybeOutput
            parent <- Protocol.handoffChannel stdin stdout
            nested <- Protocol.handoffChannel childOutput childInput
            let send channel message = Protocol.channelSend channel message >>= either (assertFailure . show) pure
                upward = do
                    received <- Protocol.channelReceive nested
                    case received of
                        Left _ -> pure ()
                        Right message -> send parent message >> upward
                downward = do
                    received <- Protocol.channelReceive parent
                    case received of
                        Left _ -> terminateProcess child
                        Right message
                            | Protocol.protocolMessageTag message == Protocol.AcknowledgedTag -> do
                                attempts <- lines <$> readFile' (root </> "reverse-attempts")
                                attempts @?= ["container"]
                                image <- fixtureAuthorityImage root executable
                                assertBool "the container parent row is durably Adopted before interruption"
                                    (any (\(key, row) -> "lifecycle-parent." `Text.isPrefixOf` key
                                        && maybe False (\(_, bytes) -> frameWire "adopted" `ByteStringChar8.isInfixOf` bytes
                                            && "vm-project-container-2" `ByteStringChar8.isInfixOf` bytes) row) image)
                                writeFile (readyPath <> ".sessions") (show (filter (Text.isPrefixOf "session." . fst) image))
                                let pendingPath = readyPath <> ".pending"
                                writeFile pendingPath "container-adopted"
                                renameFile pendingPath readyPath
                                _ <- Protocol.channelReceive parent
                                terminateProcess child
                            | otherwise -> send nested message >> downward
            upThread <- forkIO upward
            downThread <- forkIO downward
            status <- waitForProcess child
            killThread upThread
            killThread downThread
            pure status

-- The fixture proxy duplicates the exact opening after the first prepared
-- response, then forwards the child's pending settle request unchanged.
replayOpeningProxy :: FilePath -> FilePath -> String -> IO ExitCode
replayOpeningProxy root executable mode =
    withCreateProcess (proc executable ["--hostbootstrap-recursive-lifecycle-child"]){std_in = CreatePipe, std_out = CreatePipe} $
        \maybeInput maybeOutput _ child -> do
            childInput <- maybe (assertFailure "replay child stdin is absent") pure maybeInput
            childOutput <- maybe (assertFailure "replay child stdout is absent") pure maybeOutput
            parent <- Protocol.handoffChannel stdin stdout
            nested <- Protocol.handoffChannel childOutput childInput
            opening <- newIORef Nothing
            count <- newIORef (0 :: Int)
            awaitingReplay <- newIORef False
            firstResponse <- newEmptyMVar
            replayResponse <- newEmptyMVar
            finished <- newEmptyMVar
            let send channel message = Protocol.channelSend channel message >>= either (assertFailure . show) pure
                upward = do
                    received <- Protocol.channelReceive nested
                    case received of
                        Left _ -> pure ()
                        Right message -> do
                            if Protocol.protocolMessageTag message /= Protocol.RootedLifecycleRequestTag
                                then send parent message
                                else do
                                    ordinal <- readIORef count
                                    writeIORef count (ordinal + 1)
                                    when (ordinal == 0) (writeIORef opening (Just message))
                                    let trigger = if mode == "descent-domain"
                                            then any (ByteStringChar8.isInfixOf "descend-result") (Protocol.protocolMessageFields message)
                                            else ordinal == 2
                                    when trigger $ do
                                        original <- readIORef opening >>= maybe (assertFailure "opening request was not recorded") pure
                                        expected <- readMVar firstResponse
                                        when (mode /= "1") ignoreReplayTermination
                                        before <- if mode == "1" then pure [] else fixtureAuthorityImage root executable
                                        writeIORef awaitingReplay True
                                        attempted <- case mode of
                                            "1" -> pure original
                                            "nonce" -> mutateOpening mode original
                                            "path" -> mutateOpening mode original
                                            _ -> mutateObservation mode message
                                        send parent attempted
                                        replay <- takeMVar replayResponse
                                        if mode == "1" then replay @?= expected else do
                                            if mode `elem` ["unsolicited", "descent-domain"]
                                                then do
                                                    Protocol.protocolMessageTag replay @?= Protocol.RootedLifecycleResponseTag
                                                    let detail = if mode == "unsolicited" then "the frame has no outstanding descent"
                                                            else "the forward descent observation domain is invalid"
                                                    assertBool "the signed refusal names the descent error"
                                                        (any (ByteStringChar8.isInfixOf detail) (Protocol.protocolMessageFields replay))
                                                else do
                                                    Protocol.protocolMessageTag replay @?= Protocol.RefusedTag
                                                    let expectedFields = case mode of
                                                            "nonce" -> ["rooted-refused", "rooted frame session: session: the the rooted frame session row conflicts record is unreadable"]
                                                            "path" -> ["rooted-path", "no admitted frame session names this requester path"]
                                                            "foreign" -> ["rooted-settle", "the observation names another node"]
                                                            _ -> ["rooted-settle", "has another node observation domain"]
                                                    Protocol.protocolMessageFields replay @?= expectedFields
                                            fixtureAuthorityImage root executable >>= (@?= before)
                                        writeIORef awaitingReplay False
                                        writeFile (root </> "opening-replay") (mode <> "\n")
                                        when (mode /= "1") (send nested replay)
                                    when (not trigger || mode == "1") (send parent message)
                            upward
                downward = do
                    received <- Protocol.channelReceive parent
                    case received of
                        Left _ -> pure ()
                        Right message -> do
                            replaying <- readIORef awaitingReplay
                            if replaying && Protocol.protocolMessageTag message `elem` [Protocol.RootedLifecycleResponseTag, Protocol.RefusedTag]
                                then putMVar replayResponse message
                                else do
                                    when (Protocol.protocolMessageTag message == Protocol.RootedLifecycleResponseTag) $ do
                                        _ <- tryPutMVar firstResponse message
                                        pure ()
                                    send nested message
                            downward
            upThread <- forkFinally upward (putMVar finished)
            downThread <- forkIO downward
            status <- waitForProcess child
            completed <- timeout (5 * 1000000) (takeMVar finished)
            killThread upThread
            killThread downThread
            case completed of
                Just (Right ()) -> pure status
                Just (Left failure) -> Exception.throwIO failure
                Nothing -> assertFailure "the replay child protocol did not finish"

mutateOpening :: String -> Protocol.ProtocolMessage -> IO Protocol.ProtocolMessage
mutateOpening mode original = case Protocol.protocolMessageFields original of
    [envelope] -> do
        (domain, afterDomain) <- expectRight (takeHandoffFrame envelope)
        (path, afterPath) <- expectRight (takeHandoffFrame afterDomain)
        (request, trailing) <- expectRight (takeHandoffFrame afterPath)
        trailing @?= ByteStringChar8.empty
        changed <- if mode == "nonce"
            then RootedWire.renderRootedLifecycleRequestKernel <$> expectRight (RootedWire.rootedOpenFrameRequestKernel (ByteStringChar8.replicate 32 'N'))
            else pure request
        let changedPath = if mode == "path" then path <> frameWire "foreign" else path
            payload = frameWire domain <> frameWire changedPath <> frameWire changed
        expectRight (Protocol.protocolMessage (Protocol.protocolMessageTag original) (Protocol.protocolMessageRequestId original) [payload])
    _ -> assertFailure "the opening request does not contain one envelope"

mutateObservation :: String -> Protocol.ProtocolMessage -> IO Protocol.ProtocolMessage
mutateObservation mode original = case Protocol.protocolMessageFields original of
    [envelope] -> do
        (domain, afterDomain) <- expectRight (takeHandoffFrame envelope)
        (pathWire, afterPath) <- expectRight (takeHandoffFrame afterDomain)
        (requestWire, trailing) <- expectRight (takeHandoffFrame afterPath)
        trailing @?= ByteStringChar8.empty
        request <- expectRight (RootedWire.rootedLifecycleRequestFromWireKernel requestWire)
        changed <- expectRight $ RootedWire.withRootedLifecycleRequestKernel request
            (const (Left "expected a settle request"))
            (\_ _ _ _ _ _ -> Left "expected a settle request")
            (\path session stage ordinal nonce predecessor body -> do
                replacement <- case mode of
                    "foreign" -> do
                        RootedWire.RootedNodeObservation _ succeeded detail projections <- RootedWire.readRootedNodeObservationKernel body
                        RootedWire.renderRootedNodeObservationKernel (RootedWire.RootedNodeObservation "project:foreign" succeeded detail projections)
                    _ -> Right (frameWire "hostbootstrap/forward-descent-result/v1" <> frameWire "succeeded")
                if mode == "unsolicited"
                    then (Fixture.checkedRootedBodyRequest RootedWire.rootedDescendResultRequestKernel) path session stage ordinal nonce predecessor replacement
                    else (Fixture.checkedRootedBodyRequest RootedWire.rootedSettleNodeRequestKernel) path session stage ordinal nonce predecessor replacement)
            (\path session stage ordinal nonce predecessor _ ->
                if mode == "descent-domain"
                    then do
                        wrong <- RootedWire.renderRootedNodeObservationKernel (RootedWire.RootedNodeObservation "project:foreign" True "unchanged" [])
                        (Fixture.checkedRootedBodyRequest RootedWire.rootedDescendResultRequestKernel) path session stage ordinal nonce predecessor wrong
                    else Left "expected a settle request")
            (\_ _ _ _ _ _ -> Left "expected a settle request")
            (\_ _ _ _ _ _ -> Left "expected a settle request")
        let payload = frameWire domain <> frameWire pathWire <> frameWire (RootedWire.renderRootedLifecycleRequestKernel changed)
        expectRight (Protocol.protocolMessage (Protocol.protocolMessageTag original) (Protocol.protocolMessageRequestId original) [payload])
    _ -> assertFailure "the settle request does not contain one envelope"

ignoreReplayTermination :: IO ()
#if defined(mingw32_HOST_OS)
ignoreReplayTermination = pure ()
#else
ignoreReplayTermination = do
    _ <- installHandler sigTERM Ignore Nothing
    pure ()
#endif

-- A lifecycle durable row contains seven framed fields; the sixth is the exact report.
durableLifecycleReport :: ByteStringChar8.ByteString -> Maybe ByteStringChar8.ByteString
durableLifecycleReport raw = do
    (fields, trailing) <- takeFrames 7 raw
    case (fields, ByteStringChar8.null trailing) of
        (["hostbootstrap/lifecycle-durable", _, _, _, _, report, _], True) -> Just report
        _ -> Nothing
  where
    takeFrames :: Int -> ByteStringChar8.ByteString -> Maybe ([ByteStringChar8.ByteString], ByteStringChar8.ByteString)
    takeFrames 0 bytes = Just ([], bytes)
    takeFrames count bytes = do
        (field, rest) <- either (const Nothing) Just (takeHandoffFrame bytes)
        (fields, trailing) <- takeFrames (count - 1) rest
        pure (field : fields, trailing)

lifecycleReportTag :: ByteStringChar8.ByteString -> Maybe Text.Text
lifecycleReportTag report = either (const Nothing) id $
    Handoff.eliminateLifecycleReport report forwardCompleted none forwardFailed reverseCompleted none none
  where
    none _ _ _ _ _ = Nothing
    forwardCompleted _ _ _ _ _ = Just "forward-completed"
    forwardFailed _ _ _ _ _ = Just "forward-failed"
    reverseCompleted _ _ _ _ _ = Just "reverse-completed"

settlementFields :: ByteStringChar8.ByteString -> IO [ByteStringChar8.ByteString]
settlementFields input
    | ByteStringChar8.null input = pure []
    | otherwise = do
        (field, trailing) <- expectRight (takeHandoffFrame input)
        (field :) <$> settlementFields trailing

isRootedCatalog :: ByteStringChar8.ByteString -> Bool
isRootedCatalog raw = fmap fst (takeHandoffFrame raw) == Right "hostbootstrap/rooted-plan-catalog"

verifyRetainedChildSnapshots ::
    Text.Text -> ProtectedStore -> [(Text.Text, ProtectedRecord)] -> ByteStringChar8.ByteString -> IO ()
verifyRetainedChildSnapshots project store rows manifest = do
    (_, rest) <- expectRight (takeHandoffFrame manifest)
    (_, profileField) <- catalogText (ByteStringChar8.drop 8 rest)
    (profile, generationField) <- catalogText profileField
    let (epoch, metadata) = ByteStringChar8.splitAt 8 generationField
        generation = ByteStringChar8.foldl' (\value byte -> value * 256 + fromIntegral (fromEnum byte)) 0 epoch
        storeName = protectedStoreIdentityText (protectedStoreIdentity store)
    (_, specField) <- catalogText metadata
    (spec, planField) <- catalogText specField
    (plan, rootField) <- catalogText planField
    (root, _) <- catalogText rootField
    let readCatalog identity = RootedPlan.recordedRootedChildSnapshotsKernel project profile generation identity spec plan root manifest
    admitted <- expectRight (readCatalog storeName)
    length admitted @?= 2
    case readCatalog "another protected store" of
        Left _ -> pure ()
        Right _ -> assertFailure "a catalog from another protected store was admitted"
    mapM_ check admitted
  where
    catalogText raw = do
        (field, trailing) <- expectRight (takeHandoffFrame raw)
        value <- expectRight (TextEncoding.decodeUtf8' field)
        pure (value, trailing)

    check child = case lookup (RootedPlan.recordedRootedChildSnapshotKeyKernel child) rows of
        Nothing -> assertFailure "the child has no retained snapshot"
        Just record -> do
            let raw = protectedRecordBytes record
                version = recordVersionWord (protectedRecordVersion record)
                verify = RootedPlan.verifyRecordedRootedChildSnapshotKernel child
            _ <- expectRight (verify version raw)
            case verify (version + 1) raw of
                Left reason -> reason @?= "rooted plan catalog: the recorded child snapshot is not at its initial version"
                Right _ -> assertFailure "a replacement child snapshot version was admitted"
            case verify version (raw <> "trailing") of
                Left _ -> pure ()
                Right _ -> assertFailure "changed child snapshot bytes were admitted"

fixtureAuthorityImage :: FilePath -> FilePath -> IO [(Text.Text, Maybe (String, ByteStringChar8.ByteString))]
fixtureAuthorityImage root executable = do
    let projectName = normalizeExecutableIdentity executable
    store <- expectRight =<< openProtectedStore (root </> ".hostbootstrap" </> "authority" </> Text.unpack projectName)
    expectRight =<< withProtectedEntry store (\entry -> do
        keys <- expectRight =<< listProtectedRecords entry
        rows <- mapM (\key -> do
            record <- expectRight =<< readProtectedRecord entry key
            pure (recordKeyText key, (\value -> (show (protectedRecordVersion value), protectedRecordBytes value)) <$> record)) keys
        pure (Right (sortOn fst rows)))

boundFixtureLeases :: [(Text.Text, Maybe (String, ByteStringChar8.ByteString))] -> [(Text.Text, [ByteStringChar8.ByteString])]
boundFixtureLeases rows =
    [ (key, coordinates)
    | (key, Just (_, bytes)) <- rows
    , "lease." `Text.isPrefixOf` key
    , "bound" : _ : coordinates <- [ByteStringChar8.split '\t' bytes]
    ]

-- | Read only the owned fixture's actual proxy observations. Each native
-- invocation records its complete vector before entering the child process.
readCrossingEvents :: FilePath -> IO [(FilePath, [String])]
readCrossingEvents root = do
    events <- Text.lines <$> TextIO.readFile (root </> "crossings")
    traverse
        ( \event ->
            maybe
                (assertFailure ("malformed fixture crossing event: " <> Text.unpack event))
                pure
                (readMaybe (Text.unpack event))
        )
        events

snapshotRearmFixtureSpec :: FilePath -> (Step -> Step) -> CLI.ProjectSpec Fixture.ProjectConfig Fixture.TestConfig
snapshotRearmFixtureSpec root declare =
    either (error . show) id $
        CLI.finalizeProjectSpec $
            CLI.addSteps (\_ _ -> [declare step]) $
                CLI.addForwardChildPlan Fixture.refusingForwardChildPlan $
                    CLI.projectSpec
                        passingSuite Fixture.fixtureCommonQuality (CLI.projectActionExtension (pure ()))
                        [] Fixture.testConfigCodec fixtureTestInit (fixtureAssemble root)
  where
    step =
        reversedBy (\_ _ -> pure TeardownReleased) $
            contextInitStep "re-arm fixture" (StepFrame "host-orchestrator-0" "Host") (const (pure StepChanged))

fixtureSpec :: FilePath -> Bool -> Bool -> CLI.ProjectSpec Fixture.ProjectConfig Fixture.TestConfig
fixtureSpec = fixtureSpecWith passingSuite

fixtureSpecWith :: TestSuite -> FilePath -> Bool -> Bool -> CLI.ProjectSpec Fixture.ProjectConfig Fixture.TestConfig
fixtureSpecWith suite fixtureRoot failContainer failCleanup =
    either (error . show) id $
        CLI.finalizeProjectSpec $
            CLI.addSteps (\_ config -> fixtureSteps fixtureRoot failContainer failCleanup config) $
                CLI.addForwardChildPlan (projectChild fixtureRoot failContainer failCleanup) $
                    CLI.projectSpec suite Fixture.fixtureCommonQuality (CLI.projectActionExtension (pure ())) [] Fixture.testConfigCodec fixtureTestInit (fixtureAssemble fixtureRoot)

projectChild :: FilePath -> Bool -> Bool -> Fixture.ProjectConfig scope -> CLI.ParentFrameId -> CLI.ChildFrameId -> LiftContext -> Either String (FilePath, Fixture.ProjectConfig scope, StepPlan)
projectChild fixtureRoot failContainer failCleanup parent _parent (CLI.ChildFrameId child) _route = do
    let siblings = "recursive-siblings" `isInfixOf` fixtureRoot
        kind = if siblings || child == "vm-orchestrator-1" then VMOrchestrator else VMProjectContainer
        descriptor = projectDescriptorRoot fixtureRoot <> if kind == VMOrchestrator then "/vm" else "/container"
    derived <- Fixture.deriveProjectConfigForKind kind parent (Text.pack descriptor)
    config <- if siblings then nameFixtureChild child derived else Right derived
    plan <- either (Left . show) Right (mkStepPlan (fixtureSteps fixtureRoot failContainer failCleanup config))
    pure (descriptor, config, plan)

nameFixtureChild :: Text.Text -> Fixture.ProjectConfig scope -> Either String (Fixture.ProjectConfig scope)
nameFixtureChild child config = case reverse (Context.topologyFrames (cfgContext config)) of
    frame : ancestors -> do
        let renamed = (cfgContext config)
                { Context.currentFrame = child
                , Context.topologyFrames = reverse ancestors <> [frame{Context.topologyFrameId = child}]
                }
        witnesses <- either (Left . show) Right (Context.contextRequiredWitnesses renamed)
        pure config{Fixture.context = renamed{Context.runtimeWitnesses = witnesses}}
    [] -> Left "the fixture did not derive a child frame"

assertRecordedChildOperations :: FilePath -> ByteStringChar8.ByteString -> [Text.Text] -> IO ()
assertRecordedChildOperations root phase suffixes = do
    executable <- fixtureExecutable root
    let projectName = normalizeExecutableIdentity executable
    store <- expectRight =<< openProtectedStore (root </> ".hostbootstrap" </> "authority" </> Text.unpack projectName)
    rows <- expectRight =<< withProtectedEntry store (\entry -> do
        keys <- expectRight =<< listProtectedRecords entry
        records <- mapM (\key -> do
            record <- expectRight =<< readProtectedRecord entry key
            pure (recordKeyText key, record)) keys
        pure (Right records))
    mapM_ (\suffix -> assertBool ("missing reverse operation evidence for " <> Text.unpack suffix)
        (any (\(key, record) -> "op." `Text.isPrefixOf` key && suffix `Text.isSuffixOf` key
            && maybe False (ByteStringChar8.isInfixOf phase . protectedRecordBytes) record) rows)) suffixes

seedChildResource :: FilePath -> Text.Text -> Text.Text -> IO (ProtectedStore, RecordKey, ByteStringChar8.ByteString)
seedChildResource root suffix operation = do
    executable <- fixtureExecutable root
    let projectName = normalizeExecutableIdentity executable
        frame = "vm-project-container-2"
    store <- expectRight =<< openProtectedStore (root </> ".hostbootstrap" </> "authority" </> Text.unpack projectName)
    keys <- expectRight =<< withProtectedEntry store listProtectedRecords
    let names = map recordKeyText keys
        operations = [key | key <- names, "op." `Text.isPrefixOf` key, suffix `Text.isSuffixOf` key]
        plans = [recordNameIdentity (Text.drop 8 key) | key <- names, "project." `Text.isPrefixOf` key]
        matches plan key = ("op." <> sha256Hex (TextEncoding.encodeUtf8 plan) <> ".") `Text.isPrefixOf` key
        selected = [plan | plan <- plans, any (matches plan) operations]
    plan <- case selected of
        [value] -> pure value
        _ -> assertFailure ("fixture did not find the operation's exact project plan: operations=" <> show operations <> ", plans=" <> show plans)
    keyText <- either (assertFailure . show) pure (Reconcile.resourceRecordKey plan frame operation)
    key <- expectRight (mkRecordKey keyText)
    let previous = ByteStringChar8.concat (map frameWire ["hostbootstrap/resource-record-bundle", "1", TextEncoding.encodeUtf8 plan, TextEncoding.encodeUtf8 frame, TextEncoding.encodeUtf8 operation, "1", TextEncoding.encodeUtf8 operation, "1", "active", "fixture", "owned"])
    _ <- expectRight =<< withProtectedEntry store (\entry -> compareAndSwapProtectedRecord entry key ExpectAbsent previous)
    pure (store, key, previous)

-- | A root frame whose one node records the provider it launches, as a VM chain's first node does.
rootProviderFixtureSteps :: [Step]
rootProviderFixtureSteps =
    [ declaresEffectPreflight Reconcile.pendingReconcileEffects $
        reversedBy (\_ _ -> pure TeardownReleased) $
            declaresProviderResource providerResourceAtCurrentFrame $
                deployVMStep "fixture provider" (StepFrame "host-orchestrator-0" "host-orchestrator-0") acquireFixtureProvider
    ]

fixtureSteps :: FilePath -> Bool -> Bool -> Fixture.ProjectConfig scope -> [Step]
fixtureSteps fixtureRoot failContainer failCleanup config
    | "recursive-native-recovery" `isInfixOf` fixtureRoot = recoveredFixtureSteps fixtureRoot
    | "recursive-root-provider" `isInfixOf` fixtureRoot = rootProviderFixtureSteps
    | "recursive-siblings" `isInfixOf` fixtureRoot = siblingFixtureSteps fixtureRoot
    | otherwise =
    [ reversible "root" $ rootActivation $ descendsVia (vmContext (inVM (IncusVM "fixture-vm" "fixture:image") emptyVMStack)) (node "root" "host-orchestrator-0" StepChanged)
    , reversible "vm" $ emptyContainer $ descendsVia (inContainer _container emptyVMStack) (node "vm" "vm-orchestrator-1" StepChanged)
    , reversible "vm-extra" $ effectPreflight $ node "vm-extra" "vm-orchestrator-1" StepChanged
    ] ++ [pendingNode | "recursive-effect-request" `isInfixOf` fixtureRoot]
      ++ [containerNode | not emptyContainerFrame] ++ [deployKindStep "fixture cluster" (StepFrame "vm-project-container-2" "vm-project-container-2") (\_ -> pure StepChanged) | "recursive-managed-kind" `isInfixOf` fixtureRoot]
      ++ [staleClusterNode | "recursive-managed-kind-stale" `isInfixOf` fixtureRoot]
      ++ [reversedBy (\_ _ -> pure TeardownReleased) (deployKindStep "fixture cluster" (StepFrame "vm-project-container-2" "vm-project-container-2") (\_ -> pure StepChanged)) | "recursive-managed" `isInfixOf` fixtureRoot, not ("recursive-managed-kind" `isInfixOf` fixtureRoot), not (registryFixture fixtureRoot)]
      ++ [registryClusterNode | registryFixture fixtureRoot]
      ++ [objectStoreNode | registryFixture fixtureRoot]
      ++ [registryNode | registryFixture fixtureRoot]
      ++ [declaresChartWorkloadResource (Fixture.chartWorkloadFixture "sha256:chart" "demo" "demo-system" "sha256:values" "registry.example/demo@sha256:image" "workload/demo" "sha256:workload" "service" "api" ["namespace:demo-system", "deployment:demo"]) (deployChartStep "fixture chart" (StepFrame "vm-project-container-2" "vm-project-container-2") (\_ -> pure StepChanged)) | "recursive-managed" `isInfixOf` fixtureRoot]
      ++ [directProviderNode | "registry-direct" `isInfixOf` fixtureRoot]
      ++ [reversible "root-failure" $ postHandoffStep "root-failure" "root-failure" (StepFrame "host-orchestrator-0" "host-orchestrator-0") (\_ -> pure (StepConflict "ready" "failed" "fixture root failure")) | "recursive-root-failure" `isInfixOf` fixtureRoot]
  where
    -- As the demo's chain does, only the root frame's plan carries the description.
    -- It runs after the handoff so that the fixture cluster, which seals no
    -- dependency snapshot, does not depend on it.
    describedAtRoot
        | currentFrame (cfgContext config) == "host-orchestrator-0" =
            declaresProviderProbe (DirectProviderProbe (hostPathAsPosixDescriptor fixtureRoot) "fixture:image")
        | otherwise = id
    directProviderNode =
        describedAtRoot $
            reversedBy (\_ _ -> pure TeardownReleased) $
                declaresProviderResource providerResourceAtCurrentFrame $
                    postHandoffStep "direct-provider" "fixture direct provider" (StepFrame "host-orchestrator-0" "host-orchestrator-0") (\_ -> pure StepChanged)
    -- The down fixture leaves the cluster to the core-managed reverse, as the demo does.
    registryClusterReverse
        | "registry-down" `isInfixOf` fixtureRoot = id
        | otherwise = reversedBy (\_ _ -> pure TeardownReleased)
    registryClusterNode =
        declaresEffectPreflight Reconcile.pendingReconcileEffects $
            registryClusterReverse $
                deployKindStep "fixture cluster" (StepFrame "vm-project-container-2" "vm-project-container-2") (acquireFixtureCluster fixtureRoot)
    -- An object store has no managed record; the root reads only the declared object.
    objectStoreNode =
        declaresClusterObjectProbe
            (ClusterObjectProbeDescription (hostPathAsPosixDescriptor (fixtureRegistryStateDirectory (Text.unpack (Context.project (cfgContext config))) fixtureRoot)) "demo" "default" "deployment" "object-store")
            $ reversedBy (\_ _ -> pure TeardownReleased)
            $ projectStep (either error id (projectStepId "deploy-object-store")) ProjectManagedReverse "object store" (StepFrame "vm-project-container-2" "vm-project-container-2") (\_ -> pure StepChanged)
    registryNode =
        declaresClusterObjectProbe
            (ClusterObjectProbeDescription (hostPathAsPosixDescriptor (fixtureRegistryStateDirectory (Text.unpack (Context.project (cfgContext config))) fixtureRoot)) "demo" "default" "deployment" "registry")
            $ declaresEffectPreflight Reconcile.pendingReconcileEffects
            $ projectStep (either error id (projectStepId "deploy-registry")) ProjectManagedReverse "registry" (StepFrame "vm-project-container-2" "vm-project-container-2") (acquireFixtureRegistry fixtureRoot)
    -- The empty-container variant admits the container frame with no step of its own.
    emptyContainerFrame = "recursive-empty-container" `isInfixOf` fixtureRoot
    emptyContainer
        | emptyContainerFrame = declaresEmptyChildFrame (StepFrame "vm-project-container-2" "vm-project-container-2")
        | otherwise = id
    effectPreflight
        | "recursive-effect-request" `isInfixOf` fixtureRoot =
            declaresEffectPreflight $ \_ keys ->
                Right [(key, "ReservationOutcomeUnknown", "fixture-vm-effect") | key <- NonEmpty.toList keys]
        | otherwise = id
    pendingNode =
        reversible "vm-pending" $
            declaresEffectPreflight Reconcile.pendingReconcileEffects $
                projectsOperation (Text.unpack pendingProjectionKey) $
                    node "vm-pending" "vm-orchestrator-1" StepChanged
    containerNode =
        let action = activationPlacement $ node "container" "vm-project-container-2" (if failContainer then StepConflict "ready" "failed" "fixture failure" else StepChanged)
         in observesRecoveryWith fixtureContainerObserver (if failContainer && not failCleanup then action else reversible "container" action)
    rootActivation = if "recursive-activation-duplicate" `isInfixOf` fixtureRoot && currentFrame (cfgContext config) == "host-orchestrator-0"
        then declaresServiceActivation (ActivationFrame "fixture-service-frame") (ServiceRole "fixture-service") ["service-port"]
        else id
    activationPlacement = if "recursive-activation" `isInfixOf` fixtureRoot && currentFrame (cfgContext config) == "vm-project-container-2"
        then declaresServiceActivation (ActivationFrame "fixture-service-frame") (ServiceRole "fixture-service") ["service-port"]
        else id
    reversible name = reversedBy $ \_ _ -> do
        appendFile (fixtureRoot </> "reverse-attempts") (name <> "\n")
        crashReverse <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_CRASH_REVERSE"
        if crashReverse == Just "1" && name == "container" then crashReverseFixture else pure ()
        crashRoot <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_CRASH_ROOT"
        if crashRoot == Just "1" && name == "root" then crashReverseFixture else pure ()
        throwReverse <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_THROW_REVERSE"
        if throwReverse == Just "1" && name == "container" then Exception.throwIO (LifecycleFailure "fixture reverse exception") else pure ()
        emptyRefusal <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_EMPTY_REFUSAL"
        largeDetail <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_LARGE_DETAIL"
        pure $
            if emptyRefusal == Just "1" && name == "container"
                then TeardownRefused ""
                else if largeDetail == Just "1" && name == "container"
                then TeardownFailed (replicate 3200000 '\x00e9')
                else if failCleanup && name == "container"
                then TeardownFailed "fixture cleanup failure"
                else TeardownReleased
    deliveryPayload =
        case Fixture.deriveProjectConfigForKind VMProjectContainer config (Text.pack (projectDescriptorRoot fixtureRoot <> "/container")) of
            Right child -> Fixture.renderProjectConfig child <> "\n"
            Left _ ->
                case Fixture.deriveProjectConfigForKind VMOrchestrator config (Text.pack (projectDescriptorRoot fixtureRoot <> "/vm"))
                    >>= \vmConfig -> Fixture.deriveProjectConfigForKind VMProjectContainer vmConfig (Text.pack (projectDescriptorRoot fixtureRoot <> "/container")) of
                    Right child -> Fixture.renderProjectConfig child <> "\n"
                    Left _ -> Fixture.renderProjectConfig config <> "\n"
    _container =
        ContainerLift
            "fixture:image"
            ProviderGuestContainer
            []
            []
            True
            (Just (ConfigDelivery "/workspace/container/project.dhall" deliveryPayload))

nativeDestroyTerminalInterruptionCase :: TestTree
nativeDestroyTerminalInterruptionCase =
    conditionalCase ["recovery-interruption", "destroy-terminal-write"]
        (os == "linux" && posixOwnershipSupported)
        "destroy redoes its terminal invocation after a kill before mode release"
        driveNativeDestroyInterruption
        (assertBool "the destroy publication interceptor requires the Linux POSIX row" (os /= "linux" || not posixOwnershipSupported))

driveNativeDestroyInterruption :: IO ()
#if !defined(linux_HOST_OS)
driveNativeDestroyInterruption = assertFailure "the terminal publication interceptor requires Linux"
#else
driveNativeDestroyInterruption =
    withFixtureEnvironment False $ \root _ -> do
        runPublicProcess root False "up" >>= (@?= ExitSuccess)
        executable <- fixtureExecutable root
        interceptor <- compileReleaseWriteInterceptor root
        environment <- recursiveFixtureEnvironment root False False
        let instrumented = [("LD_PRELOAD", interceptor), ("HOSTBOOTSTRAP_FIXTURE_RELEASE_WRITE", "destroy-terminal")]
                <> filter ((`notElem` ["LD_PRELOAD", "HOSTBOOTSTRAP_FIXTURE_RELEASE_WRITE"]) . fst) environment
        killed <- timeout 60000000 $
            readCreateProcessWithExitCode
                (proc executable ["--hostbootstrap-recursive-lifecycle-root", "destroy"]){env = Just instrumented} ""
        (result, output, diagnostic) <- maybe (assertFailure "the destroy invocation did not exit") pure killed
        assertEqual (output <> diagnostic) (ExitFailure (-9)) result
        image <- fixtureAuthorityImage root executable
        let retain prefix = [bytes | (key, Just (_, bytes)) <- image, prefix `Text.isPrefixOf` key]
            exactly label records = case records of
                [bytes] -> pure bytes
                _ -> assertFailure ("expected one exact " <> label <> " record")
        lease <- exactly "Production lease" (retain "lease.")
        mode <- exactly "Production mode" (retain "mode.")
        assertBool "the finalizer had not materialized the closed lease"
            ("closed\t" `ByteStringChar8.isPrefixOf` lease)
        assertBool "Production mode had already been released"
            ("production\t" `ByteStringChar8.isPrefixOf` mode)
        assertBool "the applying finalizer was absent"
            (any (ByteStringChar8.isInfixOf "finalize-production-project") (retain "transaction."))
        before <- lines <$> readFile' (root </> "reverse-attempts")
        runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
        lines <$> readFile' (root </> "reverse-attempts") >>= (@?= before)
        runPublicProcess root False "up" >>= (@?= ExitSuccess)
        runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
#endif

nativeHarnessClosingInterruptionCases :: [TestTree]
nativeHarnessClosingInterruptionCases =
    [ conditionalCase ["recovery-interruption", "harness-closing-writes"]
        (os == "linux" && posixOwnershipSupported)
        ("Harness Closing recovers after " <> show prefix <> " materialized targets")
        (driveNativeHarnessClosingInterruption prefix boundary)
        (assertBool "the Closing publication interceptor requires the Linux POSIX row" (os /= "linux" || not posixOwnershipSupported))
    | (prefix, boundary) <-
        [(0, "harness-closing-applying"), (1, "harness-closing-journal"), (2, "harness-closing-invocation")]
    ]

driveNativeHarnessClosingInterruption :: Int -> String -> IO ()
#if !defined(linux_HOST_OS)
driveNativeHarnessClosingInterruption _ _ = assertFailure "the Closing publication interceptor requires Linux"
#else
driveNativeHarnessClosingInterruption prefix boundary =
    withSystemTempDirectory "hb-harness-closing" $ \root -> do
        executable <- getExecutablePath
        interceptor <- compileReleaseWriteInterceptor root
        environment <- getEnvironment
        let overrides = [("LD_PRELOAD", interceptor), ("HOSTBOOTSTRAP_FIXTURE_RELEASE_WRITE", boundary)]
            instrumented = overrides <> filter ((`notElem` map fst overrides) . fst) environment
            ready = root </> "ready"
            probe = proc executable ["--hostbootstrap-recovery-interruption-probe", root, ready, "harness-terminal-close"]
        killed <- timeout 60000000 (readCreateProcessWithExitCode probe{env = Just instrumented} "")
        (status, output, diagnostic) <- maybe (assertFailure "the interrupted Harness producer did not exit") pure killed
        assertEqual (output <> diagnostic) (ExitFailure (-9)) status
        doesFileExist ready >>= (@?= False)
        before <- fixtureAuthorityImage root executable
        let matching keyPrefix image = [(key, bytes) | (key, Just (_, bytes)) <- image, keyPrefix `Text.isPrefixOf` key]
            closing = ByteStringChar8.isInfixOf "closing\t"
        (journalKey, journal) <- case matching "project." before of
            [row] -> pure row
            _ -> assertFailure "the Harness fixture must retain one exact project journal"
        closing journal @?= (prefix >= 1)
        length (filter (closing . snd) (matching "invocation." before)) @?= (if prefix == 2 then 1 else 0)
        assertBool "the Harness transaction is still applying"
            (any (ByteStringChar8.isInfixOf "begin-harness-close" . snd) (matching "transaction." before))
        let plan = recordNameIdentity (Text.drop (Text.length "project.") journalKey)
            project = Text.unpack (normalizeExecutableIdentity executable)
        store <- expectRight =<< openProtectedStore (root </> ".hostbootstrap" </> "authority" </> project)
        let reopen = expectRight =<< withProtectedEntry store (\entry -> do
                state <- expectRight =<< Session.readProjectJournalState entry plan
                case state of
                    Session.ClosingProject epoch -> do
                        refused <- Session.openProjectJournal entry plan
                        (() <$ refused) @?= Left (Session.SessionProjectClosing plan)
                        pure (Right epoch)
                    _ -> assertFailure ("expected the recovered Closing journal, got " <> show state))
        epoch <- reopen
        after <- fixtureAuthorityImage root executable
        map snd (matching "invocation." after) @?= ["closing\t" <> ByteStringChar8.pack (show epoch)]
        assertBool "the Harness coordinator is idle"
            (any (ByteStringChar8.isPrefixOf "transaction-v1\tidle\t" . snd) (matching "transaction." after))
        reopen >>= (@?= epoch)
        fixtureAuthorityImage root executable >>= (@?= after)
#endif

nativeReleaseInterruptionCases :: [TestTree]
nativeReleaseInterruptionCases =
    [ conditionalCase family onLinux title (driveNativeReleaseInterruption stage) unsupported
    | (stage, title) <-
        [ ("child-checkpoint", "a killed child release replays its checkpoint before the resource CAS")
        , ("child-cas", "a killed child release replays its resource CAS before journal acknowledgement")
        , ("root-checkpoint", "a killed root release replays its checkpoint before the resource CAS")
        , ("root-cas", "a killed root release replays its resource CAS before journal acknowledgement")
        ]
    ]
  where
    family = ["recovery-interruption", "recovered-release-writes"]
    onLinux = os == "linux" && posixOwnershipSupported
    unsupported = assertBool "the release interceptor requires the Linux POSIX row" (not onLinux)

nativeProductionMigrationResourcesCase :: TestTree
nativeProductionMigrationResourcesCase = conditionalCase
    ["recovery-interruption", "native Production migration resources"]
    (os == "linux" && posixOwnershipSupported)
    "Production migration freezes the complete physical resource set"
    (driveNativeProductionMigrationResources >> driveNativeProductionMigrationRootReverse)
    (assertBool "the migration interceptor requires the Linux POSIX row" (os /= "linux" || not posixOwnershipSupported))

nativeProductionRegistryMigrationCase :: TestTree
nativeProductionRegistryMigrationCase =
    conditionalCase
        ["recovery-interruption", "native Production registry migration"]
        linuxOwnership
        "Production migration retains and releases its hosted registry record"
        driveNativeProductionRegistryMigration
        (assertBool "the native migration fixture requires the Linux POSIX row" (not linuxOwnership))
  where
    linuxOwnership = os == "linux" && posixOwnershipSupported

driveNativeProductionRegistryMigration :: IO ()
driveNativeProductionRegistryMigration =
    withFixtureEnvironmentNamed "hostbootstrap-recursive-native-recovery-managed-registry-migration" False False $ \root _ -> do
        executable <- fixtureExecutable root
        let project = normalizeExecutableIdentity executable
            config = root </> Text.unpack project <.> "dhall"
            original = Fixture.defaultProjectConfig project (Text.pack root) HostOrchestrator
            candidate = original{Fixture.resources = Fixture.Resources 5 "8GiB" "20GiB"}
            provider = root </> "native-provider"
            cluster = root </> "native-cluster"
            registryRows = filter (\(_, bytes) -> frameWire "project:deploy-registry" `ByteStringChar8.isInfixOf` bytes)
        _ <- FakeProvider.newProviderFixture provider "backend" FakeProvider.ProviderAnswers
        _ <- FakeCluster.newClusterFixture cluster []
        runPublicProcess root False "seed-production-migration" >>= (@?= ExitSuccess)
        predecessor <- recoveredFixtureResources root executable
        length predecessor @?= 3
        case registryRows predecessor of
            [(_, bytes)] -> assertBool "the source registry record is owned" (frameWire "owned" `ByteStringChar8.isSuffixOf` bytes)
            _ -> assertFailure "the source revision must have exactly one registry record"

        writeProjectConfigFile Fixture.projectConfigCodec config candidate
        runPublicProcess root False "up" >>= (@?= ExitSuccess)
        migrated <- fixtureAuthorityImage root executable
        assertBool "the candidate records a Production migration" (any (("migration." `Text.isPrefixOf`) . fst) migrated)
        active <- recoveredFixtureResources root executable
        registryRows active @?= registryRows predecessor

        runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
        FakeProvider.recordedProviderMutations provider >>= (@?= ["launch", "stop", "delete"])
        FakeCluster.readNodes cluster >>= (@?= [])
        released <- recoveredFixtureResources root executable
        case registryRows released of
            [(_, bytes)] -> assertBool "the migrated Destroy releases the registry record" (frameWire "released" `ByteStringChar8.isSuffixOf` bytes)
            _ -> assertFailure "the released revision must have exactly one registry record"

nativeProductionProviderGroupCase :: TestTree
nativeProductionProviderGroupCase =
    conditionalCase
        ["recovery-interruption", "native Production provider group"]
        linuxOwnership
        "Production migration reverse settles the exact provider share and alias"
        driveNativeProductionProviderGroup
        (assertBool "the native migration fixture requires the Linux POSIX row" (not linuxOwnership))
  where
    linuxOwnership = os == "linux" && posixOwnershipSupported

driveNativeProductionProviderGroup :: IO ()
#if !defined(linux_HOST_OS)
driveNativeProductionProviderGroup = assertFailure "the Linux migration interceptor is unavailable"
#else
driveNativeProductionProviderGroup =
    forM_ [False, True] $ \foreignGeneration ->
        withFixtureEnvironmentNamed (fixtureName foreignGeneration) False False $ \root _ -> do
            executable <- fixtureExecutable root
            let project = normalizeExecutableIdentity executable
                config = root </> Text.unpack project <.> "dhall"
                original = Fixture.defaultProjectConfig project (Text.pack root) HostOrchestrator
                candidate = original{Fixture.resources = Fixture.Resources 5 "8GiB" "20GiB"}
                provider = root </> "native-provider"
            _ <- FakeProvider.newProviderFixture provider "backend" FakeProvider.ProviderAnswers
            runPublicProcess root False "seed-production-migration" >>= (@?= ExitSuccess)
            owned <- recoveredFixtureResources root executable
            length owned @?= 3
            writeProjectConfigFile Fixture.projectConfigCodec config candidate
            runPublicProcess root False "up" >>= (@?= ExitSuccess)
            if foreignGeneration
                then do
                    before <- fixtureAuthorityImage root executable
                    runPublicProcess root False "destroy" >>= (@?= ExitFailure 1)
                    fixtureAuthorityImage root executable >>= (@?= before)
                    FakeProvider.recordedProviderMutations provider >>= (@?= ["launch"])
                else do
                    runPublicProcess root False "down" >>= (@?= ExitSuccess)
                    recoveredFixtureResources root executable >>= (@?= owned)
                    FakeProvider.recordedProviderMutations provider >>= (@?= ["launch", "stop"])
                    interceptor <- compileReleaseWriteInterceptor root
                    environment <- recursiveFixtureEnvironment root False False
                    let instrumentation = [("LD_PRELOAD", interceptor), ("HOSTBOOTSTRAP_FIXTURE_RELEASE_WRITE", "root-checkpoint")]
                    (status, output, diagnostic) <- readCreateProcessWithExitCode
                        (proc executable ["--hostbootstrap-recursive-lifecycle-root", "destroy"]){env = Just (instrumentation <> filter ((`notElem` map fst instrumentation) . fst) environment)} ""
                    assertEqual (output <> diagnostic) (ExitFailure (-9)) status
                    FakeProvider.recordedProviderMutations provider >>= (@?= ["launch", "stop", "delete"])
                    runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
                    released <- recoveredFixtureResources root executable
                    length released @?= 3
                    assertBool "retry publishes the provider, share and alias tombstones" (all (ByteStringChar8.isSuffixOf (frameWire "released") . snd) released)
                    FakeProvider.recordedProviderMutations provider >>= (@?= ["launch", "stop", "delete"])
  where
    fixtureName foreignGeneration =
        "hostbootstrap-recursive-native-recovery-root-only-provider-companions"
            <> if foreignGeneration then "-foreign-generation" else ""
#endif

driveNativeProductionMigrationResources, driveNativeProductionMigrationRootReverse :: IO ()
#if !defined(linux_HOST_OS)
driveNativeProductionMigrationResources = assertFailure "the Linux migration interceptor is unavailable"
driveNativeProductionMigrationRootReverse = assertFailure "the Linux migration interceptor is unavailable"
#else
driveNativeProductionMigrationResources =
    forM_ [False, True] $ \unresolved ->
      withFixtureEnvironmentNamed "hostbootstrap-recursive-native-recovery" False False $ \root _ -> do
        executable <- fixtureExecutable root
        let project = normalizeExecutableIdentity executable
            config = root </> Text.unpack project <.> "dhall"
            original = Fixture.defaultProjectConfig project (Text.pack root) HostOrchestrator
            candidate = original{Fixture.resources = Fixture.Resources 5 "8GiB" "20GiB"}
        _ <- FakeProvider.newProviderFixture (root </> "native-provider") "backend" FakeProvider.ProviderAnswers
        _ <- FakeCluster.newClusterFixture (root </> "native-cluster") []
        runPublicProcess root False "seed-production-migration" >>= (@?= ExitSuccess)
        owned <- recoveredFixtureResources root executable
        length owned @?= 2
        coordinates <- mapM (\(_, bytes) -> do
            (_, versionField) <- expectRight (takeHandoffFrame bytes)
            (_, planField) <- expectRight (takeHandoffFrame versionField)
            (rawPlan, frameField) <- expectRight (takeHandoffFrame planField)
            plan <- expectRight (TextEncoding.decodeUtf8' rawPlan)
            (frame, _) <- expectRight (takeHandoffFrame frameField)
            pure (plan, frame)) owned
        case coordinates of
            [(first, _), (second, _)] -> assertBool "the two records must belong to independent physical plans" (first /= second)
            _ -> assertFailure "the fixture retained a different number of physical resources"
        writeProjectConfigFile Fixture.projectConfigCodec config candidate
        if unresolved
            then do
                child <- case [plan | (plan, "vm-orchestrator-1") <- coordinates] of
                    [physical] -> pure physical
                    _ -> assertFailure "the fixture did not retain one exact VM plan"
                leaveUnresolvedMigrationOperation root project child
                before <- fixtureAuthorityImage root executable
                runPublicProcess root False "up" >>= (@?= ExitFailure 1)
                fixtureAuthorityImage root executable >>= (@?= before)
            else do
                interceptor <- compileReleaseWriteInterceptor root
                environment <- recursiveFixtureEnvironment root False False
                let instrumentation = [("LD_PRELOAD", interceptor), ("HOSTBOOTSTRAP_FIXTURE_RELEASE_WRITE", "migration-frozen")]
                    instrumented = instrumentation <> filter ((`notElem` map fst instrumentation) . fst) environment
                (status, output, diagnostic) <- readCreateProcessWithExitCode
                    (proc executable ["--hostbootstrap-recursive-lifecycle-root", "up"]){env = Just instrumented} ""
                assertEqual (output <> diagnostic) (ExitFailure (-9)) status
                final <- fixtureAuthorityImage root executable
                assertBool "the migration did not retain its frozen lease" $
                    any (\(key, value) -> "lease." `Text.isPrefixOf` key && maybe False (("frozen\t" `ByteStringChar8.isPrefixOf`) . snd) value) final
        recoveredFixtureResources root executable >>= (@?= owned)

driveNativeProductionMigrationRootReverse =
    forM_
        [ (False, False, "root-stop-intent", Just "rearm-lease")
        , (False, True, "", Nothing)
        , (True, False, "root-checkpoint", Just "rearm-snapshot")
        , (True, True, "child-checkpoint", Just "rearm-archive")
        , (True, True, "child-intent", Nothing)
        ] $ \(committed, child, reverseBoundary, rearmBoundary) ->
      withFixtureEnvironmentNamed (if child then "hostbootstrap-recursive-native-recovery" else "hostbootstrap-recursive-native-recovery-root-only")
        False False $ \root _ -> do
        executable <- fixtureExecutable root
        let project = normalizeExecutableIdentity executable
            config = root </> Text.unpack project <.> "dhall"
            original = Fixture.defaultProjectConfig project (Text.pack root) HostOrchestrator
            candidate = original{Fixture.resources = Fixture.Resources 5 "8GiB" "20GiB"}
            provider = root </> "native-provider"
            cluster = root </> "native-cluster"
            releasedRow (key, bytes) = (key, ByteStringChar8.take (ByteStringChar8.length bytes - 13) bytes <> frameWire "released")
            stoppedRow row@(_, bytes)
                | frameWire "core:deploy-kind" `ByteStringChar8.isInfixOf` bytes = releasedRow row
                | otherwise = row
            interrupt boundary verb = do
                interceptor <- compileReleaseWriteInterceptor root
                environment <- recursiveFixtureEnvironment root False False
                let instrumentation = [("LD_PRELOAD", interceptor), ("HOSTBOOTSTRAP_FIXTURE_RELEASE_WRITE", boundary)]
                    instrumented = instrumentation <> filter ((`notElem` map fst instrumentation) . fst) environment
                (status, output, diagnostic) <- readCreateProcessWithExitCode
                    (proc executable ["--hostbootstrap-recursive-lifecycle-root", verb]){env = Just instrumented} ""
                assertEqual (output <> diagnostic) (ExitFailure (-9)) status
        _ <- FakeProvider.newProviderFixture provider "backend" FakeProvider.ProviderAnswers
        when child $ do
            _ <- FakeCluster.newClusterFixture cluster []
            pure ()
        runPublicProcess root False "seed-production-migration" >>= (@?= ExitSuccess)
        owned <- recoveredFixtureResources root executable
        length owned @?= if child then 2 else 1
        writeProjectConfigFile Fixture.projectConfigCodec config candidate
        interrupt (if committed then "migration-committed" else "migration-frozen") "up"
        removeFile config
        when (child && not committed) $ do
            store <- expectRight =<< openProtectedStore (root </> ".hostbootstrap" </> "authority" </> Text.unpack project)
            (archive, bytes) <- expectRight =<< withProtectedEntry store (\entry -> do
                keys <- expectRight =<< listProtectedRecords entry
                archive <- case filter (("catalog-recovery-snapshot." `Text.isPrefixOf`) . recordKeyText) keys of
                    [key] -> pure key
                    _ -> assertFailure "the migration fixture did not retain one exact child archive"
                observed <- expectRight =<< readProtectedRecord entry archive
                row <- maybe (assertFailure "the archive was empty") pure observed
                _ <- expectRight =<< compareAndDeleteProtectedRecord entry archive (ExpectVersion (protectedRecordVersion row))
                pure (Right (archive, protectedRecordBytes row)))
            before <- fixtureAuthorityImage root executable
            runPublicProcess root False "down" >>= (@?= ExitFailure 1)
            fixtureAuthorityImage root executable >>= (@?= before)
            FakeProvider.recordedProviderMutations provider >>= (@?= ["launch"])
            _ <- expectRight =<< withProtectedEntry store (\entry ->
                compareAndSwapProtectedRecord entry archive ExpectAbsent bytes)
            pure ()
        if committed
            then do
                interrupt reverseBoundary "destroy"
                when child $ FakeProvider.recordedProviderMutations provider >>= (@?= ["launch"])
            else do
                when (not child) $ do
                    interrupt reverseBoundary "down"
                    FakeProvider.recordedProviderMutations provider >>= (@?= ["launch"])
                runPublicProcess root False "down" >>= (@?= ExitSuccess)
                recoveredFixtureResources root executable >>= (@?= map stoppedRow owned)
                FakeProvider.recordedProviderMutations provider >>= (@?= ["launch", "stop"])
                stopped <- fixtureAuthorityImage root executable
                runPublicProcess root False "down" >>= (@?= ExitSuccess)
                fixtureAuthorityImage root executable >>= (@?= stopped)
        runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
        FakeProvider.recordedProviderMutations provider >>= (@?= ["launch", "stop", "delete"])
        released <- recoveredFixtureResources root executable
        released @?= map releasedRow owned
        when child $ do
            FakeCluster.readNodes cluster >>= (@?= [])
            events <- readCrossingEvents root
            let releases = [(tool, args) | (tool, args) <- events, take 2 args == ["container", "rm"] || (tool == "incus" && take 2 args == ["delete", "fixture-vm"])]
            case releases of
                [("docker", _), ("incus", _)] -> pure ()
                _ -> assertFailure ("the child release did not precede the provider delete: " <> show releases)
        terminal <- fixtureAuthorityImage root executable
        runPublicProcess root False "destroy" >>= (@?= ExitSuccess)
        fixtureAuthorityImage root executable >>= (@?= terminal)
        forM_ rearmBoundary $ \boundary -> do
            writeProjectConfigFile Fixture.projectConfigCodec config (if committed then candidate else original)
            interrupt boundary "up"
            FakeProvider.recordedProviderMutations provider >>= (@?= ["launch", "stop", "delete"])
            runPublicProcess root False "up" >>= (@?= ExitSuccess)

leaveUnresolvedMigrationOperation :: FilePath -> Text.Text -> Text.Text -> IO ()
leaveUnresolvedMigrationOperation root projectName plan = do
    store <- expectRight =<< openProtectedStore (root </> ".hostbootstrap" </> "authority" </> Text.unpack projectName)
    Fixture.withFixtureInstalledProject $ \project ->
        expectRight =<< withProtectedEntry store (\entry -> do
            admitted <- AuthorityKernel.withReifiedAllocatedBrokerEpochKernel entry project 1 $ \epoch -> do
                start <- expectRight =<< Session.openProjectJournal entry plan
                fence <- expectRight =<< Session.establishInitialFence entry start 1
                (session, opened) <- expectRight =<< Session.openOperationSession entry epoch plan "migration-child-unresolved" start
                let operation = "fixture-migration-child-operation"
                intent <- expectRight =<< Session.registerOperationIntent entry session operation Session.NoHistory opened
                expectRight =<< Session.withPreparedGate entry session epoch fence operation "EffectOutcomeUnknown" intent (\_ _ -> pure (Right ()))
                pure (Right ())
            expectRight admitted
            pure (Right ()))
#endif

driveNativeReleaseInterruption :: String -> IO ()
#if !defined(linux_HOST_OS)
driveNativeReleaseInterruption _ = assertFailure "the Linux release interceptor is unavailable"
#else
driveNativeReleaseInterruption stage =
    withFixtureEnvironmentNamed "hostbootstrap-recursive-native-recovery" False False $ \root _ -> do
        executable <- fixtureExecutable root
        let config = root </> Text.unpack (normalizeExecutableIdentity executable) <.> "dhall"
        removeFile config
        _ <- FakeProvider.newProviderFixture (root </> "native-provider") "backend" FakeProvider.ProviderAnswers
        _ <- FakeCluster.newClusterFixture (root </> "native-cluster") []
        runPublicProcess root False "abandon-harness" >>= (@?= ExitFailure 91)
        owned <- recoveredFixtureResources root executable
        length owned @?= 2
        removeFile config
        interceptor <- compileReleaseWriteInterceptor root
        environment <- recursiveFixtureEnvironment root False False
        let instrumented = [("LD_PRELOAD", interceptor), ("HOSTBOOTSTRAP_FIXTURE_RELEASE_WRITE", stage)]
                <> filter ((`notElem` ["LD_PRELOAD", "HOSTBOOTSTRAP_FIXTURE_RELEASE_WRITE"]) . fst) environment
        terminated <- timeout 60000000 $
            readCreateProcessWithExitCode
                (proc executable ["--hostbootstrap-recursive-lifecycle-root", "recover-harness"]){env = Just instrumented} ""
        (result, output, diagnostic) <- maybe (assertFailure "the interrupted recovery did not exit") pure terminated
        assertEqual (output <> diagnostic) (ExitFailure (-9)) result
        retained <- fixtureAuthorityImage root executable
        let sidecarPrefix = if take 4 stage == "root" then "recovered-root-release." else "rooted-node-settlement."
            operation = if take 4 stage == "root" then "core:deploy-vm" else "core:deploy-kind"
        assertBool "the exact release checkpoint was durable at interruption" $
            any (\(key, value) -> sidecarPrefix `Text.isPrefixOf` key &&
                maybe False (ByteStringChar8.isInfixOf operation . snd) value) retained
        runPublicProcess root False "recover-harness" >>= (@?= ExitSuccess)
        released <- recoveredFixtureResources root executable
        released @?= map (\(key, bytes) -> (key, ByteStringChar8.take (ByteStringChar8.length bytes - 13) bytes <> frameWire "released")) owned
        FakeProvider.recordedProviderMutations (root </> "native-provider") >>= (@?= ["launch", "stop", "delete"])
        mutations <- FakeCluster.recordedClusterMutations (root </> "native-cluster")
        length (filter (isInfixOf "delete-node") mutations) @?= 1
        doesFileExist config >>= (@?= False)

compileReleaseWriteInterceptor :: FilePath -> IO FilePath
compileReleaseWriteInterceptor root = do
    let source = root </> "release-write-interceptor.c"
        library = root </> "release-write-interceptor.so"
    writeFile source $ unlines
        [ "#define _GNU_SOURCE"
        , "#include <dlfcn.h>"
        , "#include <fcntl.h>"
        , "#include <signal.h>"
        , "#include <stdlib.h>"
        , "#include <string.h>"
        , "#include <unistd.h>"
        , "int rename(const char *source, const char *target) {"
        , "  static int (*publish)(const char *, const char *);"
        , "  if (!publish) publish = dlsym(RTLD_NEXT, \"rename\");"
        , "  const char *stage = getenv(\"HOSTBOOTSTRAP_FIXTURE_RELEASE_WRITE\");"
        , "  int crash = 0;"
        , "  if (stage && strstr(target, \"/.hostbootstrap/authority/\")) {"
        , "    int root = !strncmp(stage, \"root-\", 5);"
        , "    int checkpoint = strstr(stage, \"checkpoint\") != NULL;"
        , "    int intent = strstr(stage, \"intent\") != NULL;"
        , "    int terminal = !strcmp(stage, \"destroy-terminal\");"
        , "    int migration = !strcmp(stage, \"migration-frozen\");"
        , "    int commit = !strcmp(stage, \"migration-committed\");"
        , "    int rearm_lease = !strcmp(stage, \"rearm-lease\");"
        , "    int rearm_snapshot = !strcmp(stage, \"rearm-snapshot\");"
        , "    int rearm_archive = !strcmp(stage, \"rearm-archive\");"
        , "    int closing_applying = !strcmp(stage, \"harness-closing-applying\");"
        , "    int closing_journal = !strcmp(stage, \"harness-closing-journal\");"
        , "    int closing_invocation = !strcmp(stage, \"harness-closing-invocation\");"
        , "    const char *operation = root ? \"core:deploy-vm\" : \"core:deploy-kind\";"
        , "    const char *key = closing_applying ? \"/transaction.\" : closing_journal ? \"/project.\" : closing_invocation ? \"/invocation.\""
        , "        : intent ? \"/op.\" : terminal || migration || commit || rearm_lease ? \"/lease.\" : rearm_snapshot ? \"/snapshot.\" : rearm_archive ? \"/retired-production-source.\""
        , "        : checkpoint ? (root ? \"/recovered-root-release.\" : \"/rooted-node-settlement.\") : \"/resource.\";"
        , "    if (strstr(target, key)) {"
        , "      char bytes[16384];"
        , "      int fd = open(source, O_RDONLY);"
        , "      if (fd >= 0) {"
        , "        ssize_t size = read(fd, bytes, sizeof(bytes)); close(fd);"
        , "        crash = size > 0 && (closing_applying ? memmem(bytes, size, \"begin-harness-close\", 19) != NULL"
        , "            : closing_journal || closing_invocation ? memmem(bytes, size, \"closing\\t\", 8) != NULL"
        , "            : intent ? strstr(target, root ? \"deploy-vm\" : \"deploy-kind\") && memmem(bytes, size, \"IntentRecorded\", 14) : migration ? memmem(bytes, size, \"frozen\\t\", 7) != NULL : commit ? memmem(bytes, size, \"migrated\\t\", 9) != NULL : terminal ? memmem(bytes, size, \"closed\\t\", 7) != NULL"
        , "            : rearm_lease ? memmem(bytes, size, \"unbound\\t\", 8) != NULL : rearm_snapshot || rearm_archive ? memmem(bytes, size, \"HOSTBOOTSTRAP-SNAPSHOT\", 22) != NULL"
        , "            : memmem(bytes, size, operation, strlen(operation)) && memmem(bytes, size, \"released\", 8));"
        , "      }"
        , "    }"
        , "  }"
        , "  int result = publish(source, target);"
        , "  if (crash && result == 0) { kill(getpid(), SIGKILL); _exit(99); }"
        , "  return result;"
        , "}"
        ]
    compiler <- findExecutable "gcc" >>= maybe (assertFailure "the C compiler is unavailable") pure
    (status, _, diagnostic) <- readProcessWithExitCode compiler ["-shared", "-fPIC", "-O2", "-o", library, source, "-ldl"] ""
    assertEqual diagnostic ExitSuccess status
    pure library
#endif

recoveredFixtureSteps :: FilePath -> [Step]
recoveredFixtureSteps root
    | nativeProviderCompanionsFixture root =
        [ withNativeProviderReverse (declaresProviderProbe backend provider)
        , withNativeProviderReverse $
            projectsOperation (Text.unpack nativeProviderAliasOperation) $
                copySourceStep "fixture share" (StepFrame "host-orchestrator-0" "Host") $ \execution -> do
                    gate <- stepExecutionTakeProjectedGate execution nativeProviderAliasOperation
                    maybe (assertFailure "the fixture alias has no prepared projection") (const (pure ())) gate
                    pure StepChanged
        ]
    | "root-only" `isInfixOf` root = [declaresProviderProbe backend provider]
    | otherwise =
        [ declaresProviderProbe backend $
            descendsVia (vmContext (inVM (IncusVM "fixture-vm" "fixture:image") emptyVMStack)) provider
        , deployKindStep "fixture cluster" (StepFrame "vm-orchestrator-1" "VM") (const (pure StepChanged))
        ]
            ++ [hostedRegistry | registryFixture root]
  where
    hostedRegistry =
        declaresClusterObjectProbe
            (ClusterObjectProbeDescription (hostPathAsPosixDescriptor (root </> "registry-state")) "fixture-registry" "default" "deployment" "registry")
            $ projectStep (either error id (projectStepId "deploy-registry")) ProjectManagedReverse "registry" (StepFrame "vm-orchestrator-1" "VM") (const (pure StepChanged))
    provider = declaredReverse (deployVMStep "fixture provider" (StepFrame "host-orchestrator-0" "Host") (const (pure StepChanged)))
    declaredReverse
        | "step-declared" `isInfixOf` root = reversedBy (\_ _ -> pure (TeardownFailed "fixture: configless recovery called the live callback"))
        | otherwise = id
    backend = IncusProviderProbe "fixture-vm" "fixture:image" "fixture-" (root </> "native-provider-store") 2 "2GiB" "12GiB"

nativeProviderCompanionsFixture :: FilePath -> Bool
nativeProviderCompanionsFixture root = "provider-companions" `isInfixOf` root

nativeProviderAliasOperation :: Text.Text
nativeProviderAliasOperation = "core:deploy-vm/core:copy-source/guest-alias"

recoveredFixtureSuccessorSpec :: FilePath -> CLI.ProjectSpec Fixture.ProjectConfig Fixture.TestConfig
recoveredFixtureSuccessorSpec root =
    either (error . show) id $
        CLI.finalizeProjectSpec $
            CLI.addSteps (\_ _ -> [contextInitStep "fresh successor" (StepFrame "host-orchestrator-0" "Host") (const (pure StepChanged))]) $
                CLI.addForwardChildPlan (projectChild root False False) $
                    CLI.projectSpec passingSuite Fixture.fixtureCommonQuality (CLI.projectActionExtension (pure ())) [] Fixture.testConfigCodec fixtureTestInit (fixtureAssemble root)

killLiveHarness :: FilePath -> IO ()
#if defined(mingw32_HOST_OS)
killLiveHarness _ = assertFailure "the hard-kill fixture requires POSIX process semantics"
#else
killLiveHarness root = do
    executable <- fixtureExecutable root
    environment <- recursiveFixtureEnvironment root False False
    let readyPath = root </> "abandoned-harness-ready"
        instrumented = ("HOSTBOOTSTRAP_RECURSIVE_FIXTURE_HARNESS_READY", readyPath) : environment
        waitReady child = do
            present <- doesFileExist readyPath
            if present
                then readFile' readyPath >>= (@?= "ready\n")
                else do
                    status <- getProcessExitCode child
                    case status of
                        Nothing -> threadDelay 25000 >> waitReady child
                        Just failure -> assertFailure ("the Harness exited before publishing readiness: " <> show failure)
    withCreateProcess (proc executable ["--hostbootstrap-recursive-lifecycle-root", "abandon-harness"]){env = Just instrumented} $
        \_ _ _ child -> do
            ready <- timeout (60 * 1000000) (waitReady child)
            ready @?= Just ()
            identity <- getPid child >>= maybe (assertFailure "the Harness exited before the external kill") pure
            signalProcess sigKILL (fromIntegral identity)
            waitForProcess child >>= (@?= ExitFailure (-9))
#endif

abandonedFixtureSuite :: FilePath -> TestSuite
abandonedFixtureSuite root =
    TestSuite (pure (Right ())) (\_ _ -> pure ()) [Case (either (error . show) id (mkCaseId "ok")) AssertOnce]
        (\_ _ -> do
            seedNativeRecoveryFixture root
            ready <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_HARNESS_READY"
            case ready of
                Nothing -> crashReverseFixture
                Just marker -> do
                    let pending = marker <> ".pending"
                    writeFile pending "ready\n"
                    renameFile pending marker
                    threadDelay 600000000
            pure AssertionPass) (pure ())

recoveredFixtureResources :: FilePath -> FilePath -> IO [(Text.Text, ByteStringChar8.ByteString)]
recoveredFixtureResources root executable = do
    rows <- fixtureAuthorityImage root executable
    pure [(key, bytes) | (key, Just (_, bytes)) <- rows, "resource." `Text.isPrefixOf` key, frameWire "hostbootstrap/resource-record-bundle" `ByteStringChar8.isPrefixOf` bytes]

-- The ordinary Up above creates and closes the real root and child journals.
-- This assertion models the native acquisitions against those exact retained plans.
seedNativeRecoveryFixture :: FilePath -> IO ()
seedNativeRecoveryFixture root = do
    executable <- fixtureExecutable root
    let project = normalizeExecutableIdentity executable
        providerOperation = "core:deploy-vm"
        clusterOperation = "core:deploy-kind"
        providerState = root </> "native-provider-store"
    store <- expectRight =<< openProtectedStore (root </> ".hostbootstrap" </> "authority" </> Text.unpack project)
    (profile, rootPlan, rootFrame, child) <- expectRight =<< withProtectedEntry store (\entry -> do
        keys <- expectRight =<< listProtectedRecords entry
        records <- mapM (\key -> expectRight =<< readProtectedRecord entry key) keys
        manifest <- case [raw | Just row <- records, let raw = protectedRecordBytes row, isRootedCatalog raw] of
            [raw] -> pure raw
            _ -> assertFailure "the abandoned fixture must have one real Up catalog"
        (_, rest) <- expectRight (takeHandoffFrame manifest)
        (_, profileField) <- readField (ByteStringChar8.drop 8 rest)
        (profile, generationField) <- readField profileField
        let (epoch, metadata) = ByteStringChar8.splitAt 8 generationField
            generation = ByteStringChar8.foldl' (\value byte -> value * 256 + fromIntegral (fromEnum byte)) 0 epoch
            storeName = protectedStoreIdentityText (protectedStoreIdentity store)
        (_, specField) <- readField metadata
        (spec, planField) <- readField specField
        (plan, frameField) <- readField planField
        (frame, _) <- readField frameField
        children <- expectRight (RootedPlan.recordedRootedChildSnapshotsKernel project profile generation storeName spec plan frame manifest)
        case children of
            [child] -> pure (Right (profile, plan, frame, Just child))
            [] | "root-only" `isInfixOf` root -> pure (Right (profile, plan, frame, Nothing))
            _ -> assertFailure "the abandoned fixture must select its exact physical VM plan")
    childSnapshot <- traverse (\selected -> expectRight =<< withProtectedEntry store (\entry -> do
        key <- expectRight (mkRecordKey (RootedPlan.recordedRootedChildSnapshotKeyKernel selected))
        observed <- expectRight =<< readProtectedRecord entry key
        record <- maybe (assertFailure "the VM snapshot is absent") pure observed
        snapshot <- expectRight (RootedPlan.verifyRecordedRootedChildSnapshotKernel selected (recordVersionWord (protectedRecordVersion record)) (protectedRecordBytes record))
        pure (Right snapshot))) child
    let childFrame = "vm-orchestrator-1"
        sized value = Text.pack (show (Text.length value)) <> ":" <> value
        semantic = Text.concat (map sized ["hostbootstrap/provider-backend/incus/v1", "fixture-vm", "fixture:image", Text.pack providerState, "2", "2GiB", "12GiB"])
        owner = Text.concat (map sized ["hostbootstrap/provider-origin/v2", rootPlan, providerOperation, "1", semantic])
        provider = NativeProvider.OwnedProviderInstance "fixture-vm" "fixture:image" "fixture-" (ProviderSizing 2 "2GiB" "12GiB") owner
    host <- buildHostConfig =<< (expectRight =<< detect)
    native <- expectRight =<< openProtectedStore providerState
    providerKey <- expectRight (NativeProvider.ownedInstanceRecordKey provider)
    _ <- expectRight =<< expectRight =<< withProtectedEntry native (\entry -> Right <$> NativeProvider.provisionOwnedInstance host entry providerKey provider)
    childRecords <- traverse (\snapshot -> do
        let childPlan = Reconcile.canonicalPlanSnapshotDigest snapshot
        clusterProfile <- expectRight (Cluster.profileFromPlanName profile)
        let target = Cluster.resolvePlan (Text.unpack project) (Reconcile.canonicalPlanSnapshotRoot snapshot) clusterProfile
            retained = Cluster.retainedClusterProjection target
        (control, workers) <- case Cluster.retainedClusterNodeNames retained of
            first : rest -> pure (first, rest)
            [] -> assertFailure "the VM cluster has no node"
        let cluster = Owned.OwnedCluster (Cluster.clusterName target) control workers Nothing (Cluster.retainedClusterKubeconfigPath retained) (childPlan <> ":" <> clusterOperation)
        FakeCluster.declareNodes (root </> "native-cluster") (control : workers)
        clusterStore <- expectRight =<< openProtectedStore (Cluster.retainedClusterStateDirectory retained)
        clusterKey <- expectRight (Owned.ownedClusterRecordKey cluster)
        _ <- expectRight =<< expectRight =<< withProtectedEntry clusterStore (\entry -> Right <$> Owned.reconcileOwnedCluster KindDriver host entry clusterKey cluster)
        pure (childPlan, childFrame, clusterOperation)) childSnapshot
    _ <- expectRight =<< withProtectedEntry store (\entry -> do
        let writeResource (plan, frame, operation) = do
                key <- expectRight (Reconcile.resourceRecordKey plan frame operation) >>= expectRight . mkRecordKey
                let generation
                        | operation == nativeProviderAliasOperation && "foreign-generation" `isInfixOf` root = "2"
                        | otherwise = "1"
                    raw = ByteStringChar8.concat (map frameWire
                            ["hostbootstrap/resource-record-bundle", "1", TextEncoding.encodeUtf8 plan,
                             TextEncoding.encodeUtf8 frame, TextEncoding.encodeUtf8 operation, generation,
                             TextEncoding.encodeUtf8 operation, "1", "running", "fixture", "owned"])
                _ <- expectRight =<< compareAndSwapProtectedRecord entry key ExpectAbsent raw
                pure ()
        writeResource (rootPlan, rootFrame, providerOperation)
        when (nativeProviderCompanionsFixture root) $
            mapM_ (\operation -> writeResource (rootPlan, rootFrame, operation)) ["core:copy-source", nativeProviderAliasOperation]
        mapM_ writeResource childRecords
        when (registryFixture root) $
            mapM_ (\(plan, frame, _) -> writeResource (plan, frame, "project:deploy-registry")) childRecords
        pure (Right ()))
    pure ()
  where
    readField input = do
        (text, rest) <- expectRight (takeHandoffFrame input)
        value <- expectRight (TextEncoding.decodeUtf8' text)
        pure (value, rest)

projectDescriptorRoot :: FilePath -> FilePath
projectDescriptorRoot = hostPathAsPosixDescriptor

siblingFixtureSteps :: FilePath -> [Step]
siblingFixtureSteps directory =
    [ rootNode "root" "vm-orchestrator-1" "fixture-vm"
    , rootNode "root-secondary" "vm-orchestrator-secondary" "fixture-vm-secondary"
    , branchNode "vm-1" "vm-orchestrator-1" True
    , branchNode "vm-secondary" "vm-orchestrator-secondary" True
    ]
  where
    rootNode name child provider =
        descendsTo child (vmContext (inVM (IncusVM provider "fixture:image") emptyVMStack)) (branchNode name "host-orchestrator-0" False)
    branchNode name frame descendant =
        reversedBy (\_ _ -> appendFile (directory </> "reverse-attempts") (name <> "\n") >> pure TeardownReleased) $
            projectStep (stepId name) ProjectManagedReverse name (StepFrame frame frame) $ \_ -> do
                when descendant (appendFile (directory </> "forward-frames") (frame <> "\n"))
                pure StepChanged

{- | The local process fixture represents POSIX guest frames. Where that row
cannot execute locally, assert its actual refusal and then prove that the
native receiver rejects the incompatible canonical root before child work.
CoverageManifest reports these outcomes separately from recursive execution.
-}
withLocalGuestFrame :: [TestName] -> IO () -> IO ()
withLocalGuestFrame family action =
    conditionalAction family posixOwnershipSupported action $
        withFixtureEnvironment False $ \root _ -> do
            observed <- withOwnershipRow posixOwnershipRow $ \row -> rowObserveIdentity row (root </> "vm")
            case observed of
                Left (OwnershipUnsupported _) -> pure ()
                other -> assertFailure ("expected the guest row's declared refusal, got " ++ show other)
            executable <- fixtureExecutable root
            childEnvironment <- recursiveFixtureEnvironment root False False
            (status, _, diagnostic) <-
                readCreateProcessWithExitCode
                    (proc executable ["--hostbootstrap-recursive-lifecycle-root", "up"]){env = Just childEnvironment}
                    ""
            status @?= ExitFailure 1
            assertBool
                ("the native receiver refuses the different guest-root snapshot; diagnostic: " ++ diagnostic)
                ( ( "PlanHandoffEvidenceMismatch" `Text.isInfixOf` Text.pack diagnostic
                        && "stable plan digest" `Text.isInfixOf` Text.pack diagnostic
                  )
                    || "ProjectRootEscapesAnchor" `Text.isInfixOf` Text.pack diagnostic
                )

{- | The container step's recovery observer. It reports the effect absent only
when the fixture has verified that absence, and is otherwise inconclusive, so an
unverified interruption still refuses recovery.
-}
fixtureContainerObserver :: RecoveryObserver
fixtureContainerObserver =
    either error id $
        mkRecoveryObserver "fixture-container-observer" 1 NoDelayedEffect $ \_operation _frame -> do
            verified <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_OBSERVE_ABSENT"
            pure $
                if verified == Just "1"
                    then RecoveryEffectAbsent
                    else RecoveryInconclusive "the fixture has not verified the container effect's absence"

pendingProjectionKey :: Text.Text
pendingProjectionKey = "project:vm-pending/alias"

node :: String -> String -> StepObservation -> Step
node name frame observation =
    projectStep (stepId name) ProjectManagedReverse name (StepFrame frame frame) $ \execution -> do
        markerRoot <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_ROOT"
        foreignPackage <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_FOREIGN_PACKAGE"
        when (name == "root") (mapM_ (registerForeignFixturePackage execution) foreignPackage)
        -- Record the plan digest the VM child binds, so a later run can forge a package against it.
        digestFile <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_DIGEST_FILE"
        when (name == "vm") (mapM_ (\path -> writeFile path (Text.unpack (stepExecutionPlanDigest execution))) digestFile)
        when (name == "vm-extra" && maybe False (isInfixOf "recursive-effect-request") markerRoot) $ do
            gate <- stepExecutionPreparedGate execution >>= maybe (assertFailure "the fixture effect gate is absent") pure
            Prepared.preparedGateEffect gate @?= Just
                (Prepared.GateUnknownPhase "ReservationOutcomeUnknown", Prepared.GateCallDigest "fixture-vm-effect")
            phase@(Prepared.GateUnknownPhase coordinate) <-
                expectRight (Prepared.managedPhaseUnknown "provisioned" "running")
            advanced <- withStepExecutionEffectSuccessor execution coordinate "fixture-vm-ready" $ \successor -> do
                Prepared.preparedGateEffect successor @?= Just
                    (phase, Prepared.GateCallDigest "fixture-vm-ready")
                assertBool "readiness advances the provision gate"
                    (Prepared.preparedGateJournalVersion successor > Prepared.preparedGateJournalVersion gate)
                observed <- stepExecutionPreparedGate execution
                observed @?= Just successor
            advanced @?= Right ()
        when (name == "vm-pending") $ do
            initial <- stepExecutionPreparedGate execution >>= maybe (assertFailure "missing pending own gate") pure
            let phase = "ReservationOutcomeUnknown"
                bind operation = requestStepPendingEffectKernel execution operation phase
                exact gate digest = Prepared.preparedGateEffect gate @?=
                    Just (Prepared.GateUnknownPhase phase, Prepared.GateCallDigest digest)
            untaken <- bind pendingProjectionKey "fixture-alias"
            untaken @?= Left "the step has no live effect gate"
            previousProjection <- stepExecutionTakeProjectedGate execution pendingProjectionKey
                >>= maybe (assertFailure "missing pending projection") pure
            alias <- expectRight =<< bind pendingProjectionKey "fixture-alias"
            exact alias "fixture-alias"
            Prepared.preparedGateAttempt alias @?= Prepared.preparedGateAttempt previousProjection + 1
            stepExecutionPreparedGate execution >>= (@?= Just initial)
            own <- expectRight =<< bind (stepExecutionOperationKey execution) "fixture-own"
            exact own "fixture-own"
            Prepared.preparedGateAttempt own @?= Prepared.preparedGateAttempt initial + 1
            stepExecutionPreparedGate execution >>= (@?= Just own)
        when (name `elem` ["vm", "container"]) $
            mapM_ (\root -> appendFile (root </> "forward-frames") (frame <> "\n")) markerRoot
        -- Record what the admitted package set holds when each descendant node runs.
        when (name `elem` ["vm", "container"] && foreignPackage `elem` [Just "genuine", Just "resource"]) $ do
            packages <- ExecutionInternal.stepRuntimeDependencyPackages (ExecutionInternal.stepExecutionRuntime execution)
            mapM_
                (\root -> appendFile (root </> "admitted-packages") (name <> ": " <> unwords (map (Text.unpack . Dependency.runtimeDependencyPackageResource) packages) <> "\n"))
                markerRoot
        blockContainer <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_BLOCK_CONTAINER"
        when (name == "container" && blockContainer == Just "1") $ do
            root <- getEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_ROOT"
            identity <- currentFixtureProcessId
            writeFile (root </> "interrupt-container.pid") (show identity <> "\n")
            let awaitSentinel = do
                    ready <- doesFileExist (root </> "interrupt-container.release")
                    if ready then pure () else threadDelay 25000 >> awaitSentinel
            awaitSentinel
        blocked <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_BLOCK"
        if name == "vm" && blocked == Just "1"
            then do
                fixtureRoot <- getEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_ROOT"
                fixturePid <- currentFixtureProcessId
                writeFile (fixtureRoot </> "cancellation-child.pid") (show fixturePid <> "\n")
                threadDelay (60 * 1000000)
            else pure ()
        if frame == "vm-project-container-2"
            then do
                putStrLn "recursive fixture: child stdout is diagnostic"
                input <- hGetContents stdin
                Exception.evaluate (length input) >>= (@?= 0)
                fixtureRoot <- getEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_ROOT"
                writeFile (fixtureRoot </> "stdio-probe") "stdout redirected; stdin EOF\n"
            else pure ()
        crash <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_CRASH"
        replaceReservation <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_REPLACE_RESERVATION"
        when (name == "container") (mapM_ replaceFixtureExecuteReservation replaceReservation)
        activation <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_ACTIVATION"
        when (name == "container") (mapM_ (runFixtureActivation execution) activation)
        refuseRenewed <- case (name, markerRoot) of
            ("root", Just root) | "refused-rearm" `isInfixOf` root -> doesFileExist (root </> "refuse-renewed-up")
            _ -> pure False
        case (name, crash) of
            ("container", Just "1") -> ioError (userError "fixture interrupted after preparation")
            ("container", Just "refusal") -> Exception.throwIO (SafetyRefusal "fixture safety refusal")
            _ | refuseRenewed -> pure (StepConflict "ready" "failed" "fixture refused renewed Up before child descent")
            _ -> pure observation

-- After the unrecorded fixture cluster settles, publish a released record for
-- it, as an external writer would: the next node that depends on the cluster
-- now finds a recorded but released prerequisite at the root.
staleClusterNode :: Step
staleClusterNode =
    projectStep (stepId "stale-cluster") ProjectManagedReverse "stale-cluster" (StepFrame "vm-project-container-2" "vm-project-container-2") $ \execution -> do
        root <- getEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_ROOT"
        executable <- getEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_EXE"
        let project = normalizeExecutableIdentity executable
            digest = stepExecutionPlanDigest execution
            frame = "vm-project-container-2"
            operation = "core:deploy-kind"
            released = ByteStringChar8.concat (map frameWire ["hostbootstrap/resource-record-bundle", "1", TextEncoding.encodeUtf8 digest, frame, operation, "1", operation, "2", "released", "fixture", "released"])
        store <- expectRight =<< openProtectedStore (root </> ".hostbootstrap" </> "authority" </> Text.unpack project)
        keyText <- expectRight (Reconcile.resourceRecordKey digest (TextEncoding.decodeUtf8 frame) (TextEncoding.decodeUtf8 operation))
        key <- expectRight (mkRecordKey keyText)
        _ <- expectRight =<< withProtectedEntry store (\entry -> compareAndSwapProtectedRecord entry key ExpectAbsent released)
        TextIO.writeFile (root </> "cluster-released") keyText
        pure StepChanged

-- Model an external writer replacing the root's exact one-shot reservation.
replaceFixtureExecuteReservation :: String -> IO ()
replaceFixtureExecuteReservation mode = do
    root <- getEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_ROOT"
    executable <- getEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_EXE"
    let project = normalizeExecutableIdentity executable
    store <- expectRight =<< openProtectedStore (root </> ".hostbootstrap" </> "authority" </> Text.unpack project)
    key <- expectRight =<< withProtectedEntry store (\entry -> do
        keys <- expectRight =<< listProtectedRecords entry
        records <- mapM (\key -> do
            record <- expectRight =<< readProtectedRecord entry key
            pure (key, record)) keys
        case [(key, record) | (key, Just record) <- records
                , "invocation." `Text.isPrefixOf` recordKeyText key
                , "2:up7:execute" `ByteStringChar8.isSuffixOf` protectedRecordBytes record] of
            [(key, record)] -> do
                let expected = ExpectVersion (protectedRecordVersion record)
                case mode of
                    "replace" -> do
                        _ <- expectRight =<< compareAndSwapProtectedRecord entry key expected "foreign reservation"
                        pure (Right key)
                    "same-bytes" -> do
                        _ <- expectRight =<< compareAndSwapProtectedRecord entry key expected (protectedRecordBytes record)
                        pure (Right key)
                    "delete" -> do
                        _ <- expectRight =<< compareAndDeleteProtectedRecord entry key expected
                        pure (Right key)
                    _ -> assertFailure "unknown reservation mutation"
            matches -> assertFailure ("expected one root Execute reservation, got " <> show (length matches)))
    TextIO.writeFile (root </> "reservation-replaced") (recordKeyText key)
    pure ()

runFixtureActivation :: StepExecution scope planId -> String -> IO ()
runFixtureActivation execution mode = do
    root <- getEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_ROOT"
    let input = Activation.ActivationManifestInput
            { Activation.manifestInputScope = "Production"
            , Activation.manifestInputPlanDigest = if mode == "plan" then "foreign-plan" else stepExecutionPlanDigest execution
            , Activation.manifestInputSpecDigest = "fixture-spec"
            , Activation.manifestInputBinaryDigest = "fixture-binary"
            , Activation.manifestInputFrame = if mode == "frame" then "foreign-frame" else "fixture-service-frame"
            , Activation.manifestInputRevision = "fixture-revision"
            , Activation.manifestInputConfigDigest = "fixture-config"
            , Activation.manifestInputSecretDigest = Activation.activationSecretDigestFromBytes "fixture-secret"
            , Activation.manifestInputService = if mode == "service" then "foreign-service" else "fixture-service"
            , Activation.manifestInputRolePlanDigest = "fixture-role"
            , Activation.manifestInputPermittedEffects = if mode == "effects" then ["foreign-effect"] else ["service-port"]
            , Activation.manifestInputSecretChannel = "fixture-secret-channel"
            }
    manifest <- expectRight (Activation.activationManifest input)
    let wire = Activation.renderActivationManifest manifest
    result <- stepExecutionSignActivationManifest execution wire
    case result of
        Left failure -> TextIO.writeFile (root </> "activation-refusal") failure
        Right signature -> do
            ByteStringChar8.writeFile (root </> "activation-manifest") wire
            ByteStringChar8.writeFile (root </> "activation-signature") signature

currentFixtureProcessId :: IO Int
#if defined(mingw32_HOST_OS)
currentFixtureProcessId = ioError (userError "POSIX cancellation observation is unavailable on Windows")
#else
currentFixtureProcessId = fromIntegral <$> getProcessID
#endif

stepId :: String -> ProjectStepId
stepId = either error id . projectStepId

passingSuite :: TestSuite
passingSuite = TestSuite (pure (Right ())) (\_ _ -> pure ()) [Case (either (error . show) id (mkCaseId "ok")) AssertOnce] (\_ _ -> pure AssertionPass) (pure ())

fixtureTestInit :: a -> Fixture.TestConfig
fixtureTestInit _ = Fixture.defaultTestConfig (Fixture.Resources 1 "1GiB" "1GiB")

{- | The executable's own project identity, which a Harness context must name; the fixture's
Production assembly keeps its fixed name.
-}
{-# NOINLINE harnessProjectIdentity #-}
harnessProjectIdentity :: Text.Text
harnessProjectIdentity = unsafePerformIO (normalizeExecutableIdentity <$> getExecutablePath)

fixtureAssemble :: forall projectId scope. FilePath -> AssemblyRequest projectId Fixture.TestConfig Text.Text scope -> ConfigAssembly scope (Fixture.ProjectConfig scope)
fixtureAssemble root request = case request of
    ProductionAssembly args -> Fixture.projectInit "recursive" args
    HarnessAssembly _ _ _ _ -> pureConfigAssembly (Fixture.defaultProjectConfig harnessProjectIdentity (Text.pack root) HostOrchestrator)
