module Main (main) where

import Control.Applicative (many, (<**>))
import Control.Monad (unless)
import Data.Aeson (eitherDecode, encode)
import qualified Data.ByteString.Lazy.Char8 as ByteString
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import GHC.IO.Encoding (setLocaleEncoding, utf8)
import HostBootstrap.Quality.Artifacts
import HostBootstrap.Quality.Components
import HostBootstrap.Quality.Policy (safeProjectPath)
import Options.Applicative (Parser, command, eitherReader, execParser, fullDesc, helper, hsubparser, info, long, metavar, option, progDesc, strOption)
import System.Exit (die)
import System.FilePath (takeDirectory, takeExtension, (</>))
import System.IO (hPutStrLn, stderr)

data Command
    = Census FilePath FilePath FilePath [(String, Bool)] [Producer]
    | Verify FilePath

main :: IO ()
main = do
    setLocaleEncoding utf8
    selected <- execParser (info (commands <**> helper) fullDesc)
    case selected of
        Verify root -> do
            manifest <- ByteString.getContents >>= either die pure . eitherDecode
            verified <- verifyCopiedInputs root manifest >>= either die pure
            putStrLn ("Verified " ++ show (Map.size verified) ++ " copied inputs")
        Census root package roster flags producers -> inventory root package roster flags producers

commands :: Parser Command
commands =
    hsubparser $
        command "inventory" (info census (progDesc "Audit a declared Cabal component selection"))
            <> command "verify" (info (Verify <$> rootOption) (progDesc "Verify copied bytes against a manifest on stdin"))
  where
    rootOption = strOption (long "root" <> metavar "CHECKOUT")
    census = liftA2 complete sourceOptions producerOptions
    sourceOptions = Census <$> rootOption <*> packageOption <*> rosterOption
    packageOption = strOption (long "package" <> metavar "CABAL_FILE")
    rosterOption = strOption (long "components" <> metavar "ROSTER")
    producerOptions = liftA2 (,) (many flagOption) (many producerOption)
    flagOption = option (eitherReader parseFlag) (long "flag" <> metavar "+NAME|-NAME")
    producerOption = option (eitherReader parseProducer) (long "producer" <> metavar "OUTPUT_ROOT=HEADER")
    complete selection (flags, producers) = selection flags producers
    parseFlag ('+' : name@(_ : _)) = Right (name, True)
    parseFlag ('-' : name@(_ : _)) = Right (name, False)
    parseFlag _ = Left "expected +NAME or -NAME"
    parseProducer argument = case break (== '=') argument of
        (path, '=' : marker@(_ : _)) | safeProjectPath path -> Right (Producer path (TextEncoding.encodeUtf8 (Text.pack marker)))
        _ -> Left "expected a repository-relative output root and a nonempty producer header"

inventory :: FilePath -> FilePath -> FilePath -> [(String, Bool)] -> [Producer] -> IO ()
inventory root package roster flags producers = do
    expected <- lines <$> readFile (root </> roster)
    (components, ancillary) <- readComponents root package nativeProfile{profileFlags = flags} >>= either die pure
    let (missing, unexpected) = componentDifference expected components
        inputs = concatMap componentInputs components
        analysis = [path | Missing path <- inputs] ++ [problem | Unanalyzable problem <- inputs]
        failures =
            concat
                [ map ("missing component: " ++) missing
                , map ("unexpected component: " ++) unexpected
                , map ("source analysis failed: " ++) analysis
                ]
    unless (null failures) (die (unlines failures))
    facts <- checkoutFacts root >>= either die pure
    let authored = Set.fromList (package : roster : ancillary ++ [path | Authored path <- inputs])
        scope = takeDirectory package
        inScope path = path == roster || within scope path
        scoped =
            Checkout
                { trackedPaths = Set.filter inScope (trackedPaths facts)
                , newPaths = Set.filter inScope (newPaths facts)
                , trackedIgnoredPaths = Set.filter inScope (trackedIgnoredPaths facts)
                }
        declaredRoots = concat [componentRoots component | component <- components, null [reason | Excluded reason <- componentInputs component]]
    audited <- auditArtifacts root producers scoped
    let omitted =
            [ path
            | (path, AuthoredText _) <- Map.toAscList audited
            , takeExtension path `elem` [".hs", ".lhs", ".hsc", ".chs", ".hsig"]
            , any (`within` path) declaredRoots
            , Set.notMember path authored
            ]
    unless (null omitted) (die (unlines (map ("source has no owning component: " ++) omitted)))
    manifest <- either (die . unlines) pure (sourceManifest audited (Set.toAscList authored))
    mapM_ (hPutStrLn stderr . describe) components
    ByteString.putStrLn (encode manifest)

describe :: Component -> String
describe component = concat [name, ": ", authored, " authored inputs", generated, excluded]
  where
    name = componentName component
    inputs = componentInputs component
    authored = show (length [path | Authored path <- inputs])
    generated = concat ["; generated " ++ path | Generated path <- inputs]
    excluded = concat ["; excluded " ++ reason | Excluded reason <- inputs]

within :: FilePath -> FilePath -> Bool
within "." _ = True
within parent path = take (length parent + 1) path == parent ++ "/"
