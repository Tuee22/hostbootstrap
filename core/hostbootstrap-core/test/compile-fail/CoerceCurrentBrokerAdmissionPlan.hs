{-# LANGUAGE EmptyDataDecls #-}

module CoerceCurrentBrokerAdmissionPlan where

import Data.Coerce (coerce)
import HostBootstrap.Lifecycle.Session (CurrentBrokerSessionAdmission)

data Scope

data Plan

data Broker

newtype PlanAlias = PlanAlias Plan

change :: CurrentBrokerSessionAdmission Scope Plan Broker -> CurrentBrokerSessionAdmission Scope PlanAlias Broker
change = coerce
