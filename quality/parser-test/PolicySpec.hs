{-# LANGUAGE OverloadedStrings #-}

module PolicySpec (policyTests) where

import Data.Aeson (Value, encode, object, (.=))
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Lazy as Lazy
import Data.List (isInfixOf)
import qualified Data.Text as Text
import Data.Time.Calendar (Day, fromGregorian)
import HostBootstrap.Quality.Digest (sha256Hex)
import HostBootstrap.Quality.Expressions
import HostBootstrap.Quality.Metrics
import HostBootstrap.Quality.ReadabilityPolicy
import HostBootstrap.Quality.Report
import Paths_hostbootstrap_quality (getDataFileName)
import System.Directory (copyFile)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (readProcessWithExitCode)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

policyTests :: TestTree
policyTests =
    testGroup
        "Readability policy"
        [ testCase "catalog thresholds match the executable versions" catalogCase
        , testCase "reviewed baseline holds the accepted maximum and exact scope" baselineCase
        , testCase "untrusted bytes, broad scope and duplicate matches fail" ambiguityCase
        , testCase "expired exceptions fail and warning rationale stays visible" exceptionCase
        , testCase "the CLI returns zero, one and two with analysis coverage" commandCase
        , testCase "a shared source roster keeps all selected local bindings and detects absent declarations" declarationSelectionCase
        ]

catalogCase :: IO ()
catalogCase = do
    bytes <- getDataFileName "policy/readability.json" >>= ByteString.readFile
    validateCatalog bytes @?= Right ()
    assertLeft (validateCatalog "{\"policy_version\":1,\"rules\":{}}")

baselineCase :: IO ()
baselineCase = do
    trusted <- review [record "baseline" "Fixture.hs" 61 Nothing]
    let stable = finding 61 Hard
        cases = [(stable, 0), (finding 62 Hard, 1), (stable{findingBinding = "different"}, 1)]
    mapM_
        ( \(candidate, expected) -> do
            let findings' = [("Fixture", candidate)]
            decisions <- either assertFailure pure (assess today trusted findings')
            reportExit decisions (report findings') @?= expected
        )
        cases

ambiguityCase :: IO ()
ambiguityCase = do
    let exact = record "baseline" "Fixture.hs" 61 Nothing
        valid = document [exact]
        broader = document [record "baseline" "*.hs" 61 Nothing]
        doubled = document [exact, exact]
        selected = ("Fixture", finding 61 Hard)
    assertLeft (loadReviews "fixture" "other-digest" valid)
    assertLeft (loadReviews "wrong profile" (sha256Hex valid) valid)
    assertLeft (loadReviews "fixture" (sha256Hex broader) broader)
    assertLeft (loadReviews "fixture" (sha256Hex doubled) doubled)
    trusted <- review [exact]
    assertLeft (assess today trusted [selected, selected])

exceptionCase :: IO ()
exceptionCase = do
    let hard = [("Fixture", finding 61 Hard)]
        warning = [("Fixture", finding 31 Warning)]
    expired <- review [record "exception" "Fixture.hs" 61 (Just "2026-12-13")]
    timely <- review [record "exception" "Fixture.hs" 61 (Just "2026-12-14")]
    rationale <- review [record "warning-rationale" "Fixture.hs" 31 Nothing]
    old <- either assertFailure pure (assess today expired hard)
    new <- either assertFailure pure (assess today timely hard)
    retained <- either assertFailure pure (assess today rationale warning)
    reportExit old (report hard) @?= 1
    reportExit new (report hard) @?= 0
    reportExit retained (report warning) @?= 0
    assertBool "retained warning remains visible" ("retained-warning" `isInfixOf` renderHumanWith retained (report warning))

commandCase :: IO ()
commandCase = withSystemTempDirectory "hb-readability-command" verifyCommandOutcomes

verifyCommandOutcomes :: FilePath -> IO ()
verifyCommandOutcomes root = do
    arguments <- prepareCommandProject root
    let source nodes = "subject = " ++ unwords ("collect" : replicate (nodes - 2) "value")
        cases =
            [ (source 31, ExitSuccess, "\"disposition\":\"visible-warning\"")
            , (source 61, ExitFailure 1, "\"disposition\":\"outstanding\"")
            , ("subject =", ExitFailure 2, "\"failed\":[{")
            ]
    mapM_ (check arguments) cases
    (invalid, _, _) <- readProcessWithExitCode "hostbootstrap-readability" [] ""
    invalid @?= ExitFailure 2
  where
    check arguments (source, status, output) = do
        writeFile (root </> "Fixture.hs") (unlines ["module Fixture where", source])
        checkCommand arguments status output

prepareCommandProject :: FilePath -> IO [String]
prepareCommandProject root = do
    writeFile
        (root </> "fixture.cabal")
        ( unlines
            [ "cabal-version: 3.12"
            , "name: fixture"
            , "version: 0.1"
            , "library"
            , "  default-language: Haskell2010"
            , "  exposed-modules: Fixture"
            ]
        )
    catalog <- getDataFileName "policy/readability.json"
    copyFile catalog (root </> "catalog.json")
    pure ["--root", root, "--package", "fixture.cabal", "--catalog", "catalog.json", "--json"]

declarationSelectionCase :: IO ()
declarationSelectionCase = withSystemTempDirectory "hb-readability-roster" verifyDeclarationSelection

verifyDeclarationSelection :: FilePath -> IO ()
verifyDeclarationSelection root = do
    arguments <- prepareCommandProject root
    let longCall = unwords ("collect" : replicate 59 "value")
        input =
            [ "{-# LANGUAGE Arrows #-}"
            , "module Fixture where"
            , "first = ready"
            , "second = worker input"
            , "  where worker input = " ++ longCall
            , "later = proc x -> returnA -< x"
            ]
    writeFile (root </> "Fixture.hs") (unlines input)
    let selected = arguments ++ ["--sources", "owned.txt"]
    checkCommand arguments (ExitFailure 2) "unsupported expression HsProc"
    checkRoster selected ["Fixture.hs\tfirst"] ExitSuccess "\"findings\":[]"
    checkRoster selected ["Fixture.hs\tfirst", "Fixture.hs\tsecond"] (ExitFailure 1) "\"binding\":\"worker\""
    checkRoster selected ["Fixture.hs\tabsent"] (ExitFailure 2) "required declarations are missing: absent"
    checkRoster selected ["Fixture.hs", "Fixture.hs\tfirst"] (ExitFailure 2) "overlapping or malformed source roster entry"
  where
    checkRoster arguments paths status output = do
        writeFile (root </> "owned.txt") (unlines paths)
        checkCommand arguments status output

checkCommand :: [String] -> ExitCode -> String -> IO ()
checkCommand arguments expected output = do
    (actual, stdout, stderr) <- readProcessWithExitCode "hostbootstrap-readability" arguments ""
    assertBool (stdout ++ stderr) (actual == expected && output `isInfixOf` stdout)

assertLeft :: Either String a -> IO ()
assertLeft result = case result of
    Left _ -> pure ()
    Right _ -> assertFailure "expected refusal"

today :: Day
today = fromGregorian 2026 12 14

report :: [(String, Finding)] -> Report
report = Report "fixture" (Coverage ["Fixture.hs"] [] [])

finding :: Int -> Severity -> Finding
finding value level = Finding "subject" BindingBody (SourceSpan "Fixture.hs" (2, 3) (2, 8)) digest [Measurement READ001 value level]

digest :: Text.Text
digest = Text.replicate 64 "a"

review :: [Value] -> IO TrustedReviews
review rows = let bytes = document rows in either assertFailure pure (loadReviews "fixture" (sha256Hex bytes) bytes)

document :: [Value] -> ByteString.ByteString
document rows =
    Lazy.toStrict $
        encode $
            object
                [ "policy_version" .= policyVersion
                , "metric_version" .= metricVersion
                , "threshold_version" .= thresholdVersion
                , "checker_version" .= checkerVersion
                , "parser_version" .= parserVersion
                , "configuration" .= ("fixture" :: String)
                , "reviews" .= rows
                ]

record :: String -> FilePath -> Int -> Maybe Text.Text -> Value
record kind path maximum' expiry =
    object
        [ "path" .= path
        , "module" .= ("Fixture" :: String)
        , "binding" .= ("subject" :: String)
        , "role" .= show BindingBody
        , "fingerprint" .= digest
        , "rule" .= show READ001
        , "kind" .= kind
        , "maximum" .= maximum'
        , "expires" .= expiry
        , "reason" .= ("Fixture rationale" :: String)
        , "requester" .= ("author" :: String)
        , "reviewer" .= ("reviewer" :: String)
        , "review_reference" .= ("control-approval" :: String)
        ]
