{- | A record update of a refined config value must not compile. The refined values are reachable
only through their smart producers, so 'HostBootstrapDemo.Config' exports read-only getter
functions and no field label that a record update could name.
-}
module HaReplicasUpdate (bypass) where

import HostBootstrapDemo.Config (HaReplicas, haReplicasNat)

bypass :: HaReplicas -> HaReplicas
bypass value = value{haReplicasNat = 9}
