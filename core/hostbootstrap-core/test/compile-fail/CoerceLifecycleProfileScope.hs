{-# LANGUAGE EmptyDataDecls #-}

module CoerceLifecycleProfileScope where

import Data.Coerce (coerce)
import HostBootstrap.Lifecycle.Mode (LifecycleProfile)
import HostBootstrap.ProjectScope (Production)

data Project

newtype ScopeAlias = ScopeAlias (Production Project)

coerceProfile :: LifecycleProfile ScopeAlias -> LifecycleProfile (Production Project)
coerceProfile = coerce
