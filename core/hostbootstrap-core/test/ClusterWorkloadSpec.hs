{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}

module ClusterWorkloadSpec (tests) where

import qualified ClusterReconcileSpec
import qualified Data.ByteString.Char8 as ByteString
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
    withFreshClusterRuntimeDependency,
    withPreparedChartWorkload,
    withResolvedExposures,
 )
import qualified HostBootstrap.Network as Network
import HostBootstrap.Network.Port (portNumber)
import qualified HostBootstrap.ProjectPlan as ProjectPlan
import HostBootstrap.Reconcile (
    ChangeView (..),
    ChangedKind (..),
    FailureDetail (..),
    ReconcileError (..),
    ReconcileResult,
    withReconcileResult,
 )
import Data.List (isPrefixOf)
import PrepareFixture (describedGateFor)
import System.Directory (listDirectory)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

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
            result <- prepareRun "different\n" Nothing
            case result of
                Left (Failure _) -> pure ()
                other -> assertFailure ("expected values refusal, got " <> show other)
        , testCase "an incomplete Helm 4 install result is refused" $ do
            result <- runArmed FakeCluster.armHelmMalformed
            case result of
                Left (Failure _) -> pure ()
                other -> assertFailure ("expected malformed-output failure, got " <> show other)
        , testCase "the prior Helm install phrase still settles a first install" $ do
            result <- runArmed FakeCluster.armHelmLegacyInstall
            result @?= Right (Changed Created)
        , testCase "rollout refusal prevents a successful settlement" $ do
            result <- runArmed FakeCluster.armRolloutRefusal
            case result of
                Left (Failure _) -> pure ()
                other -> assertFailure ("expected rollout failure, got " <> show other)
        , testCase "a reported no-op without prior proof settles conservatively as repaired" $ do
            result <- runArmed FakeCluster.armHelmNoChanges
            result @?= Right (Changed Repaired)
        , testCase "cleanup removes the exact settled release and converges over absence" $ do
            result <- cleanupCase Nothing
            result @?= Right ((), ())
        , testCase "cleanup refuses an unrecognized successful uninstall" $ do
            result <- cleanupCase (Just FakeCluster.armHelmCleanupMalformed)
            case result of
                Left (Failure _) -> pure ()
                other -> assertFailure ("expected cleanup-output failure, got " <> show other)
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
        , testCase "successor readiness refuses a replayed nonce" $ do
            refused <- runtimeRefusal "runtime://cluster/fixture" "fixture-readiness-nonce"
            refused @?= Right ()
        , testCase "successor readiness refuses a mismatched route" $ do
            refused <- runtimeRefusal "runtime://cluster/another" "fresh-nonce"
            refused @?= Right ()
        , testCase "successor recovery returns freshly inspected exact exposures" $ do
            recovered <-
                ClusterReconcileSpec.withChartWorkloadFixture $ \_plan _cluster _chart _workloads _partition _execution _readiness exposures _backend _root ->
                    pure $ Right $ withResolvedExposures exposures $ map $ \exposure ->
                        ( resolvedExposureService exposure
                        , Network.scopeNameOf (resolvedExposureScope exposure)
                        , resolvedExposureListenAddress exposure
                        , resolvedExposureHostPort exposure
                        , resolvedExposureRelayIdentity exposure
                        , resolvedExposureClusterGeneration exposure
                        , resolvedExposureOwnershipOperation exposure
                        )
            case recovered of
                Right [(service, scope, address, port, relay, generation, operation)] -> do
                    service @?= "registry"
                    scope @?= Network.HostLocal
                    address @?= "127.0.0.1"
                    assertBool "the recovered host port was not runtime-selected" (portNumber port /= 30500)
                    assertBool "the recovered exposure lacks runtime identity" (not (Text.null relay) && generation > 0 && not (Text.null operation))
                Right mappings -> assertFailure ("unexpected recovered mappings: " <> show mappings)
                Left refusal -> assertFailure (show refusal)
        ]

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

prepareRun :: String -> Maybe (FilePath -> IO ()) -> IO (Either ReconcileError ChangeView)
prepareRun values arming =
    ClusterReconcileSpec.withChartWorkloadFixture $ \plan cluster chart _workloads _partition execution readiness _exposures _backend root -> do
        let planDigest = ProjectPlan.stablePlanSnapshotDigest (ProjectPlan.renderSnapshot plan)
        gate <- describedGateFor planDigest (describeChartWorkloadEffect chart (ByteString.pack canonicalValues) Nothing)
        maybe (pure ()) ($ root) arming
        prepared <-
            withPreparedChartWorkload
                chart
                cluster
                readiness
                execution
                (ByteString.pack values)
                gate
                (runChartWorkloadCall Nothing)
        case prepared of
            Left failure -> pure (Left failure)
            Right action -> resultView <$> action

resultView :: Either ReconcileError (ReconcileResult scope planId resourceId resource phase) -> Either ReconcileError ChangeView
resultView = fmap (\result -> withReconcileResult result (\_ _ change -> change) (\_ _ -> error "chart workload unexpectedly became foreign"))

releaseMarkers :: FilePath -> IO [FilePath]
releaseMarkers root = filter (isPrefixOf "helm-release-") <$> listDirectory root

cleanupCase :: Maybe (FilePath -> IO ()) -> IO (Either ReconcileError ((), ()))
cleanupCase arming =
    ClusterReconcileSpec.withChartWorkloadFixture $ \plan cluster chart _workloads _partition execution readiness _exposures backend root -> do
        let planDigest = ProjectPlan.stablePlanSnapshotDigest (ProjectPlan.renderSnapshot plan)
        gate <- describedGateFor planDigest (describeChartWorkloadEffect chart (ByteString.pack canonicalValues) Nothing)
        prepared <-
            withPreparedChartWorkload
                chart
                cluster
                readiness
                execution
                (ByteString.pack canonicalValues)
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
