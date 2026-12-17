module Main (main) where

import Control.Applicative (many, optional, (<**>))
import Control.Exception.Safe (tryAny)
import Control.Monad (foldM, unless)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Lazy.Char8 as Lazy
import Data.Char (isSpace)
import Data.List (nub, sort)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Data.Text as Text
import Data.Time.Clock (getCurrentTime, utctDay)
import Distribution.Parsec (eitherParsec)
import Distribution.System (Platform)
import GHC.IO.Encoding (setLocaleEncoding, utf8)
import HostBootstrap.Quality.Components
import HostBootstrap.Quality.Expressions (parsedName)
import HostBootstrap.Quality.Metrics (coreFindings)
import HostBootstrap.Quality.Policy (safeProjectPath)
import HostBootstrap.Quality.ReadabilityPolicy
import HostBootstrap.Quality.Report
import HostBootstrap.Quality.SourceParser (parseSelectedComponentSource)
import qualified Options.Applicative as Options
import System.Environment (getArgs, getProgName)
import System.Exit (ExitCode (..), exitSuccess, exitWith)
import System.FilePath (takeExtension, (</>))
import System.IO (hPutStrLn, stderr)

data Selection = Selection
    { root :: FilePath
    , cabal :: CabalSelection
    , sourceList :: Maybe FilePath
    , catalog :: FilePath
    , review :: Maybe (FilePath, String)
    , json :: Bool
    }

data CabalSelection = CabalSelection
    { package :: FilePath
    , platform :: Maybe Platform
    , flags :: [(String, Bool)]
    }

main :: IO ()
main = do
    setLocaleEncoding utf8
    arguments <- getArgs
    chosen <- case Options.execParserPure Options.defaultPrefs (Options.info (options <**> Options.helper) Options.fullDesc) arguments of
        Options.Failure failure -> do
            program <- getProgName
            let (message, status) = Options.renderFailure failure program
            case status of
                ExitSuccess -> putStrLn message >> exitSuccess
                ExitFailure _ -> hPutStrLn stderr message >> exitWith (ExitFailure 2)
        result -> Options.handleParseResult result
    result <- tryAny (runSelection chosen)
    let (decisions, report) = case result of
            Left problem -> failureReport (show problem)
            Right (Left problem) -> failureReport problem
            Right (Right output) -> output
    if json chosen then Lazy.putStrLn (renderJSONWith decisions report) else putStr (renderHumanWith decisions report)
    let status = reportExit decisions report
    exitWith (if status == 0 then ExitSuccess else ExitFailure status)
  where
    failureReport problem = (mempty, Report "configuration error" (Coverage [] [] [("configuration", problem)]) [])

options :: Options.Parser Selection
options = liftA2 attachOutput sourceOptions outputOptions
  where
    sourceOptions =
        Selection
            <$> pathOption "root" "CHECKOUT"
            <*> cabalOptions
            <*> optional (pathOption "sources" "SOURCE_LIST")
            <*> pathOption "catalog" "RULE_CATALOG"
    outputOptions = liftA2 (,) (optional reviewOptions) (Options.switch (Options.long "json"))
    reviewOptions = (,) <$> pathOption "review" "REVIEWED_RECORDS" <*> pathOption "review-digest" "TRUSTED_SHA256"
    attachOutput selected (reviewed, jsonOutput) = selected reviewed jsonOutput

cabalOptions :: Options.Parser CabalSelection
cabalOptions = CabalSelection <$> pathOption "package" "CABAL_FILE" <*> optional platformOption <*> many flagOption
  where
    platformOption = Options.option (Options.eitherReader eitherParsec) (Options.long "platform" <> Options.metavar "ARCH-OS")
    flagOption = Options.option (Options.eitherReader parseFlag) (Options.long "flag" <> Options.metavar "+NAME|-NAME")
    parseFlag ('+' : name@(_ : _)) = Right (name, True)
    parseFlag ('-' : name@(_ : _)) = Right (name, False)
    parseFlag _ = Left "expected +NAME or -NAME"

pathOption :: String -> String -> Options.Parser String
pathOption name label = Options.strOption (Options.long name <> Options.metavar label)

runSelection :: Selection -> IO (Either String (Decisions, Report))
runSelection selected = do
    catalogBytes <- readProjectInput ByteString.readFile selected (catalog selected)
    requested <- traverse (readProjectInput (fmap lines . readFile) selected) (sourceList selected)
    let cabalSelection = cabal selected
        profile =
            nativeProfile
                { profilePlatform = maybe (profilePlatform nativeProfile) id (platform cabalSelection)
                , profileFlags = flags cabalSelection
                }
    observed <- readComponents (root selected) (package cabalSelection) profile
    case (validateCatalog catalogBytes, observed, traverse parseRoster requested) of
        (Left problem, _, _) -> pure (Left problem)
        (_, Left problem, _) -> pure (Left problem)
        (_, _, Left problem) -> pure (Left problem)
        (_, Right (components, _), Right roster) -> analyze selected profile roster components

readProjectInput :: (FilePath -> IO a) -> Selection -> FilePath -> IO a
readProjectInput readInput selected path = do
    unless (safeProjectPath path) (ioError (userError ("invalid project path: " ++ path)))
    readInput (root selected </> path)

-- A bare path selects the whole file. A tab after the path selects one
-- complete declaration with all of its local implementations.
type SourceRoster = Map.Map FilePath (Maybe (Set.Set String))

parseRoster :: [String] -> Either String SourceRoster
parseRoster [] = Left "source roster is empty"
parseRoster entries = foldM add Map.empty entries
  where
    add roster entry = do
        let (path, suffix) = break (== '\t') entry
        unless (safeProjectPath path) (Left ("invalid source roster path: " ++ path))
        case (suffix, Map.lookup path roster) of
            ([], Nothing) -> Right (Map.insert path Nothing roster)
            ('\t' : binding, Nothing) | validBinding binding -> insertBinding path binding Set.empty roster
            ('\t' : binding, Just (Just names)) | validBinding binding, Set.notMember binding names -> insertBinding path binding names roster
            _ -> Left ("duplicate, overlapping or malformed source roster entry: " ++ entry)
    validBinding binding = any (not . isSpace) binding && '\t' `notElem` binding
    insertBinding path binding names = Right . Map.insert path (Just (Set.insert binding names))

analyze :: Selection -> Profile -> Maybe SourceRoster -> [Component] -> IO (Either String (Decisions, Report))
analyze selected profile requested components = do
    parsed <- traverse parse (Map.elems (Map.fromList [(configured component path, (component, path)) | (component, path) <- authored, included path]))
    today <- utctDay <$> getCurrentTime
    approved <- case review selected of
        Nothing -> pure (Right emptyReviews)
        Just (path, expected) -> loadReviews config (Text.pack expected) <$> ByteString.readFile path
    let analyzedPaths = sort (nub [path | (path, Right _) <- parsed])
        parserFailures = [(path, message) | (path, Left message) <- parsed]
        rows = nub [(parsedName syntax, finding) | (_, Right syntax) <- parsed, finding <- coreFindings syntax]
        report = Report config (Coverage analyzedPaths (sort (nub skip)) (rosterProblems ++ selectionProblems ++ parserFailures)) rows
    pure $ do
        decisions <- approved >>= \trusted -> assess today trusted rows
        pure (decisions, report)
  where
    config = concat [package (cabal selected), " ", show effectiveProfile, rosterIdentity]
    effectiveProfile = case components of
        component : _ -> componentProfile component
        [] -> profile
    rosterIdentity = maybe "" (\roster -> " sources " ++ show (Map.toAscList roster)) requested
    inputs = [(component, item) | component <- components, item <- componentInputs component]
    authored = [(component, path) | (component, Authored path) <- inputs, haskellPath path]
    authoredPaths = Set.fromList (map snd authored)
    included path = maybe True (Map.member path) requested
    rosterProblems = case requested of
        Just roster ->
            [(path, "required source has no authored Cabal input") | path <- Set.toAscList (Map.keysSet roster Set.\\ authoredPaths)]
        Nothing ->
            [(componentName component, message) | (component, Unanalyzable message) <- inputs]
                ++ [(path, "required Cabal input is missing") | (_, Missing path) <- inputs]
    selectionProblems = [("selection", "no Haskell inputs in selection") | not (any (included . snd) authored)]
    skip =
        [(path, "outside the selected owned source list") | (_, path) <- authored, not (included path)]
            ++ [(path, "non-Haskell input") | (_, Authored path) <- inputs, not (haskellPath path)]
            ++ [(componentName component ++ ":" ++ name, "Cabal autogen input") | (component, Generated name) <- inputs]
            ++ [(componentName component, reason) | (component, Excluded reason) <- inputs]
    parse (component, path) = do
        let declarations = requested >>= Map.lookup path >>= id
        syntax <- parseSelectedComponentSource declarations (root selected) component path
        pure (path, syntax)

configured :: Component -> FilePath -> (FilePath, Maybe String, [String], [String], [String], [FilePath])
configured component path =
    (path, componentLanguage component, componentExtensions component, componentGhcOptions component, componentCppOptions component, componentIncludeDirs component)

haskellPath :: FilePath -> Bool
haskellPath path = takeExtension path `elem` [".hs", ".lhs", ".hsc", ".chs", ".hsig", ".hs-boot", ".lhs-boot"]
