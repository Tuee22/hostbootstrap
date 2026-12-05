module ForgeRecoveredForestSettled where

import HostBootstrap.Lifecycle.Mode (RecoveredForestSettled (..))

data Scope
data Plan
data Broker

-- The sole producer of this witness is the lifecycle module itself; its
-- constructor is not exported, so a caller cannot build one.
forged :: RecoveredForestSettled Scope Plan Broker
forged = RecoveredForestSettled
