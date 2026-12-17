{-# LANGUAGE OverloadedStrings #-}

{- | Repair and resume, on values and against real processes.

The standing of a sweep and the choice of what runs next are pure decisions on journals, so each rule of
the repair order is checked on values: the observed failures first, the cases that never ran second, a
clean sweep before the one whole confirmation, results of other revisions kept as progress and never as
a verdict, and the receipts of another obligation set aside. Every claim about a record, a kill, a live
peer, a reclaimed workspace or the whole sequence is made against the real thing: the journals are
written through the protected store by supervisors that run this suite's own executable as the
five-case probe of "RunEvidenceSpec", which is killed, held and raced as a separate process. The
standing mutants are the files under @quality/mutation-controls@.
-}
module ResumeSelectionSpec (
    tests,
) where

import Control.Concurrent (forkIO)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Exception (finally, onException)
import Control.Monad (forM_, replicateM, void)
import qualified Data.ByteString as ByteString
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.List (isPrefixOf, nub, sort, sortOn)
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Expect (expectRight)
import HostBootstrap.Harness.Evidence
import HostBootstrap.Harness.Evidence.Store
import HostBootstrap.Harness.Evidence.Supervise
import HostBootstrap.Harness.Mutation (CleanupObservation (..), MutationOutcome (..), StepEnd (..), Summary (..), applyLineEdit, mutationCase, mutationId, mutationSource)
import HostBootstrap.Harness.Mutation.Run (Candidate (..))
import HostBootstrap.Harness.Resume
import HostBootstrap.Harness.Supervised (StepBounds (..))
import MutationExecutionSpec (assertNoWorkspaceIn, checkoutRoot, loadMutation, runShipped)
import RunEvidenceSpec (
    Scene (..),
    admittedOr,
    awaitReady,
    eventually,
    probePath,
    recordFileOf,
    refusalsOf,
    reviewedCases,
    sceneDispatch,
    superviseArguments,
    sweepOne,
    verdict,
    whileEdited,
    withScene,
 )
import System.Directory (copyFile, createDirectory, doesDirectoryExist, doesFileExist, listDirectory, removeDirectory, removeDirectoryRecursive, removeFile, renameDirectory)
import System.Environment (getExecutablePath)
import System.FilePath (takeDirectory, (<.>), (</>))
import System.IO.Error (catchIOError)
import System.Process (ProcessHandle, spawnProcess, terminateProcess, waitForProcess)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
    testGroup
        "ResumeSelectionSpec"
        [ testGroup "selection on values" selectionCases
        , testGroup "obligations and revisions on values" revisionCases
        , testGroup "repair and resume against real processes" repairCases
        , testGroup "standing mutants" standingCases
        ]

-- Values ----------------------------------------------------------------------------------------

-- | What is measured now, and what an earlier revision measured: the same obligation, other source.
current, earlier :: Identity
current = Identity (TastyLane "core") (Host "linux" "x86_64" "store one") "build one" "source one" "oracle one" [("ghc", "ghc one")]
earlier = current{idSource = "source zero"}

-- | The sweep every journal below belongs to.
sweep :: Text
sweep = "s1"

-- | What one attempt did with one case. A held case was claimed and never finished; a declined case was never claimed.
data Did = Passes | Fails | Holds | Declines
    deriving (Eq, Show)

{- | The journal of one attempt that planned these cases, claimed each at the given generation and did
what is said. It closed unless it still holds a case.
-}
journal :: Identity -> Expected -> Text -> NonEmpty (CaseKey, Int, Did) -> AttemptView
journal identity expected name steps =
    AttemptView
        { viewKey = AttemptKey sweep name
        , viewOpened = Just (identity, expected, Selected (NonEmpty.map (\(planned, _, _) -> planned) steps))
        , viewCollected = Just (expectedCases expected)
        , viewClaimed = [(planned, generation) | (planned, generation, did) <- listed, did /= Declines]
        , viewFinished = [(planned, ran did) | (planned, _, did) <- listed, did `elem` [Passes, Fails]]
        , viewDeclined = [(planned, AfterFailure) | (planned, _, Declines) <- listed]
        , viewWholeRan = Nothing
        , viewClosed = if any (\(_, _, did) -> did == Holds) listed then Nothing else Just (Released, idBuild identity)
        }
  where
    listed = NonEmpty.toList steps
    ran did = if did == Passes then Ran (Exited 0) (AllPassed 1) else Ran (Exited 1) (SomeFailed 1 1)

-- | One attempt that claimed each of the cases at generation 1 and passed them all.
passing :: Identity -> Expected -> Text -> [CaseKey] -> IO AttemptView
passing identity expected name names = case NonEmpty.nonEmpty names of
    Just planned -> pure (journal identity expected name (NonEmpty.map (\one -> (one, 1, Passes)) planned))
    Nothing -> assertFailure "an attempt over no case"

-- | The journal of one whole attempt: one unfiltered process over the whole reviewed inventory.
wholeJournal :: Identity -> Expected -> Text -> Ran -> AttemptView
wholeJournal identity expected name ran =
    AttemptView
        { viewKey = AttemptKey sweep name
        , viewOpened = Just (identity, expected, Whole)
        , viewCollected = Just (expectedCases expected)
        , viewClaimed = []
        , viewFinished = []
        , viewDeclined = []
        , viewWholeRan = Just ran
        , viewClosed = Just (Released, idBuild identity)
        }

cleanRun :: Ran
cleanRun = Ran (Exited 0) (AllPassed 5)

-- | The sweep of these attempts, each with the liveness of its owner, read under the identity measured now.
sweepOf :: Identity -> Expected -> [(AttemptView, Liveness)] -> SweepView
sweepOf fresh expected attempts = foldSweep fresh expected [(viewKey view, liveness, Right view) | (view, liveness) <- attempts]

standing :: SweepView -> [CaseState]
standing = map snd . viewInventory

-- | Why each attempt was set aside: the fields that differ, or the damage.
setAside :: SweepView -> [(AttemptKey, Either [Field] Unreadable)]
setAside view = [(key, either (Left . NonEmpty.toList) Right why) | Excluded key why <- viewExcluded view]

-- | The reviewed inventory over the cases named, each needing the cases paired with it.
expectedWith :: [CaseKey] -> [(CaseKey, CaseKey)] -> IO Expected
expectedWith names needs = expectRight (mkExpected [(name, [need | (later, need) <- needs, later == name]) | name <- names])

-- | The five reviewed cases and the inventory in which none of them needs another.
reviewedFive :: IO ([CaseKey], Expected)
reviewedFive = do
    names <- NonEmpty.toList <$> reviewedCases
    expected <- expectedWith names []
    pure (names, expected)

-- | The verdict a view holds, or a failure naming what it holds instead.
verdictOf :: SweepView -> IO FullRunVerdict
verdictOf view = case viewConfirmation view of
    Confirmed found -> pure found
    other -> assertFailure ("the whole run was not confirmed: " <> show other)

selectionCases :: [TestTree]
selectionCases =
    [ testCase "after A and B pass and C fails only C is selected" $ do
        ([a, b, c, d, e], expected) <- reviewedFive
        let first = journal current expected "a1" ((a, 1, Passes) :| [(b, 1, Passes), (c, 1, Fails), (d, 0, Declines), (e, 0, Declines)])
            view = sweepOf current expected [(first, Dead)]
        standing view @?= [Passed Current, Passed Current, Failed, Unrun, Unrun]
        selectNext view @?= RepairFailed (c :| [])
        (viewExcluded view, viewRemoved view, viewConfirmation view) @?= ([], [], NotConfirmed)
    , testCase "once C passes D and E are selected in inventory order" $ do
        ([a, b, c, d, e], expected) <- reviewedFive
        let first = journal earlier expected "a1" ((a, 1, Passes) :| [(b, 1, Passes), (c, 1, Fails), (d, 0, Declines), (e, 0, Declines)])
            repair = journal current expected "a2" ((c, 2, Passes) :| [])
            view = sweepOf current expected [(first, Dead), (repair, Dead)]
        -- the passes of A and B were observed under another revision: progress, kept and labelled
        standing view @?= [Passed Earlier, Passed Earlier, Passed Current, Unrun, Unrun]
        selectNext view @?= ResumeUnrun (d :| [e])
        -- the standing is the same whichever attempt is read first
        sweepOf current expected [(repair, Dead), (first, Dead)] @?= view
    , testCase "multiple failures are repaired together before any unrun case" $ do
        ([a, b, c, _, _], expected) <- reviewedFive
        let first = journal current expected "a1" ((a, 1, Passes) :| [(b, 1, Fails), (c, 1, Fails)])
            view = sweepOf current expected [(first, Dead)]
        standing view @?= [Passed Current, Failed, Failed, Unrun, Unrun]
        selectNext view @?= RepairFailed (b :| [c])
    , testCase "a failed D is selected before the unrun E" $ do
        ([a, b, c, d, e], expected) <- reviewedFive
        let first = journal current expected "a1" ((a, 1, Passes) :| [(b, 1, Passes), (c, 1, Passes), (d, 1, Fails), (e, 0, Declines)])
            again = journal current expected "a2" ((d, 2, Fails) :| [])
            repair = journal current expected "a2" ((d, 2, Passes) :| [])
        selectNext (sweepOf current expected [(first, Dead)]) @?= RepairFailed (d :| [])
        -- a repair that fails again is still the failure, and the repair that passes leaves only E
        selectNext (sweepOf current expected [(first, Dead), (again, Dead)]) @?= RepairFailed (d :| [])
        selectNext (sweepOf current expected [(first, Dead), (repair, Dead)]) @?= ResumeUnrun (e :| [])
    , testCase "a case recorded twice stands as a pass only when it passed both times" $ do
        ([a, b, c, d, e], expected) <- reviewedFive
        let first = journal current expected "a1" ((a, 1, Passes) :| [(b, 1, Passes), (c, 1, Passes), (d, 1, Passes), (e, 1, Passes)])
            twice runs = first{viewFinished = [(name, ran) | (name, ran) <- viewFinished first, name /= c] <> [(c, ran) | ran <- runs]}
            passed = Ran (Exited 0) (AllPassed 1)
            failed = Ran (Exited 1) (SomeFailed 1 1)
            stands runs = standing (sweepOf current expected [(twice runs, Dead)])
        stands [passed, passed] @?= replicate 5 (Passed Current)
        forM_ [[passed, failed], [failed, passed], [failed, failed]] $ \runs ->
            stands runs @?= [Passed Current, Passed Current, Failed, Passed Current, Passed Current]
    , testCase "an unrun case behind an unpassed prerequisite is not selected" $ do
        (names@[a, b, c, d, e], _) <- reviewedFive
        expected <- expectedWith names [(d, c), (e, d)]
        let two = journal current expected "a1" ((a, 1, Passes) :| [(b, 1, Passes)])
            owner = AttemptKey sweep "a2"
            withC did liveness = sweepOf current expected [(two, Dead), (journal current expected "a2" ((c, 1, did) :| []), liveness)]
        standing (sweepOf current expected [(two, Dead)]) @?= [Passed Current, Passed Current, Unrun, Blocked (c :| []), Blocked (d :| [])]
        selectNext (sweepOf current expected [(two, Dead)]) @?= ResumeUnrun (c :| [])
        -- an interrupted C is outstanding and still ahead of D and E
        standing (withC Holds Dead) @?= [Passed Current, Passed Current, Interrupted owner, Blocked (c :| []), Blocked (d :| [])]
        selectNext (withC Holds Dead) @?= ResumeUnrun (c :| [])
        -- a failed C is repaired first; a live C is awaited, and nothing behind it is started
        selectNext (withC Fails Dead) @?= RepairFailed (c :| [])
        standing (withC Holds Alive) @?= [Passed Current, Passed Current, InFlight owner, Blocked (c :| []), Blocked (d :| [])]
        selectNext (withC Holds Alive) @?= WaitForPeers (owner :| [])
        -- once C passes D is next, and E stays behind D
        standing (withC Passes Dead) @?= [Passed Current, Passed Current, Passed Current, Unrun, Blocked (d :| [])]
        selectNext (withC Passes Dead) @?= ResumeUnrun (d :| [])
    , testCase "a case held by a peer that cannot be probed is a case held by a live peer" $ do
        ([a, b, c, d, e], expected) <- reviewedFive
        let peer = AttemptKey sweep "a2"
            first = journal current expected "a1" ((a, 1, Passes) :| [(b, 1, Passes), (c, 1, Passes)])
            holding liveness = sweepOf current expected [(first, Dead), (journal current expected "a2" ((d, 1, Holds) :| []), liveness)]
        standing (holding Alive) @?= [Passed Current, Passed Current, Passed Current, InFlight peer, Unrun]
        standing (holding Unknown) @?= standing (holding Alive)
        standing (holding Dead) @?= [Passed Current, Passed Current, Passed Current, Interrupted peer, Unrun]
        selectNext (holding Alive) @?= ResumeUnrun (e :| [])
        selectNext (holding Unknown) @?= ResumeUnrun (e :| [])
        selectNext (holding Dead) @?= ResumeUnrun (d :| [e])
        -- with nothing else outstanding the sweep waits, once, for the peer that holds two cases
        let both = journal current expected "a2" ((d, 1, Holds) :| [(e, 1, Holds)])
        forM_ [Alive, Unknown] $ \liveness ->
            selectNext (sweepOf current expected [(first, Dead), (both, liveness)]) @?= WaitForPeers (peer :| [])
        -- the claim granted last decides: a pass is superseded by a peer that has taken the case again
        let again = journal current expected "a3" ((a, 2, Holds) :| [])
            another = AttemptKey sweep "a3"
        standing (sweepOf current expected [(first, Dead), (again, Alive)]) @?= [InFlight another, Passed Current, Passed Current, Unrun, Unrun]
        -- two peers are each awaited once, in the order of the cases they hold
        selectNext (sweepOf current expected [(first, Dead), (both, Alive), (again, Alive)]) @?= WaitForPeers (another :| [peer])
    , testCase "a clean sweep authorizes one whole confirmation and no sooner" $ do
        (names, expected) <- reviewedFive
        done <- passing current expected "a1" names
        selectNext (sweepOf current expected [(done, Dead)]) @?= ConfirmFull
        -- passes of another revision are progress, so a sweep made of them is clean as well
        stale <- passing earlier expected "a1" names
        selectNext (sweepOf current expected [(stale, Dead)]) @?= ConfirmFull
        -- whichever case is spoiled, and however, the confirmation waits for it
        forM_ (zip [0 :: Int ..] names) $ \(index, spoiled) -> do
            rest <- passing current expected "a1" [name | (position, name) <- zip [0 ..] names, position /= index]
            let retry did = journal current expected "a2" ((spoiled, 2, did) :| [])
                after did liveness = selectNext (sweepOf current expected [(rest, Dead), (retry did, liveness)])
                label = show spoiled
            assertEqual label (ResumeUnrun (spoiled :| [])) (selectNext (sweepOf current expected [(rest, Dead)]))
            assertEqual label (RepairFailed (spoiled :| [])) (after Fails Dead)
            assertEqual label (ResumeUnrun (spoiled :| [])) (after Holds Dead)
            assertEqual label (WaitForPeers (AttemptKey sweep "a2" :| [])) (after Holds Alive)
            assertEqual label ConfirmFull (after Passes Dead)
    , testCase "an admitted confirmation completes the sweep, a clean initial full run included" $ do
        (names, expected) <- reviewedFive
        let initial = sweepOf current expected [(wholeJournal current expected "w1" cleanRun, Dead)]
            key = AttemptKey sweep "w1"
        -- a clean initial full run needs no case run before it, and runs no case of its own
        standing initial @?= replicate 5 Unrun
        found <- verdictOf initial
        verdictAttempt found @?= key
        selectNext initial @?= Complete found
        -- the same confirmation after a sweep that passed case by case
        done <- passing current expected "a1" names
        let afterSweep = sweepOf current expected [(done, Dead), (wholeJournal current expected "w1" cleanRun, Dead)]
        confirmed <- verdictOf afterSweep
        verdictAttempt confirmed @?= key
        selectNext afterSweep @?= Complete confirmed
        -- every whole run is judged by the one process that it ran
        forM_ [Ran (Exited 0) (AllPassed 4), Ran (Exited 1) (AllPassed 5), Ran (Exited 0) NoSummary, Ran WallOverrun NoSummary] $ \ran ->
            viewConfirmation (sweepOf current expected [(wholeJournal current expected "w1" ran, Dead)]) @?= ConfirmationFailed key
    , testCase "a failed confirmation is reviewed until the revision changes" $ do
        (names@[_, _, c, _, _], expected) <- reviewedFive
        done <- passing current expected "a1" names
        let key = AttemptKey sweep "w1"
            failing ran fresh = sweepOf fresh expected [(done, Dead), (wholeJournal current expected "w1" ran, Dead)]
            fails = journal current expected "a2" ((c, 2, Fails) :| [])
        forM_ [Ran (Exited 1) (SomeFailed 2 5), Ran (Exited 0) (AllPassed 4), Ran (Exited 0) NoSummary, Ran WallOverrun NoSummary, Ran (Exited 1) (AllPassed 5)] $ \ran -> do
            let view = failing ran current
            viewConfirmation view @?= ConfirmationFailed key
            selectNext view @?= ReviewFailedConfirmation key
            -- a case that is observed to fail is repaired before a failed confirmation is reviewed
            selectNext (sweepOf current expected [(done, Dead), (wholeJournal current expected "w1" ran, Dead), (fails, Dead)]) @?= RepairFailed (c :| [])
            -- the review ends when the revision changes: the earlier passes make a fresh confirmation the next work
            let changed = failing ran current{idSource = "source two"}
            (viewConfirmation changed, selectNext changed) @?= (NotConfirmed, ConfirmFull)
            let rebuilt = failing ran current{idBuild = "build two"}
            (viewConfirmation rebuilt, selectNext rebuilt) @?= (NotConfirmed, ConfirmFull)
    , testCase "a whole run that is still running is awaited and one that died counts for nothing" $ do
        (names, expected) <- reviewedFive
        done <- passing current expected "a1" names
        let key = AttemptKey sweep "w1"
            running = (wholeJournal current expected "w1" cleanRun){viewWholeRan = Nothing, viewClosed = Nothing}
            reclaimedRun = (wholeJournal current expected "w1" cleanRun){viewWholeRan = Nothing, viewClosed = Just (Released, "")}
        -- while it runs nothing else is started, even with cases outstanding
        forM_ [Alive, Unknown] $ \liveness -> do
            viewConfirmation (sweepOf current expected [(done, Dead), (running, liveness)]) @?= ConfirmationLive key
            selectNext (sweepOf current expected [(done, Dead), (running, liveness)]) @?= WaitForPeers (key :| [])
            selectNext (sweepOf current expected [(running, liveness)]) @?= WaitForPeers (key :| [])
        -- an attempt that has closed is not awaited, whatever its owner is doing
        viewConfirmation (sweepOf current expected [(done, Dead), (reclaimedRun, Alive)]) @?= NotConfirmed
        -- a run that began against another source or build can no longer confirm this revision, so it is not awaited
        forM_ [current{idSource = "source two"}, current{idBuild = "build two"}] $ \changed -> do
            let view = sweepOf changed expected [(done, Dead), (running, Alive)]
            (viewConfirmation view, selectNext view) @?= (NotConfirmed, ConfirmFull)
        -- once its owner is gone it has confirmed nothing, whether or not a reclaimer closed it
        forM_ [running, reclaimedRun] $ \abandoned -> do
            viewConfirmation (sweepOf current expected [(done, Dead), (abandoned, Dead)]) @?= NotConfirmed
            selectNext (sweepOf current expected [(done, Dead), (abandoned, Dead)]) @?= ConfirmFull
    , testCase "when the whole runs of this revision disagree a confirmed one outranks a live one and a live one a failed one" $ do
        (names, expected) <- reviewedFive
        done <- passing current expected "a1" names
        let failed = (wholeJournal current expected "w1" (Ran (Exited 1) (SomeFailed 1 5)), Dead)
            live = ((wholeJournal current expected "w2" cleanRun){viewWholeRan = Nothing, viewClosed = Nothing}, Alive)
            clean = (wholeJournal current expected "w3" cleanRun, Dead)
            selected attempts = selectNext (sweepOf current expected ((done, Dead) : attempts))
        confirmed <- verdictOf (sweepOf current expected [(done, Dead), clean])
        -- a failed run is reviewed, and a run that is still going is awaited before it
        selected [failed] @?= ReviewFailedConfirmation (AttemptKey sweep "w1")
        forM_ [[failed, live], [live, failed]] $ \attempts ->
            selected attempts @?= WaitForPeers (AttemptKey sweep "w2" :| [])
        -- an admitted confirmation completes the sweep, however the others stand
        forM_ [[failed, clean], [clean, failed], [live, clean], [clean, live], [failed, live, clean]] $ \attempts ->
            selected attempts @?= Complete confirmed
    , testCase "selection is total, deterministic and ordered over every assignment of five cases" $ do
        (names, flat) <- reviewedFive
        let before name = [need | (later, need) <- zip (drop 1 names) names, later == name]
        length (replicateM 5 [minBound .. maxBound :: Behaviour]) @?= 7776
        chained <- expectedWith names (zip (drop 1 names) names)
        forM_ [(flat, const []), (chained, before)] $ \(expected, needs) ->
            forM_ (replicateM 5 [minBound .. maxBound]) $ \behaviours -> do
                let assignment = zip names behaviours
                    attempts = realise expected assignment
                    view = sweepOf current expected attempts
                    states = modelled needs assignment
                    label = show behaviours
                    selection = selectNext view
                assertEqual label states (viewInventory view)
                assertEqual label (orderedSelection states) selection
                -- the order in which the attempts are read changes nothing
                assertEqual label view (sweepOf current expected (reverse attempts))
                -- nothing is confirmed while any case has not passed, and every other state selects something
                assertBool label (selection /= ConfirmFull || all (isPassedState . snd) states)
                assertBool label (selection == ConfirmFull || not (all (isPassedState . snd) states))
    ]

-- | What one case did, in the one journal that answers for it.
data Behaviour = Untouched | Running | Abandoned | Succeeded | Broke | SucceededEarlier
    deriving (Eq, Show, Enum, Bounded)

{- | The journals that realise an assignment of behaviours: a live peer, a dead peer, a dead attempt of
this revision and a dead attempt of an earlier one. Each case is claimed by at most one of them.
-}
realise :: Expected -> [(CaseKey, Behaviour)] -> [(AttemptView, Liveness)]
realise expected assignment =
    [ (journal identity expected owner steps, liveness)
    | (owner, identity, liveness, did) <- owners
    , Just steps <- [NonEmpty.nonEmpty [(name, 1, done) | (name, behaviour) <- assignment, Just done <- [did behaviour]]]
    ]
  where
    owners :: [(Text, Identity, Liveness, Behaviour -> Maybe Did)]
    owners =
        [ ("p1", current, Alive, \behaviour -> if behaviour == Running then Just Holds else Nothing)
        , ("q1", current, Dead, \behaviour -> if behaviour == Abandoned then Just Holds else Nothing)
        , ("r1", current, Dead, \behaviour -> lookup behaviour [(Succeeded, Passes), (Broke, Fails)])
        , ("o1", earlier, Dead, \behaviour -> if behaviour == SucceededEarlier then Just Passes else Nothing)
        ]

{- | Where each case should stand, from the behaviours alone and the prerequisites the inventory names,
without the fold that is under test.
-}
modelled :: (CaseKey -> [CaseKey]) -> [(CaseKey, Behaviour)] -> [(CaseKey, CaseState)]
modelled needs = go Set.empty
  where
    go _ [] = []
    go passed ((name, behaviour) : rest) = (name, state) : go (if behaviour `elem` [Succeeded, SucceededEarlier] then Set.insert name passed else passed) rest
      where
        idle unstarted = maybe unstarted Blocked (NonEmpty.nonEmpty (filter (`Set.notMember` passed) (needs name)))
        state = case behaviour of
            Untouched -> idle Unrun
            Abandoned -> idle (Interrupted (AttemptKey sweep "q1"))
            Running -> InFlight (AttemptKey sweep "p1")
            Succeeded -> Passed Current
            SucceededEarlier -> Passed Earlier
            Broke -> Failed

-- | The selection the repair order calls for from the standing of every case.
orderedSelection :: [(CaseKey, CaseState)] -> Selection
orderedSelection states = case (named (== Failed), named startable, nub [peer | (_, InFlight peer) <- states]) of
    (Just failed, _, _) -> RepairFailed failed
    (_, Just ready, _) -> ResumeUnrun ready
    (_, _, peer : peers) -> WaitForPeers (peer :| peers)
    _ -> ConfirmFull
  where
    named wanted = NonEmpty.nonEmpty [name | (name, state) <- states, wanted state]
    startable state = case state of
        Unrun -> True
        Interrupted _ -> True
        _ -> False

isPassedState :: CaseState -> Bool
isPassedState state = case state of
    Passed _ -> True
    _ -> False

-- Obligations and revisions ----------------------------------------------------------------------

revisionCases :: [TestTree]
revisionCases =
    [ testCase "receipts of another lane, host, oracle or tools are excluded, listed and never combined" $ do
        (names@[a, b, c, d, e], expected) <- reviewedFive
        let differing =
                [ ("lane", current{idLane = TastyLane "demo"}, [FieldLane])
                , ("host", current{idHost = (idHost current){hostStore = "store two"}}, [FieldHost])
                , ("oracle", current{idOracle = "oracle two"}, [FieldOracle])
                , ("tools", current{idTools = []}, [FieldTools])
                , ("all four", Identity (TastyLane "demo") (Host "os" "arch" "store") "build one" "source one" "oracle two" [], [FieldLane, FieldHost, FieldOracle, FieldTools])
                ]
        forM_ differing $ \(label, identity, fields) -> do
            stranger <- passing identity expected "x1" names
            let view = sweepOf current expected [(stranger, Dead)]
            assertEqual label [(AttemptKey sweep "x1", Left fields)] (setAside view)
            assertEqual label (replicate 5 Unrun) (standing view)
            assertEqual label (ResumeUnrun (a :| [b, c, d, e])) (selectNext view)
        -- each lane keeps its own passes: together they would be a clean sweep that nobody ran
        home <- passing current expected "x1" [a, b, c]
        away <- passing current{idLane = TastyLane "demo"} expected "x2" [d, e]
        let here = sweepOf current expected [(home, Dead), (away, Dead)]
            there = sweepOf current{idLane = TastyLane "demo"} expected [(home, Dead), (away, Dead)]
        standing here @?= [Passed Current, Passed Current, Passed Current, Unrun, Unrun]
        (setAside here, selectNext here) @?= ([(AttemptKey sweep "x2", Left [FieldLane])], ResumeUnrun (d :| [e]))
        standing there @?= [Unrun, Unrun, Unrun, Passed Current, Passed Current]
        (setAside there, selectNext there) @?= ([(AttemptKey sweep "x1", Left [FieldLane])], ResumeUnrun (a :| [b, c]))
        -- a journal that cannot be read, or that was never opened, is listed and is never a pass
        let unopened = home{viewKey = AttemptKey sweep "x3", viewOpened = Nothing}
            damaged = foldSweep current expected [(AttemptKey sweep "x0", Dead, Left UnreadableRecord), (AttemptKey sweep "x3", Dead, Right unopened), (AttemptKey sweep "x1", Dead, Right home)]
        setAside damaged @?= [(AttemptKey sweep "x0", Right UnreadableRecord), (AttemptKey sweep "x3", Right (UnreadableOrder (EntryGap 0)))]
        standing damaged @?= [Passed Current, Passed Current, Passed Current, Unrun, Unrun]
    , testCase "attempts are read in the order of their keys, and equal generations go to the later key" $ do
        ([_, _, c, _, _], expected) <- reviewedFive
        -- the attempts that are set aside are listed by key, whichever order they were given
        let damaged name = (AttemptKey sweep name, Dead, Left UnreadableRecord)
            listed = foldSweep current expected [damaged "x3", damaged "x1", damaged "x2"]
        map (\(Excluded key _) -> attemptId key) (viewExcluded listed) @?= ["x1", "x2", "x3"]
        -- one store never grants a generation twice, so the rule for a tie is pinned on values: the later key's claim stands
        let passed = (journal current expected "a1" ((c, 1, Passes) :| []), Dead)
            failed = (journal current expected "a2" ((c, 1, Fails) :| []), Dead)
        forM_ [[passed, failed], [failed, passed]] $ \attempts ->
            standing (sweepOf current expected attempts) @?= [Unrun, Unrun, Failed, Unrun, Unrun]
    , testCase "results from several revisions give progress but no verdict" $ do
        (names@[a, b, c, d, e], expected) <- reviewedFive
        let revision number = current{idSource = "source " <> number}
        first <- passing (revision "1") expected "a1" [a, b]
        second <- passing (revision "2") expected "a2" [c, d]
        third <- passing (revision "3") expected "a3" [e]
        let progress = sweepOf (revision "3") expected [(first, Dead), (second, Dead), (third, Dead)]
        standing progress @?= [Passed Earlier, Passed Earlier, Passed Earlier, Passed Earlier, Passed Current]
        (viewConfirmation progress, selectNext progress) @?= (NotConfirmed, ConfirmFull)
        -- a whole run of each earlier revision confirms only its own revision
        let wholes = [(wholeJournal (revision "1") expected "w1" cleanRun, Dead), (wholeJournal (revision "2") expected "w2" cleanRun, Dead)]
        forM_ [("1", "w1"), ("2", "w2")] $ \(number, owner) -> do
            found <- verdictOf (sweepOf (revision number) expected wholes)
            verdictAttempt found @?= AttemptKey sweep owner
        let newest = sweepOf (revision "3") expected (wholes <> [(third, Dead)])
        (viewConfirmation newest, selectNext newest) @?= (NotConfirmed, ResumeUnrun (a :| [b, c, d]))
        -- a verdict is one admitted attempt's, and each way that attempt can fall short is refused
        selectedAll <- passing current expected "a4" names
        admittedSelected <- admittedOr (admitAttempt expected current selectedAll)
        confirmFullRun expected admittedSelected @?= Left NotWhole
        forM_ [Ran (Exited 1) (SomeFailed 1 5), Ran (Exited 0) (AllPassed 4), Ran (Exited 0) NoSummary, Ran OutputOverrun NoSummary] $ \ran -> do
            admittedShort <- admittedOr (admitAttempt expected current (wholeJournal current expected "w3" ran))
            confirmFullRun expected admittedShort @?= Left NotPassed
        admittedClean <- admittedOr (admitAttempt expected current (wholeJournal current expected "w3" cleanRun))
        fmap verdictAttempt (confirmFullRun expected admittedClean) @?= Right (AttemptKey sweep "w3")
        smaller <- expectedWith [a, b, c, d] []
        confirmFullRun smaller admittedClean @?= Left ExpectedDiffers
        -- the count that a whole run must report is the reviewed inventory's own
        admittedSmall <- admittedOr (admitAttempt smaller current (wholeJournal current smaller "w4" (Ran (Exited 0) (AllPassed 4))))
        fmap verdictAttempt (confirmFullRun smaller admittedSmall) @?= Right (AttemptKey sweep "w4")
        admittedOver <- admittedOr (admitAttempt smaller current (wholeJournal current smaller "w5" cleanRun))
        confirmFullRun smaller admittedOver @?= Left NotPassed
    , testCase "a pass is current only for the source and the build measured now" $ do
        (names, expected) <- reviewedFive
        done <- passing current expected "a1" names
        let under fresh view = standing (sweepOf fresh expected [(view, Dead)])
            allOf state = replicate 5 (Passed state)
        under current done @?= allOf Current
        under current{idSource = "source two"} done @?= allOf Earlier
        under current{idBuild = "build two"} done @?= allOf Earlier
        under current{idBuild = "build two"} done{viewClosed = Nothing} @?= allOf Earlier
        -- an attempt that was closed under another build answers for that build
        under current done{viewClosed = Just (Released, "build two")} @?= allOf Earlier
        -- a close that measured nothing, as when a reclaimer wrote it, does not contradict the opening
        under current done{viewClosed = Just (Released, "")} @?= allOf Current
        under current done{viewClosed = Nothing} @?= allOf Current
    , testCase "added cases are unrun and removed cases are listed without selecting anything" $ do
        (names@[a, b, c, d, e], expected) <- reviewedFive
        done <- passing current expected "a1" names
        added <- caseNamed "F"
        bigger <- expectedWith (names <> [added]) []
        let grown = sweepOf current bigger [(done, Dead)]
        standing grown @?= replicate 5 (Passed Current) <> [Unrun]
        (viewRemoved grown, selectNext grown) @?= ([], ResumeUnrun (added :| []))
        smaller <- expectedWith [a, b, c, d] []
        let shrunk = sweepOf current smaller [(done, Dead)]
        standing shrunk @?= replicate 4 (Passed Current)
        (viewRemoved shrunk, selectNext shrunk) @?= ([e], ConfirmFull)
        -- a removed case that failed, or that was running, is not repaired or awaited either
        let removedFails = journal current expected "a2" ((e, 2, Fails) :| [])
            removedRuns = journal current expected "a3" ((e, 3, Holds) :| [])
        forM_ [(removedFails, Dead), (removedRuns, Alive)] $ \later -> do
            let view = sweepOf current smaller [(done, Dead), later]
            (standing view, viewRemoved view, selectNext view) @?= (replicate 4 (Passed Current), [e], ConfirmFull)
    ]

-- | A case the reviewed inventory does not know.
caseNamed :: String -> IO CaseKey
caseNamed name = expectRight (mkCaseKey (probePath name))

-- Against real processes -------------------------------------------------------------------------

-- | The standing of a sweep of the scene's store, read now.
loadFor :: Scene -> Dispatch -> Text -> IO SweepView
loadFor scene dispatch name = loadSweepView (sceneStore scene) dispatch name (sceneExpected scene) >>= expectRight

-- | One supervised attempt over the cases given, in the sweep given, which must complete.
runIn :: Scene -> Dispatch -> Text -> [CaseKey] -> IO AttemptKey
runIn scene dispatch name planned = case NonEmpty.nonEmpty planned of
    Nothing -> assertFailure "an attempt over no case"
    Just chosen -> superviseAttempt (sceneStore scene) dispatch name (sceneExpected scene) (Selected chosen) >>= expectRight

-- | One whole attempt in the sweep given, which must complete.
runWhole :: Scene -> Dispatch -> Text -> IO AttemptKey
runWhole scene dispatch name = superviseAttempt (sceneStore scene) dispatch name (sceneExpected scene) Whole >>= expectRight

{- | Reclaim until the dead attempts of a sweep have been found. The kernel lets go of a dead owner's
liveness only after the owner has gone, so the first reclaim may find nothing.
-}
reclaimedFrom :: Scene -> Dispatch -> Text -> IO [(AttemptKey, CleanupObservation)]
reclaimedFrom scene dispatch name = do
    found <- newIORef []
    eventually "a dead attempt is reclaimed" $ do
        more <- reclaimDeadAttempts (sceneStore scene) dispatch name >>= expectRight
        modifyIORef' found (<> more)
        any ((== Released) . snd) <$> readIORef found
    readIORef found

-- | End a supervisor the way a crash would, then let the case it holds finish so that nothing outlives the case.
killSupervisor :: ProcessHandle -> FilePath -> IO ()
killSupervisor child release = terminateProcess child >> void (waitForProcess child) >> writeFile release "go"

-- | The arguments each run of the probe's cases was given, one rendered line per run.
runsOf :: Scene -> IO [String]
runsOf scene = do
    bytes <- ByteString.readFile (sceneState scene </> "runs")
    pure (lines (Text.unpack (TextEncoding.decodeUtf8Lenient bytes)))

-- | Where an attempt's workspace lives while it runs.
workspaceOf :: Scene -> AttemptKey -> FilePath
workspaceOf scene key = sceneScratch scene </> ("ws-" <> Text.unpack (attemptId key))

repairCases :: [TestTree]
repairCases =
    [ testCase "an attempt killed during listing is never admitted, is reclaimed from its record, and leaves every case outstanding" $
        withScene [] $ \scene -> do
            let store = sceneStore scene
                state = sceneState scene
            [a, b, c, d, e] <- pure (NonEmpty.toList (sceneCases scene))
            self <- getExecutablePath
            dispatch <- sceneDispatch scene False
            -- the listing is held by the probe, so the supervisor dies with nothing collected
            writeFile (state </> "hold-list") "held"
            child <- spawnProcess self (superviseArguments scene "l1" "A,B,C,D,E" [])
            awaitReady child (state </> "list.ready")
                `finally` (killSupervisor child (state </> "list.go") >> removeFile (state </> "hold-list"))
            [key] <- listAttempts store "l1" >>= expectRight
            opened <- readAttempt store key >>= expectRight
            (viewCollected opened, viewClaimed opened, viewFinished opened, viewClosed opened) @?= (Nothing, [], [], Nothing)
            (refusalsOf <$> verdict scene dispatch key) >>= (@?= [NotCollected, NotClosed, OmittedCases [a, b, c, d, e]])
            eventually "the killed attempt's liveness is released" ((== Dead) <$> attemptLiveness store (attemptId key))
            -- nothing was collected, claimed or finished, so every case is outstanding and the dead attempt sets nothing aside
            abandoned <- loadFor scene dispatch "l1"
            (standing abandoned, setAside abandoned, selectNext abandoned) @?= (replicate 5 Unrun, [], ResumeUnrun (a :| [b, c, d, e]))
            -- its workspace is released through its record and its journal is closed, and still it is not admitted
            reclaimedFrom scene dispatch "l1" >>= (@?= [(key, Released)])
            assertNoWorkspaceIn (sceneScratch scene)
            closed <- readAttempt store key >>= expectRight
            viewClosed closed @?= Just (Released, "")
            (refusalsOf <$> verdict scene dispatch key) >>= (@?= [NotCollected, IdentityMismatch FieldBuild, OmittedCases [a, b, c, d, e]])
            reclaimedView <- loadFor scene dispatch "l1"
            (standing reclaimedView, selectNext reclaimedView) @?= (replicate 5 Unrun, ResumeUnrun (a :| [b, c, d, e]))
            reclaimDeadAttempts store dispatch "l1" >>= (@?= Right [])
            -- the cases then run in the same sweep, and the sweep is clean
            _ <- runIn scene dispatch "l1" [a, b, c, d, e]
            rerun <- loadFor scene dispatch "l1"
            (standing rerun, selectNext rerun) @?= (replicate 5 (Passed Current), ConfirmFull)
    , testCase "a live peer's cases are not selected twice" $
        withScene [("C", "hold")] $ \scene -> do
            let store = sceneStore scene
                state = sceneState scene
            [_, _, c, d, e] <- pure (NonEmpty.toList (sceneCases scene))
            self <- getExecutablePath
            dispatch <- sceneDispatch scene False
            peer <- spawnProcess self (superviseArguments scene (Text.unpack sweepOne) "A,B,C" [])
            ( do
                    awaitReady peer (state </> "C.ready")
                    [peerKey] <- listAttempts store sweepOne >>= expectRight
                    -- the peer runs C: it is awaited, and the cases that nobody holds are selected
                    holding <- loadFor scene dispatch sweepOne
                    standing holding @?= [Passed Current, Passed Current, InFlight peerKey, Unrun, Unrun]
                    selectNext holding @?= ResumeUnrun (d :| [e])
                    -- they run beside the peer, whose case is then all that is left to wait for
                    _ <- runIn scene dispatch sweepOne [d, e]
                    beside <- loadFor scene dispatch sweepOne
                    standing beside @?= [Passed Current, Passed Current, InFlight peerKey, Passed Current, Passed Current]
                    selectNext beside @?= WaitForPeers (peerKey :| [])
                    -- the peer is killed: its case was claimed and never finished, so it is interrupted and selected once
                    killSupervisor peer (state </> "C.go")
                    eventually "the killed peer's liveness is released" ((== Dead) <$> attemptLiveness store (attemptId peerKey))
                    abandoned <- loadFor scene dispatch sweepOne
                    standing abandoned @?= [Passed Current, Passed Current, Interrupted peerKey, Passed Current, Passed Current]
                    selectNext abandoned @?= ResumeUnrun (c :| [])
                    -- a peer whose liveness cannot be read is a live peer and never a dead one
                    let liveness = sceneStoreRoot scene </> "liveness"
                    removeDirectoryRecursive liveness
                    writeFile liveness "not a directory"
                    unknown <- loadFor scene dispatch sweepOne
                    standing unknown @?= [Passed Current, Passed Current, InFlight peerKey, Passed Current, Passed Current]
                    selectNext unknown @?= WaitForPeers (peerKey :| [])
                    -- and a reclaimer leaves it alone as well, its workspace and its journal as they were
                    reclaimDeadAttempts store dispatch sweepOne >>= (@?= Right [])
                    (fmap viewClosed <$> readAttempt store peerKey) >>= (@?= Right Nothing)
                )
                `finally` killSupervisor peer (state </> "C.go")
    , testCase "a dead attempt's workspace is released through its ownership record and its journal is closed only then" $
        withScene [("C", "hold")] $ \scene -> do
            let store = sceneStore scene
                state = sceneState scene
            [a, b, c, _, _] <- pure (NonEmpty.toList (sceneCases scene))
            self <- getExecutablePath
            dispatch <- sceneDispatch scene False
            child <- spawnProcess self (superviseArguments scene "d1" "A,B,C" [])
            key <-
                ( do
                    awaitReady child (state </> "C.ready")
                    [found] <- listAttempts store "d1" >>= expectRight
                    -- an attempt whose owner is alive keeps its workspace and its journal
                    reclaimDeadAttempts store dispatch "d1" >>= (@?= Right [])
                    doesDirectoryExist (workspaceOf scene found) >>= assertBool "a live attempt's workspace was taken"
                    (fmap viewClosed <$> readAttempt store found) >>= (@?= Right Nothing)
                    pure found
                )
                    `onException` killSupervisor child (state </> "C.go")
            killSupervisor child (state </> "C.go")
            eventually "the killed attempt's liveness is released" ((== Dead) <$> attemptLiveness store (attemptId key))
            -- another directory stands where its workspace was, so the release cannot be settled: the attempt is reported and stays open
            let workspace = workspaceOf scene key
                aside = sceneScratch scene </> "aside"
            -- the held case outlives its supervisor and runs in the workspace until it exits, and a directory in use cannot be moved on every host
            eventually "the held case has let go of the workspace" ((renameDirectory workspace aside >> pure True) `catchIOError` const (pure False))
            createDirectory workspace
            reported <- reclaimDeadAttempts store dispatch "d1" >>= expectRight
            case reported of
                [(found, ReleaseConflict _)] | found == key -> pure ()
                other -> assertFailure ("expected one release conflict, got " <> show other)
            (fmap viewClosed <$> readAttempt store key) >>= (@?= Right Nothing)
            doesDirectoryExist workspace >>= assertBool "the replacement was taken"
            -- it is found again until the release succeeds, and then it is closed
            removeDirectory workspace
            renameDirectory aside workspace
            reclaimedFrom scene dispatch "d1" >>= (@?= [(key, Released)])
            assertNoWorkspaceIn (sceneScratch scene)
            doesFileExist (recordFileOf scene ("workspace." <> Text.unpack (attemptId key))) >>= assertBool "the ownership record outlived its workspace" . not
            closed <- readAttempt store key >>= expectRight
            (map fst (viewFinished closed), viewClosed closed) @?= ([a, b], Just (Released, ""))
            -- a reclaimed attempt is closed, and it is still not an admitted one
            (refusalsOf <$> verdict scene dispatch key) >>= (@?= [IdentityMismatch FieldBuild, OmittedCases [c]])
            reclaimDeadAttempts store dispatch "d1" >>= (@?= Right [])
    , testCase "a dead attempt whose journal is damaged still has its workspace released and its journal is never written to" $
        withScene [("C", "hold")] $ \scene -> do
            let store = sceneStore scene
                state = sceneState scene
                recordOf key ordinal = recordFileOf scene (Text.unpack (entryKeyText (Entry key ordinal (Collected []))))
                gap = Left (StoreUnreadable (UnreadableOrder (EntryGap 1)))
            self <- getExecutablePath
            dispatch <- sceneDispatch scene False
            child <- spawnProcess self (superviseArguments scene "d3" "A,B,C" [])
            (key, intact) <-
                ( do
                    awaitReady child (state </> "C.ready")
                    [found] <- listAttempts store "d3" >>= expectRight
                    -- the record that follows the opening is lost while its owner is alive: a live attempt is left alone, whatever its journal
                    kept <- ByteString.readFile (recordOf found 1)
                    removeFile (recordOf found 1)
                    readAttempt store found >>= (@?= gap)
                    reclaimDeadAttempts store dispatch "d3" >>= (@?= Right [])
                    doesDirectoryExist (workspaceOf scene found) >>= assertBool "a live attempt's workspace was taken"
                    pure (found, kept)
                )
                    `onException` killSupervisor child (state </> "C.go")
            killSupervisor child (state </> "C.go")
            eventually "the killed attempt's liveness is released" ((== Dead) <$> attemptLiveness store (attemptId key))
            let collected = recordOf key 1
            -- the owner is gone and the journal still has its gap: its workspace is released through its ownership record and reported, and the damaged journal is left as it is
            reclaimedFrom scene dispatch "d3" >>= (@?= [(key, Released)])
            assertNoWorkspaceIn (sceneScratch scene)
            readAttempt store key >>= (@?= gap)
            reclaimDeadAttempts store dispatch "d3" >>= (@?= Right [(key, Released)])
            -- once the journal can be read again it is closed, and then the attempt is reported no more
            ByteString.writeFile collected intact
            reclaimDeadAttempts store dispatch "d3" >>= (@?= Right [(key, Released)])
            (fmap viewClosed <$> readAttempt store key) >>= (@?= Right (Just (Released, "")))
            reclaimDeadAttempts store dispatch "d3" >>= (@?= Right [])
            -- a record that cannot be decoded at all is a fault of the store, which is reported and never hidden
            let opened = recordOf key 0
            original <- ByteString.readFile opened
            faulted <- (ByteString.writeFile opened (ByteString.take 3 original) >> reclaimDeadAttempts store dispatch "d3") `finally` ByteString.writeFile opened original
            case faulted of
                Left (SuperviseStore (StoreProtected _)) -> pure ()
                other -> assertFailure ("expected a fault of the store, got " <> show other)
    , testCase "two reclaimers close each dead attempt once" $
        withScene [] $ \scene -> do
            let store = sceneStore scene
                dead = [AttemptKey "d2" (Text.pack ("x" <> show index)) | index <- [1 .. 12 :: Int]]
                names = NonEmpty.toList (sceneCases scene)
                chosen = NonEmpty.head (sceneCases scene) :| []
            dispatch <- sceneDispatch scene False
            fresh <- measureIdentity store dispatch >>= expectRight
            -- journals of three lengths: opened only, a whole run recorded, and cases declined after the listing
            let journals =
                    [ [Opened fresh (sceneExpected scene) (Selected chosen)]
                    , [Opened fresh (sceneExpected scene) Whole, Collected names, WholeRan (Ran (Exited 0) (AllPassed 5))]
                    , [Opened fresh (sceneExpected scene) (Selected chosen), Collected names, Declined (NonEmpty.head chosen) AfterFailure]
                    ]
            forM_ (zip dead (cycle journals)) $ \(key, events) ->
                forM_ (zip [0 ..] events) $ \(ordinal, event) -> publishEntry store (Entry key ordinal event) >>= expectRight
            finished <- newEmptyMVar
            forM_ [1, 2 :: Int] $ \_ -> forkIO (reclaimDeadAttempts store dispatch "d2" >>= putMVar finished)
            outcomes <- replicateM 2 (takeMVar finished) >>= either (assertFailure . show) pure . sequence
            -- however the two interleave, every journal is reported by exactly one of them and closed once
            sort (map fst (concat outcomes)) @?= sort dead
            assertBool "a reclaim observed a workspace that was not released" (all ((== Released) . snd) (concat outcomes))
            forM_ dead $ \key -> do
                view <- readAttempt store key >>= expectRight
                viewClosed view @?= Just (Released, "")
            reclaimDeadAttempts store dispatch "d2" >>= (@?= Right [])
    , testCase "receipts of another lane, host, oracle or tools and a damaged record are set aside in a real store" $
        withScene [] $ \scene -> do
            let state = sceneState scene
                abroad dispatch = dispatch{dispatchLane = TastyLane "other-lane"}
                listedByKey view = sortOn fst (setAside view)
            [a, b, c, d, e] <- pure (NonEmpty.toList (sceneCases scene))
            dispatch <- sceneDispatch scene False
            home <- runIn scene dispatch sweepOne [a, b, c]
            stranger <- runIn scene (abroad dispatch) sweepOne [c, d, e]
            -- one store and one sweep hold two lanes, and each lane sees only its own passes
            ours <- loadFor scene dispatch sweepOne
            (standing ours, setAside ours, selectNext ours) @?= ([Passed Current, Passed Current, Passed Current, Unrun, Unrun], [(stranger, Left [FieldLane])], ResumeUnrun (d :| [e]))
            theirs <- loadFor scene (abroad dispatch) sweepOne
            (standing theirs, setAside theirs, selectNext theirs) @?= ([Unrun, Unrun, Passed Current, Passed Current, Passed Current], [(home, Left [FieldLane])], ResumeUnrun (a :| [b]))
            -- an oracle or a tool that changed makes every earlier receipt another obligation's
            oracleChanged <- whileEdited (state </> "oracle.txt") "oracle two" (loadFor scene dispatch sweepOne)
            listedByKey oracleChanged @?= sortOn fst [(home, Left [FieldOracle]), (stranger, Left [FieldLane, FieldOracle])]
            (standing oracleChanged, selectNext oracleChanged) @?= (replicate 5 Unrun, ResumeUnrun (a :| [b, c, d, e]))
            toolsChanged <- whileEdited (state </> "tool") "tool two" (loadFor scene dispatch sweepOne)
            listedByKey toolsChanged @?= sortOn fst [(home, Left [FieldTools]), (stranger, Left [FieldLane, FieldTools])]
            (standing toolsChanged, selectNext toolsChanged) @?= (replicate 5 Unrun, ResumeUnrun (a :| [b, c, d, e]))
            -- a source that changed is only a revision: the passes stay as earlier ones
            sourceChanged <- whileEdited (state </> "C.outcome") "pass\n" (loadFor scene dispatch sweepOne)
            (standing sourceChanged, setAside sourceChanged, selectNext sourceChanged) @?= ([Passed Earlier, Passed Earlier, Passed Earlier, Unrun, Unrun], [(stranger, Left [FieldLane])], ResumeUnrun (d :| [e]))
            -- the same records read from another store are another host's
            let records = sceneStoreRoot scene </> "records"
                copiedTo = takeDirectory (sceneStoreRoot scene) </> "store-two"
            second <- openEvidenceStore [sceneScratch scene] copiedTo >>= expectRight
            listDirectory records >>= mapM_ (\name -> copyFile (records </> name) (copiedTo </> "records" </> name))
            moved <- loadSweepView second dispatch sweepOne (sceneExpected scene) >>= expectRight
            listedByKey moved @?= sortOn fst [(home, Left [FieldHost]), (stranger, Left [FieldLane, FieldHost])]
            (standing moved, selectNext moved) @?= (replicate 5 Unrun, ResumeUnrun (a :| [b, c, d, e]))
            -- a record cut short is damage: the attempt is listed as unreadable and none of its passes counts
            let damaged = recordFileOf scene (Text.unpack (entryKeyText (Entry home 3 (Collected []))))
            intact <- ByteString.readFile damaged
            cut <-
                (ByteString.writeFile damaged (ByteString.take (ByteString.length intact `div` 2) intact) >> loadFor scene dispatch sweepOne)
                    `finally` ByteString.writeFile damaged intact
            listedByKey cut @?= sortOn fst [(home, Right UnreadableRecord), (stranger, Left [FieldLane])]
            (standing cut, selectNext cut) @?= (replicate 5 Unrun, ResumeUnrun (a :| [b, c, d, e]))
            loadFor scene dispatch sweepOne >>= (@?= ours)
    , testCase "a whole attempt runs one unfiltered process and is refused when its arguments select cases" $
        withScene [] $ \scene -> do
            let store = sceneStore scene
                state = sceneState scene
            [a, b, c, d, e] <- pure (NonEmpty.toList (sceneCases scene))
            dispatch <- sceneDispatch scene False
            -- an argument that selects cases cannot be part of an unfiltered run, and nothing is recorded or run
            forM_ [["--pattern", "$0 == \"x\""], ["-p", "x"], ["--pattern=x"]] $ \selector ->
                superviseAttempt store dispatch{dispatchPrefix = dispatchPrefix dispatch <> selector} sweepOne (sceneExpected scene) Whole
                    >>= (@?= Left SuperviseSelectorInWhole)
            listAttempts store sweepOne >>= (@?= Right [])
            doesFileExist (state </> "runs") >>= assertBool "a refused whole attempt ran a case" . not
            -- a listing that lacks a reviewed case runs nothing, and still closes
            writeFile (state </> "listing") (Text.unpack (Text.unlines (map probePath ["A", "B", "D", "E"])))
            superviseAttempt store dispatch sweepOne (sceneExpected scene) Whole >>= (@?= Left (SupervisePlannedNotCollected (c :| [])))
            removeFile (state </> "listing")
            [refused] <- listAttempts store sweepOne >>= expectRight
            listing <- readAttempt store refused >>= expectRight
            (viewCollected listing, viewWholeRan listing, fmap fst (viewClosed listing)) @?= (Just [a, b, d, e], Nothing, Just Released)
            (refusalsOf <$> verdict scene dispatch refused) >>= (@?= [InventoryDiffers, OmittedCases [a, b, c, d, e]])
            doesFileExist (state </> "runs") >>= assertBool "a case ran after its listing was refused" . not
            -- an unfiltered run is one process that is given no argument, and it answers for every case
            whole <- runWhole scene dispatch "w2"
            runsOf scene >>= (@?= ["[]"])
            admitted <- verdict scene dispatch whole >>= admittedOr
            (admittedScope admitted, admittedWhole admitted, admittedResults admitted) @?= (Whole, Just (Ran (Exited 0) (AllPassed 5)), [])
            ran <- readAttempt store whole >>= expectRight
            (viewClaimed ran, viewFinished ran, viewDeclined ran) @?= ([], [], [])
            -- that one process runs under the bounds of a run: output past them cuts it off, and a cut-off run confirms nothing
            writeFile (state </> "D.outcome") "flood"
            cutOff <- runWhole scene dispatch{dispatchRunBounds = StepBounds 60000000 4096} "w3"
            (fmap viewWholeRan <$> readAttempt store cutOff) >>= (@?= Right (Just (Ran OutputOverrun NoSummary)))
            cut <- loadFor scene dispatch "w3"
            (viewConfirmation cut, selectNext cut) @?= (ConfirmationFailed cutOff, ResumeUnrun (a :| [b, c, d, e]))
            assertNoWorkspaceIn (sceneScratch scene)
    , testCase "a whole run that is still running is awaited and one that died counts for nothing, in a real store" $
        withScene [] $ \scene -> do
            let store = sceneStore scene
                state = sceneState scene
            self <- getExecutablePath
            dispatch <- sceneDispatch scene False
            swept <- runIn scene dispatch sweepOne (NonEmpty.toList (sceneCases scene))
            -- hold C so that the confirmation cannot finish: the edit changes the source, so the passes become earlier ones
            writeFile (state </> "C.outcome") "hold"
            ready <- loadFor scene dispatch sweepOne
            (standing ready, selectNext ready) @?= (replicate 5 (Passed Earlier), ConfirmFull)
            confirmation <- spawnProcess self (superviseArguments scene (Text.unpack sweepOne) "*" [])
            ( do
                    awaitReady confirmation (state </> "C.ready")
                    keys <- listAttempts store sweepOne >>= expectRight
                    wholeKey <- case filter (/= swept) keys of
                        [found] -> pure found
                        other -> assertFailure ("expected one whole attempt beside the sweep, found " <> show other)
                    running <- loadFor scene dispatch sweepOne
                    (viewConfirmation running, selectNext running) @?= (ConfirmationLive wholeKey, WaitForPeers (wholeKey :| []))
                    killSupervisor confirmation (state </> "C.go")
                    eventually "the killed confirmation's liveness is released" ((== Dead) <$> attemptLiveness store (attemptId wholeKey))
                    abandoned <- loadFor scene dispatch sweepOne
                    (viewConfirmation abandoned, selectNext abandoned) @?= (NotConfirmed, ConfirmFull)
                    reclaimedFrom scene dispatch sweepOne >>= (@?= [(wholeKey, Released)])
                    closed <- loadFor scene dispatch sweepOne
                    (viewConfirmation closed, selectNext closed) @?= (NotConfirmed, ConfirmFull)
                )
                `finally` killSupervisor confirmation (state </> "C.go")
            -- a confirmation that completes confirms the revision it ran against
            writeFile (state </> "C.outcome") "pass"
            finishedKey <- runWhole scene dispatch sweepOne
            confirmed <- loadFor scene dispatch sweepOne
            found <- verdictOf confirmed
            (verdictAttempt found, selectNext confirmed) @?= (finishedKey, Complete found)
            assertNoWorkspaceIn (sceneScratch scene)
    , testCase "the A to E scenario runs against the real probe suite and store" $
        withScene [("C", "fail"), ("D", "fail")] $ \scene -> do
            let state = sceneState scene
                outcomeOf name = state </> name <.> "outcome"
            [a, b, c, d, e] <- pure (NonEmpty.toList (sceneCases scene))
            stopping <- sceneDispatch scene True
            plain <- sceneDispatch scene False
            -- A and B pass, C fails, and D and E are declined after the failure, so only C is selected
            _ <- runIn scene stopping sweepOne [a, b, c, d, e]
            first <- loadFor scene plain sweepOne
            standing first @?= [Passed Current, Passed Current, Failed, Unrun, Unrun]
            selectNext first @?= RepairFailed (c :| [])
            -- C is repaired, which changes the source: the earlier passes are kept, and C is still the failure to rerun
            writeFile (outcomeOf "C") "pass"
            repaired <- loadFor scene plain sweepOne
            standing repaired @?= [Passed Earlier, Passed Earlier, Failed, Unrun, Unrun]
            selectNext repaired @?= RepairFailed (c :| [])
            _ <- runIn scene plain sweepOne [c]
            afterC <- loadFor scene plain sweepOne
            standing afterC @?= [Passed Earlier, Passed Earlier, Passed Current, Unrun, Unrun]
            selectNext afterC @?= ResumeUnrun (d :| [e])
            -- D fails when it runs, and is selected before the unrun E
            _ <- runIn scene stopping sweepOne [d, e]
            afterD <- loadFor scene plain sweepOne
            standing afterD @?= [Passed Earlier, Passed Earlier, Passed Current, Failed, Unrun]
            selectNext afterD @?= RepairFailed (d :| [])
            -- D is repaired and rerun, and then E finishes the sweep
            writeFile (outcomeOf "D") "pass"
            _ <- runIn scene plain sweepOne [d]
            afterRepair <- loadFor scene plain sweepOne
            standing afterRepair @?= [Passed Earlier, Passed Earlier, Passed Earlier, Passed Current, Unrun]
            selectNext afterRepair @?= ResumeUnrun (e :| [])
            _ <- runIn scene plain sweepOne [e]
            swept <- loadFor scene plain sweepOne
            standing swept @?= [Passed Earlier, Passed Earlier, Passed Earlier, Passed Current, Passed Current]
            selectNext swept @?= ConfirmFull
            -- one whole attempt, which no selector reaches, confirms the sweep
            whole <- runWhole scene plain sweepOne
            runs <- runsOf scene
            (length runs, all ("[\"--pattern\"," `isPrefixOf`) (take 7 runs), drop 7 runs) @?= (8, True, ["[]"])
            confirmed <- loadFor scene plain sweepOne
            found <- verdictOf confirmed
            verdictAttempt found @?= whole
            selectNext confirmed @?= Complete found
            admitted <- verdict scene plain whole >>= admittedOr
            (admittedScope admitted, admittedWhole admitted) @?= (Whole, Just (Ran (Exited 0) (AllPassed 5)))
            -- the confirmation belongs to the revision it ran against: another edit makes it an earlier one
            writeFile (outcomeOf "A") "pass\n"
            changed <- loadFor scene plain sweepOne
            (standing changed, viewConfirmation changed, selectNext changed) @?= (replicate 5 (Passed Earlier), NotConfirmed, ConfirmFull)
            assertNoWorkspaceIn (sceneScratch scene)
    ]

-- Standing mutants --------------------------------------------------------------------------------

-- | The oracle project beside the production modules it builds.
resumeCandidate :: FilePath -> Candidate
resumeCandidate root =
    Candidate
        root
        ( [ ("core/hostbootstrap-core/src/HostBootstrap/Harness/Mutation.hs", "src/HostBootstrap/Harness/Mutation.hs")
          , ("core/hostbootstrap-core/src/HostBootstrap/Harness/Evidence.hs", "src/HostBootstrap/Harness/Evidence.hs")
          , ("core/hostbootstrap-core/src/HostBootstrap/Harness/Resume.hs", "src/HostBootstrap/Harness/Resume.hs")
          ]
            <> [(prefix <> name, name) | name <- ["cabal.project", "hostbootstrap-resume-oracle.cabal", "test/Main.hs"]]
        )
  where
    prefix = "quality/mutation-controls/cores/resume/"

shippedResumeIds :: [String]
shippedResumeIds = ["repair-includes-unrun", "confirm-before-clean-sweep", "combine-incompatible-lane"]

standingCases :: [TestTree]
standingCases =
    [ testCase "every shipped resume mutation definition parses and its line occurs once" $ do
        root <- checkoutRoot
        forM_ shippedResumeIds $ \name -> do
            spec <- loadMutation root name
            mutationId spec @?= Text.pack name
            assertBool (name <> " names a full case path") ("hostbootstrap-core." `Text.isPrefixOf` mutationCase spec)
            assertBool (name <> " names a staged source") (Text.unpack (mutationSource spec) `elem` map fst (candidateFiles (resumeCandidate root)))
            bytes <- ByteString.readFile (root </> Text.unpack (mutationSource spec))
            source <- either (assertFailure . show) pure (TextEncoding.decodeUtf8' bytes)
            assertEqual name (Right ()) (() <$ applyLineEdit spec source)
    , shipped "a repair that also runs the cases that never ran is killed through the executor" "repair-includes-unrun"
    , shipped "a confirmation chosen while a case is outstanding is killed through the executor" "confirm-before-clean-sweep"
    , shipped "a selection that combines the receipts of another lane is killed through the executor" "combine-incompatible-lane"
    ]
  where
    shipped label name =
        testCase label $ runShipped (StepBounds 60000000 1048576) resumeCandidate id name >>= (@?= Killed)
