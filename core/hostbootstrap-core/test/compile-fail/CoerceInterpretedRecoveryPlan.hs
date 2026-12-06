{-# LANGUAGE EmptyDataDecls #-}

module CoerceInterpretedRecoveryPlan where

import Data.Coerce (coerce)
import HostBootstrap.Lifecycle.Session (InterpretedRecovery)

data Scope

data Plan

data Broker

newtype PlanAlias = PlanAlias Plan

change :: InterpretedRecovery session Scope Plan -> InterpretedRecovery session Scope PlanAlias
change = coerce
