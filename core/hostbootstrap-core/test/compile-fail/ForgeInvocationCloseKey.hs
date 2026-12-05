module ForgeInvocationCloseKey where

import HostBootstrap.Lifecycle.Mode (InvocationCloseKey (..))

-- The sole producer of this witness is the lifecycle module itself; its
-- constructor is not exported, so a caller cannot build one.
forged :: InvocationCloseKey
forged = InvocationCloseKey
