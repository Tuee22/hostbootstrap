module ForgeVerifiedAllSessionsClosed where

import HostBootstrap.Lifecycle.Session (VerifiedAllSessionsClosed (..))

data Scope
data Plan

-- The sole producer of this witness is the lifecycle module itself; its
-- constructor is not exported, so a caller cannot build one.
forged :: VerifiedAllSessionsClosed Scope Plan
forged = VerifiedAllSessionsClosed
