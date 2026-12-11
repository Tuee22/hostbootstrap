module SwapCarriedGenerationVersion where

import Data.ByteString (ByteString)
import Data.Text (Text)
import HostBootstrap.Lifecycle.Execution.Core (
    CarriedFrame,
    CarriedOperation,
    CarriedResource,
    ObservationVersion,
    ResourceGeneration,
    mintSettledCarriedResource,
 )

-- The observation version is passed where the generation is expected.
swapped :: Text -> ResourceGeneration -> ObservationVersion -> CarriedFrame -> CarriedOperation -> ByteString -> CarriedResource
swapped key generation version frame operation bytes =
    mintSettledCarriedResource key version generation frame operation True Nothing bytes
