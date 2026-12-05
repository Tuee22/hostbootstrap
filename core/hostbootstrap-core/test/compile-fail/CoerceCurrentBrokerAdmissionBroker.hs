{-# LANGUAGE EmptyDataDecls #-}

module CoerceCurrentBrokerAdmissionBroker where

import Data.Coerce (coerce)
import HostBootstrap.Lifecycle.Session (CurrentBrokerSessionAdmission)

data Scope

data Plan

data Broker

newtype BrokerAlias = BrokerAlias Broker

change :: CurrentBrokerSessionAdmission Scope Plan Broker -> CurrentBrokerSessionAdmission Scope Plan BrokerAlias
change = coerce
