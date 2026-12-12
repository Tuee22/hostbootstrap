{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}

module ClusterReconcileSpec (tests, FixtureScope, withClusterFixtureM, withClusterFixtureContextM, withClusterPlanFixtureM, withNvkindClusterFixtureM, withHarnessClusterFixtureM, withPlannedClusterFixture, withChartWorkloadFixture, withForeignGateChartFixture, withAppliedFixtureCordon, clusterClientHostConfig) where

import Control.Monad (forM, forM_)
import qualified Data.ByteString.Char8 as ByteStringChar8
import Data.Foldable (find)
import Data.IORef (readIORef, writeIORef)
import Data.List (isPrefixOf, isSuffixOf)
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.Map.Strict as Map
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64)
import qualified FakeCluster
import qualified Fixture
import HostBootstrap.Cluster.Backend
import HostBootstrap.Cluster.Budget
import HostBootstrap.Cluster.Cordon (
    QuantityError,
    budgetCpu,
    budgetMemoryBytes,
    budgetStorageBytes,
    mkResourceBudget,
    renderQuantityError,
 )
import HostBootstrap.Cluster.Lifecycle (
    ClusterDriver (..),
    ClusterPackageError (..),
    mkPlanExposureIntent,
    planOwnedClusterConfigBase,
    planOwnedClusterConfigDriver,
    planOwnedClusterDriver,
    planOwnedClusterDurableRoot,
    planOwnedClusterName,
    withPlanOwnedCluster,
    withPlanOwnedClusterConfig,
    withPlanOwnedClusterPreparation,
 )
import HostBootstrap.Cluster.Reconcile
import HostBootstrap.Config.Vocab (Harness, Production)
import qualified HostBootstrap.Context as Context
import HostBootstrap.Handoff (childConfigDigest)
import HostBootstrap.HostConfig (HostConfig (..))
import HostBootstrap.HostTool (AbsExe, HostTool (Docker, Helm, Kind, Kubectl, Nvkind), mkAbsExe)
import qualified HostBootstrap.Lifecycle.Dependency.Internal as Dependency
import qualified HostBootstrap.Lifecycle.Execution as Execution
import qualified HostBootstrap.Lifecycle.Execution.Core as ExecutionCore (newResourceCarrierCore, newStepRuntimeCore, resourceCarrierCoreRefs)
import HostBootstrap.Lifecycle.Prepared (PreparedGate)
import HostBootstrap.Lift (localContext)
import HostBootstrap.Network.Port (portNumber)
import qualified HostBootstrap.ProjectPlan as ProjectPlan
import HostBootstrap.Protected (
    Expectation (ExpectVersion),
    ProtectedRecord (protectedRecordVersion),
    RecordKey,
    compareAndDeleteProtectedRecord,
    listProtectedRecords,
    openProtectedStore,
    readProtectedRecord,
    withProtectedEntry,
 )
import HostBootstrap.Reconcile
import HostBootstrap.Step
import HostBootstrap.Substrate (Arch (Arm64), Substrate (..), SubstrateName (LinuxCpu))
import HostBootstrap.Substrate.Provider.Backend
import HostBootstrap.Substrate.Provider.Reconcile
import PrepareFixture (assertPackageGateCommitment, describedGateFor, reservationGateFor)
import System.Directory (canonicalizePath, createDirectory)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

type FixtureScope = Production Fixture.FixtureProject

gib :: Integer
gib = 1024 ^ (3 :: Integer)

exactResources :: Fixture.Resources
exactResources = Fixture.Resources 8 "16GiB" "100GiB"

selectExactResources :: Fixture.ProjectConfig scope -> Fixture.ProjectConfig scope
selectExactResources value = value{Fixture.resources = exactResources}

type ClusterPreparedConsumer summary =
    forall projectId specDigest planId configId clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion.
    PreparedClusterReconcile
        (Production projectId)
        specDigest
        planId
        configId
        Fixture.ProjectConfig
        clusterId
        clusterFrame
        providerId
        providerFrame
        budgetId
        provider
        capabilityId
        wallSpecId
        workloadSetId
        partitionId
        operationKey
        callDigest
        attempt
        journalVersion ->
    IO (Either ReconcileError summary)

type ClusterPlanPreparedConsumer summary =
    forall projectId specDigest planId configId clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion.
    ProjectPlan.ProjectPlan
        (Production projectId)
        specDigest
        planId
        configId
        Fixture.ProjectConfig ->
    PreparedClusterReconcile
        (Production projectId)
        specDigest
        planId
        configId
        Fixture.ProjectConfig
        clusterId
        clusterFrame
        providerId
        providerFrame
        budgetId
        provider
        capabilityId
        wallSpecId
        workloadSetId
        partitionId
        operationKey
        callDigest
        attempt
        journalVersion ->
    IO (Either ReconcileError summary)

type ChartWorkloadFixtureConsumer summary =
    forall projectId specDigest planId configId clusterId clusterFrame chartId chartFrame budgetId capabilityId wallSpecId workloadSetId partitionId readinessPhase.
    ProjectPlan.ProjectPlan (Production projectId) specDigest planId configId Fixture.ProjectConfig ->
    PlannedResource (Production projectId) planId clusterId ClusterResource clusterFrame ->
    ProjectPlan.ChartWorkloadResource (Production projectId) planId chartId chartFrame ->
    PlannedWorkloadSet (Production projectId) planId workloadSetId ->
    BudgetPartition (Production projectId) planId budgetId LimaProvider capabilityId wallSpecId workloadSetId partitionId ->
    Execution.StepExecution (Production projectId) planId ->
    ClusterReadiness (Production projectId) planId clusterId readinessPhase ->
    ResolvedExposureSet (Production projectId) planId clusterId ->
    StrongClusterBackend ->
    FilePath ->
    IO (Either ReconcileError summary)

type HarnessClusterPreparedConsumer summary =
    forall projectId runId specDigest planId configId clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion.
    PreparedClusterReconcile
        (Harness projectId runId)
        specDigest
        planId
        configId
        Fixture.ProjectConfig
        clusterId
        clusterFrame
        providerId
        providerFrame
        budgetId
        provider
        capabilityId
        wallSpecId
        workloadSetId
        partitionId
        operationKey
        callDigest
        attempt
        journalVersion ->
    IO (Either ReconcileError summary)

tests :: TestTree
tests = testGroup "ClusterReconcileSpec" (commitmentCases <> apiReadinessRefusalCases <> packageCases <> configBinderCases <> inFrameReconcileCases)

commitmentCases :: [TestTree]
commitmentCases =
    [ testCase "registered cluster package retains its prepared gate commitment" $ do
        outcome <- withChartWorkloadFixture $ \_ _ _ _ _ _ _ _ _ _ -> pure (Right ())
        outcome @?= Right ()
    ]

-- These cases apply the actual pure refusal classifier; no provider is substituted.
apiReadinessRefusalCases :: [TestTree]
apiReadinessRefusalCases =
    [ testCase "API-not-ready retains its diagnostic and requires a fresh probe" $
        clusterApiNotReadyRefusal "cluster-key" "managed-id" "managed-id" "Unauthorized"
            @?= Failure
                (FailureDetail "settle cluster readiness" "the managed cluster API is not ready: managed-id: Unauthorized" ReprobeBeforeRetry)
    , testCase "API-not-ready cannot turn a replacement into this plan's readiness" $
        clusterApiNotReadyRefusal "cluster-key" "managed-id" "replacement-id" "Unauthorized"
            @?= Conflict
                (ConflictDetail "cluster-key" "control-plane identity=managed-id" "control-plane identity=replacement-id" "a same-named replacement is not readiness evidence for this plan")
    ]

{- | Preparation and projection: what the plan hands the backend.

These read the exact package the plan projects and reach no cluster spec, so
they hold as ordinary static assertions on every supported outer host
realization (§ JJ).
-}
packageCases :: [TestTree]
packageCases =
    [ testCase "preparation projects the complete exact cluster package" $ do
        outcome <- withClusterPlanFixtureM $ \plan prepared ->
            case packageSummary prepared of
                Left refusal -> pure (Left refusal)
                Right (name, stateDirectory, durableRoot, placement, providerKey, owner, budget) -> do
                    name @?= Text.unpack (ProjectPlan.projectPlanProjectName plan)
                    stateDirectory @?= durableRoot </> "cluster" </> "kind" </> "state"
                    placement @?= ("host", "provider")
                    providerKey @?= "core:deploy-vm"
                    owner @?= ProjectPlan.stablePlanSnapshotDigest (ProjectPlan.renderSnapshot plan) <> ":core:deploy-kind"
                    budget @?= (6, 10 * gib, 80 * gib)
                    pure (Right ())
        outcome @?= Right ()
    , testCase "Kind config binding retains the joined plan driver" $
        withClusterFixtureM (\prepared -> pure (Right (preparedClusterDriver prepared))) >>= (@?= Right KindDriver)
    , testCase "nvkind config binding retains the joined plan driver" $
        withNvkindClusterFixtureM (\prepared -> pure (Right (preparedClusterDriver prepared))) >>= (@?= Right NvkindDriver)
    , testCase "Production preparation binds the exact plan-derived config digest" $
        withClusterFixture
            ( \prepared -> do
                preparedClusterConfigPath prepared @?= Just (preparedClusterDurableRoot prepared </> "cluster" </> "kind" </> "config.yaml")
                preparedClusterConfigDigest prepared @?= Just (childConfigDigest (preparedClusterConfigBytes prepared))
                pure (Right ())
            )
            >>= (@?= Right ())
    , testCase "preparation retains the closed driver, canonical bytes, mappings, ports, and workload slice" $
        withClusterFixture
            ( \prepared ->
                pure
                    ( Right
                        ( preparedClusterDriver prepared
                        , preparedClusterConfigBytes prepared
                        , preparedClusterExposureIntents prepared
                        , preparedClusterNodeMappings prepared
                        , preparedClusterWorkloadSlice prepared
                        )
                    )
            )
            >>= \case
                Right (KindDriver, bytes, intents, [("control-plane", node)], ["core:deploy-chart"]) -> do
                    bytes @?= ByteStringChar8.pack "kind: Cluster\napiVersion: kind.x-k8s.io/v1alpha4\n"
                    map (\intent -> (exposureIntentService intent, portNumber (exposureIntentTargetPort intent))) intents @?= [("registry", 30500)]
                    assertBool "the node mapping lost the plan-owned cluster identity" ("-control-plane" `Text.isSuffixOf` node)
                other -> assertFailure ("expected complete exact cluster config retention, got " ++ show other)
    , testCase "a real Harness plan retains its run key and exact isolated config" $
        harnessPackageSummary >>= \case
            Right (profileName, name, durableRoot, configPath) -> do
                assertBool "fixture admitted a real Harness profile" ("harness:run-" `Text.isPrefixOf` profileName)
                let runKey = Text.drop (Text.length "harness:") profileName
                assertBool "cluster name retains the exact Harness run key" (Text.unpack runKey `isSuffixOf` name)
                assertBool "durable root retains the exact Harness run key" (Text.unpack runKey `isSuffixOf` durableRoot)
                assertBool "Harness config is beneath its isolated durable root" (maybe False (durableRoot `isPrefixOf`) configPath)
            other -> assertFailure ("expected exact Harness package, got " ++ show other)
    , testCase "the exact provider probe is run internally before preparation is offered" $
        withClusterFixtureUsing
            ReprobeStopsAnswering
            (pure . const (Right ()))
            >>= \case
                Left (Failure detail) -> do
                    failedOperation detail @?= "reprobe Direct provider provisioning egress"
                    assertBool
                        "the retained backend probe surfaces the provider's own diagnostic"
                        ("vm stopped answering" `Text.isInfixOf` failureCause detail)
                other -> assertFailure ("expected the provider probe failure, got " ++ show other)
    ]

-- | Apply the public binder to values, changing one input at a time for each driver.
configBinderCases :: [TestTree]
configBinderCases =
    [ testCase label $ forM_ [KindDriver, NvkindDriver] $ \driver -> do
        outcome <- withClusterFixtureUsingPlanDriverM driver ReprobeAnswers $ \_ prepared ->
            withPreparedPlanOwnedClusterConfig prepared $ \configured -> do
                let original =
                        ( preparedClusterConfigBytes prepared
                        , childConfigDigest (preparedClusterConfigBytes prepared)
                        , preparedClusterStateDirectory prepared
                        , maybe (error "fixture has no config path") id (preparedClusterConfigPath prepared)
                        , preparedClusterExposureIntents prepared
                        , preparedClusterNodeMappings prepared
                        , preparedClusterWorkloadSlice prepared
                        )
                    (bytes, digest, statePath, configPath, intents, mappings, workload) = change driver (preparedClusterName prepared) original
                    observed = withPlanOwnedClusterConfig (planOwnedClusterConfigBase configured) bytes digest statePath configPath intents mappings workload (const ())
                observed @?= expected
                pure (Right ())
        outcome @?= Right ()
    | (label, change, expected) <-
        [ ("config binder admits exact values for both drivers", \_ _ values -> values, Right ())
        , ("config binder refuses a wrong digest", \_ _ (b, _, s, p, i, m, w) -> (b, Text.replicate 64 "0", s, p, i, m, w), mismatch "the canonical cluster config digest disagrees with its bytes")
        , ("config binder refuses a wrong state path", \_ _ (b, d, s, p, i, m, w) -> (b, d, s </> "foreign", p, i, m, w), mismatch "the cluster state path disagrees with the plan-owned durable root and driver")
        , ("config binder refuses a wrong config path", \_ _ (b, d, s, p, i, m, w) -> (b, d, s, p <> ".foreign", i, m, w), mismatch "the cluster config path disagrees with the plan-owned durable root and driver")
        , ("config binder refuses hostPort bytes", \_ _ (b, _, s, p, i, m, w) -> let altered = b <> "hostPort: 80\n" in (altered, childConfigDigest altered, s, p, i, m, w), mismatch "the canonical cluster config contains a host port")
        , ("config binder refuses extraPortMappings bytes", \_ _ (b, _, s, p, i, m, w) -> let altered = b <> "extraPortMappings: []\n" in (altered, childConfigDigest altered, s, p, i, m, w), mismatch "the canonical cluster config contains host publication")
        , ("config binder refuses empty intents", \_ _ (b, d, s, p, _, m, w) -> (b, d, s, p, [], m, w), mismatch "the semantic exposure intent set is empty")
        , ("config binder refuses duplicate intents", \_ _ (b, d, s, p, i, m, w) -> (b, d, s, p, i <> i, m, w), mismatch "the semantic exposure intent set contains a duplicate service")
        , ("config binder refuses the other driver's mappings", \driver name (b, d, s, p, i, _, w) -> (b, d, s, p, i, otherMappings driver name, w), mismatch "the node mapping disagrees with the closed driver")
        , ("config binder refuses an empty workload", \_ _ (b, d, s, p, i, m, _) -> (b, d, s, p, i, m, []), mismatch "the workload slice is empty or contains a duplicate")
        , ("config binder refuses a duplicate workload", \_ _ (b, d, s, p, i, m, w) -> (b, d, s, p, i, m, w <> w), mismatch "the workload slice is empty or contains a duplicate")
        ]
    ]
  where
    mismatch = Left . ClusterPackageMismatch
    otherMappings driver name =
        [("control-plane", Text.pack (name <> "-control-plane"))]
            <> case driver of
                KindDriver -> [("worker", Text.pack (name <> "-worker"))]
                NvkindDriver -> []

{- | Settlement and readiness against authored cluster-tool models.

The production transaction uses an actual temporary protected store. FakeCluster
provides authored tool answers, so these cases establish fixture compatibility
and sequencing. The actual Docker/Kind live gate establishes provider agreement.
Every fixture case remains present on every gate host.
-}
inFrameReconcileCases :: [TestTree]
inFrameReconcileCases =
    [ testCase "an absent cluster is created and managed" $
        withClusterFixture settleCreated >>= \case
            Right (Changed Created, operationKey) ->
                assertBool "the receipt carries a real operation key" (not (Text.null operationKey))
            other -> assertFailure ("expected managed creation, got " ++ show other)
    , testCase "a created backend identity stays separate from the prepared journal generation" $
        withClusterFixture createdIdentityWins >>= \case
            Right (managedGeneration, preparedGeneration, observationVersion, backendIdentity, expectedIdentity) -> do
                backendIdentity @?= expectedIdentity
                managedGeneration @?= preparedGeneration
                assertBool "the plan-derived generation is positive" (managedGeneration > 0)
                assertBool "the gate-derived observation version is positive" (observationVersion > 0)
            other -> assertFailure ("expected stable plan/gate-derived identity, got " ++ show other)
    , testCase "a same-named cluster without the exact origin is foreign, never adopted" $
        withClusterFixture settleForeign >>= \case
            Right observed -> do
                foreignIdentity observed @?= "core:deploy-kind"
                assertBool "the foreign detail retains the actual container identity" (Text.pack (foreignIdentityFor 0) `Text.isInfixOf` foreignDetail observed)
            other -> assertFailure ("expected a foreign observation, got " ++ show other)
    , testCase "a listed foreign cluster without a control plane offers no identity or managed authority" $
        withClusterFixture
            ( \prepared ->
                withClusterClient prepared $ \backend root -> do
                    FakeCluster.writeClusters root [preparedClusterName prepared]
                    FakeCluster.writeNodes root []
                    observed <- runClusterReconcileCall backend prepared
                    FakeCluster.recordedClusterMutations root >>= (@?= [])
                    pure (Right (clusterReconcileResultView observed))
            )
            >>= (@?= Right (ClusterResultProbeFailed "the listed foreign cluster has no control-plane container"))
    , testCase "an origin-verified healthy cluster repairs post-effect/pre-commit recovery" $
        withClusterFixture settleHealthyRecovery >>= \case
            Right (Changed Repaired) -> pure ()
            other -> assertFailure ("expected a managed repair, got " ++ show other)
    , testCase "an origin-verified healthy cluster with a matching commit proof is unchanged" $
        withClusterPlanFixtureM settleHealthyPriorCommit >>= \case
            Right Unchanged -> pure ()
            other -> assertFailure ("expected a prior-commit rebind, got " ++ show other)
    , testCase "a no-origin cluster stays foreign even when a commit proof is supplied" $
        withClusterPlanFixtureM settleForeignWithPriorCommit >>= \case
            Right observed -> do
                foreignIdentity observed @?= "core:deploy-kind"
                assertBool "a commit proof cannot hide the actual foreign identity" (Text.pack (foreignIdentityFor 0) `Text.isInfixOf` foreignDetail observed)
            other -> assertFailure ("expected a foreign no-origin observation, got " ++ show other)
    , testCase "this plan's owned cluster with stopped containers is a Conflict with record-owned recovery" $
        withClusterFixture
            ( \prepared -> do
                (observed, mutations, clusters) <- settleUnhealthy prepared
                mutations @?= ["create"]
                clusters @?= [preparedClusterName prepared]
                case observed of
                    Left (Conflict detail) -> do
                        conflictObserved detail @?= "this plan's owned cluster has stopped node containers (identity=" <> expectedControlPlaneIdentity prepared <> ")"
                        assertBool "the remedy retains record-owned release" ("project down" `Text.isInfixOf` conflictRemedy detail)
                        assertBool "the conflict refuses auto-delete" ("never auto-deleted" `Text.isInfixOf` conflictRemedy detail)
                        forM_ [conflictObserved detail, conflictRemedy detail] $ \message ->
                            forM_ ["same-named", "by hand"] $ \foreignAdvice ->
                                assertBool "owned-cluster recovery must not give foreign-cluster removal advice" (not (foreignAdvice `Text.isInfixOf` message))
                    other -> assertFailure ("expected an owned stopped-cluster conflict, got " <> show other)
                pure (Right ())
            )
            >>= (@?= Right ())
    , testCase "a driver that contradicts its own listing fails closed" $
        withClusterFixture settleContradictoryListing >>= \case
            Right (Left (Failure detail), paths, records) -> do
                assertBool
                    "the exact contradictory listing cause is missing"
                    ("the driver listed the same cluster more than once" `Text.isInfixOf` failureCause detail)
                paths @?= []
                records @?= []
            other -> assertFailure ("expected a typed failure with no create or records, got " ++ show other)
    , testCase "readiness evidence is unavailable until the managed generation is ready" $
        withClusterFixture readinessCases >>= \case
            Right (notReadyRefused, readyOffered) -> do
                notReadyRefused @?= True
                readyOffered @?= True
            other -> assertFailure ("expected readiness ordering, got " ++ show other)
    , testCase "same-identity not-ready retries while a replacement is a Conflict" $
        withClusterFixture readinessIdentityCases >>= \case
            Right (sameIdentityFailure, replacementConflict, cordonConflict) -> do
                sameIdentityFailure @?= True
                replacementConflict @?= True
                cordonConflict @?= True
            other -> assertFailure ("expected identity-sensitive readiness, got " ++ show other)
    , testCase "readiness dependency probes rerun the real backend and return only fresh successful versions" $
        withClusterFixture freshReadinessReprobeCases >>= \case
            Right (versionAdvanced, unreadyFailed, replacementConflicted, probeFailed) -> do
                versionAdvanced @?= True
                unreadyFailed @?= True
                replacementConflicted @?= True
                probeFailed @?= True
            other -> assertFailure ("expected fresh backend-bound readiness results, got " ++ show other)
    , testCase "the lexical readiness opener enters only after its own fresh observation" $
        withClusterFixture freshReadinessContinuationCase >>= \case
            Right (Right True, Left (Failure _)) -> pure ()
            other -> assertFailure ("expected one fresh continuation and one refusal, got " ++ show other)
    ]

packageSummary ::
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    Either ReconcileError (String, FilePath, FilePath, (Text.Text, Text.Text), Text.Text, Text.Text, (Integer, Integer, Integer))
packageSummary prepared =
    let budget = preparedClusterBudget prepared
     in Right
            ( preparedClusterName prepared
            , preparedClusterStateDirectory prepared
            , preparedClusterDurableRoot prepared
            , preparedClusterPlacement prepared
            , preparedClusterProviderKey prepared
            , preparedClusterOwnershipIdentity prepared
            ,
                ( toInteger (budgetCpu budget)
                , budgetMemoryBytes budget
                , budgetStorageBytes budget
                )
            )

settleCreated ::
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    IO (Either ReconcileError (ChangeView, Text.Text))
settleCreated prepared =
    withClusterClient prepared $ \backend _root -> do
        result <- runClusterReconcileCall backend prepared
        pure $ do
            settled <- settleClusterReconcile Nothing prepared result
            pure $
                withClusterReconcileSettlement
                    settled
                    (\_ receipt change -> (change, ownershipReceiptOperationKey receipt))
                    (\_ _ _ _ -> error "a created cluster must be managed")

settleForeign ::
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    IO (Either ReconcileError ForeignObservation)
settleForeign prepared =
    withClusterClient prepared $ \backend root -> do
        standUpUnclaimedCluster prepared root
        result <- runClusterReconcileCall backend prepared
        pure $ do
            settled <- settleClusterReconcile Nothing prepared result
            pure $
                withClusterReconcileSettlement
                    settled
                    (\_ _ _ -> error "a no-origin cluster must not be adopted")
                    (\_ _ _ foreignState -> foreignState)

settleHealthyRecovery ::
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    IO (Either ReconcileError ChangeView)
settleHealthyRecovery prepared =
    withClusterClient prepared $ \backend _root -> do
        _ <- runClusterReconcileCall backend prepared
        result <- runClusterReconcileCall backend prepared
        pure $ do
            settled <- settleClusterReconcile Nothing prepared result
            withClusterReconcileSettlement
                settled
                (\_ _ change -> Right change)
                (\_ _ _ _ -> Left (fixtureFailure "origin-verified healthy cluster became foreign"))

settleUnhealthy ::
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    IO (Either ReconcileError (), [String], [String])
settleUnhealthy prepared = do
    outcome <- withClusterClient prepared $ \backend root -> do
        _ <- runClusterReconcileCall backend prepared
        setNodesRunning root False
        result <- runClusterReconcileCall backend prepared
        mutations <- FakeCluster.recordedClusterMutations root
        clusters <- FakeCluster.readClusters root
        pure (Right (settleClusterReconcile Nothing prepared result >> Right (), mutations, clusters))
    either (fail . show) pure outcome

settleContradictoryListing ::
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    IO (Either ReconcileError (Either ReconcileError (), [String], [RecordKey]))
settleContradictoryListing prepared =
    withClusterClient prepared $ \backend root -> do
        FakeCluster.writeClusters root [preparedClusterName prepared, preparedClusterName prepared]
        result <- runClusterReconcileCall backend prepared
        paths <- FakeCluster.recordedKubeconfigPaths root
        opened <- openProtectedStore (preparedClusterStateDirectory prepared)
        store <- either (fail . show) pure opened
        listed <- withProtectedEntry store listProtectedRecords
        records <- either (fail . show) pure listed
        pure (Right (settleClusterReconcile Nothing prepared result >> Right (), paths, records))

settleHealthyPriorCommit ::
    ProjectPlan.ProjectPlan scope specDigest planId configId cfg ->
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    IO (Either ReconcileError ChangeView)
settleHealthyPriorCommit plan prepared =
    withClusterClient prepared $ \backend _root -> do
        createdResult <- runClusterReconcileCall backend prepared
        case settleClusterReconcile Nothing prepared createdResult of
            Left err -> pure (Left err)
            Right created ->
                withClusterReconcileSettlement
                    created
                    ( \_managed receipt _change -> do
                        healthyResult <- runClusterReconcileCall backend prepared
                        pure $ do
                            proof <- matchingClusterPriorCommit plan prepared receipt
                            settled <- settleClusterReconcile (Just proof) prepared healthyResult
                            withClusterReconcileSettlement
                                settled
                                (\_ _ change -> Right change)
                                (\_ _ _ _ -> Left (fixtureFailure "origin-verified healthy cluster became foreign"))
                    )
                    (\_ _ _ _ -> pure (Left (fixtureFailure "created cluster became foreign")))

settleForeignWithPriorCommit ::
    ProjectPlan.ProjectPlan scope specDigest planId configId cfg ->
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    IO (Either ReconcileError ForeignObservation)
settleForeignWithPriorCommit plan prepared =
    withClusterClient prepared $ \backend root -> do
        createdResult <- runClusterReconcileCall backend prepared
        case settleClusterReconcile Nothing prepared createdResult of
            Left err -> pure (Left err)
            Right created ->
                withClusterReconcileSettlement
                    created
                    ( \_managed receipt _change -> do
                        forgetEveryDurableRecord (preparedClusterStateDirectory prepared)
                        standUpUnclaimedCluster prepared root
                        foreignResult <- runClusterReconcileCall backend prepared
                        pure $ do
                            proof <- matchingClusterPriorCommit plan prepared receipt
                            settled <- settleClusterReconcile (Just proof) prepared foreignResult
                            pure $
                                withClusterReconcileSettlement
                                    settled
                                    (\_ _ _ -> error "a no-origin cluster must not be adopted")
                                    (\_ _ _ foreignState -> foreignState)
                    )
                    (\_ _ _ _ -> pure (Left (fixtureFailure "created cluster became foreign")))

matchingClusterPriorCommit ::
    ProjectPlan.ProjectPlan scope specDigest planId configId cfg ->
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    OwnershipReceipt scope planId clusterId ClusterResource ->
    Either ReconcileError (PriorCommitProof scope planId clusterId ClusterResource)
matchingClusterPriorCommit plan prepared receipt =
    withPreparedPlanOwnedClusterConfig prepared $ \configured ->
        withPlanOwnedClusterPreparation
            (planOwnedClusterConfigBase configured)
            (\_ cluster -> verify cluster)
            (\_ cluster -> verify cluster)
  where
    verify cluster = do
        let handle = preparedClusterReconcileHandle prepared
        verified <-
            verifyPersistedJournalRecord
                plan
                cluster
                handle
                "acquire"
                PersistedJournalRecord
                    { persistedPlanDigest = ProjectPlan.stablePlanSnapshotDigest (ProjectPlan.renderSnapshot plan)
                    , persistedFrameKey = plannedResourceFrame cluster
                    , persistedResourceKey = resourceHandleKey handle
                    , persistedGeneration = resourceHandleGeneration handle
                    , persistedOperation = "acquire"
                    , persistedOperationKey = ownershipReceiptOperationKey receipt
                    , persistedRecordVersion = 1
                    , persistedPhase = Committed
                    }
        withPriorCommitProof verified id

readinessCases ::
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    IO (Either ReconcileError (Bool, Bool))
readinessCases prepared =
    withClusterClient prepared $ \backend root ->
        withAppliedFixtureCordon backend prepared $ \applied -> do
            setNodesRunning root False
            notReady <- runClusterReadinessCall backend applied
            setNodesRunning root True
            ready <- runClusterReadinessCall backend applied
            let notReadyRefused = case settleClusterReadiness applied notReady of
                    Left _ -> True
                    Right _ -> False
                readyOffered = case settleClusterReadiness applied ready of
                    Left _ -> False
                    Right evidence -> clusterReadinessProbe evidence `seq` True
            pure (Right (notReadyRefused, readyOffered))

readinessIdentityCases ::
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    IO (Either ReconcileError (Bool, Bool, Bool))
readinessIdentityCases prepared =
    withClusterClient prepared $ \backend root ->
        withCordonAndApplied backend prepared $ \cordon applied -> do
            setNodesRunning root False
            sameIdentity <- runClusterReadinessCall backend applied
            setNodesRunning root True
            replaceEveryNode root
            replacement <- runClusterReadinessCall backend applied
            replacementCordon <- runClusterCordonCall backend cordon
            let sameIdentityFailure = case settleClusterReadiness applied sameIdentity of
                    Left (Failure _) -> True
                    _ -> False
                replacementConflict = case settleClusterReadiness applied replacement of
                    Left (Conflict _) -> True
                    _ -> False
                cordonConflict = case settleClusterCordon cordon replacementCordon of
                    Left (Conflict _) -> True
                    _ -> False
            pure (Right (sameIdentityFailure, replacementConflict, cordonConflict))

freshReadinessReprobeCases ::
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    IO (Either ReconcileError (Bool, Bool, Bool, Bool))
freshReadinessReprobeCases prepared =
    withClusterClient prepared $ \backend root ->
        withAppliedFixtureCordon backend prepared $ \applied -> do
            initial <- runClusterReadinessCall backend applied
            case settleClusterReadiness applied initial of
                Left err -> pure (Left err)
                Right evidence -> do
                    fresh <- reprobeClusterReadiness evidence
                    setNodesRunning root False
                    unready <- reprobeClusterReadiness evidence
                    setNodesRunning root True
                    replaceEveryNode root
                    replacement <- reprobeClusterReadiness evidence
                    FakeCluster.writeClusters root []
                    failed <- reprobeClusterReadiness evidence
                    let initialVersion = case clusterReadinessResultView initial of
                            ClusterReadinessResultReady version _ -> version
                            _ -> 0
                        versionAdvanced = case fresh of
                            Right version -> version > initialVersion
                            Left _ -> False
                        unreadyFailed = case unready of
                            Left (Failure _) -> True
                            _ -> False
                        replacementConflicted = case replacement of
                            Left (Conflict _) -> True
                            _ -> False
                        probeFailed = case failed of
                            Left (Failure _) -> True
                            _ -> False
                    pure (Right (versionAdvanced, unreadyFailed, replacementConflicted, probeFailed))

freshReadinessContinuationCase ::
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    IO (Either ReconcileError (Either ReconcileError Bool, Either ReconcileError Bool))
freshReadinessContinuationCase prepared =
    withClusterClient prepared $ \backend root ->
        withAppliedFixtureCordon backend prepared $ \applied -> do
            entered <- withFreshClusterReadiness applied (runClusterReadinessCall backend applied) (const True)
            setNodesRunning root False
            refused <- withFreshClusterReadiness applied (runClusterReadinessCall backend applied) (const True)
            pure (Right (entered, refused))

createdIdentityWins ::
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    IO (Either ReconcileError (Word64, Word64, Word64, Text.Text, Text.Text))
createdIdentityWins prepared =
    withClusterClient prepared $ \backend _root -> do
        result <- runClusterReconcileCall backend prepared
        pure $ do
            created <- settleClusterReconcile Nothing prepared result
            withClusterReconcileSettlement
                created
                ( \managed _ _ ->
                    let observed = preparedClusterReconcileHandle prepared
                     in Right
                            ( managedClusterGeneration managed
                            , resourceHandleGeneration observed
                            , resourceHandleObservationVersion observed
                            , managedClusterBackendIdentity managed
                            , expectedControlPlaneIdentity prepared
                            )
                )
                (\_ _ _ _ -> Left (fixtureFailure "created cluster became foreign"))

expectedControlPlaneIdentity ::
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    Text.Text
expectedControlPlaneIdentity prepared = case preparedClusterNodeNames prepared of
    controlPlane : _ -> Text.pack (FakeCluster.fixtureNodeIdentity controlPlane)
    [] -> error "the exact cluster fixture must declare its control plane"

-- | Create the cluster, apply its wall, and hand back the applied cordon.
withAppliedFixtureCordon ::
    StrongClusterBackend ->
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    ( AppliedClusterCordon scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId Provisioned ->
      IO (Either ReconcileError result)
    ) ->
    IO (Either ReconcileError result)
withAppliedFixtureCordon backend prepared consume =
    withCordonAndApplied backend prepared (\_cordon applied -> consume applied)

withAppliedFixtureSettlement ::
    StrongClusterBackend ->
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    ( ManagedClusterHandle scope planId clusterId Provisioned ->
      OwnershipReceipt scope planId clusterId ClusterResource ->
      AppliedClusterCordon scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId Provisioned ->
      IO (Either ReconcileError result)
    ) ->
    IO (Either ReconcileError result)
withAppliedFixtureSettlement backend prepared consume = do
    createdResult <- runClusterReconcileCall backend prepared
    case settleClusterReconcile Nothing prepared createdResult of
        Left err -> pure (Left err)
        Right created ->
            withClusterReconcileSettlement
                created
                ( \managed receipt _ ->
                    case withPreparedClusterCordon prepared managed id of
                        Left err -> pure (Left err)
                        Right cordon -> do
                            cordonResult <- runClusterCordonCall backend cordon
                            case settleClusterCordon cordon cordonResult of
                                Left err -> pure (Left err)
                                Right applied -> consume managed receipt applied
                )
                (\_ _ _ _ -> pure (Left (fixtureFailure "created cluster became foreign")))

-- | The same, keeping the prepared cordon a second application can be run from.
withCordonAndApplied ::
    StrongClusterBackend ->
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    ( PreparedClusterCordon scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId Provisioned ->
      AppliedClusterCordon scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId Provisioned ->
      IO (Either ReconcileError result)
    ) ->
    IO (Either ReconcileError result)
withCordonAndApplied backend prepared consume = do
    createdResult <- runClusterReconcileCall backend prepared
    case settleClusterReconcile Nothing prepared createdResult of
        Left err -> pure (Left err)
        Right created ->
            withClusterReconcileSettlement
                created
                ( \managed _receipt _ ->
                    case withPreparedClusterCordon prepared managed id of
                        Left err -> pure (Left err)
                        Right cordon -> do
                            cordonResult <- runClusterCordonCall backend cordon
                            case settleClusterCordon cordon cordonResult of
                                Left err -> pure (Left err)
                                Right applied -> consume cordon applied
                )
                (\_ _ _ _ -> pure (Left (fixtureFailure "created cluster became foreign")))

{- | A model backend with distinct executable names for its cluster tools.

FakeCluster owns the answers and file state for this fixture. Those authored
answers provide compatibility coverage, not provider execution evidence under
section NN. The declared node set comes from the prepared package.
-}
withClusterClient ::
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    (StrongClusterBackend -> FilePath -> IO (Either ReconcileError result)) ->
    IO (Either ReconcileError result)
withClusterClient prepared consume =
    withSystemTempDirectory "hostbootstrap-cluster-client" $ \temporary -> do
        root <- canonicalizePath temporary
        _ <- FakeCluster.newClusterFixture root (preparedClusterNodeNames prepared)
        self <- FakeCluster.prepareFixtureExecutables root
        discovered <- withPreparedPlanOwnedClusterConfig prepared (discoverStrongClusterBackend (clusterClientHostConfig self))
        case discovered of
            Left err -> pure (Left err)
            Right backend ->
                FakeCluster.withFakeClusterClient root (consume backend root)

clusterClientHostConfig :: FilePath -> HostConfig
clusterClientHostConfig self =
    HostConfig
        { hcSubstrate = Substrate LinuxCpu Arm64
        , hcToolPaths =
            Map.fromList
                [ (Kind, fixtureExe (FakeCluster.fixtureToolPath self "kind"))
                , (Docker, fixtureExe (FakeCluster.fixtureToolPath self "docker"))
                , (Kubectl, fixtureExe (FakeCluster.fixtureToolPath self "kubectl"))
                , (Helm, fixtureExe (FakeCluster.fixtureToolPath self "helm"))
                , (Nvkind, fixtureExe (FakeCluster.fixtureToolPath self "nvkind"))
                ]
        }

{- | Stand a cluster up at this plan's own name under no record of this project's.

Written through the fixture's durable state rather than through the driver,
because the whole point of the case that uses it is a cluster nothing this
project wrote ever claimed.
-}
standUpUnclaimedCluster ::
    PreparedClusterReconcile scope specDigest planId configId cfg clusterId clusterFrame providerId providerFrame budgetId provider capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion ->
    FilePath ->
    IO ()
standUpUnclaimedCluster prepared root = do
    FakeCluster.writeClusters root [preparedClusterName prepared]
    FakeCluster.writeNodes
        root
        [ (node, FakeCluster.ClusterNode (foreignIdentityFor index) True [])
        | (index, node) <- zip [0 :: Int ..] (preparedClusterNodeNames prepared)
        ]

foreignIdentityFor :: Int -> String
foreignIdentityFor index = replicate 63 'a' <> show (index `mod` 10)

-- | Stop or start every node container the fixture's runtime holds.
setNodesRunning :: FilePath -> Bool -> IO ()
setNodesRunning root running = do
    held <- FakeCluster.readNodes root
    FakeCluster.writeNodes
        root
        [(name, node{FakeCluster.nodeRunning = running}) | (name, node) <- held]

-- | Put a different container at every node's name, outside any transaction.
replaceEveryNode :: FilePath -> IO ()
replaceEveryNode root = do
    held <- FakeCluster.readNodes root
    FakeCluster.writeNodes
        root
        [ (name, node{FakeCluster.nodeIdentity = FakeCluster.replacementIdentity})
        | (name, node) <- held
        ]

{- | Remove every durable record under this run's own state directory.

Through the protected store's own public operations rather than by deleting
files, because what the case needs is the standing an operator leaves by
discarding this project's origin while the cluster it made stays up — and that
standing is "a record is not there", which is exactly what a compare-and-delete
establishes.
-}
forgetEveryDurableRecord :: FilePath -> IO ()
forgetEveryDurableRecord stateDirectory = do
    opened <- openProtectedStore stateDirectory
    store <- either (fail . show) pure opened
    outcome <- withProtectedEntry store $ \session -> do
        listed <- listProtectedRecords session
        case listed of
            Left failure -> pure (Left failure)
            Right keys -> do
                forgotten <- traverse (forgetOne session) keys
                pure (sequence_ forgotten)
    either (fail . show) pure outcome
  where
    forgetOne session key = do
        current <- readProtectedRecord session key
        case current of
            Left failure -> pure (Left failure)
            Right Nothing -> pure (Right ())
            Right (Just record) ->
                fmap
                    (fmap (const ()))
                    (compareAndDeleteProtectedRecord session key (ExpectVersion (protectedRecordVersion record)))

withPlannedClusterFixture ::
    ( forall projectId planId clusterId clusterFrame.
      PlannedResource (Production projectId) planId clusterId ClusterResource clusterFrame ->
      Either ReconcileError result
    ) ->
    IO (Either ReconcileError result)
withPlannedClusterFixture consume =
    Fixture.withFixtureProjectPlan testPlan $ \projectPlan -> do
        clusterKey <- requireOperationKey "core:deploy-kind" projectPlan
        requirePlanProjection $
            ProjectPlan.withPlannedResourceOfKind
                projectPlan
                ProjectPlan.ClusterResourceKind
                clusterKey
                consume

withClusterFixtureM ::
    ClusterPreparedConsumer summary ->
    IO (Either ReconcileError summary)
withClusterFixtureM =
    withClusterFixtureUsingM ReprobeAnswers

withNvkindClusterFixtureM ::
    ClusterPreparedConsumer summary ->
    IO (Either ReconcileError summary)
withNvkindClusterFixtureM consume =
    withClusterFixtureUsingPlanDriverM NvkindDriver ReprobeAnswers (\_plan prepared -> consume prepared)

withClusterPlanFixtureM ::
    ClusterPlanPreparedConsumer summary ->
    IO (Either ReconcileError summary)
withClusterPlanFixtureM =
    withClusterFixtureUsingPlanM ReprobeAnswers

withHarnessClusterFixtureM ::
    HarnessClusterPreparedConsumer summary ->
    IO (Either ReconcileError summary)
withHarnessClusterFixtureM consume =
    Fixture.withFixtureHarnessProjectPlanConfig selectExactResources testPlan $ \plan value -> do
        Fixture.resources value @?= exactResources
        providerKey <- requireOperationKey "core:deploy-vm" plan
        clusterKey <- requireOperationKey "core:deploy-kind" plan
        projected <-
            requirePlanProjection $
                ProjectPlan.withPlannedResourceOfKind
                    plan
                    ProjectPlan.ProviderResourceKind
                    providerKey
                    ( \provider ->
                        ProjectPlan.withPlannedResourceOfKind
                            plan
                            ProjectPlan.ClusterResourceKind
                            clusterKey
                            ( \cluster ->
                                prepareExactFixture
                                    ReprobeAnswers
                                    plan
                                    provider
                                    cluster
                                    consume
                            )
                    )
        action <- requirePlanProjection projected
        action

withClusterFixture ::
    ClusterPreparedConsumer summary ->
    IO (Either ReconcileError summary)
withClusterFixture = withClusterFixtureM

withChartWorkloadFixture ::
    ChartWorkloadFixtureConsumer summary ->
    IO (Either ReconcileError summary)
withChartWorkloadFixture = withChartWorkloadFixtureGated Nothing (\_ failure -> pure (Left failure))

{- | Run the producer's registration with a gate for another plan and hand the
refusal, with the fake cluster's root, to the caller.
-}
withForeignGateChartFixture ::
    (FilePath -> ReconcileError -> IO (Either ReconcileError summary)) ->
    IO (Either ReconcileError summary)
withForeignGateChartFixture refused =
    withChartWorkloadFixtureGated (Just "foreign-plan-digest") refused $ \_ _ _ _ _ _ _ _ _ _ ->
        assertFailure "a producer gate for another plan was admitted"

withChartWorkloadFixtureGated ::
    Maybe Text.Text ->
    (FilePath -> ReconcileError -> IO (Either ReconcileError summary)) ->
    ChartWorkloadFixtureConsumer summary ->
    IO (Either ReconcileError summary)
withChartWorkloadFixtureGated foreignPlan onRefusal consume =
    Fixture.withFixtureProjectPlanConfig selectExactResources chartWorkloadPlan $ \plan value -> do
        Fixture.resources value @?= exactResources
        providerKey <- requireOperationKey "core:deploy-vm" plan
        clusterKey <- requireOperationKey "core:deploy-kind" plan
        chartKey <- requireOperationKey "core:deploy-chart" plan
        projected <-
            requirePlanProjection $
                joinProject $
                    ProjectPlan.withPlannedResourceOfKind plan ProjectPlan.ProviderResourceKind providerKey $ \provider ->
                        joinProject $
                            ProjectPlan.withPlannedResourceOfKind plan ProjectPlan.ClusterResourceKind clusterKey $ \cluster ->
                                ProjectPlan.withChartWorkloadResource plan chartKey $ \chart ->
                                    prepareExactFixtureWithDriver KindDriver ReprobeAnswers plan provider cluster $ \workloads partition clusterGate prepared ->
                                        withClusterClient prepared $ \backend root ->
                                            withAppliedFixtureSettlement backend prepared $ \managed receipt applied -> do
                                                carrier <- ExecutionCore.newResourceCarrierCore
                                                runtime <- ExecutionCore.newStepRuntimeCore carrier
                                                self <- FakeCluster.prepareFixtureExecutables root
                                                clusterNode <- requireNode "core:deploy-kind" plan
                                                chartNode <- requireNode "core:deploy-chart" plan
                                                let executionHostConfig = clusterClientHostConfig self
                                                    clusterExecution = stepExecutionFor plan executionHostConfig runtime clusterNode
                                                    chartExecution = stepExecutionFor plan executionHostConfig runtime chartNode
                                                    scopeCommitment = "fixture-chart-successor"
                                                    route = "runtime://cluster/fixture"
                                                carried <- carryClusterReconcileSettlement clusterExecution managed receipt
                                                case carried of
                                                    Left err -> pure (Left err)
                                                    Right () -> do
                                                        fresh <- withFreshClusterReadiness applied (runClusterReadinessCall backend applied) $ \readiness ->
                                                            case withPreparedClusterExposure applied immutableFixtureImage (preparedClusterExposureIntents prepared) id of
                                                                Left err -> pure (Left err)
                                                                Right exposure -> do
                                                                    producerGate <- case foreignPlan of
                                                                        Nothing -> pure clusterGate
                                                                        Just digest -> reservationGateFor digest (Text.pack (ProjectPlan.operationKeyText clusterKey)) "foreign-call"
                                                                    registered <- registerClusterRuntimeDependencyPackage backend clusterExecution scopeCommitment producerGate applied readiness exposure route 100
                                                                    case registered of
                                                                        Left err -> onRefusal root err
                                                                        Right registeredPackage -> do
                                                                            assertPackageGateCommitment clusterGate registeredPackage
                                                                            let (_, _, servicesRef, _) = ExecutionCore.resourceCarrierCoreRefs carrier
                                                                                noncePath = root </> "runtime-probe-nonces"
                                                                            writeFile noncePath ""
                                                                            services <- readIORef servicesRef
                                                                            observedServices <- forM services $ \(key, commitment, serve) -> do
                                                                                package <- either (fail . Text.unpack) pure (Dependency.runtimeDependencyPackageFromWire (TextEncoding.encodeUtf8 commitment))
                                                                                pure
                                                                                    ( key
                                                                                    , commitment
                                                                                    , \request -> do
                                                                                        case Dependency.withCarriedRuntimeDependencyProbeRequest package request id of
                                                                                            Right requestNonce -> appendFile noncePath (Text.unpack requestNonce <> "\n")
                                                                                            Left _ -> pure ()
                                                                                        serve request
                                                                                    )
                                                                            writeIORef servicesRef observedServices
                                                                            successor <-
                                                                                withFreshClusterRuntimeDependency chartExecution scopeCommitment cluster (Text.pack (ProjectPlan.operationKeyText clusterKey)) route 1 "fixture-readiness-nonce" $ \recovered resolved ->
                                                                                    consume plan cluster chart workloads partition chartExecution recovered resolved backend root
                                                                            either (pure . Left) id successor
                                                        either (pure . Left) id fresh
        projected
  where
    joinProject = either Left id
    requireNode key plan =
        maybe
            (fail ("chart fixture lacks node " <> key))
            pure
            (find ((== key) . ProjectPlan.operationKeyText . ProjectPlan.plannedStepOperationKey) (ProjectPlan.forward plan))

immutableFixtureImage :: Text.Text
immutableFixtureImage = "example.invalid/hostbootstrap-test@sha256:" <> Text.replicate 64 "a"

withClusterFixtureUsing ::
    ProviderReprobe ->
    ClusterPreparedConsumer summary ->
    IO (Either ReconcileError summary)
withClusterFixtureUsing = withClusterFixtureUsingM

withClusterFixtureUsingM ::
    ProviderReprobe ->
    ClusterPreparedConsumer summary ->
    IO (Either ReconcileError summary)
withClusterFixtureUsingM providerReprobe consume =
    withClusterFixtureUsingPlanM providerReprobe (\_plan prepared -> consume prepared)

withClusterFixtureUsingPlanM ::
    ProviderReprobe ->
    ClusterPlanPreparedConsumer summary ->
    IO (Either ReconcileError summary)
withClusterFixtureUsingPlanM providerReprobe consume =
    withClusterFixtureUsingPlanDriverM KindDriver providerReprobe consume

withClusterFixtureUsingPlanDriverM ::
    ClusterDriver ->
    ProviderReprobe ->
    ClusterPlanPreparedConsumer summary ->
    IO (Either ReconcileError summary)
withClusterFixtureUsingPlanDriverM = withClusterFixtureUsingContextM id

withClusterFixtureContextM ::
    (Context.BinaryContext -> Context.BinaryContext) ->
    ClusterPreparedConsumer summary ->
    IO (Either ReconcileError summary)
withClusterFixtureContextM transform consume =
    withClusterFixtureUsingContextM transform KindDriver ReprobeAnswers (\_plan prepared -> consume prepared)

withClusterFixtureUsingContextM ::
    (Context.BinaryContext -> Context.BinaryContext) ->
    ClusterDriver ->
    ProviderReprobe ->
    ClusterPlanPreparedConsumer summary ->
    IO (Either ReconcileError summary)
withClusterFixtureUsingContextM transform driver providerReprobe consume =
    Fixture.withFixtureProjectPlanConfig selectConfig testPlan $ \plan value -> do
        Fixture.resources value @?= exactResources
        providerKey <- requireOperationKey "core:deploy-vm" plan
        clusterKey <- requireOperationKey "core:deploy-kind" plan
        projected <-
            requirePlanProjection $
                ProjectPlan.withPlannedResourceOfKind
                    plan
                    ProjectPlan.ProviderResourceKind
                    providerKey
                    ( \provider ->
                        ProjectPlan.withPlannedResourceOfKind
                            plan
                            ProjectPlan.ClusterResourceKind
                            clusterKey
                            ( \cluster ->
                                prepareExactFixtureWithDriver
                                    driver
                                    providerReprobe
                                    plan
                                    provider
                                    cluster
                                    (\_ _ _ prepared -> consume plan prepared)
                            )
                    )
        action <- requirePlanProjection projected
        action
  where
    selectConfig :: Fixture.ProjectConfig scope -> Fixture.ProjectConfig scope
    selectConfig value = (selectExactResources value){Fixture.context = transform (Fixture.context value)}

prepareExactFixture ::
    ProviderReprobe ->
    ProjectPlan.ProjectPlan scope specDigest planId configId Fixture.ProjectConfig ->
    PlannedResource scope planId providerId ProviderResource providerFrame ->
    PlannedResource scope planId clusterId ClusterResource clusterFrame ->
    ( forall budgetId capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion.
      PreparedClusterReconcile
        scope
        specDigest
        planId
        configId
        Fixture.ProjectConfig
        clusterId
        clusterFrame
        providerId
        providerFrame
        budgetId
        LimaProvider
        capabilityId
        wallSpecId
        workloadSetId
        partitionId
        operationKey
        callDigest
        attempt
        journalVersion ->
      IO (Either ReconcileError summary)
    ) ->
    IO (Either ReconcileError summary)
prepareExactFixture providerReprobe plan provider cluster consume =
    prepareExactFixtureWithDriver KindDriver providerReprobe plan provider cluster (\_ _ _ prepared -> consume prepared)

prepareExactFixtureWithDriver ::
    ClusterDriver ->
    ProviderReprobe ->
    ProjectPlan.ProjectPlan scope specDigest planId configId Fixture.ProjectConfig ->
    PlannedResource scope planId providerId ProviderResource providerFrame ->
    PlannedResource scope planId clusterId ClusterResource clusterFrame ->
    ( forall budgetId capabilityId wallSpecId workloadSetId partitionId operationKey callDigest attempt journalVersion.
      PlannedWorkloadSet scope planId workloadSetId ->
      BudgetPartition scope planId budgetId LimaProvider capabilityId wallSpecId workloadSetId partitionId ->
      PreparedGate ->
      PreparedClusterReconcile
        scope
        specDigest
        planId
        configId
        Fixture.ProjectConfig
        clusterId
        clusterFrame
        providerId
        providerFrame
        budgetId
        LimaProvider
        capabilityId
        wallSpecId
        workloadSetId
        partitionId
        operationKey
        callDigest
        attempt
        journalVersion ->
      IO (Either ReconcileError summary)
    ) ->
    IO (Either ReconcileError summary)
prepareExactFixtureWithDriver driver providerReprobe plan provider cluster consume =
    withRunningProviderDependencyFixture providerReprobe plan provider $ \runningProvider -> do
        workload <- requireBudget (mkWorkload cluster 1 1 gib gib)
        overhead <- requireQuantity (mkResourceBudget 1 gib gib)
        sliceBudget <- requireQuantity (mkResourceBudget 6 (10 * gib) (80 * gib))
        minimumBudget <- requireQuantity (mkResourceBudget 1 gib gib)
        request <- requireBudget (mkSliceRequest cluster sliceBudget minimumBudget)
        let budgetAction =
                joinBudget $
                    withValidatedBudget plan $ \validated ->
                        withProviderBudgetCapability plan provider LimaProviderKey $ \capability ->
                            joinBudget $
                                admitProviderBudget validated capability $ \_wall effective ->
                                    joinBudget $
                                        withPlannedWorkloadSet plan [workload] $ \workloads -> do
                                            fit <- verifyPlannedWorkloadFit effective workloads
                                            joinBudget $
                                                withBudgetPartition effective fit overhead (request :| []) $ \_partition slices ->
                                                    withResourceSliceFor cluster slices $ \slice ->
                                                        case withPlanOwnedCluster plan cluster provider (ProjectPlan.topology plan) slice driver of
                                                            Left packageError -> pure (Left (fixtureFailure (Text.pack (show packageError))))
                                                            Right base -> do
                                                                planOwnedClusterDriver base @?= driver
                                                                let bytes = ByteStringChar8.pack "kind: Cluster\napiVersion: kind.x-k8s.io/v1alpha4\n"
                                                                    durableRoot = planOwnedClusterDurableRoot base
                                                                    driverName = case driver of KindDriver -> "kind"; NvkindDriver -> "nvkind"
                                                                    statePath = durableRoot </> "cluster" </> driverName </> "state"
                                                                    configPath = durableRoot </> "cluster" </> driverName </> "config.yaml"
                                                                    mappings = case driver of
                                                                        KindDriver -> [("control-plane", Text.pack (planOwnedClusterName base ++ "-control-plane"))]
                                                                        NvkindDriver -> [("control-plane", Text.pack (planOwnedClusterName base ++ "-control-plane")), ("worker", Text.pack (planOwnedClusterName base ++ "-worker"))]
                                                                    bound =
                                                                        withPlanOwnedClusterConfig
                                                                            base
                                                                            bytes
                                                                            (childConfigDigest bytes)
                                                                            statePath
                                                                            configPath
                                                                            [exposureIntent "registry" (Text.pack (planOwnedClusterName base ++ "-control-plane")) 30500]
                                                                            mappings
                                                                            ["core:deploy-chart"]
                                                                            id
                                                                case bound of
                                                                    Left packageError -> pure (Left (fixtureFailure (Text.pack (show packageError))))
                                                                    Right configured -> do
                                                                        planOwnedClusterConfigDriver configured @?= planOwnedClusterDriver base
                                                                        let digest = ProjectPlan.stablePlanSnapshotDigest (ProjectPlan.renderSnapshot plan)
                                                                        clusterGate <- reservationGateFor digest (plannedResourceKey cluster) (configuredClusterCallDigest configured)
                                                                        prepared <- withPreparedClusterReconcile configured runningProvider Nothing clusterGate (consume workloads _partition clusterGate)
                                                                        either (pure . Left) id prepared
        case budgetAction of
            Left err -> pure (Left (fixtureFailure (Text.pack (show err))))
            Right action -> action

exposureIntent :: Text.Text -> Text.Text -> Int -> ExposureIntent
exposureIntent service target port =
    either (error . show) id (mkPlanExposureIntent service target port)

{- | The provider fixture's authored egress-probe response sequence.

The model can answer readiness and refuse a later reprobe. These process replies
exercise fixture compatibility; they do not establish real provider behavior.
-}
data ProviderReprobe
    = ReprobeAnswers
    | ReprobeStopsAnswering
    deriving (Eq, Show)

withRunningProviderDependencyFixture ::
    ProviderReprobe ->
    ProjectPlan.ProjectPlan scope specDigest planId configId Fixture.ProjectConfig ->
    PlannedResource scope planId providerId ProviderResource providerFrame ->
    (RunningProviderDependency scope planId providerId -> IO (Either ReconcileError result)) ->
    IO (Either ReconcileError result)
withRunningProviderDependencyFixture reprobe plan planned consume =
    withProviderHostConfig reprobe $ \providerHostConfig directRoot ->
        case mkDirectHostBackendSpec providerHostConfig directRoot "alpine:3.22" of
            Left err -> pure (Left err)
            Right backendSpec -> do
                discovered <-
                    discoverStrongProviderBackend providerHostConfig backendSpec $ \backend -> do
                        carrier <- ExecutionCore.newResourceCarrierCore
                        runtime <- ExecutionCore.newStepRuntimeCore carrier
                        providerNode <-
                            maybe
                                (fail "cluster fixture lacks provider node")
                                pure
                                (find ((== "core:deploy-vm") . ProjectPlan.operationKeyText . ProjectPlan.plannedStepOperationKey) (ProjectPlan.forward plan))
                        let execution = stepExecutionFor plan providerHostConfig runtime providerNode
                            digest = ProjectPlan.stablePlanSnapshotDigest (ProjectPlan.renderSnapshot plan)
                        provisionGate <-
                            reservationGateFor
                                digest
                                (plannedResourceKey planned)
                                (providerProvisionCallDigest (providerBackendBinding backend))
                        case withObservedProjectResource plan planned 5 7 id of
                            Left err -> pure (Left err)
                            Right observed ->
                                case withPreparedProviderProvision
                                    execution
                                    (providerBackendBinding backend)
                                    planned
                                    observed
                                    provisionGate
                                    ( \preparedProvision -> do
                                        provisionCall <- runProviderProvisionCall backend preparedProvision
                                        case settleProviderProvision Nothing preparedProvision provisionCall of
                                            Left err -> pure (Left err)
                                            Right provisioned ->
                                                withProviderProvisionSettlement
                                                    provisioned
                                                    ( \managed _ -> do
                                                        let startable = providerStartableAfterProvision managed
                                                        readyGate <- describedGateFor digest (describeProviderReadyEffect execution planned managed startable)
                                                        case withPreparedProviderReady
                                                            execution
                                                            planned
                                                            managed
                                                            startable
                                                            readyGate
                                                            ( \preparedReady -> do
                                                                readyCall <- runProviderReadyCall backend preparedReady
                                                                case settleProviderReady preparedReady readyCall of
                                                                    Left err -> pure (Left err)
                                                                    Right advance ->
                                                                        case withRunningProviderDependency backend advance consume of
                                                                            Left err -> pure (Left err)
                                                                            Right action -> action
                                                            ) of
                                                            Left err -> pure (Left err)
                                                            Right action -> action
                                                    )
                                                    (\_ _ _ _ -> pure (Left (fixtureFailure "unexpected foreign provider")))
                                    ) of
                                    Left err -> pure (Left err)
                                    Right action -> action
                pure (either Left id discovered)

{- | Absolute executable paths for the authored Direct-provider fixture.

The same AbsExe scalar validates their path form on every gate host. Their
responses are fixture-authored models, not section NN provider evidence.
-}
withProviderHostConfig :: ProviderReprobe -> (HostConfig -> FilePath -> IO result) -> IO result
withProviderHostConfig reprobe use =
    withSystemTempDirectory "hostbootstrap-cluster-provider-tools" $ \temporary -> do
        root <- canonicalizePath temporary
        let admissible = root </> "data"
        createDirectory admissible
        docker <- case reprobe of
            ReprobeAnswers -> Fixture.newFakeTool root "docker" "{}"
            ReprobeStopsAnswering ->
                Fixture.newExhaustingFakeTool root "docker" "{}" "vm stopped answering"
        use
            HostConfig
                { hcSubstrate = Substrate LinuxCpu Arm64
                , hcToolPaths =
                    Map.fromList
                        [ (Docker, fixtureExe docker)
                        ]
                }
            admissible

fixtureExe :: FilePath -> AbsExe
fixtureExe = either error id . mkAbsExe

testPlan :: StepPlan
testPlan =
    either
        (error . show)
        id
        ( mkStepPlan
            [ descendsVia localContext (deployVMStep "provider" (StepFrame "host" "Host") (const (pure StepChanged)))
            , deployKindStep "cluster" (StepFrame "provider" "Provider") (const (pure StepChanged))
            ]
        )

chartWorkloadPlan :: StepPlan
chartWorkloadPlan =
    either
        (error . show)
        id
        ( mkStepPlan
            [ descendsVia localContext (deployVMStep "provider" (StepFrame "host" "Host") (const (pure StepChanged)))
            , deployKindStep "cluster" (StepFrame "provider" "Provider") (const (pure StepChanged))
            , declaresChartWorkloadResource
                (Fixture.chartWorkloadFixture "demo-chart@sha256:chart" "demo" "demo-system" "sha256:776ae142428e754b67d7d6e3dfdbe1b448f0bac355d8fa24ec9471e21d90b432" "demo@sha256:image" "workload-set:743653e5cbea58631accf95218253ec81fa73f5111d68e219c09791116d4b395" "7d14bc8fd996b0ab663fffd1d991ad3e5db5211f40b3d2644de1de62d9622692" "service" "api" ["deployment:demo"])
                (deployChartStep "chart" (StepFrame "provider" "Provider") (const (pure StepChanged)))
            ]
        )

requireOperationKey ::
    Text.Text ->
    ProjectPlan.ProjectPlan scope specDigest planId configId cfg ->
    IO ProjectPlan.OperationKey
requireOperationKey expected projectPlan =
    case find ((== Text.unpack expected) . ProjectPlan.operationKeyText . ProjectPlan.plannedStepOperationKey) (ProjectPlan.forward projectPlan) of
        Just plannedStep -> pure (ProjectPlan.plannedStepOperationKey plannedStep)
        Nothing -> fail ("fixture project plan lacks operation " ++ Text.unpack expected)

requirePlanProjection :: Either ProjectPlan.PlanError value -> IO value
requirePlanProjection = either (fail . show) pure

requireBudget :: Either BudgetError value -> IO value
requireBudget = either (fail . show) pure

requireQuantity :: Either QuantityError value -> IO value
requireQuantity = either (fail . renderQuantityError) pure

joinBudget :: Either BudgetError (Either BudgetError value) -> Either BudgetError value
joinBudget = either Left id

fixtureFailure :: Text.Text -> ReconcileError
fixtureFailure reason = Failure (FailureDetail "cluster fixture" reason DoNotRetry)

harnessPackageSummary ::
    IO (Either ReconcileError (Text.Text, String, FilePath, Maybe FilePath))
harnessPackageSummary =
    Fixture.withFixtureHarnessProjectPlanConfig selectExactResources testPlan $ \plan value -> do
        Fixture.resources value @?= exactResources
        providerKey <- requireOperationKey "core:deploy-vm" plan
        clusterKey <- requireOperationKey "core:deploy-kind" plan
        projected <-
            requirePlanProjection $
                ProjectPlan.withPlannedResourceOfKind
                    plan
                    ProjectPlan.ProviderResourceKind
                    providerKey
                    ( \provider ->
                        ProjectPlan.withPlannedResourceOfKind
                            plan
                            ProjectPlan.ClusterResourceKind
                            clusterKey
                            ( \cluster ->
                                prepareExactFixture
                                    ReprobeAnswers
                                    plan
                                    provider
                                    cluster
                                    ( \prepared ->
                                        pure
                                            ( Right
                                                ( ProjectPlan.projectPlanProfileName plan
                                                , preparedClusterName prepared
                                                , preparedClusterDurableRoot prepared
                                                , preparedClusterConfigPath prepared
                                                )
                                            )
                                    )
                            )
                    )
        action <- requirePlanProjection projected
        action
