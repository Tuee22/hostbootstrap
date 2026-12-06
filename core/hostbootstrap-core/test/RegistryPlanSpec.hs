{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RankNTypes #-}
{-# LANGUAGE ScopedTypeVariables #-}

{- | The scope-indexed network algebra and the proof-gated registry plan.

The central claim is negative and is proved by the compile-fail fixtures rather
than here: a host-local client cannot be given a cluster-only redirect, because
no 'Reachability' witness exists for that pair. These cases cover the positive
constructions, the derived rendering, and every way an observation can fail to
mint a route witness.
-}
module RegistryPlanSpec (tests) where

import ClusterBackendSpec (withRuntimeExposure)
import Data.Text (Text)
import qualified Data.Text as Text
import HostBootstrap.Cluster.Backend (
    ResolvedExposure,
    ResolvedExposureSet,
    resolvedExposureClusterGeneration,
    resolvedExposureHostPort,
    resolvedExposureOwnershipOperation,
    resolvedExposureRelayIdentity,
    resolvedExposureScope,
    withResolvedExposure,
 )
import HostBootstrap.Network
import HostBootstrap.RegistryPlan
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertFailure, testCase, (@?=))

tests :: TestTree
tests =
    testGroup
        "RegistryPlanSpec"
        [ testGroup "the reachability relation" reachabilityCases
        , testGroup "endpoints and exposure" endpointCases
        , testGroup "plans and derived rendering" planCases
        , testGroup "blob-route readiness" routeCases
        , testGroup "admitted ports" portCases
        ]

{- | The range lives in the producer, so these cases are the whole of what the
repository believes a port is. Every consumer that used to restate the bound
now holds a value this refused to mint, or does not hold one at all.
-}
portCases :: [TestTree]
portCases =
    [ testCase "the producer admits the closed range and nothing outside it" $ do
        map (fmap portNumber . mkPort) [minBound, -1, 0, 1, 8080, 65535, 65536, maxBound]
            @?= [Nothing, Nothing, Nothing, Just 1, Just 8080, Just 65535, Nothing, Nothing]
    , testCase "an admitted port renders as the number it was admitted from" $
        fmap portNumber (mkPort 41001) @?= Just 41001
    , testCase "an exposure refuses an out-of-range port at the producer" $ do
        case clusterServiceExposure "minio.default.svc" 65536 of
            Left (InvalidEndpointPort 65536) -> pure ()
            other -> assertFailure ("expected a port refusal, got " ++ show other)
        case clusterServiceExposure "minio.default.svc" 0 of
            Left (InvalidEndpointPort 0) -> pure ()
            other -> assertFailure ("expected a port refusal, got " ++ show other)
    ]

reachabilityCases :: [TestTree]
reachabilityCases =
    [ testCase "a host-local client cannot reach a cluster-only endpoint" $
        reachableFrom HostLocal ClusterOnly @?= False
    , testCase "every supported pair is reachable and every other pair is not" $ do
        let scopes = [HostLocal, VmLocal, ClusterOnly]
            permitted =
                [ (client, endpoint)
                | client <- scopes
                , endpoint <- scopes
                , reachableFrom client endpoint
                ]
        permitted
            @?= [ (HostLocal, HostLocal)
                , (VmLocal, VmLocal)
                , (VmLocal, ClusterOnly)
                , (ClusterOnly, ClusterOnly)
                ]
    , testCase "decideReachability agrees with reachableFrom for all nine pairs and reports each witness's pair" $ do
        let scopes = [HostLocal, VmLocal, ClusterOnly]
        mapM_
            ( \(client, endpoint) -> do
                let decided = withName client (\c -> withName endpoint (\e -> fmap pairOf (decideReachability c e)))
                    pairOf witness = (reachabilityClientScope witness, reachabilityEndpointScope witness)
                fmap (const ()) decided @?= (if reachableFrom client endpoint then Just () else Nothing)
                mapM_ (@?= (client, endpoint)) decided
            )
            [(client, endpoint) | client <- scopes, endpoint <- scopes]
    , testCase "each witness reports the pair it proves" $ do
        (reachabilityClientScope HostReachesHost, reachabilityEndpointScope HostReachesHost)
            @?= (HostLocal, HostLocal)
        (reachabilityClientScope VmReachesCluster, reachabilityEndpointScope VmReachesCluster)
            @?= (VmLocal, ClusterOnly)
        (reachabilityClientScope ClusterReachesCluster, reachabilityEndpointScope ClusterReachesCluster)
            @?= (ClusterOnly, ClusterOnly)
    ]

endpointCases :: [TestTree]
endpointCases =
    [ testCase "a cluster endpoint carries its scope, not a guess from its text" $ do
        cluster <- expectEndpoint (clusterOnlyEndpoint "minio.default.svc:9000")
        endpointScope cluster @?= ClusterOnly
        endpointAuthority cluster @?= "minio.default.svc:9000"
    , testCase "an authority is a host with an optional admitted port, never stripped" $ do
        mapM_
            ( \authority -> case clusterOnlyEndpoint authority of
                Left (InvalidEndpointAuthority _ _) -> pure ()
                other -> assertFailure ("expected an authority refusal for " ++ show authority ++ ", got " ++ show other)
            )
            [":9000", "minio:80:9000", "minio:99999", "minio:abc", " minio:9000"]
        case clusterServiceExposure " svc" 9000 of
            Left (InvalidEndpointAuthority _ _) -> pure ()
            other -> assertFailure ("expected a service-name refusal, got " ++ show other)
        case clusterServiceExposure "" 9000 of
            Left (InvalidEndpointAuthority _ _) -> pure ()
            other -> assertFailure ("expected an empty service refusal, got " ++ show other)
    , testCase "a scheme-bearing authority names the scheme, not the path" $
        clusterOnlyEndpoint "http://minio.default.svc:9000"
            @?= Left (InvalidEndpointAuthority "http://minio.default.svc:9000" "an endpoint authority is host:port, not a URL with a scheme")
    , testCase "a path is not an authority" $
        case clusterOnlyEndpoint "minio.default.svc:9000/registry" of
            Left (InvalidEndpointAuthority _ _) -> pure ()
            other -> assertFailure ("expected a path refusal, got " ++ show other)
    , testCase "an empty or whitespace authority is refused" $ do
        case clusterOnlyEndpoint "   " of
            Left (InvalidEndpointAuthority _ _) -> pure ()
            other -> assertFailure ("expected an empty refusal, got " ++ show other)
        case clusterOnlyEndpoint "local host:1" of
            Left (InvalidEndpointAuthority _ _) -> pure ()
            other -> assertFailure ("expected a whitespace refusal, got " ++ show other)
    , testCase "a local exposure retains the exact runtime identity" $ do
        outcome <- withRuntimeExposure $ \_ _ _ _ resolved ->
            case withResolvedExposure "registry" resolved $ \one ->
                let exposure = resolvedLocalExposure one
                 in do
                        endpointAuthority (exposureEndpoint exposure)
                            @?= ("127.0.0.1:" <> Text.pack (show (portNumber (exposurePort exposure))))
                        endpointScope (exposureEndpoint exposure) @?= HostLocal
                        exposureService exposure @?= "registry"
                        -- Exactly what the cluster backend resolved, not merely non-empty.
                        exposurePort exposure @?= resolvedExposureHostPort one
                        exposureRuntimeIdentity exposure
                            @?= Just
                                ( RuntimeIdentity
                                    (RelayIdentity (resolvedExposureRelayIdentity one))
                                    (ClusterGeneration (resolvedExposureClusterGeneration one))
                                    (OwnershipOperation (resolvedExposureOwnershipOperation one))
                                ) of
                Left refusal -> assertFailure ("resolved exposure: " ++ show refusal)
                Right run -> run
        either (assertFailure . ("runtime exposure: " ++) . show) pure outcome
    , testCase "a cluster service exposure resolves only in the cluster" $ do
        exposure <- expectExposure (clusterServiceExposure "minio.default.svc" 9000)
        endpointScope (exposureEndpoint exposure) @?= ClusterOnly
        endpointAuthority (exposureEndpoint exposure) @?= "minio.default.svc:9000"
    ]

planCases :: [TestTree]
planCases =
    [ testCase "the host-served plan proxies blobs and disables redirect" $
        withHostPlan 1 $ \plan -> do
            blobDeliveryStrategy (registryPlanDelivery plan) @?= ProxyBlobs
            renderStorageRedirect plan
                @?= [ "  redirect:"
                    , "    disable: true"
                    ]
            registryPlanClient plan @?= HostLocal
    , testCase "the in-cluster plan redirects and renders no override" $ do
        plan <- clusterPlan 1
        blobDeliveryStrategy (registryPlanDelivery plan)
            @?= RedirectBlobs "minio.default.svc:9000" ClusterOnly
        renderStorageRedirect plan @?= []
    , testCase "delivery uniquely determines the rendered redirect stanza" $ do
        withHostPlan 3 $ \host -> do
            cluster <- clusterPlan 3
            -- The golden pairing: there is no third rendering, and no input other
            -- than the delivery can change it.
            (renderStorageRedirect host, renderStorageRedirect cluster)
                @?= (["  redirect:", "    disable: true"], [])
    , testCase "the storage driver's store address follows the plan's own store endpoint" $ do
        withHostPlan 1 $ \plan ->
            renderStorageStoreEndpoint plan
                @?= ["  s3:", "    regionendpoint: http://minio.default.svc:9000"]
        withHostExposure $ \registry -> do
            store <- expectEndpoint (clusterOnlyEndpoint "object-store.default.svc:9000")
            case hostServedRegistryPlan hostLocalClient registry store 1 of
                Left refusal -> assertFailure ("host plan: " ++ show refusal)
                Right plan ->
                    renderStorageStoreEndpoint plan
                        @?= ["  s3:", "    regionendpoint: http://object-store.default.svc:9000"]
    , testCase "a zero revision is refused" $
        withHostExposure $ \registry -> do
            store <- expectEndpoint (clusterOnlyEndpoint "minio.default.svc:9000")
            case hostServedRegistryPlan hostLocalClient registry store 0 of
                Left (InvalidRegistryRevision 0) -> pure ()
                other -> assertFailure ("expected a revision refusal, got " ++ show other)
    ]

routeCases :: [TestTree]
routeCases =
    [ testCase "a served blob at the current revision mints the route" $
        withRouteFixture $ \fixture -> do
            let plan = fixturePlan fixture 7
            observation <- expectObservation (fixtureObserve fixture plan "200 ")
            route <- expectRoute (settleBlobRoute plan observation)
            readyBlobRouteRevision route @?= 7
    , testCase "a /v2/ answer never mints a route" $
        withRouteFixture $ \fixture -> do
            let plan = fixturePlan fixture 7
            observation <- expectObservation (fixtureObserveProbe fixture plan ApiVersionProbe "200 ")
            case settleBlobRoute plan observation of
                Left BlobRouteNotABlobProbe -> pure ()
                other ->
                    assertFailure ("expected a non-blob-probe refusal, got " ++ show other)
    , testCase "a proxying plan that redirects is a mismatch" $
        withRouteFixture $ \fixture -> do
            let plan = fixturePlan fixture 7
            -- Exactly the live defect: every layer uploads, then the registry 307s
            -- the host client to a name it cannot resolve.
            observation <- expectObservation (fixtureObserve fixture plan "307 http://minio.default.svc:9000/registry/blob")
            case settleBlobRoute plan observation of
                Left (BlobRouteMismatch _ _) -> pure ()
                other -> assertFailure ("expected a delivery mismatch, got " ++ show other)
    , testCase "a proxying plan that errors is a mismatch" $
        withRouteFixture $ \fixture -> do
            let plan = fixturePlan fixture 7
            observation <- expectObservation (fixtureObserve fixture plan "500 ")
            case settleBlobRoute plan observation of
                Left (BlobRouteMismatch _ _) -> pure ()
                other -> assertFailure ("expected a status mismatch, got " ++ show other)
    , testCase "a route witness cannot be settled against a replacement revision" $
        withRouteFixture $ \fixture -> do
            observation <- expectObservation (fixtureObserve fixture (fixturePlan fixture 8) "200 ")
            case settleBlobRoute (fixturePlan fixture 7) observation of
                Left (BlobRouteStaleRevision 7 8) -> pure ()
                other -> assertFailure ("expected a stale-revision refusal, got " ++ show other)
    , testCase "a redirecting plan requires the exact planned target" $ do
        plan <- clusterPlan 7
        planned <- expectObservation (clusterBlobRouteObservation plan (BlobHeadProbe "sha256:deadbeef") "307 http://minio.default.svc:9000/registry/blob")
        route <- expectRoute (settleBlobRoute plan planned)
        readyBlobRouteRevision route @?= 7
        elsewhere <- expectObservation (clusterBlobRouteObservation plan (BlobHeadProbe "sha256:deadbeef") "307 http://somewhere.else:9000/registry/blob")
        case settleBlobRoute plan elsewhere of
            Left (BlobRouteMismatch _ _) -> pure ()
            other -> assertFailure ("expected a target mismatch, got " ++ show other)
    , testCase "a redirecting plan settles only on a 3xx status carrying the planned Location" $ do
        plan <- clusterPlan 7
        let redirect :: Int -> IO BlobRouteObservation
            redirect status =
                expectObservation
                    ( clusterBlobRouteObservation
                        plan
                        (BlobHeadProbe "sha256:deadbeef")
                        (Text.pack (show status) <> " http://minio.default.svc:9000/registry/blob")
                    )
        settled <- redirect (307 :: Int) >>= expectRoute . settleBlobRoute plan
        readyBlobRouteRevision settled @?= 7
        mapM_
            ( \status -> do
                observation <- redirect status
                case settleBlobRoute plan observation of
                    Left (BlobRouteMismatch _ actual) -> actual @?= Text.pack ("status " ++ show status)
                    other -> assertFailure ("expected a status refusal for " ++ show status ++ ", got " ++ show other)
            )
            [404 :: Int, 200]
    , testCase "a redirecting plan that serves the blob instead is a mismatch" $ do
        plan <- clusterPlan 7
        observation <- expectObservation (clusterBlobRouteObservation plan (BlobHeadProbe "sha256:deadbeef") "200 ")
        case settleBlobRoute plan observation of
            Left (BlobRouteMismatch _ _) -> pure ()
            other -> assertFailure ("expected a delivery mismatch, got " ++ show other)
    , testCase "a probe of a different published port cannot mint the route" $
        withRouteFixture $ \fixture -> do
            let plan = fixturePlan fixture 7
            observation <- expectObservation (fixtureObserveOther fixture plan "200 ")
            case settleBlobRoute plan observation of
                Left (BlobRouteMismatch _ _) -> pure ()
                other -> assertFailure ("expected a mismatch, got " ++ show other)
    , testCase "an inspection of a second relay settles against the first plan only as a mismatch" $
        withRouteFixture $ \first ->
            withRouteFixture $ \second -> do
                let plan = fixturePlan first 7
                observation <- expectObservation (fixtureObserve second plan "200 ")
                case settleBlobRoute plan observation of
                    Left (BlobRouteMismatch _ actual) -> actual @?= "a different runtime exposure identity"
                    other -> assertFailure ("expected an exact identity mismatch, got " ++ show other)
    , testCase "a route is accepted only against the plan it was settled for" $
        withRouteFixture $ \fixture -> do
            let plan = fixturePlan fixture 1
            observation <- expectObservation (fixtureObserve fixture plan "200 ")
            route <- expectRoute (settleBlobRoute plan observation)
            readyBlobRouteFor plan route @?= Right ()
            readyBlobRouteFor (fixturePlanOver fixture "other-store.default.svc:9000" 1) route
                @?= Left (BlobRouteStalePlan "store")
            readyBlobRouteFor (fixturePlan fixture 2) route @?= Left (BlobRouteStalePlan "revision")
    , testCase "an unreadable answer is a typed refusal" $
        withRouteFixture $ \fixture -> do
            let plan = fixturePlan fixture 7
            mapM_
                ( \answer -> case fixtureObserve fixture plan answer of
                    Left (BlobRouteUnreadable echoed) -> echoed @?= answer
                    other -> assertFailure ("expected an unreadable answer for " ++ show answer ++ ", got " ++ show (fmap observedStatus other))
                )
                ["abc", "", "20 ", "200 not-a-url", "200 http:// extra"]
    ]

{- | One blob-route fixture: a plan builder over the registry exposure a relay inspection
resolved, and observation producers over that registry's and the web service's inspections.
-}
data RouteFixture lifecycleScope planId clusterId service = RouteFixture
    { fixturePlan :: Int -> RegistryPlan 'HostLocal 'ClusterOnly lifecycleScope planId clusterId service
    , fixturePlanOver :: Text -> Int -> RegistryPlan 'HostLocal 'ClusterOnly lifecycleScope planId clusterId service
    , fixtureObserveProbe ::
        forall otherScope otherPlanId otherClusterId otherService.
        RegistryPlan 'HostLocal 'ClusterOnly otherScope otherPlanId otherClusterId otherService ->
        BlobProbe ->
        Text ->
        Either RegistryPlanError BlobRouteObservation
    , fixtureObserveOther ::
        forall otherScope otherPlanId otherClusterId otherService.
        RegistryPlan 'HostLocal 'ClusterOnly otherScope otherPlanId otherClusterId otherService ->
        Text ->
        Either RegistryPlanError BlobRouteObservation
    }

fixtureObserve ::
    RouteFixture lifecycleScope planId clusterId service ->
    RegistryPlan 'HostLocal 'ClusterOnly otherScope otherPlanId otherClusterId otherService ->
    Text ->
    Either RegistryPlanError BlobRouteObservation
fixtureObserve fixture plan = fixtureObserveProbe fixture plan (BlobHeadProbe "sha256:deadbeef")

withRouteFixture ::
    forall result.
    ( forall lifecycleScope planId clusterId service.
      RouteFixture lifecycleScope planId clusterId service ->
      IO result
    ) ->
    IO result
withRouteFixture consume = do
    outcome <- withRuntimeExposure $ \_ _ _ _ resolved ->
        case withHostResolvedExposure "registry" resolved $ \registry ->
            case withHostResolvedExposure "web" resolved $ \web ->
                runFixture registry web of
                Left refusal -> assertFailure ("resolved web exposure: " ++ show refusal)
                Right run -> run of
            Left refusal -> assertFailure ("resolved exposure: " ++ show refusal)
            Right run -> run
    either (assertFailure . ("runtime exposure: " ++) . show) pure outcome
  where
    runFixture ::
        ResolvedExposure 'HostLocal scope planId clusterId registry ->
        ResolvedExposure 'HostLocal scope planId clusterId web ->
        IO result
    runFixture registry web = do
        store <- expectEndpoint (clusterOnlyEndpoint "minio.default.svc:9000")
        let planAt revision =
                either
                    (error . ("host plan: " ++) . show)
                    id
                    (hostServedRegistryPlan hostLocalClient (resolvedLocalExposure registry) store (fromIntegral revision))
        other <- expectEndpoint . clusterOnlyEndpoint $ "other-store.default.svc:9000"
        let planOver authority revision =
                either
                    (error . ("host plan: " ++) . show)
                    id
                    (hostServedRegistryPlan hostLocalClient (resolvedLocalExposure registry) (if authority == "other-store.default.svc:9000" then other else store) (fromIntegral revision))
        consume
            RouteFixture
                { fixturePlan = planAt
                , fixturePlanOver = planOver
                , fixtureObserveProbe = \plan probe -> blobRouteObservation plan registry probe
                , fixtureObserveOther = \plan -> blobRouteObservation plan web (BlobHeadProbe "sha256:deadbeef")
                }

expectObservation :: Either RegistryPlanError BlobRouteObservation -> IO BlobRouteObservation
expectObservation = either (assertFailure . ("observation: " ++) . show) pure

-- Fixtures --------------------------------------------------------------------

withHostResolvedExposure ::
    Text ->
    ResolvedExposureSet lifecycleScope planId clusterId ->
    (forall service. ResolvedExposure 'HostLocal lifecycleScope planId clusterId service -> result) ->
    Either String result
withHostResolvedExposure service resolved use =
    either (Left . show) id $
        withResolvedExposure service resolved $ \exposure ->
            case resolvedExposureScope exposure of
                HostLocalName -> Right (use exposure)
                other -> Left ("expected a host inspection, got " <> show other)

withHostExposure ::
    ( forall lifecycleScope planId clusterId service.
      Exposure 'HostLocal lifecycleScope planId clusterId service ->
      IO result
    ) ->
    IO result
withHostExposure consume = do
    outcome <- withRuntimeExposure $ \_ _ _ _ resolved ->
        case withHostResolvedExposure "registry" resolved (consume . resolvedLocalExposure) of
            Left refusal -> assertFailure ("resolved exposure: " ++ show refusal)
            Right run -> run
    either (assertFailure . ("runtime exposure: " ++) . show) pure outcome

withHostPlan ::
    Int ->
    ( forall lifecycleScope planId clusterId service.
      RegistryPlan 'HostLocal 'ClusterOnly lifecycleScope planId clusterId service ->
      IO result
    ) ->
    IO result
withHostPlan revision consume =
    withHostExposure $ \registry -> do
        store <- expectEndpoint (clusterOnlyEndpoint "minio.default.svc:9000")
        case hostServedRegistryPlan hostLocalClient registry store (fromIntegral revision) of
            Left refusal -> assertFailure ("host plan: " ++ show refusal)
            Right plan -> consume plan

clusterPlan ::
    Int ->
    IO (RegistryPlan 'ClusterOnly 'ClusterOnly lifecycleScope planId clusterId service)
clusterPlan revision = do
    registry <- expectExposure (clusterServiceExposure "registry.default.svc" 5000)
    store <- expectEndpoint (clusterOnlyEndpoint "minio.default.svc:9000")
    either
        (assertFailure . ("cluster plan: " ++) . show)
        pure
        ( inClusterRegistryPlan
            ClusterReachesCluster
            clusterOnlyClient
            registry
            store
            (fromIntegral revision)
        )

expectEndpoint :: Either NetworkError (Endpoint scope) -> IO (Endpoint scope)
expectEndpoint = either (assertFailure . ("endpoint: " ++) . show) pure

expectExposure ::
    Either NetworkError (Exposure network lifecycleScope planId clusterId service) ->
    IO (Exposure network lifecycleScope planId clusterId service)
expectExposure = either (assertFailure . ("exposure: " ++) . show) pure

expectRoute ::
    Either RegistryPlanError (ReadyBlobRoute client store lifecycleScope planId clusterId service) ->
    IO (ReadyBlobRoute client store lifecycleScope planId clusterId service)
expectRoute = either (assertFailure . ("route: " ++) . show) pure

withName :: NetworkScope -> (forall scope. ScopeName scope -> result) -> result
withName HostLocal use = use HostLocalName
withName VmLocal use = use VmLocalName
withName ClusterOnly use = use ClusterOnlyName
