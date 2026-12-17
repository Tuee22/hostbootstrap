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
import System.FilePath (joinPath, splitDirectories, takeDirectory, (</>))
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
    parseJSON = withObject "step algebra node identity mutation" $ \record ->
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
    defaultMain (testCaseSteps "the duplicate-identity assertion detects the compiled step-algebra mutation" qualify)

qualify :: (String -> IO ()) -> IO ()
qualify step = do
    cwdPath <- getCurrentDirectory
    checkout <- findRepoRoot cwdPath >>= maybe (assertFailure "could not locate the source checkout") pure
    cabal <- findExecutable "cabal" >>= maybe (assertFailure "could not locate Cabal") pure
    let fixtureRoot = checkout </> "quality" </> "node-identities"
    mutation <- either assertFailure pure =<< eitherDecodeFileStrict' (fixtureRoot </> "mutation.json")
    mutationSource mutation @?= stepSource
    withSystemTempDirectory "hostbootstrap-node-identities-proof" $
        checkCandidates checkout fixtureRoot cabal mutation step

-- | The one production module the registered variant edits.
stepSource :: FilePath
stepSource = "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs"

{- | The step algebra and every repository module it imports, directly or through
another, compiled by the fixture exactly as the checkout holds them.
-}
productionSources :: [FilePath]
productionSources =
    [ stepSource
    , internal "Config/Authority/Internal.hs"
    , internal "Config/Vocab.hs"
    , internal "Context.hs"
    , internal "Dhall/Hoist.hs"
    , internal "HostConfig.hs"
    , internal "HostTool.hs"
    , internal "Lifecycle/Dependency/Internal.hs"
    , internal "Lifecycle/Execution.hs"
    , internal "Lifecycle/Execution/Internal.hs"
    , internal "Lifecycle/Prepared.hs"
    , internal "Lifecycle/Prepared/Internal.hs"
    , internal "Lift/Context.hs"
    , internal "ProjectRoot.hs"
    , internal "Substrate.hs"
    , "core/hostbootstrap-core/internal/authority/HostBootstrap/ProjectScope.hs"
    , "core/hostbootstrap-core/internal/effect/HostBootstrap/Effect/Run.hs"
    , "core/hostbootstrap-core/internal/lifecycle-representation/HostBootstrap/Lifecycle/Execution/Core.hs"
    , "core/hostbootstrap-core/internal/network-port/HostBootstrap/Network/Port.hs"
    , "core/hostbootstrap-core/internal/ownership/HostBootstrap/Digest.hs"
    , "quality/src/HostBootstrap/Quality/Digest.hs"
    ]
  where
    internal path = "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap" </> path

-- | Where the fixture finds one production source: under @src@, by its module path.
stagedPath :: FilePath -> FilePath -> FilePath
stagedPath prefix source = prefix </> "src" </> joinPath (dropWhile (/= "HostBootstrap") (splitDirectories source))

checkCandidates :: FilePath -> FilePath -> FilePath -> Mutation -> (String -> IO ()) -> FilePath -> IO ()
checkCandidates checkout fixtureRoot cabal mutation step prefix = do
    step "copy the native step-algebra sources and the registered assertion"
    stage checkout fixtureRoot prefix
    let stagedStep = stagedPath prefix stepSource
        selection = "--pattern=$0 == " <> show (casePath mutation)
        checkExecutable executable = do
            listed <- requireSuccess (command prefix executable) ["--list-tests", selection]
            lines listed @?= [casePath mutation]
            command prefix executable [selection]
    forM_ productionSources $ \path -> do
        original <- ByteString.readFile (checkout </> path)
        staged <- ByteString.readFile (stagedPath prefix path)
        assertBool ("the fixture must compile " <> path <> " unchanged") (staged == original)
    checkoutSource <- ByteString.readFile (checkout </> mutationSource mutation)
    source <- ByteString.readFile stagedStep
    source @?= checkoutSource
    putStrLn ("Mutation " <> mutationId mutation <> " at " <> mutationSource mutation)
    Text.putStrLn ("Healthy source SHA-256 " <> sha256Hex source)
    step "compile the healthy candidate and run the exact core assertion"
    healthy <- buildFixture prefix cabal
    (status, output) <- checkExecutable healthy
    assertBool output (status == ExitSuccess && "All 1 tests passed" `isInfixOf` output)
    healthyIdentity <- sha256Hex <$> ByteString.readFile healthy
    step "compile the candidate with the registered source change"
    changeSource stagedStep mutation source
    changed <- ByteString.readFile stagedStep
    Text.putStrLn ("Mutated source SHA-256 " <> sha256Hex changed)
    variant <- buildFixture prefix cabal
    variantIdentity <- sha256Hex <$> ByteString.readFile variant
    assertBool "the rebuilt mutant must have a different executable digest" (healthyIdentity /= variantIdentity)
    step "require the same assertion to expose the admitted duplicate identities"
    (mutantStatus, mutantOutput) <- checkExecutable variant
    mutantStatus @?= ExitFailure 1
    let expected = [expectedRefusal mutation, observedMutation mutation, "1 out of 1 tests failed"]
    assertBool mutantOutput (all (`isInfixOf` mutantOutput) expected)
    step "confirm the checkout still holds the healthy candidate"
    ByteString.readFile (checkout </> mutationSource mutation) >>= (@?= checkoutSource)

stage :: FilePath -> FilePath -> FilePath -> IO ()
stage checkout fixtureRoot prefix = do
    forM_ ["cabal.project", "hostbootstrap-node-identities-fixture.cabal"] $ \name ->
        copyInput (fixtureRoot </> "fixture" </> name) (prefix </> name)
    copyInput (fixtureRoot </> "fixture" </> "Spec.hs") (prefix </> "test" </> "Spec.hs")
    copyInput (checkout </> "core/hostbootstrap-core/test/ProjectNodeIdentitySpec.hs") (prefix </> "test/ProjectNodeIdentitySpec.hs")
    forM_ productionSources $ \path ->
        copyInput (checkout </> path) (stagedPath prefix path)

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
        target = "test:node-identities-fixture"
    _ <- requireSuccess runCabal ["build", "--offline", target]
    output <- requireSuccess runCabal ["list-bin", "--offline", target]
    case lines output of
        [executable] -> pure executable
        _ -> assertFailure ("could not identify the built node identity fixture:\n" <> output)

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
