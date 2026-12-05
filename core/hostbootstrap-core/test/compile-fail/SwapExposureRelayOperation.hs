{- | The relay and the ownership operation are distinct coordinates: an exposure
identity cannot be assembled with them transposed.
-}
module SwapExposureRelayOperation where

import HostBootstrap.Network

transposed :: OwnershipOperation -> RelayIdentity -> ClusterGeneration -> RuntimeIdentity
transposed operation relay generation = RuntimeIdentity operation generation relay
