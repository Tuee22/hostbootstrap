{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE KindSignatures #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}
{-# LANGUAGE StandaloneDeriving #-}

{- | Scope-indexed network endpoints and the closed reachability relation
between them.

A hostname is not evidence. @localhost:<runtime-port>@ is reachable from the host and
meaningless inside a pod; @object-store.default.svc:9000@ is reachable from a pod and
unresolvable on the host. Both are just strings, so any code that decides
"can this client reach that endpoint?" by inspecting text is guessing — and the
demo's registry did exactly that, redirecting a host Docker client to a
cluster-only object-store address it could never resolve.

Here the scope is a type index. An 'Endpoint' carries the scope it lives in, a
'NetworkClient' carries the scope it dials from, and 'Reachability' is a closed
GADT whose constructors enumerate every legal pair. There is deliberately **no**
@Reachability 'HostLocal 'ClusterOnly@ constructor, so a host-local client
cannot be handed a cluster-only endpoint at all: the bad redirect is not a
runtime error to be checked, it is unrepresentable.

Constructors for the opaque values are private; an endpoint is minted only by a
scope-specific smart constructor that validates its authority text.
-}
module HostBootstrap.Network (
    -- * Scopes
    NetworkScope (..),
    ScopeName (..),
    scopeNameOf,

    -- * Opaque scope-indexed values
    Endpoint,
    endpointAuthority,
    endpointScope,
    clusterOnlyEndpoint,
    NetworkClient,
    clientScope,
    hostLocalClient,
    vmLocalClient,
    clusterOnlyClient,

    -- * The closed reachability relation
    Reachability (..),
    reachabilityClientScope,
    reachabilityEndpointScope,
    reachableFrom,
    decideReachability,

    -- * Ports
    Port,
    mkPort,
    portNumber,

    -- * Exposure
    Exposure,
    exposureEndpoint,
    exposurePort,
    exposureService,
    exposureRuntimeIdentity,
    RelayIdentity (..),
    ClusterGeneration (..),
    OwnershipOperation (..),
    RuntimeIdentity (..),
    resolvedHostExposure,
    resolvedVmExposure,
    clusterServiceExposure,

    -- * Errors
    NetworkError (..),
)
where

import Data.Char (isDigit, isSpace)
import Data.Maybe (isJust)
import Data.Text (Text)
import qualified Data.Text as Text
import HostBootstrap.Cluster.Backend (
    ClusterGeneration (..),
    OwnershipOperation (..),
    RelayIdentity (..),
    ResolvedExposure,
    RuntimeIdentity (..),
    resolvedExposureHostPort,
    resolvedExposureListenAddress,
    resolvedExposureRuntimeIdentity,
    resolvedExposureService,
 )
import HostBootstrap.Network.Port (Port, mkPort, portNumber)
import HostBootstrap.Network.Scope (NetworkScope (..), ScopeName (..), scopeNameOf)

data NetworkError
    = -- | the authority text is empty, whitespace-bearing, or scheme-bearing
      InvalidEndpointAuthority Text String
    | -- | a port outside 1..65535
      InvalidEndpointPort Int
    deriving (Eq, Show)

{- | A network authority (@host:port@ or a DNS name) together with the scope it
resolves in. Opaque: the only way to obtain one is a scope-specific smart
constructor, so no caller can relabel a cluster address as host-local.
-}
data Endpoint (scope :: NetworkScope) = Endpoint (ScopeName scope) Text

deriving instance Eq (Endpoint scope)

instance Show (Endpoint scope) where
    show (Endpoint name authority) =
        "Endpoint " ++ show (scopeNameOf name) ++ " " ++ show authority

endpointAuthority :: Endpoint scope -> Text
endpointAuthority (Endpoint _ authority) = authority

endpointScope :: Endpoint scope -> NetworkScope
endpointScope (Endpoint name _) = scopeNameOf name

mkEndpoint :: ScopeName scope -> Text -> Either NetworkError (Endpoint scope)
mkEndpoint name authority
    | Text.null authority =
        invalid "an endpoint authority must not be empty"
    | Text.strip authority /= authority =
        invalid "an endpoint authority must not carry surrounding whitespace"
    | Text.any isSpace authority =
        invalid "an endpoint authority must not contain whitespace"
    | "://" `Text.isInfixOf` authority =
        invalid "an endpoint authority is host:port, not a URL with a scheme"
    | "/" `Text.isInfixOf` authority =
        invalid "an endpoint authority carries no path"
    | otherwise = case Text.splitOn ":" authority of
        [host] -> nonEmptyHost host
        [host, port] -> nonEmptyHost host >> admittedPort port
        _ -> invalid "an endpoint authority has at most one colon, before its port"
  where
    invalid = Left . InvalidEndpointAuthority authority
    nonEmptyHost host
        | Text.null host = invalid "an endpoint authority must name a host"
        | otherwise = Right (Endpoint name authority)
    admittedPort port
        | Text.null port || not (Text.all isDigit port) = invalid "an endpoint port must be decimal digits"
        | Just _ <- mkPort (read (Text.unpack port)) = Right (Endpoint name authority)
        | otherwise = invalid "an endpoint port must be within 1..65535"

-- | An in-cluster address, e.g. a @.svc@ Service DNS name.
clusterOnlyEndpoint :: Text -> Either NetworkError (Endpoint 'ClusterOnly)
clusterOnlyEndpoint = mkEndpoint ClusterOnlyName

-- | Something that dials endpoints, indexed by the scope it dials from.
newtype NetworkClient (scope :: NetworkScope) = NetworkClient (ScopeName scope)

deriving instance Eq (NetworkClient scope)

instance Show (NetworkClient scope) where
    show (NetworkClient name) = "NetworkClient " ++ show (scopeNameOf name)

clientScope :: NetworkClient scope -> NetworkScope
clientScope (NetworkClient name) = scopeNameOf name

-- | The host Docker client, a @curl@ on the metal host, and their peers.
hostLocalClient :: NetworkClient 'HostLocal
hostLocalClient = NetworkClient HostLocalName

-- | A client inside the provider VM guest.
vmLocalClient :: NetworkClient 'VmLocal
vmLocalClient = NetworkClient VmLocalName

-- | A client inside the cluster network (a pod).
clusterOnlyClient :: NetworkClient 'ClusterOnly
clusterOnlyClient = NetworkClient ClusterOnlyName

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

{- | A published endpoint plus the port it is published on. An exposure is how a
scope is *made* reachable; it does not by itself grant reachability from another
scope.
-}
data Exposure (network :: NetworkScope) lifecycleScope planId clusterId service where
    ResolvedLocalExposure ::
        Endpoint network ->
        Port ->
        Text ->
        RuntimeIdentity ->
        Exposure network lifecycleScope planId clusterId service
    ClusterServiceExposure ::
        Endpoint 'ClusterOnly ->
        Port ->
        Text ->
        Exposure 'ClusterOnly lifecycleScope planId clusterId service

type role Exposure nominal nominal nominal nominal nominal

deriving instance Eq (Exposure network lifecycleScope planId clusterId service)

instance Show (Exposure network lifecycleScope planId clusterId service) where
    show exposure =
        "Exposure " ++ show (exposureEndpoint exposure) ++ " " ++ show (exposurePort exposure)

exposureEndpoint :: Exposure network lifecycleScope planId clusterId service -> Endpoint network
exposureEndpoint (ResolvedLocalExposure endpoint _ _ _) = endpoint
exposureEndpoint (ClusterServiceExposure endpoint _ _) = endpoint

exposurePort :: Exposure network lifecycleScope planId clusterId service -> Port
exposurePort (ResolvedLocalExposure _ port _ _) = port
exposurePort (ClusterServiceExposure _ port _) = port

exposureService :: Exposure network lifecycleScope planId clusterId service -> Text
exposureService (ResolvedLocalExposure _ _ service _) = service
exposureService (ClusterServiceExposure _ _ service) = service

{- | The runtime identity retained by a local exposure. Cluster-only service
addresses need no relay and therefore return 'Nothing'.
-}
exposureRuntimeIdentity ::
    Exposure network lifecycleScope planId clusterId service ->
    Maybe RuntimeIdentity
exposureRuntimeIdentity (ResolvedLocalExposure _ _ _ identity) = Just identity
exposureRuntimeIdentity (ClusterServiceExposure _ _ _) = Nothing

resolvedHostExposure ::
    ResolvedExposure lifecycleScope planId clusterId service ->
    Exposure 'HostLocal lifecycleScope planId clusterId service
resolvedHostExposure = resolvedLocalExposure HostLocalName

resolvedVmExposure ::
    ResolvedExposure lifecycleScope planId clusterId service ->
    Exposure 'VmLocal lifecycleScope planId clusterId service
resolvedVmExposure = resolvedLocalExposure VmLocalName

resolvedLocalExposure ::
    ScopeName network ->
    ResolvedExposure lifecycleScope planId clusterId service ->
    Exposure network lifecycleScope planId clusterId service
resolvedLocalExposure network resolved =
    ResolvedLocalExposure
        ( Endpoint
            network
            ( resolvedExposureListenAddress resolved
                <> ":"
                <> Text.pack (show (portNumber (resolvedExposureHostPort resolved)))
            )
        )
        (resolvedExposureHostPort resolved)
        (resolvedExposureService resolved)
        (resolvedExposureRuntimeIdentity resolved)

-- | An in-cluster Service exposure.
clusterServiceExposure ::
    Text ->
    Int ->
    Either NetworkError (Exposure 'ClusterOnly lifecycleScope planId clusterId service)
clusterServiceExposure service port = case mkPort port of
    Nothing -> Left (InvalidEndpointPort port)
    Just admitted -> do
        endpoint <- clusterOnlyEndpoint (service <> ":" <> Text.pack (show port))
        Right (ClusterServiceExposure endpoint admitted service)
