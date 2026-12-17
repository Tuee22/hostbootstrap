{-# LANGUAGE OverloadedStrings #-}

-- | Versioned readability policy and independently pinned review records.
module HostBootstrap.Quality.ReadabilityPolicy (
    policyVersion,
    thresholdVersion,
    checkerVersion,
    parserVersion,
    validateCatalog,
    TrustedReviews,
    emptyReviews,
    loadReviews,
    Decisions,
    Disposition (..),
    assess,
    dispositionFor,
) where

import Control.Monad (unless)
import Data.Aeson (FromJSON (..), Object, Value, eitherDecodeStrict', object, withObject, (.:), (.:?), (.=))
import qualified Data.Aeson.Key as Key
import qualified Data.Aeson.KeyMap as KeyMap
import Data.Aeson.Types (Parser)
import qualified Data.ByteString as ByteString
import qualified Data.Map.Strict as Map
import qualified Data.Text as Text
import Data.Time.Calendar (Day)
import HostBootstrap.Quality.Digest (sha256Hex)
import HostBootstrap.Quality.Expressions (spanFile)
import HostBootstrap.Quality.Metrics
import HostBootstrap.Quality.Policy (safeProjectPath)

policyVersion, thresholdVersion :: Int
policyVersion = 1
thresholdVersion = 1

checkerVersion, parserVersion :: String
checkerVersion = "0.1.0.0"
parserVersion = "ghc-lib-parser-9.12.3.20251228/ghc-lib-parser-ex-9.12.0.0"

validateCatalog :: ByteString.ByteString -> Either String ()
validateCatalog bytes = do
    observed <- eitherDecodeStrict' bytes
    unless (observed == catalog) (Left "readability catalog does not match the executable rule versions and thresholds")
  where
    catalog :: Value
    catalog =
        object
            [ "policy_version" .= policyVersion
            , "metric_version" .= metricVersion
            , "threshold_version" .= thresholdVersion
            , "rules" .= Map.fromList [(show rule, entry (ruleSpec rule)) | rule <- [minBound .. maxBound]]
            ]
    entry spec =
        object
            ["metric" .= metricName spec, "warning_above" .= (fst <$> maxima spec), "error_above" .= (snd <$> maxima spec)]

data Scope = Scope FilePath String String Role Text.Text Rule
    deriving (Eq, Ord, Show)

data ReviewKind = Baseline | Exception | WarningRationale
    deriving (Eq, Show)

data Review = Review
    { reviewScope :: Scope
    , reviewKind :: ReviewKind
    , reviewMaximum :: Int
    , reviewExpiry :: Maybe Day
    , reviewReason :: Text.Text
    }

data ReviewDocument = ReviewDocument String [Review]

newtype TrustedReviews = TrustedReviews (Map.Map Scope Review)

emptyReviews :: TrustedReviews
emptyReviews = TrustedReviews Map.empty

loadReviews :: String -> Text.Text -> ByteString.ByteString -> Either String TrustedReviews
loadReviews configuration expected bytes = do
    unless (sha256Hex bytes == expected) (Left "review bytes do not match the independently supplied digest")
    ReviewDocument scope rows <- eitherDecodeStrict' bytes
    unless (scope == configuration) (Left "review applies to a different source configuration")
    let reviews = Map.fromList [(reviewScope row, row) | row <- rows]
    unless (length rows == Map.size reviews) (Left "more than one review applies to the same finding")
    pure (TrustedReviews reviews)

instance FromJSON ReviewDocument where
    parseJSON = withObject "review document" parseReviewDocument

parseReviewDocument :: Object -> Parser ReviewDocument
parseReviewDocument entry = do
    closed ["policy_version", "metric_version", "threshold_version", "checker_version", "parser_version", "configuration", "reviews"] entry
    pin entry "policy_version" policyVersion
    pin entry "metric_version" metricVersion
    pin entry "threshold_version" thresholdVersion
    pin entry "checker_version" checkerVersion
    pin entry "parser_version" parserVersion
    ReviewDocument <$> entry .: "configuration" <*> entry .: "reviews"

instance FromJSON Review where
    parseJSON = withObject "review" parseReview

parseReview :: Object -> Parser Review
parseReview entry = do
    closed ["path", "module", "binding", "role", "fingerprint", "rule", "kind", "maximum", "expires", "reason", "requester", "reviewer", "review_reference"] entry
    scope <- parseScope entry
    kind <- entry .: "kind" >>= choose [("baseline", Baseline), ("exception", Exception), ("warning-rationale", WarningRationale)]
    maximum' <- entry .: "maximum"
    expiry <- entry .:? "expires"
    reason <- nonblank entry "reason"
    checkReviewer entry
    unless (kind /= Exception || expiry /= Nothing) (fail "an exception requires an expiry date")
    unless (validMaximum scope kind maximum') (fail "review maximum does not match the rule and review kind")
    pure (Review scope kind maximum' expiry reason)

checkReviewer :: Object -> Parser ()
checkReviewer entry = do
    requester <- nonblank entry "requester"
    reviewer <- nonblank entry "reviewer"
    _ <- nonblank entry "review_reference"
    unless (Text.toCaseFold requester /= Text.toCaseFold reviewer) (fail "reviewer must be independent of requester")

parseScope :: Object -> Parser Scope
parseScope entry = do
    path <- entry .: "path"
    moduleName <- Text.unpack <$> nonblank entry "module"
    binding <- Text.unpack <$> nonblank entry "binding"
    role <- entry .: "role" >>= choose [(show role', role') | role' <- [BindingBody, Argument, Callback, Alternative, Statement, ComputedField]]
    fingerprint' <- nonblank entry "fingerprint"
    rule <- entry .: "rule" >>= choose [(show rule', rule') | rule' <- [minBound .. maxBound]]
    unless (safeProjectPath path && all (`notElem` ("*?[]" :: String)) path) (fail "review requires one literal project-relative source path")
    unless (Text.length fingerprint' == 64 && Text.all (`elem` ("0123456789abcdef" :: String)) fingerprint') (fail "review requires one normalized fingerprint")
    pure (Scope path moduleName binding role fingerprint' rule)

pin :: (Eq a, FromJSON a) => Object -> Key.Key -> a -> Parser ()
pin fields key expected = do
    actual <- fields .: key
    unless (actual == expected) (fail ("unsupported " ++ Key.toString key))

closed :: [Key.Key] -> Object -> Parser ()
closed allowed fields = unless (all (`elem` allowed) (KeyMap.keys fields)) (fail "unknown review key")

nonblank :: Object -> Key.Key -> Parser Text.Text
nonblank fields key = do
    value <- Text.strip <$> fields .: key
    unless (not (Text.null value)) (fail ("missing " ++ Key.toString key))
    pure value

choose :: [(String, a)] -> String -> Parser a
choose values name = maybe (fail ("unknown review value " ++ name)) pure (lookup name values)

validMaximum :: Scope -> ReviewKind -> Int -> Bool
validMaximum (Scope _ _ _ _ _ rule) kind value = case maxima (ruleSpec rule) of
    Nothing -> False
    Just (working, hard) -> case kind of
        WarningRationale -> value > working && value <= hard
        _ -> value > hard

data Disposition = Outstanding | VisibleWarning | AdvisoryOnly | ApprovedBaseline Text.Text | ApprovedException Text.Text | RetainedWarning Text.Text
    deriving (Eq, Show)

type Decisions = Map.Map Scope Disposition

assess :: Day -> TrustedReviews -> [(String, Finding)] -> Either String Decisions
assess today (TrustedReviews reviews) findings = Map.traverseWithKey resolve (Map.intersectionWith (,) reviews grouped)
  where
    grouped =
        Map.fromListWith
            (++)
            [(scopeOf moduleName finding observed, [observed]) | (moduleName, finding) <- findings, observed <- findingMetrics finding]
    resolve scope (review, observations) = case observations of
        [observed] -> pure (applyReview today review observed)
        _ -> Left ("review matches multiple findings: " ++ show scope)

applyReview :: Day -> Review -> Measurement -> Disposition
applyReview today review observed
    | maybe False (< today) (reviewExpiry review) || measuredValue observed > reviewMaximum review = defaultDisposition observed
    | otherwise = case (reviewKind review, severity observed) of
        (Baseline, Hard) -> ApprovedBaseline (reviewReason review)
        (Exception, Hard) -> ApprovedException (reviewReason review)
        (WarningRationale, Warning) -> RetainedWarning (reviewReason review)
        _ -> defaultDisposition observed

dispositionFor :: Decisions -> String -> Finding -> Measurement -> Disposition
dispositionFor decisions moduleName finding observed =
    Map.findWithDefault (defaultDisposition observed) (scopeOf moduleName finding observed) decisions

defaultDisposition :: Measurement -> Disposition
defaultDisposition observed = case severity observed of
    Hard -> Outstanding
    Warning -> VisibleWarning
    Advisory -> AdvisoryOnly

scopeOf :: String -> Finding -> Measurement -> Scope
scopeOf moduleName finding observed =
    Scope (spanFile (findingSpan finding)) moduleName (findingBinding finding) (findingRole finding) (findingFingerprint finding) (measuredRule observed)
