{-# LANGUAGE OverloadedStrings #-}

module CalibrationSpec (calibrationTests) where

import Data.Aeson (FromJSON (..), Object, eitherDecodeFileStrict', withObject, (.:), (.:?))
import Data.Aeson.Types (Parser)
import Data.List (nub)
import HostBootstrap.Quality.Metrics
import HostBootstrap.Quality.SourceParser (parseModuleSource)
import Paths_hostbootstrap_quality (getDataFileName)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

data Example = Example String String String String (Maybe String) (Maybe String)

instance FromJSON Example where
    parseJSON = withObject "readability example" parseExample

parseExample :: Object -> Parser Example
parseExample row = do
    name <- row .: "id"
    outcome <- row .: "outcome"
    review <- row .: "review"
    source <- row .: "source"
    rule <- row .:? "rule"
    level <- row .:? "level"
    pure (Example name outcome review source rule level)

calibrationTests :: IO TestTree
calibrationTests = do
    development <- load "readability-calibration.json"
    holdout <- load "readability-holdout.json"
    pure $
        testGroup
            "Readability calibration"
            [ testCase "corpus and holdout have distinct identities" (verifyCorpusSizes development holdout)
            , testGroup "Corpus" (map exampleCase development)
            , testGroup "Holdout" (map exampleCase holdout)
            ]
  where
    load name = getDataFileName ("policy/" ++ name) >>= eitherDecodeFileStrict' >>= either (ioError . userError) pure

verifyCorpusSizes :: [Example] -> [Example] -> IO ()
verifyCorpusSizes development holdout = do
    let identities = [name | Example name _ _ _ _ _ <- development ++ holdout]
        size = length identities
    identities @?= nub identities
    assertBool "expected 15–30 examples and a reserved holdout" (size >= 15 && size <= 30 && not (null holdout))

exampleCase :: Example -> TestTree
exampleCase (Example name outcome rationale source rule level) = testCase name $ do
    parsed <- parseModuleSource [] (name ++ ".hs") source >>= either assertFailure pure
    let observations = concatMap findingMetrics (coreFindings parsed)
        levels = map severity observations
        expected = case outcome of
            "accepted" -> Hard `notElem` levels && Warning `notElem` levels
            "borderline" -> Hard `notElem` levels && Warning `elem` levels
            "rejected" -> Hard `elem` levels
            _ -> False
    assertBool (unwords [rationale, "Observed", show observations]) expected
    case (rule, level) of
        (Nothing, Nothing) -> pure ()
        (Just rule', Just level') ->
            assertBool (unwords ["Missing", rule', level']) (any (matchesMeasurement rule' level') observations)
        _ -> assertFailure "a measurement expectation requires both a rule and a level"

matchesMeasurement :: String -> String -> Measurement -> Bool
matchesMeasurement rule level metric = show (measuredRule metric) == rule && show (severity metric) == level
