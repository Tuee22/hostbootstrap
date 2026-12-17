{-# LANGUAGE OverloadedStrings #-}

{- | The two assertions of the routed service contract that its isolated mutation proof mutates, and
the sample world they and the rest of the routed service specification share.

The module imports only the contract and the test libraries, so the proof stages it beside a copy
of the contract and compiles both without the rest of the library.  Every value here is written in
the spec: the contract is asked about the sample and its answer is compared with a literal.
-}
module RoutedServiceContractSpec (
    uncoveredRouteRefused,
    droppedEngineResultRefused,
    sampleIdentity,
    sampleInventory,
    sampleBrowse,
    sampleProbe,
    sampleServed,
    sampleDiscovery,
    sampleCaseIds,
    sampleReported,
    sampleHits,
    sampleStored,
    refused,
    admitted,
    closed,
) where

import Data.List.NonEmpty (NonEmpty)
import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.Set as Set
import Data.Text (Text)
import HostBootstrap.Service.Routed
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (testCase, (@?=))

{- | A registered route whose surface no journey drives is a promised route nobody tests.  Admission
refuses it by name before any case starts, and the same inventory with the journey restored
admits.
-}
uncoveredRouteRefused :: TestTree
uncoveredRouteRefused =
    testCase "a registered route without a journey refuses admission" $ do
        refused (admit uncoveredInventory) @?= Left [SurfaceWithoutJourney "archive-page"]
        admitted (admit sampleInventory) @?= Right sampleCaseIds
  where
    admit inventory = admitPlan sampleIdentity inventory sampleServed sampleDiscovery
    uncoveredInventory = sampleInventory{inventoryJourneys = [sampleBrowse{journeySurfaces = ["home-page"]}, sampleProbe]}

{- | A run that never reported one required engine's result cannot be closed, whatever the runner's
exit code says.  Closure names the missing case, issues no receipt for any other, and the complete
run closes with one receipt per case.
-}
droppedEngineResultRefused :: TestTree
droppedEngineResultRefused =
    testCase "dropping one required engine result refuses closure and issues no receipt" $ do
        refused (close droppedFirefox) @?= Left [NotCollected (CaseId "browse" "v" Firefox)]
        closed (close sampleReported) @?= Right sampleCaseIds
  where
    close reported = do
        plan <- admitPlan sampleIdentity sampleInventory sampleServed sampleDiscovery
        closeRun plan (Report 0 reported) (Witness sampleHits sampleStored)
    droppedFirefox = [reported | reported@(Reported ref _) <- sampleReported, ref /= Known (CaseId "browse" "v" Firefox)]

-- | The refusals of an admission or a closure, as a list, or nothing when it succeeded.
refused :: Either (NonEmpty Refusal) a -> Either [Refusal] ()
refused = either (Left . NonEmpty.toList) (const (Right ()))

-- | The cases an admission produced, in order.
admitted :: Either (NonEmpty Refusal) Plan -> Either [Refusal] [CaseId]
admitted = either (Left . NonEmpty.toList) (Right . Set.toAscList . planCases)

-- | The cases a closure issued receipts for, in order.
closed :: Either (NonEmpty Refusal) [Receipt] -> Either [Refusal] [CaseId]
closed = either (Left . NonEmpty.toList) (Right . map receiptCase)

sampleIdentity :: Identity
sampleIdentity = Identity "r1" "d1"

-- | The four cases of the sample, in order.
sampleCaseIds :: [CaseId]
sampleCaseIds =
    [ CaseId "browse" "v" Chromium
    , CaseId "browse" "v" Firefox
    , CaseId "browse" "v" WebKit
    , CaseId "probe" "v" RequestClient
    ]

-- | A browsed journey over two pages and a requested journey that stores a note.
sampleInventory :: Inventory
sampleInventory =
    Inventory
        { inventoryService = "sample"
        , inventoryAuthority = "sample:8080"
        , inventorySurfaces =
            [ Surface "home-page" "GET /" Browsed
            , Surface "archive-page" "GET /archive" Browsed
            , Surface "status-api" "POST /status" Requested
            ]
        , inventoryJourneys = [sampleBrowse, sampleProbe]
        }

sampleBrowse :: Journey
sampleBrowse =
    Journey
        { journeyName = "browse"
        , journeyActor = "visitor"
        , journeyKind = Browsed
        , journeySurfaces = ["home-page", "archive-page"]
        , journeyVariants = ["v"]
        , journeyAssertions = ["seen"]
        , journeyEffects = [Effect "GET /" 200, Effect "GET /archive" 200]
        , journeyStores = False
        }

sampleProbe :: Journey
sampleProbe =
    Journey
        { journeyName = "probe"
        , journeyActor = "client"
        , journeyKind = Requested
        , journeySurfaces = ["status-api"]
        , journeyVariants = ["v"]
        , journeyAssertions = ["posted"]
        , journeyEffects = [Effect "POST /status" 201]
        , journeyStores = True
        }

-- | The routes the sample service reports serving.
sampleServed :: [Text]
sampleServed = ["GET /", "GET /archive", "POST /status"]

-- | A discovery listing exactly the four expected cases, each expected to pass.
sampleDiscovery :: Discovery
sampleDiscovery =
    Discovery
        True
        ["chromium", "firefox", "webkit", "request"]
        [ Listed (Known (CaseId "browse" "v" Chromium)) True
        , Listed (Known (CaseId "browse" "v" Firefox)) True
        , Listed (Known (CaseId "browse" "v" WebKit)) True
        , Listed (Known (CaseId "probe" "v" RequestClient)) True
        ]

-- | The four cases, each passed once and printed its terminal observation.
sampleReported :: [Reported]
sampleReported =
    [ Reported (Known (CaseId "browse" "v" Chromium)) [Attempt Passed seenBrowse]
    , Reported (Known (CaseId "browse" "v" Firefox)) [Attempt Passed seenBrowse]
    , Reported (Known (CaseId "browse" "v" WebKit)) [Attempt Passed seenBrowse]
    , Reported (Known (CaseId "probe" "v" RequestClient)) [Attempt Passed (Just (Seen "r1" "d1" ["posted"]))]
    ]
  where
    seenBrowse = Just (Seen "r1" "d1" ["seen"])

-- | The service's own journal for the four cases.
sampleHits :: [Hit]
sampleHits =
    browsed "chromium" "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/139.0.7258.5 Safari/537.36"
        ++ browsed "firefox" "Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0"
        ++ browsed "webkit" "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Safari/605.1.15"
        ++ [Hit "POST /status" 201 "sample:8080" "Playwright/1.60.0 (x64; ubuntu 24.04) node/20.18" "r1.request.probe.v" "d1"]
  where
    browsed project agent =
        [ Hit "GET /" 200 "sample:8080" agent ("r1." <> project <> ".browse.v") "d1"
        , Hit "GET /archive" 200 "sample:8080" agent ("r1." <> project <> ".browse.v") "d1"
        ]

-- | The service's stored notes: one for the case that stores.
sampleStored :: [Text]
sampleStored = ["r1.request.probe.v"]
