{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import Control.Monad (forM_)
import Data.Aeson (FromJSON (parseJSON), eitherDecodeFileStrict', withObject, (.:))
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Char8 as Bytes
import Data.List (isInfixOf)
import qualified Data.Text.IO as Text
import GHC.IO.Encoding (setLocaleEncoding, utf8)
import HostBootstrap.Quality.Digest (sha256Hex)
import HostBootstrap.Quality.Documentation (findRepoRoot)
import System.Directory (copyFile, createDirectoryIfMissing, findExecutable, getCurrentDirectory)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (cwd), proc, readCreateProcessWithExitCode)
import System.Timeout (timeout)
import Test.Tasty (defaultMain)
import Test.Tasty.HUnit (assertBool, assertFailure, testCaseSteps, (@?=))

data Mutation = Mutation
    { mutationId :: String
    , mutationSource :: FilePath
    , originalLine :: String
    , replacementLine :: String
    , casePath :: String
    , expectedRefusal :: String
    , observedMutation :: String
    }

instance FromJSON Mutation where
    parseJSON = withObject "resource budget capacity comparison mutation" $ \record ->
        Mutation
            <$> record .: "id"
            <*> record .: "source"
            <*> record .: "original_line"
            <*> record .: "replacement_line"
            <*> record .: "case"
            <*> record .: "expected_refusal"
            <*> record .: "observed_mutation"

main :: IO ()
main = do
    setLocaleEncoding utf8
    defaultMain (testCaseSteps "the over-capacity assertion detects the compiled budget mutation" qualify)

qualify :: (String -> IO ()) -> IO ()
qualify step = do
    cwdPath <- getCurrentDirectory
    checkout <- findRepoRoot cwdPath >>= maybe (assertFailure "could not locate the source checkout") pure
    cabal <- findExecutable "cabal" >>= maybe (assertFailure "could not locate Cabal") pure
    let fixtureRoot = checkout </> "quality" </> "budget-arithmetic"
    mutation <- either assertFailure pure =<< eitherDecodeFileStrict' (fixtureRoot </> "mutation.json")
    mutationSource mutation @?= capacitySource
    withSystemTempDirectory "hostbootstrap-budget-arithmetic-proof" $
        checkCandidates checkout fixtureRoot cabal mutation step

-- | The one production module the registered variant edits.
capacitySource :: FilePath
capacitySource = "core/hostbootstrap-core/internal/cluster-ownership/HostBootstrap/Cluster/Cordon/Foundation.hs"

{- | Every production module the isolated prefix compiles, from its checkout path to
its prefix path. The harness copies each one unchanged and checks the bytes.
-}
stagedSources :: [(FilePath, FilePath)]
stagedSources =
    [ (capacitySource, "src/HostBootstrap/Cluster/Cordon/Foundation.hs")
    , (core "internal/capacity/HostBootstrap/Cluster/Cordon/WindowsCapacity.hs", "src/HostBootstrap/Cluster/Cordon/WindowsCapacity.hs")
    , (core "internal/cluster-ownership/HostBootstrap/Effect/Interpreter.hs", "src/HostBootstrap/Effect/Interpreter.hs")
    , (core "internal/effect/HostBootstrap/Effect/Run.hs", "src/HostBootstrap/Effect/Run.hs")
    , (core "internal/effect-command/HostBootstrap/Effect/Vocabulary.hs", "src/HostBootstrap/Effect/Vocabulary.hs")
    , (core "internal/handoff-implementation/HostBootstrap/HostConfig.hs", "src/HostBootstrap/HostConfig.hs")
    , (core "internal/handoff-implementation/HostBootstrap/HostTool.hs", "src/HostBootstrap/HostTool.hs")
    , (core "internal/handoff-implementation/HostBootstrap/Substrate.hs", "src/HostBootstrap/Substrate.hs")
    ]
  where
    core path = "core/hostbootstrap-core" </> path

checkCandidates :: FilePath -> FilePath -> FilePath -> Mutation -> (String -> IO ()) -> FilePath -> IO ()
checkCandidates checkout fixtureRoot cabal mutation step prefix = do
    step "copy the native capacity sources and the registered assertion"
    stage checkout fixtureRoot prefix
    let stagedCapacity = prefix </> "src" </> "HostBootstrap" </> "Cluster" </> "Cordon" </> "Foundation.hs"
        selection = "--pattern=$0 == " <> show (casePath mutation)
        checkExecutable executable = do
            listed <- requireSuccess (command prefix executable) ["--list-tests", selection]
            lines listed @?= [casePath mutation]
            command prefix executable [selection]
    forM_ stagedSources $ \(original, staged) -> do
        checkoutBytes <- ByteString.readFile (checkout </> original)
        stagedBytes <- ByteString.readFile (prefix </> staged)
        assertBool ("the staged copy of " <> original <> " differs from the checkout") (stagedBytes == checkoutBytes)
    source <- ByteString.readFile stagedCapacity
    putStrLn ("Mutation " <> mutationId mutation <> " at " <> mutationSource mutation)
    Text.putStrLn ("Healthy source SHA-256 " <> sha256Hex source)
    step "compile the healthy candidate and run the exact core assertion"
    healthy <- buildFixture prefix cabal
    (status, output) <- checkExecutable healthy
    assertBool output (status == ExitSuccess && "All 1 tests passed" `isInfixOf` output)
    healthyIdentity <- sha256Hex <$> ByteString.readFile healthy
    step "compile the candidate with the registered source change"
    changeSource stagedCapacity mutation source
    changed <- ByteString.readFile stagedCapacity
    Text.putStrLn ("Mutated source SHA-256 " <> sha256Hex changed)
    variant <- buildFixture prefix cabal
    variantIdentity <- sha256Hex <$> ByteString.readFile variant
    assertBool "the rebuilt mutant must have a different executable digest" (healthyIdentity /= variantIdentity)
    step "require the same assertion to expose the over-capacity request"
    (mutantStatus, mutantOutput) <- checkExecutable variant
    mutantStatus @?= ExitFailure 1
    let expected = [expectedRefusal mutation, observedMutation mutation, "1 out of 1 tests failed"]
    assertBool mutantOutput (all (`isInfixOf` mutantOutput) expected)
    step "confirm the checkout still holds the healthy candidate"
    ByteString.readFile (checkout </> mutationSource mutation) >>= (@?= source)

stage :: FilePath -> FilePath -> FilePath -> IO ()
stage checkout fixtureRoot prefix = do
    forM_ ["cabal.project", "hostbootstrap-budget-arithmetic-fixture.cabal"] $ \name ->
        copyInput (fixtureRoot </> "fixture" </> name) (prefix </> name)
    copyInput (fixtureRoot </> "fixture" </> "Spec.hs") (prefix </> "test" </> "Spec.hs")
    copyInput (checkout </> "core/hostbootstrap-core/test/BudgetCapacityLimitSpec.hs") (prefix </> "test/BudgetCapacityLimitSpec.hs")
    forM_ stagedSources $ \(original, staged) ->
        copyInput (checkout </> original) (prefix </> staged)

copyInput :: FilePath -> FilePath -> IO ()
copyInput source destination = do
    createDirectoryIfMissing True (takeDirectory destination)
    copyFile source destination

changeSource :: FilePath -> Mutation -> ByteString.ByteString -> IO ()
changeSource target mutation source = do
    let original = Bytes.pack (originalLine mutation)
        replacement = Bytes.pack (replacementLine mutation)
        sourceLines = Bytes.lines source
    assertBool "the mutation changes one complete source line" (original /= replacement && not (Bytes.elem '\n' replacement))
    length (filter (== original) sourceLines) @?= 1
    ByteString.writeFile target (Bytes.unlines [if line == original then replacement else line | line <- sourceLines])

buildFixture :: FilePath -> FilePath -> IO FilePath
buildFixture prefix cabal = do
    let runCabal = command prefix cabal
        target = "test:budget-arithmetic-fixture"
    _ <- requireSuccess runCabal ["build", "--offline", target]
    output <- requireSuccess runCabal ["list-bin", "--offline", target]
    case lines output of
        [executable] -> pure executable
        _ -> assertFailure ("could not identify the built budget fixture:\n" <> output)

requireSuccess :: ([String] -> IO (ExitCode, String)) -> [String] -> IO String
requireSuccess run arguments = do
    (status, output) <- run arguments
    assertBool output (status == ExitSuccess)
    pure output

command :: FilePath -> FilePath -> [String] -> IO (ExitCode, String)
command directory executable arguments = do
    result <- timeout (30 * 60 * 1000000) (readCreateProcessWithExitCode process "")
    case result of
        Nothing -> assertFailure ("the prefix command timed out: " <> unwords arguments)
        Just (status, output, diagnostic) -> pure (status, output <> diagnostic)
  where
    process = (proc executable arguments){cwd = Just directory}
