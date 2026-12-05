{- | A service's durable root is minted only by the role engine from the platform's coordinate and
the selected service identity. The producer lives in a package-private module, so a project cannot
name a durable root of its own choosing.
-}
module ForgeServiceDurableRoot where

import HostBootstrap.Service.Program (ServiceDurableRoot, mintServiceDurableRoot)

forged :: ServiceDurableRoot ()
forged = mintServiceDurableRoot "/anywhere" "web"
