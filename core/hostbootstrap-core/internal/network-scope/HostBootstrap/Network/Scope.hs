{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE KindSignatures #-}
{-# LANGUAGE StandaloneDeriving #-}

{- | The three network scopes and their term-level tags.

This module is a leaf, like "HostBootstrap.Network.Port": it names no endpoint,
exposure, or cluster, so the cluster backend that inspects a relay and the
reachability vocabulary above it can both index by the same scope. The
reachability vocabulary re-exports it, because that is where a reader looks for
what a scope is.
-}
module HostBootstrap.Network.Scope (
    NetworkScope (..),
    ScopeName (..),
    scopeNameOf,
)
where

{- | Where a network name resolves. The three scopes the composition chain
actually crosses (§ U): the metal host, a provider VM guest, and the inside of
the cluster.
-}
data NetworkScope
    = -- | resolvable on the machine running the project binary
      HostLocal
    | -- | resolvable inside the provider VM guest
      VmLocal
    | -- | resolvable only from inside the cluster network
      ClusterOnly
    deriving (Eq, Show)

-- | A term-level tag for a scope, so a value can report its own index.
data ScopeName (scope :: NetworkScope) where
    HostLocalName :: ScopeName 'HostLocal
    VmLocalName :: ScopeName 'VmLocal
    ClusterOnlyName :: ScopeName 'ClusterOnly

deriving instance Eq (ScopeName scope)

deriving instance Show (ScopeName scope)

scopeNameOf :: ScopeName scope -> NetworkScope
scopeNameOf HostLocalName = HostLocal
scopeNameOf VmLocalName = VmLocal
scopeNameOf ClusterOnlyName = ClusterOnly
