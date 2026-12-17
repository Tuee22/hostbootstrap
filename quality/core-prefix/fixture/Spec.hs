module Main (main) where

import ConditionalCase (conditionalCase, resetConditionalCompletions)
import Control.Monad (forM_)
import CoverageCheck (ConditionalFamily (..), coverageTests)
import Data.List (isInfixOf, sort)
import GHC.IO.Encoding (setLocaleEncoding, utf8)
import HostBootstrap.CLI.CommandLine (commandLineInfo, configureUtf8Output, runCommandLine)
import Options.Applicative (
    CommandFields,
    Mod,
    ParserInfo,
    ParserResult (..),
    command,
    defaultPrefs,
    execParserPure,
    info,
    metavar,
    progDesc,
    renderFailure,
    strArgument,
 )
import PlatformPath (hostFixturePath, hostPathAsPosixDescriptor)
import qualified SourceGuard as Source
import System.Environment (getArgs, getExecutablePath, withArgs)
import System.Exit (ExitCode (ExitSuccess))
import System.FilePath (isAbsolute)
import System.Process (readProcessWithExitCode)
import Test.Tasty (TestTree, defaultMain, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

main :: IO ()
main = do
    setLocaleEncoding utf8
    args <- getArgs
    case args of
        "--run-fixture-command" : forwarded -> withArgs forwarded runFixtureCommand
        _ -> do
            resetConditionalCompletions
            defaultMain (testGroup "Core scaffolding" (fixtures ++ [coverageTests families fixtures]))

fixtures :: [TestTree]
fixtures =
    [ testCase "each declared command dispatches with its own argument" checkCommandDispatch
    , testCase "the native command runner invokes the selected callback" checkNativeCommand
    , testCase "help lists the declared command surface" checkHelp
    , testCase "undeclared entries are refused" checkUndeclaredCommands
    , testCase "native fixture paths render absolute portable descriptors" checkFixturePath
    , testCase "the source census resolves each declared component module" checkComponentSources
    , testGroup "Conditional rows" [supportedRow, unavailableRow]
    ]

-- The fixture owns its command set and tests the same parser the real entry
-- points share. The phase does not need implementations of those commands.
fixtureParser :: ParserInfo (String, String)
fixtureParser = commandLineInfo "prefix-fixture" (fixtureCommands (,))

fixtureCommands :: (String -> String -> result) -> [Mod CommandFields result]
fixtureCommands dispatch =
    [ command "project" (route "project")
    , command "test" (route "test")
    , command "context" (route "context")
    , command "check-code" (route "check-code")
    ]
  where
    route name = info (dispatch name <$> strArgument (metavar "VALUE")) (progDesc ("Dispatch " <> name))

runFixtureCommand :: IO ()
runFixtureCommand = do
    configureUtf8Output
    runCommandLine "prefix-fixture" (fixtureCommands reportSelection)
  where
    reportSelection name value = putStrLn (name <> ": " <> value)

checkCommandDispatch :: IO ()
checkCommandDispatch = forM_ ["project", "test", "context", "check-code"] checkCommand
  where
    checkCommand name =
        case execParserPure defaultPrefs fixtureParser [name, "candidate"] of
            Success selected -> selected @?= (name, "candidate")
            _ -> assertFailure ("registered command refused: " <> name)

checkNativeCommand :: IO ()
checkNativeCommand = do
    executable <- getExecutablePath
    let arguments = ["--run-fixture-command", "check-code", "évidence"]
    observed <- readProcessWithExitCode executable arguments ""
    observed @?= (ExitSuccess, "check-code: évidence\n", "")

checkHelp :: IO ()
checkHelp = case execParserPure defaultPrefs fixtureParser ["--help"] of
    Failure diagnostic -> do
        let (helpText, _) = renderFailure diagnostic "prefix-fixture"
        forM_ ["project", "test", "context", "check-code"] (checkListed helpText)
    _ -> assertFailure "the help request did not render the command tree"
  where
    checkListed helpText name = assertBool (name <> " is missing from help") (name `isInfixOf` helpText)

checkUndeclaredCommands :: IO ()
checkUndeclaredCommands = forM_ ["foreign-command", "--hostbootstrap-foreign-probe"] checkRefusal
  where
    checkRefusal name =
        case execParserPure defaultPrefs fixtureParser [name] of
            Failure _ -> pure ()
            _ -> assertFailure ("undeclared command was admitted: " <> name)

checkFixturePath :: IO ()
checkFixturePath = do
    let path = hostFixturePath "/D:/phase-2/évidence"
    assertBool "the fixture uses this host's absolute path grammar" (isAbsolute path)
    hostPathAsPosixDescriptor path @?= "/phase-2/évidence"

checkComponentSources :: IO ()
checkComponentSources = Source.withPackageSourceIn ["src"] checkPackage
  where
    checkPackage packageRoot _ = do
        description <- Source.readPackageDescription
        exposed <- either assertFailure pure (Source.effectiveMainExposedModules description)
        sources <- Source.readLibrarySources packageRoot description
        let expected = ["HostBootstrap.CLI.CommandLine", "HostBootstrap.DocValidator"]
        sort exposed @?= expected
        sort [name | (name, _, _) <- sources] @?= expected

families :: [ConditionalFamily]
families =
    [ ConditionalFamily ["Conditional rows", "available"] 1 1 True "the available fixture can run its callback"
    , ConditionalFamily ["Conditional rows", "unavailable"] 1 1 False "the unavailable fixture runs the refusal assertion"
    ]

supportedRow :: TestTree
supportedRow = testGroup "available" [conditionalCase path True "records an available row" checkFixturePath unexpected]
  where
    path = ["Conditional rows", "available"]
    unexpected = assertFailure "an available row refused"

unavailableRow :: TestTree
unavailableRow = testGroup "unavailable" [conditionalCase path False "records an observed refusal" unexpected checkUndeclaredCommands]
  where
    path = ["Conditional rows", "unavailable"]
    unexpected = assertFailure "an unavailable row ran"
