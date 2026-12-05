{- | An observation of a blob route is produced only from an inspection and a probe
answer. Applying its constructor positionally would let a caller copy the plan's own
service, port, and identity into it.
-}
module ForgeBlobRouteObservation where

import HostBootstrap.RegistryPlan

forged :: BlobRouteObservation
forged = BlobRouteObservation (BlobHeadProbe "sha256:x") "registry" undefined Nothing 200 Nothing 1
