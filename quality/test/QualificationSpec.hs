module QualificationSpec (tests, copyTree, dependencyCaseName) where

import Control.Monad (forM_)
import qualified Data.ByteString as ByteString
import Data.List (isInfixOf, sort)
import HostBootstrap.Quality.Digest (sha256Hex)
import HostBootstrap.Quality.Policy (Rule, ruleId)
import Paths_hostbootstrap_quality (getDataFileName)
import System.Directory (copyFile, createDirectoryIfMissing, doesDirectoryExist, findExecutable, listDirectory)
import System.Environment (getEnvironment)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.IO (readFile')
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (cwd, env), proc, readCreateProcessWithExitCode)
import System.Timeout (timeout)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))
import Test.Tasty.Runners (TreeFold (foldSingle), foldTestTree, trivialFold)

tests :: FilePath -> [TestTree] -> TestTree
tests checkout controls =
    testGroup
        "Release qualification"
        [ testCase "every released rule has registered accepting and refusing controls" (inventoryCase controls)
        , testCase "a compiled forward-dependency mutant fails its oracle" (mutationCase checkout)
        ]

dependencyCaseName :: String
dependencyCaseName = "a lower dependency is accepted and a forward dependency is refused"

inventoryCase :: [TestTree] -> IO ()
inventoryCase controls = do
    inventory <- getDataFileName "policy/control-inventory.tsv"
    rows <- traverse parse . lines =<< readFile' inventory
    let names = concatMap (foldTestTree trivialFold{foldSingle = \_ name _ -> [name]} mempty) controls
    sort [rule | (rule, _, _) <- rows] @?= sort (map ruleId ([minBound .. maxBound] :: [Rule]))
    forM_ rows (verifyRegisteredControls names)
  where
    verifyRegisteredControls names (rule, accepting, refusing) = forM_ [accepting, refusing] (verifyOnce names rule)
    verifyOnce names rule name = do
        let occurrences = length (filter (== name) names)
        assertBool (concat [rule, " must name exactly one registered control: ", name]) (occurrences == 1)
    parse line = case break (== '\t') line of
        (rule, '\t' : controls') -> case break (== '\t') controls' of
            (accepting, '\t' : refusing)
                | all (not . null) [rule, accepting, refusing]
                , '\t' `notElem` refusing ->
                    pure (rule, accepting, refusing)
            _ -> assertFailure ("invalid accepting and refusing controls: " ++ line)
        _ -> assertFailure ("invalid rule inventory row: " ++ line)

mutationCase :: FilePath -> IO ()
mutationCase checkout = withSystemTempDirectory "hb-governance-mutation" (verifyDependencyMutation checkout)

verifyDependencyMutation :: FilePath -> FilePath -> IO ()
verifyDependencyMutation checkout scratch = do
    cabal <- findExecutable "cabal" >>= maybe (assertFailure "could not resolve Cabal for the mutation control") pure
    let bundle = checkout </> "quality"
        candidate = scratch </> "quality"
    forM_ ["cabal.project", "hostbootstrap-quality.cabal", "policy", "app", "src", "test", "test-support"] $
        copyTree bundle candidate
    environment <- getEnvironment
    let dataKey = "hostbootstrap_quality_datadir"
        executionEnvironment = (dataKey, candidate) : filter ((/= dataKey) . fst) environment
        controlArguments = ["-p", "/" ++ dependencyCaseName ++ "/"]
    original <- buildControl candidate cabal
    originalIdentity <- sha256Hex <$> ByteString.readFile original
    (healthy, healthyOutput) <- command candidate (Just executionEnvironment) original controlArguments
    assertBool healthyOutput (healthy == ExitSuccess && "All 1 tests passed" `isInfixOf` healthyOutput)
    mutateDependency candidate
    variant <- buildControl candidate cabal
    variantIdentity <- sha256Hex <$> ByteString.readFile variant
    assertBool "the rebuilt mutant must have a new executable identity" (variantIdentity /= originalIdentity)
    (refused, mutantOutput) <- command candidate (Just executionEnvironment) variant controlArguments
    let expected = ["1 out of 1 tests failed", "[plan.dependency-order]", "phase 0 depends on phase 1", "but got: []"]
    assertBool mutantOutput (refused == ExitFailure 1 && all (`isInfixOf` mutantOutput) expected)

buildControl :: FilePath -> FilePath -> IO FilePath
buildControl candidate cabal = do
    (built, output) <- command candidate Nothing cabal ["build", "--offline", "test:governance-controls"]
    assertBool ("the control must compile before execution:\n" ++ output) (built == ExitSuccess)
    (located, location) <- command candidate Nothing cabal ["list-bin", "--offline", "test:governance-controls"]
    case (located, lines location) of
        (ExitSuccess, [path]) -> pure path
        _ -> assertFailure ("could not identify the built control executable:\n" ++ location)

command :: FilePath -> Maybe [(String, String)] -> FilePath -> [String] -> IO (ExitCode, String)
command directory environment program arguments = do
    result <-
        timeout 240000000 $
            readCreateProcessWithExitCode (proc program arguments){cwd = Just directory, env = environment} ""
    case result of
        Nothing -> assertFailure ("control timed out: " ++ unwords (program : arguments))
        Just (status, output, errors) -> pure (status, output ++ errors)

mutateDependency :: FilePath -> IO ()
mutateDependency candidate = do
    let target = candidate </> "src" </> "HostBootstrap" </> "Quality" </> "Documentation.hs"
        original = "            , dep >= self"
        mutant = "            , dep == self"
    source <- lines <$> readFile' target
    length (filter (== original) source) @?= 1
    writeFile target (unlines [if line == original then mutant else line | line <- source])

copyTree :: FilePath -> FilePath -> FilePath -> IO ()
copyTree source target relative = do
    directory <- doesDirectoryExist (source </> relative)
    if directory
        then do
            createDirectoryIfMissing True (target </> relative)
            entries <- listDirectory (source </> relative)
            forM_ entries (copyTree source target . (relative </>))
        else do
            createDirectoryIfMissing True (takeDirectory (target </> relative))
            copyFile (source </> relative) (target </> relative)
