{-# LANGUAGE OverloadedStrings #-}

{- | The registry Deployment as a managed, cluster-hosted resource.

A project applies the registry Deployment through its own tool; this module owns
the part that is about the plan rather than the tool: what a read of the live
Deployment means, how an acquisition settles against it, and what a later
consumer's probe reports from it.

The resource generation orders by incarnation and then by specification: the
Deployment's @metadata.creationTimestamp@ in seconds, scaled by
'specRevisionSpan', plus its @metadata.generation@.  The API server advances the
latter whenever the specification changes and restarts it at 1 for a recreated
Deployment, so the creation instant is what keeps a Deployment applied after a
release strictly newer than the released one.  A respecified or replaced
Deployment is therefore a different generation of the same resource.  The
Deployment carries no observation version of its own, so a probe reports the
version of the record it is consulted against.  The generation is therefore the
quantity that can drift, and it is read from the cluster on every probe; the
freshness check that compares it with the managed handle is
'HostBootstrap.Readiness.awaitManagedPlanReady' (or 'HostBootstrap.Readiness.planDependencyProbe'
for an operation that owns a resource).

The prepared acquisition is 'HostBootstrap.Reconcile.withPreparedRegistryDeployment'.
-}
module HostBootstrap.Registry.Deployment (
    RegistryDeploymentObservation (..),
    registryDeploymentStatusJsonPath,
    parseRegistryDeploymentObservation,
    registryDeploymentNotFound,
    registryDeploymentGeneration,
    settleRegistryDeployment,
    registryServingReport,
)
where

import Data.Char (isDigit)
import Data.List (isInfixOf)
import Data.Text (Text)
import qualified Data.Text as Text
import Data.Word (Word64)
import HostBootstrap.Readiness (
    BackendReady (..),
    ProbeConflict (..),
    ProbeResult (..),
 )
import HostBootstrap.Reconcile (
    BackendReconcileObservation (..),
    FailureDetail (..),
    Managed,
    Observed,
    PreparedOperation,
    PreparedPreconditions,
    Provisioned,
    ReconcileError (..),
    ReconcileResult,
    RecoveryDisposition (..),
    RegistryResource,
    ResourceHandle,
    Unclassified,
    completeReconcile,
    resourceHandleObservationVersion,
 )
import Text.Read (readMaybe)

{- | What a read of the live registry Deployment reported.  It is plan-independent
backend data: holding one authorizes nothing.
-}
data RegistryDeploymentObservation
    = RegistryDeploymentAbsent
    | {- | The Deployment's resource generation, and whether its rollout is
      complete: the controller has observed that generation and every desired
      replica is updated and available.
      -}
      RegistryDeploymentPresent Word64 Bool
    deriving (Eq, Show)

{- | The @kubectl get deployment/registry -o jsonpath=...@ template whose output
'parseRegistryDeploymentObservation' reads: creation timestamp, generation, observed generation, desired,
total, updated, and available replicas, separated by slashes.  An unset status
field renders as an empty field and reads as zero.
-}
registryDeploymentStatusJsonPath :: String
registryDeploymentStatusJsonPath =
    "jsonpath={.metadata.creationTimestamp}/{.metadata.generation}/{.status.observedGeneration}/{.spec.replicas}/{.status.replicas}/{.status.updatedReplicas}/{.status.availableReplicas}"

-- | Read the output of 'registryDeploymentStatusJsonPath'.
parseRegistryDeploymentObservation :: String -> Either Text RegistryDeploymentObservation
parseRegistryDeploymentObservation raw =
    case Text.splitOn "/" (Text.strip (Text.pack raw)) of
        [created, generation, observed, desired, total, updated, available] -> do
            createdValue <- creationSeconds created
            generationValue <- count "generation" generation
            observedValue <- count "observed generation" observed
            desiredValue <- count "desired replicas" desired
            totalValue <- count "total replicas" total
            updatedValue <- count "updated replicas" updated
            availableValue <- count "available replicas" available
            if generationValue == 0 || generationValue >= specRevisionSpan
                then Left ("the registry Deployment reported an unusable generation: " <> generation)
                else
                    Right
                        ( RegistryDeploymentPresent
                            (createdValue * specRevisionSpan + generationValue)
                            ( observedValue == generationValue
                                && desiredValue > 0
                                && totalValue == desiredValue
                                && updatedValue == desiredValue
                                && availableValue == desiredValue
                            )
                        )
        _ -> Left ("the registry Deployment status has an unexpected shape: " <> Text.pack raw)
  where
    count :: Text -> Text -> Either Text Word64
    count field value
        | Text.null value = Right 0
        | otherwise =
            maybe
                (Left ("the registry Deployment " <> field <> " is not a count: " <> value))
                Right
                (readMaybe (Text.unpack value))

-- | The room one incarnation has for specification revisions.
specRevisionSpan :: Word64
specRevisionSpan = 1048576

{- | Seconds since the Unix epoch of the API server's canonical RFC 3339 UTC
timestamp (@YYYY-MM-DDThh:mm:ssZ@). Any other spelling, or an instant before the
epoch, is refused rather than guessed at.
-}
creationSeconds :: Text -> Either Text Word64
creationSeconds raw = case Text.unpack raw of
    [y1, y2, y3, y4, '-', m1, m2, '-', d1, d2, 'T', h1, h2, ':', n1, n2, ':', s1, s2, 'Z']
        | all isDigit [y1, y2, y3, y4, m1, m2, d1, d2, h1, h2, n1, n2, s1, s2] ->
            let year = read [y1, y2, y3, y4] :: Word64
                month = read [m1, m2]
                day = read [d1, d2]
                hour = read [h1, h2]
                minute = read [n1, n2]
                second = read [s1, s2]
             in if year >= 1970 && month >= 1 && month <= 12 && day >= 1 && day <= 31 && hour < 24 && minute < 60 && second <= 60
                    then Right (daysSinceEpoch year month day * 86400 + hour * 3600 + minute * 60 + second)
                    else refused
    _ -> refused
  where
    refused = Left ("the registry Deployment creation timestamp is unreadable: " <> raw)
    -- Days from 1970-01-01, counting the year from March so leap days fall last.
    daysSinceEpoch year month day =
        let shifted = if month <= 2 then year - 1 else year
            era = shifted `div` 400
            ofEra = shifted - era * 400
            ofYear = (153 * (if month > 2 then month - 3 else month + 9) + 2) `div` 5 + day - 1
         in era * 146097 + ofEra * 365 + ofEra `div` 4 - ofEra `div` 100 + ofYear - 719468

-- | Whether a failed read's diagnostic says the Deployment does not exist.
registryDeploymentNotFound :: String -> Bool
registryDeploymentNotFound diagnostic = "(NotFound)" `isInfixOf` diagnostic

-- | The generation a prepared acquisition observed before applying, if the Deployment existed.
registryDeploymentGeneration :: RegistryDeploymentObservation -> Maybe Word64
registryDeploymentGeneration RegistryDeploymentAbsent = Nothing
registryDeploymentGeneration (RegistryDeploymentPresent generation _) = Just generation

{- | Settle a prepared registry acquisition against the Deployment read after the
project applied it.

The Deployment must exist and be fully rolled out: an absent or still-rolling
Deployment is a retryable 'Failure', never a managed handle.  A Deployment whose
generation equals the one observed before applying is a repaired resource;
anything else (a new Deployment, or a respecified one) is created at the
generation the cluster reports.
-}
settleRegistryDeployment ::
    ResourceHandle scope planId id RegistryResource Unclassified Observed ->
    PreparedOperation scope planId id RegistryResource operationKey callDigest attempt journalVersion ->
    PreparedPreconditions scope planId id RegistryResource operationKey callDigest attempt journalVersion ->
    Maybe Word64 ->
    RegistryDeploymentObservation ->
    Either ReconcileError (ReconcileResult scope planId id RegistryResource Provisioned)
settleRegistryDeployment observed prepared preconditions prior after = case after of
    RegistryDeploymentAbsent ->
        unsettled "the registry Deployment is absent after it was applied"
    RegistryDeploymentPresent _ False ->
        unsettled "the registry Deployment has not finished rolling out"
    RegistryDeploymentPresent generation True
        | prior == Just generation -> completeReconcile observed prepared preconditions (BackendRepaired generation)
        | otherwise -> completeReconcile observed prepared preconditions (BackendCreated generation)
  where
    unsettled reason = Left (Failure (FailureDetail "settle registry deployment" reason ReprobeBeforeRetry))

{- | A registry probe's report from one read of the live Deployment, held against the
managed handle the consumer carries.

A rolled-out Deployment reports the generation the cluster holds and the handle's
record version; a replaced or respecified Deployment therefore reports a generation
the handle does not hold, and the freshness check refuses it.  A Deployment that is
gone is an ownership conflict, not an unready one: retrying cannot restore it.
-}
registryServingReport ::
    ResourceHandle scope planId id RegistryResource Managed phase ->
    RegistryDeploymentObservation ->
    ProbeResult (BackendReady ())
registryServingReport handle observation = case observation of
    RegistryDeploymentAbsent ->
        ProbeConflicted
            ( ProbeConflict
                "a registry Deployment at the managed generation"
                "no registry Deployment"
                "redeploy the registry"
            )
    RegistryDeploymentPresent _ False -> NotReady "the registry Deployment is still rolling out"
    RegistryDeploymentPresent generation True ->
        ProbeReady (BackendReady generation 1 (resourceHandleObservationVersion handle) ())
