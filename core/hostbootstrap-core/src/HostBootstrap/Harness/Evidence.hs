{-# LANGUAGE DeriveAnyClass #-}
{-# LANGUAGE DeriveGeneric #-}
{-# LANGUAGE OverloadedStrings #-}

{- | What a supervisor writes down about one attempt, and the one pure decision that admits it.

@documents/engineering/gate_evidence.md@ asks who observed a success and what actually ran. The
answer here is an attempt journal the supervisor itself writes: the reviewed inventory it was
given, the identity of the build, the sources, the oracle, the tools, the lane and the host it
measured, the case names the program listed, a claim and a terminal record for each case, and the
observed release of its workspace. Nothing in a record comes from the child's own words except an
exit status and a summary line that 'resultOf' reads only together.

'admitAttempt' is the only way to an 'AdmittedAttempt'. It is strict and total: it compares the
journal with the inventory and with an identity measured now, and it reports every refusal rather
than the first. Printed text can refuse an attempt and can never admit one. An attempt either runs
chosen cases one at a time or runs the whole inventory as one unfiltered process; a whole attempt
is admitted only for that single process. Nothing here touches a file or a process, so every
decision is checked on values and the module stages into a standalone oracle project beside
"HostBootstrap.Harness.Mutation".
-}
module HostBootstrap.Harness.Evidence (
    -- * Case names and the reviewed inventory
    CaseKey,
    mkCaseKey,
    caseKeyText,
    KeyFault (..),
    Expected,
    mkExpected,
    expectedCases,
    expectedPrerequisites,
    ExpectedFault (..),

    -- * What an attempt is bound to
    Lane (..),
    Host (..),
    Identity (..),
    Field (..),

    -- * What the supervisor observed
    Scope (..),
    Ran (..),
    Result (..),
    resultOf,
    Reason (..),
    Event (..),
    Liveness (..),
    AttemptKey (..),
    Entry (..),
    entryKeyText,
    Claim (..),

    -- * Reading a journal
    Unreadable (..),
    FoldFault (..),
    AttemptView (..),
    foldAttempt,

    -- * Admission
    AdmissionRefusal (..),
    AdmittedAttempt,
    admittedKey,
    admittedIdentity,
    admittedExpected,
    admittedScope,
    admittedWhole,
    admittedResults,
    admitAttempt,
) where

import Control.Monad (foldM)
import Data.Aeson (FromJSON (..), ToJSON (..))
import Data.Char (isControl)
import Data.Foldable (traverse_)
import Data.List (sortOn)
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.List.NonEmpty as NonEmpty
import qualified Data.Map.Strict as Map
import Data.Maybe (fromMaybe, isJust, isNothing, listToMaybe)
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as Text
import GHC.Generics (Generic)
import HostBootstrap.Harness.Mutation (CleanupObservation (..), StepEnd (..), Summary (..))

{- | A component-qualified full test path. It is never empty and never holds a character a
selector expression could not quote, so one name selects exactly one case.
-}
newtype CaseKey = CaseKey Text
    deriving (Eq, Ord, Show)

data KeyFault = KeyEmpty | KeyControlCharacter | KeyQuoteOrBackslash
    deriving (Eq, Show)

mkCaseKey :: Text -> Either KeyFault CaseKey
mkCaseKey name
    | Text.null name = Left KeyEmpty
    | Text.any isControl name = Left KeyControlCharacter
    | Text.any (`elem` ['"', '\\']) name = Left KeyQuoteOrBackslash
    | otherwise = Right (CaseKey name)

caseKeyText :: CaseKey -> Text
caseKeyText (CaseKey name) = name

instance ToJSON CaseKey where
    toJSON = toJSON . caseKeyText

instance FromJSON CaseKey where
    parseJSON value = parseJSON value >>= either (fail . show) pure . mkCaseKey

{- | The reviewed inventory: every case in run order with the cases that must pass before it.
Each prerequisite is an earlier case, so no inventory is empty, repeats a case or looks forward.
-}
newtype Expected = Expected [(CaseKey, [CaseKey])]
    deriving (Eq, Show)

data ExpectedFault = EmptyExpected | DuplicateExpected CaseKey | PrerequisiteNotEarlier CaseKey CaseKey
    deriving (Eq, Show)

mkExpected :: [(CaseKey, [CaseKey])] -> Either ExpectedFault Expected
mkExpected [] = Left EmptyExpected
mkExpected entries = Expected entries <$ foldM admit Set.empty entries
  where
    admit earlier (key, prerequisites)
        | key `Set.member` earlier = Left (DuplicateExpected key)
        | otherwise = case filter (`Set.notMember` earlier) prerequisites of
            missing : _ -> Left (PrerequisiteNotEarlier key missing)
            [] -> Right (Set.insert key earlier)

expectedCases :: Expected -> [CaseKey]
expectedCases (Expected entries) = map fst entries

-- | The cases that must pass before a case, none for a name outside the inventory.
expectedPrerequisites :: Expected -> CaseKey -> [CaseKey]
expectedPrerequisites (Expected entries) name = fromMaybe [] (lookup name entries)

instance ToJSON Expected where
    toJSON (Expected entries) = toJSON entries

instance FromJSON Expected where
    parseJSON value = parseJSON value >>= either (fail . show) pure . mkExpected

-- | Where a run happens: a test component today, and a new constructor for any later kind of lane.
data Lane = TastyLane Text
    deriving (Eq, Show, Generic, FromJSON, ToJSON)

-- | The operating system, the architecture and the identity of the store that issued the journal.
data Host = Host {hostOs :: Text, hostArch :: Text, hostStore :: Text}
    deriving (Eq, Show, Generic, FromJSON, ToJSON)

-- | What an attempt is bound to, each part measured by the supervisor and never read from a child.
data Identity = Identity
    { idLane :: Lane
    , idHost :: Host
    , idBuild :: Text
    , idSource :: Text
    , idOracle :: Text
    , idTools :: [(Text, Text)]
    }
    deriving (Eq, Show, Generic, FromJSON, ToJSON)

data Field = FieldLane | FieldHost | FieldBuild | FieldSource | FieldOracle | FieldTools
    deriving (Eq, Show)

-- | What an attempt planned to run: chosen cases one at a time, or the whole inventory in one unfiltered process.
data Scope = Selected (NonEmpty CaseKey) | Whole
    deriving (Eq, Show, Generic, FromJSON, ToJSON)

-- | How one case's process ended and the summary its last line carried.
data Ran = Ran {ranEnd :: StepEnd, ranSummary :: Summary}
    deriving (Eq, Show, Generic, FromJSON, ToJSON)

data Result = ResultPassed | ResultFailed
    deriving (Eq, Show)

-- | A case passed only when its process exited zero and its summary reports exactly one passing test.
resultOf :: Ran -> Result
resultOf ran
    | ranEnd ran == Exited 0 && ranSummary ran == AllPassed 1 = ResultPassed
    | otherwise = ResultFailed

-- | Why a planned case was not run: an earlier failure, or a live peer that holds it (named by attempt).
data Reason = AfterFailure | Contended Text
    deriving (Eq, Show, Generic, FromJSON, ToJSON)

-- | One thing the supervisor observed. The one process of a whole attempt is 'WholeRan'. The close carries the observed cleanup and the build digest at that moment.
data Event
    = Opened Identity Expected Scope
    | Collected [CaseKey]
    | Finished CaseKey Ran
    | Declined CaseKey Reason
    | WholeRan Ran
    | Closed CleanupObservation Text
    deriving (Eq, Show, Generic, FromJSON, ToJSON)

-- | Whether the process that owns an attempt is running. An unanswered probe is read as alive.
data Liveness = Alive | Dead | Unknown
    deriving (Eq, Show)

-- | A sweep groups attempts that share claims; a standalone attempt is its own sweep.
data AttemptKey = AttemptKey {sweepId :: Text, attemptId :: Text}
    deriving (Eq, Ord, Show, Generic, FromJSON, ToJSON)

-- | The attempt's event number @entryOrdinal@ and the event itself: one immutable record.
data Entry = Entry {entryAttempt :: AttemptKey, entryOrdinal :: Int, entryEvent :: Event}
    deriving (Eq, Show, Generic, FromJSON, ToJSON)

-- | The record key an entry is stored under, which a reader rebuilds from the record's own fields.
entryKeyText :: Entry -> Text
entryKeyText (Entry (AttemptKey sweep attempt) ordinal _) = Text.intercalate "." ["att", sweep, attempt, Text.justifyRight 6 '0' (Text.pack (show ordinal))]

-- | The right of one attempt to run one case; generations order the claims on a case.
data Claim = Claim {claimSweep :: Text, claimGeneration :: Int, claimedCase :: CaseKey, claimAttempt :: Text}
    deriving (Eq, Show, Generic, FromJSON, ToJSON)

data FoldFault = EntryGap Int | EntryRepeated Int | EntryMisordered Int
    deriving (Eq, Show)

-- | Why a stored journal or record is not evidence either way.
data Unreadable = UnreadableRecord | UnreadableKey | UnreadableOrder FoldFault
    deriving (Eq, Show)

-- | The events of one attempt, sorted into their kinds.
data AttemptView = AttemptView
    { viewKey :: AttemptKey
    , viewOpened :: Maybe (Identity, Expected, Scope)
    , viewCollected :: Maybe [CaseKey]
    , viewClaimed :: [(CaseKey, Int)]
    , viewFinished :: [(CaseKey, Ran)]
    , viewDeclined :: [(CaseKey, Reason)]
    , viewWholeRan :: Maybe Ran
    , viewClosed :: Maybe (CleanupObservation, Text)
    }
    deriving (Eq, Show)

{- | Read the events of an attempt, in any order, together with the claims it holds. The ordinals must
be exactly 0 to n-1. The opening is first, the collection second, the close last, and what follows the
collection is the case records of a selected attempt or the one run of a whole attempt, never both.
Any prefix of that order is a journal; anything else is a fault.
-}
foldAttempt :: AttemptKey -> [(Int, Event)] -> [(CaseKey, Int)] -> Either FoldFault AttemptView
foldAttempt key unordered claims = do
    traverse_ placed (zip [0 ..] ordered)
    pure
        AttemptView
            { viewKey = key
            , viewOpened = listToMaybe [(identity, expected, scope) | Opened identity expected scope <- events]
            , viewCollected = listToMaybe [names | Collected names <- events]
            , viewClaimed = claims
            , viewFinished = [(name, ran) | Finished name ran <- events]
            , viewDeclined = [(name, reason) | Declined name reason <- events]
            , viewWholeRan = listToMaybe [ran | WholeRan ran <- events]
            , viewClosed = listToMaybe [(observation, digest) | Closed observation digest <- events]
            }
  where
    ordered = sortOn fst unordered
    events = map snd ordered
    placed (index, (ordinal, event))
        | ordinal < index = Left (EntryRepeated ordinal)
        | ordinal > index = Left (EntryGap index)
        | fits ordinal event = Right ()
        | otherwise = Left (EntryMisordered ordinal)
    whole = Whole `elem` [scope | Opened _ _ scope <- events]
    fits ordinal event = case event of
        Opened{} -> ordinal == 0
        Collected{} -> ordinal == 1
        WholeRan{} -> whole && ordinal == 2
        Closed{} -> ordinal > 0 && ordinal == length ordered - 1
        _ -> not whole && ordinal > 1

-- | Why a journal is not accepted; every one that applies is reported.
data AdmissionRefusal
    = NotOpened
    | NotCollected
    | NotClosed
    | IdentityMismatch Field
    | InventoryDiffers
    | OmittedCases [CaseKey]
    | DuplicateCases [CaseKey]
    | UnplannedCases [CaseKey]
    | UnclaimedResult [CaseKey]
    | FinalizerResidue CleanupObservation
    deriving (Eq, Show)

{- | A journal that was opened, collected and closed, complete for its plan, bound to the identity measured now.
The constructor is private and so is every field: a field selector exported from a record can be used to
update a value, so each part is read by an ordinary function that a record update cannot reach.
-}
data AdmittedAttempt = AdmittedAttempt AttemptKey Identity Expected Scope (Maybe Ran) [(CaseKey, Result)]
    deriving (Eq, Show)

admittedKey :: AdmittedAttempt -> AttemptKey
admittedKey (AdmittedAttempt value _ _ _ _ _) = value

admittedIdentity :: AdmittedAttempt -> Identity
admittedIdentity (AdmittedAttempt _ value _ _ _ _) = value

admittedExpected :: AdmittedAttempt -> Expected
admittedExpected (AdmittedAttempt _ _ value _ _ _) = value

admittedScope :: AdmittedAttempt -> Scope
admittedScope (AdmittedAttempt _ _ _ value _ _) = value

admittedWhole :: AdmittedAttempt -> Maybe Ran
admittedWhole (AdmittedAttempt _ _ _ _ value _) = value

admittedResults :: AdmittedAttempt -> [(CaseKey, Result)]
admittedResults (AdmittedAttempt _ _ _ _ _ value) = value

{- | Accept a journal against the reviewed inventory and an identity measured now. The journal must
be closed with its workspace released, its recorded inventory, collection and plan must agree with
the inventory, every planned case must have a result or a recorded refusal to run, no case may
appear twice, and each result needs the claim that granted it. A whole attempt plans every reviewed
case, answers for them with its one process and owns no case record of its own.
-}
admitAttempt :: Expected -> Identity -> AttemptView -> Either (NonEmpty AdmissionRefusal) AdmittedAttempt
admitAttempt expected fresh view = case viewOpened view of
    Nothing -> Left (NotOpened :| [])
    Just (identity, recorded, scope) -> case NonEmpty.nonEmpty (refusals identity recorded scope) of
        Just found -> Left found
        Nothing -> Right (AdmittedAttempt (viewKey view) identity recorded scope (viewWholeRan view) [(name, resultOf ran) | (name, ran) <- viewFinished view])
  where
    refusals identity recorded scope =
        concat
            [ [NotCollected | isNothing (viewCollected view)]
            , [NotClosed | isNothing (viewClosed view)]
            , [IdentityMismatch field | (field, differs) <- mismatches identity, differs]
            , [InventoryDiffers | recorded /= expected || any ((/= known) . Set.fromList) (viewCollected view) || any (`Set.notMember` known) planned]
            , [OmittedCases omitted | not (null omitted)]
            , [DuplicateCases repeated | not (null repeated)]
            , [UnplannedCases unplanned | not (null unplanned)]
            , [UnclaimedResult unclaimed | not (null unclaimed)]
            , [FinalizerResidue observation | Just (observation, _) <- [viewClosed view], observation /= Released]
            ]
      where
        (planned, own) = case scope of
            Selected names -> (NonEmpty.toList names, NonEmpty.toList names)
            Whole -> (expectedCases expected, [])
        accounted = case scope of
            Selected _ -> answered
            Whole -> [name | name <- planned, isJust (viewWholeRan view)]
        omitted = filter (`notElem` accounted) planned
        unplanned = Set.toList (Set.fromList (claimed <> answered) `Set.difference` Set.fromList own)
    mismatches recorded =
        [ (FieldLane, idLane recorded /= idLane fresh)
        , (FieldHost, idHost recorded /= idHost fresh)
        , (FieldBuild, idBuild recorded /= idBuild fresh || any ((/= idBuild fresh) . snd) (viewClosed view))
        , (FieldSource, idSource recorded /= idSource fresh)
        , (FieldOracle, idOracle recorded /= idOracle fresh)
        , (FieldTools, idTools recorded /= idTools fresh)
        ]
    known = Set.fromList (expectedCases expected)
    claimed = map fst (viewClaimed view)
    finished = map fst (viewFinished view)
    answered = finished <> map fst (viewDeclined view)
    repeated = concatMap repeats [fromMaybe [] (viewCollected view), claimed, answered]
    unclaimed = filter (`notElem` claimed) finished
    repeats names = [name | (name, count) <- Map.toList (Map.fromListWith (+) [(name, 1 :: Int) | name <- names]), count > 1]
