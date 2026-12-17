{- | The mandatory common code check and the project's additive extension.

A project declares a versioned common quality selection and may add checks of
its own. These cases hold the three properties that make the extension
additive: finalization refuses a selection that names no known release or no
safe, distinct source roots; one combinator decides the verdict, with the common
result first and final; and a separately compiled consumer that registers a
no-op extension cannot exit successfully past a failing common check.

Process assertions read exit statuses and the rendering of the expected typed
verdict. Nothing here matches printed success text.
-}
module CheckCodeSpec (tests) where

import CompileFailSpec (withPublicConsumer)
import Control.Exception (displayException, evaluate, throwIO)
import Data.Functor.Identity (Identity (Identity), runIdentity)
import Data.IORef (modifyIORef', newIORef, readIORef, writeIORef)
import Data.List.NonEmpty (NonEmpty ((:|)))
import qualified Data.Text as T
import qualified Fixture
import HostBootstrap.CLI (
    CheckExtension,
    CheckVerdict (..),
    CommonFinding (..),
    CommonQualityError (..),
    CommonQualitySelection (..),
    CommonResult (..),
    ExtensionFailure (..),
    ExtensionResult (..),
    ProjectSpec,
    ProjectSpecBuilder,
    ProjectSpecError (..),
    addForwardChildPlan,
    addSteps,
    checkVerdictExitCode,
    combineChecks,
    currentCommonQualityRelease,
    finalizeProjectSpec,
    projectActionExtension,
    projectCheckVerdict,
    projectSpec,
    renderCheckVerdict,
    runCheckExtension,
 )
import HostBootstrap.Config.Class (failConfigAssembly)
import HostBootstrap.Harness (
    AssertionVerdict (AssertionPass),
    Case (Case),
    CaseLifecycle (AssertOnce),
    TestSuite (TestSuite),
    mkCaseId,
 )
import System.Directory (createDirectoryIfMissing)
import System.Exit (ExitCode (ExitFailure, ExitSuccess), exitSuccess, exitWith)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (readProcessWithExitCode)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
    testGroup
        "CheckCodeSpec"
        [ testGroup "admission at finalization" admissionCases
        , testGroup "the project action adapter" adapterCases
        , testGroup "the one verdict" verdictCases
        , testGroup "the common check at a project root" observationCases
        , withPublicConsumer consumerSource $ \getExecutable ->
            testGroup "a separately compiled consumer" (consumerCases getExecutable)
        ]

-- Admission -----------------------------------------------------------------

type FixtureBuilder = ProjectSpecBuilder Fixture.ProjectConfig Fixture.TestConfig

type FixtureSpec = ProjectSpec Fixture.ProjectConfig Fixture.TestConfig

passingSuite :: TestSuite
passingSuite =
    TestSuite
        (pure (Right ()))
        (\_ _ -> pure ())
        [Case caseNamed AssertOnce]
        (\_ _ -> pure AssertionPass)
        (pure ())
  where
    caseNamed = either (error . show) id (mkCaseId (T.pack "ok"))

builderWith :: CommonQualitySelection -> CheckExtension -> FixtureBuilder
builderWith selection extension =
    addForwardChildPlan Fixture.refusingForwardChildPlan $
        addSteps (\_ _ -> []) $
            projectSpec
                passingSuite
                selection
                extension
                []
                Fixture.testConfigCodec
                (const (Fixture.defaultTestConfig (Fixture.Resources 1 (T.pack "1GiB") (T.pack "1GiB"))))
                (\_ -> failConfigAssembly "the code-check cases never assemble a config")

selectionOf :: [FilePath] -> CommonQualitySelection
selectionOf = CommonQualitySelection currentCommonQualityRelease

noop :: CheckExtension
noop = projectActionExtension (pure ())

refusalOf :: Either ProjectSpecError (ProjectSpec cfg tcfg) -> Maybe ProjectSpecError
refusalOf = either Just (const Nothing)

finalizedWith :: CommonQualitySelection -> CheckExtension -> IO FixtureSpec
finalizedWith selection extension =
    either (assertFailure . ("finalization refused: " <>) . show) pure $
        finalizeProjectSpec (builderWith selection extension)

admissionCases :: [TestTree]
admissionCases =
    [ testCase "the implemented release with safe distinct roots is admitted" $
        refusalOf (finalizeProjectSpec (builderWith (selectionOf ["app", "src/lib"]) noop)) @?= Nothing
    , refusedCase "an unknown policy release" (CommonQualitySelection "0.0.0.0" ["src"]) (UnknownPolicyRelease "0.0.0.0")
    , refusedCase
        "a release that only extends the implemented one"
        (CommonQualitySelection (currentCommonQualityRelease <> ".1") ["src"])
        (UnknownPolicyRelease (currentCommonQualityRelease <> ".1"))
    , refusedCase "the release is judged before the roots" (CommonQualitySelection "0.0.0.0" []) (UnknownPolicyRelease "0.0.0.0")
    , refusedCase "no required source root" (selectionOf []) NoRequiredSourceRoots
    , refusedCase "a root named twice" (selectionOf ["src", "app", "src"]) (DuplicateRequiredSourceRoots ["src"])
    , refusedCase "an unsafe root declared after a safe one" (selectionOf ["app", "../up"]) (UnsafeRequiredSourceRoot "../up")
    ]
        <> [refusedCase ("the unsafe root " <> show root) (selectionOf [root]) (UnsafeRequiredSourceRoot root) | root <- unsafeRoots]
  where
    refusedCase label selection reason =
        testCase label $
            refusalOf (finalizeProjectSpec (builderWith selection noop)) @?= Just (InvalidCommonQuality reason)

unsafeRoots :: [FilePath]
unsafeRoots = ["", "/abs", "../up", "a/../b", "./src", "a//b", "a\\b", "C:src", "src/"]

-- The project action adapter ---------------------------------------------------

adapterCases :: [TestTree]
adapterCases =
    [ extensionCase "an action that returns passes" (pure ()) ExtensionPassed
    , extensionCase "an action that exits successfully passes" exitSuccess ExtensionPassed
    , extensionCase
        "an action that exits with a failing status fails with that status"
        (exitWith (ExitFailure 7))
        (ExtensionFailed (ExtensionExited 7))
    , extensionCase
        "an action that throws fails with the rendered exception"
        (throwIO (userError "seeded failure"))
        (ExtensionFailed (ExtensionRaised (displayException (userError "seeded failure"))))
    ]
  where
    extensionCase label action expected =
        testCase label $ runCheckExtension (projectActionExtension action) >>= (@?= expected)

-- The one verdict --------------------------------------------------------------

missingApp :: CommonFinding
missingApp = RequiredSourceRootMissing "app"

exitedNine :: ExtensionFailure
exitedNine = ExtensionExited 9

violatedCommon :: CommonResult
violatedCommon = CommonViolated (missingApp :| [])

verdictCases :: [TestTree]
verdictCases =
    [ truthRow "common passed and extension passed" CommonPassed ExtensionPassed CheckPassed
    , truthRow "common passed and extension failed" CommonPassed (ExtensionFailed exitedNine) (CheckFailedExtension exitedNine)
    , truthRow "common violated and extension passed" violatedCommon ExtensionPassed (CheckFailedCommon (missingApp :| []))
    , truthRow
        "common violated and extension failed"
        violatedCommon
        (ExtensionFailed exitedNine)
        (CheckFailedCommon (missingApp :| []))
    , testCase "a violated common result is final and the extension is never consulted" $ do
        verdict <- evaluate (runIdentity (combineChecks (Identity violatedCommon) (Identity (error "the extension was consulted"))))
        verdict @?= CheckFailedCommon (missingApp :| [])
    , testCase "the common result is obtained first and the extension only after it passed" $ do
        events <- newIORef []
        let record name result = modifyIORef' events (name :) >> pure result
        _ <- combineChecks (record "common" CommonPassed) (record "extension" ExtensionPassed)
        _ <- combineChecks (record "common" violatedCommon) (record "extension" ExtensionPassed)
        reverse <$> readIORef events >>= (@?= ["common", "extension", "common"])
    , testCase "a passing extension does not make a failing common verdict succeed" $ do
        consulted <- newIORef False
        verdict <- combineChecks (pure violatedCommon) (writeIORef consulted True >> pure ExtensionPassed)
        assertBool "a failing common verdict reached a successful exit status" (checkVerdictExitCode verdict /= ExitSuccess)
        readIORef consulted >>= (@?= False)
    , testCase "each verdict has its own process status" $ do
        checkVerdictExitCode CheckPassed @?= ExitSuccess
        checkVerdictExitCode (CheckFailedCommon (missingApp :| [])) @?= ExitFailure 2
        checkVerdictExitCode (CheckFailedExtension exitedNine) @?= ExitFailure 3
    , testCase "a failing verdict renders one line per finding and a pass renders none" $ do
        renderCheckVerdict CheckPassed @?= []
        length (renderCheckVerdict (CheckFailedCommon (missingApp :| [RequiredSourceRootMissing "src"]))) @?= 2
        length (renderCheckVerdict (CheckFailedExtension exitedNine)) @?= 1
    ]
  where
    truthRow label common extension expected =
        testCase label $
            runIdentity (combineChecks (Identity common) (Identity extension)) @?= expected

-- The common check at a project root ---------------------------------------------

withProjectRoot :: [FilePath] -> (FilePath -> IO a) -> IO a
withProjectRoot present use =
    withSystemTempDirectory "hostbootstrap-check-code" $ \root -> do
        mapM_ (createDirectoryIfMissing True . (root </>)) present
        use root

verdictIn :: [FilePath] -> [FilePath] -> CheckExtension -> IO CheckVerdict
verdictIn declared present extension = do
    spec <- finalizedWith (selectionOf declared) extension
    withProjectRoot present (projectCheckVerdict spec)

observationCases :: [TestTree]
observationCases =
    [ testCase "every required source root present and a passing extension pass" $
        verdictIn ["app", "src"] ["app", "src"] noop >>= (@?= CheckPassed)
    , testCase "a removed required source root fails the check although the extension passes" $
        verdictIn ["app", "src"] ["src"] noop >>= (@?= CheckFailedCommon (missingApp :| []))
    , testCase "every missing root is reported in the declared order" $
        verdictIn ["test", "app", "src"] [] noop
            >>= (@?= CheckFailedCommon (RequiredSourceRootMissing "test" :| [missingApp, RequiredSourceRootMissing "src"]))
    , testCase "a required source root that is a plain file is reported as missing" $ do
        spec <- finalizedWith (selectionOf ["app"]) noop
        verdict <- withProjectRoot [] $ \root -> writeFile (root </> "app") "" >> projectCheckVerdict spec root
        verdict @?= CheckFailedCommon (missingApp :| [])
    , testCase "valid common checks reach a failing extension" $
        verdictIn ["app"] ["app"] (projectActionExtension (exitWith (ExitFailure 9)))
            >>= (@?= CheckFailedExtension exitedNine)
    , testCase "a failing extension is not run once the common check failed" $ do
        ran <- newIORef False
        verdict <- verdictIn ["app"] [] (projectActionExtension (writeIORef ran True >> exitWith (ExitFailure 9)))
        verdict @?= CheckFailedCommon (missingApp :| [])
        readIORef ran >>= (@?= False)
    ]

-- A separately compiled consumer --------------------------------------------------

{- | The consumer takes the release, the project root, the extension's status
and the required source roots. It builds a real 'ProjectSpec', finalizes it,
runs the checks, and then tries to exit successfully. It exits 4 if
finalization refuses the selection.
-}
consumerSource :: String
consumerSource =
    unlines
        [ "module Main (main) where"
        , ""
        , "import qualified Data.Text as Text"
        , "import HostBootstrap.CLI (CheckExtension, CommonQualitySelection (..), ProjectSpecBuilder, addForwardChildPlan, addSteps, finalizeProjectSpec, projectActionExtension, projectSpec, runProjectChecks)"
        , "import HostBootstrap.Config.Class (failConfigAssembly)"
        , "import HostBootstrap.Dhall.Gen (CodecWitness, autoCodecWitness, requireCodecWitness)"
        , "import HostBootstrap.Harness (AssertionVerdict (AssertionPass), Case (Case), CaseLifecycle (AssertOnce), TestSuite (TestSuite), mkCaseId)"
        , "import System.Environment (getArgs)"
        , "import System.Exit (ExitCode (ExitFailure), exitSuccess, exitWith)"
        , "import System.IO (hPutStrLn, stderr)"
        , ""
        , "newtype MiniConfig scope = MiniConfig ()"
        , ""
        , "main :: IO ()"
        , "main = do"
        , "    arguments <- getArgs"
        , "    case arguments of"
        , "        release : projectRoot : status : roots -> run release projectRoot status roots"
        , "        _ -> exitWith (ExitFailure 5)"
        , ""
        , "run :: String -> FilePath -> String -> [FilePath] -> IO ()"
        , "run release projectRoot status roots ="
        , "    case finalizeProjectSpec (builder (CommonQualitySelection release roots) (projectActionExtension (extension status))) of"
        , "        Left refusal -> hPutStrLn stderr (show refusal) >> exitWith (ExitFailure 4)"
        , "        Right spec -> runProjectChecks spec projectRoot >> exitSuccess"
        , ""
        , "extension :: String -> IO ()"
        , "extension status = case reads status of"
        , "    [(0, \"\")] -> pure ()"
        , "    [(failing, \"\")] -> exitWith (ExitFailure failing)"
        , "    _ -> exitWith (ExitFailure 5)"
        , ""
        , "builder :: CommonQualitySelection -> CheckExtension -> ProjectSpecBuilder MiniConfig Bool"
        , "builder selection added ="
        , "    addForwardChildPlan (\\_ _ _ _ -> Left \"the consumer has no forward child\") $"
        , "        addSteps (\\_ _ -> []) $"
        , "            projectSpec suite selection added [] codec (const False) (\\_ -> failConfigAssembly \"the consumer does not assemble\")"
        , ""
        , "codec :: CodecWitness Bool"
        , "codec = requireCodecWitness \"consumer\" autoCodecWitness"
        , ""
        , "suite :: TestSuite"
        , "suite = TestSuite (pure (Right ())) (\\_ _ -> pure ()) [Case caseNamed AssertOnce] (\\_ _ -> pure AssertionPass) (pure ())"
        , "  where"
        , "    caseNamed = either (error . show) id (mkCaseId (Text.pack \"ok\"))"
        ]

runConsumer :: IO FilePath -> String -> [FilePath] -> String -> [FilePath] -> IO (ExitCode, String, String)
runConsumer getExecutable release present status roots =
    withProjectRoot present $ \root -> do
        executable <- getExecutable
        readProcessWithExitCode executable (release : root : status : roots) ""

consumerCases :: IO FilePath -> [TestTree]
consumerCases getExecutable =
    [ testCase "a broken common input and a no-op extension cannot exit successfully" $ do
        let verdict = CheckFailedCommon (missingApp :| [])
        (code, out, err) <- runConsumer getExecutable currentCommonQualityRelease [] "0" ["app"]
        assertBool "the consumer exited successfully past a failing common check" (code /= ExitSuccess)
        code @?= checkVerdictExitCode verdict
        err @?= unlines (renderCheckVerdict verdict)
        out @?= ""
    , testCase "a valid common input still fails on a failing extension" $ do
        let verdict = CheckFailedExtension exitedNine
        (code, out, err) <- runConsumer getExecutable currentCommonQualityRelease ["app"] "9" ["app"]
        code @?= checkVerdictExitCode verdict
        err @?= unlines (renderCheckVerdict verdict)
        out @?= ""
    , testCase "a valid common input and a passing extension exit successfully" $ do
        outcome <- runConsumer getExecutable currentCommonQualityRelease ["app"] "0" ["app"]
        outcome @?= (ExitSuccess, "", "")
    , testCase "an unknown policy release is refused at finalization before any check runs" $ do
        (code, out, err) <- runConsumer getExecutable "0.0.0.0" ["app"] "0" ["app"]
        code @?= ExitFailure 4
        err @?= show (InvalidCommonQuality (UnknownPolicyRelease "0.0.0.0")) <> "\n"
        out @?= ""
    , testCase "a required source root outside the project is refused at finalization" $ do
        (code, out, err) <- runConsumer getExecutable currentCommonQualityRelease [] "0" ["../app"]
        code @?= ExitFailure 4
        err @?= show (InvalidCommonQuality (UnsafeRequiredSourceRoot "../app")) <> "\n"
        out @?= ""
    ]
