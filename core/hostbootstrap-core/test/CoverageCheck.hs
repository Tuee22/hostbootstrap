-- | Match the declared conditional branches against the assembled and observed suite.
module CoverageCheck (
    ConditionalFamily (..),
    coverageTests,
)
where

import ConditionalCase (conditionalAction, readConditionalCompletions)
import Control.Exception (IOException, try)
import Control.Monad (forM_, unless)
import Data.List (intercalate, isPrefixOf)
import qualified Data.Map.Strict as Map
import Test.Tasty (DependencyType (AllFinish), TestName, TestTree, after, testGroup)
import Test.Tasty.HUnit (assertFailure, testCase, (@?=))
import Test.Tasty.Runners (TreeFold (foldGroup, foldSingle), foldTestTree, trivialFold)

{- | One family whose subject is a platform row.

'familyCases' is the family's size on /every/ gate host, which is the whole
point: it is a property of the suite, so the check is the same everywhere and a
host that drops a case fails rather than reports a smaller total.
-}
data ConditionalFamily = ConditionalFamily
    { familyPath :: [TestName]
    -- ^ Group path from the root of the assembled suite.
    , familyCases :: Int
    -- ^ Every case in the family, on every gate host.
    , familyRowCases :: Int
    -- ^ How many of those drive the platform row rather than a pure value.
    , familyRowHolds :: Bool
    -- ^ Whether this gate host can hold the row's obligations.
    , familyReason :: String
    -- ^ Why the row cannot be held where it cannot.
    }

{- | Check the assembled suite against the manifest, and report what ran.

The argument is the suite's own top-level groups, so the paths this compares
are the paths the runner prints. Each row becomes one case whose /name/ carries
the report, which is what makes the gate output the record rather than a
side-channel nobody reads.
-}
coverageTests :: [ConditionalFamily] -> [TestTree] -> TestTree
coverageTests families suite = testGroup "CoverageManifest" (declarations ++ controls)
  where
    declarations = map (checkDeclaration (concatMap leafPaths suite)) families
    controls =
        [ testCase "branch comparisons reject missing, opposite, and excess completions" checkBranchComparisons
        , testCase "only callbacks returning successfully record their selected branch" checkCompletionRecording
        , after AllFinish "$0 !~ /CoverageManifest/" (completionCheck families)
        ]

checkBranchComparisons :: IO ()
checkBranchComparisons = do
    branchMatches True 2 (2, 0) @?= True
    branchMatches False 2 (0, 2) @?= True
    forM_ [(0, 0), (1, 0), (0, 2), (2, 1), (3, 0)] $ \counts ->
        branchMatches True 2 counts @?= False
    forM_ [(0, 0), (0, 1), (2, 0), (1, 2), (0, 3)] $ \counts ->
        branchMatches False 2 counts @?= False

checkCompletionRecording :: IO ()
checkCompletionRecording = do
    let family = ["ConditionalCase callback checks"]
    conditionalAction family True (pure ()) (assertFailure "wrong branch")
    conditionalAction family False (assertFailure "wrong branch") (pure ())
    failed <- try (conditionalAction family True (ioError (userError "callback failed")) (pure ())) :: IO (Either IOException ())
    either (const (pure ())) (const (assertFailure "the callback exception escaped detection")) failed
    observed <- readConditionalCompletions
    Map.lookup family observed @?= Just (1, 1)

completionCheck :: [ConditionalFamily] -> TestTree
completionCheck families =
    testCase "every conditional family ran the branch its row declares" $ do
        observed <- readConditionalCompletions
        forM_ families (checkFamilyCompletion observed)

checkFamilyCompletion :: Map.Map [TestName] (Int, Int) -> ConditionalFamily -> IO ()
checkFamilyCompletion observed family = do
    putStrLn (label ++ ": observed row/refusal completions " ++ show counts)
    unless (branchMatches holds expectedCount counts) (assertFailure problem)
  where
    path = familyPath family
    label = renderPath path
    counts = Map.findWithDefault (0, 0) path observed
    holds = familyRowHolds family
    expectedCount = familyRowCases family
    expected = expectedBranches holds expectedCount
    problem = concat [label, " completed row/refusal branches ", show counts, "; expected ", show expected]

checkDeclaration :: [[TestName]] -> ConditionalFamily -> TestTree
checkDeclaration paths family =
    testCase (report family) $
        unless (observed == expected) (assertFailure problem)
  where
    path = familyPath family
    observed = length (filter (path `isPrefixOf`) paths)
    expected = familyCases family
    problem =
        concat
            [ renderPath path
            , " carries "
            , show observed
            , " cases on this gate host and the manifest declares "
            , show expected
            , ": a case whose subject is unavailable asserts the refusal its row declares rather than disappearing"
            ]

{- | The expectation the gate names for one family.

The final manifest case separately reports the observed successful completions
and compares them with this declaration.
-}
report :: ConditionalFamily -> TestName
report family = concat [renderPath (familyPath family), ": ", cases, " cases, ", rowCases, disposition]
  where
    cases = show (familyCases family)
    rowCases = show (familyRowCases family)
    disposition
        | familyRowHolds family = " expected to exercise the row against this gate host's kernel"
        | otherwise = concat [" expected to assert the row's declared refusal on this gate host (", familyReason family, ")"]

renderPath :: [TestName] -> String
renderPath = intercalate " / "

expectedBranches :: Bool -> Int -> (Int, Int)
expectedBranches True count = (count, 0)
expectedBranches False count = (0, count)

branchMatches :: Bool -> Int -> (Int, Int) -> Bool
branchMatches holds count observed = observed == expectedBranches holds count

{- | Every leaf case in a tree, as its path from that tree's root.

Only the structure is folded, so no test is run and no resource is acquired.
-}
leafPaths :: TestTree -> [[TestName]]
leafPaths =
    foldTestTree
        trivialFold
            { foldSingle = \_options name _test -> [[name]]
            , foldGroup = \_options name children -> map (name :) (concat children)
            }
        mempty
