module Main (main) where

import qualified AcceleratorRuntimeSpec
import qualified AcceleratorSpec
import qualified ClusterConfigSpec
import qualified CommandsSpec
import qualified ConfigSpec
import Data.List (isInfixOf)
import GHC.IO.Encoding (getLocaleEncoding, setLocaleEncoding, textEncodingName, utf8)
import HostBootstrap.DocValidator (findRepoRoot)
import qualified PackageSpec
import System.Directory (getCurrentDirectory)
import System.FilePath ((</>))
import Test.Tasty (TestTree, defaultMain, localOption, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))
import Test.Tasty.Runners (NumThreads (NumThreads))
import qualified WebServerSpec

main :: IO ()
main = do
    setLocaleEncoding utf8
    -- One test at a time: the cases open protected stores, bind listeners and read the
    -- shared source tree, and run concurrently the host-teardown cases were seen to fail
    -- about one run in eight on a lock another case held (0 of 40 runs with one thread).
    defaultMain . localOption (NumThreads 1) $
        testGroup
            "hostbootstrap-demo"
            [ AcceleratorSpec.tests
            , AcceleratorRuntimeSpec.tests
            , ClusterConfigSpec.tests
            , CommandsSpec.tests
            , ConfigSpec.tests
            , PackageSpec.tests
            , WebServerSpec.tests
            , componentContract
            , localeEncodingContract
            ]

localeEncodingContract :: TestTree
localeEncodingContract =
    testCase "the demo suite uses UTF-8 locale encoding" $ do
        encoding <- getLocaleEncoding
        textEncodingName encoding @?= "UTF-8"

componentContract :: TestTree
componentContract =
    testCase "the Warp test component retains the threaded RTS contract" $ do
        cwd <- getCurrentDirectory
        root <- findRepoRoot cwd >>= maybe (assertFailure ("could not locate repo root from " ++ cwd)) pure
        cabalFile <- readFile (root </> "demo" </> "hostbootstrap-demo.cabal")
        let stanza =
                unlines
                    . takeWhile isStanzaLine
                    . drop 1
                    . dropWhile (/= "test-suite hostbootstrap-demo-test")
                    $ lines cabalFile
        assertBool
            "hostbootstrap-demo-test must use -threaded, -rtsopts, and -with-rtsopts=-N while WebServerSpec starts Warp"
            ("ghc-options: -threaded -rtsopts \"-with-rtsopts=-N\"" `isInfixOf` stanza)
  where
    isStanzaLine [] = True
    isStanzaLine (' ' : _) = True
    isStanzaLine _ = False
