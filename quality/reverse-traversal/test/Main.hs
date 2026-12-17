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
    parseJSON = withObject "reverse traversal order mutation" $ \record ->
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
    defaultMain (testCaseSteps "the child-first order assertion detects the compiled reverse-traversal mutation" qualify)

qualify :: (String -> IO ()) -> IO ()
qualify step = do
    cwdPath <- getCurrentDirectory
    checkout <- findRepoRoot cwdPath >>= maybe (assertFailure "could not locate the source checkout") pure
    cabal <- findExecutable "cabal" >>= maybe (assertFailure "could not locate Cabal") pure
    let fixtureRoot = checkout </> "quality" </> "reverse-traversal"
    mutation <- either assertFailure pure =<< eitherDecodeFileStrict' (fixtureRoot </> "mutation.json")
    mutationSource mutation @?= traversalSource
    withSystemTempDirectory "hostbootstrap-reverse-traversal-proof" $
        checkCandidates checkout fixtureRoot cabal mutation step

-- | The one production module the registered variant edits.
traversalSource :: FilePath
traversalSource = "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Teardown.hs"

{- | Every file the fixture compiles besides its own entry point: the checkout file it
is copied from and the place it takes in the prefix.
-}
stagedInputs :: [(FilePath, FilePath)]
stagedInputs =
    [ (traversalSource, "src/HostBootstrap/Teardown.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Authority.hs", "src/HostBootstrap/Authority.hs")
    , ("core/hostbootstrap-core/internal/authority/HostBootstrap/Authority/Kernel.hs", "src/HostBootstrap/Authority/Kernel.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Authority/Internal.hs", "src/HostBootstrap/Config/Authority/Internal.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Class.hs", "src/HostBootstrap/Config/Class.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Class/Internal.hs", "src/HostBootstrap/Config/Class/Internal.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Fields.hs", "src/HostBootstrap/Config/Fields.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Fields/Internal.hs", "src/HostBootstrap/Config/Fields/Internal.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Install/Native.hs", "src/HostBootstrap/Config/Install/Native.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Schema.hs", "src/HostBootstrap/Config/Schema.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Schema/Internal.hs", "src/HostBootstrap/Config/Schema/Internal.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Vocab.hs", "src/HostBootstrap/Config/Vocab.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Context.hs", "src/HostBootstrap/Context.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Dhall/Gen.hs", "src/HostBootstrap/Dhall/Gen.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Dhall/Hoist.hs", "src/HostBootstrap/Dhall/Hoist.hs")
    , ("core/hostbootstrap-core/internal/ownership/HostBootstrap/Digest.hs", "src/HostBootstrap/Digest.hs")
    , ("core/hostbootstrap-core/internal/effect/HostBootstrap/Effect/Run.hs", "src/HostBootstrap/Effect/Run.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff.hs", "src/HostBootstrap/Handoff.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Internal.hs", "src/HostBootstrap/Handoff/Internal.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Recovery.hs", "src/HostBootstrap/Handoff/Recovery.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Rooted.hs", "src/HostBootstrap/Handoff/Rooted.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Harness.hs", "src/HostBootstrap/Harness.hs")
    , ("core/hostbootstrap-core/internal/harness-lifecycle/HostBootstrap/Harness/Lifecycle/Internal.hs", "src/HostBootstrap/Harness/Lifecycle/Internal.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/HostConfig.hs", "src/HostBootstrap/HostConfig.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/HostTool.hs", "src/HostBootstrap/HostTool.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Dependency/Internal.hs", "src/HostBootstrap/Lifecycle/Dependency/Internal.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Execution.hs", "src/HostBootstrap/Lifecycle/Execution.hs")
    , ("core/hostbootstrap-core/internal/lifecycle-representation/HostBootstrap/Lifecycle/Execution/Core.hs", "src/HostBootstrap/Lifecycle/Execution/Core.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Execution/Internal.hs", "src/HostBootstrap/Lifecycle/Execution/Internal.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs", "src/HostBootstrap/Lifecycle/Plan.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Prepared.hs", "src/HostBootstrap/Lifecycle/Prepared.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Prepared/Internal.hs", "src/HostBootstrap/Lifecycle/Prepared/Internal.hs")
    , ("core/hostbootstrap-core/internal/lifecycle-representation/HostBootstrap/Lifecycle/Snapshot/Core.hs", "src/HostBootstrap/Lifecycle/Snapshot/Core.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lift/Context.hs", "src/HostBootstrap/Lift/Context.hs")
    , ("core/hostbootstrap-core/internal/network-port/HostBootstrap/Network/Port.hs", "src/HostBootstrap/Network/Port.hs")
    , ("core/hostbootstrap-core/internal/plan-resource/HostBootstrap/Plan/Resource.hs", "src/HostBootstrap/Plan/Resource.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/ProjectPlan.hs", "src/HostBootstrap/ProjectPlan.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/ProjectPlan/Frame.hs", "src/HostBootstrap/ProjectPlan/Frame.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/ProjectRoot.hs", "src/HostBootstrap/ProjectRoot.hs")
    , ("core/hostbootstrap-core/internal/authority/HostBootstrap/ProjectScope.hs", "src/HostBootstrap/ProjectScope.hs")
    , ("core/hostbootstrap-core/internal/ownership/HostBootstrap/Protected.hs", "src/HostBootstrap/Protected.hs")
    , ("core/hostbootstrap-core/internal/ownership/HostBootstrap/Protected/Publication.hs", "src/HostBootstrap/Protected/Publication.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs", "src/HostBootstrap/Step.hs")
    , ("core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Substrate.hs", "src/HostBootstrap/Substrate.hs")
    , ("quality/src/HostBootstrap/Quality/Digest.hs", "src/HostBootstrap/Quality/Digest.hs")
    , ("core/hostbootstrap-core/test/ReverseTraversalOrderSpec.hs", "test/ReverseTraversalOrderSpec.hs")
    ]

checkCandidates :: FilePath -> FilePath -> FilePath -> Mutation -> (String -> IO ()) -> FilePath -> IO ()
checkCandidates checkout fixtureRoot cabal mutation step prefix = do
    step "copy the native reverse traversal sources and the registered assertion"
    stage checkout fixtureRoot prefix
    let stagedTraversal = prefix </> "src" </> "HostBootstrap" </> "Teardown.hs"
        selection = "--pattern=$0 == " <> show (casePath mutation)
        checkExecutable executable = do
            listed <- requireSuccess (command prefix executable) ["--list-tests", selection]
            lines listed @?= [casePath mutation]
            command prefix executable [selection]
    checkoutSource <- ByteString.readFile (checkout </> mutationSource mutation)
    requireIdentical checkout prefix stagedInputs
    source <- ByteString.readFile stagedTraversal
    putStrLn ("Mutation " <> mutationId mutation <> " at " <> mutationSource mutation)
    Text.putStrLn ("Healthy source SHA-256 " <> sha256Hex source)
    step "compile the healthy candidate and run the exact core assertion"
    healthy <- buildFixture prefix cabal
    (status, output) <- checkExecutable healthy
    assertBool output (status == ExitSuccess && "All 1 tests passed" `isInfixOf` output)
    healthyIdentity <- sha256Hex <$> ByteString.readFile healthy
    step "compile the candidate with the registered source change"
    changeSource stagedTraversal mutation source
    changed <- ByteString.readFile stagedTraversal
    Text.putStrLn ("Mutated source SHA-256 " <> sha256Hex changed)
    requireIdentical checkout prefix (filter ((/= mutationSource mutation) . fst) stagedInputs)
    variant <- buildFixture prefix cabal
    variantIdentity <- sha256Hex <$> ByteString.readFile variant
    assertBool "the rebuilt mutant must have a different executable digest" (healthyIdentity /= variantIdentity)
    step "require the same assertion to expose the parent cleanup offered before its child"
    (mutantStatus, mutantOutput) <- checkExecutable variant
    mutantStatus @?= ExitFailure 1
    let expected = [expectedRefusal mutation, observedMutation mutation, "1 out of 1 tests failed"]
    assertBool mutantOutput (all (`isInfixOf` mutantOutput) expected)
    step "confirm the checkout still holds the healthy candidate"
    ByteString.readFile (checkout </> mutationSource mutation) >>= (@?= checkoutSource)

stage :: FilePath -> FilePath -> FilePath -> IO ()
stage checkout fixtureRoot prefix = do
    forM_ ["cabal.project", "hostbootstrap-reverse-traversal-fixture.cabal"] $ \name ->
        copyInput (fixtureRoot </> "fixture" </> name) (prefix </> name)
    copyInput (fixtureRoot </> "fixture" </> "Spec.hs") (prefix </> "test" </> "Spec.hs")
    forM_ stagedInputs $ \(origin, staged) ->
        copyInput (checkout </> origin) (prefix </> staged)

copyInput :: FilePath -> FilePath -> IO ()
copyInput source destination = do
    createDirectoryIfMissing True (takeDirectory destination)
    copyFile source destination

-- | Each staged copy holds exactly the bytes of the checkout file it came from.
requireIdentical :: FilePath -> FilePath -> [(FilePath, FilePath)] -> IO ()
requireIdentical checkout prefix inputs =
    forM_ inputs $ \(origin, staged) -> do
        original <- ByteString.readFile (checkout </> origin)
        copied <- ByteString.readFile (prefix </> staged)
        assertBool (staged <> " differs from " <> origin) (copied == original)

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
        target = "test:reverse-traversal-fixture"
    _ <- requireSuccess runCabal ["build", "--offline", target]
    output <- requireSuccess runCabal ["list-bin", "--offline", target]
    case lines output of
        [executable] -> pure executable
        _ -> assertFailure ("could not identify the built reverse traversal fixture:\n" <> output)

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
