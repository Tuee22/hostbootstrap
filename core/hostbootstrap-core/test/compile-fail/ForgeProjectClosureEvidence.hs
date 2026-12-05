module ForgeProjectClosureEvidence where

import HostBootstrap.Lifecycle.Mode (ProjectClosureEvidence (..))

data Scope

-- The sole producer of this witness is the lifecycle module itself; its
-- constructor is not exported, so a caller cannot build one.
forged :: ProjectClosureEvidence Scope
forged = ProjectClosureEvidence
