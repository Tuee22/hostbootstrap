{- | What @test run@ is asked to run, and the one decision that admits it: the whole matrix runs only through
a phase gate the project declared, never an argument, an environment or a wrapper. 'mkRunRequest' reads argv
alone and 'admitRun' meets the declared gates and the compiled matrix; both are pure, so every refusal precedes
the first acquisition, and only a whole-matrix plan issues a full-run verdict.
-}
module HostBootstrap.Command.Selection (
    RunRequest,
    mkRunRequest,
    RunPlan,
    admitRun,
    planVariants,
    renderRunPlan,
    RunVerdict (..),
    runVerdict,
    verdictFails,
    renderRunVerdict,
    RunRefusal (..),
    renderRunRefusal,
)
where

import Data.Bifunctor (first)
import Data.List (intercalate, nub, (\\))
import Data.List.NonEmpty (NonEmpty)
import qualified Data.List.NonEmpty as NE
import qualified Data.Text as T
import HostBootstrap.Config.Class (
    FullSelection,
    FullSelectionError,
    GateId,
    fullCost,
    fullGate,
    fullPrerequisites,
    fullRoster,
    gateIdText,
 )
import HostBootstrap.Harness (
    CaseId,
    CaseSelector,
    Report (reportResults),
    SelectedVariant,
    TestMatrix,
    TestMatrixError (UnknownSelectedCase),
    VariantId,
    allCasesSelector,
    allPassed,
    caseIdText,
    parseCaseSelector,
    selectTestMatrix,
    selectedVariantCaseIds,
    selectedVariantDraft,
    testMatrixCaseIds,
    testMatrixVariantIds,
    variantDraftId,
    variantIdText,
 )

-- | A request read from argv alone: one registered case and optionally one variant, or the whole matrix and the gate asked to authorize it.
data RunRequest
    = DiagnosticRequest CaseSelector (Maybe VariantId)
    | AggregateRequest CaseSelector GateId
    deriving (Eq, Show)

-- | An admitted request: the exact rows to run and, for the whole matrix, the reviewed selection that authorized them.
data RunPlan a
    = DiagnosticPlan [SelectedVariant a]
    | FullPlan FullSelection [SelectedVariant a]
    deriving (Eq, Show)

-- | Why a request was refused; each refusal is decided before any resource is acquired.
data RunRefusal
    = AggregateWithoutGate
    | VariantWithAggregate
    | GateWithExactCase
    | UnknownCase CaseId [CaseId]
    | SelectionRefused TestMatrixError
    | UnknownVariant VariantId [VariantId]
    | RowNotRegistered VariantId [VariantId]
    | InvalidDeclaration FullSelectionError
    | GateNotDeclared GateId [GateId]
    | GateDeclaredTwice GateId
    | RosterCasesNotCompiled GateId (NonEmpty CaseId)
    | CompiledCasesNotInRoster GateId (NonEmpty CaseId)
    | RosterOrderDiffers GateId
    deriving (Eq, Show)

-- | What a finished report means for its plan; only 'FullRunPassed' is a full-run verdict.
data RunVerdict
    = FullRunPassed GateId Int
    | SelectionPassed Int
    | CasesFailed
    | RowsDiffer [String] [String]
    deriving (Eq, Show)

-- | Stage one reads argv alone: the whole matrix needs a gate and no variant, an exact case a variant and no gate.
mkRunRequest :: CaseSelector -> Maybe GateId -> Maybe VariantId -> Either RunRefusal RunRequest
mkRunRequest selector gate variant
    | not whole = maybe (Right (DiagnosticRequest selector variant)) (const (Left GateWithExactCase)) gate
    | Just _ <- variant = Left VariantWithAggregate
    | otherwise = maybe (Left AggregateWithoutGate) (Right . AggregateRequest selector) gate
  where
    whole = parseCaseSelector (T.pack allCasesSelector) == Right selector

{- | Stage two compares the request with the declared gates and the compiled matrix. An exact selection never
consults the declarations, so a broken one cannot block a repair; the whole matrix needs a gate whose roster is the registry.
-}
admitRun ::
    RunRequest ->
    Either FullSelectionError [FullSelection] ->
    TestMatrix a ->
    Either RunRefusal (RunPlan a)
admitRun (DiagnosticRequest selector variant) _ matrix = do
    selected <- first (matrixRefusal matrix) (selectTestMatrix selector matrix)
    DiagnosticPlan <$> maybe (Right selected) (narrowToVariant matrix selected) variant
admitRun (AggregateRequest selector gate) declarations matrix = do
    declared <- first InvalidDeclaration declarations
    full <- case filter ((== gate) . fullGate) declared of
        [] -> Left (GateNotDeclared gate (nub (map fullGate declared)))
        [one] -> Right one
        _ -> Left (GateDeclaredTwice gate)
    maybe (Right ()) Left (rosterRefusal full (testMatrixCaseIds matrix))
    selected <- first (matrixRefusal matrix) (selectTestMatrix selector matrix)
    pure (FullPlan full selected)

matrixRefusal :: TestMatrix a -> TestMatrixError -> RunRefusal
matrixRefusal matrix (UnknownSelectedCase unknown) = UnknownCase unknown (testMatrixCaseIds matrix)
matrixRefusal _ other = SelectionRefused other

narrowToVariant :: TestMatrix a -> [SelectedVariant a] -> VariantId -> Either RunRefusal [SelectedVariant a]
narrowToVariant matrix selected variant
    | variant `notElem` testMatrixVariantIds matrix = Left (UnknownVariant variant (testMatrixVariantIds matrix))
    | otherwise = case filter ((== variant) . selectedVariantId) selected of
        [] -> Left (RowNotRegistered variant (map selectedVariantId selected))
        rows -> Right rows

-- The roster is the reviewed list: it must name exactly the registered cases in registry order.
rosterRefusal :: FullSelection -> [CaseId] -> Maybe RunRefusal
rosterRefusal full compiled
    | Just absent <- NE.nonEmpty (filter (`notElem` compiled) declared) = Just (RosterCasesNotCompiled gate absent)
    | Just unlisted <- NE.nonEmpty (filter (`notElem` declared) compiled) = Just (CompiledCasesNotInRoster gate unlisted)
    | declared /= compiled = Just (RosterOrderDiffers gate)
    | otherwise = Nothing
  where
    gate = fullGate full
    declared = NE.toList (fullRoster full)

-- | The rows to run, exactly as the harness receives them.
planVariants :: RunPlan a -> [SelectedVariant a]
planVariants (DiagnosticPlan selected) = selected
planVariants (FullPlan _ selected) = selected

-- | What the plan prints before any acquisition: a gate's roster, rows, prerequisites and cost, or an exact selection's rows.
renderRunPlan :: RunPlan a -> [String]
renderRunPlan (DiagnosticPlan selected) =
    ["test run: diagnostic selection (" ++ show (length labels) ++ " rows): " ++ names labels ++ "; not a full-run verdict"]
  where
    labels = rowLabels selected
renderRunPlan (FullPlan full selected) =
    [ "test run: gate " ++ gateText (fullGate full) ++ " admits the full selection"
    , "test run: expected cases (" ++ show (length roster) ++ "): " ++ names (map caseText roster)
    , "test run: variants (" ++ show (length selected) ++ "): " ++ names (map (variantText . selectedVariantId) selected) ++ "; rows: " ++ show (length (rowLabels selected))
    , "test run: prerequisites: " ++ if null prerequisites then "none declared" else intercalate "; " prerequisites
    , "test run: cost: " ++ T.unpack (fullCost full)
    ]
  where
    roster = NE.toList (fullRoster full)
    prerequisites = map T.unpack (fullPrerequisites full)

{- | A failing row wins; then the report rows must be exactly the planned rows, as multisets of the labels the
harness prints; only then is the plan passed, and only a full plan issues a full-run verdict.
-}
runVerdict :: RunPlan a -> Report -> RunVerdict
runVerdict plan report
    | not (allPassed report) = CasesFailed
    | not (null missing && null unexpected) = RowsDiffer missing unexpected
    | FullPlan full _ <- plan = FullRunPassed (fullGate full) (length planned)
    | otherwise = SelectionPassed (length planned)
  where
    planned = rowLabels (planVariants plan)
    observed = map fst (reportResults report)
    missing = planned \\ observed
    unexpected = observed \\ planned

-- | Whether a verdict ends the process with a failure; every constructor decides, so a new one cannot pass by default.
verdictFails :: RunVerdict -> Bool
verdictFails (FullRunPassed _ _) = False
verdictFails (SelectionPassed _) = False
verdictFails CasesFailed = True
verdictFails (RowsDiffer _ _) = True

renderRunVerdict :: RunVerdict -> String
renderRunVerdict verdict = case verdict of
    FullRunPassed gate rows -> "test run: full-run verdict: gate " ++ gateText gate ++ " passed all " ++ show rows ++ " expected rows"
    SelectionPassed rows -> "test run: diagnostic selection passed " ++ show rows ++ " rows; this is not a full-run verdict"
    CasesFailed -> "test: one or more cases failed"
    RowsDiffer missing unexpected -> "test run: the report rows do not match the plan; missing: " ++ listed missing ++ "; unexpected: " ++ listed unexpected
  where
    listed labels = if null labels then "none" else names labels

-- | The operator-facing text of a refusal, printed before any resource is acquired.
renderRunRefusal :: RunRefusal -> String
renderRunRefusal refusal = case refusal of
    AggregateWithoutGate -> say "the whole matrix needs a declared phase gate; pass --gate GATE-ID, or give a case id for a diagnostic run"
    VariantWithAggregate -> say "--variant selects one row of one case and cannot be combined with the whole matrix"
    GateWithExactCase -> say "--gate authorizes only the whole matrix; drop it to run one case"
    UnknownCase unknown known -> "unknown test case " ++ show (caseText unknown) ++ "; available: " ++ names (map caseText known ++ [allCasesSelector])
    SelectionRefused err -> say ("invalid test-matrix selection: " ++ show err)
    UnknownVariant variant known -> say ("unknown variant \"" ++ variantText variant ++ "\"; available: " ++ names (map variantText known))
    RowNotRegistered variant under -> say ("the selected case has no row under variant \"" ++ variantText variant ++ "\"; it runs under: " ++ names (map variantText under))
    InvalidDeclaration err -> say ("invalid gate declaration: " ++ show err)
    GateNotDeclared gate [] -> say ("gate " ++ gateText gate ++ " is not declared by this project; this project declares no phase gates")
    GateNotDeclared gate declared -> say ("gate " ++ gateText gate ++ " is not declared by this project; declared gates: " ++ names (map gateText declared))
    GateDeclaredTwice gate -> say ("gate " ++ gateText gate ++ " is declared more than once")
    RosterCasesNotCompiled gate absent -> say ("gate " ++ gateText gate ++ " names cases this binary does not register: " ++ names (map caseText (NE.toList absent)))
    CompiledCasesNotInRoster gate unlisted -> say ("gate " ++ gateText gate ++ " omits registered cases: " ++ names (map caseText (NE.toList unlisted)))
    RosterOrderDiffers gate -> say ("gate " ++ gateText gate ++ " lists the registered cases in another order than the registry runs them")
  where
    say = ("test run: " ++)

-- The labels the harness prints, one per planned row: the variant, then the case.
rowLabels :: [SelectedVariant a] -> [String]
rowLabels selected =
    [ "[" ++ variantText (selectedVariantId variant) ++ "] " ++ caseText selectedCase
    | variant <- selected
    , selectedCase <- NE.toList (selectedVariantCaseIds variant)
    ]

selectedVariantId :: SelectedVariant a -> VariantId
selectedVariantId = variantDraftId . selectedVariantDraft

names :: [String] -> String
names = intercalate ", "

caseText :: CaseId -> String
caseText = T.unpack . caseIdText

variantText :: VariantId -> String
variantText = T.unpack . variantIdText

gateText :: GateId -> String
gateText = T.unpack . gateIdText
