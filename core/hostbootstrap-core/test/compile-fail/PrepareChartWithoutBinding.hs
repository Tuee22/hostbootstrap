module PrepareChartWithoutBinding where

import Data.ByteString (ByteString)
import Data.Text (Text)
import HostBootstrap.Cluster.Backend (withPreparedActivatedChartWorkload)
import HostBootstrap.Cluster.Reconcile (ClusterReadiness)
import HostBootstrap.Lifecycle.Execution (StepExecution)
import HostBootstrap.Lifecycle.Prepared (PreparedGate)
import HostBootstrap.ProjectPlan (ChartWorkloadResource, ClusterResource, PlannedResource)
import HostBootstrap.Reconcile (ReconcileError)

-- Preparing a chart needs the witness that its declaration matches the planned workload set and partition.
prepareWithoutBinding ::
    ChartWorkloadResource scope planId chartId chartFrame ->
    PlannedResource scope planId clusterId ClusterResource clusterFrame ->
    ClusterReadiness scope planId clusterId clusterPhase ->
    StepExecution scope planId ->
    ByteString ->
    Text ->
    PreparedGate ->
    IO (Either ReconcileError ())
prepareWithoutBinding chart cluster readiness execution values revision gate =
    withPreparedActivatedChartWorkload chart cluster readiness execution values revision gate (const ())
