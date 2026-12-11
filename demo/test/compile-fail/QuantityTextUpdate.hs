{- | A record update of a refined config value must not compile. The refined values are reachable
only through their smart producers, so 'HostBootstrapDemo.Config' exports read-only getter
functions and no field label that a record update could name.
-}
module QuantityTextUpdate (bypass) where

import HostBootstrapDemo.Config (Quantity, quantityText)

bypass :: Quantity -> Quantity
bypass value = value{quantityText = "unbounded"}
