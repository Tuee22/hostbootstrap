{-# LANGUAGE EmptyDataDecls #-}

module CoerceSessionManifestPlan where

import Data.Coerce (coerce)
import HostBootstrap.Lifecycle.Session (VerifiedSessionManifest)

data Scope

data Plan

data Broker

newtype PlanAlias = PlanAlias Plan

change :: VerifiedSessionManifest Scope Plan -> VerifiedSessionManifest Scope PlanAlias
change = coerce
