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
    parseJSON = withObject "interrupted run recovery ownership mutation" $ \record ->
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
    defaultMain (testCaseSteps "the foreign-bytes assertion detects the compiled generated-config recovery mutation" qualify)

qualify :: (String -> IO ()) -> IO ()
qualify step = do
    cwdPath <- getCurrentDirectory
    checkout <- findRepoRoot cwdPath >>= maybe (assertFailure "could not locate the source checkout") pure
    cabal <- findExecutable "cabal" >>= maybe (assertFailure "could not locate Cabal") pure
    let fixtureRoot = checkout </> "quality" </> "recovery-ownership"
    mutation <- either assertFailure pure =<< eitherDecodeFileStrict' (fixtureRoot </> "mutation.json")
    mutationSource mutation @?= recoverySource
    withSystemTempDirectory "hostbootstrap-recovery-ownership-proof" $
        checkCandidates checkout fixtureRoot cabal mutation step

-- | The one production module the registered variant edits.
recoverySource :: FilePath
recoverySource = "core/hostbootstrap-core/src/HostBootstrap/Harness/GeneratedConfig.hs"

{- | Every file the fixture compiles besides its own entry point: the checkout file it
is copied from and the place it takes in the prefix.
-}
stagedInputs :: [(FilePath, FilePath)]
stagedInputs =
    [ (recoverySource, "src/HostBootstrap/Harness/GeneratedConfig.hs")
    , (ownership "Ownership/Clause.hs", "src/HostBootstrap/Ownership/Clause.hs")
    , (ownership "Ownership/Internal.hs", "src/HostBootstrap/Ownership/Internal.hs")
    , (ownership "Ownership/Manifest.hs", "src/HostBootstrap/Ownership/Manifest.hs")
    , (ownership "Ownership/Object.hs", "src/HostBootstrap/Ownership/Object.hs")
    , (ownership "Ownership/Posix.hs", "src/HostBootstrap/Ownership/Posix.hs")
    , (ownership "Ownership/Primitive.hs", "src/HostBootstrap/Ownership/Primitive.hs")
    , (ownership "Ownership/Row.hs", "src/HostBootstrap/Ownership/Row.hs")
    , (ownership "Ownership/Tape.hs", "src/HostBootstrap/Ownership/Tape.hs")
    , (ownership "Ownership/Windows.hs", "src/HostBootstrap/Ownership/Windows.hs")
    , (ownership "Protected.hs", "src/HostBootstrap/Protected.hs")
    , (ownership "Protected/Publication.hs", "src/HostBootstrap/Protected/Publication.hs")
    , ("core/hostbootstrap-core/test/InterruptedConfigRecoverySpec.hs", "test/InterruptedConfigRecoverySpec.hs")
    ]
  where
    ownership path = "core/hostbootstrap-core/internal/ownership/HostBootstrap" </> path

checkCandidates :: FilePath -> FilePath -> FilePath -> Mutation -> (String -> IO ()) -> FilePath -> IO ()
checkCandidates checkout fixtureRoot cabal mutation step prefix = do
    step "copy the native generated-config recovery sources and the registered assertion"
    stage checkout fixtureRoot prefix
    let stagedRecovery = prefix </> "src" </> "HostBootstrap" </> "Harness" </> "GeneratedConfig.hs"
        selection = "--pattern=$0 == " <> show (casePath mutation)
        checkExecutable executable = do
            listed <- requireSuccess (command prefix executable) ["--list-tests", selection]
            lines listed @?= [casePath mutation]
            command prefix executable [selection]
    checkoutSource <- ByteString.readFile (checkout </> mutationSource mutation)
    requireIdentical checkout prefix stagedInputs
    source <- ByteString.readFile stagedRecovery
    putStrLn ("Mutation " <> mutationId mutation <> " at " <> mutationSource mutation)
    Text.putStrLn ("Healthy source SHA-256 " <> sha256Hex source)
    step "compile the healthy candidate and run the exact core assertion"
    healthy <- buildFixture prefix cabal
    (status, output) <- checkExecutable healthy
    assertBool output (status == ExitSuccess && "All 1 tests passed" `isInfixOf` output)
    healthyIdentity <- sha256Hex <$> ByteString.readFile healthy
    step "compile the candidate with the registered source change"
    changeSource stagedRecovery mutation source
    changed <- ByteString.readFile stagedRecovery
    Text.putStrLn ("Mutated source SHA-256 " <> sha256Hex changed)
    requireIdentical checkout prefix (filter ((/= mutationSource mutation) . fst) stagedInputs)
    variant <- buildFixture prefix cabal
    variantIdentity <- sha256Hex <$> ByteString.readFile variant
    assertBool "the rebuilt mutant must have a different executable digest" (healthyIdentity /= variantIdentity)
    step "require the same assertion to expose the adopted foreign config"
    (mutantStatus, mutantOutput) <- checkExecutable variant
    mutantStatus @?= ExitFailure 1
    let expected = [expectedRefusal mutation, observedMutation mutation, "1 out of 1 tests failed"]
    assertBool mutantOutput (all (`isInfixOf` mutantOutput) expected)
    step "confirm the checkout still holds the healthy candidate"
    ByteString.readFile (checkout </> mutationSource mutation) >>= (@?= checkoutSource)

stage :: FilePath -> FilePath -> FilePath -> IO ()
stage checkout fixtureRoot prefix = do
    forM_ ["cabal.project", "hostbootstrap-recovery-ownership-fixture.cabal"] $ \name ->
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
        target = "test:recovery-ownership-fixture"
    _ <- requireSuccess runCabal ["build", "--offline", target]
    output <- requireSuccess runCabal ["list-bin", "--offline", target]
    case lines output of
        [executable] -> pure executable
        _ -> assertFailure ("could not identify the built recovery ownership fixture:\n" <> output)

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
