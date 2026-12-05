{- | An acquired resource is minted only by the engine's Ready phase. The producer lives in a
package-private module, so the public program module does not export it and a project cannot
name a resource the engine never acquired.
-}
module ForgeAcquiredResource where

import Data.Text (Text)
import HostBootstrap.Service.Program (ReadyServiceHandles, readyServiceHandles)

forged :: [Text] -> ReadyServiceHandles ()
forged = readyServiceHandles
