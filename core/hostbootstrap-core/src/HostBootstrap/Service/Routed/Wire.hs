{-# LANGUAGE OverloadedStrings #-}

{- | The decoders for the inputs of the routed service coverage contract.

The inventory, the test runner's JSON report, the service's request journal and its stored notes
arrive as bytes.  Bytes are read as UTF-8 and never through the locale, fields the contract does
not read are ignored, and a field that is missing or of the wrong type refuses with its JSON path
(@$.config.forbidOnly@), so a runner that changes its report shape is refused, not guessed at.

The runner's report nests suites, specs and tests.  A spec title names a case
(@journey:<name> variant:<name>@) and the project names its engine; anything else is kept as an
'Unknown' reference so admission can refuse it by name.
-}
module HostBootstrap.Service.Routed.Wire (
    decodeInventory,
    decodeDiscovery,
    decodeReport,
    decodeJournal,
    decodeStored,
    decodeRoutes,
)
where

import Control.Monad (unless, zipWithM)
import Data.Aeson (
    FromJSON (parseJSON),
    Object,
    Value,
    eitherDecodeStrict,
    toJSON,
    withArray,
    withObject,
    withText,
 )
import Data.Aeson.Key (Key)
import qualified Data.Aeson.KeyMap as KeyMap
import Data.Aeson.Types (JSONPathElement (Index, Key), Parser, formatPath, iparseEither, (<?>))
import Data.Bifunctor (first)
import Data.ByteString (ByteString)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Char8 as Char8
import Data.Char (isAsciiLower, isDigit)
import Data.Foldable (toList)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as Encoding
import Data.Text.Encoding.Error (lenientDecode)
import HostBootstrap.Service.Routed

-- | The service-owned inventory: @service@, @authority@, @surfaces@ and @journeys@.
decodeInventory :: ByteString -> Either Refusal Inventory
decodeInventory = decodeWith $ withObject "inventory" $ \object ->
    Inventory
        <$> required object "service"
        <*> required object "authority"
        <*> within object "surfaces" (list surface)
        <*> within object "journeys" (list journey)

-- | The output of the runner's list mode: the forbid-only echo, the project names and every test.
decodeDiscovery :: ByteString -> Either Refusal Discovery
decodeDiscovery = decodeWith $ withObject "discovery" $ \object -> do
    refuseErrors object
    (forbidOnly, projects) <- within object "config" $ withObject "config" $ \config ->
        (,) <$> required config "forbidOnly" <*> within config "projects" (list (withObject "project" (`required` "name")))
    Discovery forbidOnly projects <$> tests object (\ref test -> Listed ref . (== ("passed" :: Text)) <$> required test "expectedStatus")

-- | The output of a run with the runner's exit code: every attempt and its terminal observation.
decodeReport :: Int -> ByteString -> Either Refusal Report
decodeReport code = decodeWith $ withObject "report" $ \object -> do
    refuseErrors object
    Report code <$> tests object (\ref test -> Reported ref <$> within test "results" (list attempt))

-- | The service's request journal, one JSON object per line.
decodeJournal :: ByteString -> Either Refusal [Hit]
decodeJournal = decodeLines $ withObject "hit" $ \object ->
    Hit
        <$> required object "route"
        <*> required object "status"
        <*> required object "host"
        <*> required object "agent"
        <*> required object "token"
        <*> required object "deployment"

-- | The tokens of the service's stored notes, one JSON object per line.
decodeStored :: ByteString -> Either Refusal [Text]
decodeStored = decodeLines $ withObject "note" $ \object -> required object "token" <* (required object "text" :: Parser Text)

-- | The routes the service reports serving, one @METHOD /template@ per non-blank line.
decodeRoutes :: ByteString -> [Text]
decodeRoutes bytes = filter (not . Text.null) (map Text.strip (Text.lines (Encoding.decodeUtf8With lenientDecode bytes)))

decodeWith :: (Value -> Parser a) -> ByteString -> Either Refusal a
decodeWith parser bytes = either (const (Left (Undecodable "$"))) (decodeValue parser) (eitherDecodeStrict bytes)

decodeValue :: (Value -> Parser a) -> Value -> Either Refusal a
decodeValue parser value = first (Undecodable . Text.pack . formatPath . fst) (iparseEither parser value)

decodeLines :: (Value -> Parser a) -> ByteString -> Either Refusal [a]
decodeLines parser bytes = traverse (decodeWith pure) (filter (not . ByteString.null) (Char8.lines bytes)) >>= decodeValue (list parser) . toJSON

-- | Read a key and parse its value, naming the key in the path of any failure, missing included.
within :: Object -> Key -> (Value -> Parser a) -> Parser a
within object key parser = maybe (fail "missing") parser (KeyMap.lookup key object) <?> Key key

required :: (FromJSON a) => Object -> Key -> Parser a
required object key = within object key parseJSON

list :: (Value -> Parser a) -> Value -> Parser [a]
list parser = withArray "array" (zipWithM (\index item -> parser item <?> Index index) [0 ..] . toList)

surface :: Value -> Parser Surface
surface = withObject "surface" $ \object -> Surface <$> required object "name" <*> required object "route" <*> within object "kind" kind

journey :: Value -> Parser Journey
journey = withObject "journey" $ \object ->
    Journey
        <$> required object "name"
        <*> required object "actor"
        <*> within object "kind" kind
        <*> required object "surfaces"
        <*> required object "variants"
        <*> required object "assertions"
        <*> within object "effects" (list (withObject "effect" (\effect -> Effect <$> required effect "route" <*> required effect "status")))
        <*> required object "stores"

kind :: Value -> Parser Kind
kind = withText "kind" $ \name -> maybe (fail "kind") pure (lookup name [("browsed", Browsed), ("requested", Requested)])

refuseErrors :: Object -> Parser ()
refuseErrors object = within object "errors" (list pure) >>= \errors -> unless (null errors) (fail "errors" <?> Key "errors")

-- | Every test of every spec of every suite, with the case or unknown reference its title and project make.
tests :: Object -> (Ref -> Object -> Parser a) -> Parser [a]
tests report build = concat <$> within report "suites" (list (suite build))

suite :: (Ref -> Object -> Parser a) -> Value -> Parser [a]
suite build = withObject "suite" $ \object -> do
    own <- within object "specs" (list (spec build))
    nested <- maybe (pure []) (const (within object "suites" (list (suite build)))) (KeyMap.lookup "suites" object)
    pure (concat own ++ concat nested)

spec :: (Ref -> Object -> Parser a) -> Value -> Parser [a]
spec build = withObject "spec" $ \object -> do
    title <- required object "title"
    within object "tests" $ list $ withObject "test" $ \test -> do
        project <- required test "projectName"
        build (reference title project) test

reference :: Text -> Text -> Ref
reference title project = fromMaybe (Unknown title project) $ do
    engine <- projectEngine project
    [journeyPart, variantPart] <- Just (Text.splitOn " " title)
    name <- Text.stripPrefix "journey:" journeyPart
    variant <- Text.stripPrefix "variant:" variantPart
    if identifier name && identifier variant then Just (Known (CaseId name variant engine)) else Nothing

identifier :: Text -> Bool
identifier name = not (Text.null name) && Text.all (\c -> isAsciiLower c || isDigit c || c == '-') name

attempt :: Value -> Parser Attempt
attempt = withObject "result" $ \object -> Attempt <$> within object "status" status <*> within object "stdout" observation

status :: Value -> Parser Status
status = withText "status" $ \name ->
    maybe (fail "status") pure (lookup name [("passed", Passed), ("failed", Failed), ("timedOut", TimedOut), ("skipped", Skipped), ("interrupted", Interrupted)])

-- | The one terminal observation a case printed to its standard output, if it printed one.
observation :: Value -> Parser (Maybe Seen)
observation value = do
    chunks <- list (withObject "chunk" (\chunk -> maybe (pure "") parseJSON (KeyMap.lookup "text" chunk))) value
    case [rest | line <- concatMap Text.lines chunks, Just rest <- [Text.stripPrefix "routed-seen " line]] of
        [] -> pure Nothing
        [rest] -> either (const (fail "observation")) (fmap Just . withObject "observation" seen) (eitherDecodeStrict (Encoding.encodeUtf8 rest))
        _ -> fail "observation"
  where
    seen object = Seen <$> required object "run" <*> required object "deployment" <*> required object "assertions"
