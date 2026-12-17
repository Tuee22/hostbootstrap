{-# LANGUAGE OverloadedStrings #-}

{- | The routed service coverage contract: admission before any case starts, closure after the run.

The @admission@ and @closure@ groups ask the contract about values written in this module and
compare its answers with literals, so no expectation is computed by the code under test.  Each
refusal case sits beside the twin that is admitted or closed.

The @wire@ group decodes the recorded outputs under @test/golden/routed-service@ and the
service-owned inventory beside the fixture, then asks the same questions of them.  The report is
the stock runner's own output and the journal, the stored notes and the route list are the fixture
service's own files, recorded from the deployed topology with the real browsers, so the literals
that pin the recorded run (its hit counts and its identity) are that recording's own.  The
@fixture@ group reads the fixture's own files and refuses the
constructs that would let a case pass without the service.
-}
module RoutedServiceSpec (tests) where

import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import Data.List (group, sort)
import Data.List.NonEmpty (NonEmpty)
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as Encoding
import HostBootstrap.DocValidator (findRepoRoot)
import HostBootstrap.Service.Routed
import HostBootstrap.Service.Routed.Wire
import RoutedServiceContractSpec
import System.Directory (getCurrentDirectory, listDirectory)
import System.FilePath (takeExtension, (</>))
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertFailure, testCase, (@?=))

tests :: TestTree
tests =
    testGroup
        "RoutedServiceSpec"
        [ testGroup "admission" admissionCases
        , testGroup "closure" closureCases
        , testGroup "wire" wireCases
        , testGroup "fixture" fixtureCases
        ]

admissionCases :: [TestTree]
admissionCases =
    [ uncoveredRouteRefused
    , testCase "a journey naming an unregistered surface refuses" $ do
        refused (admit sampleInventory{inventoryJourneys = [sampleBrowse{journeySurfaces = ["home-page", "archive-page", "ghost-page"]}, sampleProbe]})
            @?= Left [UnknownSurface "browse" "ghost-page"]
        admitted (admit sampleInventory) @?= Right sampleCaseIds
    , testCase "a covered surface needs a journey of its kind" $ do
        refused (admit sampleInventory{inventoryJourneys = [sampleBrowse{journeySurfaces = ["archive-page"]}, sampleProbe{journeySurfaces = ["home-page", "status-api"]}]})
            @?= Left [SurfaceWithoutKind "home-page" Browsed]
        admitted (admit sampleInventory) @?= Right sampleCaseIds
    , testCase "a covered surface needs a journey of its kind that requests its route" $ do
        let unexercised inventory = [name | Left refusals <- [refused (admit inventory)], SurfaceNotExercised name <- refusals]
            elsewhere = sampleBrowse{journeyName = "elsewhere", journeySurfaces = ["home-page"], journeyEffects = [Effect "GET /archive" 200]}
        refused (admit sampleInventory{inventoryJourneys = [sampleBrowse{journeyEffects = [Effect "GET /" 200]}, sampleProbe]})
            @?= Left [SurfaceNotExercised "archive-page"]
        refused (admit sampleInventory{inventoryJourneys = [sampleBrowse{journeyEffects = [Effect "GET /archive" 200]}, sampleProbe{journeySurfaces = ["home-page", "status-api"], journeyEffects = [Effect "GET /" 200, Effect "POST /status" 201]}]})
            @?= Left [SurfaceNotExercised "home-page"]
        unexercised sampleInventory{inventoryJourneys = [sampleBrowse{journeyEffects = [Effect "GET /" 200]}, elsewhere, sampleProbe]} @?= ["archive-page"]
        unexercised sampleInventory{inventoryJourneys = [sampleBrowse, elsewhere, sampleProbe]} @?= []
        admitted (admit sampleInventory) @?= Right sampleCaseIds
    , testCase "duplicate names and empty journeys are all reported together" $ do
        refused (admit duplicated) @?= Left [DuplicateName "home-page", DuplicateName "probe", EmptyJourney "idle"]
        admitted (admit sampleInventory) @?= Right sampleCaseIds
    , testCase "a journey missing any one of its parts is empty" $ do
        let flagged change = either (elem (EmptyJourney "browse")) (const False) (refused (admit sampleInventory{inventoryJourneys = [change sampleBrowse, sampleProbe]}))
        map flagged [\j -> j{journeyActor = " "}, \j -> j{journeySurfaces = []}, \j -> j{journeyVariants = []}, \j -> j{journeyAssertions = []}, \j -> j{journeyEffects = []}] @?= replicate 5 True
        flagged id @?= False
    , testCase "an empty inventory admits with no cases" $ do
        admitted (admitPlan sampleIdentity none [] (Discovery True [] [])) @?= Right []
        refused (admitPlan sampleIdentity none ["GET /"] (Discovery True [] [])) @?= Left [UndeclaredRoute "GET /"]
    , testCase "zero collection refuses alone" $ do
        refused (discover (Discovery False projects [])) @?= Left [ZeroCollection]
        admitted (admit sampleInventory) @?= Right sampleCaseIds
    , testCase "a forbid-only echo of false refuses" $ do
        refused (discover (Discovery False projects listed)) @?= Left [ForbidOnlyOff]
        admitted (admit sampleInventory) @?= Right sampleCaseIds
    , testCase "a required engine with no project refuses" $ do
        refused (discover (Discovery True ["chromium", "firefox", "request"] (take 2 listed ++ drop 3 listed)))
            @?= Left [MissingEngineProject WebKit, MissingCase (CaseId "browse" "v" WebKit)]
        admitted (admit sampleInventory) @?= Right sampleCaseIds
    , testCase "a listed case the runner does not expect to pass refuses" $ do
        refused (discover (Discovery True projects (take 1 listed ++ [Listed (Known (CaseId "browse" "v" Firefox)) False] ++ drop 2 listed)))
            @?= Left [ModifiedCase (CaseId "browse" "v" Firefox)]
        admitted (admit sampleInventory) @?= Right sampleCaseIds
    , testCase "missing, unexpected, duplicate and unidentified cases refuse although the counts are equal" $ do
        refused
            ( discover
                ( Discovery
                    True
                    projects
                    [ Listed (Known (CaseId "browse" "v" Chromium)) True
                    , Listed (Known (CaseId "browse" "v" Chromium)) True
                    , Listed (Known (CaseId "browse" "w" WebKit)) True
                    , Listed (Unknown "probe" "request") True
                    ]
                )
            )
            @?= Left
                [ UnidentifiedCase "probe" "request"
                , DuplicateCase (CaseId "browse" "v" Chromium)
                , UnexpectedCase (CaseId "browse" "w" WebKit)
                , MissingCase (CaseId "browse" "v" Firefox)
                , MissingCase (CaseId "browse" "v" WebKit)
                , MissingCase (CaseId "probe" "v" RequestClient)
                ]
        admitted (admit sampleInventory) @?= Right sampleCaseIds
    , testCase "a served route no surface declares refuses" $ do
        refused (admitPlan sampleIdentity sampleInventory (sampleServed ++ ["GET /admin"]) sampleDiscovery) @?= Left [UndeclaredRoute "GET /admin"]
        admitted (admit sampleInventory) @?= Right sampleCaseIds
    , testCase "a surface whose route is not served refuses" $ do
        refused (admitPlan sampleIdentity sampleInventory ["GET /", "POST /status"] sampleDiscovery) @?= Left [UnservedSurface "archive-page"]
        admitted (admit sampleInventory) @?= Right sampleCaseIds
    , testCase "engines, projects and tokens follow the journey kind and the run" $ do
        map engineProject [minBound ..] @?= ["chromium", "firefox", "webkit", "request"]
        map projectEngine ["firefox", "request", "safari"] @?= [Just Firefox, Just RequestClient, Nothing]
        (enginesOf Browsed, enginesOf Requested) @?= ([Chromium, Firefox, WebKit], [RequestClient])
        caseToken "r1" (CaseId "browse" "v" Firefox) @?= "r1.firefox.browse.v"
    ]
  where
    admit inventory = admitPlan sampleIdentity inventory sampleServed sampleDiscovery
    discover = admitPlan sampleIdentity sampleInventory sampleServed
    none = Inventory "none" "none:0" [] []
    projects = ["chromium", "firefox", "webkit", "request"]
    listed = case sampleDiscovery of
        Discovery _ _ entries -> entries
    duplicated =
        sampleInventory
            { inventorySurfaces = inventorySurfaces sampleInventory ++ [Surface "home-page" "GET /" Browsed]
            , inventoryJourneys = [sampleBrowse, sampleProbe, sampleProbe, sampleBrowse{journeyName = "idle", journeyActor = "", journeySurfaces = [], journeyVariants = [], journeyAssertions = [], journeyEffects = []}]
            }

closureCases :: [TestTree]
closureCases =
    [ droppedEngineResultRefused
    , testCase "a receipt carries its case token, its journal rows and the identity it closed under" $
        case admitPlan sampleIdentity sampleInventory sampleServed sampleDiscovery >>= \plan -> closeRun plan (Report 0 sampleReported) (Witness sampleHits sampleStored) of
            Left refusals -> assertFailure (show refusals)
            Right receipts ->
                [(receiptCase r, receiptToken r, length (receiptHits r), receiptStored r, receiptIdentity r, receiptService r, receiptAuthority r) | r <- receipts]
                    @?= [ (CaseId "browse" "v" Chromium, "r1.chromium.browse.v", 2, False, Identity "r1" "d1", "sample", "sample:8080")
                        , (CaseId "browse" "v" Firefox, "r1.firefox.browse.v", 2, False, Identity "r1" "d1", "sample", "sample:8080")
                        , (CaseId "browse" "v" WebKit, "r1.webkit.browse.v", 2, False, Identity "r1" "d1", "sample", "sample:8080")
                        , (CaseId "probe" "v" RequestClient, "r1.request.probe.v", 1, True, Identity "r1" "d1", "sample", "sample:8080")
                        ]
    , testCase "a non-zero exit code refuses a run whose every case passed" $ do
        close 1 sampleReported sampleWitness @?= Left [ChildDisagrees 1]
        close (-9) sampleReported sampleWitness @?= Left [ChildDisagrees (-9)]
        close 0 sampleReported sampleWitness @?= Right sampleCaseIds
    , testCase "a case collected with no attempt never started" $ do
        close 0 (attempts chromium []) sampleWitness @?= Left [NeverStarted chromium]
        close 0 sampleReported sampleWitness @?= Right sampleCaseIds
    , testCase "a duplicate, an unexpected and an unidentified report each refuse" $ do
        close 0 (sampleReported ++ [Reported (Known chromium) [Attempt Passed Nothing]]) sampleWitness @?= Left [DuplicateCase chromium]
        close 0 (sampleReported ++ [Reported (Known (CaseId "browse" "w" Chromium)) []]) sampleWitness @?= Left [UnexpectedCase (CaseId "browse" "w" Chromium)]
        close 0 (sampleReported ++ [Reported (Unknown "stray" "chromium") []]) sampleWitness @?= Left [UnidentifiedCase "stray" "chromium"]
        close 0 sampleReported sampleWitness @?= Right sampleCaseIds
    , testCase "a retried pass is diagnostic and refuses" $ do
        close 0 (attempts chromium [Attempt Failed Nothing, Attempt Passed (Just seen)]) sampleWitness @?= Left [RetriedPass chromium]
        close 0 (attempts chromium [Attempt Passed (Just seen)]) sampleWitness @?= Right sampleCaseIds
    , testCase "a case whose last attempt did not pass refuses with its status" $ do
        close 0 (attempts chromium [Attempt TimedOut Nothing]) sampleWitness @?= Left [DidNotPass chromium TimedOut]
        close 0 (attempts chromium [Attempt Skipped Nothing]) sampleWitness @?= Left [DidNotPass chromium Skipped]
        close 0 (attempts chromium [Attempt Passed (Just seen)]) sampleWitness @?= Right sampleCaseIds
    , testCase "a pass with no terminal observation refuses" $ do
        close 0 (attempts chromium [Attempt Passed Nothing]) sampleWitness @?= Left [NoObservation chromium]
        close 0 (attempts chromium [Attempt Passed (Just seen)]) sampleWitness @?= Right sampleCaseIds
    , testCase "an observation from another run or deployment refuses" $ do
        close 0 (attempts chromium [Attempt Passed (Just seen{seenRun = "r0"})]) sampleWitness @?= Left [ForeignAttempt chromium]
        close 0 (attempts chromium [Attempt Passed (Just seen{seenDeployment = "d0"})]) sampleWitness @?= Left [ForeignAttempt chromium]
        close 0 (attempts chromium [Attempt Passed (Just seen)]) sampleWitness @?= Right sampleCaseIds
    , testCase "a required assertion the case did not execute refuses" $ do
        close 0 (attempts chromium [Attempt Passed (Just seen{seenAssertions = []})]) sampleWitness @?= Left [AssertionNotExecuted chromium "seen"]
        close 0 (attempts chromium [Attempt Passed (Just seen)]) sampleWitness @?= Right sampleCaseIds
    , testCase "a pass whose token the service never journaled refuses" $ do
        close 0 sampleReported (Witness [hit | hit <- sampleHits, hitToken hit /= "r1.chromium.browse.v"] sampleStored)
            @?= Left [EffectNotObserved chromium (Effect "GET /" 200), EffectNotObserved chromium (Effect "GET /archive" 200)]
        close 0 sampleReported (Witness (sampleHits ++ [Hit "GET /" 200 "sample:8080" "curl/8.5" "r0.chromium.browse.v" "d0"]) sampleStored) @?= Right sampleCaseIds
    , testCase "a journaled request outside the declared effects refuses" $ do
        close 0 sampleReported (Witness (sampleHits ++ [Hit "GET /admin" 200 "sample:8080" chromiumAgent "r1.chromium.browse.v" "d1"]) sampleStored)
            @?= Left [UndeclaredEffect chromium (Effect "GET /admin" 200)]
        close 0 sampleReported (Witness (sampleHits ++ replicate 2 (Hit "GET /admin" 200 "sample:8080" chromiumAgent "r1.chromium.browse.v" "d1")) sampleStored)
            @?= Left [UndeclaredEffect chromium (Effect "GET /admin" 200)]
        close 0 sampleReported (Witness (sampleHits ++ [Hit "GET /" 200 "sample:8080" chromiumAgent "r1.chromium.browse.v" "d1"]) sampleStored) @?= Right sampleCaseIds
    , testCase "a request that reached another authority or deployment refuses" $ do
        close 0 sampleReported (retarget (\hit -> hit{hitHost = "other:8080"})) @?= Left [ForeignRoute chromium]
        close 0 sampleReported (retarget (\hit -> hit{hitDeployment = "d2"})) @?= Left [ForeignRoute chromium]
        close 0 sampleReported (retarget id) @?= Right sampleCaseIds
    , testCase "a request whose user agent names another engine refuses" $ do
        close 0 sampleReported (retarget (\hit -> hit{hitAgent = "Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0"})) @?= Left [EngineMismatch chromium]
        close 0 sampleReported (retarget (\hit -> hit{hitAgent = "curl/8.5"})) @?= Left [EngineMismatch chromium]
        close 0 sampleReported (retarget id) @?= Right sampleCaseIds
    , testCase "stored notes must equal what the journey declares" $ do
        close 0 sampleReported (Witness sampleHits []) @?= Left [StoredEffectCount (CaseId "probe" "v" RequestClient) 0]
        close 0 sampleReported (Witness sampleHits (sampleStored ++ sampleStored)) @?= Left [StoredEffectCount (CaseId "probe" "v" RequestClient) 2]
        close 0 sampleReported (Witness sampleHits (sampleStored ++ ["r1.chromium.browse.v"])) @?= Left [StoredEffectCount chromium 1]
        close 0 sampleReported (Witness sampleHits sampleStored) @?= Right sampleCaseIds
    , testCase "every declared effect needs a journaled request of its own status, and every request must belong" $ do
        let archive hit = hitToken hit == "r1.chromium.browse.v" && hitRoute hit == "GET /archive"
            edit change = Witness [if archive hit then change hit else hit | hit <- sampleHits] sampleStored
        close 0 sampleReported (Witness [hit | hit <- sampleHits, not (archive hit)] sampleStored) @?= Left [EffectNotObserved chromium (Effect "GET /archive" 200)]
        close 0 sampleReported (edit (\hit -> hit{hitStatus = 500})) @?= Left [EffectNotObserved chromium (Effect "GET /archive" 200), UndeclaredEffect chromium (Effect "GET /archive" 500)]
        close 0 sampleReported (edit (\hit -> hit{hitHost = "other:8080"})) @?= Left [ForeignRoute chromium]
        close 0 sampleReported (edit (\hit -> hit{hitDeployment = "d2"})) @?= Left [ForeignRoute chromium]
        close 0 sampleReported (edit (\hit -> hit{hitAgent = "curl/8.5"})) @?= Left [EngineMismatch chromium]
        close 0 sampleReported (edit id) @?= Right sampleCaseIds
    , testCase "a request belongs to a case only by its whole token" $ do
        let siblings = Witness ([hit | hit <- sampleHits, hitToken hit /= "r1.chromium.browse.v"] ++ [hit{hitToken = "r1.chromium.browse.v2"} | hit <- sampleHits, hitToken hit == "r1.chromium.browse.v"]) sampleStored
        close 0 sampleReported siblings @?= Left [EffectNotObserved chromium (Effect "GET /" 200), EffectNotObserved chromium (Effect "GET /archive" 200)]
    , testCase "every required assertion must have executed, not only one of them" $ do
        let inventory = sampleInventory{inventoryJourneys = [sampleBrowse{journeyAssertions = ["seen", "saved"]}, sampleProbe]}
            reportedWith done = [Reported ref (if isBrowse ref then [Attempt Passed (Just seen{seenAssertions = done})] else found) | Reported ref found <- sampleReported]
            isBrowse ref = case ref of
                Known known -> caseJourney known == "browse"
                Unknown _ _ -> False
            closeWith done = admitPlan sampleIdentity inventory sampleServed sampleDiscovery >>= \plan -> closeRun plan (Report 0 (reportedWith done)) (Witness sampleHits sampleStored)
        closed (closeWith ["seen", "saved"]) @?= Right sampleCaseIds
        refused (closeWith ["seen"]) @?= Left [AssertionNotExecuted (CaseId "browse" "v" engine) "saved" | engine <- [Chromium, Firefox, WebKit]]
        refused (closeWith ["saved"]) @?= Left [AssertionNotExecuted (CaseId "browse" "v" engine) "seen" | engine <- [Chromium, Firefox, WebKit]]
    , testCase "an interrupted or failed last attempt refuses with its status" $ do
        close 0 (attempts chromium [Attempt Interrupted Nothing]) sampleWitness @?= Left [DidNotPass chromium Interrupted]
        close 0 (attempts chromium [Attempt Failed (Just seen)]) sampleWitness @?= Left [DidNotPass chromium Failed]
    , testCase "every refusal is returned together, the runner's findings first" $
        close 1 (without firefox (attempts chromium [Attempt Failed Nothing]) ++ [Reported (Unknown "stray" "firefox") []]) (Witness sampleHits [])
            @?= Left
                [ ChildDisagrees 1
                , UnidentifiedCase "stray" "firefox"
                , NotCollected firefox
                , DidNotPass chromium Failed
                , StoredEffectCount (CaseId "probe" "v" RequestClient) 0
                ]
    , testCase "an engine is classified from its user agent alone and in a fixed order" $
        map
            userAgentEngine
            [ "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) HeadlessChrome/139.0.7258.5 Safari/537.36"
            , "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Ubuntu Chromium/120.0.6099.109 Safari/537.36"
            , "Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0"
            , "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Safari/605.1.15"
            , "Playwright/1.60.0 (x64; ubuntu 24.04) node/20.18"
            , "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko)"
            , "curl/8.5"
            , ""
            ]
            @?= [Just Chromium, Just Chromium, Just Firefox, Just WebKit, Just RequestClient, Nothing, Nothing, Nothing]
    ]
  where
    chromium = CaseId "browse" "v" Chromium
    firefox = CaseId "browse" "v" Firefox
    seen = Seen "r1" "d1" ["seen"]
    chromiumAgent = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/139.0.7258.5 Safari/537.36"
    attempts target replacement = [if ref == Known target then Reported ref replacement else reported | reported@(Reported ref _) <- sampleReported]
    without target reports = [reported | reported@(Reported ref _) <- reports, ref /= Known target]
    retarget change = Witness [if hitToken hit == "r1.chromium.browse.v" then change hit else hit | hit <- sampleHits] sampleStored
    sampleWitness = Witness sampleHits sampleStored
    close code reported witness = closed (admitPlan sampleIdentity sampleInventory sampleServed sampleDiscovery >>= \plan -> closeRun plan (Report code reported) witness)

wireCases :: [TestTree]
wireCases =
    [ testCase "the recorded discovery decodes and admits against the service-owned inventory" $ do
        inventory <- fixtureBytes ["inventory.json"] >>= orFail . decodeInventory
        routes <- decodeRoutes <$> goldenBytes "routes.txt"
        discovery <- goldenBytes "list.json" >>= orFail . decodeDiscovery
        (inventoryService inventory, inventoryAuthority inventory, routes) @?= ("routed-fixture", "routed-service:8080", ["GET /", "POST /api/notes", "GET /api/notes/:id"])
        admitted (admitPlan recordedIdentity inventory routes discovery) @?= Right recordedCases
    , testCase "a recorded title that names no case is kept as written and refused with the cases it displaced" $ do
        inventory <- fixtureBytes ["inventory.json"] >>= orFail . decodeInventory
        routes <- decodeRoutes <$> goldenBytes "routes.txt"
        discovery <- goldenBytes "list.json" >>= orFail . decodeDiscovery . replaceFirst "journey:create-note variant:ascii" "journey:Create-Note variant:ascii"
        refused (admitPlan recordedIdentity inventory routes discovery)
            @?= Left
                [ UnidentifiedCase "journey:Create-Note variant:ascii" "chromium"
                , UnidentifiedCase "journey:Create-Note variant:ascii" "firefox"
                , UnidentifiedCase "journey:Create-Note variant:ascii" "webkit"
                , MissingCase (CaseId "create-note" "ascii" Chromium)
                , MissingCase (CaseId "create-note" "ascii" Firefox)
                , MissingCase (CaseId "create-note" "ascii" WebKit)
                ]
    , testCase "the recorded run closes with one receipt per case and exactly the engines chromium, firefox, webkit and request" $ do
        receipts <- closeRecorded id id
        closed receipts @?= Right recordedCases
        case receipts of
            Left refusals -> assertFailure (show refusals)
            Right issued -> Set.toAscList (Set.fromList (map (caseEngine . receiptCase) issued)) @?= [Chromium, Firefox, WebKit, RequestClient]
        dropped <- closeRecorded (reportWithout (\c -> caseJourney c == "refuse-closed")) id
        refused dropped @?= Left [NotCollected (CaseId "refuse-closed" "closed-neighbour" RequestClient)]
    , testCase "the recorded run without one engine's tests refuses with exactly its cases" $ do
        dropped <- closeRecorded (reportWithout (\c -> caseEngine c == Firefox)) id
        refused dropped @?= Left [NotCollected (CaseId "create-note" "ascii" Firefox), NotCollected (CaseId "create-note" "unicode" Firefox)]
        intact <- closeRecorded id id
        closed intact @?= Right recordedCases
    , testCase "the recorded run with one case's journal rows removed refuses" $ do
        mocked <- closeRecorded id (\(Witness hits stored) -> Witness [hit | hit <- hits, hitToken hit /= "cap1.webkit.create-note.unicode"] stored)
        refused mocked
            @?= Left
                [ EffectNotObserved (CaseId "create-note" "unicode" WebKit) (Effect "GET /" 200)
                , EffectNotObserved (CaseId "create-note" "unicode" WebKit) (Effect "POST /api/notes" 201)
                , EffectNotObserved (CaseId "create-note" "unicode" WebKit) (Effect "GET /api/notes/:id" 200)
                ]
    , testCase "an unknown status, a top-level error, malformed JSON or a missing field is undecodable" $ do
        run <- goldenBytes "run.json"
        list <- goldenBytes "list.json"
        journal <- goldenBytes "journal.ndjson"
        inventory <- fixtureBytes ["inventory.json"]
        fmap (const ()) (decodeReport 0 run) @?= Right ()
        decodeReport 0 (replaceFirst "\"status\": \"passed\"" "\"status\": \"exploded\"" run) @?= Left (Undecodable "$.suites[0].specs[0].tests[0].results[0].status")
        decodeReport 0 (replaceFirst "\"errors\": [],\n  \"stats\"" "\"errors\": [{\"message\": \"boom\"}],\n  \"stats\"" run) @?= Left (Undecodable "$.errors")
        decodeDiscovery (replaceFirst "\"projectName\"" "\"project\"" list) @?= Left (Undecodable "$.suites[0].specs[0].tests[0].projectName")
        decodeDiscovery (ByteString.take 40 list) @?= Left (Undecodable "$")
        decodeJournal (replaceFirst "\"route\"" "\"path\"" journal) @?= Left (Undecodable "$[0].route")
        decodeInventory (replaceFirst "\"authority\"" "\"origin\"" inventory) @?= Left (Undecodable "$.authority")
        decodeStored "{\"token\": \"t\"}\n" @?= Left (Undecodable "$[0].text")
        decodeRoutes "GET /\n\n  POST /api/notes  \n" @?= ["GET /", "POST /api/notes"]
    , testCase "the runner's own words reach the contract: skipped, forbid-only, exit code, statuses and a doubled observation" $ do
        inventory <- fixtureBytes ["inventory.json"] >>= orFail . decodeInventory
        routes <- decodeRoutes <$> goldenBytes "routes.txt"
        list <- goldenBytes "list.json"
        run <- goldenBytes "run.json"
        let viaWire bytes = either (\unreadable -> Left [unreadable]) (refused . admitPlan recordedIdentity inventory routes) (decodeDiscovery bytes)
            firstStatus bytes = case decodeReport 0 bytes of
                Right (Report _ (Reported _ [Attempt status _] : _)) -> Just status
                _ -> Nothing
            worded word = firstStatus (replaceFirst "\"status\": \"passed\"" ("\"status\": \"" <> word <> "\"") run)
        viaWire list @?= Right ()
        viaWire (replaceFirst "\"expectedStatus\": \"passed\"" "\"expectedStatus\": \"skipped\"" list) @?= Left [ModifiedCase (CaseId "create-note" "ascii" Chromium)]
        viaWire (replaceFirst "\"forbidOnly\": true" "\"forbidOnly\": false" list) @?= Left [ForbidOnlyOff]
        fmap (\(Report code _) -> code) (decodeReport 3 run) @?= Right 3
        map worded ["passed", "failed", "timedOut", "skipped", "interrupted"] @?= map Just [Passed, Failed, TimedOut, Skipped, Interrupted]
        decodeReport 0 (replaceFirst "\"text\": \"routed-seen " "\"text\": \"routed-seen {}\\nrouted-seen " run) @?= Left (Undecodable "$.suites[0].specs[0].tests[0].results[0].stdout")
    , testCase "a title is a case only as journey and variant names, and nested suites are read" $ do
        list <- goldenBytes "list.json"
        let unidentified bytes = [title | Right (Discovery _ _ entries) <- [decodeDiscovery bytes], Listed (Unknown title _) _ <- entries]
            nested = "{\"errors\":[],\"suites\":[{\"specs\":[],\"suites\":[{\"specs\":[{\"title\":\"journey:j variant:v\",\"tests\":[{\"projectName\":\"chromium\",\"results\":[{\"status\":\"passed\",\"stdout\":[]}]}]}]}]}]}"
        unidentified list @?= []
        unidentified (replaceFirst "journey:create-note variant:ascii" "journey:create-note variant:Ascii" list) @?= replicate 3 "journey:create-note variant:Ascii"
        unidentified (replaceFirst "journey:create-note variant:ascii" "journal:create-note variant:ascii" list) @?= replicate 3 "journal:create-note variant:ascii"
        decodeReport 0 nested @?= Right (Report 0 [Reported (Known (CaseId "j" "v" Chromium)) [Attempt Passed Nothing]])
    , testCase "every recorded user agent classifies to the engine of its case" $ do
        hits <- goldenBytes "journal.ndjson" >>= orFail . decodeJournal
        stored <- goldenBytes "notes.ndjson" >>= orFail . decodeStored
        length hits @?= 35
        [(pair, length same) | same@(pair : _) <- group (sort [(userAgentEngine (hitAgent hit), tokenProject (hitToken hit)) | hit <- hits])]
            @?= [ ((Just Chromium, "chromium"), 10)
                , ((Just Firefox, "firefox"), 10)
                , ((Just WebKit, "webkit"), 10)
                , ((Just RequestClient, "request"), 5)
                ]
        stored
            @?= [ "cap1.chromium.create-note.ascii"
                , "cap1.chromium.create-note.unicode"
                , "cap1.firefox.create-note.ascii"
                , "cap1.firefox.create-note.unicode"
                , "cap1.webkit.create-note.ascii"
                , "cap1.webkit.create-note.unicode"
                , "cap1.request.readback-note.default"
                ]
    ]
  where
    tokenProject token = case Text.splitOn "." token of
        _ : project : _ -> project
        _ -> ""

fixtureCases :: [TestTree]
fixtureCases =
    [ testCase "the spec files hold no interception, focus, skip, fixme, fail, slow or sleep" $ do
        browser <- fixtureText ["playwright", "tests", "browser.spec.ts"]
        request <- fixtureText ["playwright", "tests", "request.spec.ts"]
        (forbidden browser, forbidden request) @?= ([], [])
        forbidden "routedTest(\"create-note\", \"a.only(b\", body)" @?= [".only("]
        forbidden "await page.route(\"**\", (route) => route.fulfill({ status: 200 }));" @?= [".route(", ".fulfill("]
    , testCase "the config pins one worker, no retries, forbid-only and the json reporter" $ do
        config <- fixtureText ["playwright", "playwright.config.ts"]
        missingPins config @?= []
        missingPins (Text.replace "workers: 1" "workers: 4" config) @?= ["workers: 1"]
    , testCase "the tests directory holds exactly the two spec files" $ do
        root <- repoRoot
        names <- listDirectory (root </> "quality" </> "routed-service" </> "playwright" </> "tests")
        sort [name | name <- names, takeExtension name == ".ts"] @?= ["browser.spec.ts", "request.spec.ts"]
    ]
  where
    forbidden source = [construct | construct <- [".route(", ".fulfill(", ".only(", ".skip(", ".fixme(", ".fail(", ".slow(", "waitForTimeout", ".use("], construct `Text.isInfixOf` source]
    missingPins config = [pin | pin <- ["forbidOnly: true", "retries: 0", "workers: 1", "fullyParallel: false", "reporter: [[\"json\"]]"], not (pin `Text.isInfixOf` config)]

recordedIdentity :: Identity
recordedIdentity = Identity "cap1" "3a9be6a8a17f"

recordedCases :: [CaseId]
recordedCases =
    [ CaseId "create-note" "ascii" Chromium
    , CaseId "create-note" "ascii" Firefox
    , CaseId "create-note" "ascii" WebKit
    , CaseId "create-note" "unicode" Chromium
    , CaseId "create-note" "unicode" Firefox
    , CaseId "create-note" "unicode" WebKit
    , CaseId "readback-note" "default" RequestClient
    , CaseId "refuse-closed" "closed-neighbour" RequestClient
    , CaseId "refuse-invalid" "empty-note" RequestClient
    ]

-- | Close the recorded run against the plan the recorded discovery admits, after editing what was recorded.
closeRecorded :: (Report -> Report) -> (Witness -> Witness) -> IO (Either (NonEmpty Refusal) [Receipt])
closeRecorded editReport editWitness = do
    inventory <- fixtureBytes ["inventory.json"] >>= orFail . decodeInventory
    routes <- decodeRoutes <$> goldenBytes "routes.txt"
    discovery <- goldenBytes "list.json" >>= orFail . decodeDiscovery
    plan <- either (assertFailure . show) pure (admitPlan recordedIdentity inventory routes discovery)
    report <- goldenBytes "run.json" >>= orFail . decodeReport 0
    hits <- goldenBytes "journal.ndjson" >>= orFail . decodeJournal
    stored <- goldenBytes "notes.ndjson" >>= orFail . decodeStored
    pure (closeRun plan (editReport report) (editWitness (Witness hits stored)))

-- | A report without the tests of the cases the predicate selects.
reportWithout :: (CaseId -> Bool) -> Report -> Report
reportWithout selected (Report code reported) = Report code [entry | entry@(Reported ref _) <- reported, not (selects ref)]
  where
    selects (Known known) = selected known
    selects (Unknown _ _) = False

replaceFirst :: ByteString -> ByteString -> ByteString -> ByteString
replaceFirst needle replacement haystack = case ByteString.breakSubstring needle haystack of
    (before, rest) | not (ByteString.null rest) -> before <> replacement <> ByteString.drop (ByteString.length needle) rest
    _ -> haystack

orFail :: (Show e) => Either e a -> IO a
orFail = either (assertFailure . show) pure

repoRoot :: IO FilePath
repoRoot = do
    cwd <- getCurrentDirectory
    findRepoRoot cwd >>= maybe (assertFailure ("could not locate repo root from " ++ cwd)) pure

goldenBytes :: FilePath -> IO ByteString
goldenBytes name = do
    root <- repoRoot
    ByteString.readFile (root </> "core" </> "hostbootstrap-core" </> "test" </> "golden" </> "routed-service" </> name)

fixtureBytes :: [FilePath] -> IO ByteString
fixtureBytes segments = do
    root <- repoRoot
    ByteString.readFile (foldl (</>) (root </> "quality" </> "routed-service") segments)

fixtureText :: [FilePath] -> IO Text
fixtureText segments = fixtureBytes segments >>= either (assertFailure . show) pure . Encoding.decodeUtf8'
