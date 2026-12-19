{-# LANGUAGE CPP #-}

module Main (main) where

import qualified ActivationSpec
import qualified AuthoritySpec
import qualified BudgetSpec
import qualified BuildAuthoritySpec
import qualified CLISpec
import qualified ChainSpec
import qualified CheckCodeSpec
import qualified ClusterBackendSpec
import qualified ClusterCommandSpec
import qualified ClusterOwnershipSpec
import qualified ClusterReconcileSpec
import qualified ClusterReportSpec
import qualified ClusterResumeSpec
import qualified ClusterShippedSpec
import qualified ClusterWorkloadSpec
import qualified ColimaSpec
import qualified CompileFailSpec
import ConditionalCase (resetConditionalCompletions)
import qualified ContextSpec
import qualified CordonSpec
import qualified Data.ByteString as ByteString
import Data.List (isPrefixOf)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import qualified DataRootSpec
import qualified DetachedSpec
import qualified DhallGenSpec
import qualified DocValidatorSpec
import qualified EffectSpec
import qualified EnsureSpec
import qualified ExposureRelaySpec
import qualified FakeCluster
import qualified FakeProvider
import GHC.IO.Encoding (setLocaleEncoding, utf8)
import qualified GeneratedConfigSpec
import qualified GuestBootstrapSpec
import qualified HandoffSpec
import qualified HarnessSpec
import HostBootstrap.CLI (interpretFrameTransaction)
import HostBootstrap.Effect.Run (runWorkingDirectoryEntry, workingDirectoryEntryArguments)
import HostBootstrap.Ensure.Colima.Backend.Runner (runShippedCommandEntry, shippedCommandEntryArguments)
import HostBootstrap.Handoff.Transaction (classifyFrameChild, frameInterpreter, runFrameChildEntry)
import HostBootstrap.Identity.Install (provisionInstalledIdentity)
import HostBootstrap.Registry (registryHandoffArgument, runRegistryDockerEntry)
import HostBootstrap.Substrate.Provider (RawProviderOutcome (RawProviderFailure))
import qualified HostToolSpec
import qualified IdentityInstallSpec
import qualified IncusSpec
import qualified LifecycleDependencySpec
import qualified LifecycleSpec
import qualified LiftContextSpec
import qualified LiftSpec
import qualified LimaSpec
import qualified MutationExecutionSpec
import qualified OwnershipManifestSpec
import qualified OwnershipObjectSpec
import qualified OwnershipPosixSpec
import qualified OwnershipShippedSpec
import qualified OwnershipSpec
import qualified OwnershipWindowsSpec
import qualified PortabilitySpec
import qualified ProjectPlanSpec
import qualified ProjectRootSpec
import qualified ProviderAliasSpec
import qualified ProviderBackendSpec
import qualified ProviderCommandSpec
import qualified ProviderReconcileSpec
import qualified ProviderReportSpec
import qualified ProviderResumeSpec
import qualified ProviderSpec
import qualified ReadinessSpec
import qualified ReconcileSpec
import qualified RecoveryInterruptionSpec
import qualified RecoverySpec
import qualified RecursiveLifecycleSpec
import qualified RegistryPlanSpec
import qualified RegistrySpec
import qualified ResourceRecordSpec
import qualified ResumeSelectionSpec
import qualified RoleLifecycleSpec
import qualified RoutedServiceSpec
import qualified RunEvidenceSpec
import qualified SchemaSpec
import qualified ServiceProgramSpec
import qualified SessionSpec
import qualified SpecIndexSpec
import qualified StepSpec
import qualified SubstrateSpec
import System.Environment (getArgs, getExecutablePath, lookupEnv)
import System.Exit (ExitCode (ExitFailure), exitWith)
import System.FilePath (takeBaseName)
import System.IO (hPutStrLn, hSetBinaryMode, stderr, stdin, stdout)
import qualified TeardownSpec
#if !defined(mingw32_HOST_OS)
import System.Posix.Files (setFileCreationMask)
#endif
import qualified CoverageManifest
import Test.Tasty (TestTree, defaultMain, localOption, testGroup)
import Test.Tasty.Runners (NumThreads (..))
import qualified Wsl2Spec
import qualified WslDiskSpec
import qualified WslGlobalWallConfigBytesSpec
import qualified WslGlobalWallHostSpec
import qualified WslGlobalWallSpec
import qualified WslGlobalWallWindowsSpec

runLiftProbe :: [String] -> IO ()
runLiftProbe mode = do
    hSetBinaryMode stdin True
    hSetBinaryMode stdout True
    case mode of
        ["stdout", payload] -> ByteString.hPut stdout (TextEncoding.encodeUtf8 (Text.pack payload))
        ["stdin"] -> ByteString.hGetContents stdin >>= ByteString.hPut stdout
        ["environment", name] ->
            lookupEnv name >>= mapM_ (ByteString.hPut stdout . TextEncoding.encodeUtf8 . Text.pack)
        _ -> ioError (userError ("unknown lift probe: " <> show mode))

{- | Normalize the process's file-creation mask, where the host has one.

Windows has no umask, so there is nothing to normalize and nothing to differ
between hosts; the definition is total on both.
-}
fixFileCreationMask :: IO ()
#if defined(mingw32_HOST_OS)
fixFileCreationMask = pure ()
#else
fixFileCreationMask = do
    _ <- setFileCreationMask 0o022
    pure ()
#endif

main :: IO ()
main = do
    -- Fix the text encoding before anything reads a file or a captured command
    -- output. The repository's source and governed documentation are UTF-8, and
    -- a spec that reads them through the host's active code page decodes
    -- different characters on a Windows host than on a POSIX one, so a line
    -- budget, a token count, a frozen digest, or a golden containing a section
    -- sign would be a property of the code page rather than of the bytes
    -- (§ JJ). The re-entrant probe branches below inherit it too, because a
    -- probe is a process of this same suite.
    setLocaleEncoding utf8
    -- Fix the file-creation mask for the same reason and in the same place. A
    -- fixture that writes a file inherits the launching shell's umask, so on a
    -- host whose umask is 0002 every file a fixture creates is group-writable —
    -- and a subject that refuses a group-writable input then fails on that host
    -- and passes on one whose umask is 0022. That makes the assertion a property
    -- of the shell rather than of the code under test, which is exactly what
    -- § JJ forbids. The mask is the conventional 0022 and is set before any
    -- fixture runs, so what a fixture writes is the same on every gate host. The
    -- re-entrant probe branches below inherit it too.
    fixFileCreationMask
    args <- getArgs
    case args of
        ["--hostbootstrap-child-group-probe", mode, directory] -> HandoffSpec.runChildGroupProbe mode directory
        ["--hostbootstrap-harness-configless-root-release", root] ->
            HarnessSpec.runHarnessConfiglessRootReleaseProbe root
        _ -> runTestSuite args

runTestSuite :: [String] -> IO ()
runTestSuite args = do
    -- The provider client this suite's provider fixtures drive is this same
    -- executable, because the one interpreter launches whatever the host
    -- configuration resolves with the exact argument vector the described
    -- command carries, and the alias driver's guest vector carries a whole
    -- program that no shell wrapper could forward unchanged. The variable is
    -- held only for the span of a fixture, so an ordinary run never sees it.
    fakeProvider <- lookupEnv FakeProvider.fakeProviderVariable
    -- The cluster driver, container runtime, and API server this suite's cluster
    -- fixtures drive are the same executable, for the same reason: the one
    -- interpreter launches whatever the host configuration resolves with the
    -- exact argument vector the described command carries.
    fakeCluster <- lookupEnv FakeCluster.fakeClusterVariable
    executableName <- takeBaseName <$> getExecutablePath
    recursiveFixture <- lookupEnv "HOSTBOOTSTRAP_RECURSIVE_FIXTURE_ROOT"
    registryProbe <- lookupEnv RegistrySpec.registryDockerProbeVariable
    case args of
        _ | Just entry <- runRegistryDockerEntry args -> entry
        -- The binary's own cwd-and-exec entry is dispatched before any fixture client,
        -- as the production entry is, so a fixture sees only the vector it is exec'd with.
        _ | take 1 args == workingDirectoryEntryArguments -> runWorkingDirectoryEntry (drop 1 args)
        _ | executableName == "docker", Just _ <- registryProbe -> RegistrySpec.runRegistryDockerProbe args
        ("--hostbootstrap-lift-probe" : mode) -> runLiftProbe mode
        ["--hostbootstrap-frame-io-failure-probe"] -> HandoffSpec.runFrameInterpreterFailureProbe
        ["--hostbootstrap-private-protocol-stdio-probe"] -> HandoffSpec.runPrivateProtocolStdioProbe "normal"
        ["--hostbootstrap-private-protocol-stdio-probe", mode] -> HandoffSpec.runPrivateProtocolStdioProbe mode
        ["--hostbootstrap-isolated-receiver-probe", mode] -> HandoffSpec.runIsolatedReceiverProbe mode
        -- The capacity fixture is an actual described sysctl process. Select its
        -- exact protocol before inherited provider/cluster fixture variables.
        ["-n", "hw.ncpu"] -> putStrLn "2"
        ["-n", "hw.memsize"] -> putStrLn "1073741824"
        _
            | executableName `elem` ["incus", "docker", "kind", "kubectl"]
            , Just _ <- recursiveFixture ->
                RecursiveLifecycleSpec.runLifecycleFixtureClient
        _
            | Just entry <- classifyFrameChild args ->
                runFrameChildEntry (frameInterpreter (HandoffSpec.frameChildFixtureInterpreter interpretFrameTransaction)) entry
        _
            | Just clusterRoot <- fakeCluster
            , not (null args) ->
                FakeCluster.runFakeClusterClient clusterRoot args
        _
            | Just providerRoot <- fakeProvider
            , not (null args) ->
                FakeProvider.runFakeProviderClient fakeProviderGuest providerRoot args
        ["--hostbootstrap-schema-fixture", fixture] ->
            CLISpec.runSchemaFixture fixture
        ["--hostbootstrap-cli-identity-mismatch-probe"] ->
            CLISpec.runIdentityMismatchProbe
        ["--hostbootstrap-production-migration-probe", verb] ->
            CLISpec.runProductionMigrationProbe verb
        ["--hostbootstrap-recursive-lifecycle-child"] ->
            RecursiveLifecycleSpec.runLifecycleChild
        ["--hostbootstrap-recursive-lifecycle-child", registryMode]
            | registryMode == registryHandoffArgument ->
                RecursiveLifecycleSpec.runLifecycleChildWithRegistryAuth
        ["--hostbootstrap-recursive-frame-child"] ->
            RecursiveLifecycleSpec.runLifecycleFrameChild
        ["--hostbootstrap-recursive-lifecycle-root", verb] ->
            RecursiveLifecycleSpec.runLifecycleRoot verb
        ["--hostbootstrap-recursive-cancellation-probe"] ->
            RecursiveLifecycleSpec.runCancellationProbe
        ["--hostbootstrap-routed-live-probe"] ->
            RecursiveLifecycleSpec.runRoutedLiveProbe
        ["--hostbootstrap-cluster-exposure-probe", state, cluster] ->
            RecursiveLifecycleSpec.runExposureObservationProbe state cluster
        ["--hostbootstrap-adopted-interruption-probe", readyPath] ->
            RecursiveLifecycleSpec.runAdoptedInterruptionProbe readyPath
        -- A separate process attempting the protected store's exclusive entry,
        -- so cross-process exclusion is proved with the production primitive.
        ["--hostbootstrap-role-receipt-kill-probe", readyPath] ->
            RoleLifecycleSpec.runRoleReceiptKillProbe readyPath
        ["--hostbootstrap-protected-entry-probe", storeRoot] ->
            AuthoritySpec.runEntryProbe storeRoot
        ["--hostbootstrap-command-reservation-probe", storeRoot, epochWord, planDigest, frameKey] ->
            AuthoritySpec.runCommandReservationProbe storeRoot epochWord planDigest frameKey
        ["--hostbootstrap-liveness-probe", storeRoot, name] ->
            AuthoritySpec.runLivenessProbe storeRoot name
        ["--hostbootstrap-liveness-hold-probe", storeRoot, name] ->
            AuthoritySpec.runLivenessHoldProbe storeRoot name
        ["--hostbootstrap-harness-identity-probe", stateRoot, readyPath] ->
            HarnessSpec.runHarnessIdentityProbe stateRoot readyPath
        -- A separate process attempting the *other* lifecycle profile against a
        -- live one, so the cross-profile exclusion is proved across processes
        -- rather than only within one.
        ["--hostbootstrap-mode-profile-probe", storeRoot, profile, reasonPath] ->
            AuthoritySpec.runModeProfileProbe storeRoot profile reasonPath
        -- A separate process that takes the plan's generation token, releases
        -- the store while the parent crosses the fence boundary, and then
        -- presents the now-delayed token.
        ["--hostbootstrap-fence-delay-probe", storeRoot, mode, readyPath, goPath, reasonPath] ->
            SessionSpec.runFenceDelayProbe storeRoot mode readyPath goPath reasonPath
        ["--hostbootstrap-ownership-manifest-locale-probe", root] ->
            OwnershipPosixSpec.runOwnershipManifestLocaleProbe root
        -- A separate process holding the POSIX ownership row's own exclusive
        -- open and then killed, so that the kernel releasing it is observed by a
        -- process actually dying rather than by a finalizer running.
        ["--hostbootstrap-ownership-posix-lock-probe", target, readyPath] ->
            OwnershipPosixSpec.runOwnershipPosixLockProbe target readyPath
        ["--hostbootstrap-ownership-windows-lock-probe", target, readyPath] ->
            OwnershipWindowsSpec.runOwnershipWindowsLockProbe target readyPath
        -- A separate process attempting a whole harness run reservation, so the
        -- concurrency matrix races real competitors rather than threads.
        ["--hostbootstrap-harness-acquire-probe", stateRoot, reasonPath] ->
            HarnessSpec.runHarnessAcquireProbe stateRoot reasonPath
        -- A separate process that takes a whole run AND installs its generated
        -- config, then blocks so the parent can hard-kill it. Only a real kill
        -- leaves the state the abandoned-run sweep exists to resolve: an
        -- in-process exception still runs every finalizer.
        ["--hostbootstrap-harness-abandon-probe", stateRoot, readyPath] ->
            HarnessSpec.runHarnessAbandonProbe stateRoot readyPath
        ["--hostbootstrap-harness-bound-abandon-probe", stateRoot, readyPath] ->
            HarnessSpec.runHarnessBoundAbandonProbe stateRoot readyPath
        -- A provider-shaped child that remains alive after its parent leaves a
        -- run-liveness extent. It must not inherit the lock descriptor.
        ["--hostbootstrap-liveness-inheritance-probe"] ->
            AuthoritySpec.runLivenessInheritanceProbe
        ["--hostbootstrap-recovery-interruption-probe", stateRoot, readyPath, boundary] ->
            HarnessSpec.runRecoveryInterruptionProbe stateRoot readyPath boundary
        ["--hostbootstrap-recovery-interruption-successor", stateRoot, resultPath, boundary] ->
            HarnessSpec.runRecoveryInterruptionSuccessor stateRoot resultPath boundary
        -- A supervisor, and the program it supervises, run as real processes so the journal,
        -- the claims and the liveness lock are observed across a real kill and a real race.
        ("--hostbootstrap-evidence-probe" : mode) -> RunEvidenceSpec.runEvidenceProbe mode
        -- A real child launched through the sealed detached-launch boundary, so
        -- the invocation shape is observed by a process rather than asserted of
        -- a record field (§ HH).
        ("--hostbootstrap-detached-child-probe" : mode) ->
            DetachedSpec.runDetachedChildProbe mode
        ["--hostbootstrap-colima-shipped-owner-probe", directory, pidPath, python] ->
            ColimaSpec.runShippedOwnerProbe directory pidPath python
        ["--hostbootstrap-colima-resolver-fd-limit-probe", root, home] ->
            ColimaSpec.runResolverDescriptorLimitProbe root home
        ("--hostbootstrap-effect-probe" : mode) -> EffectSpec.runEffectProbe mode
        _ | args == shippedCommandEntryArguments -> runShippedCommandEntry
        (probe : _)
            | "--hostbootstrap-" `isPrefixOf` probe -> do
                hPutStrLn stderr ("unrecognized probe: " <> show args)
                exitWith (ExitFailure 97)
        _ -> do
            resetConditionalCompletions
            executable <- getExecutablePath
            provisionInstalledIdentity executable >>= either fail pure
            docTests <- DocValidatorSpec.tests
            -- The suite runs single-threaded because several groups drive
            -- process-global state that has no per-test scope: CLISpec,
            -- ContextSpec, HarnessSpec, and ProjectRootSpec bracket a
            -- 'withCurrentDirectory', and the harness/config ownership
            -- protocols resolve their protected store, data root, and generated
            -- config at paths relative to that working directory. Run
            -- concurrently, one group's chdir is visible to every other group,
            -- so the ownership transactions collide and a bracket's cleanup
            -- resolves a path it no longer owns. Those guards are the behaviour
            -- under test, so the fix is to stop scheduling them against each
            -- other rather than to weaken them. Serial execution preserves
            -- each fixture's process-global environment for its full lifetime.
            --
            -- The manifest is assembled from the same list the runner is given,
            -- so what it counts is what runs. A family that lost a case on this
            -- gate host fails its declared count rather than reporting a smaller
            -- total (§ JJ).
            let suite =
                    [ PortabilitySpec.tests
                    , AuthoritySpec.tests
                    , HandoffSpec.tests
                    , OwnershipObjectSpec.tests
                    , OwnershipManifestSpec.tests
                    , OwnershipSpec.tests
                    , OwnershipShippedSpec.tests
                    , OwnershipPosixSpec.tests
                    , OwnershipWindowsSpec.tests
                    , SessionSpec.tests
                    , BuildAuthoritySpec.tests
                    , ActivationSpec.tests
                    , CLISpec.tests
                    , BudgetSpec.tests
                    , CompileFailSpec.tests
                    , DetachedSpec.tests
                    , EffectSpec.tests
                    , SubstrateSpec.tests
                    , HostToolSpec.tests
                    , EnsureSpec.tests
                    , GuestBootstrapSpec.tests
                    , ColimaSpec.tests
                    , SchemaSpec.tests
                    , SpecIndexSpec.tests
                    , DhallGenSpec.tests
                    , CordonSpec.tests
                    , ProviderSpec.tests
                    , ProviderAliasSpec.tests
                    , ProviderBackendSpec.tests
                    , ProviderReconcileSpec.tests
                    , ProviderCommandSpec.tests
                    , ProviderReportSpec.tests
                    , ProviderResumeSpec.tests
                    , ClusterReconcileSpec.tests
                    , ClusterWorkloadSpec.tests
                    , ClusterCommandSpec.tests
                    , ClusterReportSpec.tests
                    , ClusterResumeSpec.tests
                    , ClusterOwnershipSpec.tests
                    , ClusterBackendSpec.tests
                    , ExposureRelaySpec.tests
                    , ClusterShippedSpec.tests
                    , DataRootSpec.tests
                    , GeneratedConfigSpec.tests
                    , ProjectRootSpec.tests
                    , ProjectPlanSpec.tests
                    , ContextSpec.tests
                    , LifecycleSpec.tests
                    , LifecycleDependencySpec.tests
                    , HarnessSpec.tests
                    , MutationExecutionSpec.tests
                    , RunEvidenceSpec.tests
                    , ResumeSelectionSpec.tests
                    , IncusSpec.tests
                    , IdentityInstallSpec.tests
                    , LimaSpec.tests
                    , Wsl2Spec.tests
                    , WslDiskSpec.tests
                    , WslGlobalWallSpec.tests
                    , WslGlobalWallConfigBytesSpec.tests
                    , WslGlobalWallHostSpec.tests
                    , WslGlobalWallWindowsSpec.tests
                    , LiftContextSpec.tests
                    , LiftSpec.tests
                    , StepSpec.tests
                    , ChainSpec.tests
                    , CheckCodeSpec.tests
                    , ReadinessSpec.tests
                    , ResourceRecordSpec.tests
                    , RecoverySpec.tests
                    , RecoveryInterruptionSpec.tests
                    , RecursiveLifecycleSpec.tests
                    , RecursiveLifecycleSpec.nativeProductionRegistryMigrationCase
                    , RecursiveLifecycleSpec.nativeProductionProviderGroupCase
                    , RecursiveLifecycleSpec.productionSnapshotRearmCase
                    , ReconcileSpec.tests
                    , RegistrySpec.tests
                    , RegistryPlanSpec.tests
                    , RoleLifecycleSpec.tests
                    , ServiceProgramSpec.tests
                    , RoutedServiceSpec.tests
                    , TeardownSpec.tests
                    , docTests
                    ]
            runRegisteredSuite suite

runRegisteredSuite :: [TestTree] -> IO ()
runRegisteredSuite suite = defaultMain (localOption (NumThreads 1) suiteWithCoverage)
  where
    suiteWithCoverage = testGroup "hostbootstrap-core" (CoverageManifest.tests suite : suite)

{- | Which guest answers inside a fixture's instance, by declared role.

The provider client is one program — this executable — so the roles its fixtures
play meet in exactly one place, and a role no suite claims is a refusal rather
than a silent success.
-}
fakeProviderGuest :: FakeProvider.GuestHandler
fakeProviderGuest root name role argv
    | role == "prepared-alias" = FakeProvider.aliasGuest root name role argv
    | role == "backend" || role == "lima" = ProviderBackendSpec.backendGuest root name role argv
    | otherwise = pure (RawProviderFailure ("unknown provider fixture role " <> role))
