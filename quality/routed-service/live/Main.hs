{-# LANGUAGE OverloadedStrings #-}

{- | The live lane of the routed service proof.

Asked for with @HOSTBOOTSTRAP_ROUTED_SERVICE_LIVE=1@, it deploys the fixture service from the published
base image onto a private network that publishes no port, drives the service's one public route from
client containers started from the same image, and closes each run through the coverage contract.  The
service's own request journal and stored notes are read back through a separate read-only container, so
nothing a client prints is evidence.  The main run must close nine receipts on Chromium, Firefox, WebKit
and the request client.  Two controls must be refused: a run whose Firefox results are withheld, and a
run whose browsers answer every request themselves.  Everything the run created carries its label, is
removed, and is observed absent.
-}
module Main (main) where

import Control.Concurrent (threadDelay)
import Control.Exception (onException)
import Control.Monad (forM_, unless, void, when)
import Data.Aeson (encode, object, (.=))
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Char8 as Char8
import qualified Data.ByteString.Lazy as Lazy
import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import Data.List (intercalate, sort)
import Data.List.NonEmpty (NonEmpty)
import qualified Data.List.NonEmpty as NonEmpty
import Data.Text (Text)
import qualified Data.Text as Text
import Data.Time.Clock (diffUTCTime, getCurrentTime)
import Data.Time.Clock.POSIX (getPOSIXTime)
import GHC.IO.Encoding (setLocaleEncoding, utf8)
import HostBootstrap.Quality.Digest (sha256Hex)
import HostBootstrap.Quality.Documentation (findRepoRoot)
import HostBootstrap.Service.Routed
import HostBootstrap.Service.Routed.Wire
import System.Directory (getCurrentDirectory, listDirectory)
import System.Environment (lookupEnv)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO (BufferMode (LineBuffering), hSetBuffering, stdout)
import System.IO.Temp (withSystemTempDirectory)
import System.Info (arch, os)
import System.Process (CreateProcess (std_in, std_out), StdStream (CreatePipe, NoStream), proc, waitForProcess, withCreateProcess)
import System.Timeout (timeout)
import Test.Tasty (defaultMain, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, testCaseSteps, (@?=))

-- | The variable that asks for the live lane.
variable :: String
variable = "HOSTBOOTSTRAP_ROUTED_SERVICE_LIVE"

-- | What the request variable asks of the lane.
data Lane = LaneOff | LaneOn | LaneInvalid String
    deriving (Eq, Show)

asked :: Maybe String -> Lane
asked Nothing = LaneOff
asked (Just "1") = LaneOn
asked (Just other) = LaneInvalid other

-- | The line the lane prints about its request.
describe :: Lane -> String
describe LaneOff = "routed-service-live: not requested; set " <> variable <> "=1 to run it on a Linux host with a Docker daemon"
describe LaneOn = "routed-service-live: requested"
describe (LaneInvalid other) = variable <> " must be unset or 1, got " <> show other

-- | Read the variable, say what it asks and refuse any value but 1.
lane :: IO Lane
lane = do
    chosen <- asked <$> lookupEnv variable
    case chosen of
        LaneInvalid _ -> assertFailure (describe chosen)
        _ -> putStrLn (describe chosen) >> pure chosen

main :: IO ()
main = do
    setLocaleEncoding utf8
    hSetBuffering stdout LineBuffering
    defaultMain $
        testGroup
            "routed-service-live"
            [ testCaseSteps "the deployed fixture is observed in three engines, refuses its two controls and leaves no resource" $ \step -> do
                chosen <- lane
                when (chosen == LaneOn) (prove step)
            , testCase "the live lane reads its request variable as unset, 1 or invalid" $ do
                describe (asked Nothing) @?= "routed-service-live: not requested; set HOSTBOOTSTRAP_ROUTED_SERVICE_LIVE=1 to run it on a Linux host with a Docker daemon"
                asked (Just "0") @?= LaneInvalid "0"
                asked (Just "1") @?= LaneOn
                void lane
            ]

-- | What the proof knows of its deployment: where the checkout is, what it runs from and how much of the service's record is read.
data Live = Live
    { liveRoot :: FilePath
    , liveBase :: String
    , liveRun :: String
    , liveDeployment :: String
    , liveSeen :: IORef (Int, Int)
    }

-- | The names of everything a run creates, all derived from its identifier.
label, network, volume, service, image :: String -> String
label run = "hostbootstrap.routed-run=" <> run
network run = "hbroute-" <> run
volume run = network run <> "-state"
service run = network run <> "-svc"
image run = network run <> "-image"

-- | The one name the service is reached by, as the inventory declares it.
authority :: Text
authority = "routed-service:8080"

fixtureDir :: FilePath -> FilePath
fixtureDir root = root </> "quality" </> "routed-service"

-- | The nine cases the inventory promises, spelled out here and not derived from it.
required :: [CaseId]
required =
    [CaseId "create-note" variant engine | variant <- ["ascii", "unicode"], engine <- [Chromium, Firefox, WebKit]]
        <> [CaseId "readback-note" "default" RequestClient, CaseId "refuse-closed" "closed-neighbour" RequestClient, CaseId "refuse-invalid" "empty-note" RequestClient]

-- | What a run without its Firefox projects leaves unreported.
missingFirefox :: [Refusal]
missingFirefox = [NotCollected (CaseId "create-note" variant Firefox) | variant <- ["ascii", "unicode"]]

-- | What a browser that never reached the service leaves: each declared request unobserved and no stored note.
unobserved :: [Refusal]
unobserved =
    concat
        [ [EffectNotObserved c (Effect route status) | (route, status) <- [("GET /", 200), ("POST /api/notes", 201), ("GET /api/notes/:id", 200)]] <> [StoredEffectCount c 0]
        | variant <- ["ascii", "unicode"]
        , engine <- [Chromium, Firefox, WebKit]
        , let c = CaseId "create-note" variant engine
        ]

-- | The configuration whose browser projects answer every request themselves.
mockedConfig :: [String]
mockedConfig = ["--config", "playwright.controls.config.ts"]

-- | The receipt file of every required case of a run.
receiptFiles :: String -> [FilePath]
receiptFiles run = sort [intercalate "." [run, Text.unpack (engineProject engine), Text.unpack journey, Text.unpack variant] <> ".json" | CaseId journey variant engine <- required]

{- | One docker call, bounded in seconds: its exit status and its standard output as bytes.  Standard error
stays on this process's own, so a refusal explains itself where the run is watched.
-}
docker :: Int -> [String] -> IO (ExitCode, ByteString)
docker seconds arguments = do
    finished <- timeout (seconds * 1000000) $
        withCreateProcess (proc "docker" arguments){std_in = NoStream, std_out = CreatePipe} $ \_ output _ process -> do
            bytes <- maybe (pure ByteString.empty) ByteString.hGetContents output
            status <- waitForProcess process
            pure (status, bytes)
    maybe (assertFailure ("docker timed out after " <> show seconds <> " s: " <> unwords arguments)) pure finished

-- | A docker call that must exit 0, with its standard output.
ok :: Int -> [String] -> IO ByteString
ok seconds arguments = do
    (status, bytes) <- docker seconds arguments
    unless (status == ExitSuccess) (assertFailure ("docker " <> unwords arguments <> " exited with " <> show status))
    pure bytes

-- | The same for a call whose output is one short text.
okText :: Int -> [String] -> IO String
okText seconds arguments = Char8.unpack . Char8.strip <$> ok seconds arguments

-- | Ask once a second, as many times as given, until the probe answers yes.
poll :: Int -> IO Bool -> IO Bool
poll 0 _ = pure False
poll tries probe = do
    done <- probe
    if done then pure True else threadDelay 1000000 >> poll (tries - 1) probe

decoded :: Either Refusal a -> IO a
decoded = either (assertFailure . show) pure

-- | Run one step of the proof: name it as it starts and report its wall time as it ends.
timed :: (String -> IO ()) -> String -> IO a -> IO a
timed step name action = do
    step name
    putStrLn ("step " <> name)
    started <- getCurrentTime
    result <- action
    finished <- getCurrentTime
    putStrLn ("step " <> name <> " took " <> show (diffUTCTime finished started))
    pure result

{- | Build the fixture image from the published base, start it on a private labelled network that
publishes no port, and wait for the service's own ready file.  The deployment is the container's
identity, which is the name the service reports for itself.
-}
deploy :: FilePath -> String -> IO Live
deploy root run = do
    base <- case arch of
        "x86_64" -> pure "docker.io/tuee22/hostbootstrap:basecontainer-cpu-amd64"
        "aarch64" -> pure "docker.io/tuee22/hostbootstrap:basecontainer-cpu-arm64"
        other -> assertFailure ("the live lane runs on an x86_64 or aarch64 host, not " <> other)
    (present, _) <- docker 120 ["image", "inspect", base]
    when (present /= ExitSuccess) $ do
        (pulled, _) <- docker 3600 ["pull", base]
        when (pulled /= ExitSuccess) (assertFailure ("docker pull " <> base <> " failed; if the registry refused the login, stop and ask the user to run docker login"))
    okText 120 ["image", "inspect", "--format", "{{.Id}} {{json .RepoDigests}}", base] >>= putStrLn . ("base image " <>)
    void (ok 3600 ["build", "--label", label run, "--build-arg", "BASE_IMAGE=" <> base, "-t", image run, fixtureDir root </> "service"])
    okText 120 ["image", "inspect", "--format", "{{.Id}}", image run] >>= putStrLn . ("service image " <>)
    void (ok 60 ["network", "create", "--label", label run, network run])
    void (ok 60 ["volume", "create", "--label", label run, volume run])
    void (ok 120 ["run", "-d", "--init", "--name", service run, "--network", network run, "--network-alias", "routed-service", "--label", label run, "-v", volume run <> ":/state", image run])
    ready <- poll 60 ((== ExitSuccess) . fst <$> docker 30 ["exec", service run, "test", "-f", "/state/ready"])
    unless ready $ do
        (_, logs) <- docker 60 ["logs", service run]
        assertFailure ("the service never wrote its ready file:\n" <> Char8.unpack logs)
    deployment <- take 12 <$> okText 60 ["inspect", "--format", "{{.Id}}", service run]
    okText 60 ["inspect", "--format", "{{json .HostConfig.PortBindings}}", service run] >>= (@?= "{}")
    okText 300 ["run", "--rm", "--label", label run, "--entrypoint", "playwright", base, "--version"] >>= putStrLn . ("playwright " <>)
    putStrLn ("deployment " <> deployment)
    Live root base run deployment <$> newIORef (0, 0)

{- | One Playwright invocation in a client container on the run network, with the client project mounted
read-only.
-}
client :: Live -> String -> [String] -> IO (ExitCode, ByteString)
client live run arguments =
    docker 1800 $
        ["run", "--rm", "--label", label (liveRun live), "--network", network (liveRun live)]
            <> ["-v", (fixtureDir (liveRoot live) </> "playwright") <> ":/work:ro", "--workdir", "/work"]
            <> ["-e", "NODE_PATH=/opt/build/node/global/lib/node_modules", "-e", "BASE_URL=http://" <> Text.unpack authority]
            <> ["-e", "ROUTED_RUN=" <> run, "-e", "ROUTED_DEPLOYMENT=" <> liveDeployment live]
            <> ["--entrypoint", "playwright", liveBase live, "test"]
            <> arguments

-- | One file of the service's state, read through a separate read-only container.
reader :: Live -> FilePath -> IO ByteString
reader live file = ok 120 ["run", "--rm", "--label", label (liveRun live), "-v", volume (liveRun live) <> ":/state:ro", "--entrypoint", "cat", liveBase live, "/state/" <> file]

-- | What the service journaled and stored since the previous read.
fresh :: Live -> IO Witness
fresh live = do
    hits <- reader live "journal.ndjson" >>= decoded . decodeJournal
    stored <- reader live "notes.ndjson" >>= decoded . decodeStored
    (hitsBefore, storedBefore) <- readIORef (liveSeen live)
    writeIORef (liveSeen live) (length hits, length stored)
    pure (Witness (drop hitsBefore hits) (drop storedBefore stored))

-- | The runner's own listing of the cases it would run.  No browser starts and no case runs.
discover :: Live -> [String] -> IO Discovery
discover live config = do
    (status, bytes) <- client live (liveRun live) (config <> ["--list", "--reporter=json"])
    status @?= ExitSuccess
    decoded (decodeDiscovery bytes)

{- | Admit a plan for one run, run it in a client container, read what the service recorded and close it.
The witness comes back with the verdict.
-}
closure :: Live -> Inventory -> [Text] -> Discovery -> String -> [String] -> IO (Witness, Either (NonEmpty Refusal) [Receipt])
closure live inventory routes discovery run arguments = do
    plan <- either (assertFailure . ("admission refused: " <>) . show) pure (admitPlan (Identity (Text.pack run) (Text.pack (liveDeployment live))) inventory routes discovery)
    (status, bytes) <- client live run (arguments <> ["--reporter=json"])
    unless (status == ExitSuccess) (putStrLn ("playwright exited with " <> show status <> ":\n" <> Char8.unpack bytes))
    report <- decoded (decodeReport (exitNumber status) bytes)
    witness <- fresh live
    pure (witness, closeRun plan report witness)

refusals :: Either (NonEmpty Refusal) [Receipt] -> Maybe [Refusal]
refusals = either (Just . NonEmpty.toList) (const Nothing)

exitNumber :: ExitCode -> Int
exitNumber ExitSuccess = 0
exitNumber (ExitFailure code) = code

{- | The main run.  Nine receipts close, one per required case, and every request the service journaled
belongs to one of them and reached it by its own name.
-}
observe :: Live -> Inventory -> [Text] -> Discovery -> IO [Receipt]
observe live inventory routes discovery = do
    (Witness hits _, closed) <- closure live inventory routes discovery (liveRun live) []
    receipts <- either (assertFailure . ("closure refused: " <>) . show) pure closed
    map receiptCase receipts @?= required
    assertBool "a request reached the service by another name or deployment" (all (\hit -> hitHost hit == authority && hitDeployment hit == Text.pack (liveDeployment live)) hits)
    length hits @?= sum (map (length . receiptHits) receipts)
    [(hitRoute hit, hitStatus hit) | receipt <- receipts, caseJourney (receiptCase receipt) == "refuse-closed", hit <- receiptHits receipt]
        @?= [("<unmatched>", 404), ("<unmatched>", 404)]
    forM_ [Chromium, Firefox, WebKit, RequestClient] $ \engine ->
        putStrLn (Text.unpack (engineProject engine) <> " receipts " <> show (length [() | receipt <- receipts, caseEngine (receiptCase receipt) == engine]))
    pure receipts

-- | One receipt as the proof's own JSON object, built from the selectors alone.  The keys come out sorted.
receiptJson :: Receipt -> Lazy.ByteString
receiptJson receipt =
    encode . object $
        [ "token" .= receiptToken receipt
        , "case" .= object ["journey" .= caseJourney c, "variant" .= caseVariant c, "engine" .= engineProject (caseEngine c)]
        , "run" .= run
        , "deployment" .= deployment
        , "service" .= receiptService receipt
        , "authority" .= receiptAuthority receipt
        , "stored" .= receiptStored receipt
        , "hits" .= [object ["route" .= hitRoute hit, "status" .= hitStatus hit, "host" .= hitHost hit, "agent" .= hitAgent hit, "token" .= hitToken hit, "deployment" .= hitDeployment hit] | hit <- receiptHits receipt]
        ]
  where
    c = receiptCase receipt
    Identity run deployment = receiptIdentity receipt

-- | Print each file of a directory with its size and SHA-256, and return their names.
listing :: FilePath -> IO [FilePath]
listing directory = do
    names <- sort <$> listDirectory directory
    forM_ names $ \name -> do
        bytes <- ByteString.readFile (directory </> name)
        putStrLn (unwords [name, show (ByteString.length bytes), Text.unpack (sha256Hex bytes)])
    pure names

-- | Everything a run labelled, by name: containers, networks, volumes and images.
residue :: String -> IO [[String]]
residue run =
    mapM
        (\(kind, name) -> lines . Char8.unpack <$> ok 60 (kind <> ["--filter", "label=" <> label run, "--format", name]))
        [(["ps", "-a"], "{{.Names}}"), (["network", "ls"], "{{.Name}}"), (["volume", "ls"], "{{.Name}}"), (["image", "ls"], "{{.Repository}}")]

-- | Remove whatever the run labelled and tolerate what does not exist, so a failed run leaves nothing behind either.
teardown :: String -> IO ()
teardown run = do
    (_, ids) <- docker 60 ["ps", "-a", "-q", "--filter", "label=" <> label run]
    unless (ByteString.null ids) (void (docker 120 (["rm", "-f", "-v"] <> words (Char8.unpack ids))))
    forM_ [["network", "rm", network run], ["volume", "rm", volume run], ["rmi", image run]] (docker 120)

-- | The run's resources exist before the teardown and are all absent after it.
cleanup :: String -> IO ()
cleanup run = do
    before <- residue run
    putStrLn ("residue before teardown " <> show before)
    before @?= [[service run], [network run], [volume run], [image run]]
    teardown run
    after <- residue run
    putStrLn ("residue after teardown " <> show after)
    after @?= [[], [], [], []]

prove :: (String -> IO ()) -> IO ()
prove step = do
    getCurrentTime >>= \now -> putStrLn ("started " <> show now <> " on " <> os <> " " <> arch)
    unless (os == "linux") (assertFailure ("the live lane runs on a Linux host, not " <> os))
    root <- getCurrentDirectory >>= findRepoRoot >>= maybe (assertFailure "could not locate the source checkout") pure
    run <- (\now -> "r" <> show (floor now :: Integer)) <$> getPOSIXTime
    inventory <- ByteString.readFile (fixtureDir root </> "inventory.json") >>= decoded . decodeInventory
    withSystemTempDirectory "routed-service-receipts" $ \directory ->
        ( do
            (deployed, routes) <- timed step "deploy" $ do
                deployed <- deploy root run
                routes <- decodeRoutes <$> reader deployed "routes.txt"
                putStrLn ("routes served " <> show routes)
                pure (deployed, routes)
            discovery <- timed step "observe" $ do
                discovery <- discover deployed []
                receipts <- observe deployed inventory routes discovery
                forM_ receipts $ \receipt -> Lazy.writeFile (directory </> Text.unpack (receiptToken receipt) <> ".json") (receiptJson receipt)
                pure discovery
            timed step "control 1, missing result" $ do
                (_, withheld) <- closure deployed inventory routes discovery (run <> "-c1") ["--project=chromium", "--project=webkit", "--project=request"]
                putStrLn ("refused " <> show (refusals withheld))
                refusals withheld @?= Just missingFirefox
            timed step "control 2, mock cannot attest" $ do
                mocked <- discover deployed mockedConfig
                (_, forged) <- closure deployed inventory routes mocked (run <> "-c2") mockedConfig
                putStrLn ("refused " <> show (refusals forged))
                refusals forged @?= Just unobserved
            listing directory >>= (@?= receiptFiles run)
            timed step "cleanup" (cleanup run)
        )
            `onException` teardown run
