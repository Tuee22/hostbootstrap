{-# LANGUAGE OverloadedStrings #-}

{- | The roster the @e2e-tabs@ case closes against, and the pure values its supervisor runs on.

The deployed web service is driven by three browser engines and by a plain request client. The case
passes only when the core's routed contract closes: an inventory authored here apart from any run,
the discovery the runner echoes before a browser starts, and the service's own journal and stored
marker read after the run. Every function below is pure so each is asserted by value; the supervisor
in "HostBootstrapDemo.Commands" is the one place a container starts.
-}
module HostBootstrapDemo.Journeys (
    AcceleratorLane (..),
    E2EMode (..),
    E2EInputs (..),
    StaleVariant (..),
    rowInventory,
    e2eClientArgs,
    webLogArgs,
    splitServiceLog,
    storedWitness,
    parseBinaryDigest,
    checkServedMessage,
    renderReceipt,
    renderRefusals,
)
where

import Data.Aeson (Object, decodeStrict)
import Data.ByteString (ByteString)
import qualified Data.ByteString.Char8 as BSC
import Data.Char (isDigit)
import Data.List (intercalate, partition)
import Data.List.NonEmpty (NonEmpty)
import qualified Data.List.NonEmpty as NonEmpty
import Data.Maybe (isJust)
import Data.Text (Text)
import qualified Data.Text as T
import HostBootstrap.Service.Routed (
    CaseId (CaseId),
    Effect (Effect),
    Hit (hitRoute, hitStatus, hitToken),
    Identity (Identity),
    Inventory (..),
    Journey (..),
    Kind (Browsed, Requested),
    Receipt,
    Refusal,
    Surface (Surface),
    engineProject,
    receiptCase,
    receiptHits,
    receiptIdentity,
 )
import HostBootstrapDemo.Web.Api (BudgetView (message))

-- | Whether the substrate has an accelerator daemon lane, and the backend name its daemon reports.
data AcceleratorLane = DaemonLane Text | NoDaemonLane
    deriving (Eq, Show)

-- | List the cases the runner would run, or run them.
data E2EMode = ListCases | RunCases
    deriving (Eq, Show)

-- | What one run of the client container is told: the node, the row's message and id, the run and the lane.
data E2EInputs = E2EInputs
    { e2eNode :: String
    , e2eMessage, e2eRow, e2eRun :: Text
    , e2eLane :: AcceleratorLane
    }
    deriving (Eq, Show)

-- | The served message is not the row's: the expected one and the one the service answered, when it answered one.
data StaleVariant = StaleVariant Text (Maybe Text)
    deriving (Eq, Show)

{- | Every journey of one row, apart from the run that executes it: the browser journeys on three engines,
the request journeys on the plain client, and the effects each leaves in the service's own journal.
-}
rowInventory :: AcceleratorLane -> Text -> Text -> Inventory
rowInventory lane row authority =
    Inventory
        { inventoryService = "hostbootstrap-demo-web"
        , inventoryAuthority = authority
        , inventorySurfaces = surfaces
        , inventoryJourneys = browsedJourneys lane row ++ requestedJourneys row
        }

surfaces :: [Surface]
surfaces =
    [ Surface "spa-shell" "ANY /" Browsed
    , Surface "spa-bundle" "ANY /app.js" Browsed
    , Surface "budget-api" "ANY /api/budget" Requested
    , Surface "accelerator-add-api" "ANY /api/accelerator/add" Requested
    , Surface "marker-read" "GET /api/durable/marker" Requested
    , Surface "marker-write" "POST /api/durable/marker" Requested
    , Surface "marker-refused" "OTHER /api/durable/marker" Requested
    ]

browsedJourneys :: AcceleratorLane -> Text -> [Journey]
browsedJourneys lane row =
    [ pageJourney "overview-content" [row] ["heading-visible", "message-rendered", "budget-line"]
    , pageJourney "budget-content" ["default"] ["fits-true"]
    , pageJourney "status-content" ["default"] ["pods-line"]
    , pageJourney "tabs-navigation" ["default"] ["four-tabs", "heading-visible"]
    , acceleratorJourney lane
    ]

-- | A journey of a visitor's browser: the page, its bundle and the budget the page fetches on load.
pageJourney :: Text -> [Text] -> [Text] -> Journey
pageJourney name variants assertions =
    Journey
        { journeyName = name
        , journeyActor = "visitor"
        , journeyKind = Browsed
        , journeySurfaces = ["spa-shell", "spa-bundle"]
        , journeyVariants = variants
        , journeyAssertions = assertions
        , journeyEffects = [Effect "ANY /" 200, Effect "ANY /app.js" 200, Effect "ANY /api/budget" 200]
        , journeyStores = False
        }

-- | The Accelerator tab: the daemon's sum on a lane that has one, the unavailable report on a lane that has none.
acceleratorJourney :: AcceleratorLane -> Journey
acceleratorJourney (DaemonLane backend) =
    withAddRoute 200 (pageJourney "accelerator-add" [backend] ["sum-shown", "backend-shown", "artifact-shown", "float32-rounding"])
acceleratorJourney NoDaemonLane =
    withAddRoute 503 (pageJourney "accelerator-unavailable" ["no-lane"] ["error-shown", "backend-unavailable"])

withAddRoute :: Int -> Journey -> Journey
withAddRoute status journey =
    journey
        { journeySurfaces = journeySurfaces journey ++ ["accelerator-add-api"]
        , journeyEffects = journeyEffects journey ++ [Effect "ANY /api/accelerator/add" status]
        }

requestedJourneys :: Text -> [Journey]
requestedJourneys row = [acceleratorRefusal, budgetApi row, bundleServed, markerLifecycle, markerMethodRefusal, unknownRoute]

-- | An add the service refuses before any daemon is asked.
acceleratorRefusal :: Journey
acceleratorRefusal =
    requestJourney "accelerator-refusal" ["invalid-number"] ["refused-400", "backend-invalid-request"] ["accelerator-add-api"] [Effect "ANY /api/accelerator/add" 400]

-- | The budget the page fetches, read as a client: the row's message and the declared budget.
budgetApi :: Text -> Journey
budgetApi row = requestJourney "budget-api" [row] ["budget-ok", "message-served"] ["budget-api"] [Effect "ANY /api/budget" 200]

-- | The shell and the bundle, fetched without a browser.
bundleServed :: Journey
bundleServed =
    requestJourney "bundle-served" ["default"] ["shell-served", "bundle-served"] ["spa-shell", "spa-bundle"] [Effect "ANY /" 200, Effect "ANY /app.js" 200]

-- | The two methods the marker route refuses.
markerMethodRefusal :: Journey
markerMethodRefusal =
    requestJourney "marker-method-refusal" ["put", "delete"] ["method-refused"] ["marker-refused"] [Effect "OTHER /api/durable/marker" 405]

-- | A path nothing serves, a nested path under a served one and the daemon's private path.
unknownRoute :: Journey
unknownRoute =
    requestJourney "unknown-route" ["not-found", "nested-api", "private-daemon"] ["route-refused"] ["spa-shell"] [Effect "<unmatched>" 404]

-- | The one journey that stores: absent, written, then read back, leaving exactly one stored marker.
markerLifecycle :: Journey
markerLifecycle =
    (requestJourney "marker-lifecycle" ["default"] ["marker-absent", "marker-written", "marker-read"] ["marker-read", "marker-write"] effects){journeyStores = True}
  where
    effects = [Effect "GET /api/durable/marker" 404, Effect "POST /api/durable/marker" 200, Effect "GET /api/durable/marker" 200]

-- | A journey of an API client: no page and no bundle, the surfaces named and the effects they leave.
requestJourney :: Text -> [Text] -> [Text] -> [Text] -> [Effect] -> Journey
requestJourney name variants assertions covered effects =
    Journey
        { journeyName = name
        , journeyActor = "client"
        , journeyKind = Requested
        , journeySurfaces = covered
        , journeyVariants = variants
        , journeyAssertions = assertions
        , journeyEffects = effects
        , journeyStores = False
        }

{- | The client container as one @docker run@ argument vector: no shell, each value its own argument.
The image and the node-modules path are the supervisor's constants, so a case can assert them by value.
-}
e2eClientArgs :: String -> String -> E2EMode -> E2EInputs -> [String]
e2eClientArgs image nodeModules mode inputs =
    ["run", "--rm", "--network", "kind", "--workdir", "/workspace/demo/playwright", "--entrypoint", "playwright"]
        ++ concat [["-e", setting] | setting <- environment]
        ++ [image, "test"]
        ++ ["--list" | mode == ListCases]
        ++ ["--reporter=json"]
  where
    environment =
        [ "BASE_URL=http://" ++ e2eNode inputs ++ ":30080"
        , "EXPECTED_MESSAGE=" ++ T.unpack (e2eMessage inputs)
        , "ROUTED_RUN=" ++ T.unpack (e2eRun inputs)
        , "ROUTED_ROW=" ++ T.unpack (e2eRow inputs)
        ]
            ++ ["EXPECTED_ACCELERATOR_BACKEND=" ++ T.unpack backend | DaemonLane backend <- [e2eLane inputs]]
            ++ ["NODE_PATH=" ++ nodeModules]

-- | Read every web pod's whole log from inside the kind node, not the last ten lines of each.
webLogArgs :: String -> [String]
webLogArgs node = ["exec", node, "kubectl", "logs", "-l", "app=hostbootstrap-demo-web", "--tail=-1"]

{- | The lines of a pod log that are JSON objects, one per line, and how many other non-blank lines the
log held (the service's own banner and the runtime's messages are not journal lines).
-}
splitServiceLog :: ByteString -> (ByteString, Int)
splitServiceLog logBytes = (BSC.unlines journal, length others)
  where
    (journal, others) = partition isObject (filter (not . BSC.null) (BSC.lines logBytes))
    isObject line = isJust (decodeStrict line :: Maybe Object)

{- | The tokens of the stored markers: every non-empty token of a successful marker write, provided the
marker the service left reads back as the bytes a write stores. A marker that differs, or is absent,
witnesses no stored effect at all.
-}
storedWitness :: ByteString -> ByteString -> [Hit] -> [Text]
storedWitness expected observed hits
    | observed == expected = [hitToken hit | hit <- hits, hitRoute hit == "POST /api/durable/marker", hitStatus hit == 200, not (T.null (hitToken hit))]
    | otherwise = []

{- | The digest in one @sha256sum@ line over the project binary, or nothing when the output is any other shape:
a second line, another path, or a digest that is not 64 lowercase hexadecimal digits.
-}
parseBinaryDigest :: String -> Maybe Text
parseBinaryDigest output = case lines output of
    [line] | [digest, path] <- words line, path == "/usr/local/bin/hostbootstrap-demo", isSha256 digest -> Just (T.pack digest)
    _ -> Nothing
  where
    isSha256 digest = length digest == 64 && all isLowerHex digest
    isLowerHex character = isDigit character || character `elem` ['a' .. 'f']

-- | The served budget view names the message the row expects.
checkServedMessage :: Text -> ByteString -> Either StaleVariant ()
checkServedMessage expected body = case decodeStrict body of
    Just view | message view == expected -> Right ()
    other -> Left (StaleVariant expected (message <$> other))

-- | One closed case on one line: the journey, variant and engine, the run and deployment it closed against, and its hits.
renderReceipt :: Receipt -> String
renderReceipt receipt =
    unwords
        [ "receipt"
        , T.unpack journey
        , T.unpack variant
        , T.unpack (engineProject engine)
        , "run=" ++ T.unpack run
        , "deployment=" ++ T.unpack deployment
        , "hits=" ++ show (length (receiptHits receipt))
        ]
  where
    CaseId journey variant engine = receiptCase receipt
    Identity run deployment = receiptIdentity receipt

-- | The refusals of a closure, one per line and at most forty, then the count of the rest.
renderRefusals :: NonEmpty Refusal -> String
renderRefusals refusals = intercalate "\n" (map show shown ++ remainder)
  where
    (shown, rest) = splitAt 40 (NonEmpty.toList refusals)
    remainder = ["... and " ++ show (length rest) ++ " more" | not (null rest)]
