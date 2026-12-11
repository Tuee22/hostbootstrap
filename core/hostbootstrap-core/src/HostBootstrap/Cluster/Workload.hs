{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}

module HostBootstrap.Cluster.Workload (
    PreparedChartWorkload,
    ClusterKey (..),
    PreparedChartParts,
    partsExecution,
    partsValues,
    partsActivationRevision,
    partsArtifact,
    partsRelease,
    partsNamespace,
    partsValuesDigest,
    partsImage,
    partsWorkloadKey,
    partsRole,
    partsEffects,
    partsClusterKey,
    partsCallDigest,
    partsObserved,
    partsOperation,
    partsPreconditions,
    describeChartWorkloadEffect,
    withPreparedActivatedChartWorkload,
    withPreparedChartWorkloadParts,
    settlePreparedChartWorkload,
    settlePreparedChartWorkloadUnchanged,
    withSettledChartWorkloadCleanup,
)
where

import qualified Crypto.Hash as Hash
import Data.ByteString (ByteString)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import HostBootstrap.Cluster.Reconcile (
    ClusterReadiness,
    clusterReadinessProbe,
    withClusterReadinessResourceHandle,
 )
import HostBootstrap.Cluster.Workload.Binding (ChartWorkloadBinding, chartWorkloadBindingWorkloadKey)
import HostBootstrap.Lifecycle.Dependency.Internal (
    ChartArtifactDigest (..),
    ChartCallDigest (..),
    ChartNamespace (..),
    ChartRelease (..),
    ChartValuesDigest (..),
    ClusterKey (..),
    ImageIdentity (..),
    ServiceRole (..),
    WorkloadKey (..),
 )
import HostBootstrap.Lifecycle.Execution (StepExecution)
import HostBootstrap.Lifecycle.Plan (ChartWorkloadResource, ClusterResource, PlannedResource, chartWorkloadResourceKeyKernel, withChartWorkloadResourceDetailsKernel)
import HostBootstrap.Lifecycle.Prepared (PreparedGate)
import HostBootstrap.Reconcile (
    BackendReconcileObservation,
    FailureDetail (..),
    Observed,
    PreparedOperation,
    PreparedPreconditions,
    PriorCommitProof,
    Provisioned,
    ReconcileError (..),
    ReconcileResult,
    RecoveryDisposition (DoNotRetry),
    ResourceHandle,
    Unclassified,
    completePreparedUnchanged,
    completeReconcile,
    plannedResourceKey,
    withPreparedStepChartWorkloadOperation,
    withReconcileResult,
 )

data PreparedChartWorkload scope planId chartId chartFrame clusterId clusterPhase operationKey callDigest attempt journalVersion where
    PreparedChartWorkload ::
        ChartWorkloadResource scope planId chartId chartFrame ->
        ClusterReadiness scope planId clusterId clusterPhase ->
        StepExecution scope planId ->
        ByteString ->
        Text ->
        ChartArtifactDigest ->
        ChartRelease ->
        ChartNamespace ->
        ChartValuesDigest ->
        ImageIdentity ->
        WorkloadKey ->
        ServiceRole ->
        [Text] ->
        ClusterKey ->
        ChartCallDigest ->
        ResourceHandle scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) Unclassified Observed ->
        PreparedOperation scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) operationKey callDigest attempt journalVersion ->
        PreparedPreconditions scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) operationKey callDigest attempt journalVersion ->
        PreparedChartWorkload scope planId chartId chartFrame clusterId clusterPhase operationKey callDigest attempt journalVersion

type role PreparedChartWorkload nominal nominal nominal nominal nominal nominal nominal nominal nominal nominal

-- | Describe the exact release revision to journal for the admitted workload.
describeChartWorkloadEffect ::
    ChartWorkloadResource scope planId chartId chartFrame ->
    ByteString ->
    Maybe Text ->
    Either ReconcileError (Text, Text, Text)
describeChartWorkloadEffect chart values revision
    | Just activationRevision <- revision
    , not (validActivationRevision activationRevision) =
        chartPreparationFailure "activation revision is not a canonical SHA-256 basename"
    | otherwise =
        withChartWorkloadResourceDetailsKernel chart $ \artifact release namespace valuesDigest image workloadKey _ _ role effects planDigest _ ->
            if digestText values /= valuesDigest
                then chartPreparationFailure "canonical values bytes differ from the admitted digest"
                else
                    let details = (artifact, release, namespace, valuesDigest, image, workloadKey, role, effects, planDigest)
                     in Right (chartWorkloadResourceKeyKernel chart, "ReservationOutcomeUnknown", callDigest details values revision)

chartPreparationFailure :: Text -> Either ReconcileError result
chartPreparationFailure reason = Left (Failure (FailureDetail "prepare chart workload" reason DoNotRetry))

withPreparedActivatedChartWorkload ::
    ChartWorkloadBinding scope planId chartId clusterId ->
    ChartWorkloadResource scope planId chartId chartFrame ->
    PlannedResource scope planId clusterId ClusterResource clusterFrame ->
    ClusterReadiness scope planId clusterId clusterPhase ->
    StepExecution scope planId ->
    ByteString ->
    Text ->
    PreparedGate ->
    (forall operationKey callDigest attempt journalVersion. PreparedChartWorkload scope planId chartId chartFrame clusterId clusterPhase operationKey callDigest attempt journalVersion -> result) ->
    IO (Either ReconcileError result)
withPreparedActivatedChartWorkload binding chart cluster readiness execution valuesBytes activationRevision gate consume
    | not (validActivationRevision activationRevision) = pure (chartPreparationFailure "activation revision is not a canonical SHA-256 basename")
    | withChartWorkloadResourceDetailsKernel chart (\_ _ _ _ _ workloadKey _ _ _ _ _ _ -> workloadKey /= chartWorkloadBindingWorkloadKey binding) =
        pure (chartPreparationFailure "the workload binding names another workload set")
    | otherwise = withPreparedChartWorkloadInternal chart cluster readiness execution valuesBytes activationRevision gate consume

withPreparedChartWorkloadInternal ::
    ChartWorkloadResource scope planId chartId chartFrame ->
    PlannedResource scope planId clusterId ClusterResource clusterFrame ->
    ClusterReadiness scope planId clusterId clusterPhase ->
    StepExecution scope planId ->
    ByteString ->
    Text ->
    PreparedGate ->
    (forall operationKey callDigest attempt journalVersion. PreparedChartWorkload scope planId chartId chartFrame clusterId clusterPhase operationKey callDigest attempt journalVersion -> result) ->
    IO (Either ReconcileError result)
withPreparedChartWorkloadInternal chart cluster readiness execution valuesBytes activationRevision gate consume =
    withChartWorkloadResourceDetailsKernel chart $ \artifact release namespace valuesDigest image workloadKey _ _ role effects _ clusterKey ->
        if plannedResourceKey cluster /= clusterKey
            then pure (chartPreparationFailure "chart declaration names another cluster resource")
            else case describeChartWorkloadEffect chart valuesBytes (Just activationRevision) of
                Left failure -> pure (Left failure)
                Right (_, _, digest) -> withClusterReadinessResourceHandle readiness $ \clusterHandle ->
                    withPreparedStepChartWorkloadOperation
                        execution
                        chart
                        clusterHandle
                        (clusterReadinessProbe readiness)
                        digest
                        Nothing
                        gate
                        (\_dependencyKeys observed prepared preconditions -> consume (PreparedChartWorkload chart readiness execution valuesBytes activationRevision (ChartArtifactDigest artifact) (ChartRelease release) (ChartNamespace namespace) (ChartValuesDigest valuesDigest) (ImageIdentity image) (WorkloadKey workloadKey) (ServiceRole role) effects (ClusterKey clusterKey) (ChartCallDigest digest) observed prepared preconditions))

{- | The parts of one prepared chart workload: each coordinate keeps its role type, and the
prepared operation and its preconditions are the ones the workload was minted with.
Only this module builds one.
-}
data PreparedChartParts scope planId chartId chartFrame operationKey callDigest attempt journalVersion = PreparedChartParts
    { partsExecution :: StepExecution scope planId
    , partsValues :: ByteString
    , partsActivationRevision :: Text
    , partsArtifact :: ChartArtifactDigest
    , partsRelease :: ChartRelease
    , partsNamespace :: ChartNamespace
    , partsValuesDigest :: ChartValuesDigest
    , partsImage :: ImageIdentity
    , partsWorkloadKey :: WorkloadKey
    , partsRole :: ServiceRole
    , partsEffects :: [Text]
    , partsClusterKey :: ClusterKey
    , partsCallDigest :: ChartCallDigest
    , partsObserved :: ResourceHandle scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) Unclassified Observed
    , partsOperation :: PreparedOperation scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) operationKey callDigest attempt journalVersion
    , partsPreconditions :: PreparedPreconditions scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) operationKey callDigest attempt journalVersion
    }

type role PreparedChartParts nominal nominal nominal nominal nominal nominal nominal nominal

withPreparedChartWorkloadParts ::
    PreparedChartWorkload scope planId chartId chartFrame clusterId clusterPhase operationKey callDigest attempt journalVersion ->
    (PreparedChartParts scope planId chartId chartFrame operationKey callDigest attempt journalVersion -> result) ->
    result
withPreparedChartWorkloadParts (PreparedChartWorkload _ _ execution values activationRevision artifact release namespace valuesDigest image workloadKey role effects clusterKey operationCallDigest observed prepared preconditions) consume =
    consume (PreparedChartParts execution values activationRevision artifact release namespace valuesDigest image workloadKey role effects clusterKey operationCallDigest observed prepared preconditions)

settlePreparedChartWorkload ::
    PreparedChartWorkload scope planId chartId chartFrame clusterId clusterPhase operationKey callDigest attempt journalVersion ->
    BackendReconcileObservation ->
    Either ReconcileError (ReconcileResult scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) Provisioned)
settlePreparedChartWorkload prepared observation =
    withPreparedChartWorkloadParts prepared $ \parts ->
        completeReconcile (partsObserved parts) (partsOperation parts) (partsPreconditions parts) observation

settlePreparedChartWorkloadUnchanged ::
    PreparedChartWorkload scope planId chartId chartFrame clusterId clusterPhase operationKey callDigest attempt journalVersion ->
    PriorCommitProof scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) ->
    Either ReconcileError (ReconcileResult scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) Provisioned)
settlePreparedChartWorkloadUnchanged prepared proof =
    withPreparedChartWorkloadParts prepared $ \parts ->
        completePreparedUnchanged (partsObserved parts) (partsOperation parts) (partsPreconditions parts) proof

withSettledChartWorkloadCleanup ::
    ChartWorkloadResource scope planId chartId chartFrame ->
    ReconcileResult scope planId chartId (ChartWorkloadResource scope planId chartId chartFrame) Provisioned ->
    (Text -> Text -> result) ->
    Either ReconcileError result
withSettledChartWorkloadCleanup chart settlement consume =
    withReconcileResult
        settlement
        (\_managed _receipt _change -> Right (withDetails consume))
        (\_foreign _observation -> failure "a foreign chart release cannot be cleaned up")
  where
    withDetails use =
        withChartWorkloadResourceDetailsKernel chart $ \_artifact release namespace _values _image _workloadKey _workloadDigest _activationFrame _role _effects _planDigest _clusterKey ->
            use release namespace
    failure reason = Left (Failure (FailureDetail "prepare chart workload cleanup" reason DoNotRetry))

digestText :: ByteString -> Text
digestText bytes = "sha256:" <> Text.pack (show (Hash.hash bytes :: Hash.Digest Hash.SHA256))

callDigest :: (Text, Text, Text, Text, Text, Text, Text, [Text], Text) -> ByteString -> Maybe Text -> Text
callDigest (artifact, release, namespace, valuesDigest, image, workloadKey, role, effects, planDigest) values activationRevision =
    digestText (TextEncoding.encodeUtf8 (Text.intercalate "\NUL" (artifact : release : namespace : valuesDigest : image : workloadKey : role : planDigest : maybe "" id activationRevision : effects)) <> values)

validActivationRevision :: Text -> Bool
validActivationRevision revision =
    Text.length revision == 64
        && Text.all (\character -> character >= '0' && character <= '9' || character >= 'a' && character <= 'f') revision
