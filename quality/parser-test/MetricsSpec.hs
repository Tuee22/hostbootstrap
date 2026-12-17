{-# LANGUAGE OverloadedStrings #-}

module MetricsSpec (metricsTests) where

import qualified Data.ByteString.Lazy.Char8 as ByteString
import Data.List (intercalate, isInfixOf)
import HostBootstrap.Quality.Expressions
import HostBootstrap.Quality.Metrics
import HostBootstrap.Quality.Report
import HostBootstrap.Quality.SourceParser (parseModuleSource)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

metricsTests :: TestTree
metricsTests =
    testGroup
        "READ001–READ004"
        [ testCase "flat application at 30, 31, 60 and 61 nodes" nodeEdges
        , testCase "nested computation at depths 3, 4, 5 and 6" depthEdges
        , testCase "decisions at depths 2, 3 and 4" decisionEdges
        , testCase "callback bodies at 12, 13, 24 and 25 nodes" callbackEdges
        , testCase "guards and alternatives preserve decisions" guardsAndAlternatives
        , testCase "do statements have budgets and anonymous callbacks retain aggregate size" sequentialDo
        , testCase "a named helper retains its own budget" helperBoundary
        , testCase "diagnostic formats group measurements and preserve identity after formatting" diagnosticCase
        , testCase "only recognized constructor assembly receives a declarative breadth budget" applicativeCase
        , testCase "one chain reports its peak and independent deep arguments remain visible" peakCase
        ]

nodeEdges :: IO ()
nodeEdges = mapM_ check [(30, Nothing), (31, Just Warning), (60, Just Warning), (61, Just Hard)]
  where
    check (nodes, expected) = expect READ001 nodes expected ("subject = " ++ call nodes)

depthEdges :: IO ()
depthEdges = mapM_ check [(3, Nothing), (4, Just Warning), (5, Just Warning), (6, Just Hard)]
  where
    nested depth = foldr (\_ rest -> "f (" ++ rest ++ ")") "x" [1 .. depth]
    check (depth, expected) = expect READ002 depth expected ("subject = " ++ nested depth)

decisionEdges :: IO ()
decisionEdges = mapM_ check [(2, Nothing), (3, Just Warning), (4, Just Hard)]
  where
    nested depth = foldr (\_ rest -> "if p then (" ++ rest ++ ") else y") "x" [1 .. depth]
    check (depth, expected) = expect READ003 depth expected ("subject = " ++ nested depth)

callbackEdges :: IO ()
callbackEdges = mapM_ check [(12, Nothing), (13, Just Warning), (24, Just Warning), (25, Just Hard)]
  where
    check (nodes, expected) = expect READ004 nodes expected ("subject = traverse (\\x -> " ++ call nodes ++ ") items")

guardsAndAlternatives :: IO ()
guardsAndAlternatives = do
    expect READ003 3 (Just Warning) $
        unlines
            [ "subject x"
            , "  | p = case x of { Just _ -> if q then x else y; Nothing -> y }"
            , "  | otherwise = y"
            ]
    expect READ003 4 (Just Hard) $
        unlines
            [ "subject x"
            , "  | if p then (if q then (if r then s else t) else u) else v = x"
            , "  | otherwise = y"
            ]
    expect READ003 1 Nothing "subject x = case x of { A -> p; B -> q; C -> r; D -> s }"

sequentialDo :: IO ()
sequentialDo = do
    let statements = intercalate "; " (replicate 9 "step x")
    expect READ001 28 Nothing ("subject = do { " ++ statements ++ " }")
    expect READ002 1 Nothing ("subject = do { " ++ statements ++ " }")
    expect READ003 0 Nothing ("subject = do { " ++ statements ++ " }")
    expect READ004 28 (Just Hard) ("subject = traverse (\\x -> do { " ++ statements ++ " }) items")
    syntax <- parse ("subject = do { " ++ call 61 ++ "; pure x }")
    [(findingRole row, measuredValue metric) | row <- coreFindings syntax, metric <- findingMetrics row, measuredRule metric == READ001]
        @?= [(Statement, 61)]

helperBoundary :: IO ()
helperBoundary = do
    syntax <- parse (unlines ["subject = traverse prepare items", "  where prepare x = " ++ call 61])
    [(findingBinding row, severity metric) | row <- coreFindings syntax, metric <- findingMetrics row, measuredRule metric == READ001]
        @?= [("prepare", Hard)]

applicativeCase :: IO ()
applicativeCase = do
    let expression = "subject = Entry <$> a <*> b <*> c <*> d <*> e <*> f <*> g"
    expect READ002 1 Nothing expression
    expect READ002 7 (Just Hard) (expression ++ " where (<*>) = custom")
    expect READ002 8 (Just Hard) "subject = Entry <$> f (g (h (i (j (k (l input)))))) <*> a"

peakCase :: IO ()
peakCase = do
    let nested = "f (g (h (i (j (k x)))))"
        depths = map measuredValue . observationsFor READ002
    single <- parse ("subject = " ++ nested)
    double <- parse ("subject = pair (" ++ nested ++ ") (" ++ nested ++ ")")
    depths single @?= [6]
    depths double @?= [7, 6, 6]

diagnosticCase :: IO ()
diagnosticCase = do
    let subject = "if p then (if q then (if r then (" ++ call 61 ++ ") else x) else y) else z"
    first <- parse ("subject = " ++ subject)
    second <- parse ("-- shifted\n\nsubject = ((" ++ subject ++ "))")
    let rows ast = coreFindings ast
        report = Report "fixture profile" (Coverage ["Metrics.hs"] [] []) [(parsedName first, row) | row <- rows first]
        json = ByteString.unpack (renderJSON report)
    map findingFingerprint (rows first) @?= map findingFingerprint (rows second)
    assertBool "independent findings should share a source location" (any ((> 1) . length . findingMetrics) (rows first))
    mapM_
        (\part -> assertBool part (part `isInfixOf` json))
        ["\"schema_version\":1", "\"metric_version\":1", "\"warning_above\":30", "\"error_above\":60", "\"disposition\":\"outstanding\""]
    assertBool "human output locates the binding" ("Metrics.hs:1:11 Main.subject" `isInfixOf` renderHuman report)

expect :: Rule -> Int -> Maybe Severity -> String -> IO ()
expect rule threshold expected source = do
    syntax <- parse source
    let observations = observationsFor rule syntax
    case expected of
        Nothing -> observations @?= []
        Just level -> assertBool (show observations) (Measurement rule threshold level `elem` observations)

observationsFor :: Rule -> ParsedModule -> [Measurement]
observationsFor rule = concatMap (filter ((== rule) . measuredRule) . findingMetrics) . coreFindings

call :: Int -> String
call nodes = unwords ("collect" : replicate (nodes - 2) "value")

parse :: String -> IO ParsedModule
parse source = parseModuleSource [] "Metrics.hs" source >>= either assertFailure pure
