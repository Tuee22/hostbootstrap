{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}

{- | Pure, caller-free binding between one admitted chart declaration and the
generative workload/partition values that implement it.

A match yields the opaque 'ChartWorkloadBinding'. Its constructor is not
exported, and 'HostBootstrap.Cluster.Workload.withPreparedActivatedChartWorkload'
requires it for the same chart and cluster resources, so a chart cannot be
prepared against a workload set and partition that its declaration does not name.
-}
module HostBootstrap.Cluster.Workload.Binding (
    ChartWorkloadBinding,
    withMatchingChartWorkloadDeclaration,
    withChartWorkloadBindingDetails,
    chartWorkloadBindingWorkloadKey,
    chartWorkloadBindingWorkloadDigest,
)
where

import Data.Text (Text)
import HostBootstrap.Cluster.Budget (
    BudgetPartition,
    PlannedWorkloadSet,
    plannedWorkloadSetDeclarationKey,
    workloadPartitionDigest,
 )
import HostBootstrap.Lifecycle.Plan (
    ChartWorkloadResource,
    ClusterResource,
    PlannedResource,
    chartWorkloadResourceFrameKernel,
    withChartWorkloadResourceDetailsKernel,
 )
import HostBootstrap.ProjectPlan (plannedResourceFrame, plannedResourceKey)
import HostBootstrap.Reconcile (plannedResourcePlanDigest)

{- | Evidence that one chart's declared workload key and digest equal the ones
derived from the admitted plan's workload set and partition. The indices are the
chart's and the cluster's, so it cannot stand for another resource.
-}
data ChartWorkloadBinding scope planId chartId clusterId
    = ChartWorkloadBinding Text Text Text Text Text Text Text [Text] Text Text

type role ChartWorkloadBinding nominal nominal nominal nominal

withMatchingChartWorkloadDeclaration ::
    ChartWorkloadResource scope planId chartId chartFrame ->
    PlannedResource scope planId clusterId ClusterResource clusterFrame ->
    PlannedWorkloadSet scope planId workloadSetId ->
    BudgetPartition scope planId budgetId provider capabilityId wallSpecId workloadSetId partitionId ->
    (ChartWorkloadBinding scope planId chartId clusterId -> result) ->
    Either Text result
withMatchingChartWorkloadDeclaration chart cluster workloads partition consume =
    withChartWorkloadResourceDetailsKernel chart $ \artifact release namespace values image key digest _activationFrame role effects planDigest clusterKey -> do
        require
            "the chart resource and cluster resource have different frames"
            (chartWorkloadResourceFrameKernel chart == plannedResourceFrame cluster)
        require
            "the chart declaration names another cluster resource"
            (clusterKey == plannedResourceKey cluster)
        require
            "the chart declaration belongs to another stable plan"
            (planDigest == plannedResourcePlanDigest cluster)
        require
            "the chart declaration key differs from the planned workload set"
            (key == plannedWorkloadSetDeclarationKey workloads)
        require
            "the chart declaration digest differs from the workload partition"
            (digest == workloadPartitionDigest workloads partition)
        pure (consume (ChartWorkloadBinding artifact release namespace values image key role effects planDigest digest))
  where
    require _ True = Right ()
    require reason False = Left reason

-- | The matched declaration's coordinates, as the chart resource declared them.
withChartWorkloadBindingDetails ::
    ChartWorkloadBinding scope planId chartId clusterId ->
    (Text -> Text -> Text -> Text -> Text -> Text -> Text -> [Text] -> Text -> result) ->
    result
withChartWorkloadBindingDetails (ChartWorkloadBinding artifact release namespace values image key role effects planDigest _) consume =
    consume artifact release namespace values image key role effects planDigest

-- | The workload-set key the chart declared and the planned set carries.
chartWorkloadBindingWorkloadKey :: ChartWorkloadBinding scope planId chartId clusterId -> Text
chartWorkloadBindingWorkloadKey (ChartWorkloadBinding _ _ _ _ _ key _ _ _ _) = key

-- | The workload-partition digest the chart declared and the plan derived.
chartWorkloadBindingWorkloadDigest :: ChartWorkloadBinding scope planId chartId clusterId -> Text
chartWorkloadBindingWorkloadDigest (ChartWorkloadBinding _ _ _ _ _ _ _ _ _ digest) = digest
