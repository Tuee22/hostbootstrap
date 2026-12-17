{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE KindSignatures #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE StandaloneDeriving #-}

{- | The closed reachability relation between network scopes.

This module is a leaf above "HostBootstrap.Network.Scope": it names no endpoint, exposure,
or cluster, so the relation can be read, tested, and qualified without the cluster backend
that the endpoint vocabulary sits above. That vocabulary re-exports it, because it is where
a reader looks for what a client can reach.
-}
module HostBootstrap.Network.Reachability (
    Reachability (..),
    reachabilityClientScope,
    reachabilityEndpointScope,
    decideReachability,
    reachableFrom,
)
where

import Data.Maybe (isJust)
import HostBootstrap.Network.Scope (NetworkScope (..), ScopeName (..))

{- | The closed relation "a client in @client@ can reach an endpoint in
@endpoint@".

Every legal pair is a constructor and there are no others: 'HostReachesHost',
'VmReachesVm', 'VmReachesCluster', and 'ClusterReachesCluster'. The five absent
pairs are the point of the module: host to cluster, host to VM, VM to host,
cluster to host, and cluster to VM are all unreachable. In particular there is no
@HostReachesCluster@, because a host-local client genuinely cannot resolve an
in-cluster Service name, and no constructor lets a cluster client reach a
host-local endpoint.
-}
data Reachability (client :: NetworkScope) (endpoint :: NetworkScope) where
    HostReachesHost :: Reachability 'HostLocal 'HostLocal
    VmReachesVm :: Reachability 'VmLocal 'VmLocal
    VmReachesCluster :: Reachability 'VmLocal 'ClusterOnly
    ClusterReachesCluster :: Reachability 'ClusterOnly 'ClusterOnly

deriving instance Eq (Reachability client endpoint)

deriving instance Show (Reachability client endpoint)

reachabilityClientScope :: Reachability client endpoint -> NetworkScope
reachabilityClientScope HostReachesHost = HostLocal
reachabilityClientScope VmReachesVm = VmLocal
reachabilityClientScope VmReachesCluster = VmLocal
reachabilityClientScope ClusterReachesCluster = ClusterOnly

reachabilityEndpointScope :: Reachability client endpoint -> NetworkScope
reachabilityEndpointScope HostReachesHost = HostLocal
reachabilityEndpointScope VmReachesVm = VmLocal
reachabilityEndpointScope VmReachesCluster = ClusterOnly
reachabilityEndpointScope ClusterReachesCluster = ClusterOnly

{- | The decision behind the relation: a witness for each of the four legal pairs and
'Nothing' for the five absent ones. All nine clauses are written out with no
wildcard, so adding a scope is a compile error here rather than a silent
'Nothing'.
-}
decideReachability :: ScopeName client -> ScopeName endpoint -> Maybe (Reachability client endpoint)
decideReachability HostLocalName HostLocalName = Just HostReachesHost
decideReachability HostLocalName VmLocalName = Nothing
decideReachability HostLocalName ClusterOnlyName = Nothing
decideReachability VmLocalName HostLocalName = Nothing
decideReachability VmLocalName VmLocalName = Just VmReachesVm
decideReachability VmLocalName ClusterOnlyName = Just VmReachesCluster
decideReachability ClusterOnlyName HostLocalName = Nothing
decideReachability ClusterOnlyName VmLocalName = Nothing
decideReachability ClusterOnlyName ClusterOnlyName = Just ClusterReachesCluster

{- | The term-level view of the same relation, for rendering and diagnostics.
It is defined through 'decideReachability', so the two views cannot drift.
-}
reachableFrom :: NetworkScope -> NetworkScope -> Bool
reachableFrom client endpoint =
    withScopeName client $ \c -> withScopeName endpoint $ \e -> isJust (decideReachability c e)

withScopeName :: NetworkScope -> (forall scope. ScopeName scope -> result) -> result
withScopeName HostLocal use = use HostLocalName
withScopeName VmLocal use = use VmLocalName
withScopeName ClusterOnly use = use ClusterOnlyName
