{-# LANGUAGE OverloadedStrings #-}

{- | The supervised mutation executor, on values and on real children.

A pure decision (the line edit, the classification, the closed environment, the summary reader) is
checked on values. Every claim of a build, a kill, a workspace, a store write or a process is made
against the real tool or process: the compiled fixtures are the files under
@quality/mutation-controls@, a standalone project whose test executable carries the designated case
and an oracle project that builds the staged production classifier, and the children of the step
cases are this suite's own executable.
-}
module MutationExecutionSpec (
    tests,
    checkoutRoot,
    runShipped,
    loadMutation,
    assertNoWorkspaceIn,
) where

import Control.Concurrent (forkFinally, killThread, threadDelay)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Exception (bracket)
import Control.Monad (forM_)
import Data.Aeson (decode, encode)
import qualified Data.ByteString as ByteString
import Data.Char (isHexDigit, toLower)
import Data.List (isPrefixOf, nub)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Expect (expectRight)
import HostBootstrap.Digest (measurePathSetDigest)
import HostBootstrap.DocValidator (findRepoRoot)
import HostBootstrap.Harness.Mutation
import HostBootstrap.Harness.Mutation.Run
import HostBootstrap.Harness.Supervised
import HostBootstrap.HostTool (HostTool (Cabal), discover, mkAbsExe)
import HostBootstrap.Protected (ProtectedStore, openProtectedStore)
import PlatformPath (hostFixturePath)
import System.Directory (createDirectory, createDirectoryIfMissing, doesDirectoryExist, doesPathExist, getCurrentDirectory, listDirectory, removeFile, renameDirectory)
import System.Environment (getEnvironment, getExecutablePath, lookupEnv, setEnv, unsetEnv)
import System.FilePath (takeDirectory, takeFileName, (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
    testGroup
        "MutationExecutionSpec"
        [ testGroup "classification" classificationCases
        , testGroup "line edit" editCases
        , testGroup "supervised steps" stepCases
        , testGroup "owned workspace" workspaceCases
        , testGroup "staging" stagingCases
        , testGroup "compiled fixtures" fixtureCases
        , testGroup "standing mutants" standingCases
        ]

-- Values ----------------------------------------------------------------------------------------

sampleEdit :: MutationSpec
sampleEdit =
    MutationSpec
        { mutationId = "sample"
        , mutationOwner = "the sample"
        , mutationSource = "Subject.hs"
        , mutationOriginal = "two"
        , mutationReplacement = "TWO"
        , mutationTarget = "test:suite"
        , mutationCase = "hostbootstrap-core.Suite.case"
        , mutationRefusal = "expected: 42"
        , mutationObserved = "but got: 40"
        }

-- | A rebuilt executable, a held checkout and one failing case whose output carries both fragments.
killing :: Observed
killing =
    Observed
        { observedArtifact = Artifact "baseline" "variant" "variant"
        , observedCheckoutHeld = True
        , observedEnd = Exited 1
        , observedOutput = render True (SomeFailed 1 1)
        }

classify :: Exercise -> CleanupObservation -> MutationOutcome
classify = classifyMutation [] sampleEdit

-- | A tasty transcript: the failure detail when the fragments are present, then the summary line.
render :: Bool -> Summary -> Text
render fragments summary = detail <> line summary <> "\n"
  where
    detail = if fragments then "expected: 42\n but got: 40\n\n" else "an unrelated failure\n\n"
    line (AllPassed count) = "All " <> number count <> " tests passed (0.01s)"
    line (SomeFailed failed count) = number failed <> " out of " <> number count <> " tests failed (0.01s)"
    line NoSummary = "the run ended without a summary"
    number = Text.pack . show

ends :: [StepEnd]
ends = [Exited 0, Exited 1, Exited 2, Exited (-9), WallOverrun, OutputOverrun, LaunchFailed "no launch"]

summaries :: [Summary]
summaries = [AllPassed 0, AllPassed 1, AllPassed 2, SomeFailed 0 1, SomeFailed 1 1, SomeFailed 1 2, SomeFailed 2 2, NoSummary]

phases :: [Phase]
phases = [BuildBaseline, LocateBaseline, RunBaseline, BuildVariant, RunVariant]

classificationCases :: [TestTree]
classificationCases =
    [ testCase "a kill needs a rebuilt artifact that is unchanged through the run" $ do
        classify (VariantRan killing) Released @?= Killed
        forM_ drifts $ \(label, observed, expected) ->
            assertEqual label expected (classify (VariantRan observed) Released)
    , testCase "every inconclusive observation gives no kill credit" $ do
        forM_ [(end, summary, fragments) | end <- ends, summary <- summaries, fragments <- [True, False]] $ \(end, summary, fragments) -> do
            let outcome = classify (VariantRan killing{observedEnd = end, observedOutput = render fragments summary}) Released
                label = show (end, summary, fragments)
            assertEqual ("killed: " <> label) (end == Exited 1 && summary == SomeFailed 1 1 && fragments) (outcome == Killed)
            assertEqual ("survived: " <> label) (end == Exited 0 && summary == AllPassed 1) (outcome == Survived)
        forM_ [(phase, end, summary) | phase <- phases, end <- ends, summary <- summaries] $ \(phase, end, summary) ->
            classify (BaselineStopped phase end summary) Released @?= InfrastructureError (BaselineUnhealthy phase)
        forM_ ends $ \end ->
            assertBool (show end) (classify (VariantStopped end) Released `notElem` [Killed, Survived, ReviewedEquivalent])
    , testCase "a step that stops is told apart by how it stopped" $ do
        forM_ buildStops $ \(end, expected) -> classify (VariantStopped end) Released @?= expected
        forM_ runStops $ \(end, expected) -> classify (VariantRan killing{observedEnd = end}) Released @?= expected
    , testCase "a kill needs each declared fragment, and a blank fragment proves nothing" $ do
        let failing text = VariantRan killing{observedOutput = text <> "\n1 out of 1 tests failed (0.01s)\n"}
            both = failing "expected: 42\n but got: 40"
        classify both Released @?= Killed
        forM_ ["expected: 42", "but got: 40", "nothing relevant", ""] $ \partial ->
            classify (failing partial) Released @?= WrongAssertion
        classifyMutation [] sampleEdit{mutationRefusal = ""} both Released @?= WrongAssertion
        classifyMutation [] sampleEdit{mutationObserved = ""} both Released @?= WrongAssertion
    , testCase "a workspace that was not released dominates every result" $
        forM_ [ReleaseConflict "replaced", StillPresent, ReleaseFailed "no release"] $ \cleanup ->
            forM_ [VariantRan killing, VariantStopped (Exited 1), BaselineStopped RunBaseline (Exited 1) NoSummary] $ \exercise ->
                classify exercise cleanup @?= CleanupFailed cleanup
    , testCase "reviewed equivalence needs the same mutation and both lines" $ do
        let passing = VariantRan killing{observedEnd = Exited 0, observedOutput = render False (AllPassed 1)}
            review = Review "sample" "two" "TWO"
            outcome reviews = classifyMutation reviews sampleEdit
        outcome [] passing Released @?= Survived
        outcome [review] passing Released @?= ReviewedEquivalent
        forM_ [review{reviewMutation = "other"}, review{reviewOriginal = "one"}, review{reviewReplacement = "THREE"}] $ \unrelated ->
            outcome [unrelated] passing Released @?= Survived
        outcome [review] (VariantRan killing) Released @?= InfrastructureError ReviewContradicted
        outcome [review{reviewReplacement = "THREE"}] (VariantRan killing) Released @?= Killed
    , testCase "the last line of a run decides its summary" $
        forM_ summaryReadings $
            \(output, expected) -> readSummary output @?= expected
    , testCase "the persisted vocabulary round-trips and keeps its stored shape" $ do
        forM_ ends $ \end -> decode (encode end) @?= Just end
        forM_ [Released, ReleaseConflict "replaced", StillPresent, ReleaseFailed "no release"] $ \cleanup ->
            decode (encode cleanup) @?= Just cleanup
        forM_ summaries $ \summary -> decode (encode summary) @?= Just summary
        decode "{\"tag\":\"Exited\",\"contents\":3}" @?= Just (Exited 3)
        decode "{\"tag\":\"SomeFailed\",\"contents\":[1,2]}" @?= Just (SomeFailed 1 2)
        decode "{\"tag\":\"StillPresent\"}" @?= Just StillPresent
        (decode "{\"tag\":\"Vanished\"}" :: Maybe StepEnd) @?= Nothing
    ]
  where
    drifts =
        [ ("a checkout that changed", killing{observedCheckoutHeld = False}, InfrastructureError CheckoutChanged)
        , ("an executable the rebuild did not change", killing{observedArtifact = Artifact "same" "same" "same"}, InfrastructureError VariantNotRebuilt)
        , ("an executable that changed during the run", killing{observedArtifact = Artifact "baseline" "variant" "other"}, InfrastructureError ArtifactDrifted)
        , ("an executable that was unreadable after the run", killing{observedArtifact = Artifact "baseline" "variant" ""}, InfrastructureError ArtifactDrifted)
        ]
    buildStops =
        [ (WallOverrun, TimedOut BuildVariant)
        , (Exited 1, CompileInvalid)
        , (Exited 2, CompileInvalid)
        , (Exited 0, InfrastructureError (StepFailed BuildVariant))
        , (OutputOverrun, InfrastructureError (StepFailed BuildVariant))
        , (LaunchFailed "no launch", InfrastructureError (StepFailed BuildVariant))
        ]
    runStops =
        [ (WallOverrun, TimedOut RunVariant)
        , (OutputOverrun, TimedOut RunVariant)
        , (LaunchFailed "no launch", InfrastructureError (StepFailed RunVariant))
        ]
    summaryReadings =
        [ ("All 1 tests passed (0.01s)\n", AllPassed 1)
        , ("All 12 tests passed\n", AllPassed 12)
        , ("All 1 tests passed (0.01s)\r\n", AllPassed 1)
        , ("1 out of 1 tests failed (0.00s)\n", SomeFailed 1 1)
        , ("a line\n  \n3 out of 7 tests failed (1.50s)\n\n", SomeFailed 3 7)
        , ("1 out of 1 tests failed (0.00s)\nlater line\n", NoSummary)
        , ("All x tests passed", NoSummary)
        , ("All -1 tests passed", NoSummary)
        , ("All +1 tests passed", NoSummary)
        , ("All 0x1 tests passed", NoSummary)
        , ("0x1 out of 1 tests failed", NoSummary)
        , ("All 999999999 tests passed", AllPassed 999999999)
        , ("All 1000000000 tests passed", NoSummary)
        , ("All 99999999999 tests passed", NoSummary)
        , ("Some of the 5 tests passed", NoSummary)
        , ("", NoSummary)
        ]

editCases :: [TestTree]
editCases =
    [ testCase "an absent, repeated, multi-line or unchanged preimage is refused" $ do
        applyLineEdit sampleEdit "one\ntwo\nthree\n" @?= Right "one\nTWO\nthree\n"
        applyLineEdit sampleEdit "one\nthree\n" @?= Left PreimageAbsent
        applyLineEdit sampleEdit "one\ntwo and more\n" @?= Left PreimageAbsent
        applyLineEdit sampleEdit "two\none\ntwo\n" @?= Left (PreimageRepeated 2)
        applyLineEdit sampleEdit{mutationReplacement = "TW\nO"} "two\n" @?= Left ReplacementMultiline
        applyLineEdit sampleEdit{mutationReplacement = "two"} "two\n" @?= Left ReplacementUnchanged
    , testCase "an edit keeps every other byte" $ do
        applyLineEdit sampleEdit "two" @?= Right "TWO"
        applyLineEdit sampleEdit "one\r\ntwo\n\n  two \n" @?= Right "one\r\nTWO\n\n  two \n"
    , testCase "a selector that cannot be quoted into a command line is refused" $
        forM_ ["", "a\"b", "a" <> Text.singleton (toEnum 92) <> "b", "a\nb", "a\tb"] $ \selector ->
            applyLineEdit sampleEdit{mutationCase = selector} "two\n" @?= Left SelectorUnsafe
    ]

-- Supervised steps ------------------------------------------------------------------------------

stepCases :: [TestTree]
stepCases =
    [ testCase "the allowed environment drops every unlisted name" $ do
        inherited <- getEnvironment
        let unlisted = [("GHC_ENVIRONMENT", "x"), ("SECRET_TOKEN", "y"), ("LD_LIBRARY_PATH", "z"), ("CABAL_CONFIG", "w"), ("XDGX_CACHE", "v")]
            listed = [("HOME", "h"), ("Xdg_Cache_Home", "c"), ("ghcup_install_base_prefix", "g")]
            kept = map fst (allowedEnvironment (inherited <> unlisted <> listed))
        forM_ unlisted $ \(name, _) -> assertBool ("kept " <> name) (name `notElem` kept)
        forM_ listed $ \(name, _) -> assertBool ("dropped " <> name) (name `elem` kept)
        forM_ (allowedEnvironment inherited) $ \(name, value) -> lookup name inherited @?= Just value
    , testCase "a step reports its exit status and its output, standard output first" $
        withProbe $ \probe directory environment -> do
            result <- runStep roomy directory environment probe ["--hostbootstrap-effect-probe", "exit", "3", "to-out;", "to-err"]
            result @?= StepResult (Exited 3) "to-out;to-err" "to-out;"
    , testCase "the summary of a step is read from its standard output, which a line on standard error cannot hide" $
        withProbe $ \probe directory environment -> do
            result <- runStep roomy directory environment probe ["--hostbootstrap-effect-probe", "exit", "0", "All 1 tests passed (0.00s)\n", "a diagnostic the program printed\n"]
            stepEnd result @?= Exited 0
            stepStandardOutput result @?= "All 1 tests passed (0.00s)\n"
            readSummary (stepStandardOutput result) @?= AllPassed 1
            readSummary (stepOutput result) @?= NoSummary
    , testCase "a step that floods its output ends as an output overrun" $
        withProbe $ \probe directory environment -> do
            result <- runStep roomy{stepOutputBytes = 1024} directory environment probe ["--hostbootstrap-effect-probe", "flood"]
            result @?= StepResult OutputOverrun "" ""
    , testCase "a step that never finishes ends as a wall overrun" $
        withProbe $ \probe directory environment -> do
            result <- runStep roomy{stepWallMicros = 1000000} directory environment probe ["--hostbootstrap-effect-probe", "portable-wait", directory </> "ready"]
            result @?= StepResult WallOverrun "" ""
    , testCase "a step that cannot be launched says so" $ do
        missing <- either assertFailure pure (mkAbsExe (hostFixturePath "mutation-execution/no-such-tool"))
        withProbe $ \_ directory environment -> do
            result <- runStep roomy directory environment missing []
            case result of
                StepResult (LaunchFailed _) "" "" -> pure ()
                other -> assertFailure ("expected a launch failure, got " <> show other)
    ]
  where
    roomy = StepBounds 60000000 1048576
    withProbe use = withSystemTempDirectory "hb-mutation-step" $ \directory -> do
        probe <- getExecutablePath >>= either assertFailure pure . mkAbsExe
        environment <- allowedEnvironment <$> getEnvironment
        use probe directory environment

-- Owned workspace -------------------------------------------------------------------------------

workspaceCases :: [TestTree]
workspaceCases =
    [ testCase "a workspace is removed with its content and the path is observed gone" $
        withStore $ \store parent -> do
            workspace <- freshHexId >>= openWorkspace store parent >>= expectRight
            let root = workspaceRoot workspace
            assertBool "the name is the owned prefix" ("ws-" `isPrefixOf` takeFileName root)
            doesDirectoryExist root >>= assertBool "the workspace exists"
            createDirectoryIfMissing True (root </> "dist" </> "deep")
            writeFile (root </> "dist" </> "deep" </> "object") "content"
            closeWorkspace store workspace >>= (@?= Released)
            doesPathExist root >>= assertBool "the path is gone" . not
    , testCase "an abandoned workspace is reclaimed from its record" $
        withStore $ \store parent -> do
            name <- freshHexId
            abandoned <- expectRight =<< openWorkspace store parent name
            writeFile (workspaceRoot abandoned </> "left-behind") "content"
            recoverWorkspace store parent name >>= (@?= Released)
            doesPathExist (workspaceRoot abandoned) >>= assertBool "the path is gone" . not
            recoverWorkspace store parent name >>= (@?= Released)
    , testCase "a directory that was found rather than created is kept and observed still present" $
        withStore $ \store parent -> do
            closing <- freshHexId
            abandoned <- freshHexId
            forM_ [closing, abandoned] $ \name -> do
                createDirectoryIfMissing True (parent </> ("ws-" <> Text.unpack name))
                writeFile (parent </> ("ws-" <> Text.unpack name) </> "operator-file") "content"
            found <- openWorkspace store parent closing >>= expectRight
            closeWorkspace store found >>= (@?= StillPresent)
            _ <- openWorkspace store parent abandoned >>= expectRight
            recoverWorkspace store parent abandoned >>= (@?= StillPresent)
            forM_ [closing, abandoned] $ \name ->
                doesPathExist (parent </> ("ws-" <> Text.unpack name) </> "operator-file") >>= assertBool "the found content is kept"
    , testCase "a name that cannot key a record is refused and never reads as released" $
        withStore $ \store parent -> do
            opened <- openWorkspace store parent "NOT A KEY"
            either (const (pure ())) (const (assertFailure "a workspace was opened under a name the store cannot key")) opened
            recovered <- recoverWorkspace store parent "NOT A KEY"
            case recovered of
                ReleaseFailed _ -> pure ()
                other -> assertFailure ("expected a release failure, got " <> show other)
            doesPathExist parent >>= assertBool "nothing was created" . not
    , testCase "fresh identifiers are 32 lowercase hexadecimal digits and differ" $ do
        identifiers <- sequence (replicate 8 freshHexId)
        forM_ identifiers $ \identifier -> do
            Text.length identifier @?= 32
            assertBool (Text.unpack identifier) (Text.all (\c -> isHexDigit c && c == toLower c) identifier)
        length (nub identifiers) @?= length identifiers
    ]

-- Staging ---------------------------------------------------------------------------------------

stagingCases :: [TestTree]
stagingCases =
    [ testCase "a candidate that cannot be staged is not run and holds no workspace" $
        withStore $ \store work -> withSystemTempDirectory "hb-mutation-staging" $ \root -> do
            ByteString.writeFile (root </> "a.txt") "one\ntwo\n"
            ByteString.writeFile (root </> "two.txt") "hi"
            ByteString.writeFile (root </> "three.txt") "hey"
            ByteString.writeFile (root </> "bad.txt") (ByteString.pack [255, 254, 10])
            unused <- either assertFailure pure (mkAbsExe (hostFixturePath "mutation-execution/unused-cabal"))
            let env = ExecutorEnv unused store work (StepBounds 1000000 1024) (StepBounds 1000000 1024) 2 10
                a = ("a.txt", "a.txt")
                refused label candidate edit expected = do
                    runMutation env [] candidate edit >>= assertEqual label (NotRun expected)
                    assertNoWorkspaceIn work
                spec = sampleEdit{mutationSource = "a.txt", mutationOriginal = "absent"}
            refused "a missing file" (Candidate root [a, ("missing.txt", "missing.txt")]) spec StageRefused
            refused "a source that is not staged" (Candidate root [("two.txt", "two.txt")]) spec StageRefused
            refused "one file over the limit" (Candidate root [a, ("two.txt", "two.txt"), ("bad.txt", "bad.txt")]) spec StageRefused
            refused "one byte over the limit" (Candidate root [a, ("three.txt", "three.txt")]) spec StageRefused
            refused "files and bytes at their limits" (Candidate root [a, ("two.txt", "two.txt")]) spec (EditRefused PreimageAbsent)
            refused "an edited file that is not UTF-8" (Candidate root [("bad.txt", "bad.txt")]) spec{mutationSource = "bad.txt"} (EditRefused SourceNotUtf8)
            refused "a selector that cannot be quoted" (Candidate root [a]) spec{mutationCase = ""} (EditRefused SelectorUnsafe)
    , testCase "a scratch location that cannot hold a workspace is refused before anything runs" $
        withStore $ \store _ -> withSystemTempDirectory "hb-mutation-staging" $ \root -> do
            ByteString.writeFile (root </> "a.txt") "one\ntwo\n"
            unused <- either assertFailure pure (mkAbsExe (hostFixturePath "mutation-execution/unused-cabal"))
            let env = ExecutorEnv unused store (root </> "a.txt" </> "work") (StepBounds 1000000 1024) (StepBounds 1000000 1024) 2 100
            runMutation env [] (Candidate root [("a.txt", "a.txt")]) sampleEdit{mutationSource = "a.txt"} >>= (@?= NotRun WorkspaceRefused)
            listDirectory root >>= (@?= ["a.txt"])
    , testCase "a candidate whose files cannot all be placed releases its workspace" $
        withStore $ \store work -> withSystemTempDirectory "hb-mutation-staging" $ \root -> do
            ByteString.writeFile (root </> "a.txt") "one\ntwo\n"
            ByteString.writeFile (root </> "b.txt") "hi"
            unused <- either assertFailure pure (mkAbsExe (hostFixturePath "mutation-execution/unused-cabal"))
            let env = ExecutorEnv unused store work (StepBounds 1000000 1024) (StepBounds 1000000 1024) 4 100
                beneathAFile = Candidate root [("a.txt", "a.txt"), ("b.txt", "a.txt" </> "b.txt")]
            runMutation env [] beneathAFile sampleEdit{mutationSource = "a.txt"} >>= (@?= NotRun StageRefused)
            assertNoWorkspaceIn work
    ]

-- Compiled fixtures -----------------------------------------------------------------------------

fixtureCases :: [TestTree]
fixtureCases =
    [ testCase "a compiled survivor is built from a healthy baseline and is not credited" $
        runShipped defaultRun fixtureCandidate id "survivor" >>= (@?= Survived)
    , testCase "a recorded review turns a compiled survivor into a reviewed equivalent" $
        withRig defaultRun $ \rig -> do
            spec <- loadMutation (rigRoot rig) "survivor"
            let review = Review (mutationId spec) (mutationOriginal spec) (mutationReplacement spec)
            outcome <- runMutation (rigEnv rig) [review] (fixtureCandidate (rigRoot rig)) spec
            outcome @?= ReviewedEquivalent
            assertNoWorkspaceIn (rigWork rig)
    , testCase "a compiled known kill is credited with a rebuilt artifact and the intended fragments" $
        runShipped defaultRun fixtureCandidate id "known-kill" >>= (@?= Killed)
    , testCase "an unbuildable variant is compile-invalid and never a kill" $
        runShipped defaultRun fixtureCandidate id "invalid-build" >>= (@?= CompileInvalid)
    , testCase "a variant failing another assertion is a wrong assertion" $
        runShipped defaultRun fixtureCandidate id "wrong-assertion" >>= (@?= WrongAssertion)
    , testCase "a variant that never finishes is a timeout" $
        runShipped shortRun fixtureCandidate id "timeout" >>= (@?= TimedOut RunVariant)
    , testCase "an unhealthy baseline never reaches the variant" $
        runShipped defaultRun fixtureCandidate id "unhealthy-baseline" >>= (@?= InfrastructureError (BaselineUnhealthy RunBaseline))
    , testCase "a selector that matches no case is not a healthy baseline" $
        runShipped defaultRun fixtureCandidate (\spec -> spec{mutationCase = "hostbootstrap-core.MutationFixture.no such case"}) "known-kill"
            >>= (@?= InfrastructureError (BaselineUnhealthy RunBaseline))
    , testCase "a baseline that does not build never reaches the variant" $
        withFixtureCheckout $ \copy -> withRig defaultRun $ \rig -> do
            spec <- loadMutation (rigRoot rig) "known-kill"
            appendFile (copy </> "quality/mutation-controls/fixture/src/Subject.hs") "\nbroken ::\n"
            runMutation (rigEnv rig) [] (fixtureCandidate copy) spec >>= (@?= InfrastructureError (BaselineUnhealthy BuildBaseline))
            assertNoWorkspaceIn (rigWork rig)
    , testCase "a checkout edited after staging is no evidence even when the variant is killed" $
        withFixtureCheckout $ \copy -> withRig defaultRun $ \rig -> do
            spec <- loadMutation (rigRoot rig) "known-kill"
            held <- openCandidate (rigEnv rig) (fixtureCandidate copy) spec >>= expectRight
            appendFile (copy </> "quality/mutation-controls/fixture/src/Subject.hs") "\n-- edited while the candidate was staged\n"
            exercise <- exerciseCandidate (rigEnv rig) held
            cleanup <- closeCandidate (rigEnv rig) held
            classifyMutation [] spec exercise cleanup @?= InfrastructureError CheckoutChanged
            assertNoWorkspaceIn (rigWork rig)
    , testCase "an edit that cannot be written is an infrastructure error and never a kill" $
        withFixtureCheckout $ \copy -> withRig defaultRun $ \rig -> do
            known <- loadMutation (rigRoot rig) "known-kill"
            ByteString.writeFile (copy </> "notes.txt") "alpha\n"
            let spec = known{mutationSource = "notes.txt", mutationOriginal = "alpha", mutationReplacement = "beta"}
                staged = fixtureCandidate copy
            held <- openCandidate (rigEnv rig) staged{candidateFiles = candidateFiles staged <> [("notes.txt", "notes.txt")]} spec >>= expectRight
            site <- (</> "notes.txt") <$> soleWorkspace (rigWork rig)
            removeFile site
            createDirectory site
            exercise <- exerciseCandidate (rigEnv rig) held
            cleanup <- closeCandidate (rigEnv rig) held
            cleanup @?= Released
            classifyMutation [] spec exercise cleanup @?= InfrastructureError (StepFailed BuildVariant)
            assertNoWorkspaceIn (rigWork rig)
    , testCase "a replaced workspace is a cleanup failure that dominates a kill" $
        withRig defaultRun $ \rig -> do
            spec <- loadMutation (rigRoot rig) "known-kill"
            let env = rigEnv rig
                candidate = fixtureCandidate (rigRoot rig)
            held <- openCandidate env candidate spec >>= expectRight
            exercise <- exerciseCandidate env held
            classifyMutation [] spec exercise Released @?= Killed
            workspace <- soleWorkspace (rigWork rig)
            renameDirectory workspace (rigWork rig </> "aside")
            createDirectory workspace
            cleanup <- closeCandidate env held
            case cleanup of
                ReleaseConflict _ -> pure ()
                other -> assertFailure ("expected a conflict, got " <> show other)
            classifyMutation [] spec exercise cleanup @?= CleanupFailed cleanup
            doesDirectoryExist workspace >>= assertBool "the replacement is left intact"
    , testCase "a child never sees a variable outside the closed environment" $
        withRig defaultRun $ \rig -> do
            spec <- loadMutation (rigRoot rig) "known-kill"
            outcome <- withVariable "HOSTBOOTSTRAP_MUTATION_CANARY" "leaked" (runMutation (rigEnv rig) [] (fixtureCandidate (rigRoot rig)) spec)
            outcome @?= Killed
            assertNoWorkspaceIn (rigWork rig)
    , testCase "a run that is interrupted while it builds still releases its workspace" $
        withRig defaultRun $ \rig -> do
            spec <- loadMutation (rigRoot rig) "known-kill"
            finished <- newEmptyMVar
            worker <- forkFinally (runMutation (rigEnv rig) [] (fixtureCandidate (rigRoot rig)) spec) (putMVar finished)
            awaitBuildStart (rigWork rig)
            killThread worker
            takeMVar finished >>= either (const (pure ())) (\outcome -> assertFailure ("the run was not interrupted: " <> show outcome))
            assertNoWorkspaceIn (rigWork rig)
    , testCase "every shipped mutation definition parses and its line occurs once" $ do
        root <- checkoutRoot
        forM_ shippedFixtureIds (checkDefinition root fixtureCandidate)
        forM_ shippedCoreIds (checkDefinition root oracleCandidate)
    ]
  where
    defaultRun = StepBounds 60000000 1048576
    shortRun = StepBounds 5000000 1048576
    checkDefinition root candidateAt name = do
        spec <- loadMutation root name
        mutationId spec @?= Text.pack name
        assertBool (name <> " names its owner") (not (Text.null (mutationOwner spec)))
        assertBool (name <> " names a full case path") ("hostbootstrap-core." `Text.isPrefixOf` mutationCase spec)
        assertBool (name <> " names a staged source") (Text.unpack (mutationSource spec) `elem` map fst (candidateFiles (candidateAt root)))
        bytes <- ByteString.readFile (root </> Text.unpack (mutationSource spec))
        source <- either (assertFailure . show) pure (TextEncoding.decodeUtf8' bytes)
        assertEqual name (Right ()) (() <$ applyLineEdit spec source)

standingCases :: [TestTree]
standingCases =
    [ standing "a classifier that ignores the evidence fragments is killed through the executor" "kill-ignores-fragments"
    , standing "a classifier that ignores the artifact identity is killed through the executor" "kill-ignores-artifact-identity"
    , standing "a classifier that ignores cleanup is killed through the executor" "kill-ignores-cleanup"
    ]
  where
    standing label name =
        testCase label $ runShipped (StepBounds 60000000 1048576) oracleCandidate id name >>= (@?= Killed)

shippedFixtureIds, shippedCoreIds :: [String]
shippedFixtureIds = ["known-kill", "survivor", "invalid-build", "wrong-assertion", "timeout", "unhealthy-baseline"]
shippedCoreIds = ["kill-ignores-fragments", "kill-ignores-artifact-identity", "kill-ignores-cleanup"]

-- The rig ---------------------------------------------------------------------------------------

-- | The checkout the suite runs in, found from the working directory.
checkoutRoot :: IO FilePath
checkoutRoot = getCurrentDirectory >>= findRepoRoot >>= maybe (assertFailure "could not locate the source checkout") pure

data Rig = Rig
    { rigRoot :: FilePath
    , rigWork :: FilePath
    , rigEnv :: ExecutorEnv
    }

-- | A fresh protected store and scratch directory, both removed with the temporary root.
withStore :: (ProtectedStore -> FilePath -> IO a) -> IO a
withStore use = withSystemTempDirectory "hb-mutation" $ \root -> do
    store <- openProtectedStore (root </> "authority") >>= expectRight
    use store (root </> "work")

withRig :: StepBounds -> (Rig -> IO a) -> IO a
withRig run use = do
    root <- checkoutRoot
    cabal <- discover Cabal >>= maybe (assertFailure "could not locate Cabal") pure
    withStore $ \store work ->
        use (Rig root work (ExecutorEnv cabal store work (StepBounds 1200000000 8388608) run 16 4194304))

-- | One shipped definition, run through the executor, with what no run may leave behind checked.
runShipped :: StepBounds -> (FilePath -> Candidate) -> (MutationSpec -> MutationSpec) -> String -> IO MutationOutcome
runShipped run candidateAt adjust name = withRig run $ \rig -> do
    spec <- adjust <$> loadMutation (rigRoot rig) name
    let candidate = candidateAt (rigRoot rig)
        files = map fst (candidateFiles candidate)
    before <- measurePathSetDigest (rigRoot rig) files >>= expectRight
    outcome <- runMutation (rigEnv rig) [] candidate spec
    assertNoWorkspaceIn (rigWork rig)
    measurePathSetDigest (rigRoot rig) files >>= (@?= Right before)
    pure outcome

-- | Run an action with one variable of this process's environment set, then put it back.
withVariable :: String -> String -> IO a -> IO a
withVariable name value action =
    bracket (lookupEnv name <* setEnv name value) (maybe (unsetEnv name) (setEnv name)) (const action)

-- | Wait until a run in the scratch directory has a workspace in which the build has begun.
awaitBuildStart :: FilePath -> IO ()
awaitBuildStart work = go (600 :: Int)
  where
    go 0 = assertFailure "the build never started"
    go remaining = do
        started <- buildStarted
        if started then pure () else threadDelay 100000 >> go (remaining - 1)
    buildStarted = do
        present <- doesDirectoryExist work
        names <- if present then filter ("ws-" `isPrefixOf`) <$> listDirectory work else pure []
        or <$> mapM (\name -> doesDirectoryExist (work </> name </> "dist-newstyle")) names

-- | The one workspace a held candidate owns in the scratch directory.
soleWorkspace :: FilePath -> IO FilePath
soleWorkspace work = do
    names <- filter ("ws-" `isPrefixOf`) <$> listDirectory work
    case names of
        [name] -> pure (work </> name)
        _ -> assertFailure ("expected one workspace, found " <> show names)

-- | Nothing a run owned remains in the scratch directory.
assertNoWorkspaceIn :: FilePath -> IO ()
assertNoWorkspaceIn work = do
    present <- doesDirectoryExist work
    names <- if present then listDirectory work else pure []
    assertEqual "workspaces left behind" [] (filter ("ws-" `isPrefixOf`) names)

-- | A private copy of the fixture project laid out like the checkout, which a case may then change.
withFixtureCheckout :: (FilePath -> IO a) -> IO a
withFixtureCheckout use = do
    source <- checkoutRoot
    withSystemTempDirectory "hb-mutation-checkout" $ \copy -> do
        forM_ (map fst (candidateFiles (fixtureCandidate copy))) $ \file -> do
            createDirectoryIfMissing True (takeDirectory (copy </> file))
            ByteString.readFile (source </> file) >>= ByteString.writeFile (copy </> file)
        use copy

loadMutation :: FilePath -> String -> IO MutationSpec
loadMutation root name = do
    bytes <- ByteString.readFile (root </> "quality" </> "mutation-controls" </> "mutations" </> (name <> ".json"))
    maybe (assertFailure ("malformed mutation definition: " <> name)) pure (parseMutationSpec bytes)

-- | The standalone fixture project: every file is staged, the edited one included.
fixtureCandidate :: FilePath -> Candidate
fixtureCandidate root = Candidate root [(prefix <> name, name) | name <- names]
  where
    prefix = "quality/mutation-controls/fixture/"
    names = ["cabal.project", "hostbootstrap-mutation-fixture.cabal", "src/Subject.hs", "test/Spec.hs"]

-- | The oracle project beside the production classifier it builds.
oracleCandidate :: FilePath -> Candidate
oracleCandidate root =
    Candidate
        root
        ( ("core/hostbootstrap-core/src/HostBootstrap/Harness/Mutation.hs", "src/HostBootstrap/Harness/Mutation.hs")
            : [(prefix <> name, name) | name <- ["cabal.project", "hostbootstrap-mutation-oracle.cabal", "test/Main.hs"]]
        )
  where
    prefix = "quality/mutation-controls/cores/mutation/"
