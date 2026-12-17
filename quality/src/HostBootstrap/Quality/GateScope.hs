{-# LANGUAGE OverloadedStrings #-}

-- | An authored phase scope and the candidate bytes its gate evidence covers.
module HostBootstrap.Quality.GateScope (
    phaseScopePath,
    measurePhaseScope,
    normativePhase,
)
where

import Control.Monad (unless)
import Data.Aeson (FromJSON (..), Object, encode, withObject, (.!=), (.:), (.:?))
import qualified Data.Aeson.KeyMap as KeyMap
import Data.Aeson.Types (Parser)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Lazy as LazyByteString
import Data.Char (isDigit)
import Data.List (elemIndices, isPrefixOf, nub, sort)
import qualified Data.Set as Set
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import qualified Data.Yaml as Yaml
import HostBootstrap.Quality.Digest (DigestError (..), frameWire, measureScopedPathSetDigest, renderDigestError)
import HostBootstrap.Quality.Policy (policyVersion, safeProjectPath)
import System.Directory (canonicalizePath, doesDirectoryExist, doesFileExist)
import System.FilePath (takeDirectory, takeExtension, takeFileName, (</>))
import Text.Read (readMaybe)

data GateScope = GateScope
    { scopePhase :: Int
    , scopeRelease :: String
    , scopeCommands :: [GateCommand]
    , scopeCases :: [String]
    , scopeMutations :: [String]
    , scopeTools :: [(String, String)]
    , scopeInputs :: [FilePath]
    , scopeOracles :: [FilePath]
    , scopeFragments :: [SourceFragment]
    }

data SourceFragment = SourceFragment
    { fragmentPath :: FilePath
    , fragmentStart :: Text.Text
    , fragmentEnd :: Text.Text
    }
    deriving (Eq, Ord)

data GateCommand = GateCommand
    { commandDirectory :: FilePath
    , commandArguments :: [String]
    }
    deriving (Eq)

instance FromJSON GateScope where
    parseJSON = withObject "phase scope" parseScope

parseScope :: Object -> Parser GateScope
parseScope fields = do
    let keys = ["phase", "release", "commands", "cases", "mutations", "tools", "inputs", "oracles", "fragments"]
    unless (all (`elem` keys) (KeyMap.keys fields)) (fail "unknown phase scope key")
    phase <- fields .: "phase"
    release <- fields .: "release"
    commands <- fields .: "commands"
    cases <- fields .: "cases"
    mutations <- fields .: "mutations"
    tools <- fields .: "tools"
    inputs <- fields .: "inputs"
    oracles <- fields .: "oracles"
    fragments <- fields .:? "fragments" .!= []
    pure (GateScope phase release commands cases mutations tools inputs oracles fragments)

instance FromJSON SourceFragment where
    parseJSON = withObject "source fragment" parseFragment

parseFragment :: Object -> Parser SourceFragment
parseFragment fields = do
    unless (all (`elem` ["path", "start", "end"]) (KeyMap.keys fields)) (fail "unknown source fragment key")
    SourceFragment <$> fields .: "path" <*> fields .: "start" <*> fields .: "end"

instance FromJSON GateCommand where
    parseJSON = withObject "gate command" $ \object -> do
        unless (all (`elem` ["directory", "argv"]) (KeyMap.keys object)) (fail "unknown gate command key")
        GateCommand <$> object .: "directory" <*> object .: "argv"

phaseScopePath :: Int -> FilePath
phaseScopePath phase = "quality/scopes/" ++ show phase ++ ".yaml"

{- | Seal the authored phase document, exact manifest and resolved inputs.
Setup and execution observations belong to the gate that uses this identity.
-}
measurePhaseScope :: FilePath -> Int -> FilePath -> [FilePath] -> IO (Either String String)
measurePhaseScope project phase document covers
    | phase <= 0 = pure (Left "a product scope must name a positive phase number")
    | not denotesOwner =
        pure (Left ("scope owner is outside its phase document: " ++ document))
    | otherwise = do
        root <- canonicalizePath project
        let manifest = phaseScopePath phase
        if manifest `notElem` covers
            then pure (Left ("**Evidence covers** must name " ++ manifest))
            else do
                loaded <- Yaml.decodeFileWithWarnings (root </> manifest)
                case loaded of
                    Left problem -> pure (Left (Yaml.prettyPrintParseException problem))
                    Right (warnings@(_ : _), _) -> pure (Left (unlines (map show warnings)))
                    Right ([], scope) -> measure root scope
  where
    denotesOwner =
        takeDirectory document == "DEVELOPMENT_PLAN"
            && takeExtension document == ".md"
            && case Text.stripPrefix "phase-" (Text.pack (takeFileName document)) of
                Just name
                    | (digits, suffix) <- Text.span isDigit name
                    , "-" `Text.isPrefixOf` suffix ->
                        readMaybe (Text.unpack digits) == Just phase
                _ -> False
    measure root scope = do
        let support = ["quality/profile.yaml", "documents/documentation_standards.md", "DEVELOPMENT_PLAN/development_plan_standards.md"]
            authored = concat [scopeInputs scope, scopeOracles scope, map fragmentPath (scopeFragments scope)]
            paths = nub (document : support ++ covers ++ authored)
            errors = validateScope phase scope covers (document : support)
        case errors ++ ["invalid repository input: " ++ path | path <- paths, not (safeProjectPath path)] of
            problem : _ -> pure (Left problem)
            [] -> do
                missingDirectories <- filterMissingDirectories root (scopeCommands scope)
                missingOracles <- filterMissingFiles root (scopeOracles scope)
                missingFragments <- filterMissingFragments root (scopeFragments scope)
                case concat [missingDirectories, missingOracles, missingFragments] of
                    problem : _ -> pure (Left problem)
                    [] -> do
                        measured <- measureScopedPathSetDigest (projectBytes (phaseScopePath phase) scope) root paths
                        pure (either (Left . renderDigestError) (Right . Text.unpack) measured)

validateScope :: Int -> GateScope -> [FilePath] -> [FilePath] -> [String]
validateScope phase scope covers fixed = concat [identityErrors, commandErrors, evidenceErrors, fragmentErrors]
  where
    commands = scopeCommands scope
    identityErrors =
        [concat ["scope owner is ", show (scopePhase scope), "; expected ", show phase] | scopePhase scope /= phase]
            ++ ["scope declares unknown policy release " ++ scopeRelease scope | scopeRelease scope /= policyVersion]
    commandErrors =
        concat
            [ ["gate commands must be nonempty and unique" | null commands || nub commands /= commands]
            , ["invalid gate command directory: " ++ cwd | command <- commands, let cwd = commandDirectory command, cwd /= ".", not (safeProjectPath cwd)]
            , ["gate command has no program" | command <- commands, not (hasProgram (commandArguments command))]
            ]
    evidenceErrors =
        concat
            [ problems "case selectors" (scopeCases scope)
            , problems "mutation IDs" (scopeMutations scope)
            , problems "tool names" (map fst (scopeTools scope))
            , ["tool pin has no version: " ++ tool | (tool, version) <- scopeTools scope, blank version]
            , problems "authored inputs" (scopeInputs scope)
            , problems "oracle paths" (scopeOracles scope)
            , problems "header covers" covers
            ]
    wholeFiles = concat [scopeInputs scope, scopeOracles scope, covers, fixed]
    fragmentErrors = checkFragments wholeFiles (scopeFragments scope)
    blank = Text.null . Text.strip . Text.pack
    hasProgram (program : arguments) = not (blank program) && all (notElem '\0') (program : arguments)
    hasProgram [] = False
    problems name values =
        [ name ++ " must be nonempty, unique and contain no empty entries"
        | null values || any blank values || length values /= Set.size (Set.fromList values)
        ]

checkFragments :: [FilePath] -> [SourceFragment] -> [String]
checkFragments wholeFiles fragments = concat [duplicates, conflicts, badMarkers]
  where
    duplicates = ["duplicate source fragments" | nub fragments /= fragments]
    conflicts = ["source fragment also selects the whole file: " ++ path | path <- nub (map fragmentPath fragments), any (includes path) wholeFiles]
    includes path whole = path == whole || (whole ++ "/") `isPrefixOf` path
    badMarkers = ["source fragment needs two distinct literal lines: " ++ fragmentPath fragment | fragment <- fragments, not (valid fragment)]
    valid fragment = fragmentStart fragment /= fragmentEnd fragment && all singleLine [fragmentStart fragment, fragmentEnd fragment]
    singleLine value = not (Text.null (Text.strip value)) && not (Text.any (`elem` ("\r\n\0" :: String)) value)

filterMissingDirectories :: FilePath -> [GateCommand] -> IO [String]
filterMissingDirectories root commands =
    concat <$> traverse check (nub (map commandDirectory commands))
  where
    check directory = do
        exists <- doesDirectoryExist (root </> directory)
        pure ["gate command directory is missing: " ++ directory | not exists]

filterMissingFiles :: FilePath -> [FilePath] -> IO [String]
filterMissingFiles root paths = concat <$> traverse check paths
  where
    check path = do
        exists <- doesFileExist (root </> path)
        pure ["oracle file is missing: " ++ path | not exists]

filterMissingFragments :: FilePath -> [SourceFragment] -> IO [String]
filterMissingFragments root fragments = concat <$> traverse check (nub (map fragmentPath fragments))
  where
    check path = do
        exists <- doesFileExist (root </> path)
        pure ["source fragment requires a file: " ++ path | not exists]

canonicalScope :: GateScope -> ByteString.ByteString
canonicalScope scope = LazyByteString.toStrict $ case fragments of
    [] -> encode scopeFields
    _ -> encode (scopeFields, fragments)
  where
    fragments = [(fragmentPath fragment, fragmentStart fragment, fragmentEnd fragment) | fragment <- sort (scopeFragments scope)]
    scopeFields =
        ( scopePhase scope
        , scopeRelease scope
        , [(commandDirectory spec, commandArguments spec) | spec <- scopeCommands scope]
        , scopeCases scope
        , scopeMutations scope
        , sort (scopeTools scope)
        , sort (scopeInputs scope)
        , sort (scopeOracles scope)
        )

projectBytes :: FilePath -> GateScope -> FilePath -> ByteString.ByteString -> Either DigestError ByteString.ByteString
projectBytes manifest scope path contents
    | path == manifest = projectManifest path scope contents
    | not (null fragments) = projectFragments path fragments contents
    | "DEVELOPMENT_PLAN/phase-" `Text.isPrefixOf` Text.pack path && takeExtension path == ".md" =
        project normativePhase
    | path == "DEVELOPMENT_PLAN/README.md" = project normativeIndex
    | otherwise = Right contents
  where
    fragments = filter ((== path) . fragmentPath) (scopeFragments scope)
    project projection = case TextEncoding.decodeUtf8' contents of
        Left _ -> Left (DigestPathUnavailable (Text.pack (path ++ ": malformed UTF-8")))
        Right document -> Right (TextEncoding.encodeUtf8 (projection (Text.replace "\r\n" "\n" document)))

projectManifest :: FilePath -> GateScope -> ByteString.ByteString -> Either DigestError ByteString.ByteString
projectManifest path scope contents = case Yaml.decodeEither' contents of
    Right measured | canonicalScope measured == expected -> Right expected
    _ -> Left (DigestPathUnavailable (Text.pack (path ++ ": scope changed during measurement")))
  where
    expected = canonicalScope scope

projectFragments :: FilePath -> [SourceFragment] -> ByteString.ByteString -> Either DigestError ByteString.ByteString
projectFragments path fragments contents = do
    decoded <- either (const (Left (failure "malformed UTF-8"))) Right (TextEncoding.decodeUtf8' contents)
    let source = Text.lines decoded
    regions <- sort <$> traverse (fragmentRange source) fragments
    unless (nonoverlapping regions) (Left (failure "source fragments overlap"))
    pure (ByteString.concat (map (frameWire . extract source) regions))
  where
    failure reason = DigestPathUnavailable (Text.pack path <> ": " <> reason)
    fragmentRange source fragment = do
        start <- locate source (fragmentStart fragment)
        end <- locate source (fragmentEnd fragment)
        unless (start < end) (Left (failure "source fragment end precedes its start"))
        pure (start, end)
    locate source marker = case elemIndices marker source of
        [line] -> Right line
        _ -> Left (failure ("source marker must appear exactly once: " <> marker))
    nonoverlapping regions = and (zipWith (\(_, end) (start, _) -> end <= start) regions (drop 1 regions))
    extract source (start, end) = TextEncoding.encodeUtf8 (Text.unlines (take (end - start) (drop start source)))

{- | Remove the typed progress fields and keep the exact text of the remaining
lines. Fenced code is preserved when it uses a heading or field as a literal.
-}
normativePhase :: Text.Text -> Text.Text
normativePhase =
    Text.unlines . map fst . project . markFences Nothing . Text.lines
  where
    project lines' =
        let (header, body) = break (maybe False ((>= 2) . fst) . heading) lines'
         in stripFields True header ++ sections False False body
    sections _ _ [] = []
    sections inSprints inSprint (line : rest) = case heading line of
        Just (2, title) -> phaseSection title line rest
        Just (3, title)
            | inSprints && isSprint title -> sprintSection line rest
            | otherwise -> line : sections inSprints False rest
        Just (4, title)
            | inSprint && title `elem` ["Validation", "Remaining Work"] ->
                sections inSprints inSprint (dropWhile (not . opensSection 4) rest)
        _ -> line : sections inSprints inSprint rest
    phaseSection title line rest
        | title `elem` ["Remaining Work", "Recorded runs"] = sections False False (dropWhile (not . opensSection 2) rest)
        | otherwise = line : sections (title == "Sprints") False rest
    sprintSection line rest = titleLine : (stripFields False header ++ sections True True body)
      where
        titleLine = (stripSprintStatus (fst line), True)
        (header, body) = break (opensSection 4) rest
    isSprint title = case Text.stripPrefix "Sprint " title of
        Nothing -> False
        Just rest ->
            case Text.span isDigit rest of
                (major, suffix) ->
                    not (Text.null major)
                        && case Text.stripPrefix "." suffix of
                            Just minor -> not (Text.null (Text.takeWhile isDigit minor))
                            Nothing -> False
    stripSprintStatus line = case [before | status <- [" [Done]", " [Active]", " [Planned]"], Just before <- [Text.stripSuffix status line]] of
        before : _ -> before
        [] -> line

stripFields :: Bool -> [(Text.Text, Bool)] -> [(Text.Text, Bool)]
stripFields _ [] = []
stripFields phaseHeader (line@(raw, eligible) : rest)
    | eligible && "**Status**:" `Text.isPrefixOf` raw = stripFields phaseHeader rest
    | eligible && phaseHeader && "**Gate evidence**:" `Text.isPrefixOf` raw =
        stripFields phaseHeader (dropWhile continuation rest)
    | otherwise = line : stripFields phaseHeader rest
  where
    continuation (text, outside) =
        outside
            && not (Text.null (Text.strip text))
            && not (any (`Text.isPrefixOf` Text.stripStart text) ["**", "#", ">"])

opensSection :: Int -> (Text.Text, Bool) -> Bool
opensSection level = maybe False ((<= level) . fst) . heading

heading :: (Text.Text, Bool) -> Maybe (Int, Text.Text)
heading (raw, eligible)
    | eligible
    , let (hashes, suffix) = Text.span (== '#') raw
    , not (Text.null hashes)
    , Just title <- Text.stripPrefix " " suffix =
        Just (Text.length hashes, Text.strip title)
    | otherwise = Nothing

markFences :: Maybe (Char, Int) -> [Text.Text] -> [(Text.Text, Bool)]
markFences _ [] = []
markFences current (raw : rest) = (raw, outside) : markFences next rest
  where
    (indent, line) = Text.span (== ' ') raw
    fence = do
        (marker, _) <- Text.uncons line
        let (run, suffix) = Text.span (== marker) line
        if Text.length indent <= 3 && (marker == '`' || marker == '~') && Text.length run >= 3
            then Just (marker, Text.length run, suffix)
            else Nothing
    (outside, next) = case (current, fence) of
        (Nothing, Just (marker, count, _)) -> (False, Just (marker, count))
        (Just (marker, count), Just (closing, size, suffix))
            | marker == closing && size >= count && Text.null (Text.strip suffix) -> (False, Nothing)
        _ -> (current == Nothing, current)

normativeIndex :: Text.Text -> Text.Text
normativeIndex = Text.unlines . project False . markFences Nothing . Text.lines
  where
    project _ [] = []
    project inTable (line@(raw, _) : rest) =
        let table = case heading line of
                Just (2, title) -> title == "Current Phase Status"
                _ -> inTable
         in (if table then stripCells line else raw) : project table rest
    stripCells (raw, True) = case Text.splitOn "|" raw of
        ["", number, name, status, substrate, _open, ""]
            | let digits = Text.strip number
            , not (Text.null digits) && Text.all isDigit digits
            , Text.strip status `elem` ["Done", "Active", "Planned"] ->
                Text.intercalate "|" ["", number, name, "", substrate, "", ""]
        _ -> raw
    stripCells (raw, False) = raw
