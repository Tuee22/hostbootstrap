module PipelineSpec (pipelineTests) where

import Data.List (intercalate)
import HostBootstrap.Quality.Expressions
import HostBootstrap.Quality.Metrics
import HostBootstrap.Quality.SourceParser (parseModuleSource)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertFailure, testCase, (@?=))

pipelineTests :: TestTree
pipelineTests =
    testGroup
        "Pipelines"
        [ testCase "stage counts include anonymous stages at the working and hard edges" stageEdges
        , testCase "scope and qualification identify standard operators" identities
        , testCase "composition, bind associativity and mixed directions retain their structure" fixities
        ]

stageEdges :: IO ()
stageEdges = mapM_ check [(4, []), (5, [Warning]), (7, [Warning]), (8, [Hard])]
  where
    check (count, expected) = do
        let stages = "(\\x -> step x)" : replicate (count - 1) "step"
        parsed <- parse ("subject = " ++ intercalate " . " stages)
        map (\level -> Measurement READ005 count level) expected @?= observations READ005 parsed

identities :: IO ()
identities = do
    parsed <-
        parse $
            unlines
                [ "import Prelude hiding ((.))"
                , "import qualified Prelude as P"
                , "subject = f P.. g P.. h P.. i P.. j"
                , "  where (.) = custom"
                , "bare = f . g . h . i . j"
                , "  where (.) = custom"
                ]
    observations READ005 parsed @?= [Measurement READ005 5 Warning]
    ambiguous <-
        parse $
            unlines
                [ "import qualified Prelude as P"
                , "import qualified Other as P"
                , "subject = f P.. g P.. h P.. i P.. j"
                ]
    observations READ005 ambiguous @?= []

fixities :: IO ()
fixities = do
    parsed <-
        parse $
            unlines
                [ "import Control.Monad ((>=>), (<=<))"
                , "subject = a >=> b >=> c <=< d"
                , "binding = a >>= b >>= c >>= d >>= e"
                , "grouped = a >>= (b >>= c)"
                , "composed = a >=> (b . c)"
                ]
    observations READ005 parsed @?= [Measurement READ005 5 Warning]
    observations READ009 parsed @?= replicate 2 (Measurement READ009 2 Advisory)
    let pipelineLengths = [(regionBinding region, length stages) | region <- parsedRegions parsed, Pipeline _ stages <- [exprForm (regionExpression region)]]
    pipelineLengths @?= [("subject", 3), ("binding", 5), ("grouped", 2), ("composed", 2)]

observations :: Rule -> ParsedModule -> [Measurement]
observations rule = concatMap (filter ((== rule) . measuredRule) . findingMetrics) . coreFindings

parse :: String -> IO ParsedModule
parse source = parseModuleSource [] "Pipelines.hs" source >>= either assertFailure pure
