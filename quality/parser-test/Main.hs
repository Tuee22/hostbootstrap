module Main (main) where

import AdvisorySpec (advisoryTests)
import CalibrationSpec (calibrationTests)
import qualified Data.List as List
import Distribution.System (Arch (X86_64), OS (Linux, Windows), Platform (..))
import HostBootstrap.Quality.Components
import HostBootstrap.Quality.Expressions
import HostBootstrap.Quality.SourceParser
import MetricsSpec (metricsTests)
import PipelineSpec (pipelineTests)
import PolicySpec (policyTests)
import System.Directory (createDirectoryIfMissing)
import System.FilePath (takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty (defaultMain, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

main :: IO ()
main = do
    calibration <- calibrationTests
    defaultMain $
        testGroup
            "Source parser controls"
            [ testCase "ordinary application, grouping, dollar and ampersand agree" applicationCase
            , testCase "a local operator and its binding retain independent regions" shadowCase
            , testCase "Cabal CPP profiles preserve the source spans of both branches" cppCase
            , testCase "unreadable input and unsupported syntax are analysis failures" analysisCase
            , metricsTests
            , pipelineTests
            , advisoryTests
            , policyTests
            , calibration
            ]

applicationCase :: IO ()
applicationCase = do
    syntax <-
        parseModuleSource
            []
            "Application.hs"
            ( unlines
                [ "module Application where"
                , "import Data.Function ((&))"
                , "ordinary = f (g a)"
                , "grouped = ((f) ((g) (a)))"
                , "dollar = f $ g $ a"
                , "ampersand = a & g & f"
                ]
            )
            >>= either assertFailure pure
    let shapes = map (renderShape . regionExpression) (parsedRegions syntax)
    shapes @?= replicate 4 "apply(f,apply(g,a))"
    map (spanStart . exprSpan . regionExpression) (parsedRegions syntax)
        @?= [(3, 12), (4, 12), (5, 10), (6, 13)]

shadowCase :: IO ()
shadowCase = do
    syntax <-
        parseModuleSource
            []
            "Shadow.hs"
            ( unlines
                [ "module Shadow where"
                , "outer = f $ x $ y"
                , "  where"
                , "    ($) g a = g a"
                , "ordinary = f $ x"
                ]
            )
            >>= either assertFailure pure
    let shapes = [(regionBinding region, renderShape (regionExpression region)) | region <- parsedRegions syntax]
    shapes @?= [("outer", "operator:$(operator:$(f,x),y)"), ("$", "apply(g,a)"), ("ordinary", "apply(f,x)")]

cppCase :: IO ()
cppCase = withParserFixture $ \root -> do
    writeInput
        root
        "src/Fixture.hs"
        ( unlines
            [ "module Fixture where"
            , "#ifdef mingw32_HOST_OS"
            , "subject = windowsOnly"
            , "#else"
            , "subject = linuxOnly"
            , "#endif"
            ]
        )
    let expected = [(Windows, "windowsOnly", (3, 11)), (Linux, "linuxOnly", (5, 11))]
    mapM_ (checkBranch root) expected
  where
    checkBranch root (os, name, start) = do
        component <- libraryFor root nativeProfile{profilePlatform = Platform X86_64 os}
        parsed <- parseComponentSource root component "src/Fixture.hs" >>= either assertFailure pure
        case parsedRegions parsed of
            [Region "subject" 0 expression] -> do
                exprForm expression @?= Atom name
                spanStart (exprSpan expression) @?= start
                spanFile (exprSpan expression) @?= "src/Fixture.hs"
            regions -> assertFailure ("expected one selected branch, got " ++ show regions)

analysisCase :: IO ()
analysisCase = do
    withParserFixture verifyMissingSource
    result <- parseModuleSource [] "Arrow.hs" "{-# LANGUAGE Arrows #-}\nsubject = proc x -> returnA -< x\n"
    case result of
        Left message -> assertBool message ("unsupported expression HsProc" `List.isInfixOf` message)
        Right _ -> assertFailure "an unsupported expression produced a normalized region"

verifyMissingSource :: FilePath -> IO ()
verifyMissingSource root = do
    component <- libraryFor root nativeProfile
    missing <- parseComponentSource root component "src/Fixture.hs"
    case missing of
        Left message -> assertBool message ("Fixture.hs" `List.isInfixOf` message)
        Right _ -> assertFailure "missing input parsed successfully"

withParserFixture :: (FilePath -> IO a) -> IO a
withParserFixture action = withSystemTempDirectory "hb-source-parser" $ \root -> do
    writeInput
        root
        "sample.cabal"
        ( unlines
            [ "cabal-version: 3.12"
            , "name: sample"
            , "version: 0.1"
            , "library"
            , "  default-language: Haskell2010"
            , "  default-extensions: CPP"
            , "  hs-source-dirs: src"
            , "  exposed-modules: Fixture"
            ]
        )
    action root

libraryFor :: FilePath -> Profile -> IO Component
libraryFor root profile = do
    (components, _) <- readComponents root "sample.cabal" profile >>= either assertFailure pure
    case components of
        [component] -> pure component
        _ -> assertFailure "expected the fixture library"

writeInput :: FilePath -> FilePath -> String -> IO ()
writeInput root relative source = do
    let target = root </> relative
    createDirectoryIfMissing True (takeDirectory target)
    writeFile target source

renderShape :: Expr -> String
renderShape expression = case exprForm expression of
    Atom value -> value
    Apply{} -> shape "apply"
    Operator name _ _ -> shape ("operator:" ++ name)
    _ -> show (exprForm expression)
  where
    shape name = concat [name, "(", children, ")"]
    children = List.intercalate "," (map renderShape (exprChildren expression))
