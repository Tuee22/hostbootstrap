module ForgeHarnessCloseAuthorization where

import HostBootstrap.Lifecycle.Mode (HarnessCloseAuthorization (..))

data Project
data Run

-- The sole producer of this witness is the lifecycle module itself; its
-- constructor is not exported, so a caller cannot build one.
forged :: HarnessCloseAuthorization Project Run
forged = HarnessCloseAuthorization
