module ForgeClosedAbandonedHarnessRuns where

import HostBootstrap.Lifecycle.Mode (ClosedAbandonedHarnessRuns (..))

data Project

-- The sole producer of this witness is the lifecycle module itself; its
-- constructor is not exported, so a caller cannot build one.
forged :: ClosedAbandonedHarnessRuns Project
forged = ClosedAbandonedHarnessRuns
