{-# LANGUAGE OverloadedStrings #-}

{- | The end-to-end roster, held by the real service and the real contract.

The @e2e-tabs@ case closes only when the core's routed contract does, so these cases hold each
input of that closure apart from the browsers, which a host without a cluster cannot start: the
roster enumerated independently of the code that builds it, the listings the runner recorded, the
service's own journal read over a real socket, the exit-zero refusals, the supervisor's pure
helpers, the supervisor itself run against the real service with every command it would send to the
cluster answered from a script, the source shape of the supervisor and of the service's witness, the
browser project's specs against the listings recorded from them, and the catalog of the reviewed
mutants. Nothing here starts a container or a browser.
-}
module JourneySpec (tests) where

import Control.Concurrent (forkIO, killThread, threadDelay)
import Control.Concurrent.MVar (MVar, modifyMVar_, newMVar, readMVar)
import Control.Exception (bracket, finally)
import Control.Monad (unless, void)
import Control.Monad.Trans.Except (runExceptT)
import Crypto.Hash (Digest, SHA256, hash)
import Data.Aeson (FromJSON (parseJSON), Object, Value, object, withObject, (.:), (.=))
import qualified Data.Aeson as Aeson
import Data.Aeson.Types (Parser)
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Char8 as ByteStringChar
import qualified Data.ByteString.Lazy as LazyByteString
import Data.Char (toLower)
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.List (intercalate, isInfixOf, nub, sort)
import Data.List.NonEmpty (NonEmpty ((:|)))
import qualified Data.List.NonEmpty as NonEmpty
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TextEncoding
import HostBootstrap.Harness (AssertionVerdict (AssertionFail, AssertionPass))
import HostBootstrap.Lift (LiftLeaf (RawCmd))
import HostBootstrap.Service.Routed (
    Attempt (Attempt),
    CaseId (CaseId),
    Discovery (Discovery),
    Effect (Effect),
    Engine (Chromium, Firefox, RequestClient, WebKit),
    Hit (Hit, hitDeployment, hitToken),
    Identity (Identity),
    Inventory (inventoryJourneys, inventorySurfaces),
    Journey (journeyAssertions, journeyEffects, journeyKind, journeyName),
    Kind (Browsed, Requested),
    Listed (Listed),
    Plan,
    Receipt,
    Ref (Known),
    Refusal (..),
    Report (Report),
    Reported (Reported),
    Seen (Seen),
    Status (Failed, Passed),
    Surface (Surface),
    Witness (Witness),
    admitPlan,
    caseToken,
    closeRun,
    engineProject,
    expectedCases,
    planCases,
    receiptCase,
    userAgentEngine,
 )
import HostBootstrap.Service.Routed.Wire (decodeDiscovery, decodeJournal)
import HostBootstrapDemo.Commands (closeE2E, e2eRunnerArgs, e2eVerdict)
import HostBootstrapDemo.Journeys (
    AcceleratorLane (DaemonLane, NoDaemonLane),
    E2EInputs (..),
    E2EMode (ListCases, RunCases),
    StaleVariant (StaleVariant),
    checkServedMessage,
    e2eClientArgs,
    parseBinaryDigest,
    renderReceipt,
    renderRefusals,
    rowInventory,
    splitServiceLog,
    storedWitness,
    webLogArgs,
 )
import HostBootstrapDemo.Web.Api (BudgetView (cpu, fits, memory, message, podReplicas, storage))
import HostBootstrapDemo.Web.Server (Route (..), demoServedRoutes, newAcceleratorHub, routeOf, routeTemplate, servedApp)
import qualified Network.Socket as NS
import Network.Socket.ByteString (recv, sendAll)
import Network.Wai.Handler.Warp (testWithApplication)
import RootSelection (ConsumerRoot, consumerPath, outerPath, requireConsumerRoot, requireOuterCheckout)
import SourceGuard (countHaskellIdentifier, countHaskellTokenSequence, readUtf8)
import System.Directory (createDirectoryIfMissing, doesFileExist, listDirectory, removePathForcibly, withCurrentDirectory)
import System.Exit (ExitCode (ExitFailure, ExitSuccess))
import System.FilePath (joinPath, (</>))
import qualified System.FilePath.Posix as Posix
import System.IO (BufferMode (BlockBuffering), Handle, hClose, hSetBinaryMode, hSetBuffering)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (createPipe)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (Assertion, assertBool, assertEqual, assertFailure, testCase, (@?=))
import Text.Read (readMaybe)

tests :: TestTree
tests =
    testGroup
        "JourneySpec"
        [ rosterIsEnumerated
        , recordedListingsAdmit
        , servedRoutesEqualSurfaces
        , serviceJournalsEveryRequest
        , budgetContract
        , markerContract
        , unknownRoutesAreRefused
        , completeJourneysClose
        , exitZeroNeverCloses
        , supervisorHelpersAreExact
        , e2eSupervisor
        , e2eClosesOnlyThroughTheContract
        , serviceWitnessIsWired
        , specsNameTheRoster
        , mutationCatalogIsApplicable
        ]

-- ---------------------------------------------------------------------------
-- The roster, enumerated here and nowhere else

-- | The four browser journeys every lane runs, each with the variant it runs under.
browsedEverywhere :: Text -> [(Text, Text)]
browsedEverywhere row =
    [ ("overview-content", row)
    , ("budget-content", "default")
    , ("status-content", "default")
    , ("tabs-navigation", "default")
    ]

-- | The browser journeys of a row on a lane with a daemon.
browsedWithDaemon :: Text -> [(Text, Text)]
browsedWithDaemon row = browsedEverywhere row ++ [("accelerator-add", "linux-cpu")]

-- | The browser journeys of a row on a lane with no daemon.
browsedWithoutDaemon :: Text -> [(Text, Text)]
browsedWithoutDaemon row = browsedEverywhere row ++ [("accelerator-unavailable", "no-lane")]

-- | The journeys of the plain request client, which do not depend on the lane.
requested :: Text -> [(Text, Text)]
requested row =
    [ ("accelerator-refusal", "invalid-number")
    , ("budget-api", row)
    , ("bundle-served", "default")
    , ("marker-lifecycle", "default")
    , ("marker-method-refusal", "put")
    , ("marker-method-refusal", "delete")
    , ("unknown-route", "not-found")
    , ("unknown-route", "nested-api")
    , ("unknown-route", "private-daemon")
    ]

-- | Every case of a row: each browser journey on the three engines, each request journey on the client.
rosterCases :: [(Text, Text)] -> Text -> [CaseId]
rosterCases browsed row = onBrowsers ++ onClient
  where
    onBrowsers = [CaseId journey variant engine | (journey, variant) <- browsed, engine <- [Chromium, Firefox, WebKit]]
    onClient = [CaseId journey variant RequestClient | (journey, variant) <- requested row]

rosterIsEnumerated :: TestTree
rosterIsEnumerated =
    testCase "the roster is the independently enumerated set of journeys, variants and engines" $
        mapM_ rowRosterIsEnumerated ["hello-world", "hello-universe"]

rowRosterIsEnumerated :: Text -> Assertion
rowRosterIsEnumerated row = do
    length withDaemon @?= 24
    length withoutDaemon @?= 24
    expectedCases (rowInventory daemonLane row "n:30080") @?= Set.fromList withDaemon
    expectedCases (rowInventory NoDaemonLane row "n:30080") @?= Set.fromList withoutDaemon
  where
    withDaemon = rosterCases (browsedWithDaemon row) row
    withoutDaemon = rosterCases (browsedWithoutDaemon row) row

-- | The lane of a Linux CPU host, whose daemon reports its own backend name.
daemonLane :: AcceleratorLane
daemonLane = DaemonLane "linux-cpu"

-- ---------------------------------------------------------------------------
-- The listings the runner recorded

-- | The bytes of one of the files the runner's capture recorded.
recordedBytes :: FilePath -> IO ByteString
recordedBytes name = do
    root <- requireConsumerRoot
    ByteString.readFile (consumerPath root ["test", "golden", "journeys", name])

-- | One of the listings the runner recorded, decoded by the contract's own reader.
recordedListing :: FilePath -> IO Discovery
recordedListing name = do
    bytes <- recordedBytes name
    either (assertFailure . refusalText) pure (decodeDiscovery bytes)
  where
    refusalText = ((name ++ " does not decode: ") ++) . show

worldListing, universeListing, noLaneListing :: IO Discovery
worldListing = recordedListing "list-hello-world-daemon.json"
universeListing = recordedListing "list-hello-universe-daemon.json"
noLaneListing = recordedListing "list-hello-world-nolane.json"

-- | The deployment the service under test names, written as the digest the supervisor admits: 64 lowercase hex digits.
deploymentLabel :: Text
deploymentLabel = T.replicate 32 "ab"

-- | Admit a listing against a row's roster, as the supervisor does.
admitted :: AcceleratorLane -> Text -> [Text] -> Discovery -> Either (NonEmpty Refusal) Plan
admitted lane row = admitPlan (Identity "cap1" deploymentLabel) (rowInventory lane row "example:30080")

-- | The refusals of a refused admission or closure, and none for an accepted one.
refusalsOf :: Either (NonEmpty Refusal) a -> [Refusal]
refusalsOf = either NonEmpty.toList (const [])

assertRefuses :: String -> Refusal -> Either (NonEmpty Refusal) a -> Assertion
assertRefuses label expected outcome = assertBool failure (expected `elem` found)
  where
    found = refusalsOf outcome
    failure = concat [label, ": ", show expected, " is not among ", show found]

recordedListingsAdmit :: TestTree
recordedListingsAdmit =
    testCase "each recorded listing admits its row and each deviation of it is refused by name" $ do
        world <- worldListing
        universe <- universeListing
        noLane <- noLaneListing
        listingAdmits daemonLane "hello-world" world
        listingAdmits daemonLane "hello-universe" universe
        listingAdmits NoDaemonLane "hello-world" noLane
        deviationsAreRefused world

listingAdmits :: AcceleratorLane -> Text -> Discovery -> Assertion
listingAdmits lane row listing = either (assertFailure . show) (const (pure ())) (admitted lane row demoServedRoutes listing)

-- | Each way a listing can differ from the roster of the world row, refused by name.
deviationsAreRefused :: Discovery -> Assertion
deviationsAreRefused world@(Discovery forbidOnly projects listed) = do
    assertRefuses "a case the runner did not list" (MissingCase overview) (admitWorld withoutOverview)
    assertRefuses "a case the roster does not imply" (UnexpectedCase stray) (admitWorld withStray)
    assertRefuses "a runner that allows .only" ForbidOnlyOff (admitWorld allowingOnly)
    assertRefuses "the other row's listing" (MissingCase (CaseId "overview-content" "hello-universe" Chromium)) otherRow
    assertRefuses "the other row's listing" (UnexpectedCase (CaseId "overview-content" "hello-world" Chromium)) otherRow
  where
    overview = CaseId "overview-content" "hello-world" Firefox
    stray = CaseId "overview-content" "hello-world" RequestClient
    withoutOverview = Discovery forbidOnly projects (filter (/= Listed (Known overview) True) listed)
    withStray = Discovery forbidOnly projects (Listed (Known stray) True : listed)
    allowingOnly = Discovery False projects listed
    admitWorld = admitted daemonLane "hello-world" demoServedRoutes
    otherRow = admitted daemonLane "hello-universe" demoServedRoutes world

-- ---------------------------------------------------------------------------
-- The routes the service serves

-- | Requests by method and path, and the route each is dispatched to.
routeCases :: [(ByteString, [Text], Route)]
routeCases =
    [ ("POST", ["api", "durable", "marker"], RouteMarkerWrite)
    , ("GET", ["api", "durable", "marker"], RouteMarkerRead)
    , ("HEAD", ["api", "durable", "marker"], RouteMarkerRefused)
    , ("GET", ["api", "budget"], RouteBudget)
    , ("GET", ["api", "budget", "extra"], RouteUnmatched)
    , ("GET", ["api", "accelerator", "add"], RouteAccelerator)
    , ("GET", ["app.js"], RouteBundle)
    , ("GET", ["app.js", "extra"], RouteUnmatched)
    , ("GET", [], RouteIndex)
    , ("POST", [], RouteIndex)
    ]

dispatches :: (ByteString, [Text], Route) -> Assertion
dispatches (method, path, expected) = routeOf method path @?= expected

servedRoutesEqualSurfaces :: TestTree
servedRoutesEqualSurfaces =
    testCase "the routes the service serves are the surfaces the roster declares, and every other path is unmatched" $ do
        sort demoServedRoutes @?= sort declaredRoutes
        map routeTemplate [minBound .. maxBound] @?= servedTemplates ++ ["<unmatched>"]
        demoServedRoutes @?= servedTemplates
        mapM_ dispatches routeCases
        world <- worldListing
        assertRefuses "a surface the service stopped serving" (UnservedSurface "marker-write") (admitServing withoutWrite world)
        assertRefuses "a route the roster does not declare" (UndeclaredRoute "GET /extra") (admitServing ("GET /extra" : demoServedRoutes) world)
  where
    servedTemplates = ["ANY /", "ANY /app.js", "ANY /api/budget", "ANY /api/accelerator/add", "GET /api/durable/marker", "POST /api/durable/marker", "OTHER /api/durable/marker"]
    declaredRoutes = [route | Surface _ route _ <- inventorySurfaces (rowInventory daemonLane "hello-world" "n:30080")]
    withoutWrite = filter (/= "POST /api/durable/marker") demoServedRoutes
    admitServing served = admitted daemonLane "hello-world" served

-- ---------------------------------------------------------------------------
-- The real service over a real socket

-- | A running copy of the real public application and the pipe its journal is written to.
data Service = Service
    { servicePort :: Int
    , serviceDirectory :: FilePath
    , serviceJournal :: MVar ByteString
    , serviceAuthority :: Text
    -- ^ the host the requests name, which the journal records
    }

-- | The authority a client of the loopback service names in its requests.
loopbackAuthority :: Int -> Text
loopbackAuthority port = "127.0.0.1:" <> T.pack (show port)

-- | The marker file of a running service.
markerOf :: Service -> FilePath
markerOf service = serviceDirectory service </> "marker"

-- | The token a successful marker write stores.
markerToken :: ByteString
markerToken = "hostbootstrap-destroy-up-v1"

{- | Run the real application on a free port. Its journal handle is the write end of a pipe that is
block buffered the way a container's standard output is, and a thread drains the read end, so a line
the application did not flush never reaches 'awaitJournal'. The directory holds the marker file and
a one-line bundle under the relative path the application serves it from.
-}
withService :: (Service -> IO a) -> IO a
withService action = withSystemTempDirectory "journey-service" (serviceIn action)

serviceIn :: (Service -> IO a) -> FilePath -> IO a
serviceIn action directory = do
    writeBundle directory
    (readEnd, writeEnd) <- createPipe
    mapM_ (`hSetBinaryMode` True) [readEnd, writeEnd]
    hSetBuffering writeEnd (BlockBuffering Nothing)
    drained <- newMVar ByteString.empty
    reader <- forkIO (drain readEnd drained)
    hub <- newAcceleratorHub
    let application = servedApp writeEnd deploymentLabel (directory </> "marker") "Hello, journey!" hub
    testWithApplication (pure application) (\port -> action (Service port directory drained (loopbackAuthority port)))
        `finally` (hClose writeEnd >> killThread reader >> hClose readEnd)

-- | The bundle the application serves from its relative path, under a directory of its own.
writeBundle :: FilePath -> IO ()
writeBundle directory = do
    createDirectoryIfMissing True (directory </> "web" </> "public")
    ByteString.writeFile (directory </> "web" </> "public" </> "app.js") "console.log(\"bundle\");\n"

drain :: Handle -> MVar ByteString -> IO ()
drain readEnd collected = do
    chunk <- ByteString.hGetSome readEnd 4096
    unless (ByteString.null chunk) $ do
        modifyMVar_ collected (pure . (<> chunk))
        drain readEnd collected

-- | The journal once it holds the given number of lines, and exactly that many.
awaitJournal :: Service -> Int -> IO [Hit]
awaitJournal service count = do
    bytes <- pollJournal service count (500 :: Int)
    length (ByteStringChar.lines bytes) @?= count
    either (assertFailure . show) pure (decodeJournal bytes)

-- | The journal bytes as soon as they hold the lines wanted, or after five seconds of waiting.
pollJournal :: Service -> Int -> Int -> IO ByteString
pollJournal service count attempts = do
    bytes <- readMVar (serviceJournal service)
    if length (ByteStringChar.lines bytes) >= count || attempts <= 0
        then pure bytes
        else threadDelay 10000 >> pollJournal service count (attempts - 1)

-- | A status, the headers (names in lower case) and the body of one reply.
data Reply = Reply
    { replyStatus :: Int
    , replyHeaders :: [(ByteString, ByteString)]
    , replyBody :: ByteString
    }

-- | One reply header by name, whatever case the service wrote it in.
replyHeader :: ByteString -> Reply -> Maybe ByteString
replyHeader name reply = lookup (ByteStringChar.map toLower name) (replyHeaders reply)

-- | One HTTP/1.0 request over a fresh connection, carrying the service's own authority and the headers given.
request :: Service -> ByteString -> ByteString -> [(ByteString, ByteString)] -> IO Reply
request service method target headers = do
    received <- exchange (servicePort service) payload
    maybe (assertFailure ("an unparseable reply: " ++ show received)) pure (parseReply received)
  where
    payload = ByteString.intercalate "\r\n" (requestLine : map header allHeaders) <> "\r\n\r\n"
    requestLine = method <> " " <> target <> " HTTP/1.0"
    allHeaders = ("Host", TextEncoding.encodeUtf8 (serviceAuthority service)) : ("Content-Length", "0") : headers
    header (name, value) = name <> ": " <> value

-- | A GET with no headers beyond the host.
get :: Service -> ByteString -> IO Reply
get service target = request service "GET" target []

-- | A request to the marker route with the given method.
markerRequest :: Service -> ByteString -> IO Reply
markerRequest service method = request service method "/api/durable/marker" []

-- | Send the bytes to the loopback port and read the reply to its end.
exchange :: Int -> ByteString -> IO ByteString
exchange port payload = bracket (NS.socket NS.AF_INET NS.Stream NS.defaultProtocol) NS.close talk
  where
    talk client = do
        NS.connect client (NS.SockAddrInet (fromIntegral port) (NS.tupleToHostAddress (127, 0, 0, 1)))
        sendAll client payload
        receiveAll client

receiveAll :: NS.Socket -> IO ByteString
receiveAll client = go []
  where
    go chunks = do
        chunk <- recv client 4096
        if ByteString.null chunk then pure (ByteString.concat (reverse chunks)) else go (chunk : chunks)

parseReply :: ByteString -> Maybe Reply
parseReply bytes = do
    statusLine : headerLines <- Just (map (ByteStringChar.filter (/= '\r')) (ByteStringChar.lines headBytes))
    _ : code : _ <- Just (ByteStringChar.words statusLine)
    status <- readMaybe (ByteStringChar.unpack code)
    Just (Reply status (map splitHeader headerLines) (ByteString.drop 4 rest))
  where
    (headBytes, rest) = ByteString.breakSubstring "\r\n\r\n" bytes
    splitHeader line = (ByteStringChar.map toLower name, ByteStringChar.dropWhile (== ' ') (ByteString.drop 1 value))
      where
        (name, value) = ByteStringChar.break (== ':') line

serviceJournalsEveryRequest :: TestTree
serviceJournalsEveryRequest =
    testCase "the real service journals every request, names its deployment in every response and gives its page no icon to fetch" (withService journalsEveryRequest)

journalsEveryRequest :: Service -> Assertion
journalsEveryRequest service = do
    tokened <- request service "GET" "/api/budget" [("x-routed-token", tokenSent), ("User-Agent", "agent-one")]
    plain <- get service "/no-such-page"
    shell <- get service "/"
    map (replyHeader "X-Routed-Deployment") [tokened, plain, shell] @?= replicate 3 (Just (TextEncoding.encodeUtf8 deploymentLabel))
    assertBool "the page does not name an empty icon, so a browser would ask for /favicon.ico" (emptyIcon `ByteString.isInfixOf` replyBody shell)
    hits <- awaitJournal service 3
    hits @?= [hit "ANY /api/budget" 200 "agent-one" tokenSent, hit "<unmatched>" 404 "" "", hit "ANY /" 200 "" ""]
  where
    emptyIcon = "<link rel=\"icon\" href=\"data:,\">"
    tokenSent = "run.chromium.journey.variant"
    hit route status agent token = Hit route status (serviceAuthority service) agent (TextEncoding.decodeUtf8 token) deploymentLabel

{- | The case a reviewed route or budget mutant must fail, at the assertions the mutation catalog
names. It reads the public budget as a client would and compares each field with the declared
budget written out here.
-}
budgetContract :: TestTree
budgetContract =
    testGroup
        "BudgetContract"
        [testCase "the public budget contract answers GET /api/budget as declared" (withService budgetIsDeclared)]

budgetIsDeclared :: Service -> Assertion
budgetIsDeclared service = do
    reply <- get service "/api/budget"
    assertEqual "GET /api/budget status" 200 (replyStatus reply)
    view <- maybe (assertFailure "the budget reply is not a budget view") pure (Aeson.decodeStrict (replyBody reply))
    assertEqual "budget cpu" 6 (cpu view)
    assertEqual "budget memory" 10 (memory view)
    assertEqual "budget storage" 80 (storage view)
    assertEqual "pod replicas" 2 (podReplicas view)
    assertEqual "budget fits" True (fits view)
    assertEqual "served message" "Hello, journey!" (message view)

markerContract :: TestTree
markerContract =
    testCase "the marker route answers absent, written, read and refused methods as declared, and the journal records each" (withService markerLifecycle)

-- | The route and status the journal must hold for the marker requests of 'markerLifecycle', in order.
markerJournal :: [(Text, Int)]
markerJournal =
    [ ("GET /api/durable/marker", 404)
    , ("POST /api/durable/marker", 200)
    , ("GET /api/durable/marker", 200)
    , ("OTHER /api/durable/marker", 405)
    , ("OTHER /api/durable/marker", 405)
    ]

markerLifecycle :: Service -> Assertion
markerLifecycle service = do
    absent <- markerRequest service "GET"
    (replyStatus absent, replyBody absent) @?= (404, "not found")
    written <- markerRequest service "POST"
    (replyStatus written, replyBody written) @?= (200, markerToken)
    readBack <- markerRequest service "GET"
    (replyStatus readBack, replyBody readBack) @?= (200, markerToken)
    refused <- mapM (markerRequest service) ["PUT", "DELETE"]
    map replyStatus refused @?= [405, 405]
    map (replyHeader "allow") refused @?= replicate 2 (Just "GET, POST")
    map replyBody refused @?= replicate 2 "method not allowed"
    hits <- awaitJournal service 5
    routesAndStatuses hits @?= markerJournal
    ByteString.readFile (markerOf service) >>= (@?= markerToken)

routesAndStatuses :: [Hit] -> [(Text, Int)]
routesAndStatuses hits = [(route, status) | Hit route status _ _ _ _ <- hits]

unknownRoutesAreRefused :: TestTree
unknownRoutesAreRefused =
    testCase "an unknown path and the private daemon path answer not found and are journaled as unmatched" (withService unknownPathsAreRefused)

unknownPathsAreRefused :: Service -> Assertion
unknownPathsAreRefused service = do
    replies <- mapM (get service) ["/no-such-page", "/api/budget/extra", "/api/accelerator/daemon"]
    map replyStatus replies @?= replicate 3 404
    map replyBody replies @?= replicate 3 "not found"
    hits <- awaitJournal service 3
    routesAndStatuses hits @?= replicate 3 ("<unmatched>", 404)

-- ---------------------------------------------------------------------------
-- A complete set of journeys, driven against the real service

-- | The requests that produce the effects of the page journeys against a service with no daemon.
pageEffects :: [(Effect, (ByteString, ByteString))]
pageEffects =
    [ (Effect "ANY /" 200, ("GET", "/"))
    , (Effect "ANY /app.js" 200, ("GET", "/app.js"))
    , (Effect "ANY /api/budget" 200, ("GET", "/api/budget"))
    , (Effect "<unmatched>" 404, ("GET", "/no-such-page"))
    ]

-- | The requests that produce the effects of the accelerator journeys against a service with no daemon.
acceleratorEffects :: [(Effect, (ByteString, ByteString))]
acceleratorEffects =
    [ (Effect "ANY /api/accelerator/add" 503, ("GET", "/api/accelerator/add?requestId=journey&left=1&right=2"))
    , (Effect "ANY /api/accelerator/add" 400, ("GET", "/api/accelerator/add?requestId=journey&left=abc&right=1"))
    ]

-- | The requests that produce the effects of the marker journeys.
markerEffects :: [(Effect, (ByteString, ByteString))]
markerEffects =
    [ (Effect "GET /api/durable/marker" 404, ("GET", "/api/durable/marker"))
    , (Effect "GET /api/durable/marker" 200, ("GET", "/api/durable/marker"))
    , (Effect "POST /api/durable/marker" 200, ("POST", "/api/durable/marker"))
    , (Effect "OTHER /api/durable/marker" 405, ("PUT", "/api/durable/marker"))
    ]

-- | A user agent each engine's classifier recognizes.
userAgentOf :: Engine -> ByteString
userAgentOf engine = case engine of
    Chromium -> "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) HeadlessChrome/130.0.0.0 Safari/537.36"
    Firefox -> "Mozilla/5.0 (X11; Linux x86_64; rv:130.0) Gecko/20100101 Firefox/130.0"
    WebKit -> "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"
    RequestClient -> "Playwright/1.65.2 (x64; linux)"

agentIsClassified :: Engine -> Assertion
agentIsClassified engine = userAgentEngine (TextEncoding.decodeUtf8 (userAgentOf engine)) @?= Just engine

-- | The journey of that name, which the roster must declare exactly once.
journeyNamed :: Inventory -> Text -> IO Journey
journeyNamed inventory name = case filter ((== name) . journeyName) (inventoryJourneys inventory) of
    [journey] -> pure journey
    found -> assertFailure (concat ["the roster names ", show (length found), " journeys called ", show name])

-- | Drive one case's declared effects with its token and its engine's user agent, and count them.
driveCase :: Service -> Text -> Inventory -> CaseId -> IO Int
driveCase service run inventory c@(CaseId name _ engine) = do
    effects <- journeyEffects <$> journeyNamed inventory name
    mapM_ (driveEffect service headers) effects
    pure (length effects)
  where
    headers = [("x-routed-token", TextEncoding.encodeUtf8 (caseToken run c)), ("User-Agent", userAgentOf engine)]

driveEffect :: Service -> [(ByteString, ByteString)] -> Effect -> Assertion
driveEffect service headers effect@(Effect _ status) = do
    (method, target) <- maybe (assertFailure ("no request produces " ++ show effect)) pure (lookup effect producers)
    reply <- request service method target headers
    replyStatus reply @?= status
  where
    producers = pageEffects ++ acceleratorEffects ++ markerEffects

-- | Every case reported as one clean pass that names the run, the deployment and every assertion.
cleanReport :: Inventory -> Text -> Text -> [CaseId] -> IO [Reported]
cleanReport inventory run deployment = mapM report
  where
    report c@(CaseId name _ _) = passedWith c run deployment . journeyAssertions <$> journeyNamed inventory name

-- | The receipts of the case, rendered as the supervisor prints them.
receiptLines :: CaseId -> [Receipt] -> [String]
receiptLines target receipts = [renderReceipt receipt | receipt <- receipts, receiptCase receipt == target]

completeJourneysClose :: TestTree
completeJourneysClose =
    testCase "a complete set of journeys against the real service closes into one receipt per case" $ do
        mapM_ agentIsClassified [Chromium, Firefox, WebKit, RequestClient]
        discovery <- noLaneListing
        withService (closesDrivenJourneys discovery)

-- | Drive every case of the no-lane roster against the live service, then close the run.
closesDrivenJourneys :: Discovery -> Service -> Assertion
closesDrivenJourneys discovery service = withCurrentDirectory (serviceDirectory service) $ do
    plan <- either (assertFailure . show) pure (admitPlan (Identity run deploymentLabel) inventory demoServedRoutes discovery)
    let cases = Set.toAscList (planCases plan)
    counts <- mapM (driveCase service run inventory) cases
    hits <- awaitJournal service (sum counts)
    marker <- ByteString.readFile (markerOf service)
    reported <- cleanReport inventory run deploymentLabel cases
    let witness = Witness hits (storedWitness markerToken marker hits)
    receipts <- either (assertFailure . renderRefusals) pure (closeRun plan (Report 0 reported) witness)
    length receipts @?= 24
    receiptLines lifecycleCase receipts @?= [expectedLine "marker-lifecycle default request"]
    receiptLines overviewCase receipts @?= [expectedLine "overview-content hello-world chromium"]
  where
    run = "run-of-the-journeys"
    inventory = rowInventory NoDaemonLane "hello-world" (serviceAuthority service)
    expectedLine label = concat ["receipt ", label, " run=", T.unpack run, " deployment=", T.unpack deploymentLabel, " hits=3"]
    overviewCase = CaseId "overview-content" "hello-world" Chromium

-- ---------------------------------------------------------------------------
-- An exit of zero closes nothing

-- | The one authority every synthetic hit names.
refusalAuthority :: Text
refusalAuthority = "service:30080"

refusalRun :: Text
refusalRun = "run-of-the-refusals"

refusalInventory :: Inventory
refusalInventory = rowInventory NoDaemonLane "hello-world" refusalAuthority

lifecycleCase, budgetCase :: CaseId
lifecycleCase = CaseId "marker-lifecycle" "default" RequestClient
budgetCase = CaseId "budget-content" "default" Firefox

-- | The rows of a clean run, by hand: each case's declared effects, journaled by the engine's own agent.
cleanHitsOf :: [CaseId] -> [Hit]
cleanHitsOf cases =
    [ Hit route status refusalAuthority (agentOf engine) (caseToken refusalRun c) deploymentLabel
    | c@(CaseId name _ engine) <- cases
    , journey <- inventoryJourneys refusalInventory
    , journeyName journey == name
    , Effect route status <- journeyEffects journey
    ]

agentOf :: Engine -> Text
agentOf = TextEncoding.decodeUtf8 . userAgentOf

-- | The run every refusal starts from: its plan, reports, journal and stored tokens, all clean.
data CleanRun = CleanRun
    { cleanPlan :: Plan
    , cleanReports :: [Reported]
    , cleanJournal :: [Hit]
    , cleanStored :: [Text]
    }

cleanRun :: IO CleanRun
cleanRun = do
    discovery <- noLaneListing
    plan <- either (assertFailure . show) pure (admitPlan (Identity refusalRun deploymentLabel) refusalInventory demoServedRoutes discovery)
    let cases = Set.toAscList (planCases plan)
    reports <- cleanReport refusalInventory refusalRun deploymentLabel cases
    pure (CleanRun plan reports (cleanHitsOf cases) [caseToken refusalRun lifecycleCase])

-- | Close the run with the runner's exit code, from the record the run carries.
closeAs :: Int -> CleanRun -> Either (NonEmpty Refusal) [Receipt]
closeAs code clean = closeRun (cleanPlan clean) (Report code (cleanReports clean)) (Witness (cleanJournal clean) (cleanStored clean))

-- | The reports of a clean run, with the report of one case replaced.
replacing :: CaseId -> Reported -> [Reported] -> [Reported]
replacing target new = map swap
  where
    swap reported@(Reported ref _) = if ref == Known target then new else reported

-- | A single attempt that passed and printed the given observation.
passedWith :: CaseId -> Text -> Text -> [Text] -> Reported
passedWith c run deployment assertions = Reported (Known c) [Attempt Passed (Just (Seen run deployment assertions))]

-- | The hit answered by another binary when it carries the case's token.
inAnotherDeployment :: CaseId -> Hit -> Hit
inAnotherDeployment target hit
    | hitToken hit == caseToken refusalRun target = hit{hitDeployment = "another-binary"}
    | otherwise = hit

exitZeroNeverCloses :: TestTree
exitZeroNeverCloses =
    testCase "a runner that exited zero cannot close a run the service's own record does not support" (cleanRun >>= everyRefusalIsNamed)

everyRefusalIsNamed :: CleanRun -> Assertion
everyRefusalIsNamed clean = do
    receipts <- either (assertFailure . renderRefusals) pure (closeAs 0 clean)
    length receipts @?= 24
    assertRefuses "an exit that disagrees" (ChildDisagrees 1) (closeAs 1 clean)
    assertRefuses "an observation of another run" (ForeignAttempt budgetCase) (closeAs 0 clean{cleanReports = otherRun})
    assertRefuses "a case no result arrived for" (NotCollected budgetCase) (closeAs 0 clean{cleanReports = withoutBudget})
    assertRefuses "a request to another deployment" (ForeignRoute budgetCase) (closeAs 0 clean{cleanJournal = elsewhere})
    assertRefuses "an assertion that never ran" (AssertionNotExecuted budgetCase "fits-true") (closeAs 0 clean{cleanReports = silent})
    assertRefuses "a marker nothing stored" (StoredEffectCount lifecycleCase 0) (closeAs 0 clean{cleanStored = []})
    assertRefuses "a request the journey did not declare" (UndeclaredEffect budgetCase undeclaredEffect) (closeAs 0 clean{cleanJournal = undeclaredHit : cleanJournal clean})
    assertRefuses "a case that did not pass" (DidNotPass budgetCase Failed) (closeAs 0 clean{cleanReports = failing})
  where
    reports = cleanReports clean
    otherRun = replacing budgetCase (passedWith budgetCase "another-run" deploymentLabel ["fits-true"]) reports
    withoutBudget = filter (\(Reported ref _) -> ref /= Known budgetCase) reports
    silent = replacing budgetCase (passedWith budgetCase refusalRun deploymentLabel []) reports
    failing = replacing budgetCase (Reported (Known budgetCase) [Attempt Failed Nothing]) reports
    elsewhere = map (inAnotherDeployment budgetCase) (cleanJournal clean)
    undeclaredEffect = Effect "<unmatched>" 404
    undeclaredHit = Hit "<unmatched>" 404 refusalAuthority (agentOf Firefox) (caseToken refusalRun budgetCase) deploymentLabel

-- ---------------------------------------------------------------------------
-- The supervisor's pure helpers

supervisorHelpersAreExact :: TestTree
supervisorHelpersAreExact =
    testCase "the supervisor's argument vectors, log split, digest, message check and witness are exact" $
        sequence_ [clientVectorsAreExact, logIsSplit, digestsAreRead, servedMessageIsChecked, witnessIsDerived, refusalsAreBounded]

-- | The constant head of the client vector and the environment every lane passes, for node n, message m, row r and run x.
vectorHead :: [String]
vectorHead =
    [ "run"
    , "--rm"
    , "--network"
    , "kind"
    , "--workdir"
    , "/workspace/demo/playwright"
    , "--entrypoint"
    , "playwright"
    , "-e"
    , "BASE_URL=http://n:30080"
    , "-e"
    , "EXPECTED_MESSAGE=m"
    , "-e"
    , "ROUTED_RUN=x"
    , "-e"
    , "ROUTED_ROW=r"
    ]

clientVectorsAreExact :: Assertion
clientVectorsAreExact = do
    e2eClientArgs "i" "p" ListCases (inputs daemonLane) @?= vectorHead ++ backendPair ++ ["-e", "NODE_PATH=p", "i", "test", "--list", "--reporter=json"]
    e2eClientArgs "i" "p" RunCases (inputs daemonLane) @?= vectorHead ++ backendPair ++ ["-e", "NODE_PATH=p", "i", "test", "--reporter=json"]
    e2eClientArgs "i" "p" RunCases (inputs NoDaemonLane) @?= vectorHead ++ ["-e", "NODE_PATH=p", "i", "test", "--reporter=json"]
    webLogArgs "n" @?= ["exec", "n", "kubectl", "logs", "-l", "app=hostbootstrap-demo-web", "--tail=-1"]
  where
    inputs = E2EInputs "n" "m" "r" "x"
    backendPair = ["-e", "EXPECTED_ACCELERATOR_BACKEND=linux-cpu"]

logIsSplit :: Assertion
logIsSplit = do
    splitServiceLog logText @?= (hitLine <> "\n{\"agent\":\"b\"}\n", 3)
    splitServiceLog "" @?= ("", 0)
  where
    hitLine = "{\"agent\":\"a\",\"deployment\":\"d\",\"host\":\"h\",\"route\":\"ANY /\",\"status\":200,\"token\":\"t\"}"
    logText = ByteString.intercalate "\n" ["web serve: public HTTP listener acquired; message=Hello", hitLine, "", "{\"agent\":\"b\"}", "plain { braces }", "[1,2]"]

-- | The path of the project binary in the project image, where @sha256sum@ names it.
projectBinary :: String
projectBinary = "/usr/local/bin/hostbootstrap-demo"

-- | One @sha256sum@ output line for a digest and a path.
digestLine :: Text -> String -> String
digestLine digest location = T.unpack digest ++ "  " ++ location ++ "\n"

digestsAreRead :: Assertion
digestsAreRead = do
    parseBinaryDigest (digestLine digest path) @?= Just digest
    parseBinaryDigest (digestLine (T.take 63 digest) path) @?= Nothing
    parseBinaryDigest (digestLine (T.toUpper digest) path) @?= Nothing
    parseBinaryDigest (digestLine digest "/usr/local/bin/other") @?= Nothing
    parseBinaryDigest (digestLine digest path ++ digestLine digest path) @?= Nothing
    parseBinaryDigest "" @?= Nothing
  where
    digest = T.replicate 32 "ab"
    path = projectBinary

servedMessageIsChecked :: Assertion
servedMessageIsChecked = do
    checkServedMessage "Hello, world!" view @?= Right ()
    checkServedMessage "Hello, Universe!" view @?= Left (StaleVariant "Hello, Universe!" (Just "Hello, world!"))
    checkServedMessage "Hello, world!" "not json" @?= Left (StaleVariant "Hello, world!" Nothing)
  where
    view = "{\"message\":\"Hello, world!\",\"cpu\":6,\"memory\":10,\"storage\":80,\"podReplicas\":2,\"podCpuLimit\":1,\"podMemoryLimit\":2,\"fits\":true}"

witnessIsDerived :: Assertion
witnessIsDerived = do
    storedWitness "marker" "marker" hits @?= ["t1", "t4"]
    storedWitness "marker" "other" hits @?= []
    storedWitness "marker" "" hits @?= []
  where
    write token status = Hit "POST /api/durable/marker" status "h" "a" token "d"
    readHit = Hit "GET /api/durable/marker" 200 "h" "a" "t3" "d"
    hits = [write "t1" 200, write "" 200, write "t2" 500, readHit, write "t4" 200]

-- | The refusal of the numbered case of a made-up journey, to count lines by.
uncollected :: Int -> Refusal
uncollected number = NotCollected (CaseId "journey" (T.pack (show number)) Chromium)

refusalsAreBounded :: Assertion
refusalsAreBounded = do
    length rendered @?= 41
    take 1 rendered @?= [show (uncollected 1)]
    drop 40 rendered @?= ["... and 5 more"]
    lines (renderRefusals (uncollected 1 :| [])) @?= [show (uncollected 1)]
  where
    refusals = uncollected 1 :| map uncollected [2 .. 45]
    rendered = lines (renderRefusals refusals)

-- ---------------------------------------------------------------------------
-- The supervisor, run against the real service with the cluster scripted

{- | What one supervised run varies: the digest the project image reports for its binary, the exit code
the runner ends with, and whether the marker the service stored can be read back afterwards.
-}
data Scenario = Scenario
    { scenarioDigest :: Text
    , scenarioExit :: ExitCode
    , scenarioMarkerReadable :: Bool
    }

-- | The run that closes: the image reports the binary the service names, the runner exits zero and the marker is there.
healthyScenario :: Scenario
healthyScenario = Scenario deploymentLabel ExitSuccess True

{- | What the supervisor is told for the world row on a lane with no daemon: the node whose authority the
service is journaled under, the message the service serves and the run its tokens carry.
-}
supervisedInputs :: E2EInputs
supervisedInputs = E2EInputs "127.0.0.1" "Hello, journey!" "hello-world" "run-of-the-supervisor" NoDaemonLane

-- | Everything the scripted cluster answers from: the scenario, the inputs, the recorded listing and the live service.
data Script = Script
    { scriptScenario :: Scenario
    , scriptInputs :: E2EInputs
    , scriptListing :: ByteString
    , scriptService :: Service
    }

-- | A command that exited zero and printed the text.
printed :: String -> IO (Either String (ExitCode, String, String))
printed output = pure (Right (ExitSuccess, output, ""))

-- | The bytes of a file or a stream as the text a command prints.
asText :: ByteString -> String
asText = T.unpack . TextEncoding.decodeUtf8

{- | The answer to one command of the supervisor. What would reach the service reaches the live one, and
what would reach the cluster is answered from the scenario.
-}
answerCommand :: Script -> LiftLeaf -> IO (Either String (ExitCode, String, String))
answerCommand script command = case command of
    RawCmd "cat" [path] -> catAnswer script path
    RawCmd "docker" args -> dockerAnswer script args
    _ -> unscripted (show command)

-- | The refusal of a command the script has no answer for.
unscripted :: String -> IO (Either String (ExitCode, String, String))
unscripted command = pure (Left ("no scripted answer for " ++ command))

-- | The routes file the service announced, or the marker the run stored.
catAnswer :: Script -> FilePath -> IO (Either String (ExitCode, String, String))
catAnswer script path
    | Posix.takeFileName path == "routes.txt" = printed (T.unpack (T.unlines demoServedRoutes))
    | otherwise = storedMarker (scriptScenario script) (scriptService script)

-- | The marker the run stored as @cat@ prints it, or @cat@'s failure when the scenario leaves none to read.
storedMarker :: Scenario -> Service -> IO (Either String (ExitCode, String, String))
storedMarker scenario service = do
    present <- doesFileExist (markerOf service)
    if present && scenarioMarkerReadable scenario
        then ByteString.readFile (markerOf service) >>= printed . asText
        else pure (Right (ExitFailure 1, "", "cat: no such file"))

-- | The answer to one docker command: the runner or the pods' log, and otherwise what runs in the project image.
dockerAnswer :: Script -> [String] -> IO (Either String (ExitCode, String, String))
dockerAnswer script args
    | args == e2eRunnerArgs ListCases inputs = printed (asText (scriptListing script))
    | args == e2eRunnerArgs RunCases inputs = runnerRun script
    | args == webLogArgs (e2eNode inputs) = podsLog (scriptService script)
    | otherwise = imageAnswer script args
  where
    inputs = scriptInputs script

-- | The log of the web pods: a line that is not the journal's, then every line the service journaled.
podsLog :: Service -> IO (Either String (ExitCode, String, String))
podsLog service = do
    journal <- readMVar (serviceJournal service)
    printed (asText ("web serve: public HTTP listener acquired\n" <> journal))

-- | The answer to a command run in the project image or in the node: the binary's digest, the budget probe or the marker removal.
imageAnswer :: Script -> [String] -> IO (Either String (ExitCode, String, String))
imageAnswer script args
    | "sha256sum" `elem` args = printed (digestLine (scenarioDigest (scriptScenario script)) projectBinary)
    | "curl" `elem` args = get service "/api/budget" >>= printed . asText . replyBody
    | "rm" `elem` args = removePathForcibly (markerOf service) >> printed ""
    | otherwise = unscripted ("docker " ++ unwords args)
  where
    service = scriptService script

{- | The browser run: every case of the row drives its declared effects against the live service with its
own token, and the runner reports one clean pass for each, with the exit code the scenario gives.
-}
runnerRun :: Script -> IO (Either String (ExitCode, String, String))
runnerRun script = do
    counts <- mapM (driveCase service run inventory) cases
    _ <- awaitJournal service (sum counts + budgetProbes)
    report <- cleanReportJson inventory run (scenarioDigest scenario) cases
    pure (Right (scenarioExit scenario, asText report, ""))
  where
    scenario = scriptScenario script
    inputs = scriptInputs script
    service = scriptService script
    run = e2eRun inputs
    inventory = rowInventory (e2eLane inputs) (e2eRow inputs) (serviceAuthority service)
    cases = Set.toAscList (expectedCases inventory)
    -- The one request the supervisor's budget probe journaled before the run, which no case claims.
    budgetProbes = 1

{- | The runner's JSON report of one clean pass per case. Each case prints the one observation the fixture
prints, naming the run, the deployment it saw and the assertions of its journey.
-}
cleanReportJson :: Inventory -> Text -> Text -> [CaseId] -> IO ByteString
cleanReportJson inventory run deployment cases = encoded . reportOf <$> mapM specOf cases
  where
    specOf c@(CaseId name _ _) = passedSpec run deployment c . journeyAssertions <$> journeyNamed inventory name

-- | The report the runner prints: no error, and the specs of one suite.
reportOf :: [Value] -> Value
reportOf specs = object ["errors" .= ([] :: [Text]), "suites" .= [object ["specs" .= specs]]]

-- | The spec of a case that passed once and printed its observation.
passedSpec :: Text -> Text -> CaseId -> [Text] -> Value
passedSpec run deployment (CaseId name variant engine) assertions =
    object ["title" .= T.concat ["journey:", name, " variant:", variant], "tests" .= [onEngine]]
  where
    onEngine = object ["projectName" .= engineProject engine, "results" .= [passedResult (observationLine run deployment assertions)]]

-- | One attempt that passed and printed the text on standard output.
passedResult :: Text -> Value
passedResult printedText = object ["status" .= ("passed" :: Text), "stdout" .= [object ["text" .= printedText]]]

-- | The line the fixture prints when a case ends: the run, the deployment the case saw and the assertions it executed.
observationLine :: Text -> Text -> [Text] -> Text
observationLine run deployment assertions = T.concat ["routed-seen ", observation, "\n"]
  where
    observation = TextEncoding.decodeUtf8 (encoded (object ["run" .= run, "deployment" .= deployment, "assertions" .= assertions]))

-- | A JSON value as the bytes a runner prints.
encoded :: Value -> ByteString
encoded = LazyByteString.toStrict . Aeson.encode

{- | Run the supervisor's closure against a fresh service with every command answered from the script, and
list the commands it issued, in order.
-}
supervise :: Scenario -> E2EInputs -> IO (Either String [Receipt], [LiftLeaf])
supervise scenario inputs = do
    listing <- recordedBytes "list-hello-world-nolane.json"
    withService (supervisedBy scenario inputs listing)

supervisedBy :: Scenario -> E2EInputs -> ByteString -> Service -> IO (Either String [Receipt], [LiftLeaf])
supervisedBy scenario inputs listing service = withCurrentDirectory (serviceDirectory service) $ do
    issued <- newIORef []
    let advertised = service{serviceAuthority = T.pack (e2eNode inputs ++ ":30080")}
        answer command = modifyIORef' issued (command :) >> answerCommand (Script scenario inputs listing advertised) command
    closed <- runExceptT (closeE2E answer inputs "/durable" "/node")
    (,) closed . reverse <$> readIORef issued

{- | Run the supervisor and expect it to refuse with text that names the refusal, and its verdict to fail the
case with that text. The commands it issued are returned.
-}
refusedNaming :: (Show refusal) => Scenario -> E2EInputs -> refusal -> IO [LiftLeaf]
refusedNaming scenario inputs expected = do
    (closed, issued) <- supervise scenario inputs
    case closed of
        Left text -> do
            assertBool (concat ["the refusal does not name ", show expected, ": ", text]) (show expected `isInfixOf` text)
            e2eVerdict closed @?= AssertionFail text
        Right receipts -> assertFailure (concat ["the run closed ", show (length receipts), " receipts instead of refusing ", show expected])
    pure issued

-- | A complete run issues eight commands: the digest, the budget, the marker removal, the routes, the listing, the run, the log and the marker.
completeRunCommands :: Int
completeRunCommands = 8

e2eSupervisor :: TestTree
e2eSupervisor =
    testGroup
        "E2ESupervisor"
        [ testCase "a healthy run closes into one receipt per case and its verdict is a pass" healthyRunCloses
        , testCase "a runner that exits non-zero over a clean report is refused by name" exitDisagreementIsRefused
        , testCase "a run whose stored marker cannot be read back is refused by name" unreadMarkerIsRefused
        , testCase "a service that answers another variant's message is refused before the runner starts" staleVariantIsRefusedFirst
        , testCase "a service whose journal names another binary than the image's is refused by name" foreignBinaryIsRefused
        , testCase "a step that fails or cannot run names its label and a refusal is never a pass" failingStepsAreNamed
        ]

healthyRunCloses :: Assertion
healthyRunCloses = do
    (closed, issued) <- supervise healthyScenario supervisedInputs
    fmap length closed @?= Right 24
    fmap (receiptLines lifecycleCase) closed @?= Right [lifecycleReceipt]
    e2eVerdict closed @?= AssertionPass
    length issued @?= completeRunCommands
  where
    lifecycleReceipt = concat ["receipt marker-lifecycle default request run=", T.unpack (e2eRun supervisedInputs), " deployment=", T.unpack deploymentLabel, " hits=3"]

exitDisagreementIsRefused :: Assertion
exitDisagreementIsRefused = void (refusedNaming (healthyScenario{scenarioExit = ExitFailure 1}) supervisedInputs (ChildDisagrees 1))

unreadMarkerIsRefused :: Assertion
unreadMarkerIsRefused = void (refusedNaming (healthyScenario{scenarioMarkerReadable = False}) supervisedInputs (StoredEffectCount lifecycleCase 0))

foreignBinaryIsRefused :: Assertion
foreignBinaryIsRefused = void (refusedNaming (healthyScenario{scenarioDigest = T.replicate 32 "cd"}) supervisedInputs (ForeignRoute budgetCase))

staleVariantIsRefusedFirst :: Assertion
staleVariantIsRefusedFirst = do
    issued <- refusedNaming healthyScenario stale (StaleVariant "Hello, Universe!" (Just "Hello, journey!"))
    -- Only the digest and the budget probe ran: no listing was admitted and no browser started.
    length issued @?= 2
  where
    stale = supervisedInputs{e2eMessage = "Hello, Universe!"}

failingStepsAreNamed :: Assertion
failingStepsAreNamed = do
    closing denied >>= (@?= Left "the project binary digest failed (exit 125):\ndenied")
    closing unreachable >>= (@?= Left "the project binary digest: no docker")
    e2eVerdict (Left "refused") @?= AssertionFail "refused"
    e2eVerdict (Right []) @?= AssertionPass
  where
    denied = pure (Right (ExitFailure 125, "", "denied"))
    unreachable = pure (Left "no docker")
    closing answer = fmap (const ()) <$> runExceptT (closeE2E (const answer) supervisedInputs "/durable" "/node")

-- ---------------------------------------------------------------------------
-- The shape of the supervisor and of the browser project

e2eClosesOnlyThroughTheContract :: TestTree
e2eClosesOnlyThroughTheContract =
    testCase "the e2e assertion closes only through the routed contract and never maps an exit to a pass" $ do
        root <- requireConsumerRoot
        source <- readUtf8 (consumerPath root ["src", "HostBootstrapDemo", "Commands.hs"])
        -- Each name occurs in the import and once more in the one call the case makes.
        countHaskellIdentifier "closeRun" source @?= 2
        countHaskellIdentifier "admitPlan" source @?= 2
        countHaskellTokenSequence exitMappedToPass source @?= 0
        -- The assertion hands the closure the real lift (the interpreter, but for a plain file read in the outer host's frame), and the verdict is the closure's own.
        countHaskellTokenSequence closesThroughTheLift source @?= 1
        countHaskellTokenSequence verdictFromClosure source @?= 1

-- | The spelling the old supervisor used to turn a zero exit into a pass.
exitMappedToPass :: [String]
exitMappedToPass = ["Right", "(", "ExitSuccess", ",", "_", ",", "_", ")", "->", "AssertionPass"]

-- | The one call that gives the closure the real lift, and the one line that turns its outcome into the verdict.
closesThroughTheLift, verdictFromClosure :: [String]
closesThroughTheLift = ["closeE2E", "(", "liftAssertionLeaf", "cfg", "frame", ")", "inputs", "durableRoot", "inNodePath"]
verdictFromClosure = ["pure", "(", "e2eVerdict", "closed", ")"]

serviceWitnessIsWired :: TestTree
serviceWitnessIsWired =
    testCase "the service names the digest of its own binary, announces its routes before it is ready and journals before it answers" $ do
        root <- requireConsumerRoot
        commands <- readUtf8 (consumerPath root ["src", "HostBootstrapDemo", "Commands.hs"])
        server <- readUtf8 (consumerPath root ["src", "HostBootstrapDemo", "Web", "Server.hs"])
        countHaskellTokenSequence namesItsBinary commands @?= 1
        countHaskellTokenSequence measuresItsBinary commands @?= 1
        countHaskellTokenSequence announcesRoutesFirst commands @?= 1
        countHaskellTokenSequence journalsBeforeAnswering server @?= 1

-- | The deployment the public listener serves under is measured from the running binary, never written down.
namesItsBinary :: [String]
namesItsBinary = ["label", "<-", "deploymentLabel", "serveWebWithConfig", "label"]

-- | The label is the digest of the executable that runs.
measuresItsBinary :: [String]
measuresItsBinary = ["deploymentLabel", "=", "getExecutablePath", ">>=", "measureBinaryDigest"]

-- | The routes file is written, from the served routes, before the file that reports the service ready.
announcesRoutesFirst :: [String]
announcesRoutesFirst =
    ["writeDurable", "(", "durable", "[", "\"routes.txt\"", "]", ")", "servedRoutesFile", ">>", "writeDurable", "(", "durable", "[", "\"ready\"", "]", ")"]

-- | The journal line is flushed, and only then is the response sent.
journalsBeforeAnswering :: [String]
journalsBeforeAnswering = ["hFlush", "journal", "respond", "("]

-- | The journeys a spec registers, each with the assertions it names in order.
registeredJourneys :: Text -> [(Text, [Text])]
registeredJourneys specText = map named (drop 1 (T.splitOn "routedTest(\"" specText))
  where
    named chunk = (quoted chunk, map quoted (drop 1 (T.splitOn "routed.passed(\"" chunk)))
    quoted = T.takeWhile (/= '"')

-- | The journeys of a kind the roster declares on either lane, each with its assertions.
declaredJourneys :: Kind -> [(Text, [Text])]
declaredJourneys kind = nub [(journeyName journey, journeyAssertions journey) | journey <- onEitherLane, journeyKind journey == kind]
  where
    onEitherLane = concatMap (inventoryJourneys . inventoryOf) [daemonLane, NoDaemonLane]
    inventoryOf lane = rowInventory lane "hello-world" "n:30080"

-- | Spellings that would let a case pass without running, retry or hide a failure, or stub the service.
forbiddenInSpecs :: [Text]
forbiddenInSpecs = ["route(", "fulfill(", ".only(", ".skip(", "fixme(", "fail(", "slow(", "waitForTimeout", "test.use"]

-- | The lines the runner's configuration must keep whole, so a retry or a parallel run cannot hide a failure.
runnerLines :: [Text]
runnerLines = ["  forbidOnly: true,", "  retries: 0,", "  workers: 1,", "  fullyParallel: false,", "  reporter: [[\"json\"]],"]

readSpec :: FilePath -> IO Text
readSpec path = T.pack <$> readUtf8 path

specIsPlain :: Text -> Assertion
specIsPlain spec = mapM_ absent forbiddenInSpecs
  where
    absent token = assertBool ("a spec contains " ++ T.unpack token) (not (token `T.isInfixOf` spec))

runnerHoldsLine :: Text -> Text -> Assertion
runnerHoldsLine config line = assertBool ("the runner config lost the line " ++ show line) (line `elem` T.lines config)

-- | The listings the runner recorded, one per row and lane.
listingFiles :: [FilePath]
listingFiles = ["list-hello-world-daemon.json", "list-hello-universe-daemon.json", "list-hello-world-nolane.json"]

-- | What a recorded listing says of the runner that produced it.
data ListedRunner = ListedRunner
    { listedVersion :: Text
    , listedWorkers :: Int
    , listedFullyParallel :: Bool
    , listedProjects :: [(Text, Int, [Text])]
    -- ^ each project's name, its retries and the spec files it matched
    }

instance FromJSON ListedRunner where
    parseJSON = withObject "listing" (\listing -> listing .: "config" >>= listedRunner)

listedRunner :: Object -> Parser ListedRunner
listedRunner config = ListedRunner <$> config .: "version" <*> config .: "workers" <*> config .: "fullyParallel" <*> (config .: "projects" >>= mapM listedProject)

listedProject :: Value -> Parser (Text, Int, [Text])
listedProject = withObject "project" (\declared -> (,,) <$> declared .: "name" <*> declared .: "retries" <*> declared .: "testMatch")

-- | The files the listings were captured from, with the digest each had then, and the Playwright that listed them.
data Capture = Capture
    { capturedVersion :: Text
    , capturedInputs :: Map Text Text
    }

instance FromJSON Capture where
    parseJSON = withObject "capture" (\capture -> Capture <$> capture .: "playwright" <*> capture .: "inputs")

-- | A recorded JSON file, decoded, or a failure that names it.
recordedJson :: (FromJSON a) => FilePath -> IO a
recordedJson name = do
    bytes <- recordedBytes name
    maybe (assertFailure (name ++ " does not decode")) pure (Aeson.decodeStrict bytes)

-- | A recorded listing says what the configuration says: one worker, no parallelism, no retries and each project over its spec file.
listingAgreesWithRunner :: Text -> FilePath -> Assertion
listingAgreesWithRunner config name = do
    listed <- recordedJson name
    (listedWorkers listed, listedFullyParallel listed) @?= (1, False)
    [(project, retries) | (project, retries, _) <- listedProjects listed] @?= [("chromium", 0), ("firefox", 0), ("webkit", 0), ("request", 0)]
    mapM_ (configDeclares config) (listedProjects listed)

-- | A line of the configuration declares the project over the spec files the listing says it matched.
configDeclares :: Text -> (Text, Int, [Text]) -> Assertion
configDeclares config (project, _, files) = assertBool failure (any (declaration `T.isPrefixOf`) (map T.strip (T.lines config)))
  where
    declaration = T.concat ["{ name: \"", project, "\", testMatch: \"", T.concat files, "\""]
    failure = concat ["the runner config does not declare the project ", T.unpack project, " over ", show files]

-- | The files the listings were listed from, as the path segments below the browser project.
capturedFiles :: [[FilePath]]
capturedFiles = [["playwright.config.ts"], ["routed.ts"], ["tests", "browser.spec.ts"], ["tests", "request.spec.ts"]]

{- | The files of the tree are the files the listings were captured from, byte for byte, and the capture
names the Playwright version the listings carry. A spec or a configuration edit fails here until the
listings are recorded again.
-}
listingsComeFromTheseFiles :: FilePath -> Assertion
listingsComeFromTheseFiles project = do
    capture <- recordedJson "capture.json"
    versions <- mapM (fmap listedVersion . recordedJson) listingFiles
    versions @?= replicate (length listingFiles) (capturedVersion capture)
    current <- mapM digestOf capturedFiles
    assertEqual "the listings must be re-captured" (capturedInputs capture) (Map.fromList current)
  where
    digestOf segments = (,) (T.pack (intercalate "/" segments)) . sha256Text <$> ByteString.readFile (joinPath (project : segments))

sha256Text :: ByteString -> Text
sha256Text bytes = T.pack (show (hash bytes :: Digest SHA256))

-- | The fixture is the core's own, copied unchanged into the browser project.
fixtureIsCopied :: FilePath -> Assertion
fixtureIsCopied project = do
    outer <- requireOuterCheckout
    ours <- ByteString.readFile (project </> "routed.ts")
    fixture <- ByteString.readFile (outerPath outer ["quality", "routed-service", "playwright", "routed.ts"])
    assertBool "routed.ts is not the fixture's byte for byte" (ours == fixture)

specsNameTheRoster :: TestTree
specsNameTheRoster =
    testCase "the browser project registers exactly the rostered journeys and assertions and pins the runner" $ do
        root <- requireConsumerRoot
        let project = consumerPath root ["playwright"]
        browser <- readSpec (project </> "tests" </> "browser.spec.ts")
        requests <- readSpec (project </> "tests" </> "request.spec.ts")
        config <- readSpec (project </> "playwright.config.ts")
        sort (registeredJourneys browser) @?= sort (declaredJourneys Browsed)
        sort (registeredJourneys requests) @?= sort (declaredJourneys Requested)
        mapM_ specIsPlain [browser, requests]
        mapM_ (runnerHoldsLine config) runnerLines
        mapM_ (listingAgreesWithRunner config) listingFiles
        listDirectory (project </> "tests") >>= (@?= ["browser.spec.ts", "request.spec.ts"]) . sort
        fixtureIsCopied project
        listingsComeFromTheseFiles project

-- ---------------------------------------------------------------------------
-- The catalog of the reviewed mutants

-- | The columns of the catalog, in order.
catalogHeader :: [Text]
catalogHeader = ["id", "file", "preimage", "replacement", "case", "designated"]

-- | The catalog's header row and its mutant rows, split on tabs.
catalogRows :: ConsumerRoot -> IO ([Text], [[Text]])
catalogRows root = do
    catalog <- readSpec (consumerPath root ["test", "mutations", "mutations.tsv"])
    case map (T.splitOn "\t") (filter (not . T.null) (T.lines catalog)) of
        first : rest -> pure (first, rest)
        [] -> assertFailure "the mutation catalog is empty"

-- | A mutant is applicable when its preimage occurs once in its file and this suite holds the case and assertion it names.
mutantIsApplicable :: ConsumerRoot -> Text -> [Text] -> Assertion
mutantIsApplicable root suite row = case row of
    [identifier, file, preimage, replacement, suiteCase, designated] -> do
        source <- readSpec (consumerPath root (map T.unpack (T.splitOn "/" file)))
        assertEqual (T.unpack identifier ++ " preimage occurrences") 1 (T.count preimage source)
        assertBool (T.unpack identifier ++ " replaces the preimage with itself") (preimage /= replacement)
        suiteHolds identifier ("\"" <> suiteCase <> "\"") suite
        suiteHolds identifier ("assertEqual \"" <> designated <> "\"") suite
    _ -> assertFailure ("a catalog row without six columns: " ++ show row)

suiteHolds :: Text -> Text -> Text -> Assertion
suiteHolds identifier needle suite = assertBool failure (needle `T.isInfixOf` suite)
  where
    failure = concat [T.unpack identifier, " names ", show needle, ", which this suite does not hold"]

mutationCatalogIsApplicable :: TestTree
mutationCatalogIsApplicable =
    testCase "each reviewed mutant has a unique preimage and names a case and an assertion this suite holds" $ do
        root <- requireConsumerRoot
        (header, rows) <- catalogRows root
        suite <- readSpec (consumerPath root ["test", "JourneySpec.hs"])
        header @?= catalogHeader
        map (take 1) rows @?= [["route-budget-renamed"], ["budget-cpu-lowered"]]
        mapM_ (mutantIsApplicable root suite) rows
