module Main (main) where

import Control.Monad (forM_)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Char8 as ByteStringChar
import Data.List (find, isInfixOf)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Distribution.System (Arch (X86_64), OS (Windows), Platform (..))
import HostBootstrap.Quality.Artifacts
import HostBootstrap.Quality.Components
import System.Directory (createDirectoryIfMissing)
import System.FilePath (takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (callProcess)
import Test.Tasty (defaultMain, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

main :: IO ()
main =
    defaultMain $
        testGroup
            "Source inventory controls"
            [ testCase "Cabal profiles retain every private and public component" componentCase
            , testCase "authored untracked source binds the copied bytes" snapshotCase
            , testCase "tracked ignored output, renamed binaries and misplaced generated text are refused" artifactCase
            ]

componentCase :: IO ()
componentCase = withSystemTempDirectory "hb-components" verifyComponentInventory

verifyComponentInventory :: FilePath -> IO ()
verifyComponentInventory root = do
    let cabalFile = "sample.cabal"
    writeInput root cabalFile $
        unlines
            [ "cabal-version: 3.12"
            , "name: sample"
            , "version: 0.1"
            , "extra-source-files: test/fixtures/*.hs"
            , "data-dir: data"
            , "data-files: policy.txt"
            , "common shared"
            , "  default-language: Haskell2010"
            , "  default-extensions: CPP"
            , "library"
            , "  import: shared"
            , "  hs-source-dirs: src"
            , "  exposed-modules: Sample"
            , "  if os(windows)"
            , "    cpp-options: -DTEST_WINDOWS"
            , "library hidden"
            , "  import: shared"
            , "  hs-source-dirs: private"
            , "  exposed-modules: Hidden"
            , "  visibility: private"
            , "executable sample"
            , "  import: shared"
            , "  hs-source-dirs: app"
            , "  main-is: Main.hs"
            , "test-suite smoke"
            , "  import: shared"
            , "  type: exitcode-stdio-1.0"
            , "  hs-source-dirs: test"
            , "  main-is: Main.hs"
            , "benchmark speed"
            , "  import: shared"
            , "  type: exitcode-stdio-1.0"
            , "  hs-source-dirs: bench"
            , "  main-is: Main.hs"
            ]
    forM_ ["src/Sample.hs", "private/Hidden.hs", "app/Main.hs", "test/Main.hs", "bench/Main.hs", "test/fixtures/Forbidden.hs", "data/policy.txt"] $
        \path -> writeInput root path "authored fixture\n"
    let windows = nativeProfile{profilePlatform = Platform X86_64 Windows}
    (components, ancillary) <- readComponents root cabalFile windows >>= either assertFailure pure
    componentDifference ["lib", "lib:hidden", "exe:sample", "test:smoke", "bench:speed"] components @?= ([], [])
    componentDifference ["lib", "exe:sample", "test:smoke", "bench:speed"] components @?= ([], ["lib:hidden"])
    componentDifference
        ["lib", "lib:hidden", "exe:sample", "test:smoke", "bench:speed"]
        (filter ((/= "lib:hidden") . componentName) components)
        @?= (["lib:hidden"], [])
    ancillary @?= ["data/policy.txt", "test/fixtures/Forbidden.hs"]
    exposed <- maybe (assertFailure "missing public library") pure (find ((== "lib") . componentName) components)
    componentRoots exposed @?= ["src"]
    componentCppOptions exposed @?= ["-DTEST_WINDOWS"]
    componentExtensions exposed @?= ["CPP"]
    componentInputs exposed @?= [Authored "src/Sample.hs"]

snapshotCase :: IO ()
snapshotCase = withSystemTempDirectory "hb-index" verifySourceSnapshot

verifySourceSnapshot :: FilePath -> IO ()
verifySourceSnapshot root = do
    callProcess "git" ["init", "--quiet", root]
    writeInput root "src/Authored.hs" "module Authored where\n"
    observed <- checkoutFacts root >>= either assertFailure pure
    newPaths observed @?= Set.singleton "src/Authored.hs"
    result <- auditArtifacts root [] observed
    manifest <- either (assertFailure . unlines) pure (sourceManifest result ["src/Authored.hs"])
    withSystemTempDirectory "hb-build-input" (verifyCopiedSnapshot manifest)

verifyCopiedSnapshot :: SourceManifest -> FilePath -> IO ()
verifyCopiedSnapshot manifest destination = do
    let input = "src/Authored.hs"
        content = "module Authored where\n"
        expected = Map.singleton input (ByteStringChar.pack content)
    writeInput destination input content
    verified <- verifyCopiedInputs destination manifest
    verified @?= Right expected
    writeInput destination input "module Changed where\n"
    changed <- verifyCopiedInputs destination manifest
    changed @?= Left "src/Authored.hs: copied bytes disagree with the audited source manifest"

artifactCase :: IO ()
artifactCase = withSystemTempDirectory "hb-artifacts" verifyArtifactRefusal

verifyArtifactRefusal :: FilePath -> IO ()
verifyArtifactRefusal root = do
    writeInput root "build/forced.txt" "generated output\n"
    writeInput root "visible.txt" "-- Generated by fixture producer\n"
    ByteString.writeFile (root </> "notes.md") (ByteString.pack [127, 69, 76, 70, 0, 10])
    let paths = Set.fromList ["build/forced.txt", "visible.txt", "notes.md"]
        facts = Checkout paths Set.empty (Set.singleton "build/forced.txt")
        producer = Producer "build" (ByteStringChar.pack "-- Generated by fixture producer")
    result <- auditArtifacts root [producer] facts
    result
        @?= Map.fromList
            [ ("build/forced.txt", Refused "tracked path matches a generated-output ignore rule")
            , ("notes.md", Refused "binary or non-UTF-8 artifact")
            , ("visible.txt", Refused "generated text outside its producer's output root")
            ]
    case sourceManifest result [] of
        Right _ -> assertFailure "refused artifacts cannot yield a source manifest"
        Left failures -> assertBool (unlines failures) (any ("notes.md" `isInfixOf`) failures)

writeInput :: FilePath -> FilePath -> String -> IO ()
writeInput root path contents = do
    let target = root </> path
    createDirectoryIfMissing True (takeDirectory target)
    writeFile target contents
