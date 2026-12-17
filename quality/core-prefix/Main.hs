-- | Build and qualify the core scaffolding without the later product inputs.
module Main (main) where

import Control.Monad (forM_)
import qualified Data.ByteString as ByteString
import Data.List (isInfixOf, isPrefixOf)
import Data.Text (Text)
import GHC.IO.Encoding (setLocaleEncoding, utf8)
import HostBootstrap.Quality.Digest (sha256Hex)
import HostBootstrap.Quality.Documentation (findRepoRoot)
import System.Directory (copyFile, createDirectoryIfMissing, findExecutable, getCurrentDirectory)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.IO (readFile')
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (cwd), proc, readCreateProcessWithExitCode)
import System.Timeout (timeout)
import Test.Tasty (defaultMain)
import Test.Tasty.HUnit (assertBool, assertFailure, testCaseSteps, (@?=))

main :: IO ()
main = do
    setLocaleEncoding utf8
    start <- getCurrentDirectory
    checkout <- findRepoRoot start >>= maybe (fail "could not locate the source checkout") pure
    defaultMain (testCaseSteps "the core prefix builds and detects an omitted command" (qualify checkout))

qualify :: FilePath -> (String -> IO ()) -> IO ()
qualify checkout step = do
    cabal <- findExecutable "cabal" >>= maybe (assertFailure "could not locate Cabal") pure
    withSystemTempDirectory "hostbootstrap-core-prefix" (checkPrefix checkout cabal step)

checkPrefix :: FilePath -> FilePath -> (String -> IO ()) -> FilePath -> IO ()
checkPrefix checkout cabal step prefix = do
    step "copy the authored scaffolding and its fixture"
    stagePrefix checkout prefix
    let core = prefix </> "core"
        runCabal = command core cabal
    step "build and run the complete core foundation fixture"
    _ <- requireSuccess runCabal ["build", "--offline", "lib:hostbootstrap-core"]
    _ <- requireSuccess runCabal ["build", "--offline", "test:hostbootstrap-core-test"]
    executable <- controlExecutable runCabal
    count <- verifyListedCases checkout core executable
    suite <- requireSuccess runCabal ["test", "--offline", "hostbootstrap-core-test", "--test-show-details=direct"]
    let passed = "All " <> show count <> " tests passed"
    assertBool suite (passed `isInfixOf` suite)
    original <- controlIdentity executable
    step "compile a variant that drops a registered command"
    mutateCommandTree prefix
    _ <- requireSuccess runCabal ["build", "--offline", "test:hostbootstrap-core-test"]
    variant <- controlExecutable runCabal >>= controlIdentity
    assertBool "the mutant must be a newly built executable" (variant /= original)
    step "require the command dispatch assertion to detect that variant"
    verifyCommandMutation runCabal

verifyCommandMutation :: ([String] -> IO (ExitCode, String)) -> IO ()
verifyCommandMutation runCabal = do
    (status, output) <- runCabal ["test", "--offline", "hostbootstrap-core-test", "--test-show-details=direct", selector]
    status @?= ExitFailure 1
    assertBool output (all (`isInfixOf` output) required)
  where
    selector = "--test-option=--pattern=/each declared command dispatches with its own argument/"
    required = ["1 out of 1 tests failed", "registered command refused: check-code"]

verifyListedCases :: FilePath -> FilePath -> FilePath -> IO Int
verifyListedCases checkout core executable = do
    expected <- lines <$> readFile' (checkout </> "quality/core-prefix/cases.txt")
    listed <- requireSuccess (command core executable) ["--list-tests"]
    lines listed @?= expected
    pure (length expected)

controlExecutable :: ([String] -> IO (ExitCode, String)) -> IO FilePath
controlExecutable runCabal = do
    located <- requireSuccess runCabal ["list-bin", "--offline", "test:hostbootstrap-core-test"]
    case lines located of
        [executable] -> pure executable
        _ -> assertFailure ("could not identify the compiled prefix test executable:\n" <> located)

controlIdentity :: FilePath -> IO Text
controlIdentity executable = sha256Hex <$> ByteString.readFile executable

mutateCommandTree :: FilePath -> IO ()
mutateCommandTree prefix = do
    let target = prefix </> coreRoot </> commandSource
    source <- lines <$> readFile' target
    length (filter (== original) source) @?= 1
    writeFile target (unlines [if line == original then variant else line | line <- source])
  where
    original = "        (hsubparser (mconcat commands) <**> helper)"
    variant = "        (hsubparser (mconcat (take 3 commands)) <**> helper)"

stagePrefix :: FilePath -> FilePath -> IO ()
stagePrefix checkout prefix = do
    mapM_ (createDirectoryIfMissing True . (prefix </>)) ["documents", "DEVELOPMENT_PLAN"]
    forM_ sharedInputs $ \path -> copyInput checkout prefix path path
    let candidate = coreRoot </> "hostbootstrap-core.cabal"
        fixture = fixtureRoot </> "hostbootstrap-core.cabal"
    verifyWarnings checkout candidate fixture
    copyInput checkout prefix fixture candidate
    copyInput checkout prefix (fixtureRoot </> "Spec.hs") (coreRoot </> "test" </> "Spec.hs")
  where
    fixtureRoot = "quality/core-prefix/fixture"

verifyWarnings :: FilePath -> FilePath -> FilePath -> IO ()
verifyWarnings checkout candidate fixture = do
    expected <- warningStanza <$> readFile' (checkout </> candidate)
    selected <- warningStanza <$> readFile' (checkout </> fixture)
    assertBool "the actual core Cabal package carries a warning stanza" (not (null expected))
    selected @?= expected
  where
    warningStanza = takeWhile ("  " `isPrefixOf`) . drop 1 . dropWhile (/= "common warnings") . lines

copyInput :: FilePath -> FilePath -> FilePath -> FilePath -> IO ()
copyInput checkout prefix source relative = do
    let destination = prefix </> relative
    createDirectoryIfMissing True (takeDirectory destination)
    copyFile (checkout </> source) destination

sharedInputs :: [FilePath]
sharedInputs =
    "core/cabal.project"
        : map (coreRoot </>) coreSources
        ++ map ("quality" </>) qualitySources
  where
    coreSources =
        [ commandSource
        , "src/HostBootstrap/DocValidator.hs"
        , "test/ConditionalCase.hs"
        , "test/CoverageCheck.hs"
        , "test/PlatformPath.hs"
        , "test/SourceGuard.hs"
        ]
    qualitySources =
        "hostbootstrap-quality.cabal"
            : map
                ("src/HostBootstrap/Quality" </>)
                ["Digest.hs", "Documentation.hs", "GateScope.hs", "Markdown.hs", "Policy.hs"]

coreRoot :: FilePath
coreRoot = "core/hostbootstrap-core"

commandSource :: FilePath
commandSource = "src/HostBootstrap/CLI/CommandLine.hs"

requireSuccess :: ([String] -> IO (ExitCode, String)) -> [String] -> IO String
requireSuccess runCabal arguments = do
    (status, output) <- runCabal arguments
    assertBool output (status == ExitSuccess)
    pure output

command :: FilePath -> FilePath -> [String] -> IO (ExitCode, String)
command directory executable arguments = do
    result <- timeout (30 * 60 * 1000000) (readCreateProcessWithExitCode commandSpec "")
    case result of
        Nothing -> assertFailure ("prefix command timed out: " <> unwords arguments)
        Just (status, output, diagnostic) -> pure (status, output <> diagnostic)
  where
    commandSpec = (proc executable arguments){cwd = Just directory}
