{- | Which cases of a sweep still owe a run, and what to run next.

@documents/engineering/gate_evidence.md@ repairs a failed suite in a fixed order: the cases that were
observed to fail, then the cases that never ran, and only after a clean sweep one fresh unfiltered
confirmation. A sweep is the set of attempts that share claims. 'foldSweep' reads the journals of
those attempts against the reviewed inventory and an identity measured now and says where each case
stands; 'selectNext' reads that standing and names the next work. Both are pure and total, so the
scheduler is checked on values and the module stages into a standalone oracle project beside
"HostBootstrap.Harness.Evidence".

A case stands on the claim that was granted last. A pass observed under another revision of the
source or of the build is progress and is kept, labelled 'Earlier'; a close that measured no build, as
when a reclaimer wrote it, says nothing against the build measured at the opening. An attempt that
answers for another lane, host, oracle or toolset is listed and never combined. The verdict of a whole
run is one attempt's: 'confirmFullRun' takes one admitted attempt and nothing else, so results of
several revisions cannot be stitched into it.
-}
module HostBootstrap.Harness.Resume (
    -- * Where a sweep stands
    Currency (..),
    CaseState (..),
    Excluded (..),
    Confirmation (..),
    SweepView (viewInventory, viewRemoved, viewConfirmation, viewExcluded),
    foldSweep,

    -- * What to run next
    Selection (..),
    selectNext,

    -- * The verdict of a whole run
    FullRunVerdict,
    verdictAttempt,
    VerdictRefusal (..),
    confirmFullRun,
) where

import Data.Either (partitionEithers)
import Data.List (nub, sortOn)
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.Map.Strict as Map
import Data.Maybe (isNothing)
import qualified Data.Set as Set
import qualified Data.Text as Text
import HostBootstrap.Harness.Evidence
import HostBootstrap.Harness.Mutation (StepEnd (..), Summary (..))

-- | Whether a result was observed under the source and build measured now.
data Currency = Current | Earlier
    deriving (Eq, Show)

-- | Where one case of the reviewed inventory stands. A blocked case names the prerequisites that have not passed.
data CaseState
    = Unrun
    | InFlight AttemptKey
    | Interrupted AttemptKey
    | Passed Currency
    | Failed
    | Blocked (NonEmpty CaseKey)
    deriving (Eq, Show)

-- | An attempt left out of the sweep: it answers for another obligation, or its journal cannot be read.
data Excluded = Excluded AttemptKey (Either (NonEmpty Field) Unreadable)
    deriving (Eq, Show)

-- | What the whole runs of this revision say. A later constructor outranks an earlier one when attempts disagree.
data Confirmation
    = NotConfirmed
    | ConfirmationFailed AttemptKey
    | ConfirmationLive AttemptKey
    | Confirmed FullRunVerdict
    deriving (Eq, Ord, Show)

{- | Every case of the reviewed inventory in run order with its standing, the cases earlier attempts
knew that the inventory no longer has (listed for review, never selected), the whole-run
confirmation, and the attempts that were set aside. The constructor is private: only 'foldSweep'
builds a view, so its inventory is never empty and its first case that has not passed is never
blocked, which is what lets 'selectNext' name work for every sweep that is not whole.
-}
data SweepView = SweepView
    { viewInventory :: [(CaseKey, CaseState)]
    , viewRemoved :: [CaseKey]
    , viewConfirmation :: Confirmation
    , viewExcluded :: [Excluded]
    }
    deriving (Eq, Show)

-- | An attempt of this sweep that answers for this obligation, read once.
data Member = Member
    { memberKey :: AttemptKey
    , memberLiveness :: Liveness
    , memberView :: AttemptView
    , memberCurrency :: Currency
    , memberRecorded :: Expected
    , memberScope :: Scope
    }

{- | Read the attempts of one sweep, each with its owner's liveness and the journal as read, against the
reviewed inventory and the identity measured now. An attempt whose lane, host, oracle or tools differ,
or whose journal is damaged, is excluded and contributes nothing. The attempts are taken in the order
of their keys, whichever order they are given in. For every other attempt the claim granted last
decides a case (of two claims of one generation, which one store never grants, the later key's):
its attempt's result, else interrupted when the owner is gone, else in flight. A case that was never
claimed is unrun, and an unrun or interrupted case behind a prerequisite that has not passed is blocked.
-}
foldSweep :: Identity -> Expected -> [(AttemptKey, Liveness, Either Unreadable AttemptView)] -> SweepView
foldSweep fresh expected attempts =
    SweepView
        { viewInventory = reverse (snd (foldl' settle (Set.empty, []) names))
        , viewRemoved = Set.toList (Set.fromList (concatMap (expectedCases . memberRecorded) members) `Set.difference` Set.fromList names)
        , viewConfirmation = foldr (max . judged) NotConfirmed [member | member <- members, memberScope member == Whole, memberCurrency member == Current]
        , viewExcluded = excluded
        }
  where
    names = expectedCases expected
    (excluded, members) = partitionEithers (map (classify fresh) (sortOn (\(key, _, _) -> key) attempts))
    latest = Map.fromListWith newer [(name, (generation, member)) | member <- members, (name, generation) <- viewClaimed (memberView member)]
    newer left right = if fst left >= fst right then left else right
    results = Map.fromListWith (<>) [((memberKey member, name), [resultOf ran]) | member <- members, (name, ran) <- viewFinished (memberView member)]
    settle (passed, done) name = (if isPassed state then Set.insert name passed else passed, (name, state) : done)
      where
        state = blocked passed name (standing name)
    standing name = case Map.lookup name latest of
        Nothing -> Unrun
        Just (_, member) -> case Map.findWithDefault [] (memberKey member, name) results of
            [] | memberLiveness member == Dead -> Interrupted (memberKey member)
            [] -> InFlight (memberKey member)
            found | all (== ResultPassed) found -> Passed (memberCurrency member)
            _ -> Failed
    blocked passed name state = case (state, NonEmpty.nonEmpty (filter (`Set.notMember` passed) (expectedPrerequisites expected name))) of
        (Unrun, Just waiting) -> Blocked waiting
        (Interrupted _, Just waiting) -> Blocked waiting
        _ -> state
    judged member = case admitAttempt expected fresh (memberView member) of
        Right admitted -> either (const (ConfirmationFailed (memberKey member))) Confirmed (confirmFullRun expected admitted)
        Left _
            | isNothing (viewClosed (memberView member)) && memberLiveness member /= Dead -> ConfirmationLive (memberKey member)
            | otherwise -> NotConfirmed

isPassed :: CaseState -> Bool
isPassed state = case state of
    Passed _ -> True
    _ -> False

{- | Sort one attempt into the sweep or out of it. The parts of the identity that make an obligation
different are compared here; a different source or build only makes the attempt's results earlier.
-}
classify :: Identity -> (AttemptKey, Liveness, Either Unreadable AttemptView) -> Either Excluded Member
classify fresh (key, liveness, readable) = case readable of
    Left unreadable -> Left (Excluded key (Right unreadable))
    Right view -> case viewOpened view of
        Nothing -> Left (Excluded key (Right (UnreadableOrder (EntryGap 0))))
        Just (identity, recorded, scope) -> case NonEmpty.nonEmpty [field | (field, differs) <- obligations identity, differs] of
            Just fields -> Left (Excluded key (Left fields))
            Nothing -> Right (Member key liveness view (currency identity view) recorded scope)
  where
    obligations identity =
        [ (FieldLane, idLane identity /= idLane fresh)
        , (FieldHost, idHost identity /= idHost fresh)
        , (FieldOracle, idOracle identity /= idOracle fresh)
        , (FieldTools, idTools identity /= idTools fresh)
        ]
    currency identity view
        | idSource identity == idSource fresh && all (== idBuild fresh) builds = Current
        | otherwise = Earlier
      where
        builds = idBuild identity : [digest | Just (_, digest) <- [viewClosed view], not (Text.null digest)]

-- | The next work of a sweep. Every selection is non-empty and lists cases in inventory order.
data Selection
    = RepairFailed (NonEmpty CaseKey)
    | ResumeUnrun (NonEmpty CaseKey)
    | WaitForPeers (NonEmpty AttemptKey)
    | ConfirmFull
    | ReviewFailedConfirmation AttemptKey
    | Complete FullRunVerdict
    deriving (Eq, Show)

{- | Choose the next work, first match wins: an admitted whole run completes the sweep and a live one is
awaited; the observed failures are repaired together; the cases that never ran or were interrupted
follow, those behind an unpassed prerequisite excepted; the cases a live peer is running are awaited
and never handed out twice; then, every case having passed, one whole confirmation, unless the whole
run of this revision already failed and awaits review. The first case that has not passed is never
blocked, because its prerequisites come earlier, so a sweep with work outstanding selects something.
-}
selectNext :: SweepView -> Selection
selectNext view = case viewConfirmation view of
    Confirmed verdict -> Complete verdict
    ConfirmationLive attempt -> WaitForPeers (attempt :| [])
    confirmation
        | Just failed <- named (== Failed) -> RepairFailed failed
        | Just ready <- named startable -> ResumeUnrun ready
        | Just peers <- NonEmpty.nonEmpty (nub [attempt | (_, InFlight attempt) <- viewInventory view]) -> WaitForPeers peers
        | ConfirmationFailed attempt <- confirmation -> ReviewFailedConfirmation attempt
        | otherwise -> ConfirmFull
  where
    named wanted = NonEmpty.nonEmpty [name | (name, state) <- viewInventory view, wanted state]
    startable state = case state of
        Unrun -> True
        Interrupted _ -> True
        _ -> False

-- | The verdict of one admitted whole run; the constructor is private.
newtype FullRunVerdict = FullRunVerdict AttemptKey
    deriving (Eq, Ord, Show)

-- | The attempt that is the verdict.
verdictAttempt :: FullRunVerdict -> AttemptKey
verdictAttempt (FullRunVerdict attempt) = attempt

data VerdictRefusal = NotWhole | NotPassed | ExpectedDiffers
    deriving (Eq, Show)

{- | The verdict of one admitted attempt: a whole run of exactly this inventory whose one process
exited zero and reported every case passing. One attempt is all it takes and all it accepts.
-}
confirmFullRun :: Expected -> AdmittedAttempt -> Either VerdictRefusal FullRunVerdict
confirmFullRun expected admitted = case admittedWhole admitted of
    Nothing -> Left NotWhole
    Just ran
        | admittedExpected admitted /= expected -> Left ExpectedDiffers
        | ranEnd ran == Exited 0 && ranSummary ran == AllPassed (length (expectedCases expected)) -> Right (FullRunVerdict (admittedKey admitted))
        | otherwise -> Left NotPassed
