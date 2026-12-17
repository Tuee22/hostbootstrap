{-# LANGUAGE OverloadedStrings #-}

{- | The routed service coverage contract.

A project with a web service declares what it serves, who drives each surface and what every
journey must leave behind.  This module decides two questions about that declaration and never
starts a browser, reads a file or touches the network.

'admitPlan' answers before any case starts.  The inventory is consistent, every surface has a
journey of its own kind that declares a request on the surface's route, and the cases the test
runner discovered are exactly the cases the inventory implies: none missing, none extra, none
skipped, on every engine the journey kind requires.  Its only product is a 'Plan'.

'closeRun' answers after the run.  The plan, the runner's report and the service's own journal
are reconciled, and a 'Receipt' exists for a case only when all of them agree.  The runner's exit
code can add a refusal and never remove one.  The journal and the stored notes are written by the
service, so a mock that answers every request cannot close a journey.  The journal token is
derived from the plan ('caseToken'), never read from the report, and the engine is classified from
the user agent the service saw ('userAgentEngine').

Refusals are returned together, never one at a time.  A closure lists the runner's own findings
first, then the cases no result arrived for, then each remaining case in 'CaseId' order.  The
decoders for the runner's report live in "HostBootstrap.Service.Routed.Wire".
-}
module HostBootstrap.Service.Routed (
    Engine (..),
    Kind (..),
    Surface (..),
    Effect (..),
    Journey (..),
    Inventory (..),
    CaseId (..),
    Identity (..),
    Ref (..),
    Listed (..),
    Discovery (..),
    Plan,
    Status (..),
    Seen (..),
    Attempt (..),
    Reported (..),
    Report (..),
    Hit (..),
    Witness (..),
    Receipt,
    receiptCase,
    receiptToken,
    receiptHits,
    receiptStored,
    receiptIdentity,
    receiptService,
    receiptAuthority,
    Refusal (..),
    engineProject,
    projectEngine,
    enginesOf,
    expectedCases,
    caseToken,
    userAgentEngine,
    admitPlan,
    planCases,
    closeRun,
)
where

import Data.List (nub)
import Data.List.NonEmpty (NonEmpty)
import qualified Data.List.NonEmpty as NonEmpty
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Maybe (mapMaybe)
import Data.Set (Set)
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as Text

-- | The engines a case can run on.  Each is one project of the runner.
data Engine = Chromium | Firefox | WebKit | RequestClient
    deriving (Eq, Ord, Show, Enum, Bounded)

-- | How a surface is driven: a browser for a page, a plain request client for an API.
data Kind = Browsed | Requested
    deriving (Eq, Ord, Show)

-- | A surface by name, its route (@METHOD /template@) and the kind of client that drives it.
data Surface = Surface Text Text Kind
    deriving (Eq, Show)

-- | A route the service must answer (@METHOD /template@ or @<unmatched>@) and its status.
data Effect = Effect Text Int
    deriving (Eq, Show)

-- | One declared journey: who runs it, what drives it, what it asserts and what it leaves behind.
data Journey = Journey
    { journeyName, journeyActor :: Text
    , journeyKind :: Kind
    , journeySurfaces, journeyVariants, journeyAssertions :: [Text]
    , journeyEffects :: [Effect]
    , journeyStores :: Bool
    }
    deriving (Eq, Show)

-- | The service-owned map of what is served and how it is driven.
data Inventory = Inventory
    { inventoryService, inventoryAuthority :: Text
    , inventorySurfaces :: [Surface]
    , inventoryJourneys :: [Journey]
    }
    deriving (Eq, Show)

-- | One required case: a journey, its variant and the engine it runs on.
data CaseId = CaseId
    { caseJourney, caseVariant :: Text
    , caseEngine :: Engine
    }
    deriving (Eq, Ord, Show)

-- | The run and the deployment (a container id prefix) a closure is bound to.
data Identity = Identity Text Text
    deriving (Eq, Show)

-- | What the runner calls a test: a case, or the title and project it could not identify.
data Ref = Known CaseId | Unknown Text Text
    deriving (Eq, Show)

-- | A listed test and whether the runner expects it to pass.
data Listed = Listed Ref Bool
    deriving (Eq, Show)

-- | What discovery echoed: the forbid-only setting, the project names and the listed tests.
data Discovery = Discovery Bool [Text] [Listed]
    deriving (Eq, Show)

{- | An admitted plan.  Only 'admitPlan' builds one, so a closure can only be asked about cases
an inventory implied and a discovery confirmed.
-}
data Plan = Plan Identity Inventory (Map CaseId Journey)

-- | A terminal status of one attempt, as the runner words it.
data Status = Passed | Failed | TimedOut | Skipped | Interrupted
    deriving (Eq, Show)

-- | The terminal observation a case prints: its run, the deployment it saw and the assertions it ran.
data Seen = Seen
    { seenRun, seenDeployment :: Text
    , seenAssertions :: [Text]
    }
    deriving (Eq, Show)

-- | One attempt of a test: its status and the observation it printed, if any.
data Attempt = Attempt Status (Maybe Seen)
    deriving (Eq, Show)

-- | A test the run reported and every attempt it made.
data Reported = Reported Ref [Attempt]
    deriving (Eq, Show)

-- | The runner's exit code and the tests it reported.
data Report = Report Int [Reported]
    deriving (Eq, Show)

-- | One request the service journaled.
data Hit = Hit
    { hitRoute :: Text
    , hitStatus :: Int
    , hitHost, hitAgent, hitToken, hitDeployment :: Text
    }
    deriving (Eq, Show)

-- | The service's own record of a run: its journal rows and one stored-note token per stored note.
data Witness = Witness [Hit] [Text]
    deriving (Eq, Show)

{- | The closure of one case.  Only 'closeRun' builds one, and only for a case every input agrees
on.  Its parts are read through the accessors below and the type has no exported field, so a
receipt cannot be rebuilt by a record update either.
-}
data Receipt = Receipt CaseId Text [Hit] Bool Identity Text Text

receiptCase :: Receipt -> CaseId
receiptCase (Receipt c _ _ _ _ _ _) = c

receiptToken :: Receipt -> Text
receiptToken (Receipt _ t _ _ _ _ _) = t

receiptHits :: Receipt -> [Hit]
receiptHits (Receipt _ _ h _ _ _ _) = h

receiptStored :: Receipt -> Bool
receiptStored (Receipt _ _ _ s _ _ _) = s

receiptIdentity :: Receipt -> Identity
receiptIdentity (Receipt _ _ _ _ i _ _) = i

receiptService :: Receipt -> Text
receiptService (Receipt _ _ _ _ _ s _) = s

receiptAuthority :: Receipt -> Text
receiptAuthority (Receipt _ _ _ _ _ _ a) = a

{- | Why a plan or a closure was refused.  The text payloads are names or field paths, never
prose.
-}
data Refusal
    = DuplicateName Text
    | EmptyJourney Text
    | UnknownSurface Text Text
    | SurfaceWithoutJourney Text
    | SurfaceWithoutKind Text Kind
    | SurfaceNotExercised Text
    | ZeroCollection
    | ForbidOnlyOff
    | MissingEngineProject Engine
    | UnidentifiedCase Text Text
    | ModifiedCase CaseId
    | DuplicateCase CaseId
    | UnexpectedCase CaseId
    | MissingCase CaseId
    | UndeclaredRoute Text
    | UnservedSurface Text
    | Undecodable Text
    | ChildDisagrees Int
    | NotCollected CaseId
    | NeverStarted CaseId
    | DidNotPass CaseId Status
    | RetriedPass CaseId
    | NoObservation CaseId
    | ForeignAttempt CaseId
    | AssertionNotExecuted CaseId Text
    | EffectNotObserved CaseId Effect
    | UndeclaredEffect CaseId Effect
    | ForeignRoute CaseId
    | EngineMismatch CaseId
    | StoredEffectCount CaseId Int
    deriving (Eq, Show)

-- | The runner's project name for an engine.
engineProject :: Engine -> Text
engineProject Chromium = "chromium"
engineProject Firefox = "firefox"
engineProject WebKit = "webkit"
engineProject RequestClient = "request"

-- | The engine a project name stands for.
projectEngine :: Text -> Maybe Engine
projectEngine name = lookup name [(engineProject engine, engine) | engine <- [minBound ..]]

-- | The engines a journey of this kind must run on, whatever its author wrote.
enginesOf :: Kind -> [Engine]
enginesOf Browsed = [Chromium, Firefox, WebKit]
enginesOf Requested = [RequestClient]

-- | Every journey, variant and engine the inventory implies.
expectedCases :: Inventory -> Set CaseId
expectedCases inventory = Map.keysSet (journeyCases inventory)

journeyCases :: Inventory -> Map CaseId Journey
journeyCases inventory =
    Map.fromList
        [ (CaseId (journeyName journey) variant engine, journey)
        | journey <- inventoryJourneys inventory
        , variant <- journeyVariants journey
        , engine <- enginesOf (journeyKind journey)
        ]

-- | The token a case's requests carry: the run, the project, the journey and the variant.
caseToken :: Text -> CaseId -> Text
caseToken run (CaseId journey variant engine) = Text.intercalate "." [run, engineProject engine, journey, variant]

-- | The engine a user agent names, judged from the agent alone.
userAgentEngine :: Text -> Maybe Engine
userAgentEngine agent
    | has "Playwright/" = Just RequestClient
    | has "Firefox/" = Just Firefox
    | has "Chrome/" || has "Chromium/" = Just Chromium
    | has "AppleWebKit/" && has "Safari/" = Just WebKit
    | otherwise = Nothing
  where
    has marker = marker `Text.isInfixOf` agent

duplicates :: (Ord a) => [a] -> [a]
duplicates items = Map.keys (Map.filter (> 1) (Map.fromListWith (+) [(item, 1 :: Int) | item <- items]))

{- | Admit a plan, or refuse it with every reason at once, inventory rows first.  The texts are
the routes the service reports serving.  An inventory with no surface and no journey, with
nothing listed, is the declared absence of a web service and admits no cases.
-}
admitPlan :: Identity -> Inventory -> [Text] -> Discovery -> Either (NonEmpty Refusal) Plan
admitPlan identity inventory served discovery =
    case NonEmpty.nonEmpty (inventoryRefusals inventory ++ discoveryRefusals inventory served discovery) of
        Just refusals -> Left refusals
        Nothing -> Right (Plan identity inventory (journeyCases inventory))

-- | The cases a plan admitted.
planCases :: Plan -> Set CaseId
planCases (Plan _ _ cases) = Map.keysSet cases

inventoryRefusals :: Inventory -> [Refusal]
inventoryRefusals (Inventory _ _ surfaces journeys) =
    map DuplicateName (duplicates [name | Surface name _ _ <- surfaces] ++ duplicates (map journeyName journeys))
        ++ [EmptyJourney (journeyName journey) | journey <- journeys, emptyJourney journey]
        ++ [UnknownSurface (journeyName journey) name | journey <- journeys, name <- journeySurfaces journey, name `Set.notMember` declared]
        ++ map SurfaceWithoutJourney uncovered
        ++ [SurfaceWithoutKind name kind | Surface name _ kind <- surfaces, name `Set.member` covered, kind `notElem` driving name]
        ++ [SurfaceNotExercised name | Surface name route kind <- surfaces, kind `elem` driving name, route `notElem` exercised name kind]
  where
    declared = Set.fromList [name | Surface name _ _ <- surfaces]
    covered = Set.fromList (concatMap journeySurfaces journeys)
    uncovered = Set.toList (declared `Set.difference` covered)
    driving name = [journeyKind journey | journey <- journeys, name `elem` journeySurfaces journey]
    exercised name kind = [route | journey <- journeys, journeyKind journey == kind, name `elem` journeySurfaces journey, Effect route _ <- journeyEffects journey]
    emptyJourney journey =
        Text.null (Text.strip (journeyActor journey))
            || null (journeySurfaces journey)
            || null (journeyVariants journey)
            || null (journeyAssertions journey)
            || null (journeyEffects journey)

discoveryRefusals :: Inventory -> [Text] -> Discovery -> [Refusal]
discoveryRefusals inventory served (Discovery forbidOnly projects listed)
    | not (Set.null expected) && null listed = [ZeroCollection]
    | otherwise =
        [ForbidOnlyOff | not forbidOnly]
            ++ [MissingEngineProject engine | engine <- Set.toAscList (Set.map caseEngine expected), engine `notElem` mapMaybe projectEngine projects]
            ++ [UnidentifiedCase title project | Listed (Unknown title project) _ <- listed]
            ++ [ModifiedCase known | Listed (Known known) False <- listed]
            ++ map DuplicateCase (duplicates found)
            ++ map UnexpectedCase (Set.toAscList (Set.fromList found `Set.difference` expected))
            ++ map MissingCase (Set.toAscList (expected `Set.difference` Set.fromList found))
            ++ map UndeclaredRoute (Set.toAscList (Set.fromList served `Set.difference` Set.fromList routes))
            ++ [UnservedSurface name | Surface name route _ <- inventorySurfaces inventory, route `notElem` served]
  where
    expected = expectedCases inventory
    found = [known | Listed (Known known) _ <- listed]
    routes = [route | Surface _ route _ <- inventorySurfaces inventory]

{- | Close a run, or refuse with every reason at once.  A closure is all or nothing: it returns
one receipt per planned case or none.
-}
closeRun :: Plan -> Report -> Witness -> Either (NonEmpty Refusal) [Receipt]
closeRun (Plan identity@(Identity run deployment) inventory cases) (Report code reported) (Witness hits stored) =
    case NonEmpty.nonEmpty (global ++ map NotCollected notCollected ++ concat [found | Left found <- settled]) of
        Just refusals -> Left refusals
        Nothing -> Right [receipt | Right receipt <- settled]
  where
    planned = Map.keysSet cases
    collected = Set.fromList [known | Reported (Known known) _ <- reported]
    notCollected = Set.toAscList (planned `Set.difference` collected)
    global =
        [ChildDisagrees code | code /= 0]
            ++ [UnidentifiedCase title project | Reported (Unknown title project) _ <- reported]
            ++ map UnexpectedCase (Set.toAscList (collected `Set.difference` planned))
            ++ map DuplicateCase (duplicates [known | Reported (Known known) _ <- reported])
    settled =
        [ settle c journey attempts
        | (c, journey) <- Map.toAscList cases
        , [attempts] <- [[found | Reported (Known known) found <- reported, known == c]]
        ]
    settle c journey attempts = case attemptRefusals identity journey c attempts of
        [] -> witnessed c journey
        found -> Left found
    witnessed c journey
        | null found = Right (Receipt c token mine (journeyStores journey) identity (inventoryService inventory) authority)
        | otherwise = Left found
      where
        token = caseToken run c
        mine = [hit | hit <- hits, hitToken hit == token]
        declared = [(route, status) | Effect route status <- journeyEffects journey]
        observed = [(hitRoute hit, hitStatus hit) | hit <- mine]
        count = length (filter (== token) stored)
        found =
            [EffectNotObserved c effect | effect@(Effect route status) <- journeyEffects journey, (route, status) `notElem` observed]
                ++ [UndeclaredEffect c (Effect route status) | (route, status) <- nub observed, (route, status) `notElem` declared]
                ++ [ForeignRoute c | any outsider mine]
                ++ [EngineMismatch c | any (\hit -> userAgentEngine (hitAgent hit) /= Just (caseEngine c)) mine]
                ++ [StoredEffectCount c count | count /= (if journeyStores journey then 1 else 0)]
    outsider hit = hitHost hit /= authority || hitDeployment hit /= deployment
    authority = inventoryAuthority inventory

attemptRefusals :: Identity -> Journey -> CaseId -> [Attempt] -> [Refusal]
attemptRefusals (Identity run deployment) journey c attempts = case reverse attempts of
    [] -> [NeverStarted c]
    Attempt status seen : earlier
        | status /= Passed -> [DidNotPass c status]
        | not (null earlier) -> [RetriedPass c]
        | otherwise -> case seen of
            Nothing -> [NoObservation c]
            Just (Seen sawRun sawDeployment done) ->
                [ForeignAttempt c | sawRun /= run || sawDeployment /= deployment]
                    ++ [AssertionNotExecuted c assertion | assertion <- journeyAssertions journey, assertion `notElem` done]
