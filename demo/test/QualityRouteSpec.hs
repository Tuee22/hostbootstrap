{- | The demo's quality route, held by real calls into the shared quality package.

The route is a pure plan ('demoQualityPlan'), a Cabal declaration of every input
the image build reads, and three rosters. The cases here run the quality
package's own audit and component readers over temporary checkouts instead of
restating its rules, so a component that is missing, a generated file among the
authored sources, and an undeclared input each fail a case by name. The route's
tools are not started from the suite: the structural check is a separate
executable built with a parser the suite does not link, and the full route runs
from the project binary.
-}
module QualityRouteSpec (tests) where

import Control.Monad (forM_)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Char8 as ByteStringChar
import Data.Either (isRight)
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.List (intercalate, isPrefixOf, nub, sort)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import HostBootstrap.Effect (CapturedRun (CapturedRun), RunFailure (RunFailure))
import HostBootstrap.HostTool (HostTool (Cabal, Fourmolu, Hlint))
import HostBootstrap.Quality.Artifacts (Artifact (AuthoredText, ProducedOutput, Refused), Checkout (Checkout), Producer (Producer), SourceManifest, auditArtifacts, sourceManifest, verifyCopiedInputs)
import HostBootstrap.Quality.Components (Component (componentInputs), Input (Authored), componentDifference, nativeProfile, readComponents)
import HostBootstrapDemo.Commands (ignoredBuildEntry)
import HostBootstrapDemo.Quality
import HostBootstrapDemo.Web.Bridge (writeBridge)
import NestedLayout (changeOnce, writeText)
import RootSelection (ConsumerRoot, OuterCheckout, consumerPath, outerPath, requireConsumerRoot, requireOuterCheckout)
import SourceGuard (countHaskellIdentifier, countHaskellTokenSequence, readUtf8)
import System.Directory (copyFile, createDirectoryIfMissing, doesDirectoryExist, listDirectory)
import System.Exit (ExitCode (ExitFailure, ExitSuccess))
import System.FilePath (joinPath, splitDirectories, takeDirectory, takeExtension, (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (Assertion, assertBool, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
    testGroup
        "QualityRouteSpec"
        [ planRunsInOrder
        , stepsAreExactVectors
        , auditModeFollowsGit
        , bridgeHeaderIsTheWriters
        , missingComponentIsDetected
        , generatedFilesAreAudited
        , bridgeLeavesAuthoredBytes
        , inputsAreDeclared
        , rosterNamesInputs
        , checkBodyLivesInQuality
        , checkStopsAtTheFirstFailure
        , stagingSitesStageManifest
        ]

-- | The five legs, in order, and the one leg the audit mode changes.
planRunsInOrder :: TestTree
planRunsInOrder =
    testCase "the quality plan runs audit, formatter, linter, readability and build in that order" $ do
        outer <- checkoutRoot
        let audited = demoQualityPlan outer Audit
            verified = demoQualityPlan outer Verify
        map stepLabel audited @?= ["source inventory", "fourmolu", "hlint", "readability", "cabal -Werror"]
        map stepTool audited @?= [Cabal, Fourmolu, Hlint, Cabal, Cabal]
        map stepLabel verified @?= ["source verify", "fourmolu", "hlint", "readability", "cabal -Werror"]
        drop 1 verified @?= drop 1 audited

-- | Both plans, compared as whole values against vectors written out in full.
stepsAreExactVectors :: TestTree
stepsAreExactVectors =
    testCase "every quality step is an exact argument vector in its directory with absolute roots" $ do
        outer <- checkoutRoot
        let audited = expectedPlan outer (expectedInventory outer)
            verified = expectedPlan outer (expectedVerify outer)
        demoQualityPlan outer Audit @?= audited
        demoQualityPlan outer Verify @?= verified

-- | The plan the demo is held to: the given first leg, then the four legs both modes share.
expectedPlan :: FilePath -> QualityStep -> [QualityStep]
expectedPlan outer source =
    [source, expectedFormatter demo, expectedLinter demo, expectedReadability outer, expectedBuild demo]
  where
    demo = outer </> "demo"

-- | A step that shows its output and reads no input.
shownStep :: String -> HostTool -> FilePath -> [String] -> QualityStep
shownStep label tool directory arguments = QualityStep label tool directory arguments Nothing ShowOutput

expectedFormatter :: FilePath -> QualityStep
expectedFormatter demo = shownStep "fourmolu" Fourmolu demo ["--mode", "check", "app", "src", "test"]

expectedLinter :: FilePath -> QualityStep
expectedLinter demo = shownStep "hlint" Hlint demo ["app", "src"]

expectedReadability :: FilePath -> QualityStep
expectedReadability outer = shownStep "readability" Cabal (outer </> "quality") (readabilityVector outer)

expectedBuild :: FilePath -> QualityStep
expectedBuild demo = shownStep "cabal -Werror" Cabal demo ["build", "-j1", "--enable-tests", "--enable-benchmarks", "all", "--ghc-options=-Werror"]

-- | The audit leg: the manifest is its standard output, so the plan withholds it.
expectedInventory :: FilePath -> QualityStep
expectedInventory outer =
    QualityStep "source inventory" Cabal (outer </> "quality") (inventoryVector outer) Nothing HideStdout

-- | The verify leg: the staged manifest is its standard input.
expectedVerify :: FilePath -> QualityStep
expectedVerify outer =
    QualityStep "source verify" Cabal (outer </> "quality") verifyVector (Just staged) ShowOutput
  where
    verifyVector = ["run", "-v0", "hostbootstrap-source-quality", "--", "verify", "--root", outer]
    staged = outer </> "demo" </> "source-manifest.json"

inventoryVector :: FilePath -> [String]
inventoryVector outer =
    [ "run"
    , "-v0"
    , "hostbootstrap-source-quality"
    , "--"
    , "inventory"
    , "--root"
    , outer
    , "--package"
    , "demo/hostbootstrap-demo.cabal"
    , "--components"
    , "demo/quality/scopes/demo-components.txt"
    , "--producer"
    , "demo/web/src/Generated=-- File auto generated by purescript-bridge! --"
    ]

readabilityVector :: FilePath -> [String]
readabilityVector outer =
    [ "run"
    , "-v0"
    , "-fsource-analysis"
    , "hostbootstrap-readability"
    , "--"
    , "--root"
    , outer
    , "--package"
    , "demo/hostbootstrap-demo.cabal"
    , "--sources"
    , "demo/quality/scopes/demo-readability.txt"
    , "--catalog"
    , "quality/policy/readability.json"
    ]

-- | The four rows of the audit mode, and the words of the refusal.
auditModeFollowsGit :: TestTree
auditModeFollowsGit =
    testCase "the audit mode follows Git metadata and the staged manifest and refuses when neither exists" $ do
        auditMode "outer" True True @?= Right Audit
        auditMode "outer" True False @?= Right Audit
        auditMode "outer" False True @?= Right Verify
        auditMode "outer" False False @?= Left refusal
        describeAuditRefusal refusal @?= "check-code: no Git metadata and no staged source manifest at outer"
  where
    refusal = NoGitNoManifest "outer"

-- | The header the audit looks for is the line the real bridge writer puts first in a module.
bridgeHeaderIsTheWriters :: TestTree
bridgeHeaderIsTheWriters =
    testCase "the bridge producer header is the first line the real bridge writer emits" $ do
        firstLine <- withSystemTempDirectory "quality-route-bridge" firstBridgeLine
        firstLine @?= [bridgeProducerHeader]
        bridgeProducerRoot @?= "demo/web/src/Generated"

-- | The first line of the module the real bridge writer produces for the API types, written into a directory.
firstBridgeLine :: FilePath -> IO [String]
firstBridgeLine directory = do
    writeBridge directory
    written <- readUtf8 (joinPath [directory, "HostBootstrapDemo", "Web", "Api.purs"])
    pure (take 1 (lines written))

-- | Write the real bridge output where the build writes it, below a checkout.
writeGeneratedBridge :: FilePath -> IO ()
writeGeneratedBridge checkout = writeBridge (joinPath [checkout, "demo", "web", "src", "Generated"])

-- | The roster, the real declarations, and two renamed components.
missingComponentIsDetected :: TestTree
missingComponentIsDetected =
    testCase "a missing component is detected against the real Cabal declarations and the roster" $ do
        outer <- requireOuterCheckout
        root <- requireConsumerRoot
        expected <- rosterLines root "demo-components.txt"
        (components, ancillary) <- readDemoPackage outer
        let differenceAfter = componentsAfter expected outer (requiredInputs components ancillary)
        componentDifference expected components @?= ([], [])
        differenceAfter suiteRenamed >>= (@?= (["test:hostbootstrap-demo-test"], ["test:hostbootstrap-demo-tests"]))
        differenceAfter executableRenamed >>= (@?= (["exe:hostbootstrap-demo"], ["exe:hostbootstrap-demo-bin"]))

suiteRenamed, executableRenamed, purescriptDropped :: (String, String)
suiteRenamed = ("test-suite hostbootstrap-demo-test", "test-suite hostbootstrap-demo-tests")
executableRenamed = ("executable hostbootstrap-demo\n", "executable hostbootstrap-demo-bin\n")
purescriptDropped = ("  web/src/*.purs\n", "")

-- | How the roster differs from the components of the real package description once one edit is made to it.
componentsAfter :: [String] -> OuterCheckout -> [FilePath] -> (String, String) -> IO ([String], [String])
componentsAfter expected outer inputs edit = componentDifference expected . fst <$> editedPackage outer inputs edit

-- | The producer the route declares for the bridge's output.
bridgeProducer :: Producer
bridgeProducer = Producer bridgeProducerRoot (ByteStringChar.pack bridgeProducerHeader)

apiSourcePath, generatedApiPath, handWrittenPath, mainPurescriptPath :: FilePath
apiSourcePath = "demo/src/HostBootstrapDemo/Web/Api.hs"
generatedApiPath = "demo/web/src/Generated/HostBootstrapDemo/Web/Api.purs"
handWrittenPath = "demo/web/src/Hand.purs"
mainPurescriptPath = "demo/web/src/Main.purs"

-- | The audit of one temporary checkout, given which paths its index tracks, which are new, and which the ignore rules match.
auditOf :: FilePath -> [FilePath] -> [FilePath] -> [FilePath] -> IO (Map.Map FilePath Artifact)
auditOf temporary tracked new ignored =
    auditArtifacts temporary [bridgeProducer] (Checkout (Set.fromList tracked) (Set.fromList new) (Set.fromList ignored))

-- | Whether the manifest over one path is refused, and the refusal names that path.
manifestRefusesPath :: Map.Map FilePath Artifact -> FilePath -> Bool
manifestRefusesPath audit path = either (any ((path ++ ": ") `isPrefixOf`)) (const False) (sourceManifest audit [path])

-- | Each way a generated file can reach the sources, and the one way it may.
generatedFilesAreAudited :: TestTree
generatedFilesAreAudited =
    testCase "generated files are refused or recognised by the real artifact audit" $ do
        outer <- requireOuterCheckout
        withSystemTempDirectory "quality-route-artifacts" $ \temporary -> do
            stageGeneratedFixture outer temporary
            forM_ generatedAudits ($ temporary)

-- | The four audits of the generated-output fixture.
generatedAudits :: [FilePath -> Assertion]
generatedAudits = [ignoredTrackedIsRefused, trackedGeneratedIsRefused, handWrittenHeaderIsRefused, producedOutputIsRecognised]

-- | What the audits read: the real bridge output, a hand-written file that carries the header, a plain web source, and the real API source.
stageGeneratedFixture :: OuterCheckout -> FilePath -> IO ()
stageGeneratedFixture outer temporary = do
    writeGeneratedBridge temporary
    copyInput outer temporary apiSourcePath
    writeText (temporary </> handWrittenPath) "-- File auto generated by purescript-bridge! --\nmodule Hand where\n"
    writeText (temporary </> mainPurescriptPath) "module Main where\n"

ignoredTrackedIsRefused :: FilePath -> Assertion
ignoredTrackedIsRefused temporary = do
    audit <- auditOf temporary [mainPurescriptPath] [] [mainPurescriptPath]
    Map.lookup mainPurescriptPath audit @?= Just (Refused "tracked path matches a generated-output ignore rule")
    assertBool "a tracked ignored path reached the manifest" (manifestRefusesPath audit mainPurescriptPath)

trackedGeneratedIsRefused :: FilePath -> Assertion
trackedGeneratedIsRefused temporary = do
    audit <- auditOf temporary [generatedApiPath] [] []
    Map.lookup generatedApiPath audit @?= Just (Refused "tracked generator-owned output")
    assertBool "a tracked generated file reached the manifest" (manifestRefusesPath audit generatedApiPath)

handWrittenHeaderIsRefused :: FilePath -> Assertion
handWrittenHeaderIsRefused temporary = do
    audit <- auditOf temporary [] [handWrittenPath] []
    Map.lookup handWrittenPath audit @?= Just (Refused "generated text outside its producer's output root")
    assertBool "generated text outside the producer root reached the manifest" (manifestRefusesPath audit handWrittenPath)

producedOutputIsRecognised :: FilePath -> Assertion
producedOutputIsRecognised temporary = do
    audit <- auditOf temporary [apiSourcePath] [generatedApiPath] []
    Map.lookup generatedApiPath audit @?= Just ProducedOutput
    assertBool "the real authored source was not audited as authored text" (isAuthored (Map.lookup apiSourcePath audit))
    assertBool "recognised output blocked the manifest" (isRight (sourceManifest audit [apiSourcePath]))
  where
    isAuthored (Just (AuthoredText _)) = True
    isAuthored _ = False

-- | A checkout that holds the real inputs: the bridge is written, and the manifest of the authored bytes does not move.
bridgeLeavesAuthoredBytes :: TestTree
bridgeLeavesAuthoredBytes =
    testCase "generating the bridge leaves the audited authored inputs unchanged" $ do
        outer <- requireOuterCheckout
        (components, ancillary) <- readDemoPackage outer
        let required = requiredInputs components ancillary
        withSystemTempDirectory "quality-route-copy" (bridgeLeavesBytesIn outer required)

-- | Copy the inputs, audit them, write the bridge, audit again, and hold the copies to the second audit.
bridgeLeavesBytesIn :: OuterCheckout -> [FilePath] -> FilePath -> Assertion
bridgeLeavesBytesIn outer required temporary = do
    forM_ required (copyInput outer temporary)
    before <- manifestOver temporary required
    writeGeneratedBridge temporary
    after <- manifestOver temporary required
    after @?= before
    manifest <- either (assertFailure . unlines) pure after
    copiesVerify temporary manifest
    changedByteIsRefused temporary manifest

-- | The copies agree with the manifest that was audited from them.
copiesVerify :: FilePath -> SourceManifest -> Assertion
copiesVerify temporary manifest = do
    verified <- verifyCopiedInputs temporary manifest
    assertBool "the copied inputs were not verified" (isRight verified)

-- | One appended byte in one copied input is refused, naming the input.
changedByteIsRefused :: FilePath -> SourceManifest -> Assertion
changedByteIsRefused temporary manifest = do
    ByteString.appendFile (temporary </> apiSourcePath) (ByteString.singleton 33)
    changed <- verifyCopiedInputs temporary manifest
    changed @?= Left (apiSourcePath ++ ": copied bytes disagree with the audited source manifest")

-- | The manifest of the required inputs of a checkout, auditing every other file it holds as new.
manifestOver :: FilePath -> [FilePath] -> IO (Either [String] SourceManifest)
manifestOver temporary required = do
    present <- map checkoutPath <$> walkFiles (const False) temporary
    audit <- auditOf temporary required (filter (`notElem` required) present) []
    pure (sourceManifest audit required)

-- | What the source inventory requires: the package description, the roster, the ancillary files and every authored input.
requiredInputs :: [Component] -> [FilePath] -> [FilePath]
requiredInputs components ancillary = Set.toAscList (Set.fromList named)
  where
    named = concat [[demoPackage, "demo/quality/scopes/demo-components.txt"], ancillary, authoredInputs components]

-- | The directories whose files the image build reads besides the Haskell sources.
inputDirectories :: [[FilePath]]
inputDirectories = [["web"], ["playwright"], ["chart"], ["docker"], ["test"], ["quality", "scopes"]]

{- | Every file of those directories is declared, a declaration left out is
reported by name, and no declared input is one the image build's context copy
skips (the image's own verification would then miss it).
-}
inputsAreDeclared :: TestTree
inputsAreDeclared =
    testCase "every non-Haskell input of the web, browser, chart, docker, test and roster directories is a declared Cabal input" $ do
        outer <- requireOuterCheckout
        root <- requireConsumerRoot
        (components, ancillary) <- readDemoPackage outer
        present <- presentInputs root
        undeclaredAmong present components ancillary @?= []
        stagingSkips (declaredInputs components ancillary) @?= []
        let inputs = requiredInputs components ancillary
        (withoutPurescript, ancillaryWithout) <- editedPackage outer inputs purescriptDropped
        undeclaredAmong present withoutPurescript ancillaryWithout @?= ["demo/web/src/Main.purs"]

-- | Every input the package description declares: the ancillary files and the authored sources of its components.
declaredInputs :: [Component] -> [FilePath] -> [FilePath]
declaredInputs components ancillary = ancillary ++ authoredInputs components

-- | The declared inputs that sit under a name the image build's context copy leaves out.
stagingSkips :: [FilePath] -> [FilePath]
stagingSkips = filter (any ignoredBuildEntry . splitDirectories)

-- | Every file of the input directories, as checkout-relative paths.
presentInputs :: ConsumerRoot -> IO [FilePath]
presentInputs root = concat <$> traverse (inputFiles root) inputDirectories

-- | The files among the given ones that no component and no ancillary declaration names.
undeclaredAmong :: [FilePath] -> [Component] -> [FilePath] -> [FilePath]
undeclaredAmong present components ancillary = filter (`Set.notMember` declared) present
  where
    declared = Set.fromList (declaredInputs components ancillary)

-- | The files below one directory of the consumer, as checkout-relative paths, without what the image build ignores.
inputFiles :: ConsumerRoot -> [FilePath] -> IO [FilePath]
inputFiles root segments = do
    files <- walkFiles skippedInput (consumerPath root segments)
    pure (map inCheckout files)
  where
    inCheckout file = checkoutPath ("demo" : segments ++ file)

-- | Entries the image build never copies, and the bridge's own output directory.
skippedInput :: String -> Bool
skippedInput name = ignoredBuildEntry name || name == "Generated"

-- | The one roster names every Haskell input of the components, each as a whole file and once.
rosterNamesInputs :: TestTree
rosterNamesInputs =
    testCase "the readability roster names the Haskell inputs of the components" $ do
        outer <- requireOuterCheckout
        root <- requireConsumerRoot
        (components, _) <- readDemoPackage outer
        owned <- rosterLines root "demo-readability.txt"
        assertDistinct "the readability roster" owned
        assertBool "a roster line names a binding rather than a whole file" (all (notElem '\t') owned)
        Set.fromList owned @?= haskellInputs components

-- | The lines of one roster of the demo's quality directory.
rosterLines :: ConsumerRoot -> FilePath -> IO [String]
rosterLines root name = lines <$> readUtf8 (consumerPath root ["quality", "scopes", name])

-- | The Haskell sources the components declare, which the structural check reads.
haskellInputs :: [Component] -> Set.Set FilePath
haskellInputs components = Set.fromList (filter ((== ".hs") . takeExtension) (authoredInputs components))

assertDistinct :: String -> [String] -> Assertion
assertDistinct roster entries = assertBool (roster ++ " repeats an entry") (nub entries == entries)

-- | The names the check body had in the commands module are gone from it, and the quality module holds the body.
checkBodyLivesInQuality :: TestTree
checkBodyLivesInQuality =
    testCase "the check-code body lives in Quality and resolves its tools through the enumerated set" $ do
        root <- requireConsumerRoot
        commands <- readUtf8 (consumerPath root ["src", "HostBootstrapDemo", "Commands.hs"])
        quality <- readUtf8 (consumerPath root ["src", "HostBootstrapDemo", "Quality.hs"])
        forM_ ["demoCheckCode", "runCheck", "admitCheckTool"] (assertNeverNamed commands)
        countHaskellTokenSequence ["resolveCheckTool", "::"] commands @?= 0
        countHaskellTokenSequence ["demoCheckCode", "::"] quality @?= 1
        assertNeverNamed quality "findExecutable"

-- | A source never names the identifier, comments aside.
assertNeverNamed :: String -> String -> Assertion
assertNeverNamed source name = countHaskellIdentifier name source @?= 0

-- | The legs the check runs, each beside the executable its tool resolved to.
resolvedLegs :: FilePath -> [(QualityStep, FilePath)]
resolvedLegs outer = [(step, "/resolved/" ++ stepLabel step) | step <- demoQualityPlan outer Audit]

-- | A leg that ran, printed nothing and exited with the code.
exited :: ExitCode -> Either RunFailure CapturedRun
exited code = Right (CapturedRun code "" "")

-- | Every leg succeeds except the one with the label, which is answered as given.
exceptFor :: String -> Either RunFailure CapturedRun -> QualityStep -> Either RunFailure CapturedRun
exceptFor label answer step
    | stepLabel step == label = answer
    | otherwise = exited ExitSuccess

-- | The leg with the label exits with code 1, and every other leg succeeds.
exitsOne :: String -> QualityStep -> Either RunFailure CapturedRun
exitsOne label = exceptFor label (exited (ExitFailure 1))

-- | The leg with the label cannot start, and every other leg succeeds.
cannotStart :: String -> QualityStep -> Either RunFailure CapturedRun
cannotStart label = exceptFor label (Left (RunFailure ("/resolved/" ++ label) "no such file"))

-- | Run the legs with each answered from the script, and list the labels of the legs that were run, in order.
runScripted :: (QualityStep -> Either RunFailure CapturedRun) -> [(QualityStep, FilePath)] -> IO (Either String (), [String])
runScripted answer legs = do
    asked <- newIORef []
    outcome <- runLegs (\_ step -> modifyIORef' asked (stepLabel step :) >> pure (answer step)) legs
    (,) outcome . reverse <$> readIORef asked

-- | A leg that exits unsuccessfully or cannot start ends the check with its name, and no later leg is run.
checkStopsAtTheFirstFailure :: TestTree
checkStopsAtTheFirstFailure =
    testCase "the check stops at the first leg that exits unsuccessfully or cannot start and names it" $ do
        outer <- checkoutRoot
        let legs = resolvedLegs outer
            labels = map (stepLabel . fst) legs
        runScripted (const (exited ExitSuccess)) legs >>= (@?= (Right (), labels))
        runScripted (exitsOne "hlint") legs >>= (@?= (Left "hlint failed (exit 1): /resolved/hlint app src", take 3 labels))
        runScripted (cannotStart "fourmolu") legs >>= (@?= (Left "fourmolu: could not exec /resolved/fourmolu: no such file", take 2 labels))

-- | Both staging sites stage the one context that copies the quality tree and then writes the manifest, and nothing is signed or archived before it.
stagingSitesStageManifest :: TestTree
stagingSitesStageManifest =
    testCase "both image staging sites stage the quality tree and the source manifest" $ do
        root <- requireConsumerRoot
        commands <- readUtf8 (consumerPath root ["src", "HostBootstrapDemo", "Commands.hs"])
        countHaskellTokenSequence qualityCopy commands @?= 1
        countHaskellTokenSequence styleThenManifest commands @?= 1
        countHaskellTokenSequence contextThenArchive commands @?= 1
        countHaskellTokenSequence contextThenSigning commands @?= 1
  where
    qualityCopy = ["copyBuildTree", "(", "repoRoot", "</>", "\"quality\"", ")", "(", "staged", "</>", "\"quality\"", ")"]
    styleThenManifest = ["copyStyleContract", "repoRoot", "staged", "stageSourceManifest", "repoRoot", "staged"]
    contextThenArchive = ["stageBuildContext", "repoRoot", "staged", "archiveResult", "<-"]
    contextThenSigning = ["stageBuildContext", "repoRoot", "staged", "executable", "<-", "getExecutablePath"]

-- | The root of the checkout that holds the demo, the foundation and the quality package.
checkoutRoot :: IO FilePath
checkoutRoot = (`outerPath` []) <$> requireOuterCheckout

-- | The demo's package description, relative to the checkout.
demoPackage :: FilePath
demoPackage = "demo/hostbootstrap-demo.cabal"

-- | The components and ancillary files the real package description declares.
readDemoPackage :: OuterCheckout -> IO ([Component], [FilePath])
readDemoPackage outer = readComponents (outerPath outer []) demoPackage nativeProfile >>= either assertFailure pure

{- | The declarations of the real package description after one edit, read from a
temporary checkout that holds copies of the real input files.
-}
editedPackage :: OuterCheckout -> [FilePath] -> (String, String) -> IO ([Component], [FilePath])
editedPackage outer inputs edit = withSystemTempDirectory "quality-route-package" (readEdited outer inputs edit)

-- | Copy the inputs below a checkout, make the edit to its package description, and read the declarations.
readEdited :: OuterCheckout -> [FilePath] -> (String, String) -> FilePath -> IO ([Component], [FilePath])
readEdited outer inputs (needle, replacement) temporary = do
    forM_ inputs (copyInput outer temporary)
    changeOnce (temporary </> demoPackage) needle replacement
    readComponents temporary demoPackage nativeProfile >>= either assertFailure pure

-- | The checkout-relative paths of every authored input of the components, once each.
authoredInputs :: [Component] -> [FilePath]
authoredInputs components = nub (sort [path | component <- components, Authored path <- componentInputs component])

-- | Copy one checkout-relative file from the real checkout into a temporary one.
copyInput :: OuterCheckout -> FilePath -> FilePath -> IO ()
copyInput outer temporary path = do
    createDirectoryIfMissing True (takeDirectory (temporary </> path))
    copyFile (outerPath outer [path]) (temporary </> path)

-- | A checkout-relative path, written with forward slashes whatever the host's separator is.
checkoutPath :: [String] -> FilePath
checkoutPath = intercalate "/"

-- | Every file below a directory as path segments, without the entries the predicate skips.
walkFiles :: (String -> Bool) -> FilePath -> IO [[String]]
walkFiles skipped directory = do
    entries <- listDirectory directory
    let kept = sort (filter (not . skipped) entries)
    nested <- traverse (walkEntry skipped directory) kept
    pure (concat nested)

-- | One directory entry: the file's own segment, or the segments of every file below a directory.
walkEntry :: (String -> Bool) -> FilePath -> String -> IO [[String]]
walkEntry skipped directory name = do
    isDirectory <- doesDirectoryExist (directory </> name)
    if isDirectory
        then map (name :) <$> walkFiles skipped (directory </> name)
        else pure [[name]]
