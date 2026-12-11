{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}

module ClusterWorkloadSpec (tests) where

import qualified ClusterReconcileSpec
import Control.Monad (forM_, when)
import qualified Data.ByteString.Char8 as ByteString
import Data.Foldable (find)
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.List (isPrefixOf)
import qualified Data.Text as Text
import qualified FakeCluster
import HostBootstrap.Cluster.Backend (
    describeChartWorkloadEffect,
    resolvedExposureClusterGeneration,
    resolvedExposureHostPort,
    resolvedExposureListenAddress,
    resolvedExposureOwnershipOperation,
    resolvedExposureRelayIdentity,
    resolvedExposureScope,
    resolvedExposureService,
    runChartWorkloadCall,
    runChartWorkloadCleanupCall,
    runVerifiedChartWorkloadCleanupCall,
    withFreshClusterRuntimeDependency,
    withPreparedActivatedChartWorkload,
    withResolvedExposures,
 )
import HostBootstrap.Cluster.Budget (BudgetPartition, PlannedWorkloadSet)
import HostBootstrap.Cluster.Lifecycle (ClusterDriver (KindDriver), ClusterPlan (..))
import HostBootstrap.Cluster.Reconcile (ClusterReadiness, clusterReadinessProbe, withClusterReadinessResourceHandle)
import HostBootstrap.Cluster.Workload.Binding (ChartWorkloadBinding, withMatchingChartWorkloadDeclaration)
import HostBootstrap.Lifecycle.Execution (StepExecution)
import qualified HostBootstrap.Network as Network
import HostBootstrap.Network.Port (portNumber)
import qualified HostBootstrap.ProjectPlan as ProjectPlan
import HostBootstrap.Reconcile (
    BackendReconcileObservation (BackendForeign),
    ChangeView (..),
    ChangedKind (..),
    FailureDetail (..),
    ForeignObservation (..),
    ReconcileError (..),
    ReconcileResult,
    RecoveryDisposition (DoNotRetry, ReprobeBeforeRetry),
    completeReconcile,
    verifyProjectChartResourceRecordBundle,
    withPreparedChartWorkloadOperation,
    withReconcileResult,
 )
import PrepareFixture (describedGateFor)
import System.Directory (listDirectory)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))
import qualified TestResourceRecord
import Unsafe.Coerce (unsafeCoerce)

tests :: TestTree
tests =
    testGroup
        "ClusterWorkloadSpec"
        [ testCase "an exact stable declaration installs its chart" $ do
            first <- runExact Nothing
            first @?= Right (Changed Created)
            second <- runExact Nothing
            second @?= Right (Changed Created)
        , testCase "canonical values are checked before Helm is invoked" $ do
            (result, markers) <- prepareRunMarkers "different\n" Nothing
            result @?= Left (Failure (FailureDetail "prepare chart workload" "canonical values bytes differ from the admitted digest" DoNotRetry))
            markers @?= []
        , testCase "an incomplete Helm 4 install result is refused" $ do
            result <- runArmed FakeCluster.armHelmMalformed
            result @?= Left (Failure (FailureDetail "reconcile resource" "Helm returned an unrecognized successful result" ReprobeBeforeRetry))
        , testCase "the prior Helm install phrase still settles a first install" $ do
            result <- runArmed FakeCluster.armHelmLegacyInstall
            result @?= Right (Changed Created)
        , testCase "rollout refusal prevents a successful settlement" $ do
            result <- runArmed FakeCluster.armRolloutRefusal
            result @?= Left (Failure (FailureDetail "reconcile resource" "deployment did not become ready\n" ReprobeBeforeRetry))
        , testCase "a reported no-op without prior proof settles conservatively as repaired" $ do
            result <- runArmed FakeCluster.armHelmNoChanges
            result @?= Right (Changed Repaired)
        , testCase "cleanup removes the exact settled release and converges over absence" $ do
            result <- cleanupCase Nothing
            result @?= Right ((), ())
        , testCase "cleanup refuses an unrecognized successful uninstall" $ do
            result <- cleanupCase (Just FakeCluster.armHelmCleanupMalformed)
            result @?= Left (Failure (FailureDetail "cleanup chart workload" "Helm returned an unrecognized uninstall result" ReprobeBeforeRetry))
        , testCase "cleanup refuses a failed uninstall, a lingering release and an unreadable status" $ do
            let refusedWith arm reason = do
                    result <- cleanupCase (Just arm)
                    case result of
                        Left (Failure (FailureDetail operation detail _)) -> do
                            operation @?= "cleanup chart workload"
                            assertBool ("expected " <> reason <> ", got " <> show detail) (Text.pack reason `Text.isInfixOf` detail)
                        other -> assertFailure ("expected a cleanup refusal, got " <> show other)
            refusedWith FakeCluster.armHelmUninstallFails "uninstall failed"
            refusedWith FakeCluster.armHelmStatusStuck "Helm still reports the release after uninstall"
            refusedWith FakeCluster.armHelmStatusError "connection refused"
        , testCase "a Helm release with no ownership label is refused and never upgraded" $ do
            (result, release, commands) <- foreignReleaseRun Nothing
            result @?= Left (foreignReleaseRefusal release)
            assertBool ("Helm upgraded a foreign release: " <> show commands) (not (any ("upgrade" `isPrefixOf`) commands))
        , testCase "a Helm release carrying another ownership identity is refused and never upgraded" $ do
            (result, release, commands) <- foreignReleaseRun (Just "hostbootstrap.io/chart-owner=another-identity")
            result @?= Left (foreignReleaseRefusal release)
            assertBool ("Helm upgraded a foreign release: " <> show commands) (not (any ("upgrade" `isPrefixOf`) commands))
        , testCase "a Helm release carrying this chart resource's identity keeps the conservative upgrade settlement" $ do
            outcome <- withSettling $ \settle root _release -> do
                first <- settle canonicalValues
                second <- settle canonicalValues
                commands <- FakeCluster.recordedHelmCommands root
                pure (Right (first, second, length (filter ("upgrade" `isPrefixOf`) commands)))
            outcome @?= (Right (Right (Changed Created), Right (Changed Repaired), 2) :: Either ReconcileError (Either ReconcileError ChangeView, Either ReconcileError ChangeView, Int))
        , testCase "an activation revision that is not a canonical SHA-256 basename is refused before Helm" $
            forM_ ["../x", Text.replicate 64 "A", Text.replicate 63 "a"] $ \badRevision -> do
                outcome <- ClusterReconcileSpec.withChartWorkloadFixture $ \plan cluster chart workloads partition execution readiness _exposures _backend root -> do
                    let planDigest = ProjectPlan.stablePlanSnapshotDigest (ProjectPlan.renderSnapshot plan)
                    gate <- describedGateFor planDigest (describeChartWorkloadEffect chart (ByteString.pack canonicalValues) (Just activationRevision))
                    refused <- withPreparedActivatedChartWorkload (bindingOf chart cluster workloads partition) chart cluster readiness execution (ByteString.pack canonicalValues) badRevision gate (const ())
                    commands <- FakeCluster.recordedHelmCommands root
                    pure (Right (refused, commands))
                outcome
                    @?= Right
                        ( Left (Failure (FailureDetail "prepare chart workload" "activation revision is not a canonical SHA-256 basename" DoNotRetry))
                        , []
                        )
        , testCase "a cluster resource other than the declaration's is refused before Helm" $ do
            outcome <- ClusterReconcileSpec.withChartWorkloadFixture $ \plan cluster chart workloads partition execution readiness _exposures _backend root -> do
                let planDigest = ProjectPlan.stablePlanSnapshotDigest (ProjectPlan.renderSnapshot plan)
                    providerNode = find ((== "core:deploy-vm") . ProjectPlan.operationKeyText . ProjectPlan.plannedStepOperationKey) (ProjectPlan.forward plan)
                gate <- describedGateFor planDigest (describeChartWorkloadEffect chart (ByteString.pack canonicalValues) (Just activationRevision))
                case providerNode of
                    Nothing -> assertFailure "the chart fixture has no provider node"
                    Just node ->
                        case ProjectPlan.withPlannedResourceOfKind plan ProjectPlan.ProviderResourceKind (ProjectPlan.plannedStepOperationKey node) $ \provider ->
                            withPreparedActivatedChartWorkload (bindingOf chart cluster workloads partition) chart (unsafeCoerce provider) readiness execution (ByteString.pack canonicalValues) activationRevision gate (const ()) of
                            Left failure -> assertFailure ("the provider resource did not project: " <> show failure)
                            Right run -> do
                                refused <- run
                                commands <- FakeCluster.recordedHelmCommands root
                                pure (Right (refused, commands))
            outcome
                @?= Right
                    ( Left (Failure (FailureDetail "prepare chart workload" "chart declaration names another cluster resource" DoNotRetry))
                    , []
                    )
        , testCase "a foreign chart release cannot be cleaned up" $ do
            outcome <- ClusterReconcileSpec.withChartWorkloadFixture $ \plan _cluster chart _workloads _partition _execution readiness _exposures backend root -> do
                let planDigest = ProjectPlan.stablePlanSnapshotDigest (ProjectPlan.renderSnapshot plan)
                    described = describeChartWorkloadEffect chart (ByteString.pack canonicalValues) (Just activationRevision)
                digest <- case described of
                    Right (_, _, callDigest) -> pure callDigest
                    Left failure -> assertFailure ("the chart effect did not describe: " <> show failure)
                gate <- describedGateFor planDigest described
                foreignSettled <-
                    withClusterReadinessResourceHandle readiness $ \clusterHandle ->
                        withPreparedChartWorkloadOperation chart clusterHandle (clusterReadinessProbe readiness) digest Nothing gate $ \_ handle prepared sealed ->
                            completeReconcile handle prepared sealed (BackendForeign 1 (ForeignObservation "foreign-release" "the release is not this chart resource's"))
                case foreignSettled of
                    Right (Right foreignResult) -> do
                        cleaned <- runChartWorkloadCleanupCall backend chart foreignResult
                        commands <- FakeCluster.recordedHelmCommands root
                        pure (Right (cleaned, commands))
                    other -> assertFailure ("the foreign settlement was not produced: " <> either show (either show (const "settled")) other)
            outcome
                @?= Right
                    ( Left (Failure (FailureDetail "prepare chart workload cleanup" "a foreign chart release cannot be cleaned up" DoNotRetry))
                    , []
                    )
        , testCase "the verified-bundle teardown uninstalls the planned release once and converges over absence" $ do
            (first, second, uninstalls, expected, _commands) <- verifiedBundleCleanup True
            first @?= Right ()
            second @?= Right ()
            length expected @?= 1
            uninstalls @?= expected
        , testCase "a non-managed verified bundle cleans up nothing and runs no Helm command" $ do
            (first, second, uninstalls, _expected, commands) <- verifiedBundleCleanup False
            first @?= Right ()
            second @?= Right ()
            uninstalls @?= []
            commands @?= []
        , testCase "successor readiness refuses a replayed nonce" $ do
            refused <- runtimeRefusal "runtime://cluster/fixture" "fixture-readiness-nonce"
            refused @?= Right ()
        , testCase "successor readiness refuses a mismatched route" $ do
            refused <- runtimeRefusal "runtime://cluster/another" "fresh-nonce"
            refused @?= Right ()
        , testCase "a foreign producer gate is refused before any relay is created" $ do
            outcome <- ClusterReconcileSpec.withForeignGateChartFixture $ \root failure -> do
                case failure of
                    Failure detail ->
                        assertBool
                            ("expected the foreign plan refusal, got " <> show detail)
                            ("the producer gate names another plan" `Text.isInfixOf` Text.pack (show detail))
                    other -> assertFailure ("expected a registration refusal, got " <> show other)
                FakeCluster.readRelays root >>= (@?= [])
                mutations <- FakeCluster.recordedClusterMutations root
                assertBool ("a relay was created before the refusal: " <> show mutations) ("relay-create" `notElem` mutations)
                pure (Right ())
            outcome @?= Right ()
        , testCase "successor recovery returns freshly inspected exact exposures" $ do
            recovered <-
                ClusterReconcileSpec.withChartWorkloadFixture $ \_plan _cluster _chart _workloads _partition _execution _readiness exposures _backend root -> do
                    held <- FakeCluster.readRelays root
                    pure $ Right $ (,) held $ withResolvedExposures exposures $ map $ \exposure ->
                        ( resolvedExposureService exposure
                        , Network.scopeNameOf (resolvedExposureScope exposure)
                        , resolvedExposureListenAddress exposure
                        , resolvedExposureHostPort exposure
                        , resolvedExposureRelayIdentity exposure
                        , resolvedExposureClusterGeneration exposure
                        , resolvedExposureOwnershipOperation exposure
                        )
            case recovered of
                Right (held, [(service, scope, address, port, relay, generation, operation)]) -> do
                    service @?= "registry"
                    scope @?= Network.HostLocal
                    address @?= "127.0.0.1"
                    portNumber port @?= 41000
                    map (Text.pack . FakeCluster.relayIdentity) held @?= [relay]
                    map FakeCluster.relayMappings held @?= [[(20000, "127.0.0.1", 41000)]]
                    assertBool "the recovered exposure lacks runtime identity" (not (Text.null relay) && generation > 0 && not (Text.null operation))
                Right (_, mappings) -> assertFailure ("unexpected recovered mappings: " <> show mappings)
                Left refusal -> assertFailure (show refusal)
        , testCase "successor readiness refuses a replacement relay identity" $
            relayRewriteRefusal $ \relays ->
                [relay{FakeCluster.relayIdentity = Text.unpack (Text.replicate 64 "b")} | relay <- relays]
        , testCase "successor readiness refuses a changed relay mapping" $
            relayRewriteRefusal $ \relays ->
                [relay{FakeCluster.relayMappings = [(listener, address, port + 10) | (listener, address, port) <- FakeCluster.relayMappings relay]} | relay <- relays]
        ]

{- | A fresh successor passes on the untouched relay, then the same call refuses
after the relay is rewritten, and its continuation does not run.
-}
relayRewriteRefusal :: ([FakeCluster.FakeRelay] -> [FakeCluster.FakeRelay]) -> IO ()
relayRewriteRefusal rewrite = do
    ran <- newIORef False
    outcome <- ClusterReconcileSpec.withChartWorkloadFixture $ \_plan cluster _chart _workloads _partition execution _readiness _exposures _backend root -> do
        let attempt nonce =
                withFreshClusterRuntimeDependency execution "fixture-chart-successor" cluster "core:deploy-kind" "runtime://cluster/fixture" 1 nonce (\_ _ -> writeIORef ran True)
        baseline <- attempt "baseline-nonce"
        case baseline of
            Right continuation -> continuation
            Left failure -> assertFailure ("the untouched relay was refused: " <> show failure)
        readIORef ran >>= assertBool "the baseline continuation did not run"
        writeIORef ran False
        FakeCluster.readRelays root >>= FakeCluster.writeRelays root . rewrite
        rewritten <- attempt "rewrite-nonce"
        case rewritten of
            Left (Failure _) -> pure (Right ())
            other -> assertFailure ("expected a refusal after the relay was rewritten, got " <> either show (const "an admitted continuation") other)
    outcome @?= Right ()
    readIORef ran >>= (@?= False)

runtimeRefusal :: Text.Text -> Text.Text -> IO (Either ReconcileError ())
runtimeRefusal route nonce =
    ClusterReconcileSpec.withChartWorkloadFixture $ \_plan cluster _chart _workloads _partition execution _readiness _exposures _backend _root -> do
        result <- withFreshClusterRuntimeDependency execution "fixture-chart-successor" cluster "core:deploy-kind" route 1 nonce (\_ _ -> ())
        case result of
            Left (Failure _) -> pure (Right ())
            other -> assertFailure ("expected runtime dependency refusal, got " <> show other) >> pure (Right ())

runExact :: Maybe proof -> IO (Either ReconcileError ChangeView)
runExact _ = prepareRun canonicalValues Nothing

runArmed :: (FilePath -> IO ()) -> IO (Either ReconcileError ChangeView)
runArmed arm =
    prepareRun canonicalValues (Just arm)

canonicalValues :: String
canonicalValues = "apiVersion: v1\n"

-- | A canonical activation revision: the lowercase SHA-256 basename the deployed service is installed under.
activationRevision :: Text.Text
activationRevision = Text.replicate 64 "a"

prepareRun :: String -> Maybe (FilePath -> IO ()) -> IO (Either ReconcileError ChangeView)
prepareRun values arming = fst <$> prepareRunMarkers values arming

-- | The settled change, and the Helm release markers present after the attempt.
prepareRunMarkers :: String -> Maybe (FilePath -> IO ()) -> IO (Either ReconcileError ChangeView, [FilePath])
prepareRunMarkers values arming =
    unwrap
        =<< ClusterReconcileSpec.withChartWorkloadFixture
            ( \plan cluster chart workloads partition execution readiness _exposures _backend root -> do
                maybe (pure ()) ($ root) arming
                result <- settleChart (bindingOf chart cluster workloads partition) plan cluster chart execution readiness values
                markers <- releaseMarkers root
                pure (Right (result, markers))
            )

-- | Run the fixture's forward attempt as many times as the consumer asks, with its Helm root.
withSettling :: ((String -> IO (Either ReconcileError ChangeView)) -> FilePath -> Text.Text -> IO (Either ReconcileError result)) -> IO (Either ReconcileError result)
withSettling use =
    ClusterReconcileSpec.withChartWorkloadFixture $ \plan cluster chart workloads partition execution readiness _exposures _backend root ->
        let (release, _namespace, _key) = ProjectPlan.chartWorkloadReverseIdentity chart
         in use (settleChart (bindingOf chart cluster workloads partition) plan cluster chart execution readiness) root release

foreignReleaseRun :: Maybe String -> IO (Either ReconcileError ChangeView, Text.Text, [String])
foreignReleaseRun label =
    unwrap
        =<< ClusterReconcileSpec.withChartWorkloadFixture
            ( \plan cluster chart workloads partition execution readiness _exposures _backend root -> do
                let (release, _namespace, _key) = ProjectPlan.chartWorkloadReverseIdentity chart
                FakeCluster.armHelmExistingRelease root (Text.unpack release) label
                result <- settleChart (bindingOf chart cluster workloads partition) plan cluster chart execution readiness canonicalValues
                commands <- FakeCluster.recordedHelmCommands root
                pure (Right (result, release, commands))
            )

-- | What the successor settles for a release that exists without this chart resource's identity.
foreignReleaseRefusal :: Text.Text -> ReconcileError
foreignReleaseRefusal release =
    Failure
        ( FailureDetail
            "reconcile resource"
            ("foreign Helm release " <> release <> " exists without this chart resource's ownership label")
            DoNotRetry
        )

-- | The binding the fixture's declaration matches; the fixture derives its set and partition from that declaration.
bindingOf ::
    ProjectPlan.ChartWorkloadResource scope planId chartId chartFrame ->
    ProjectPlan.PlannedResource scope planId clusterId ProjectPlan.ClusterResource clusterFrame ->
    PlannedWorkloadSet scope planId workloadSetId ->
    BudgetPartition scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId ->
    ChartWorkloadBinding scope planId chartId clusterId
bindingOf chart cluster workloads partition =
    either (error . Text.unpack) id (withMatchingChartWorkloadDeclaration chart cluster workloads partition id)

unwrap :: Either ReconcileError result -> IO result
unwrap = either (assertFailure . show) pure

resultView :: Either ReconcileError (ReconcileResult scope planId resourceId resource phase) -> Either ReconcileError ChangeView
resultView = fmap (\result -> withReconcileResult result (\_ _ change -> change) (\_ _ -> error "chart workload unexpectedly became foreign"))

releaseMarkers :: FilePath -> IO [FilePath]
releaseMarkers root = filter (isPrefixOf "helm-release-") <$> listDirectory root

{- | Describe, gate, prepare, and run one forward attempt through the sole public
preparer, which requires the canonical activation revision.
-}
settleChart ::
    ChartWorkloadBinding scope planId chartId clusterId ->
    ProjectPlan.ProjectPlan scope specDigest planId configId cfg ->
    ProjectPlan.PlannedResource scope planId clusterId ProjectPlan.ClusterResource clusterFrame ->
    ProjectPlan.ChartWorkloadResource scope planId chartId chartFrame ->
    StepExecution scope planId ->
    ClusterReadiness scope planId clusterId clusterPhase ->
    String ->
    IO (Either ReconcileError ChangeView)
settleChart binding plan cluster chart execution readiness values = do
    let planDigest = ProjectPlan.stablePlanSnapshotDigest (ProjectPlan.renderSnapshot plan)
    gate <- describedGateFor planDigest (describeChartWorkloadEffect chart (ByteString.pack canonicalValues) (Just activationRevision))
    prepared <-
        withPreparedActivatedChartWorkload
            binding
            chart
            cluster
            readiness
            execution
            (ByteString.pack values)
            activationRevision
            gate
            (runChartWorkloadCall Nothing)
    case prepared of
        Left failure -> pure (Left failure)
        Right action -> resultView <$> action

cleanupCase :: Maybe (FilePath -> IO ()) -> IO (Either ReconcileError ((), ()))
cleanupCase arming =
    ClusterReconcileSpec.withChartWorkloadFixture $ \plan cluster chart workloads partition execution readiness _exposures backend root -> do
        let planDigest = ProjectPlan.stablePlanSnapshotDigest (ProjectPlan.renderSnapshot plan)
        gate <- describedGateFor planDigest (describeChartWorkloadEffect chart (ByteString.pack canonicalValues) (Just activationRevision))
        prepared <-
            withPreparedActivatedChartWorkload
                (bindingOf chart cluster workloads partition)
                chart
                cluster
                readiness
                execution
                (ByteString.pack canonicalValues)
                activationRevision
                gate
                (runChartWorkloadCall Nothing)
        case prepared of
            Left failure -> pure (Left failure)
            Right runForward -> do
                forward <- runForward
                case forward of
                    Left failure -> pure (Left failure)
                    Right settlement -> do
                        maybe (pure ()) ($ root) arming
                        releaseMarkers root >>= \markers -> assertBool "the settled release is not installed before cleanup" (length markers == 1)
                        first <- runChartWorkloadCleanupCall backend chart settlement
                        case first of
                            Left failure -> pure (Left failure)
                            Right () -> do
                                releaseMarkers root >>= \markers -> assertBool ("cleanup returned without uninstalling: " ++ show markers) (null markers)
                                second <- runChartWorkloadCleanupCall backend chart settlement
                                pure ((\() -> ((), ())) <$> second)

{- | The teardown entry a reverse command runs on a verified record bundle: a
managed bundle uninstalls the planned release (once, then converging over its
absence), and a released bundle runs no Helm command at all.
-}
verifiedBundleCleanup :: Bool -> IO (Either ReconcileError (), Either ReconcileError (), [String], [String], [String])
verifiedBundleCleanup owned =
    unwrap
        =<< ClusterReconcileSpec.withChartWorkloadFixture
            ( \plan cluster chart workloads partition execution readiness _exposures _backend root -> do
                when owned $
                    settleChart (bindingOf chart cluster workloads partition) plan cluster chart execution readiness canonicalValues >>= (@?= Right (Changed Created))
                self <- FakeCluster.prepareFixtureExecutables root
                let cfg = ClusterReconcileSpec.clusterClientHostConfig self
                    clusterPlan = ClusterPlan{clusterName = "fixture", dataPath = root, derivedStatePath = root, clusterDriver = KindDriver, clusterConfigFile = Nothing, clusterNodeSuffixes = []}
                    planDigest = ProjectPlan.stablePlanSnapshotDigest (ProjectPlan.renderSnapshot plan)
                    resourceKey = ProjectPlan.chartWorkloadResourceKey chart
                    (release, namespace, _key) = ProjectPlan.chartWorkloadReverseIdentity chart
                bytes <-
                    either
                        (assertFailure . Text.unpack)
                        pure
                        (TestResourceRecord.renderResourceRecordBundleKernel planDigest (ProjectPlan.chartWorkloadResourceFrame chart) resourceKey 1 resourceKey 1 "provisioned" "adapter-v1" owned)
                bundle <- either (assertFailure . show) pure (verifyProjectChartResourceRecordBundle plan chart bytes)
                first <- runVerifiedChartWorkloadCleanupCall cfg clusterPlan chart bundle
                second <- runVerifiedChartWorkloadCleanupCall cfg clusterPlan chart bundle
                uninstalls <- FakeCluster.recordedHelmUninstalls root
                commands <- FakeCluster.recordedHelmCommands root
                pure (Right (first, second, uninstalls, [Text.unpack release <> " " <> Text.unpack namespace], commands))
            )
