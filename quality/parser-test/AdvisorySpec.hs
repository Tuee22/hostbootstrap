module AdvisorySpec (advisoryTests) where

import HostBootstrap.Quality.Expressions
import HostBootstrap.Quality.Metrics
import HostBootstrap.Quality.SourceParser (parseModuleSource)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

advisoryTests :: TestTree
advisoryTests =
    testGroup
        "Readability advisories"
        [ testCase "nested callbacks count only when both bodies are substantial" callbackCase
        , testCase "two independent substantial arguments to one call trigger READ007" argumentCase
        , testCase "alpha-normalized clones report two disjoint occurrences" cloneCase
        , testCase "different free names and type arguments are distinct" distinctCase
        , testCase "local helper count is scoped to a small named body" helpersCase
        ]

callbackCase :: IO ()
callbackCase = do
    let source nodes = "subject = traverse (\\x -> traverse (\\y -> " ++ call nodes ++ ") x) input"
    check READ006 (source 12) []
    check READ006 (source 13) [1]

argumentCase :: IO ()
argumentCase = do
    let source left right = "subject = route (" ++ call left ++ ") (" ++ call right ++ ")"
    check READ007 (source 12 13) []
    check READ007 (source 13 13) [2]

cloneCase :: IO ()
cloneCase = do
    small <- parse "subject = pair (f a b c d e) (f a b c d e)"
    cloneRows small @?= []
    parsed <- parse "subject = pair (\\x -> f x p q r s) (\\y -> ((f y p q r s)))"
    case cloneRows parsed of
        [first, second] -> do
            findingFingerprint first @?= findingFingerprint second
            spanEnd (findingSpan first) `assertBefore` spanStart (findingSpan second)
            map (concatMap ((: []) . measuredValue) . findingMetrics) [first, second] @?= [[2], [2]]
        rows -> assertFailure ("expected two clone locations, got " ++ show rows)
  where
    assertBefore first second = assertBool "clone spans should be disjoint" (first < second)

distinctCase :: IO ()
distinctCase = do
    check READ008 "subject = pair (\\x -> f x p q r s) (\\y -> f y p q r t)" []
    check READ008 "subject = pair (f @Left a b c d e f) (f @Right a b c d e f)" []
    check READ008 "subject = pair (f @Left a b c d e f) (f @Left a b c d e f)" [2, 2]
    check READ008 "subject = pair (\\x -> f x p q r s) (\\(Just y) -> f y p q r s)" []
    check READ008 "subject = case input of { Left p -> f p a b c d e; Right p -> f p a b c d e }" []

helpersCase :: IO ()
helpersCase = do
    let helpers = ["  where", "    first = second", "    second = third", "    third = fourth", "    fourth = lastStep", "    lastStep = original"]
    check READ010 (unlines ("subject = first input" : init helpers)) []
    check READ010 (unlines ("subject = first input" : helpers)) [5]
    check READ010 (unlines (("subject = " ++ call 7) : helpers)) []

cloneRows :: ParsedModule -> [Finding]
cloneRows = filter (any ((== READ008) . measuredRule) . findingMetrics) . coreFindings

check :: Rule -> String -> [Int] -> IO ()
check rule source expected = do
    parsed <- parse source
    [measuredValue metric | row <- coreFindings parsed, metric <- findingMetrics row, measuredRule metric == rule] @?= expected

call :: Int -> String
call nodes = unwords ("collect" : replicate (nodes - 2) "value")

parse :: String -> IO ParsedModule
parse source = parseModuleSource ["-XTypeApplications"] "Advisories.hs" source >>= either assertFailure pure
