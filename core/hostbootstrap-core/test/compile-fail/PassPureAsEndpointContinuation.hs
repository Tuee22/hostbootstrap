module PassPureAsEndpointContinuation where

import Data.ByteString (ByteString)
import Data.Text (Text)
import HostBootstrap.Handoff.Relay (BrokerLink, withProviderDependencyReprobeEndpointKernel)

-- The endpoint's continuation must finish with a unit result, so the installed
-- link, which carries the endpoint, cannot be returned out of the exchange
-- that owns it.
leakInstalledLink :: BrokerLink scope generation -> ByteString -> IO (Either Text ())
leakInstalledLink link bundle =
    withProviderDependencyReprobeEndpointKernel link bundle (\_ -> pure (Right [])) pure
