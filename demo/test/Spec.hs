module Main (main) where

import qualified AcceleratorRuntimeSpec
import qualified AcceleratorSpec
import qualified ClusterConfigSpec
import qualified CommandsSpec
import qualified ConfigSpec
import Data.List (isInfixOf)
import GHC.IO.Encoding (getLocaleEncoding, setLocaleEncoding, textEncodingName, utf8)
import qualified GovernanceSpec
import qualified JourneySpec
import qualified PackageSpec
import qualified QualityRouteSpec
import RootSelection (consumerPath, requireConsumerRoot)
import qualified RootSelectionSpec
import System.IO (readFile')
import Test.Tasty (TestTree, defaultMain, localOption, testGroup)
import Test.Tasty.HUnit (assertBool, testCase, (@?=))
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
            , GovernanceSpec.tests
            , JourneySpec.tests
            , PackageSpec.tests
            , QualityRouteSpec.tests
            , RootSelectionSpec.tests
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
        root <- requireConsumerRoot
        cabalFile <- readFile' (consumerPath root ["hostbootstrap-demo.cabal"])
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
