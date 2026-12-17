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
    parseJSON = withObject "record tape reservation release mutation" $ \record ->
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
    defaultMain (testCaseSteps "the foreign-release assertion detects the compiled record tape mutation" qualify)

qualify :: (String -> IO ()) -> IO ()
qualify step = do
    cwdPath <- getCurrentDirectory
    checkout <- findRepoRoot cwdPath >>= maybe (assertFailure "could not locate the source checkout") pure
    cabal <- findExecutable "cabal" >>= maybe (assertFailure "could not locate Cabal") pure
    let fixtureRoot = checkout </> "quality" </> "reservation-ownership"
    mutation <- either assertFailure pure =<< eitherDecodeFileStrict' (fixtureRoot </> "mutation.json")
    mutationSource mutation @?= tapeSource
    withSystemTempDirectory "hostbootstrap-reservation-ownership-proof" $
        checkCandidates checkout fixtureRoot cabal mutation step

-- | The one production module the registered variant edits.
tapeSource :: FilePath
tapeSource = "core/hostbootstrap-core/internal/ownership/HostBootstrap/Ownership/Tape.hs"

-- | The production modules the isolated prefix compiles, as checkout path and staged path.
stagedModules :: [(FilePath, FilePath)]
stagedModules =
    [ (tapeSource, "src/HostBootstrap/Ownership/Tape.hs")
    , ("core/hostbootstrap-core/internal/ownership/HostBootstrap/Ownership/Object.hs", "src/HostBootstrap/Ownership/Object.hs")
    , ("core/hostbootstrap-core/internal/ownership/HostBootstrap/Protected.hs", "src/HostBootstrap/Protected.hs")
    , ("core/hostbootstrap-core/internal/ownership/HostBootstrap/Protected/Publication.hs", "src/HostBootstrap/Protected/Publication.hs")
    ]

checkCandidates :: FilePath -> FilePath -> FilePath -> Mutation -> (String -> IO ()) -> FilePath -> IO ()
checkCandidates checkout fixtureRoot cabal mutation step prefix = do
    step "copy the native record tape sources and the registered assertion"
    stage checkout fixtureRoot prefix
    let stagedTape = prefix </> "src" </> "HostBootstrap" </> "Ownership" </> "Tape.hs"
        selection = "--pattern=$0 == " <> show (casePath mutation)
        checkExecutable executable = do
            listed <- requireSuccess (command prefix executable) ["--list-tests", selection]
            lines listed @?= [casePath mutation]
            command prefix executable [selection]
    forM_ stagedModules $ \(origin, staged) -> do
        checkoutBytes <- ByteString.readFile (checkout </> origin)
        stagedBytes <- ByteString.readFile (prefix </> staged)
        stagedBytes @?= checkoutBytes
    checkoutSource <- ByteString.readFile (checkout </> mutationSource mutation)
    source <- ByteString.readFile stagedTape
    source @?= checkoutSource
    putStrLn ("Mutation " <> mutationId mutation <> " at " <> mutationSource mutation)
    Text.putStrLn ("Healthy source SHA-256 " <> sha256Hex source)
    step "compile the healthy candidate and run the exact core assertion"
    healthy <- buildFixture prefix cabal
    (status, output) <- checkExecutable healthy
    assertBool output (status == ExitSuccess && "All 1 tests passed" `isInfixOf` output)
    healthyIdentity <- sha256Hex <$> ByteString.readFile healthy
    step "compile the candidate with the registered source change"
    changeSource stagedTape mutation source
    changed <- ByteString.readFile stagedTape
    Text.putStrLn ("Mutated source SHA-256 " <> sha256Hex changed)
    variant <- buildFixture prefix cabal
    variantIdentity <- sha256Hex <$> ByteString.readFile variant
    assertBool "the rebuilt mutant must have a different executable digest" (healthyIdentity /= variantIdentity)
    step "require the same assertion to expose the foreign release"
    (mutantStatus, mutantOutput) <- checkExecutable variant
    mutantStatus @?= ExitFailure 1
    let expected = [expectedRefusal mutation, observedMutation mutation, "1 out of 1 tests failed"]
    assertBool mutantOutput (all (`isInfixOf` mutantOutput) expected)
    step "confirm the checkout still holds the healthy candidate"
    ByteString.readFile (checkout </> mutationSource mutation) >>= (@?= checkoutSource)

stage :: FilePath -> FilePath -> FilePath -> IO ()
stage checkout fixtureRoot prefix = do
    forM_ ["cabal.project", "hostbootstrap-reservation-ownership-fixture.cabal"] $ \name ->
        copyInput (fixtureRoot </> "fixture" </> name) (prefix </> name)
    copyInput (fixtureRoot </> "fixture" </> "Spec.hs") (prefix </> "test" </> "Spec.hs")
    copyInput (checkout </> "core/hostbootstrap-core/test/ReservationReleaseSpec.hs") (prefix </> "test/ReservationReleaseSpec.hs")
    forM_ stagedModules $ \(origin, staged) ->
        copyInput (checkout </> origin) (prefix </> staged)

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
        target = "test:reservation-ownership-fixture"
    _ <- requireSuccess runCabal ["build", "--offline", target]
    output <- requireSuccess runCabal ["list-bin", "--offline", target]
    case lines output of
        [executable] -> pure executable
        _ -> assertFailure ("could not identify the built reservation fixture:\n" <> output)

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
