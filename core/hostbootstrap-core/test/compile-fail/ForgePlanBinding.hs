module ForgePlanBinding where

import Data.Text (Text)
import HostBootstrap.Lifecycle.Dependency.Internal (PlanBinding (MintedPlanBinding))

forge :: Text -> Text -> PlanBinding scope planId
forge = MintedPlanBinding
