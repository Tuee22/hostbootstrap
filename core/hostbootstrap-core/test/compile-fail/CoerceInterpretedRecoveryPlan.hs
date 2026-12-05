{-# LANGUAGE EmptyDataDecls #-}

module CoerceInterpretedRecoveryPlan where

import Data.Coerce (coerce)
import HostBootstrap.Lifecycle.Session (InterpretedRecovery)

data Scope

data Plan

data Broker

newtype PlanAlias = PlanAlias Plan

change :: InterpretedRecovery Scope Plan -> InterpretedRecovery Scope PlanAlias
change = coerce
