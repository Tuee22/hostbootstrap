{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE KindSignatures #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE RoleAnnotations #-}
{-# LANGUAGE StandaloneDeriving #-}

{- | The finalized in-cluster registry plan and its proof-gated blob delivery.

A container registry backed by an object store answers a blob request in one of
two ways: it streams the bytes itself, or it returns @307@ with a @Location@
pointing at the store. Distribution's default is to redirect. That default is
correct when the client lives in the cluster and catastrophic when it does not —
a host Docker client following a redirect to @object-store.default.svc:9000@ cannot
resolve the name, and the push fails late, after every layer has uploaded, with
an opaque error.

The plan therefore does not carry a redirect boolean. It carries a
'BlobDelivery' whose redirecting constructor demands a
'HostBootstrap.Network.Reachability' proof that the client can actually reach
the store. Since the reachability GADT has no host-local→cluster-only
constructor, a host-served registry cannot be given a redirecting delivery at
all, and the rendered @storage.redirect.disable@ is *derived* from the delivery
rather than chosen beside it.

Readiness is equally exact: @/v2/@ answering proves the registry process is up,
not that a blob can be fetched. 'settleBlobRoute' mints a 'ReadyBlobRoute' only
from an observation of a real blob request whose outcome matches the planned
delivery, at the plan's current revision.
-}
module HostBootstrap.RegistryPlan (
    -- * The finalized plan
    RegistryPlan,
    registryPlanClient,
    registryPlanExposure,
    registryPlanEndpoint,
    registryPlanStore,
    registryPlanDelivery,
    registryPlanRevision,

    -- * Topology-specific constructors
    hostServedRegistryPlan,
    inClusterRegistryPlan,

    -- * Delivery
    BlobDelivery,
    blobDeliveryStrategy,
    DeliveryStrategy (..),
    proxyThroughRegistry,
    redirectToStore,

    -- * Rendering
    renderStorageRedirect,
    renderStorageStoreEndpoint,

    -- * Readiness
    BlobRouteObservation,
    observedProbe,
    observedService,
    observedPort,
    observedRuntimeIdentity,
    observedStatus,
    observedRedirect,
    observedRevision,
    blobRouteObservation,
    clusterBlobRouteObservation,
    BlobProbe (..),
    ReadyBlobRoute,
    readyBlobRouteRevision,
    readyBlobRouteFor,
    settleBlobRoute,
    RegistryPlanError (..),
)
where

import Data.Char (isDigit)
import Data.Text (Text)
import qualified Data.Text as Text
import Data.Word (Word64)
import HostBootstrap.Cluster.Backend (
    ResolvedExposure,
    resolvedExposureHostPort,
    resolvedExposureRuntimeIdentity,
    resolvedExposureScope,
    resolvedExposureService,
 )
import HostBootstrap.Network (
    Endpoint,
    Exposure,
    NetworkClient,
    NetworkScope (..),
    Port,
    Reachability,
    RuntimeIdentity,
    clientScope,
    endpointAuthority,
    exposureEndpoint,
    exposurePort,
    exposureRuntimeIdentity,
    exposureService,
    portNumber,
    reachabilityEndpointScope,
    scopeNameOf,
 )

data RegistryPlanError
    = -- | the plan revision must be strictly positive
      InvalidRegistryRevision Word64
    | -- | the observation does not match the planned delivery
      BlobRouteMismatch Text Text
    | -- | a route witness was settled against a different plan revision
      BlobRouteStaleRevision Word64 Word64
    | -- | the probe proves the process is up, not that a blob can be fetched
      BlobRouteNotABlobProbe
    | -- | the probe's answer was not a status followed by an optional redirect URL
      BlobRouteUnreadable Text
    | -- | a route witness was settled for a different plan; names the first differing field
      BlobRouteStalePlan Text
    deriving (Eq, Show)

{- | How the registry answers a blob request, indexed by the scope of the client
it answers.

'Proxy' needs no proof: the registry streams the bytes itself, so the client
never learns the store's address. 'Redirect' carries a
'HostBootstrap.Network.Reachability' witness, which is the only way to build it
— and no such witness exists for a host-local client and a cluster-only store.
-}
data BlobDelivery (client :: NetworkScope) where
    Proxy :: BlobDelivery client
    Redirect ::
        Reachability client store ->
        Endpoint store ->
        BlobDelivery client

deriving instance Show (BlobDelivery client)

-- | The term-level view of a delivery, for rendering and assertions.
data DeliveryStrategy
    = -- | the registry streams blob bytes; no @Location@ is issued
      ProxyBlobs
    | -- | the registry redirects to the store at this authority
      RedirectBlobs Text NetworkScope
    deriving (Eq, Show)

blobDeliveryStrategy :: BlobDelivery client -> DeliveryStrategy
blobDeliveryStrategy Proxy = ProxyBlobs
blobDeliveryStrategy (Redirect proof endpoint) =
    RedirectBlobs (endpointAuthority endpoint) (reachabilityEndpointScope proof)

{- | Serve blobs through the registry itself. Always available: proxying is safe
from every scope because it introduces no second address.
-}
proxyThroughRegistry :: BlobDelivery client
proxyThroughRegistry = Proxy

{- | Redirect blobs to the backing store. The 'Reachability' argument is the
whole gate — it cannot be supplied for a host-local client and a cluster-only
store, so this constructor is simply unavailable for that pair.
-}
redirectToStore ::
    Reachability client store ->
    Endpoint store ->
    BlobDelivery client
redirectToStore = Redirect

{- | A finalized registry plan: who dials it, where it answers, where its blobs
live, how blobs are delivered, and the revision this shape belongs to.

Opaque, and reachable only through a topology-specific constructor, so no caller
can assemble a registry endpoint and a store endpoint independently and pair
them by convention.
-}
data RegistryPlan (client :: NetworkScope) (store :: NetworkScope) lifecycleScope planId clusterId service = RegistryPlan
    { planClient :: NetworkClient client
    , planExposure :: Exposure client lifecycleScope planId clusterId service
    , planStore :: Endpoint store
    , planDelivery :: BlobDelivery client
    , planRevision :: Word64
    }

type role RegistryPlan nominal nominal nominal nominal nominal nominal

deriving instance Show (RegistryPlan client store lifecycleScope planId clusterId service)

registryPlanClient :: RegistryPlan client store lifecycleScope planId clusterId service -> NetworkScope
registryPlanClient = clientScope . planClient

{- | The exact published exposure the plan answers on. A route witness is bound
to this, not to a bare authority string, so a plan cannot be validated against
one published port and then consumed against another.
-}
registryPlanExposure ::
    RegistryPlan client store lifecycleScope planId clusterId service ->
    Exposure client lifecycleScope planId clusterId service
registryPlanExposure = planExposure

registryPlanEndpoint :: RegistryPlan client store lifecycleScope planId clusterId service -> Endpoint client
registryPlanEndpoint = exposureEndpoint . planExposure

registryPlanStore :: RegistryPlan client store lifecycleScope planId clusterId service -> Endpoint store
registryPlanStore = planStore

registryPlanDelivery :: RegistryPlan client store lifecycleScope planId clusterId service -> BlobDelivery client
registryPlanDelivery = planDelivery

registryPlanRevision :: RegistryPlan client store lifecycleScope planId clusterId service -> Word64
registryPlanRevision = planRevision

{- | The demo's topology: a registry published on the host (or VM) loopback with
its blobs in a cluster-only object store.

The delivery is fixed to 'Proxy' by construction — not by policy, but because
this constructor's client and store scopes admit no reachability witness. That
is the defect this sprint exists to make unrepresentable.
-}
hostServedRegistryPlan ::
    NetworkClient client ->
    Exposure client lifecycleScope planId clusterId service ->
    Endpoint 'ClusterOnly ->
    Word64 ->
    Either RegistryPlanError (RegistryPlan client 'ClusterOnly lifecycleScope planId clusterId service)
hostServedRegistryPlan client exposure store revision
    | revision == 0 = Left (InvalidRegistryRevision revision)
    | otherwise =
        Right
            RegistryPlan
                { planClient = client
                , planExposure = exposure
                , planStore = store
                , planDelivery = proxyThroughRegistry
                , planRevision = revision
                }

{- | A registry whose clients are themselves in the cluster: redirection is
sound, and the constructor supplies the witness that says so.
-}
inClusterRegistryPlan ::
    Reachability 'ClusterOnly 'ClusterOnly ->
    NetworkClient 'ClusterOnly ->
    Exposure 'ClusterOnly lifecycleScope planId clusterId service ->
    Endpoint 'ClusterOnly ->
    Word64 ->
    Either RegistryPlanError (RegistryPlan 'ClusterOnly 'ClusterOnly lifecycleScope planId clusterId service)
inClusterRegistryPlan proof client exposure store revision
    | revision == 0 = Left (InvalidRegistryRevision revision)
    | otherwise =
        Right
            RegistryPlan
                { planClient = client
                , planExposure = exposure
                , planStore = store
                , planDelivery = redirectToStore proof store
                , planRevision = revision
                }

{- | The Distribution @storage.redirect@ stanza, derived from the plan's
delivery.

There is no raw redirect flag anywhere: a proxying plan renders
@redirect: disable: true@ and a redirecting plan renders nothing, leaving
Distribution's default. Because the delivery is the only input, the rendered
configuration and the reachability proof cannot disagree.
-}
renderStorageRedirect :: RegistryPlan client store lifecycleScope planId clusterId service -> [Text]
renderStorageRedirect plan =
    case blobDeliveryStrategy (planDelivery plan) of
        ProxyBlobs ->
            [ "  redirect:"
            , "    disable: true"
            ]
        RedirectBlobs _ _ -> []

{- | The storage driver's store address, rendered from the plan's own store endpoint so the
configuration cannot name a store the plan does not.
-}
renderStorageStoreEndpoint :: RegistryPlan client store lifecycleScope planId clusterId service -> [Text]
renderStorageStoreEndpoint plan =
    [ "  s3:"
    , "    regionendpoint: http://" <> endpointAuthority (planStore plan)
    ]

{- | What a probe actually asked for. @/v2/@ answering proves the registry
process is listening; only a blob request proves the delivery path works.
-}
data BlobProbe
    = -- | @GET \/v2\/@ — liveness only
      ApiVersionProbe
    | -- | @HEAD \/v2\/\<name\>\/blobs\/\<digest\>@
      BlobHeadProbe Text
    deriving (Eq, Show)

{- | One observation of a blob request against the planned registry.

The constructor is private. 'blobRouteObservation' is the only producer: it takes the
service, dialled port, and runtime identity from a 'ResolvedExposure' that a relay
inspection minted, and only the status and the @Location@ authority from the probe's
answer.
-}
data BlobRouteObservation = BlobRouteObservation
    { observedProbe :: BlobProbe
    , observedService :: Text
    , observedPort :: Port
    -- ^ the published port the probe actually dialled
    , observedRuntimeIdentity :: Maybe RuntimeIdentity
    , observedStatus :: Int
    , observedRedirect :: Maybe Text
    {- ^ the @Location@ authority, when the registry issued a redirect; the store's
    scope follows from equality with the planned store and the plan's witness
    -}
    , observedRevision :: Word64
    }
    deriving (Eq, Show)

{- | Build the observation of one probe from an inspection and the probe's answer.

The answer is @curl -w "%{http_code} %{redirect_url}"@: a three-digit status and, for a
redirect, the @Location@ URL, whose authority is recorded. The inspection must be the one
run for this probe, not the one the plan was built from, so a different relay, generation,
or operation answering on the dialled port is refused by 'settleBlobRoute'.
-}
blobRouteObservation ::
    RegistryPlan client store lifecycleScope planId clusterId service ->
    ResolvedExposure network resolvedScope resolvedPlanId resolvedClusterId resolvedService ->
    BlobProbe ->
    Text ->
    Either RegistryPlanError BlobRouteObservation
blobRouteObservation plan resolved probe answer
    | expectedScope /= observedScope =
        Left (BlobRouteMismatch (Text.pack (show expectedScope)) (Text.pack (show observedScope)))
    | otherwise =
        observationFrom
            plan
            (resolvedExposureService resolved)
            (resolvedExposureHostPort resolved)
            (Just (resolvedExposureRuntimeIdentity resolved))
            probe
            answer
  where
    expectedScope = registryPlanClient plan
    observedScope = scopeNameOf (resolvedExposureScope resolved)

{- | The observation for an in-cluster plan, whose exposure is a Service name with no relay
to inspect. Its service and port are the plan's own, because nothing at runtime resolves
them, and it carries no runtime identity, matching 'exposureRuntimeIdentity'.
-}
clusterBlobRouteObservation ::
    RegistryPlan client store lifecycleScope planId clusterId service ->
    BlobProbe ->
    Text ->
    Either RegistryPlanError BlobRouteObservation
clusterBlobRouteObservation plan =
    observationFrom
        plan
        (exposureService (planExposure plan))
        (exposurePort (planExposure plan))
        Nothing

observationFrom ::
    RegistryPlan client store lifecycleScope planId clusterId service ->
    Text ->
    Port ->
    Maybe RuntimeIdentity ->
    BlobProbe ->
    Text ->
    Either RegistryPlanError BlobRouteObservation
observationFrom plan service port identity probe answer =
    case Text.words answer of
        (statusText : rest)
            | Text.length statusText == 3
            , Text.all isDigit statusText
            , Just status <- readStatus statusText
            , Just redirect <- redirectAuthority rest ->
                Right
                    BlobRouteObservation
                        { observedProbe = probe
                        , observedService = service
                        , observedPort = port
                        , observedRuntimeIdentity = identity
                        , observedStatus = status
                        , observedRedirect = redirect
                        , observedRevision = planRevision plan
                        }
        _ -> Left (BlobRouteUnreadable answer)
  where
    readStatus text = case reads (Text.unpack text) of
        [(value, "")] -> Just value
        _ -> Nothing
    redirectAuthority [] = Just Nothing
    redirectAuthority [url] = Just <$> urlAuthority url
    redirectAuthority _ = Nothing
    urlAuthority url =
        case Text.stripPrefix "http://" url of
            Just remainder -> nonEmpty (Text.takeWhile (/= '/') remainder)
            Nothing -> case Text.stripPrefix "https://" url of
                Just remainder -> nonEmpty (Text.takeWhile (/= '/') remainder)
                Nothing -> Nothing
    nonEmpty text = if Text.null text then Nothing else Just text

{- | What a route witness was settled for: the plan's revision, store authority, delivery,
service, published port, and the exposure's runtime identity (relay, cluster generation,
ownership operation; absent for an in-cluster exposure).
-}
data PlanIdentity = PlanIdentity
    { identityRevision :: Word64
    , identityStore :: Text
    , identityDelivery :: DeliveryStrategy
    , identityService :: Text
    , identityPort :: Port
    , identityRuntime :: Maybe RuntimeIdentity
    }
    deriving (Eq, Show)

planIdentity :: RegistryPlan client store lifecycleScope planId clusterId service -> PlanIdentity
planIdentity plan =
    PlanIdentity
        { identityRevision = planRevision plan
        , identityStore = endpointAuthority (planStore plan)
        , identityDelivery = blobDeliveryStrategy (planDelivery plan)
        , identityService = exposureService (planExposure plan)
        , identityPort = exposurePort (planExposure plan)
        , identityRuntime = exposureRuntimeIdentity (planExposure plan)
        }

{- | Proof that this exact plan's blob route works from this exact client. It names
the plan it was settled for, so a replacement plan that keeps the revision but
changes the store or the exposure's runtime identity does not accept it
('readyBlobRouteFor').
-}
newtype ReadyBlobRoute (client :: NetworkScope) (store :: NetworkScope) lifecycleScope planId clusterId service
    = ReadyBlobRoute PlanIdentity

type role ReadyBlobRoute nominal nominal nominal nominal nominal nominal

deriving instance Eq (ReadyBlobRoute client store lifecycleScope planId clusterId service)

deriving instance Show (ReadyBlobRoute client store lifecycleScope planId clusterId service)

readyBlobRouteRevision :: ReadyBlobRoute client store lifecycleScope planId clusterId service -> Word64
readyBlobRouteRevision (ReadyBlobRoute identity) = identityRevision identity

{- | Accept a witness only against the plan it was settled for. Any other plan is
refused with 'BlobRouteStalePlan' naming the first differing field.
-}
readyBlobRouteFor ::
    RegistryPlan client store lifecycleScope planId clusterId service ->
    ReadyBlobRoute client store lifecycleScope planId clusterId service ->
    Either RegistryPlanError ()
readyBlobRouteFor plan (ReadyBlobRoute settled) =
    case [name | (name, differs) <- checks, differs] of
        [] -> Right ()
        name : _ -> Left (BlobRouteStalePlan name)
  where
    current = planIdentity plan
    checks =
        [ ("revision", identityRevision settled /= identityRevision current)
        , ("store", identityStore settled /= identityStore current)
        , ("delivery", identityDelivery settled /= identityDelivery current)
        , ("service", identityService settled /= identityService current)
        , ("port", identityPort settled /= identityPort current)
        , ("runtime identity", identityRuntime settled /= identityRuntime current)
        ]

{- | Settle an observation into a route witness.

The gates, in order: the probe must be a real blob request (a @\/v2\/@ answer is
liveness, never route readiness); the revision must be the plan's current one;
and the observed outcome must match the planned delivery. A proxying plan that
nevertheless issued a redirect is a mismatch even if the target happens to be
reachable, because the rendered configuration and the running registry have
diverged.
-}
settleBlobRoute ::
    RegistryPlan client store lifecycleScope planId clusterId service ->
    BlobRouteObservation ->
    Either RegistryPlanError (ReadyBlobRoute client store lifecycleScope planId clusterId service)
settleBlobRoute plan observation =
    case observedProbe observation of
        ApiVersionProbe -> Left BlobRouteNotABlobProbe
        BlobHeadProbe _
            | observedRevision observation /= planRevision plan ->
                Left
                    ( BlobRouteStaleRevision
                        (planRevision plan)
                        (observedRevision observation)
                    )
            | observedService observation /= exposureService (planExposure plan) ->
                mismatch
                    ("service " <> exposureService (planExposure plan))
                    ("service " <> observedService observation)
            | observedRuntimeIdentity observation /= exposureRuntimeIdentity (planExposure plan) ->
                mismatch
                    "the exact relay, cluster generation, and ownership operation"
                    "a different runtime exposure identity"
            | observedPort observation /= exposurePort (planExposure plan) ->
                mismatch
                    ("the exposure on port " <> renderedPort (exposurePort (planExposure plan)))
                    ("a probe of port " <> renderedPort (observedPort observation))
            | otherwise -> settleForDelivery
  where
    renderedPort = Text.pack . show . portNumber
    settleForDelivery =
        case (blobDeliveryStrategy (planDelivery plan), observedRedirect observation) of
            (ProxyBlobs, Nothing)
                | successful -> ready
                | otherwise -> mismatch "a served blob" statusText
            (ProxyBlobs, Just authority) ->
                mismatch
                    "a served blob with no Location"
                    ("a redirect to " <> authority)
            (RedirectBlobs planned _, Just authority)
                | not redirectStatus -> mismatch ("a redirect to " <> planned) statusText
                | planned /= authority ->
                    mismatch
                        ("a redirect to " <> planned)
                        ("a redirect to " <> authority)
                | otherwise -> ready
            (RedirectBlobs planned _, Nothing) ->
                mismatch ("a redirect to " <> planned) statusText

    successful = observedStatus observation >= 200 && observedStatus observation < 300
    redirectStatus = observedStatus observation >= 300 && observedStatus observation < 400
    statusText = "status " <> Text.pack (show (observedStatus observation))
    ready = Right (ReadyBlobRoute (planIdentity plan))
    mismatch expected actual = Left (BlobRouteMismatch expected actual)
