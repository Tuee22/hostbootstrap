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
    parseJSON = withObject "prepared-operation journal graph mutation" $ \record ->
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
    defaultMain (testCaseSteps "the journal-graph assertion detects the compiled prepared-operation mutation" qualify)

qualify :: (String -> IO ()) -> IO ()
qualify step = do
    cwdPath <- getCurrentDirectory
    checkout <- findRepoRoot cwdPath >>= maybe (assertFailure "could not locate the source checkout") pure
    cabal <- findExecutable "cabal" >>= maybe (assertFailure "could not locate Cabal") pure
    let fixtureRoot = checkout </> "quality" </> "prepared-preconditions"
    mutation <- either assertFailure pure =<< eitherDecodeFileStrict' (fixtureRoot </> "mutation.json")
    mutationSource mutation @?= reconcileSource
    withSystemTempDirectory "hostbootstrap-prepared-preconditions-proof" $
        checkCandidates checkout fixtureRoot cabal mutation step

-- | The one production module the registered variant edits.
reconcileSource :: FilePath
reconcileSource = "core/hostbootstrap-core/src/HostBootstrap/Reconcile.hs"

{- | Every production source the isolated fixture compiles, unchanged. They are
the repository modules the reconciler imports, directly or through one another,
plus the digest module of the quality package the ownership layer re-exports.
-}
stagedProduction :: [FilePath]
stagedProduction =
    [ "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Authority.hs"
    , "core/hostbootstrap-core/internal/authority/HostBootstrap/Authority/Kernel.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Authority/Internal.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Class.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Class/Internal.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Fields.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Fields/Internal.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Install/Native.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Schema.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Schema/Internal.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Config/Vocab.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Context.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Dhall/Gen.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Dhall/Hoist.hs"
    , "core/hostbootstrap-core/internal/ownership/HostBootstrap/Digest.hs"
    , "core/hostbootstrap-core/internal/effect/HostBootstrap/Effect/Run.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Internal.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Recovery.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Rooted.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Harness.hs"
    , "core/hostbootstrap-core/internal/harness-lifecycle/HostBootstrap/Harness/Lifecycle/Internal.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/HostConfig.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/HostTool.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Dependency/Internal.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Execution.hs"
    , "core/hostbootstrap-core/internal/lifecycle-representation/HostBootstrap/Lifecycle/Execution/Core.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Execution/Internal.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Prepared.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Prepared/Internal.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/ResourceRecord.hs"
    , "core/hostbootstrap-core/internal/lifecycle-representation/HostBootstrap/Lifecycle/Snapshot/Core.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lift/Context.hs"
    , "core/hostbootstrap-core/internal/network-port/HostBootstrap/Network/Port.hs"
    , "core/hostbootstrap-core/internal/plan-resource/HostBootstrap/Plan/Resource.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/ProjectPlan.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/ProjectRoot.hs"
    , "core/hostbootstrap-core/internal/authority/HostBootstrap/ProjectScope.hs"
    , "core/hostbootstrap-core/internal/ownership/HostBootstrap/Protected.hs"
    , "core/hostbootstrap-core/internal/ownership/HostBootstrap/Protected/Publication.hs"
    , "core/hostbootstrap-core/internal/readiness/HostBootstrap/Readiness/Kernel.hs"
    , reconcileSource
    , "core/hostbootstrap-core/internal/reconcile-error/HostBootstrap/Reconcile/Error.hs"
    , "core/hostbootstrap-core/internal/provider-start/HostBootstrap/Reconcile/ProviderStart/Internal.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs"
    , "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Substrate.hs"
    , "quality/src/HostBootstrap/Quality/Digest.hs"
    ]

-- | Where a staged production source sits under the fixture's source root.
stagedPath :: FilePath -> FilePath
stagedPath source = "src" </> joinPath (dropWhile (/= "HostBootstrap") (splitDirectories source))

checkCandidates :: FilePath -> FilePath -> FilePath -> Mutation -> (String -> IO ()) -> FilePath -> IO ()
checkCandidates checkout fixtureRoot cabal mutation step prefix = do
    step "copy the native reconciler sources and the registered assertion"
    stage checkout fixtureRoot prefix
    putStrLn ("Staged " <> show (length stagedProduction) <> " production modules")
    let stagedReconcile = prefix </> stagedPath reconcileSource
        selection = "--pattern=$0 == " <> show (casePath mutation)
        checkExecutable executable = do
            listed <- requireSuccess (command prefix executable) ["--list-tests", selection]
            lines listed @?= [casePath mutation]
            command prefix executable [selection]
    forM_ stagedProduction $ \relative -> do
        original <- ByteString.readFile (checkout </> relative)
        staged <- ByteString.readFile (prefix </> stagedPath relative)
        assertBool ("the staged copy of " <> relative <> " differs from the checkout") (original == staged)
    checkoutSource <- ByteString.readFile (checkout </> mutationSource mutation)
    source <- ByteString.readFile stagedReconcile
    putStrLn ("Mutation " <> mutationId mutation <> " at " <> mutationSource mutation)
    Text.putStrLn ("Healthy source SHA-256 " <> sha256Hex source)
    step "compile the healthy candidate and run the exact core assertion"
    healthy <- buildFixture prefix cabal
    (status, output) <- checkExecutable healthy
    assertBool output (status == ExitSuccess && "All 1 tests passed" `isInfixOf` output)
    healthyIdentity <- sha256Hex <$> ByteString.readFile healthy
    step "compile the candidate with the registered source change"
    changeSource stagedReconcile mutation source
    changed <- ByteString.readFile stagedReconcile
    Text.putStrLn ("Mutated source SHA-256 " <> sha256Hex changed)
    variant <- buildFixture prefix cabal
    variantIdentity <- sha256Hex <$> ByteString.readFile variant
    assertBool "the rebuilt mutant must have a different executable digest" (healthyIdentity /= variantIdentity)
    step "require the same assertion to expose the unexpected observation"
    (mutantStatus, mutantOutput) <- checkExecutable variant
    mutantStatus @?= ExitFailure 1
    let expected = [expectedRefusal mutation, observedMutation mutation, "1 out of 1 tests failed"]
    assertBool mutantOutput (all (`isInfixOf` mutantOutput) expected)
    step "confirm the checkout still holds the healthy candidate"
    ByteString.readFile (checkout </> mutationSource mutation) >>= (@?= checkoutSource)

stage :: FilePath -> FilePath -> FilePath -> IO ()
stage checkout fixtureRoot prefix = do
    forM_ ["cabal.project", "hostbootstrap-prepared-preconditions-fixture.cabal"] $ \name ->
        copyInput (fixtureRoot </> "fixture" </> name) (prefix </> name)
    copyInput (fixtureRoot </> "fixture" </> "Spec.hs") (prefix </> "test" </> "Spec.hs")
    copyInput
        (checkout </> "core/hostbootstrap-core/test/JournalCommitGraphSpec.hs")
        (prefix </> "test/JournalCommitGraphSpec.hs")
    forM_ stagedProduction $ \relative ->
        copyInput (checkout </> relative) (prefix </> stagedPath relative)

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
        target = "test:prepared-preconditions-fixture"
    _ <- requireSuccess runCabal ["build", "--offline", target]
    output <- requireSuccess runCabal ["list-bin", "--offline", target]
    case lines output of
        [executable] -> pure executable
        _ -> assertFailure ("could not identify the built prepared-operation fixture:\n" <> output)

requireSuccess :: ([String] -> IO (ExitCode, String)) -> [String] -> IO String
requireSuccess run arguments = do
    (status, output) <- run arguments
    assertBool output (status == ExitSuccess)
    pure output

command :: FilePath -> FilePath -> [String] -> IO (ExitCode, String)
command directory executable arguments = do
    result <- timeout (60 * 60 * 1000000) (readCreateProcessWithExitCode process "")
    case result of
        Nothing -> assertFailure ("the prefix command timed out: " <> unwords arguments)
        Just (status, output, diagnostic) -> pure (status, output <> diagnostic)
  where
    process = (proc executable arguments){cwd = Just directory}
