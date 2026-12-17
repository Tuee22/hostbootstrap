{-# LANGUAGE OverloadedStrings #-}

{- | The independent run inventory, on values and against real processes.

An admission is a pure decision on a journal and an identity measured now, so each refusal is checked
on values. Every claim about the store, the claims, the supervisor, a kill and a race is made against the
real thing: journals are written through the protected store, the programs under supervision are this
suite's own executable running the five-case probe at the end of this module, and a supervisor is
killed or raced as a separate process. The standing mutants are the files under
@quality/mutation-controls@.
-}
module RunEvidenceSpec (
    tests,
    runEvidenceProbe,
    Scene (..),
    withScene,
    sceneDispatch,
    sweepOne,
    attempt,
    verdict,
    superviseArguments,
    recordFileOf,
    whileEdited,
    awaitReady,
    eventually,
    probeNames,
    probePath,
    reviewedCases,
    refusalsOf,
    admittedOr,
) where

import Control.Concurrent (forkFinally, killThread, threadDelay)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Exception (bracket, finally, onException, try)
import Control.Monad (forM_, unless, void, when)
import Data.Aeson (decode, encode)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Lazy as LazyByteString
import Data.Either (isLeft)
import Data.List (isInfixOf, isPrefixOf, sort)
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.List.NonEmpty as NonEmpty
import Data.Maybe (fromMaybe, isJust)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Expect (expectRight)
import HostBootstrap.Harness.Evidence
import HostBootstrap.Harness.Evidence.Store
import HostBootstrap.Harness.Evidence.Supervise
import HostBootstrap.Harness.Mutation (CleanupObservation (..), MutationOutcome (..), StepEnd (..), Summary (..), applyLineEdit, mutationCase, mutationId, mutationSource)
import HostBootstrap.Harness.Mutation.Run (Candidate (..))
import HostBootstrap.Harness.Supervised (StepBounds (..), recoverWorkspace)
import HostBootstrap.HostTool (mkAbsExe)
import HostBootstrap.Protected (ProtectedError (..))
import MutationExecutionSpec (assertNoWorkspaceIn, checkoutRoot, loadMutation, runShipped)
import System.Directory (canonicalizePath, copyFile, createDirectoryIfMissing, doesDirectoryExist, doesFileExist, getCurrentDirectory, listDirectory, removeDirectoryRecursive, removeFile)
import System.Environment (getEnvironment, getExecutablePath, lookupEnv, setEnv, unsetEnv, withArgs)
import System.Exit (ExitCode (..), die, exitWith)
import System.FilePath (equalFilePath, takeDirectory, takeFileName, (<.>), (</>))
import System.IO (hPutStrLn, stderr)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (ProcessHandle, getProcessExitCode, spawnProcess, terminateProcess, waitForProcess)
import Test.Tasty (TestTree, defaultMain, testGroup)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase, (@?=))
import Text.Read (readMaybe)

tests :: TestTree
tests =
    testGroup
        "RunEvidenceSpec"
        [ testGroup "admission on values" admissionCases
        , testGroup "journal and claims in a real store" storeCases
        , testGroup "supervised attempts" supervisedCases
        , testGroup "interruption and contention" interruptionCases
        , testGroup "standing mutants" standingCases
        ]

-- Values ----------------------------------------------------------------------------------------

-- | What an attempt was measured as when its journal was written, and again when it is read.
identityOne :: Identity
identityOne =
    Identity (TastyLane "core") (Host "linux" "x86_64" "store one") "build one" "source one" "oracle one" [("ghc", "ghc one"), ("cabal", "cabal one")]

passedRun :: Ran
passedRun = Ran (Exited 0) (AllPassed 1)

-- | The journal of one attempt that planned, claimed and ran every reviewed case, then closed clean.
completeView :: Expected -> NonEmpty CaseKey -> AttemptView
completeView expected cases =
    AttemptView
        { viewKey = AttemptKey "s1" "a1"
        , viewOpened = Just (identityOne, expected, Selected cases)
        , viewCollected = Just names
        , viewClaimed = [(name, 1) | name <- names]
        , viewFinished = [(name, passedRun) | name <- names]
        , viewDeclined = []
        , viewWholeRan = Nothing
        , viewClosed = Just (Released, "build one")
        }
  where
    names = NonEmpty.toList cases

-- | The refusals of an admission, none when the journal was admitted.
refusalsOf :: Either (NonEmpty AdmissionRefusal) AdmittedAttempt -> [AdmissionRefusal]
refusalsOf = either NonEmpty.toList (const [])

admittedOr :: Either (NonEmpty AdmissionRefusal) AdmittedAttempt -> IO AdmittedAttempt
admittedOr = either (assertFailure . ("admission refused: " <>) . show . NonEmpty.toList) pure

-- | The reviewed inventory of the probe, read as bytes from the shipped file.
reviewedCases :: IO (NonEmpty CaseKey)
reviewedCases = do
    root <- checkoutRoot
    bytes <- ByteString.readFile (root </> "quality" </> "mutation-controls" </> "cases" </> "five-cases.txt")
    text <- either (assertFailure . show) pure (TextEncoding.decodeUtf8' bytes)
    names <- expectRight (traverse (mkCaseKey . Text.dropWhileEnd (== '\r')) (Text.lines text))
    maybe (assertFailure "the reviewed inventory is empty") pure (NonEmpty.nonEmpty names)

-- | The reviewed inventory with no prerequisites, for a case that needs only values.
reviewed :: (Expected -> NonEmpty CaseKey -> IO ()) -> IO ()
reviewed use = do
    cases <- reviewedCases
    expected <- expectRight (mkExpected [(name, []) | name <- NonEmpty.toList cases])
    use expected cases

ends :: [StepEnd]
ends = [Exited 0, Exited 1, Exited 2, Exited (-9), WallOverrun, OutputOverrun, LaunchFailed "no launch"]

summaries :: [Summary]
summaries = [AllPassed 0, AllPassed 1, AllPassed 2, SomeFailed 0 1, SomeFailed 1 1, SomeFailed 1 2, NoSummary]

admissionCases :: [TestTree]
admissionCases =
    [ testCase "an omitted planned case refuses admission" $
        reviewed $ \expected cases -> do
            [a, b, c, d, e] <- pure (NonEmpty.toList cases)
            let view = completeView expected cases
                admit = refusalsOf . admitAttempt expected identityOne
                without names = filter ((`notElem` names) . fst)
            admit view @?= []
            admit view{viewFinished = without [b] (viewFinished view)} @?= [OmittedCases [b]]
            admit view{viewFinished = without [a, e] (viewFinished view)} @?= [OmittedCases [a, e]]
            admit view{viewFinished = []} @?= [OmittedCases [a, b, c, d, e]]
            admit view{viewFinished = without [c] (viewFinished view), viewDeclined = [(c, AfterFailure)]} @?= []
    , testCase "a case claimed, finished or declined twice refuses admission" $
        reviewed $ \expected cases -> do
            [a, b, c, d, _] <- pure (NonEmpty.toList cases)
            let view = completeView expected cases
                admit = refusalsOf . admitAttempt expected identityOne
            admit view{viewFinished = viewFinished view <> [(a, passedRun)]} @?= [DuplicateCases [a]]
            admit view{viewFinished = viewFinished view <> [(a, Ran (Exited 1) (SomeFailed 1 1))]} @?= [DuplicateCases [a]]
            admit view{viewClaimed = viewClaimed view <> [(b, 2)]} @?= [DuplicateCases [b]]
            admit view{viewDeclined = [(c, AfterFailure)]} @?= [DuplicateCases [c]]
            admit view{viewCollected = fmap (<> [d]) (viewCollected view)} @?= [DuplicateCases [d]]
    , testCase "success needs an observed zero exit and the summary" $ do
        resultOf passedRun @?= ResultPassed
        forM_ [(end, summary) | end <- ends, summary <- summaries, (end, summary) /= (Exited 0, AllPassed 1)] $ \(end, summary) ->
            assertEqual (show (end, summary)) ResultFailed (resultOf (Ran end summary))
        reviewed $ \expected cases -> do
            let view = completeView expected cases
                printed = Ran (Exited 1) (AllPassed 1)
            admitted <- admittedOr (admitAttempt expected identityOne view{viewFinished = [(name, printed) | (name, _) <- viewFinished view]})
            admittedResults admitted @?= [(name, ResultFailed) | name <- NonEmpty.toList cases]
    , testCase "an unclosed attempt or a residual finalizer refuses admission" $
        reviewed $ \expected cases -> do
            let view = completeView expected cases
                admit = refusalsOf . admitAttempt expected identityOne
            admit view{viewClosed = Nothing} @?= [NotClosed]
            forM_ [ReleaseConflict "replaced", StillPresent, ReleaseFailed "no release"] $ \residue ->
                admit view{viewClosed = Just (residue, "build one")} @?= [FinalizerResidue residue]
            admit view{viewCollected = Nothing} @?= [NotCollected]
            admit view{viewOpened = Nothing} @?= [NotOpened]
            admit (view{viewClosed = Nothing, viewCollected = Nothing, viewFinished = []}) @?= [NotCollected, NotClosed, OmittedCases (NonEmpty.toList cases)]
    , testCase "a closing digest that differs from the program now is a different build" $
        reviewed $ \expected cases -> do
            let view = completeView expected cases
                admit = refusalsOf . admitAttempt expected identityOne
            admit view{viewClosed = Just (Released, "another build")} @?= [IdentityMismatch FieldBuild]
            -- the program that was measured at the opening must also be the program measured now
            admit view{viewOpened = Just (identityOne{idBuild = "build zero"}, expected, Selected cases)} @?= [IdentityMismatch FieldBuild]
    , testCase "a whole attempt is admitted only for one unfiltered run over the whole reviewed inventory" $
        reviewed $ \expected cases -> do
            [a, b, _, _, _] <- pure (NonEmpty.toList cases)
            let names = NonEmpty.toList cases
                everything = Ran (Exited 0) (AllPassed 5)
                whole =
                    (completeView expected cases)
                        { viewOpened = Just (identityOne, expected, Whole)
                        , viewClaimed = []
                        , viewFinished = []
                        , viewWholeRan = Just everything
                        }
                admit = refusalsOf . admitAttempt expected identityOne
            admit whole @?= []
            admitted <- admittedOr (admitAttempt expected identityOne whole)
            (admittedScope admitted, admittedWhole admitted, admittedResults admitted) @?= (Whole, Just everything, [])
            -- the one process is what answers for the cases: without it every case is omitted
            admit whole{viewWholeRan = Nothing} @?= [OmittedCases names]
            -- a case record, a claim or a refusal to run belongs to a selected attempt and never to a whole one
            admit whole{viewFinished = [(a, passedRun)]} @?= [UnplannedCases [a], UnclaimedResult [a]]
            admit whole{viewClaimed = [(b, 1)]} @?= [UnplannedCases [b]]
            admit whole{viewDeclined = [(a, AfterFailure)]} @?= [UnplannedCases [a]]
            -- the collection must still be the reviewed inventory, and the attempt must still close clean
            admit whole{viewCollected = Just [a, b]} @?= [InventoryDiffers]
            admit whole{viewClosed = Nothing} @?= [NotClosed]
            admit whole{viewClosed = Just (StillPresent, "build one")} @?= [FinalizerResidue StillPresent]
    , testCase "an inventory that differs from the reviewed one refuses admission" $
        reviewed $ \expected cases -> do
            [a, b, c, d, e] <- pure (NonEmpty.toList cases)
            let view = completeView expected cases
                admit = refusalsOf . admitAttempt expected identityOne
            fewer <- expectRight (mkExpected [(name, []) | name <- [a, b, c, d]])
            admit view{viewOpened = Just (identityOne, fewer, Selected cases)} @?= [InventoryDiffers]
            admit view{viewCollected = Just [a, b, c, d]} @?= [InventoryDiffers]
            admit view{viewCollected = Just [e, d, c, b, a]} @?= []
            stranger <- expectRight (mkCaseKey "hostbootstrap-core.Elsewhere.F")
            admit view{viewOpened = Just (identityOne, expected, Selected (stranger :| NonEmpty.toList cases))}
                @?= [InventoryDiffers, OmittedCases [stranger]]
    , testCase "an unplanned case and a result with no claim refuse admission" $
        reviewed $ \expected cases -> do
            [a, b, c, d, e] <- pure (NonEmpty.toList cases)
            let view = completeView expected cases
                admit = refusalsOf . admitAttempt expected identityOne
                planned names = view{viewOpened = Just (identityOne, expected, Selected names)}
                without name = filter ((/= name) . fst)
            admit (planned (a :| [b, c, d])) @?= [UnplannedCases [e]]
            -- a claim alone names a case that was not planned, and so does a result alone
            admit (planned (a :| [b, c, d])){viewFinished = without e (viewFinished view)} @?= [UnplannedCases [e]]
            admit (planned (a :| [b, c, d])){viewClaimed = without e (viewClaimed view)} @?= [UnplannedCases [e], UnclaimedResult [e]]
            admit view{viewClaimed = without c (viewClaimed view)} @?= [UnclaimedResult [c]]
    , testCase "evidence from another lane or host is refused" $
        reviewed $ \expected cases -> do
            let view = completeView expected cases
                admit identity = refusalsOf (admitAttempt expected identity view)
            admit identityOne{idLane = TastyLane "demo"} @?= [IdentityMismatch FieldLane]
            admit identityOne{idHost = (idHost identityOne){hostStore = "store two"}} @?= [IdentityMismatch FieldHost]
            admit identityOne{idHost = (idHost identityOne){hostArch = "aarch64"}} @?= [IdentityMismatch FieldHost]
            admit identityOne{idOracle = "oracle two"} @?= [IdentityMismatch FieldOracle]
            admit identityOne{idSource = "source two", idTools = []}
                @?= [IdentityMismatch FieldSource, IdentityMismatch FieldTools]
    , testCase "an empty, duplicate or forward-dependent expected inventory is refused" $
        reviewed $ \_ cases -> do
            [a, b, c, _, _] <- pure (NonEmpty.toList cases)
            mkExpected [] @?= Left EmptyExpected
            mkExpected [(a, []), (b, []), (a, [])] @?= Left (DuplicateExpected a)
            mkExpected [(a, [b]), (b, [])] @?= Left (PrerequisiteNotEarlier a b)
            mkExpected [(a, [a])] @?= Left (PrerequisiteNotEarlier a a)
            good <- expectRight (mkExpected [(a, []), (b, [a]), (c, [a, b])])
            expectedCases good @?= [a, b, c]
            decode (encode ([(a, []), (b, [a]), (c, [a, b])] :: [(CaseKey, [CaseKey])])) @?= Just good
            (decode (encode [(a, [] :: [CaseKey]), (a, [])]) :: Maybe Expected) @?= Nothing
            (decode (encode [(a, [b]), (b, [])]) :: Maybe Expected) @?= Nothing
            (decode "[]" :: Maybe Expected) @?= Nothing
    , testCase "a case name that cannot be quoted into a selector is refused, however it arrives" $ do
        mkCaseKey "" @?= Left KeyEmpty
        mkCaseKey "a\nb" @?= Left KeyControlCharacter
        mkCaseKey "a\"b" @?= Left KeyQuoteOrBackslash
        mkCaseKey ("a" <> Text.singleton (toEnum 92) <> "b") @?= Left KeyQuoteOrBackslash
        forM_ ["\"\"", "\"a\\u0001b\"", "\"a\\\"b\""] $ \wire ->
            (decode wire :: Maybe CaseKey) @?= Nothing
        key <- expectRight (mkCaseKey "hostbootstrap-core.Suite.a case with spaces")
        decode (encode key) @?= Just key
    , testCase "every journal event, entry and claim round-trips through its stored form" $
        reviewed $ \expected cases -> do
            let key = AttemptKey "s1" "a1"
                events =
                    [ Opened identityOne expected (Selected cases)
                    , Opened identityOne expected Whole
                    , Collected (NonEmpty.toList cases)
                    , WholeRan passedRun
                    , Finished (NonEmpty.head cases) passedRun
                    , Declined (NonEmpty.head cases) AfterFailure
                    , Declined (NonEmpty.head cases) (Contended "ab12")
                    , Closed (ReleaseConflict "replaced") "build one"
                    ]
            forM_ (zip [0 ..] events) $ \(ordinal, event) -> do
                let entry = Entry key ordinal event
                decode (encode entry) @?= Just entry
                assertBool "an entry names its own key" (("att.s1.a1." <>) (Text.justifyRight 6 '0' (Text.pack (show ordinal))) == entryKeyText entry)
            let claim = Claim "s1" 2 (NonEmpty.head cases) "a1"
            decode (encode claim) @?= Just claim
    , testCase "the order of a journal is a prefix of opened, collected, cases, closed" $
        reviewed $ \expected cases -> do
            let key = AttemptKey "s1" "a1"
                a = NonEmpty.head cases
                opened = Opened identityOne expected (Selected cases)
                collected = Collected (NonEmpty.toList cases)
                finished = Finished a passedRun
                closed = Closed Released "build one"
                fold events = foldAttempt key events []
            assertBool "an empty journal" (fold [] == Right (emptyView key))
            forM_ [[opened], [opened, collected], [opened, collected, finished], [opened, collected, finished, closed], [opened, collected, closed]] $ \events ->
                assertBool (show (length events)) (either (const False) (const True) (fold (zip [0 ..] events)))
            fold [(1, collected)] @?= Left (EntryGap 0)
            fold [(0, opened), (2, collected)] @?= Left (EntryGap 1)
            fold [(0, opened), (0, opened)] @?= Left (EntryRepeated 0)
            fold [(0, collected)] @?= Left (EntryMisordered 0)
            fold [(0, opened), (1, opened)] @?= Left (EntryMisordered 1)
            fold [(0, opened), (1, finished)] @?= Left (EntryMisordered 1)
            fold [(0, opened), (1, collected), (2, closed), (3, finished)] @?= Left (EntryMisordered 2)
            fold [(0, opened), (1, collected), (2, closed), (3, closed)] @?= Left (EntryMisordered 2)
            fold [(3, closed), (0, opened), (2, finished), (1, collected)] @?= Right ((emptyView key){viewOpened = Just (identityOne, expected, Selected cases), viewCollected = Just (NonEmpty.toList cases), viewFinished = [(a, passedRun)], viewClosed = Just (Released, "build one")})
    , testCase "the order of a whole attempt is opened, collected, one run, closed" $
        reviewed $ \expected cases -> do
            let key = AttemptKey "s1" "a1"
                opened = Opened identityOne expected (Selected cases)
                whole = Opened identityOne expected Whole
                collected = Collected (NonEmpty.toList cases)
                ran = WholeRan passedRun
                finished = Finished (NonEmpty.head cases) passedRun
                closed = Closed Released "build one"
                fold events = foldAttempt key events []
            forM_ [[whole], [whole, collected], [whole, collected, ran], [whole, collected, ran, closed], [whole, collected, closed]] $ \events ->
                assertBool ("a whole journal of " <> show (length events) <> " entries reads") (either (const False) (const True) (fold (zip [0 ..] events)))
            -- the one run is the only thing a whole attempt records after the collection, and a selected attempt has none
            fold [(0, whole), (1, collected), (2, finished)] @?= Left (EntryMisordered 2)
            fold [(0, whole), (1, collected), (2, Declined (NonEmpty.head cases) AfterFailure)] @?= Left (EntryMisordered 2)
            fold [(0, opened), (1, collected), (2, ran)] @?= Left (EntryMisordered 2)
            fold [(0, whole), (1, ran)] @?= Left (EntryMisordered 1)
            fold [(0, whole), (1, collected), (2, closed), (3, ran)] @?= Left (EntryMisordered 2)
            fold [(0, whole), (1, collected), (2, ran), (3, ran)] @?= Left (EntryMisordered 3)
            fold [(3, closed), (0, whole), (2, ran), (1, collected)]
                @?= Right ((emptyView key){viewOpened = Just (identityOne, expected, Whole), viewCollected = Just (NonEmpty.toList cases), viewWholeRan = Just passedRun, viewClosed = Just (Released, "build one")})
    ]
  where
    emptyView key = AttemptView key Nothing Nothing [] [] [] Nothing Nothing

-- The scene -------------------------------------------------------------------------------------

-- | A fresh store, scratch parent and state directory for the five-case probe.
data Scene = Scene
    { sceneStore :: EvidenceStore
    , sceneStoreRoot :: FilePath
    , sceneScratch :: FilePath
    , sceneState :: FilePath
    , sceneExpected :: Expected
    , sceneCases :: NonEmpty CaseKey
    }

{- | The probe set up in a fresh directory, every case passing except the ones named. Everything is
removed with the temporary root.
-}
withScene :: [(String, String)] -> (Scene -> IO a) -> IO a
withScene outcomes use = withSystemTempDirectory "hb-evidence" $ \root -> do
    let state = root </> "state"
        scratch = root </> "scratch"
        storeRoot = root </> "store"
    createDirectoryIfMissing True state
    forM_ probeNames $ \name ->
        writeFile (state </> name <.> "outcome") (fromMaybe "pass" (lookup name outcomes))
    writeFile (state </> "oracle.txt") "oracle one"
    writeFile (state </> "tool") "tool one"
    store <- openEvidenceStore [scratch] storeRoot >>= expectRight
    cases <- reviewedCases
    expected <- expectRight (mkExpected [(name, []) | name <- NonEmpty.toList cases])
    use (Scene store storeRoot scratch state expected cases)

sceneDispatch :: Scene -> Bool -> IO Dispatch
sceneDispatch scene = probeDispatch (sceneScratch scene) (sceneState scene)

-- | The sweep every attempt of a case belongs to unless it says otherwise.
sweepOne :: Text
sweepOne = "s1"

-- | One supervised attempt of a plan, which must complete.
attempt :: Scene -> Dispatch -> NonEmpty CaseKey -> IO AttemptKey
attempt scene dispatch planned =
    superviseAttempt (sceneStore scene) dispatch sweepOne (sceneExpected scene) (Selected planned) >>= expectRight

-- | The journal of an attempt, admitted or refused against an identity measured now.
verdict :: Scene -> Dispatch -> AttemptKey -> IO (Either (NonEmpty AdmissionRefusal) AdmittedAttempt)
verdict scene dispatch key = do
    fresh <- measureIdentity (sceneStore scene) dispatch >>= expectRight
    view <- readAttempt (sceneStore scene) key >>= expectRight
    pure (admitAttempt (sceneExpected scene) fresh view)

-- | The command line of a supervisor probe that shares the scene.
superviseArguments :: Scene -> String -> String -> [String] -> [String]
superviseArguments scene sweep plan options =
    ["--hostbootstrap-evidence-probe", "supervise", sceneStoreRoot scene, sceneScratch scene, sceneState scene, sweep, plan] <> options

-- | The file of a record in the store, by the text of its key.
recordFileOf :: Scene -> String -> FilePath
recordFileOf scene key = sceneStoreRoot scene </> "records" </> key <.> "rec"

-- | What the probe case wrote about the directory and the environment it ran in.
seen :: Scene -> String -> IO (FilePath, [(String, String)])
seen scene name = do
    bytes <- ByteString.readFile (sceneState scene </> name <.> "seen")
    maybe (assertFailure ("the probe wrote no observation for " <> name)) pure (readMaybe (Text.unpack (TextEncoding.decodeUtf8Lenient bytes)))

-- | Run an action while a state file holds other bytes, then put the original back.
whileEdited :: FilePath -> ByteString.ByteString -> IO a -> IO a
whileEdited path edited action = do
    original <- ByteString.readFile path
    (ByteString.writeFile path edited >> action) `finally` ByteString.writeFile path original

-- | Run an action with one variable of this process's environment set, then put it back.
withVariable :: String -> String -> IO a -> IO a
withVariable name value action =
    bracket (lookupEnv name <* setEnv name value) (maybe (unsetEnv name) (setEnv name)) (const action)

canary :: String
canary = "HOSTBOOTSTRAP_EVIDENCE_CANARY"

-- | Wait for a probe to announce a held case, or to exit first.
awaitReady :: ProcessHandle -> FilePath -> IO ()
awaitReady probe path = go (6000 :: Int)
  where
    go 0 = assertFailure ("the probe neither announced readiness nor exited: " <> path)
    go remaining = do
        present <- doesFileExist path
        contents <- if present then ByteString.readFile path else pure ByteString.empty
        when (ByteString.null contents) $ do
            exited <- getProcessExitCode probe
            case exited of
                Just code -> assertFailure ("the probe exited with " <> show code <> " before announcing readiness at " <> path)
                Nothing -> threadDelay 20000 >> go (remaining - 1)

-- | Poll until a condition holds, for as long as a loaded host might need.
eventually :: String -> IO Bool -> IO ()
eventually label condition = go (600 :: Int)
  where
    go 0 = assertFailure ("never held: " <> label)
    go remaining = do
        holds <- condition
        unless holds (threadDelay 100000 >> go (remaining - 1))

isProtected :: Either StoreFault value -> Bool
isProtected outcome = case outcome of
    Left (StoreProtected _) -> True
    _ -> False

refusedAsInvalid :: Either StoreFault value -> Bool
refusedAsInvalid outcome = case outcome of
    Left (StoreProtected (ProtectedInvalid _)) -> True
    _ -> False

overlapRefused :: Either StoreFault value -> Bool
overlapRefused outcome = case outcome of
    Left StoreRootOverlaps -> True
    _ -> False

measureRefused, keyRefused, housingRefused :: Either SuperviseFault value -> Bool
measureRefused outcome = case outcome of
    Left (SuperviseMeasure _) -> True
    _ -> False
keyRefused outcome = case outcome of
    Left (SuperviseStore (StoreProtected _)) -> True
    _ -> False
housingRefused outcome = case outcome of
    Left (SuperviseWorkspace _) -> True
    _ -> False

{- | A complete journal written through the store by hand, so a case can damage its files. The plan
is the first case; the paths returned are the opened, collected, finished and closed records.
-}
writeJournal :: Scene -> AttemptKey -> IO [FilePath]
writeJournal scene key = do
    let store = sceneStore scene
        first = NonEmpty.head (sceneCases scene)
        events =
            [ Opened identityOne (sceneExpected scene) (Selected (first :| []))
            , Collected (NonEmpty.toList (sceneCases scene))
            , Finished first passedRun
            , Closed Released "build one"
            ]
        entries = [Entry key ordinal event | (ordinal, event) <- zip [0 ..] events]
    claimed <- claimCase store key first >>= expectRight
    assertEqual "the claim was granted" (ClaimGranted (Claim (sweepId key) 1 first (attemptId key))) claimed
    forM_ entries $ \entry -> publishEntry store entry >>= expectRight
    pure [recordFileOf scene (Text.unpack (entryKeyText entry)) | entry <- entries]

-- A journal and its claims in a real store ---------------------------------------------------------

storeCases :: [TestTree]
storeCases =
    [ testCase "a second writer of one key loses and nothing is rewritten" $
        withScene [] $ \scene -> do
            let store = sceneStore scene
                key = AttemptKey "s1" "a1"
                (first :| rest) = sceneCases scene
                opened plan = Opened identityOne (sceneExpected scene) (Selected plan)
                entry = Entry key 0 (opened (first :| []))
                file = recordFileOf scene (Text.unpack (entryKeyText entry))
            publishEntry store entry >>= (@?= Right ())
            before <- ByteString.readFile file
            publishEntry store entry >>= assertBool "the same entry published twice was accepted" . isProtected
            publishEntry store entry{entryEvent = opened (first :| rest)} >>= assertBool "another event under the same key was accepted" . isProtected
            ByteString.readFile file >>= (@?= before)
            view <- readAttempt store key >>= expectRight
            fmap (\(_, _, scope) -> scope) (viewOpened view) @?= Just (Selected (first :| []))
    , testCase "a stray temporary file and a truncated record are never a pass" $
        withScene [] $ \scene -> do
            let store = sceneStore scene
                key = AttemptKey "s1" "a1"
            [opened, _, finished, closed] <- writeJournal scene key
            before <- readAttempt store key >>= expectRight
            refusalsOf (admitAttempt (sceneExpected scene) identityOne before) @?= []
            -- the temporary file of a writer that died is not a record
            ByteString.writeFile (recordFileOf scene "att.s1.a1.000004" <> ".tmp-stray") "partial"
            readAttempt store key >>= (@?= Right before)
            -- a record cut short is damage, never an absent record and never a shorter journal
            forM_ [closed, finished] $ \record -> do
                whole <- ByteString.readFile record
                (ByteString.writeFile record (ByteString.take (ByteString.length whole `div` 2) whole) >> readAttempt store key)
                    `finally` ByteString.writeFile record whole
                    >>= (@?= Left (StoreUnreadable UnreadableRecord))
            openedBytes <- ByteString.readFile opened
            (ByteString.writeFile opened (ByteString.take 3 openedBytes) >> readAttempt store key)
                `finally` ByteString.writeFile opened openedBytes
                >>= assertBool "a record cut inside its header was read" . isLeft
            -- a record that is gone leaves a gap, never a shorter journal
            finishedBytes <- ByteString.readFile finished
            (removeFile finished >> readAttempt store key)
                `finally` ByteString.writeFile finished finishedBytes
                >>= (@?= Left (StoreUnreadable (UnreadableOrder (EntryGap 2))))
            readAttempt store key >>= (@?= Right before)
    , testCase "a record under another attempt's key is refused" $
        withScene [] $ \scene -> do
            let store = sceneStore scene
                key = AttemptKey "s1" "a1"
                first = NonEmpty.head (sceneCases scene)
                records = sceneStoreRoot scene </> "records"
            [opened, collected, _, _] <- writeJournal scene key
            copyFile collected (recordFileOf scene "att.s1.a1.000004")
            readAttempt store key >>= (@?= Left (StoreUnreadable UnreadableKey))
            removeFile (recordFileOf scene "att.s1.a1.000004")
            copyFile opened (recordFileOf scene "att.s1.a2.000000")
            readAttempt store (AttemptKey "s1" "a2") >>= (@?= Left (StoreUnreadable UnreadableKey))
            readAttempt store key >>= assertBool "the first journal was damaged by the copy" . either (const False) (const True)
            names <- listDirectory records
            [claimName] <- pure (filter ("claim.s1." `isPrefixOf`) names)
            copyFile (records </> claimName) (records </> (take (length claimName - length ("000001.rec" :: String)) claimName <> "000002.rec"))
            claimCase store key first >>= (@?= Left (StoreUnreadable UnreadableKey))
    , testCase "a claim is granted at the next generation unless a live peer holds the case unfinished" $
        withScene [] $ \scene -> do
            let store = sceneStore scene
                first = NonEmpty.head (sceneCases scene)
                one = AttemptKey "s1" "a1"
                two = AttemptKey "s1" "a2"
                claimed generation owner = Right (ClaimGranted (Claim "s1" generation first owner))
            claimCase store one first >>= (@?= claimed 1 "a1")
            -- the same attempt asking again is granted again, and admission then refuses the duplicate
            claimCase store one first >>= (@?= claimed 2 "a1")
            -- a peer that holds no liveness is dead, so the case is taken over
            claimCase store two first >>= (@?= claimed 3 "a2")
            -- another sweep is another namespace of claims
            claimCase store (AttemptKey "s2" "a1") first >>= (@?= Right (ClaimGranted (Claim "s2" 1 first "a1")))
            -- a peer that holds its liveness and has not finished the case keeps it
            holdAttempt store "a2" (claimCase store one first) >>= (@?= Right (Just (Right (ClaimContended "a2"))))
            -- a peer that finished the case no longer keeps it, whether or not it is alive
            publishEntry store (Entry two 2 (Finished first passedRun)) >>= (@?= Right ())
            holdAttempt store "a2" (claimCase store one first) >>= (@?= Right (Just (claimed 4 "a1")))
            attemptLiveness store "a2" >>= (@?= Dead)
            holdAttempt store "a2" (attemptLiveness store "a2") >>= (@?= Right (Just Alive))
            -- an attempt never contends with itself, even while it is alive and has not finished the case
            holdAttempt store "a1" (claimCase store one first) >>= (@?= Right (Just (claimed 5 "a1")))
            -- a peer whose liveness cannot be read is treated as alive and never as dead
            let livenessDirectory = sceneStoreRoot scene </> "liveness"
            removeDirectoryRecursive livenessDirectory
            writeFile livenessDirectory "not a directory"
            attemptLiveness store "a1" >>= (@?= Unknown)
            claimCase store two first >>= (@?= Right (ClaimContended "a1"))
    , testCase "an identifier that could name another attempt's records is refused" $
        withScene [] $ \scene -> do
            let store = sceneStore scene
                first = NonEmpty.head (sceneCases scene)
            forM_ [("", "a1"), ("s1", ""), ("S1", "a1"), ("s1", "a.b"), ("s.1", "a1"), ("s1", "a1."), ("s1", "a-b")] $ \(sweep, name) -> do
                let key = AttemptKey sweep name
                    label = show key
                publishEntry store (Entry key 0 (Collected [])) >>= assertBool label . refusedAsInvalid
                readAttempt store key >>= assertBool label . refusedAsInvalid
                claimCase store key first >>= assertBool label . refusedAsInvalid
            forM_ ["", "S1", "s.1", "s 1"] $ \sweep ->
                listAttempts store sweep >>= assertBool (show sweep) . refusedAsInvalid
            listDirectory (sceneStoreRoot scene </> "records") >>= (@?= [])
    , testCase "an attempt or a sweep whose name begins another's never reads its records" $
        withScene [] $ \scene -> do
            let store = sceneStore scene
                first = NonEmpty.head (sceneCases scene)
                scope = Selected (first :| [])
                journals =
                    [ (AttemptKey "s1" "a1", [(first, 1)])
                    , (AttemptKey "s1" "a12", [])
                    , (AttemptKey "s12" "a1", [(first, 1)])
                    , (AttemptKey "s12" "a2", [])
                    ]
            forM_ journals $ \(key, _) -> publishEntry store (Entry key 0 (Opened identityOne (sceneExpected scene) scope)) >>= (@?= Right ())
            claimCase store (AttemptKey "s12" "a1") first >>= (@?= Right (ClaimGranted (Claim "s12" 1 first "a1")))
            claimCase store (AttemptKey "s1" "a1") first >>= (@?= Right (ClaimGranted (Claim "s1" 1 first "a1")))
            forM_ journals $ \(key, claimed) ->
                readAttempt store key >>= (@?= Right (AttemptView key (Just (identityOne, sceneExpected scene, scope)) Nothing claimed [] [] Nothing Nothing))
            fmap sort <$> listAttempts store "s1" >>= (@?= Right [AttemptKey "s1" "a1", AttemptKey "s1" "a12"])
            fmap sort <$> listAttempts store "s12" >>= (@?= Right [AttemptKey "s12" "a1", AttemptKey "s12" "a2"])
    , testCase "a store root that overlaps a directory the child can write is refused" $
        withSystemTempDirectory "hb-evidence-roots" $ \root -> do
            let scratch = root </> "scratch"
            refused <-
                sequence
                    [ openEvidenceStore [scratch] scratch
                    , openEvidenceStore [scratch] (scratch </> "inside")
                    , openEvidenceStore [scratch </> "inner"] scratch
                    , openEvidenceStore [root </> "elsewhere", scratch] (scratch </> "a" </> "b")
                    , openEvidenceStore [scratch] (root </> "SCRATCH" </> "inside")
                    ]
            forM_ (zip [1 :: Int ..] refused) $ \(index, outcome) -> assertBool ("root " <> show index) (overlapRefused outcome)
            doesDirectoryExist scratch >>= assertBool "a refused root created its path" . not
            sibling <- openEvidenceStore [scratch] (root </> "store")
            either (assertFailure . show) (const (pure ())) sibling
    ]

-- Supervised attempts ------------------------------------------------------------------------------

supervisedCases :: [TestTree]
supervisedCases =
    [ testCase "a supervised attempt over the five-case probe is admitted with its workspace released" $
        withScene [("A", "observe")] $ \scene -> do
            let store = sceneStore scene
                cases = NonEmpty.toList (sceneCases scene)
            dispatch <- sceneDispatch scene False
            key <- withVariable canary "leaked" (attempt scene dispatch (sceneCases scene))
            admitted <- verdict scene dispatch key >>= admittedOr
            admittedKey admitted @?= key
            admittedResults admitted @?= [(name, ResultPassed) | name <- cases]
            view <- readAttempt store key >>= expectRight
            viewCollected view @?= Just cases
            fmap fst (viewClosed view) @?= Just Released
            listAttempts store sweepOne >>= (@?= Right [key])
            assertNoWorkspaceIn (sceneScratch scene)
            (here, environment) <- seen scene "A"
            workspace <- canonicalizePath (sceneScratch scene </> ("ws-" <> Text.unpack (attemptId key)))
            found <- canonicalizePath here
            assertBool ("the child ran in " <> found <> " and not in its workspace") (equalFilePath workspace found)
            assertBool "a variable outside the closed environment reached the child" (lookup canary environment == Nothing)
            assertBool "a store path reached the child" (not (any ((sceneStoreRoot scene `isInfixOf`) . snd) environment))
    , testCase "printed success with a non-zero exit is a failure and forged event text writes no record" $
        withScene [("B", "fail"), ("C", "forge"), ("D", "fail")] $ \scene -> do
            let store = sceneStore scene
                printed = Ran (Exited 1) (AllPassed 1)
            writeFile (sceneState scene </> "trailer") "All 1 tests passed (0.00s)"
            [a, b, c, d, e] <- pure (NonEmpty.toList (sceneCases scene))
            dispatch <- sceneDispatch scene False
            key <- attempt scene dispatch (sceneCases scene)
            view <- readAttempt store key >>= expectRight
            viewFinished view @?= [(a, passedRun), (b, printed), (c, passedRun), (d, printed), (e, passedRun)]
            admitted <- verdict scene dispatch key >>= admittedOr
            admittedResults admitted @?= [(a, ResultPassed), (b, ResultFailed), (c, ResultPassed), (d, ResultFailed), (e, ResultPassed)]
            names <- sort <$> listDirectory (sceneStoreRoot scene </> "records")
            filter ("att." `isPrefixOf`) names
                @?= [Text.unpack (entryKeyText (Entry key ordinal (Collected []))) <.> "rec" | ordinal <- [0 .. 7]]
            length (filter ("claim." `isPrefixOf`) names) @?= 5
            length names @?= 13
    , testCase "a line on standard error cannot hide the names of a listing or the summary of a case or of a whole run" $
        withScene [("B", "chatter")] $ \scene -> do
            ByteString.writeFile (sceneState scene </> "listing-chatter") "noise"
            dispatch <- sceneDispatch scene False
            key <- attempt scene dispatch (sceneCases scene)
            admitted <- verdict scene dispatch key >>= admittedOr
            admittedResults admitted @?= [(name, ResultPassed) | name <- NonEmpty.toList (sceneCases scene)]
            whole <- superviseAttempt (sceneStore scene) dispatch "w1" (sceneExpected scene) Whole >>= expectRight
            wholeAdmitted <- verdict scene dispatch whole >>= admittedOr
            admittedWhole wholeAdmitted @?= Just (Ran (Exited 0) (AllPassed 5))
    , testCase "a case after a failure is declined and never run when the plan stops after a failure" $
        withScene [("B", "fail"), ("C", "observe")] $ \scene -> do
            let store = sceneStore scene
            [a, b, c, d, e] <- pure (NonEmpty.toList (sceneCases scene))
            dispatch <- sceneDispatch scene True
            key <- attempt scene dispatch (sceneCases scene)
            view <- readAttempt store key >>= expectRight
            map fst (viewFinished view) @?= [a, b]
            viewDeclined view @?= [(c, AfterFailure), (d, AfterFailure), (e, AfterFailure)]
            sort (map fst (viewClaimed view)) @?= sort [a, b]
            doesFileExist (sceneState scene </> "C.seen") >>= assertBool "a declined case ran" . not
            admitted <- verdict scene dispatch key >>= admittedOr
            admittedResults admitted @?= [(a, ResultPassed), (b, ResultFailed)]
    , testCase "a receipt for other source, build, oracle or tools is refused" $
        withScene [] $ \scene -> do
            let state = sceneState scene
            dispatch <- sceneDispatch scene False
            key <- attempt scene dispatch (NonEmpty.head (sceneCases scene) :| [])
            view <- readAttempt (sceneStore scene) key >>= expectRight
            let admitUnder changed = do
                    fresh <- measureIdentity (sceneStore scene) changed >>= expectRight
                    pure (refusalsOf (admitAttempt (sceneExpected scene) fresh view))
            admitUnder dispatch >>= (@?= [])
            other <- either fail pure (mkAbsExe (state </> "tool"))
            admitUnder dispatch{dispatchProgram = other} >>= (@?= [IdentityMismatch FieldBuild])
            whileEdited (state </> "B.outcome") "fail" (admitUnder dispatch) >>= (@?= [IdentityMismatch FieldSource])
            whileEdited (state </> "oracle.txt") "oracle two" (admitUnder dispatch) >>= (@?= [IdentityMismatch FieldOracle])
            whileEdited (state </> "tool") "tool two" (admitUnder dispatch) >>= (@?= [IdentityMismatch FieldTools])
            admitUnder dispatch >>= (@?= [])
    , testCase "evidence from another lane or host is refused" $
        withScene [] $ \scene -> do
            let store = sceneStore scene
            dispatch <- sceneDispatch scene False
            key <- attempt scene dispatch (NonEmpty.head (sceneCases scene) :| [])
            view <- readAttempt store key >>= expectRight
            let admitUnder under changed = do
                    fresh <- measureIdentity under changed >>= expectRight
                    pure (refusalsOf (admitAttempt (sceneExpected scene) fresh view))
            admitUnder store dispatch{dispatchLane = TastyLane "demo"} >>= (@?= [IdentityMismatch FieldLane])
            -- the records of one store, copied into another store, are the same journal from another host
            let records = sceneStoreRoot scene </> "records"
                copiedTo = takeDirectory (sceneStoreRoot scene) </> "store-two"
            second <- openEvidenceStore [sceneScratch scene] copiedTo >>= expectRight
            names <- listDirectory records
            forM_ names $ \name -> copyFile (records </> name) (copiedTo </> "records" </> name)
            readAttempt second key >>= (@?= Right view)
            admitUnder second dispatch >>= (@?= [IdentityMismatch FieldHost])
            admitUnder store dispatch >>= (@?= [])
    , testCase "a case that overruns its wall or output bound is a failed case and the attempt still closes" $
        withScene [("C", "hold"), ("D", "flood")] $ \scene -> do
            [_, _, c, d, _] <- pure (NonEmpty.toList (sceneCases scene))
            dispatch <- sceneDispatch scene False
            let bounded planned bounds expected = do
                    key <- attempt scene dispatch{dispatchRunBounds = bounds} (planned :| [])
                    view <- readAttempt (sceneStore scene) key >>= expectRight
                    viewFinished view @?= [(planned, expected)]
                    admitted <- verdict scene dispatch key >>= admittedOr
                    admittedResults admitted @?= [(planned, ResultFailed)]
                    assertNoWorkspaceIn (sceneScratch scene)
            -- a case that is held and never released is cut off at its wall bound, however slow the host is
            bounded c (StepBounds 3000000 1048576) (Ran WallOverrun NoSummary)
            -- a case that prints more than its output bound is cut off there
            bounded d (StepBounds 60000000 4096) (Ran OutputOverrun NoSummary)
    , testCase "an attempt that cannot be identified, housed or listed is refused and never runs a case" $
        withScene [("A", "observe")] $ \scene -> do
            let store = sceneStore scene
                state = sceneState scene
                records = sceneStoreRoot scene </> "records"
                supervise sweep dispatch = superviseAttempt store dispatch sweep (sceneExpected scene) (Selected (sceneCases scene))
                script name listed = writeFile (state </> name) (Text.unpack (Text.unlines listed))
            [a, b, c, d, e] <- pure (NonEmpty.toList (sceneCases scene))
            dispatch <- sceneDispatch scene False
            -- an identity that cannot be measured, or a sweep that cannot key a record, writes nothing
            missing <- either fail pure (mkAbsExe (state </> "missing"))
            supervise "f1" dispatch{dispatchSource = (state, ["missing.outcome"])} >>= assertBool "an unmeasurable source" . measureRefused
            supervise "f1" dispatch{dispatchOracle = (state, ["missing.txt"])} >>= assertBool "an unmeasurable oracle" . measureRefused
            supervise "f1" dispatch{dispatchProgram = missing} >>= assertBool "an unmeasurable program" . measureRefused
            supervise "f1" dispatch{dispatchTools = [("tool", missing)]} >>= assertBool "an unmeasurable tool" . measureRefused
            supervise "F 2" dispatch >>= assertBool "an unkeyable sweep" . keyRefused
            listDirectory records >>= (@?= [])
            -- a scratch parent that cannot hold a workspace leaves an opened journal that never closes
            writeFile (state </> "not-a-directory") "file"
            supervise "f3" dispatch{dispatchScratch = state </> "not-a-directory" </> "work"} >>= assertBool "an unhoused attempt" . housingRefused
            [housing] <- listAttempts store "f3" >>= expectRight
            housed <- readAttempt store housing >>= expectRight
            assertBool "the opening was recorded" (isJust (viewOpened housed))
            (viewCollected housed, viewClosed housed) @?= (Nothing, Nothing)
            -- a listing that fails, cannot be trusted or lacks a planned case runs nothing and still closes
            fresh <- measureIdentity store dispatch >>= expectRight
            forM_
                [ ("f4", writeFile (state </> "listing-fails") "", SuperviseListFailed (Exited 3), Nothing)
                , ("f5", script "listing" [probePath "A", "hostbootstrap-core.EvidenceProbe.\"B\""], SuperviseNameRefused KeyQuoteOrBackslash, Nothing)
                , ("f6", script "listing" (map probePath ["A", "B", "D", "E"]), SupervisePlannedNotCollected (c :| []), Just [a, b, d, e])
                ]
                $ \(sweep, prepare, fault, collected) -> do
                    prepare
                    supervise sweep dispatch >>= (@?= Left fault)
                    forM_ ["listing", "listing-fails"] $ \name -> do
                        present <- doesFileExist (state </> name)
                        when present (removeFile (state </> name))
                    [key] <- listAttempts store sweep >>= expectRight
                    view <- readAttempt store key >>= expectRight
                    (viewCollected view, viewClaimed view, viewFinished view, fmap fst (viewClosed view)) @?= (collected, [], [], Just Released)
                    refusalsOf (admitAttempt (sceneExpected scene) fresh view)
                        @?= [maybe NotCollected (const InventoryDiffers) collected, OmittedCases [a, b, c, d, e]]
            doesFileExist (state </> "A.seen") >>= assertBool "a case ran after its listing was refused" . not
            assertNoWorkspaceIn (sceneScratch scene)
    ]

-- Interruption and contention ----------------------------------------------------------------------

interruptionCases :: [TestTree]
interruptionCases =
    [ testCase "a hard-killed supervisor leaves a complete prefix and an unclosed attempt" $
        withScene [("C", "hold")] $ \scene -> do
            let store = sceneStore scene
                state = sceneState scene
            [a, b, c, _, _] <- pure (NonEmpty.toList (sceneCases scene))
            self <- getExecutablePath
            dispatch <- sceneDispatch scene False
            child <- spawnProcess self (superviseArguments scene "k1" "A,B,C" [])
            awaitReady child (state </> "C.ready")
                `finally` (terminateProcess child >> waitForProcess child >> writeFile (state </> "C.go") "go")
            [key] <- listAttempts store "k1" >>= expectRight
            view <- readAttempt store key >>= expectRight
            map fst (viewFinished view) @?= [a, b]
            sort (map fst (viewClaimed view)) @?= sort [a, b, c]
            viewClosed view @?= Nothing
            (refusalsOf <$> verdict scene dispatch key) >>= (@?= [NotClosed, OmittedCases [c]])
            let workspace = sceneScratch scene </> ("ws-" <> Text.unpack (attemptId key))
            doesDirectoryExist workspace >>= assertBool "the killed attempt's workspace was already gone"
            eventually "the dead attempt's liveness is released" ((== Dead) <$> attemptLiveness store (attemptId key))
            eventually "the abandoned workspace is released" ((== Released) <$> recoverWorkspace (evidenceProtectedStore store) (sceneScratch scene) (attemptId key))
            doesDirectoryExist workspace >>= assertBool "the workspace path remains" . not
            claimCase store (AttemptKey "k1" "ab12") c >>= (@?= Right (ClaimGranted (Claim "k1" 2 c "ab12")))
    , testCase "an exception inside a running attempt releases its workspace and its liveness and leaves the journal unclosed" $
        withScene [("C", "hold")] $ \scene -> do
            let store = sceneStore scene
                state = sceneState scene
            [a, b, c, _, _] <- pure (NonEmpty.toList (sceneCases scene))
            dispatch <- sceneDispatch scene False
            finished <- newEmptyMVar
            worker <- forkFinally (superviseAttempt store dispatch "x1" (sceneExpected scene) (Selected (sceneCases scene))) (putMVar finished)
            eventually "the held case is running" (doesFileExist (state </> "C.ready"))
                `finally` (killThread worker >> writeFile (state </> "C.go") "go")
            takeMVar finished >>= either (const (pure ())) (\outcome -> assertFailure ("the attempt was not interrupted: " <> show outcome))
            assertNoWorkspaceIn (sceneScratch scene)
            [key] <- listAttempts store "x1" >>= expectRight
            view <- readAttempt store key >>= expectRight
            (map fst (viewFinished view), sort (map fst (viewClaimed view)), viewClosed view) @?= ([a, b], sort [a, b, c], Nothing)
            attemptLiveness store (attemptId key) >>= (@?= Dead)
    , testCase "a workspace that could not be released is recorded as residue and refuses admission" $
        withScene [("C", "hold")] $ \scene -> do
            let store = sceneStore scene
                state = sceneState scene
                release = writeFile (state </> "C.go") "go"
            dispatch <- sceneDispatch scene False
            finished <- newEmptyMVar
            worker <- forkFinally (superviseAttempt store dispatch "x2" (sceneExpected scene) (Selected (sceneCases scene))) (putMVar finished)
            ( do
                    eventually "the held case is running" (doesFileExist (state </> "C.ready"))
                    [held] <- listAttempts store "x2" >>= expectRight
                    -- the record that owns the workspace is lost while the case runs
                    removeFile (recordFileOf scene ("workspace." <> Text.unpack (attemptId held)))
                )
                `onException` (killThread worker >> release)
            release
            key <- takeMVar finished >>= either (assertFailure . show) (either (assertFailure . show) pure)
            view <- readAttempt store key >>= expectRight
            residue <- maybe (assertFailure "the attempt was never closed") (pure . fst) (viewClosed view)
            assertBool "the lost release was recorded as released" (residue /= Released)
            (refusalsOf <$> verdict scene dispatch key) >>= (@?= [FinalizerResidue residue])
    , testCase "a supervisor killed at any moment leaves a journal that reads cleanly and is never admitted unless it closed" $
        withScene [] $ \scene -> do
            let store = sceneStore scene
            self <- getExecutablePath
            dispatch <- sceneDispatch scene False
            forM_ (zip [1 :: Int ..] [0, 400, 1000, 2000, 3500]) $ \(index, delay) -> do
                let sweep = "k" <> show index
                    label = "killed after " <> show delay <> "ms"
                child <- spawnProcess self (superviseArguments scene sweep "A,B" [])
                threadDelay (delay * 1000)
                terminateProcess child
                _ <- waitForProcess child
                attempts <- listAttempts store (Text.pack sweep) >>= expectRight
                assertBool label (length attempts <= 1)
                forM_ attempts $ \key -> do
                    view <- readAttempt store key >>= expectRight
                    outcome <- verdict scene dispatch key
                    case viewClosed view of
                        Nothing -> assertBool (label <> ": an unclosed attempt was admitted") (NotClosed `elem` refusalsOf outcome)
                        Just _ -> assertBool (label <> ": a closed attempt was refused as unclosed") (NotClosed `notElem` refusalsOf outcome)
                    eventually (label <> ": the liveness is released") ((== Dead) <$> attemptLiveness store (attemptId key))
                    eventually (label <> ": the workspace is released") ((== Released) <$> recoverWorkspace (evidenceProtectedStore store) (sceneScratch scene) (attemptId key))
            assertNoWorkspaceIn (sceneScratch scene)
    , testCase "two racing attempts own disjoint claims, journals and workspaces" $
        withScene [("A", "hold")] $ \scene -> do
            let store = sceneStore scene
                state = sceneState scene
                release = writeFile (state </> "A.go") "go"
            [a, b, c, d, e] <- pure (NonEmpty.toList (sceneCases scene))
            self <- getExecutablePath
            dispatch <- sceneDispatch scene False
            holder <- spawnProcess self (superviseArguments scene "r1" "A" [])
            -- the plan stops after a failure, and a case that a peer holds is declined without being one, so B to E still run
            stopping <- sceneDispatch scene True
            (first, second) <-
                ( do
                    awaitReady holder (state </> "A.ready")
                    [first] <- listAttempts store "r1" >>= expectRight
                    let owned = "ws-" <> Text.unpack (attemptId first)
                    listDirectory (sceneScratch scene) >>= (@?= [owned])
                    second <- superviseAttempt store stopping "r1" (sceneExpected scene) (Selected (sceneCases scene)) >>= expectRight
                    listDirectory (sceneScratch scene) >>= (@?= [owned])
                    pure (first, second)
                )
                    `onException` (terminateProcess holder >> waitForProcess holder >> release)
            release
            waitForProcess holder >>= (@?= ExitSuccess)
            assertBool "the attempts share a key" (first /= second)
            firstView <- readAttempt store first >>= expectRight
            secondView <- readAttempt store second >>= expectRight
            map fst (viewClaimed firstView) @?= [a]
            sort (map fst (viewClaimed secondView)) @?= sort [b, c, d, e]
            viewDeclined secondView @?= [(a, Contended (attemptId first))]
            map fst (viewFinished firstView) @?= [a]
            map fst (viewFinished secondView) @?= [b, c, d, e]
            firstAdmitted <- verdict scene dispatch first >>= admittedOr
            admittedResults firstAdmitted @?= [(a, ResultPassed)]
            secondAdmitted <- verdict scene dispatch second >>= admittedOr
            admittedResults secondAdmitted @?= [(name, ResultPassed) | name <- [b, c, d, e]]
            assertNoWorkspaceIn (sceneScratch scene)
    ]

-- Standing mutants --------------------------------------------------------------------------------

-- | The oracle project beside the production modules it builds.
evidenceCandidate :: FilePath -> Candidate
evidenceCandidate root =
    Candidate
        root
        ( [ ("core/hostbootstrap-core/src/HostBootstrap/Harness/Mutation.hs", "src/HostBootstrap/Harness/Mutation.hs")
          , ("core/hostbootstrap-core/src/HostBootstrap/Harness/Evidence.hs", "src/HostBootstrap/Harness/Evidence.hs")
          ]
            <> [(prefix <> name, name) | name <- ["cabal.project", "hostbootstrap-evidence-oracle.cabal", "test/Main.hs"]]
        )
  where
    prefix = "quality/mutation-controls/cores/evidence/"

shippedEvidenceIds :: [String]
shippedEvidenceIds = ["admit-omitted-case", "admit-printed-success", "admit-other-lane"]

standingCases :: [TestTree]
standingCases =
    [ testCase "every shipped evidence mutation definition parses and its line occurs once" $ do
        root <- checkoutRoot
        forM_ shippedEvidenceIds $ \name -> do
            spec <- loadMutation root name
            mutationId spec @?= Text.pack name
            assertBool (name <> " names a full case path") ("hostbootstrap-core." `Text.isPrefixOf` mutationCase spec)
            assertBool (name <> " names a staged source") (Text.unpack (mutationSource spec) `elem` map fst (candidateFiles (evidenceCandidate root)))
            bytes <- ByteString.readFile (root </> Text.unpack (mutationSource spec))
            source <- either (assertFailure . show) pure (TextEncoding.decodeUtf8' bytes)
            assertEqual name (Right ()) (() <$ applyLineEdit spec source)
    , standing "an admission that ignores an omitted case is killed through the executor" "admit-omitted-case"
    , standing "an admission that reads a printed success without the exit is killed through the executor" "admit-printed-success"
    , standing "an admission that ignores the lane is killed through the executor" "admit-other-lane"
    ]
  where
    standing label name =
        testCase label $ runShipped (StepBounds 60000000 1048576) evidenceCandidate id name >>= (@?= Killed)

-- The probe -------------------------------------------------------------------------------------

-- | The five cases of the probe suite, in their reviewed order.
probeNames :: [String]
probeNames = ["A", "B", "C", "D", "E"]

probePath :: String -> Text
probePath name = "hostbootstrap-core.EvidenceProbe." <> Text.pack name

{- | The probe is this executable. In @suite@ mode it is a five-case tasty suite whose cases do what
the state directory says. In @supervise@ mode it is a supervisor that runs that suite as its program,
so a case can be held while the supervisor is killed or raced; its plan is a comma-separated list of
cases, or @*@ for one whole attempt. The source it measures is the five outcome files, its oracle is
one file and its tool is one file of the state directory.
-}
runEvidenceProbe :: [String] -> IO ()
runEvidenceProbe mode = case mode of
    "suite" : state : tastyArguments -> runProbeSuite state tastyArguments
    "supervise" : storeRoot : scratch : state : sweep : plan : options ->
        runProbeSupervisor storeRoot scratch state (Text.pack sweep) plan (options == ["stop-after-failure"])
    _ -> hPutStrLn stderr ("unrecognized probe: " <> show mode) >> exitWith (ExitFailure 97)

-- | The dispatch the probe supervisor and this spec share.
probeDispatch :: FilePath -> FilePath -> Bool -> IO Dispatch
probeDispatch scratch state stopAfterFailure = do
    program <- getExecutablePath >>= either fail pure . mkAbsExe
    tool <- either fail pure (mkAbsExe (state </> "tool"))
    pure
        Dispatch
            { dispatchLane = TastyLane "evidence-probe"
            , dispatchProgram = program
            , dispatchPrefix = ["--hostbootstrap-evidence-probe", "suite", state]
            , dispatchScratch = scratch
            , dispatchSource = (state, [name <.> "outcome" | name <- probeNames])
            , dispatchOracle = (state, ["oracle.txt"])
            , dispatchTools = [("tool", tool)]
            , dispatchListBounds = StepBounds 300000000 1048576
            , dispatchRunBounds = StepBounds 300000000 1048576
            , dispatchStopAfterFailure = stopAfterFailure
            }

runProbeSupervisor :: FilePath -> FilePath -> FilePath -> Text -> String -> Bool -> IO ()
runProbeSupervisor storeRoot scratch state sweep plan stopAfterFailure = do
    store <- openEvidenceStore [scratch] storeRoot >>= either (die . show) pure
    dispatch <- probeDispatch scratch state stopAfterFailure
    cases <- either (die . show) pure (traverse (mkCaseKey . probePath) probeNames)
    expected <- either (die . show) pure (mkExpected [(name, []) | name <- cases])
    scope <- case plan of
        "*" -> pure Whole
        _ -> do
            planned <- either (die . show) pure (traverse (mkCaseKey . probePath . Text.unpack) (Text.splitOn "," (Text.pack plan)))
            maybe (die "an empty plan") (pure . Selected) (NonEmpty.nonEmpty planned)
    superviseAttempt store dispatch sweep expected scope >>= either (die . show) (const (pure ()))

readState :: FilePath -> IO String
readState path = Text.unpack . Text.strip . TextEncoding.decodeUtf8Lenient <$> ByteString.readFile path

{- | Run the probe's tasty tree. A listing can be scripted: a @listing-fails@ file of the state
directory ends it with status 3, a @listing@ file is printed in place of the tree's own names, a
@listing-chatter@ file makes it print a line on standard error first, and a @hold-list@ file holds it
as @list.ready@ and @list.go@ do for a case. Every run that is not a listing
appends the arguments it was given to a @runs@ file, so a spec can see whether a run was filtered.
After a run that selects cases, a @trailer@ file is printed as the last line, so a case that failed
can end its output with the text of a success.
-}
runProbeSuite :: FilePath -> [String] -> IO ()
runProbeSuite state arguments = do
    let listing = "--list-tests" `elem` arguments
        scripted name = (listing &&) <$> doesFileExist (state </> name)
    failing <- scripted "listing-fails"
    when failing (exitWith (ExitFailure 3))
    replaced <- scripted "listing"
    when replaced (readState (state </> "listing") >>= putStrLn >> exitWith ExitSuccess)
    noisy <- scripted "listing-chatter"
    when noisy (hPutStrLn stderr "a diagnostic the listing printed")
    held <- scripted "hold-list"
    when held (void (holdAt state "list"))
    unless listing (ByteString.appendFile (state </> "runs") (TextEncoding.encodeUtf8 (Text.pack (show arguments <> "\n"))))
    outcome <- try (withArgs arguments (defaultMain (probeTree state)))
    unless listing $ do
        let trailer = state </> "trailer"
        present <- doesFileExist trailer
        when present (readState trailer >>= putStrLn)
    either exitWith pure outcome

probeTree :: FilePath -> TestTree
probeTree state =
    testGroup "hostbootstrap-core" [testGroup "EvidenceProbe" [testCase name (behave state name) | name <- probeNames]]

-- | What one probe case does: whatever its outcome file in the state directory says.
behave :: FilePath -> String -> IO ()
behave state name = do
    outcome <- readState (state </> name <.> "outcome")
    case outcome of
        "pass" -> pure ()
        "fail" -> assertFailure "this case is set to fail"
        "forge" -> forge
        "flood" -> putStrLn (replicate 8192 'x')
        "chatter" -> hPutStrLn stderr "a diagnostic the case printed"
        "observe" -> do
            here <- getCurrentDirectory
            environment <- getEnvironment
            writeFile (state </> name <.> "seen") (show (here, environment))
        "hold" -> holdAt state name >>= \released -> unless released (assertFailure "the held case was never released")
        other -> assertFailure ("unknown outcome " <> show other)

-- | Announce a hold as @NAME.ready@ and wait for @NAME.go@, for as long as a loaded host might need; whether it was released.
holdAt :: FilePath -> String -> IO Bool
holdAt state name = do
    writeFile (state </> name <.> "ready") "ready"
    go (12000 :: Int)
  where
    go 0 = pure False
    go remaining = do
        released <- doesFileExist (state </> name <.> "go")
        if released then pure True else threadDelay 10000 >> go (remaining - 1)

-- | Print text shaped like the supervisor's own records and a success summary, then pass.
forge :: IO ()
forge = do
    here <- getCurrentDirectory
    name <- either (assertFailure . show) pure (mkCaseKey (probePath "E"))
    let owner = Text.pack (drop 3 (takeFileName here))
        printed value = putStrLn (Text.unpack (TextEncoding.decodeUtf8Lenient (LazyByteString.toStrict (encode value))))
    printed (Entry (AttemptKey "s1" owner) 0 (Finished name passedRun))
    printed (Claim "s1" 9 name owner)
    putStrLn "All 5 tests passed (0.00s)"
