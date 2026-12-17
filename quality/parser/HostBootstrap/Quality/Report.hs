{-# LANGUAGE OverloadedStrings #-}

-- | Versioned, deterministic output for one selected source profile.
module HostBootstrap.Quality.Report (
    Report (..),
    Coverage (..),
    renderJSON,
    renderJSONWith,
    renderHuman,
    renderHumanWith,
    reportExit,
) where

import Data.Aeson (Value, encode, object, (.=))
import qualified Data.ByteString.Lazy as ByteString
import qualified Data.Text as Text
import HostBootstrap.Quality.Expressions (SourceSpan (..))
import HostBootstrap.Quality.Metrics
import HostBootstrap.Quality.ReadabilityPolicy

data Coverage = Coverage
    { analyzed :: [FilePath]
    , excluded :: [(FilePath, String)]
    , failed :: [(FilePath, String)]
    }
    deriving (Eq, Show)

data Report = Report
    { configuration :: String
    , coverage :: Coverage
    , findings :: [(String, Finding)]
    }
    deriving (Eq, Show)

renderJSON :: Report -> ByteString.ByteString
renderJSON = renderJSONWith mempty

renderJSONWith :: Decisions -> Report -> ByteString.ByteString
renderJSONWith decisions report =
    encode $
        object
            [ "schema_version" .= (1 :: Int)
            , "policy_version" .= policyVersion
            , "metric_version" .= metricVersion
            , "threshold_version" .= thresholdVersion
            , "checker_version" .= checkerVersion
            , "parser_version" .= parserVersion
            , "configuration" .= configuration report
            , "coverage" .= coverageValue (coverage report)
            , "findings" .= map (findingValue decisions) (findings report)
            ]

coverageValue :: Coverage -> Value
coverageValue scope =
    object
        ["analyzed" .= analyzed scope, "excluded" .= map detail (excluded scope), "failed" .= map detail (failed scope)]
  where
    detail (path, reason) = object ["path" .= path, "reason" .= reason]

findingValue :: Decisions -> (String, Finding) -> Value
findingValue decisions (moduleName, finding) =
    object
        [ "module" .= moduleName
        , "binding" .= findingBinding finding
        , "role" .= show (findingRole finding)
        , "path" .= spanFile location
        , "start" .= spanStart location
        , "end" .= spanEnd location
        , "fingerprint" .= findingFingerprint finding
        , "measurements" .= map render (findingMetrics finding)
        ]
  where
    location = findingSpan finding
    render observed = measurementValue (dispositionFor decisions moduleName finding observed) observed

measurementValue :: Disposition -> Measurement -> Value
measurementValue decision observed =
    object
        [ "rule" .= show rule
        , "metric" .= metricName spec
        , "value" .= measuredValue observed
        , "warning_above" .= (fst <$> maxima spec)
        , "error_above" .= (snd <$> maxima spec)
        , "severity" .= show (severity observed)
        , "disposition" .= fst (describeDisposition decision)
        , "rationale" .= snd (describeDisposition decision)
        , "suggestion" .= suggestion spec
        ]
  where
    rule = measuredRule observed
    spec = ruleSpec rule

describeDisposition :: Disposition -> (String, Maybe Text.Text)
describeDisposition decision = case decision of
    Outstanding -> ("outstanding", Nothing)
    VisibleWarning -> ("visible-warning", Nothing)
    AdvisoryOnly -> ("advisory", Nothing)
    ApprovedBaseline reason -> ("reviewed-baseline", Just reason)
    ApprovedException reason -> ("reviewed-exception", Just reason)
    RetainedWarning reason -> ("retained-warning", Just reason)

reportExit :: Decisions -> Report -> Int
reportExit decisions report
    | not (null (failed (coverage report))) = 2
    | any outstanding (findings report) = 1
    | otherwise = 0
  where
    outstanding (moduleName, finding) = any ((== Outstanding) . dispositionFor decisions moduleName finding) (findingMetrics finding)

renderHuman :: Report -> String
renderHuman = renderHumanWith mempty

renderHumanWith :: Decisions -> Report -> String
renderHumanWith decisions report = unlines (concat [header, exclusions, failures, diagnostics])
  where
    scope = coverage report
    header = [configuration report, unwords [show (length (analyzed scope)), "analyzed inputs"]]
    exclusions = map (describe "excluded") (excluded scope)
    failures = map (describe "analysis failure") (failed scope)
    diagnostics = concatMap (showFinding decisions) (findings report)
    describe label (path, reason) = unwords [label, path, "—", reason]

showFinding :: Decisions -> (String, Finding) -> [String]
showFinding decisions (moduleName, finding) = heading : map render (findingMetrics finding)
  where
    location = findingSpan finding
    (line, column) = spanStart location
    path = concat [spanFile location, ":", show line, ":", show column]
    binding = concat [moduleName, ".", findingBinding finding]
    role = concat ["(", show (findingRole finding), ")"]
    heading = unwords [path, binding, role, Text.unpack (findingFingerprint finding)]
    render observed = showMeasurement (dispositionFor decisions moduleName finding observed) observed

showMeasurement :: Disposition -> Measurement -> String
showMeasurement decision observed = unwords (summary ++ configuredLimits ++ [recommendation] ++ rationale)
  where
    rule = measuredRule observed
    spec = ruleSpec rule
    summary = [" ", show rule, show (severity observed), concat ["(", name, ")"], "—", metricName spec]
    limits (working, hard) = concat ["(working ", show working, ", hard ", show hard, ")."]
    configuredLimits = show (measuredValue observed) : maybe [] (pure . limits) (maxima spec)
    recommendation = suggestion spec
    rationale = maybe [] (pure . Text.unpack) reason
    (name, reason) = describeDisposition decision
