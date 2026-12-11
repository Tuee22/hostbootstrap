module CoerceChartWorkloadResourceRoles where

import Data.Coerce (coerce)
import HostBootstrap.ProjectPlan (ChartWorkloadResource)

data ChartScopeA
data ChartScopeB
data ChartPlanA
data ChartPlanB
data ChartResourceA
data ChartResourceB
data ChartFrameA
data ChartFrameB

type BaselineChart =
    ChartWorkloadResource ChartScopeA ChartPlanA ChartResourceA ChartFrameA

wrongChartScope ::
    BaselineChart ->
    ChartWorkloadResource ChartScopeB ChartPlanA ChartResourceA ChartFrameA
wrongChartScope = coerce

wrongChartPlan ::
    BaselineChart ->
    ChartWorkloadResource ChartScopeA ChartPlanB ChartResourceA ChartFrameA
wrongChartPlan = coerce

wrongChartResource ::
    BaselineChart ->
    ChartWorkloadResource ChartScopeA ChartPlanA ChartResourceB ChartFrameA
wrongChartResource = coerce

wrongChartFrame ::
    BaselineChart ->
    ChartWorkloadResource ChartScopeA ChartPlanA ChartResourceA ChartFrameB
wrongChartFrame = coerce
