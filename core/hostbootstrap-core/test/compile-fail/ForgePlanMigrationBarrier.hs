module ForgePlanMigrationBarrier where

import HostBootstrap.Lifecycle.Mode (PlanMigrationBarrier (..))

data Project
data OldPlan
data NewPlan

-- The sole producer of this witness is the lifecycle module itself; its
-- constructor is not exported, so a caller cannot build one.
forged :: PlanMigrationBarrier Project OldPlan NewPlan
forged = PlanMigrationBarrier
