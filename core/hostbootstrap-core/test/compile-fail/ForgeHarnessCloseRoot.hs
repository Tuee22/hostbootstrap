module ForgeHarnessCloseRoot where

import HostBootstrap.Lifecycle.Mode (HarnessCloseRoot (..))

data Project
data Run
data Broker

-- The sole producer of this witness is the lifecycle module itself; its
-- constructor is not exported, so a caller cannot build one.
forged :: HarnessCloseRoot Project Run Broker
forged = HarnessCloseRoot
