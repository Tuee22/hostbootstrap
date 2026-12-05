{-# LANGUAGE EmptyDataDecls #-}

module CoerceCurrentBrokerAdmissionScope where

import Data.Coerce (coerce)
import HostBootstrap.Lifecycle.Session (CurrentBrokerSessionAdmission)

data Scope

data Plan

data Broker

newtype ScopeAlias = ScopeAlias Scope

change :: CurrentBrokerSessionAdmission Scope Plan Broker -> CurrentBrokerSessionAdmission ScopeAlias Plan Broker
change = coerce
