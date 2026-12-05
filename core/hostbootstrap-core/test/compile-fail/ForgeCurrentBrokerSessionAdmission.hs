module ForgeCurrentBrokerSessionAdmission where

import HostBootstrap.Lifecycle.Session (CurrentBrokerSessionAdmission (..))

data Scope
data Plan
data Broker

-- The sole producer of this witness is the lifecycle module itself; its
-- constructor is not exported, so a caller cannot build one.
forged :: CurrentBrokerSessionAdmission Scope Plan Broker
forged = CurrentBrokerSessionAdmission
