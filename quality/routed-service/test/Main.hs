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
    parseJSON = withObject "routed service contract mutation" $ \record ->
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
    defaultMain (testCaseSteps "the uncovered-route and dropped-engine assertions detect their compiled mutations" qualify)

qualify :: (String -> IO ()) -> IO ()
qualify step = do
    cwdPath <- getCurrentDirectory
    checkout <- findRepoRoot cwdPath >>= maybe (assertFailure "could not locate the source checkout") pure
    cabal <- findExecutable "cabal" >>= maybe (assertFailure "could not locate Cabal") pure
    let fixtureRoot = checkout </> "quality" </> "routed-service"
    mutations <- either assertFailure pure =<< eitherDecodeFileStrict' (fixtureRoot </> "mutations.json")
    map mutationId mutations @?= ["admit-route-without-journey", "admit-missing-engine-result"]
    map mutationSource mutations @?= [contractSource, contractSource]
    withSystemTempDirectory "hostbootstrap-routed-service-proof" $
        checkCandidates checkout fixtureRoot cabal mutations step

-- | The one production module the registered variants edit.
contractSource :: FilePath
contractSource = "core/hostbootstrap-core/src/HostBootstrap/Service/Routed.hs"

{- | Every file the fixture compiles besides its own entry point: the checkout file it
is copied from and the place it takes in the prefix.
-}
stagedInputs :: [(FilePath, FilePath)]
stagedInputs =
    [ (contractSource, "src/HostBootstrap/Service/Routed.hs")
    , ("core/hostbootstrap-core/test/RoutedServiceContractSpec.hs", "test/RoutedServiceContractSpec.hs")
    ]

checkCandidates :: FilePath -> FilePath -> FilePath -> [Mutation] -> (String -> IO ()) -> FilePath -> IO ()
checkCandidates checkout fixtureRoot cabal mutations step prefix = do
    step "copy the contract source and the registered assertions"
    stage checkout fixtureRoot prefix
    requireIdentical checkout prefix stagedInputs
    checkoutSource <- ByteString.readFile (checkout </> contractSource)
    Text.putStrLn ("Healthy source SHA-256 " <> sha256Hex checkoutSource)
    step "compile the healthy candidate and run each exact core assertion"
    healthy <- buildFixture prefix cabal
    forM_ mutations $ \mutation -> do
        (status, output) <- checkExecutable prefix healthy mutation
        assertBool output (status == ExitSuccess && "All 1 tests passed" `isInfixOf` output)
    healthyIdentity <- sha256Hex <$> ByteString.readFile healthy
    forM_ mutations $ \mutation -> do
        putStrLn ("Mutation " <> mutationId mutation <> " at " <> mutationSource mutation)
        step ("compile the candidate with the registered change " <> mutationId mutation)
        changeSource stagedSource mutation checkoutSource
        changed <- ByteString.readFile stagedSource
        Text.putStrLn ("Mutated source SHA-256 " <> sha256Hex changed)
        variant <- buildFixture prefix cabal
        variantIdentity <- sha256Hex <$> ByteString.readFile variant
        assertBool "the rebuilt mutant must have a different executable digest" (healthyIdentity /= variantIdentity)
        step ("require the same assertion to expose " <> mutationId mutation)
        (mutantStatus, mutantOutput) <- checkExecutable prefix variant mutation
        mutantStatus @?= ExitFailure 1
        let expected = [expectedRefusal mutation, observedMutation mutation, "1 out of 1 tests failed"]
        assertBool mutantOutput (all (`isInfixOf` mutantOutput) expected)
        step "restore the candidate and confirm the checkout still holds the healthy source"
        copyFile (checkout </> contractSource) stagedSource
        requireIdentical checkout prefix stagedInputs
        ByteString.readFile (checkout </> contractSource) >>= (@?= checkoutSource)
  where
    stagedSource = prefix </> "src" </> "HostBootstrap" </> "Service" </> "Routed.hs"

-- | List the one selected assertion, then run it.
checkExecutable :: FilePath -> FilePath -> Mutation -> IO (ExitCode, String)
checkExecutable prefix executable mutation = do
    let selection = "--pattern=$0 == " <> show (casePath mutation)
    listed <- requireSuccess (command prefix executable) ["--list-tests", selection]
    lines listed @?= [casePath mutation]
    command prefix executable [selection]

stage :: FilePath -> FilePath -> FilePath -> IO ()
stage checkout fixtureRoot prefix = do
    forM_ ["cabal.project", "hostbootstrap-routed-service-fixture.cabal"] $ \name ->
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

-- | Replace the one registered line of the staged copy; the checkout is never written.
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
        target = "test:routed-service-fixture"
    _ <- requireSuccess runCabal ["build", "--offline", target]
    output <- requireSuccess runCabal ["list-bin", "--offline", target]
    case lines output of
        [executable] -> pure executable
        _ -> assertFailure ("could not identify the built routed service fixture:\n" <> output)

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
