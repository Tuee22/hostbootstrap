{-# LANGUAGE CPP #-}
{-# LANGUAGE OverloadedStrings #-}

{- | Guards and real-process cases for the one-effect-vocabulary boundary.

§ KK admits one shell quoter, one process runner, and one rendering of "cross
into this frame". A second copy of any of them is invisible to every gate that
exists, because each copy passes its own tests: two quoters agree on the inputs
both were written for and disagree on the first character only one of them ever
met, and nothing compares them.

The guards here are lexical. A renamed copy is outside their reach. They assert that the
quoter has exactly one definition site in the package and that the spellings it
replaced name nothing, across the library, its private sublibraries, and the
consumer that composes commands against it.
-}
module EffectSpec (tests, runEffectProbe) where

import ConditionalCase (conditionalCase)
import Control.Concurrent (forkIO, killThread, threadDelay)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Exception (AsyncException (ThreadKilled), IOException, SomeException, bracket, fromException, try)
import Control.Monad (forM_)
import qualified Data.ByteString as ByteString
import Data.IORef (modifyIORef', newIORef, readIORef, writeIORef)
import Data.List (isInfixOf, isSuffixOf, nub, sort, tails)
import qualified Data.Map.Strict as Map
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import GHC.Clock (getMonotonicTimeNSec)
import GHC.IO.Encoding (getLocaleEncoding, mkTextEncoding, setLocaleEncoding)
import HostBootstrap.DocValidator (findRepoRoot)
import HostBootstrap.Effect (
    BoundedRun (..),
    CapturedRun (..),
    EffectEnvironment (..),
    EffectFailure (..),
    EffectFailurePolicy (..),
    EffectFrame (CrossedInto, OuterHost),
    EffectTarget (SelfTarget, ToolTarget),
    FrameCrossing (CrossContainer, CrossLimaVM, CrossWsl2VM),
    HostCommand (commandFrame, commandTarget),
    HostEffect (..),
    PathGrammar (HostPathGrammar, PosixGuestGrammar),
    RunBounds (..),
    RunNamespace (..),
    framePathGrammar,
    hostCommand,
    interpretHostEffects,
    powerShellQuoteArg,
    resolveLaunch,
    runBoundedGrouped,
    runBoundedGroupedWithInput,
    runCaptured,
    workingDirectoryEntryArguments,
 )
import HostBootstrap.Effect.ChildGroup (ChildGroup, askChildGroupToStop, awaitChildGroupExit, killChildGroup, withChildGroupProcess)
import HostBootstrap.Effect.Run (runCapturedWithEnvironment)
import HostBootstrap.HostConfig (HostConfig (..))
import HostBootstrap.HostTool (AbsExe, HostTool (Curl, Docker, Lima, Wsl), hostToolProcessArguments, mkAbsExe)
import HostBootstrap.Lift (
    ContainerLift (..),
    ContainerPlacement (ProviderGuestContainer),
    InVMSelfPath (InVMSelfPath),
    LiftLeaf (RawCmd, SelfSub),
    LimaVM (LimaVM),
    LocalSelfPath (LocalSelfPath),
    foldLeafCommand,
    inContainer,
    inLimaVM,
    liftContextFrame,
    localContext,
    mkSelfRef,
    selfCommand,
 )
import HostBootstrap.Lift.Context (emptyVMStack, vmContext)
import HostBootstrap.Ownership.Posix (posixOwnershipSupported)
import HostBootstrap.Substrate (Arch (Amd64), Substrate (Substrate), SubstrateName (LinuxCpu))
import PlatformPath (hostFixturePath)
import SealedExportInventory (pinnedExportLists)
import qualified SourceGuard
import System.Directory (createDirectoryIfMissing, doesDirectoryExist, doesFileExist, getCurrentDirectory, listDirectory)
import System.Environment (getEnvironment, getExecutablePath, lookupEnv)
import System.Exit (ExitCode (..), exitWith)
import System.FilePath ((</>))
import System.IO (IOMode (ReadMode), hFlush, hPutStr, readFile', stderr, stdin, stdout, withBinaryFile)
import System.IO.Error (ioeGetErrorString, isPermissionError)
import System.IO.Temp (withSystemTempDirectory)
import System.Info (os)
import System.Process (CreateProcess (close_fds, env, std_err, std_in, std_out), ProcessHandle, StdStream (NoStream), getPid, proc, waitForProcess)
import qualified System.Process as Process
import System.Timeout (timeout)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))
import Text.Read (readMaybe)
#if !defined(mingw32_HOST_OS)
import Control.Monad (forever)
import System.IO (hClose)
import System.IO.Error (isDoesNotExistError)
import System.Posix.Process (forkProcess, getProcessGroupIDOf, getProcessID)
import System.Posix.Signals (Handler (Default, Ignore), installHandler, nullSignal, sigKILL, sigTERM, signalProcess, signalProcessGroup)
#endif

tests :: TestTree
tests =
    testGroup
        "EffectSpec"
        [ testCase "command vocabulary has one private owner and the same public surface" $
            SourceGuard.withPackageSourceIn [] $ \packageRoot _ -> do
                description <- SourceGuard.readPackageDescription
                let vocabularyModule = "HostBootstrap.Effect.Vocabulary"
                    privatePath = packageRoot </> "internal" </> "effect-command" </> "HostBootstrap" </> "Effect" </> "Vocabulary.hs"
                    oldPath = packageRoot </> "src" </> "HostBootstrap" </> "Effect" </> "Vocabulary.hs"
                doesFileExist oldPath >>= (@?= False)
                rawVocabulary <- ByteString.readFile privatePath
                vocabulary <- either (assertFailure . show) (pure . Text.unpack) (TextEncoding.decodeUtf8' rawVocabulary)
                private <-
                    maybe
                        (assertFailure "the private command vocabulary unit is absent")
                        pure
                        (SourceGuard.namedStanza "library effect-command-internal" description)
                SourceGuard.fieldValues "visibility" private @?= ["private"]
                SourceGuard.fieldValues "hs-source-dirs" private @?= ["internal/effect-command"]
                SourceGuard.fieldModules "exposed-modules" private @?= [vocabularyModule]
                SourceGuard.fieldValues "build-depends" private
                    @?= ["base", ">=4.18", "&&", "<5", "hostbootstrap-core:handoff-implementation-internal"]
                public <-
                    maybe
                        (assertFailure "the public library stanza is absent")
                        pure
                        (SourceGuard.mainLibraryStanza description)
                assertBool
                    "the public library imports the shared command unit"
                    (elem "hostbootstrap-core:effect-command-internal" (SourceGuard.fieldValues "build-depends" public))
                assertBool
                    "the main library has no second declaration owner"
                    (notElem vocabularyModule (SourceGuard.fieldModules "exposed-modules" public))
                length (filter (== vocabularyModule) (SourceGuard.fieldModules "reexported-modules" public)) @?= 1
                effective <- either assertFailure pure (SourceGuard.effectiveMainExposedModules description)
                assertBool "the existing module remains public through its reexport" (elem vocabularyModule effective)
                expected <-
                    maybe
                        (assertFailure "the public vocabulary export pin is absent")
                        pure
                        (lookup vocabularyModule pinnedExportLists)
                SourceGuard.moduleExportTokens vocabularyModule vocabulary @?= Just (SourceGuard.haskellTokens expected)
                testComponent <-
                    maybe
                        (assertFailure "the core test component is absent")
                        pure
                        (SourceGuard.namedStanza "test-suite hostbootstrap-core-test" description)
                assertBool
                    "effect consumers compile through the public package"
                    (notElem "hostbootstrap-core:effect-command-internal" (SourceGuard.fieldValues "build-depends" testComponent))
        , testCase "the shell quoter has exactly one definition site" $ do
            sources <- commandComposingSources
            let definitions =
                    [ (path, count)
                    | (path, source) <- sources
                    , let count = quoterDefinitions source
                    , count > 0
                    ]
            definitions @?= [("core/hostbootstrap-core/internal/effect/HostBootstrap/Effect/Quote.hs", 2)]
        , testCase "a where binding cannot hide a second shell quoter" $
            quoterDefinitions "f = value\n  where shellQuoteArg x = x\n" @?= 1
        , testGroup
            "PowerShell single quotes"
            [ testCase ("U+" ++ show (fromEnum quote)) $
                powerShellQuoteArg ['O', quote, 'N'] @?= ['\'', 'O', quote, quote, 'N', '\'']
            | quote <- ['\'', '\x2018', '\x2019', '\x201a', '\x201b']
            ]
        , testCase "an empty PowerShell argument stays present" $ powerShellQuoteArg "" @?= "''"
        , testCase "the PowerShell quoter has exactly one definition site" $ do
            sources <- commandComposingSources
            let definitions =
                    [ (path, count)
                    | (path, source) <- sources
                    , let count = SourceGuard.countHaskellTokenSequence ["powerShellQuoteArg", "::"] source
                    , count > 0
                    ]
            definitions @?= [("core/hostbootstrap-core/internal/effect/HostBootstrap/Effect/Quote.hs", 1)]
        , testCase "no quoter wraps an argument in single quotes outside the quote module, under any name" $ do
            sources <- (++) <$> commandComposingSources <*> consumerCommandSources
            let wrappers =
                    [ path
                    | (path, source) <- sources
                    , SourceGuard.countHaskellTokenSequence ["\"'\"", "++", "concatMap"] source > 0
                    ]
            wrappers @?= ["core/hostbootstrap-core/internal/effect/HostBootstrap/Effect/Quote.hs"]
        , testCase "the single-quote wrapper shape is recognised under another name" $
            SourceGuard.countHaskellTokenSequence ["\"'\"", "++", "concatMap"] "q v = \"'\" ++ concatMap f v ++ \"'\"" @?= 1
        , testCase "no module carries a quoter of its own" $ do
            sources <- (++) <$> commandComposingSources <*> consumerCommandSources
            forM_ retiredQuoterSpellings $ \spelling ->
                forM_ sources $ \(path, source) -> do
                    let observed = SourceGuard.countHaskellIdentifier spelling source
                    if observed == 0
                        then pure ()
                        else
                            assertFailure
                                ( path
                                    ++ " names "
                                    ++ spelling
                                    ++ " "
                                    ++ show observed
                                    ++ " times; § KK admits one quoter per grammar, so"
                                    ++ " use HostBootstrap.Effect.Quote"
                                )
        , testCase "the captured-run primitive has exactly one definition site" $ do
            sources <- commandComposingSources
            let sites =
                    [ path
                    | (path, source) <- sources
                    , SourceGuard.countHaskellTokenSequence ["runCaptured", "::"] source > 0
                    ]
            sites @?= [runnerPath]
        , testCase "the bounded group-leading runner has exactly one definition site" $ do
            sources <- commandComposingSources
            let sites =
                    [ path
                    | (path, source) <- sources
                    , SourceGuard.countHaskellTokenSequence ["runBoundedGrouped", "::"] source > 0
                    ]
            sites @?= [runnerPath]
        , testCase "process-group teardown belongs to the declared group owners" $ do
            sources <- commandComposingSources
            let sites =
                    [ path
                    | (path, source) <- sources
                    , SourceGuard.countHaskellIdentifier "signalProcessGroup" source > 0
                    ]
            sort sites @?= sort groupOwners
        , testCase "only the declared launch boundaries assemble a child process" $ do
            sources <- commandComposingSources
            let sites =
                    [ path
                    | (path, source) <- sources
                    , hasLaunch source
                    ]
            sort sites @?= sort launchBoundaries
        , testCase "launch detection includes callProcess" $ assertBool "a direct call is a launch" (hasLaunch "callProcess executable arguments")
        , testCase "WSL launches directly with every vector element preserved" $ do
            let path = hostFixturePath "tools/wsl.exe"
                arguments = ["-d", "demo", "--", "", "a \"b\"", "O\x2019Neil"]
                absolute = either error id (mkAbsExe path)
            resolveLaunch (resolvedConfig [(Wsl, path)]) (hostCommand Wsl arguments)
                @?= Right (path, hostToolProcessArguments Wsl absolute arguments)
            resolveLaunch (resolvedConfig []) (hostCommand Wsl arguments) @?= Left "wsl not found on this host"
        , testCase "the interpreter contains no WSL interpreter-text route" $ do
            root <- repoRoot
            source <- readFile' (root </> interpreterPath)
            forM_ ["powerShellQuoteArg", "HostBootstrap.Effect.Quote", "powershell"] $ \spelling ->
                assertBool ("unexpected interpreter dependency: " ++ spelling) (not (spelling `isInfixOf` source))
        , testCase "the effect interpreter has exactly one definition site" $ do
            sources <- commandComposingSources
            let sites =
                    [ path
                    | (path, source) <- sources
                    , SourceGuard.countHaskellTokenSequence ["interpretHostEffects", "::"] source > 0
                    ]
            sites @?= [interpreterPath]
        , testCase "interpreter text lives only in the guest bootstrap, the named non-invocation list and the ledger-tracked list" $ do
            sources <- interpreterScanSources
            interpreterSiteFindings sources @?= []
        , testCase "the ledger-tracked interpreter entry is paired with its legacy ledger row" $ do
            root <- repoRoot
            ledger <- readFile' (root </> "DEVELOPMENT_PLAN" </> "legacy_tracking_for_deletion.md")
            forM_ ledgerTrackedInterpreterFiles $ \(path, _tokens) ->
                assertBool
                    (path ++ " has no ledger row for its hand-built PowerShell script text")
                    (any (\row -> "Hand-built PowerShell script text" `isInfixOf` row && path `isInfixOf` row) (lines ledger))
        , testCase "an interpreter invocation under a path on no list is reported with the path and the token" $ do
            let findings =
                    interpreterSiteFindings
                        (interpreterBaseline ++ [("core/hostbootstrap-core/src/HostBootstrap/Rogue.hs", "run = [\"bash\", \"-lc\", \"true\"]")])
            length findings @?= 2
            assertBool (unlines findings) (all ("core/hostbootstrap-core/src/HostBootstrap/Rogue.hs" `isInfixOf`) findings)
            assertBool (unlines findings) (any ("\"bash\"" `isInfixOf`) findings && any ("\"-lc\"" `isInfixOf`) findings)
            assertBool (unlines findings) (all ("§ KK" `isInfixOf`) findings)
        , testCase "a ledger-tracked entry whose tokens are gone is reported as leaving the list with its ledger row" $ do
            let gone = [(path, if path == ledgerPath then "value = 1" else source) | (path, source) <- interpreterBaseline]
                findings = interpreterSiteFindings gone
            length findings @?= 1
            assertBool (unlines findings) (all (\finding -> ledgerPath `isInfixOf` finding && "leaves the list with its ledger row" `isInfixOf` finding) findings)
        , testCase "a ledger-tracked file carrying a token its entry does not name is reported with that token" $ do
            let widened = [(path, if path == ledgerPath then "run = [\"bash\", \"-Command\"]" else source) | (path, source) <- interpreterBaseline]
                findings = interpreterSiteFindings widened
            length findings @?= 1
            assertBool (unlines findings) (all (\finding -> ledgerPath `isInfixOf` finding && "\"bash\"" `isInfixOf` finding && "does not name" `isInfixOf` finding) findings)
        , testCase "a comment or a longer literal is not an interpreter site" $
            interpreterSiteFindings (interpreterBaseline ++ [("demo/src/Quiet.hs", "-- run [\"bash\"]\nnote = \"bash -lc\"")]) @?= []
        , testCase "the described-command interpreter has exactly one definition site" $ do
            sources <- commandComposingSources
            let sites =
                    [ path
                    | (path, source) <- sources
                    , SourceGuard.countHaskellTokenSequence ["interpretHostCommand", "::"] source > 0
                    ]
            sites @?= [interpreterPath]
        , testCase "no consumer carries an effect interpreter of its own" $ do
            sources <- commandComposingSources
            forM_ retiredInterpreterSpellings $ \spelling ->
                forM_ sources $ \(path, source) -> do
                    let observed = SourceGuard.countHaskellIdentifier spelling source
                    if observed == 0
                        then pure ()
                        else
                            assertFailure
                                ( path
                                    ++ " names "
                                    ++ spelling
                                    ++ " "
                                    ++ show observed
                                    ++ " times; § KK admits one interpreter, beside the"
                                    ++ " vocabulary it runs"
                                )
        , testCase "the tree carries no script" $ do
            -- rationale.md: repository scripts split the execution model. A
            -- filename without an extension must not evade this boundary.
            withSystemTempDirectory "hostbootstrap-script-guard" $ \fixture -> do
                writeFile (fixture </> ".gitignore") ""
                writeFile (fixture </> "extension.sh") "true\n"
                writeFile (fixture </> "no-extension") "#!/bin/sh\ntrue\n"
                trackedScriptFiles fixture >>= (@?= ["extension.sh", "no-extension"])
            root <- repoRoot
            tracked <- trackedScriptFiles root
            tracked @?= []
        , testCase "captured execution applies its environment only to the child" $ do
            executable <- getExecutablePath
            let name = "HOSTBOOTSTRAP_TEST_CAPTURE_ENV"
            original <- lookupEnv name
            inherited <- getEnvironment
            let environment = (name, "child value") : filter ((/= name) . fst) inherited
            result <- runCapturedWithEnvironment (Just environment) executable ["--hostbootstrap-lift-probe", "environment", name] ""
            result @?= Right (CapturedRun ExitSuccess "child value" "")
            lookupEnv name >>= (@?= original)
        , testCase "a described command resolves to the executable and argv the host launches" $ do
            let dockerPath = hostFixturePath "/usr/bin/docker"
                selfPath = hostFixturePath "/opt/hb/bin/hostbootstrap"
                cfg = resolvedConfig [(Docker, dockerPath)]
            resolveLaunch cfg (hostCommand Docker ["ps", "--all"])
                @?= Right (dockerPath, ["ps", "--all"])
            resolveLaunch cfg (selfCommand selfPath ["project", "up"])
                @?= Right (selfPath, ["project", "up"])
        , testCase "an unresolved tool refuses by name before any child exists" $
            resolveLaunch (resolvedConfig []) (hostCommand Docker ["ps"])
                @?= Left "docker not found on this host"
        , testCase "a command's frame decides its paths' grammar" $ do
            framePathGrammar OuterHost @?= HostPathGrammar
            framePathGrammar (CrossedInto (CrossLimaVM "demo-vm") []) @?= PosixGuestGrammar
            framePathGrammar (CrossedInto (CrossWsl2VM "Ubuntu-24.04") [CrossContainer "img"])
                @?= PosixGuestGrammar
        , testCase "the lift fold reports the frame it crossed into, outermost first" $ do
            liftContextFrame localContext @?= OuterHost
            liftContextFrame (inContainer container (inLimaVM (LimaVM "demo-vm") emptyVMStack))
                @?= CrossedInto (CrossLimaVM "demo-vm") [CrossContainer "demo:latest"]
        , testCase "a crossed command names a tool, and a local one names the binary" $ do
            executable <- getExecutablePath
            let self = mkSelfRef (LocalSelfPath executable) (InVMSelfPath "/usr/local/bin/hostbootstrap-demo")
                crossed = foldLeafCommand (vmContext (inLimaVM (LimaVM "demo-vm") emptyVMStack)) (RawCmd "true" [])
                local = foldLeafCommand localContext (SelfSub self [])
            fmap commandTarget crossed @?= Right (ToolTarget Lima)
            fmap commandFrame crossed @?= Right (CrossedInto (CrossLimaVM "demo-vm") [])
            fmap commandTarget local @?= Right (SelfTarget executable)
            fmap commandFrame local @?= Right OuterHost
        , testCase "a local raw command names a registered tool and refuses an absolute executable" $ do
            executable <- getExecutablePath
            let registered = foldLeafCommand localContext (RawCmd "curl" ["--version"])
            fmap commandTarget registered @?= Right (ToolTarget Curl)
            fmap commandFrame registered @?= Right OuterHost
            foldLeafCommand localContext (RawCmd executable [])
                @?= Left ("local executable is not a registered host tool: " <> executable)
        , testGroup "bounded POSIX behavior" boundedPosixCases
        , testGroup "scoped POSIX child groups" scopedPosixChildGroupCases
        , testGroup "captured and bounded behavior" portableProcessCases
        , testGroup "effect failure policies" effectPolicyCases
        , testCase "script ignores apply only to directories at their declared scope" scriptIgnoreCase
        ]
  where
    container =
        ContainerLift
            { clImage = "demo:latest"
            , clPlacement = ProviderGuestContainer
            , clMounts = []
            , clExtraArgs = []
            , clRemoveAfter = True
            , clConfigDelivery = Nothing
            }

-- | The one process runner (§ KK).
runnerPath :: FilePath
runnerPath = "core/hostbootstrap-core/internal/effect/HostBootstrap/Effect/Run.hs"

{- | Every module allowed to assemble a child process, and why each is its own
boundary rather than a copy of another.

  * the one runner owns the captured and the bounded group-leading shapes;
  * "HostBootstrap.Detached" owns a child that outlives its launcher (§ HH),
    whose disposition is fixed rather than parameterised;
  * the shared child-group owner launches the bracketed handoff shapes for both
    transports, which retain their protocol and pipe ownership.

A consumer that holds a long-lived worker session over pipes that stay open
across many requests declares that boundary in its own gate.

A path leaving this list is a new spawn site deciding its own descriptor and
stdio disposition, which is exactly what § KK admits one runner to prevent.
-}
launchBoundaries :: [FilePath]
launchBoundaries =
    [ runnerPath
    , colimaRunnerPath
    , "core/hostbootstrap-core/src/HostBootstrap/Detached.hs"
    , childGroupPath
    ]

{- | The one module the handoff transports share for launching and ending a child group.

Both of them held byte-identical copies of the escalation and its three
timeouts. Sharing it means the group teardown they perform is the same
teardown by construction rather than by two authors agreeing.
-}
childGroupPath :: FilePath
childGroupPath = "core/hostbootstrap-core/internal/effect/HostBootstrap/Effect/ChildGroup.hs"

{- | Every module allowed to signal a process group. Each listed boundary owns
the group it terminates; another site would be a teardown nobody compared with
these.

The handoff transports are no longer listed: they call the shared boundary and
signal nothing themselves, which is what removed the second copy this guard used
to have to compare.
-}
groupOwners :: [FilePath]
groupOwners = [runnerPath, colimaRunnerPath, childGroupPath]

-- | The shipped Colima command transaction owns the group it kills on parent death.
colimaRunnerPath :: FilePath
colimaRunnerPath = "core/hostbootstrap-core/internal/colima-backend/HostBootstrap/Ensure/Colima/Backend/Runner.hs"

-- | The one interpreter for the closed effect vocabulary (§ KK).
interpreterPath :: FilePath
interpreterPath = "core/hostbootstrap-core/internal/cluster-ownership/HostBootstrap/Effect/Interpreter.hs"

-- | The extensions § KK names as scripts.
scriptExtensions :: [String]
scriptExtensions = [".sh", ".ps1", ".bat", ".cmd", ".psm1"]

{- | Every script file the tree carries.

The directories it does not descend into come from the repository's own
@.gitignore@ rather than from a list here, so a new build-output directory does
not silently become a place a script can hide, and a hand-maintained exclusion
list cannot drift away from what the repository actually tracks.
-}
trackedScriptFiles :: FilePath -> IO [FilePath]
trackedScriptFiles root = do
    ignored <- ignoredDirectoryPatterns root
    let collect directory = do
            entries <- listDirectory directory
            fmap concat . traverse (visit directory) $ sort entries

        visit directory entry = do
            let path = directory </> entry
                relative = SourceGuard.repoRelativePath root path
            nested <- doesDirectoryExist path
            if nested
                then if any (ignoredDirectory relative entry) ignored then pure [] else collect path
                else do
                    header <- withBinaryFile path ReadMode (`ByteString.hGet` 2)
                    pure
                        [ relative
                        | any (`isSuffixOf` entry) scriptExtensions || header == ByteString.pack [35, 33]
                        ]
    collect root

-- | Directory-only exclusions, retaining repository-relative anchored paths.
ignoredDirectoryPatterns :: FilePath -> IO [String]
ignoredDirectoryPatterns root = do
    patterns <- lines <$> readFile' (root </> ".gitignore")
    pure (".git" : [init pattern | pattern <- map trim patterns, isDirectoryPattern pattern])
  where
    isDirectoryPattern pattern = case pattern of
        ('#' : _) -> False
        (_ : _) -> last pattern == '/'
        [] -> False

    trim = dropWhile (== ' ') . reverse . dropWhile (`elem` (" \r\t" :: String)) . reverse

ignoredDirectory :: FilePath -> FilePath -> String -> Bool
ignoredDirectory relative name pattern
    | '/' `elem` pattern = dropWhile (== '/') pattern == relative
    | otherwise = pattern == name

{- | The spellings a consumer-resident effect interpreter is written under.

Named rather than described, so the guard fails on the name rather than on a
shape a reader must recognise.
-}
retiredInterpreterSpellings :: [String]
retiredInterpreterSpellings = ["runDirectHostAction"]

{- | A host configuration with exactly these tools resolved, for the pure
resolution cases.
-}
resolvedConfig :: [(HostTool, FilePath)] -> HostConfig
resolvedConfig entries =
    HostConfig
        (Substrate LinuxCpu Amd64)
        (Map.fromList [(tool, absolute path) | (tool, path) <- entries])
  where
    absolute :: FilePath -> AbsExe
    absolute path = either error id (mkAbsExe path)

{- | The spellings a per-module quoter is written under.

Named here rather than described, so the guard fails on the name rather than on
a shape a reader must recognise.
-}
retiredQuoterSpellings :: [String]
retiredQuoterSpellings = ["quoteShell", "psQuote", "shellQuote", "powerShellQuote"]

-- | The literal spellings that make a string an interpreter invocation (§ KK).
interpreterSpellings :: [String]
interpreterSpellings =
    [ "sh"
    , "bash"
    , "/bin/sh"
    , "/bin/bash"
    , "sg"
    , "python"
    , "python3"
    , "pwsh"
    , "powershell"
    , "powershell.exe"
    , "cmd"
    , "cmd.exe"
    , "-lc"
    , "-ec"
    , "-Command"
    , "-EncodedCommand"
    ]

-- | The one residue § KK names: the guest bootstrap, where a fresh guest has no tool to run.
sanctionedInterpreterFiles :: [FilePath]
sanctionedInterpreterFiles = [guestBootstrapPath]

guestBootstrapPath :: FilePath
guestBootstrapPath = "core/hostbootstrap-core/src/HostBootstrap/Ensure/GuestBootstrap.hs"

hostToolPath :: FilePath
hostToolPath = "core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/HostTool.hs"

-- | Files whose token is not an interpreter invocation, each with its reason.
nonInvocationInterpreterFiles :: [(FilePath, String)]
nonInvocationInterpreterFiles =
    [ (hostToolPath, "its powershell.exe is the name the tool enumeration discovers, never a command it runs")
    ]

{- | Shapes the legacy ledger tracks for deletion by an acceptance phase, with the tokens each names.

The demo's Windows PowerShell launch, stop and identity-probe text can only be
replaced on a Windows machine, so Sprints 28.12 and 28.13 delete this entry with
its ledger row.
-}
ledgerTrackedInterpreterFiles :: [(FilePath, [String])]
ledgerTrackedInterpreterFiles = [(ledgerPath, ["-Command"])]

ledgerPath :: FilePath
ledgerPath = "demo/src/HostBootstrapDemo/Commands.hs"

-- | A tree that satisfies the three lists exactly, for the fixture cases.
interpreterBaseline :: [(FilePath, String)]
interpreterBaseline =
    [ (path, "value = \"" ++ token ++ "\"")
    | (path, token) <- [(guestBootstrapPath, "bash"), (hostToolPath, "powershell.exe"), (ledgerPath, "-Command")]
    ]

-- | Every Haskell source that may compose a host command, including the executables' own.
interpreterScanSources :: IO [(FilePath, String)]
interpreterScanSources = do
    root <- repoRoot
    sources <-
        fmap concat . traverse (SourceGuard.readHaskellSources . (root </>)) $
            [ "core" </> "hostbootstrap-core" </> "src"
            , "core" </> "hostbootstrap-core" </> "internal"
            , "core" </> "hostbootstrap-core" </> "app"
            , "demo" </> "src"
            , "demo" </> "app"
            ]
    pure [(SourceGuard.repoRelativePath root path, source) | (path, source) <- sources]

{- | What is wrong with the interpreter sites of these sources, one message each.

The files carrying a token must equal the union of the three lists, so a new
site fails and a removed site forces its entry out of its list.
-}
interpreterSiteFindings :: [(FilePath, String)] -> [String]
interpreterSiteFindings sources = concatMap unlisted sources ++ concatMap stale listed
  where
    observed source = nub (sort (SourceGuard.quotedLiteralTokensIn interpreterSpellings source))
    named = map (\(path, tokens) -> (path, Just tokens)) ledgerTrackedInterpreterFiles
    listed =
        [(path, Nothing) | path <- sanctionedInterpreterFiles]
            ++ [(path, Nothing) | (path, _reason) <- nonInvocationInterpreterFiles]
            ++ named
    unlisted (path, source) =
        case lookup path listed of
            Nothing -> [quoted path token ++ " outside the guest bootstrap (§ KK)" | token <- observed source]
            Just Nothing -> []
            Just (Just allowed) ->
                [ quoted path token ++ " that its ledger-tracked entry does not name (§ KK)"
                | token <- observed source
                , token `notElem` allowed
                ]
    stale (path, expected) =
        case lookup path sources of
            Nothing -> [path ++ " is listed but is not a scanned source; the entry leaves the list with its ledger row (§ KK)"]
            Just source -> case expected of
                Nothing ->
                    [ path ++ " is listed but carries no interpreter token; the entry leaves the list with its ledger row (§ KK)"
                    | null (observed source)
                    ]
                Just tokens ->
                    [ path ++ " no longer carries " ++ show token ++ "; the entry leaves the list with its ledger row (§ KK)"
                    | token <- tokens
                    , token `notElem` observed source
                    ]
    quoted path token = path ++ " carries interpreter token " ++ show token

{- | Every Haskell source that may compose a host command.

The library and the private sublibraries beneath it are one boundary for this
purpose: a quoter copied into a second module is a second answer to one question.
A consumer's own gate holds the same rule over the consumer's sources.
-}
commandComposingSources :: IO [(FilePath, String)]
commandComposingSources = do
    root <- repoRoot
    sources <-
        fmap concat . traverse (SourceGuard.readHaskellSources . (root </>)) $
            [ "core" </> "hostbootstrap-core" </> "src"
            , "core" </> "hostbootstrap-core" </> "internal"
            ]
    pure [(SourceGuard.repoRelativePath root path, source) | (path, source) <- sources]

-- | The worked consumer's own sources: a quoter copied there is the same second answer.
consumerCommandSources :: IO [(FilePath, String)]
consumerCommandSources = do
    root <- repoRoot
    sources <- SourceGuard.readHaskellSources (root </> "demo" </> "src")
    pure [(SourceGuard.repoRelativePath root path, source) | (path, source) <- sources]

quoterDefinitions :: String -> Int
quoterDefinitions source =
    SourceGuard.countHaskellTokenSequence ["shellQuoteArg", "::"] source
        + length
            [ ()
            | line <- lines source
            , let tokens = SourceGuard.haskellTokens line
            , candidate <- tokens : [rest | "where" : rest <- tails tokens]
            , "shellQuoteArg" : rest <- [candidate]
            , "=" `elem` takeWhile (/= "::") rest
            ]

hasLaunch :: String -> Bool
hasLaunch source =
    any
        (\name -> SourceGuard.countHaskellIdentifier name source > 0)
        [ "createProcess"
        , "withCreateProcess"
        , "spawnProcess"
        , "spawnCommand"
        , "callProcess"
        , "callCommand"
        , "readProcess"
        , "readProcessWithExitCode"
        , "readCreateProcess"
        , "readCreateProcessWithExitCode"
        , "rawSystem"
        , "system"
        , "executeFile"
        , "forkProcess"
        , "startProcess"
        ]

repoRoot :: IO FilePath
repoRoot = do
    cwd <- getCurrentDirectory
    findRepoRoot cwd >>= maybe (assertFailure "could not locate the repository root") pure

-- | Re-enter this executable without a fake tool or an interpreter program.
runEffectProbe :: [String] -> IO ()
runEffectProbe arguments = case arguments of
    ["exit", value, out, err] -> do
        ByteString.hPut stdout (TextEncoding.encodeUtf8 (Text.pack out))
        ByteString.hPut stderr (TextEncoding.encodeUtf8 (Text.pack err))
        case readMaybe value of
            Just 0 -> exitWith ExitSuccess
            Just code -> exitWith (ExitFailure code)
            Nothing -> ioError (userError "invalid effect probe exit code")
    ["invalid-utf8"] -> do
        ByteString.hPut stdout (ByteString.pack [129, 141, 143, 144, 157])
        ByteString.hPut stderr (ByteString.pack [255])
    ["flood"] -> ByteString.hPut stdout (ByteString.replicate (256 * 1024) 120)
    ["exit-unread"] -> exitWith (ExitFailure 7)
    ["read-to-eof"] -> ByteString.hGetContents stdin >>= ByteString.hPut stdout
    ["duplex"] -> do
        ByteString.hPut stdout (ByteString.replicate (128 * 1024) 120)
        hFlush stdout
        incoming <- ByteString.hGet stdin (128 * 1024)
        hPutStr stderr (show (ByteString.length incoming))
    ["cwd"] -> getCurrentDirectory >>= hPutStr stdout
    ["portable-wait", path] -> writeFile path "ready\n" >> threadDelay (60 * 1000000)
    "arguments" : values -> hPutStr stdout (show values)
    [mode, path] -> runPosixEffectProbe mode path
    _ -> ioError (userError ("unknown effect probe: " ++ show arguments))

runPosixEffectProbe :: String -> FilePath -> IO ()
#if defined(mingw32_HOST_OS)
runPosixEffectProbe _ _ = ioError (userError "POSIX process probes are unavailable on Windows")
#else
runPosixEffectProbe mode path = do
    process <- getProcessID
    case mode of
        "sleep" -> writeFile path (show process) >> linger
        "close-then-sleep" -> do
            threadDelay (2 * 1000000)
            hClose stdout
            hClose stderr
            writeFile path (show process)
            linger
        "ignore-term-and-fork" -> do
            _ <- installHandler sigTERM Ignore Nothing
            child <- forkProcess linger
            writeFile path (show process ++ " " ++ show child)
            linger
        "fork-then-exit" -> do
            _ <- installHandler sigTERM Ignore Nothing
            child <- forkProcess (threadDelay (60 * 1000000))
            writeFile path (show process ++ " " ++ show child ++ "\n")
            awaitRelease (600 :: Int)
        "leader-term" -> do
            _ <- installHandler sigTERM Default Nothing
            child <- forkProcess $ do
                _ <- installHandler sigTERM Ignore Nothing
                writeFile (path ++ ".child-ready") "ready\n"
                linger
            awaitChildReady (200 :: Int)
            writeFile path (show process ++ " " ++ show child ++ "\n")
            linger
        _ -> ioError (userError ("unknown POSIX effect probe: " ++ mode))
  where
    linger = forever (threadDelay 1000000)
    awaitRelease 0 = ioError (userError "the scoped process probe was never released")
    awaitRelease remaining = do
        released <- doesFileExist (path ++ ".release")
        if released then pure () else threadDelay 100000 >> awaitRelease (remaining - 1)
    awaitChildReady 0 = ioError (userError "the descendant did not install its TERM handler")
    awaitChildReady remaining = do
        ready <- doesFileExist (path ++ ".child-ready")
        if ready then pure () else threadDelay 25000 >> awaitChildReady (remaining - 1)
#endif

probeArguments :: [String] -> [String]
probeArguments = ("--hostbootstrap-effect-probe" :)

fixtureBounds :: RunBounds
fixtureBounds = RunBounds (3 * 1000000) (64 * 1024) 100000

withRunFixture :: (RunNamespace -> FilePath -> FilePath -> IO ()) -> IO ()
withRunFixture use = withSystemTempDirectory "hostbootstrap-effect" $ \root -> do
    executable <- getExecutablePath
    environment <- getEnvironment
    use (RunNamespace root environment) executable (root </> "processes")

boundedPosixCases :: [TestTree]
boundedPosixCases =
    [ rowCase "the wall terminates the child and reaps its pid" $
        withRunFixture $ \namespace executable pids -> do
            runBoundedGrouped fixtureBounds namespace executable (probeArguments ["sleep", pids]) >>= (@?= BoundedTimedOut)
            assertPidsGone pids
    , rowCase "closing the streams does not grant a second wall budget" $
        withRunFixture $ \namespace executable pids -> do
            let bounds = fixtureBounds{boundWallMicros = 5 * 1000000}
            started <- getMonotonicTimeNSec
            runBoundedGrouped bounds namespace executable (probeArguments ["close-then-sleep", pids]) >>= (@?= BoundedTimedOut)
            ended <- getMonotonicTimeNSec
            -- The probe drains both streams after two seconds. A fresh wait budget would take at least seven seconds.
            assertBool "one wall plus grace and scheduling allowance" ((ended - started) `div` 1000 < 6500000)
            assertPidsGone pids
    , rowCase "escalation kills a SIGTERM-ignoring leader and grandchild" $
        withRunFixture $ \namespace executable pids -> do
            runBoundedGrouped fixtureBounds namespace executable (probeArguments ["ignore-term-and-fork", pids]) >>= (@?= BoundedTimedOut)
            assertPidsGone pids
    , rowCase "cancelling the launcher rethrows ThreadKilled and removes the child" $
        withRunFixture $ \namespace executable pids -> do
            completed <- newEmptyMVar
            launcher <- forkIO $ do
                result <- try (runBoundedGrouped fixtureBounds{boundWallMicros = 10000000} namespace executable (probeArguments ["sleep", pids])) :: IO (Either SomeException BoundedRun)
                putMVar completed result
            awaitPidFile pids
            killThread launcher
            result <- takeMVar completed
            case result of
                Left failure -> (fromException failure :: Maybe AsyncException) @?= Just ThreadKilled
                Right value -> assertFailure ("cancelled launcher completed: " ++ show value)
            assertPidsGone pids
    , cwdCase "the native cwd entry execs the unchanged target vector" $
        withRunFixture $ \namespace executable _ -> do
            outcome <- runCaptured executable (workingDirectoryEntryArguments ++ [runWorkingDirectory namespace, executable] ++ probeArguments ["cwd"]) ""
            case outcome of
                Right run -> do
                    capturedExit run @?= ExitSuccess
                    capturedStdout run @?= runWorkingDirectory namespace
                Left failure -> assertFailure (show failure)
            let values = ["", "a \"b\"", "O\x2019Neil"]
            roundTrip <- runCaptured executable (workingDirectoryEntryArguments ++ [runWorkingDirectory namespace, executable] ++ probeArguments ("arguments" : values)) ""
            roundTrip @?= Right (CapturedRun ExitSuccess (show values) "")
            refused <- runCaptured executable (workingDirectoryEntryArguments ++ [runWorkingDirectory namespace </> "missing-directory", executable] ++ probeArguments ["cwd"]) ""
            case refused of
                Right run -> do
                    capturedExit run @?= ExitFailure 126
                    capturedStdout run @?= ""
                    assertBool "native cwd entry reports its own refusal" ("hostbootstrap working-directory entry:" `isInfixOf` capturedStderr run)
                Left failure -> assertFailure (show failure)
    ]
  where
    rowCase name action = conditionalCase ["EffectSpec", "bounded POSIX behavior"] posixOwnershipSupported name action $ do
        outcome <- try (processAlive 0) :: IO (Either IOException Bool)
        case outcome of
            Left failure -> ioeGetErrorString failure @?= "POSIX liveness probing is unavailable on Windows"
            Right value -> assertFailure ("expected unavailable POSIX liveness instrumentation, got " ++ show value)
    cwdCase name action = conditionalCase ["EffectSpec", "bounded POSIX behavior"] posixOwnershipSupported name action $
        withRunFixture $ \namespace executable _ -> do
            outcome <- runCaptured executable (workingDirectoryEntryArguments ++ [runWorkingDirectory namespace, executable] ++ probeArguments ["cwd"]) ""
            case outcome of
                Right run -> do
                    capturedExit run @?= ExitFailure 126
                    capturedStdout run @?= ""
                    assertBool "the native cwd entry asserts its actual platform refusal" ("native cwd-and-exec is unavailable on Windows" `isInfixOf` capturedStderr run)
                Left failure -> assertFailure ("the entry did not run: " ++ show failure)

scopedPosixChildGroupCases :: [TestTree]
scopedPosixChildGroupCases =
    [ rowCase "TERM-resistant group requires escalation and exits after KILL" $
        withScopedPosixProbe $ \_ _ group leader descendant -> do
            askChildGroupToStop group
            awaitChildGroupExit 200000 group >>= (@?= False)
            processAlive leader >>= (@?= True)
            processAlive descendant >>= (@?= True)
            killChildGroup group
            awaitChildGroupExit (10 * 1000000) group >>= (@?= True)
            processAlive leader >>= (@?= False)
            processAlive descendant >>= (@?= False)
    , rowCase "a leader exiting on TERM does not hide its TERM-resistant descendant" $
        withScopedPosixProbeMode "leader-term" $ \_ child group leader descendant -> do
            askChildGroupToStop group
            stopped <- timeout (5 * 1000000) (waitForProcess child)
            assertBool "the leader exits after TERM" (maybe False (/= ExitSuccess) stopped)
            processAlive leader >>= (@?= False)
            processAlive descendant >>= (@?= True)
            awaitChildGroupExit 200000 group >>= (@?= False)
            killChildGroup group
            awaitChildGroupExit (10 * 1000000) group >>= (@?= True)
            processAlive descendant >>= (@?= False)
    , rowCase "an explicitly reaped leader leaves its descendant owned until scoped exit" $
        withScopedPosixProbe $ \path child group leader descendant -> do
            writeFile (path ++ ".release") "release\n"
            waitForProcess child >>= (@?= ExitSuccess)
            processAlive leader >>= (@?= False)
            processAlive descendant >>= (@?= True)
            scopedProbeGroupAlive leader >>= (@?= True)
            askChildGroupToStop group
            threadDelay 100000
            processAlive descendant >>= (@?= True)
            scopedProbeGroupAlive leader >>= (@?= True)
    , rowCase "a TERM-ignoring leader and descendant are gone when the scope returns" $
        withScopedPosixProbe $ \_ _ group leader descendant -> do
            askChildGroupToStop group
            threadDelay 100000
            processAlive leader >>= (@?= True)
            processAlive descendant >>= (@?= True)
            scopedProbeGroupAlive leader >>= (@?= True)
    ]
  where
    rowCase name action = conditionalCase ["EffectSpec", "scoped POSIX child groups"] posixOwnershipSupported name action $ do
        outcome <- try (processAlive 0) :: IO (Either IOException Bool)
        case outcome of
            Left failure -> ioeGetErrorString failure @?= "POSIX liveness probing is unavailable on Windows"
            Right value -> assertFailure ("expected unavailable POSIX liveness instrumentation, got " ++ show value)

withScopedPosixProbe :: (FilePath -> ProcessHandle -> ChildGroup -> Int -> Int -> IO ()) -> IO ()
withScopedPosixProbe = withScopedPosixProbeMode "fork-then-exit"

withScopedPosixProbeMode :: String -> (FilePath -> ProcessHandle -> ChildGroup -> Int -> Int -> IO ()) -> IO ()
withScopedPosixProbeMode mode use = withRunFixture $ \namespace executable path -> do
    observed <- newIORef ([], Nothing)
    let cleanup = do
            (known, group) <- readIORef observed
            published <- readScopedProbePids path
            killScopedProbe (known ++ maybe [] (\(leader, descendant) -> [leader, descendant]) published) group
        action = do
            withChildGroupProcess
                (proc executable (probeArguments [mode, path]))
                    { Process.cwd = Just (runWorkingDirectory namespace)
                    , env = Just (runEnvironment namespace)
                    , std_in = NoStream
                    , std_out = NoStream
                    , std_err = NoStream
                    , close_fds = True
                    }
                $ \_ _ _ child group -> do
                    identity <- getPid child >>= maybe (assertFailure "the acquired leader has no pid") pure
                    let leader = fromIntegral identity
                    writeIORef observed ([leader], Nothing)
                    actualGroup <- scopedProbeGroup leader
                    actualGroup @?= leader
                    writeIORef observed ([leader], Just actualGroup)
                    (publishedLeader, descendant) <- awaitScopedProbePids path
                    publishedLeader @?= leader
                    writeIORef observed ([leader, descendant], Just actualGroup)
                    scopedProbeGroup descendant >>= (@?= actualGroup)
                    processAlive leader >>= (@?= True)
                    processAlive descendant >>= (@?= True)
                    scopedProbeGroupAlive actualGroup >>= (@?= True)
                    use path child group leader descendant
            (processes, retainedGroup) <- readIORef observed
            forM_ processes $ \process -> awaitScopedProbeGone (processAlive process) ("process " ++ show process)
            forM_ retainedGroup $ \group -> awaitScopedProbeGone (scopedProbeGroupAlive group) ("group " ++ show group)
    completed <- bracket (pure ()) (const cleanup) $ \_ -> timeout (30 * 1000000) action
    completed @?= Just ()

readScopedProbePids :: FilePath -> IO (Maybe (Int, Int))
readScopedProbePids path = do
    exists <- doesFileExist path
    bytes <- if exists then ByteString.readFile path else pure ByteString.empty
    pure $
        if ByteString.null bytes || ByteString.last bytes /= 10
            then Nothing
            else case traverse readMaybe (words (Text.unpack (TextEncoding.decodeUtf8 bytes))) of
                Just [leader, descendant] | leader > 0 && descendant > 0 -> Just (leader, descendant)
                _ -> Nothing

awaitScopedProbePids :: FilePath -> IO (Int, Int)
awaitScopedProbePids path = go (200 :: Int)
  where
    go 0 = assertFailure "the scoped probe never published two complete pids"
    go remaining = do
        observed <- readScopedProbePids path
        case observed of
            Just processes -> pure processes
            Nothing -> threadDelay 25000 >> go (remaining - 1)

awaitScopedProbeGone :: IO Bool -> String -> IO ()
awaitScopedProbeGone alive subject = go (100 :: Int)
  where
    go remaining = do
        present <- alive
        if not present
            then pure ()
            else
                if remaining == 0
                    then assertFailure (subject ++ " survived scoped teardown")
                    else threadDelay 25000 >> go (remaining - 1)

scopedProbeGroup :: Int -> IO Int
scopedProbeGroupAlive :: Int -> IO Bool
killScopedProbe :: [Int] -> Maybe Int -> IO ()
#if defined(mingw32_HOST_OS)
scopedProbeGroup _ = ioError (userError "POSIX group observation is unavailable on Windows")
scopedProbeGroupAlive _ = ioError (userError "POSIX group observation is unavailable on Windows")
killScopedProbe _ _ = ioError (userError "POSIX group cleanup is unavailable on Windows")
#else
scopedProbeGroup process = fromIntegral <$> getProcessGroupIDOf (fromIntegral process)
scopedProbeGroupAlive group = do
    outcome <- try (signalProcessGroup nullSignal (fromIntegral group)) :: IO (Either IOException ())
    case outcome of
        Right () -> pure True
        Left failure | scopedGroupGone failure -> pure False
        Left failure -> ioError failure
killScopedProbe processes group = do
    forM_ group $ \identity -> signalIfPresent (signalProcessGroup sigKILL (fromIntegral identity))
    forM_ processes $ \identity -> signalIfPresent (signalProcess sigKILL (fromIntegral identity))
    forM_ processes $ \identity -> awaitScopedProbeGone (processAlive identity) ("cleanup process " ++ show identity)
    forM_ group $ \identity -> awaitScopedProbeGone (scopedProbeGroupAlive identity) ("cleanup group " ++ show identity)
  where
    signalIfPresent action = do
        outcome <- try action :: IO (Either IOException ())
        case outcome of
            Right () -> pure ()
            Left failure | scopedGroupGone failure -> pure ()
            Left failure -> ioError failure
#endif

#if !defined(mingw32_HOST_OS)
-- | Darwin answers @EPERM@ rather than @ESRCH@ for a group whose members have all exited.
scopedGroupGone :: IOException -> Bool
scopedGroupGone failure = isDoesNotExistError failure || (os == "darwin" && isPermissionError failure)
#endif

portableProcessCases :: [TestTree]
portableProcessCases =
    [ testCase "the native child group stop ends the launched process" $
        withRunFixture $ \namespace executable ready ->
            withChildGroupProcess
                (proc executable (probeArguments ["portable-wait", ready]))
                    { Process.cwd = Just (runWorkingDirectory namespace)
                    , env = Just (runEnvironment namespace)
                    , std_in = NoStream
                    , std_out = NoStream
                    , std_err = NoStream
                    , close_fds = True
                    }
                $ \_ _ _ child group -> do
                    awaitPidFile ready
                    askChildGroupToStop group
                    awaitChildGroupExit (10 * 1000000) group >>= (@?= True)
                    status <- waitForProcess child
                    assertBool "group stop ends the live child unsuccessfully" (status /= ExitSuccess)
    , testCase "output beyond the per-stream ceiling is refused" $
        withRunFixture $ \namespace executable _ ->
            runBoundedGrouped fixtureBounds namespace executable (probeArguments ["flood"]) >>= (@?= BoundedOutputLimit)
    , testCase "a missing executable is a launch failure" $
        withRunFixture $ \namespace executable _ -> do
            outcome <- runBoundedGrouped fixtureBounds namespace (runWorkingDirectory namespace </> "missing-executable") []
            case outcome of
                BoundedFailed _ -> pure ()
                other -> assertFailure ("expected spawn failure, got " ++ show other)
            missingDirectory <- runBoundedGrouped fixtureBounds namespace{runWorkingDirectory = runWorkingDirectory namespace </> "missing-directory"} executable (probeArguments ["cwd"])
            case missingDirectory of
                BoundedFailed _ -> pure ()
                other -> assertFailure ("expected cwd launch failure, got " ++ show other)
    , testCase "an empty bounded request signals EOF to the child" $
        withRunFixture $ \namespace executable _ -> do
            outcome <- runBoundedGrouped fixtureBounds namespace executable (probeArguments ["read-to-eof"])
            outcome @?= BoundedCompleted (CapturedRun ExitSuccess "" "")
    , testCase "an EOF-delimited request completes after every byte reaches the child" $
        withRunFixture $ \namespace executable _ -> do
            let request = ByteString.replicate (128 * 1024) 120
                bounds = fixtureBounds{boundOutputBytes = 256 * 1024}
            outcome <- runBoundedGroupedWithInput bounds namespace executable (probeArguments ["read-to-eof"]) request
            outcome @?= BoundedCompleted (CapturedRun ExitSuccess (replicate (128 * 1024) 'x') "")
    , testCase "an unread large request preserves the child's completed exit" $
        withRunFixture $ \namespace executable _ -> do
            outcome <- runBoundedGroupedWithInput fixtureBounds namespace executable (probeArguments ["exit-unread"]) (ByteString.replicate (256 * 1024) 120)
            outcome @?= BoundedCompleted (CapturedRun (ExitFailure 7) "" "")
    , testCase "readers start before a large request can block its writer" $
        withRunFixture $ \namespace executable _ -> do
            let bounds = fixtureBounds{boundOutputBytes = 512 * 1024}
            outcome <- runBoundedGroupedWithInput bounds namespace executable (probeArguments ["duplex"]) (ByteString.replicate (128 * 1024) 120)
            case outcome of
                BoundedCompleted run -> do
                    capturedExit run @?= ExitSuccess
                    capturedStdout run @?= replicate (128 * 1024) 'x'
                    capturedStderr run @?= show (128 * 1024 :: Int)
                other -> assertFailure ("duplex pipes failed: " ++ show other)
    , testCase "captured bytes decode as UTF-8 while the process locale is ASCII" $
        withRunFixture $ \namespace executable _ ->
            bracket getLocaleEncoding setLocaleEncoding $ \_ -> do
                mkTextEncoding "ASCII" >>= setLocaleEncoding
                outcome <- runCaptured executable (probeArguments ["invalid-utf8"]) ""
                outcome @?= Right (CapturedRun ExitSuccess (replicate 5 '\xfffd') "\xfffd")
                bounded <- runBoundedGrouped fixtureBounds namespace executable (probeArguments ["invalid-utf8"])
                bounded @?= BoundedCompleted (CapturedRun ExitSuccess (replicate 5 '\xfffd') "\xfffd")
    ]

awaitPidFile :: FilePath -> IO ()
awaitPidFile path = go (200 :: Int)
  where
    go 0 = assertFailure ("the child never published its pid: " ++ path)
    go remaining = do
        exists <- doesFileExist path
        ready <- if exists then fmap (not . ByteString.null) (ByteString.readFile path) else pure False
        if ready then pure () else threadDelay 25000 >> go (remaining - 1)

assertPidsGone :: FilePath -> IO ()
assertPidsGone path = do
    values <- words <$> readFile' path
    assertBool "the probe published at least one pid" (not (null values))
    processes <- traverse (maybe (assertFailure "invalid probe pid") pure . readMaybe) values
    forM_ processes (awaitGone (80 :: Int))
  where
    awaitGone remaining process = do
        alive <- processAlive process
        if not alive
            then pure ()
            else
                if remaining == 0
                    then assertFailure ("process survived group teardown: " ++ show process)
                    else threadDelay 25000 >> awaitGone (remaining - 1) process

processAlive :: Int -> IO Bool
#if defined(mingw32_HOST_OS)
processAlive _ = ioError (userError "POSIX liveness probing is unavailable on Windows")
#else
processAlive process = do
    observed <- try (signalProcess nullSignal (fromIntegral process)) :: IO (Either IOException ())
    case observed of
        Right () -> pure True
        Left failure | isDoesNotExistError failure -> pure False
        Left failure -> ioError failure
#endif

effectPolicyCases :: [TestTree]
effectPolicyCases =
    [ testCase "FailFast preserves the command failure and stops before remaining effects" $
        withPolicyFixture $ \environment events executable -> do
            let argv = probeArguments ["exit", "7", "out", "first diagnostic\nsecond"]
                effects = [ApplyGlobalWslWall ["wall"], RunHostCommand (selfCommand executable argv), ReleaseGlobalWslWall ["wall"]]
            outcome <- interpretHostEffects environment FailFast (resolvedConfig []) effects
            outcome @?= Left (EffectCommandFailed executable argv 7 "out" "first diagnostic\nsecond")
            events >>= (@?= ["acquire wall"])
    , testCase "BestEffort announces once and releases after a command refusal" $
        withPolicyFixture $ \environment events executable -> do
            let effects = [ApplyGlobalWslWall ["wall"], RunHostCommand (selfCommand executable (probeArguments ["exit", "7", "", "first diagnostic\r\nsecond"])), RunHostCommand (selfCommand executable (probeArguments ["exit", "0", "tail", ""])), ReleaseGlobalWslWall ["wall"]]
            interpretHostEffects environment (BestEffort "teardown") (resolvedConfig []) effects >>= (@?= Right ())
            events >>= (@?= ["acquire wall", "echo teardown\n", "echo   (skipped: first diagnostic)\n", "echo tail", "release wall"])
    , testCase "an unavailable described tool stops before remaining effects" $
        withPolicyFixture $ \environment events _ -> do
            interpretHostEffects environment FailFast (resolvedConfig []) [RunHostCommand (hostCommand Docker ["ps"]), ReleaseGlobalWslWall ["wall"]]
                >>= (@?= Left (EffectCommandUnavailable "docker" "docker not found on this host"))
            events >>= (@?= [])
    , testGroup
        "BestEffort skip reasons"
        [ testCase name $
            withPolicyFixture $ \environment events executable -> do
                interpretHostEffects environment (BestEffort "teardown") (resolvedConfig []) [RunHostCommand (selfCommand executable (probeArguments ["exit", "7", out, err]))] >>= (@?= Right ())
                events >>= (@?= ["echo teardown\n", "echo   (skipped: " ++ reason ++ ")\n"])
        | (name, out, err, reason) <- [("stdout fallback", "output first\r\nsecond", "", "output first"), ("exit fallback", "", "", "exit 7")]
        ]
    ]

withPolicyFixture :: (EffectEnvironment -> IO [String] -> FilePath -> IO ()) -> IO ()
withPolicyFixture use = do
    journal <- newIORef []
    executable <- getExecutablePath
    let record event = modifyIORef' journal (++ [event])
        environment = EffectEnvironment (record . ("acquire " ++) . unwords) (record . ("release " ++) . unwords) (record . ("echo " ++))
    use environment (readIORef journal) executable

scriptIgnoreCase :: IO ()
scriptIgnoreCase = withSystemTempDirectory "hostbootstrap-ignore-guard" $ \root -> do
    writeFile (root </> ".gitignore") "build/\ndemo/web/public/\n"
    writeFile (root </> "build") "#!/bin/sh\n"
    forM_ ["docker/public", "demo/web/public", "nested/build"] $ \directory -> do
        createDirectoryIfMissing True (root </> directory)
        writeFile (root </> directory </> "setup.sh") "true\n"
    trackedScriptFiles root >>= (@?= ["build", "docker/public/setup.sh"])
    withSystemTempDirectory "hostbootstrap-ignore-directory" $ \second -> do
        writeFile (second </> ".gitignore") "build/\ndemo/web/public/\n"
        createDirectoryIfMissing True (second </> "build")
        writeFile (second </> "build" </> "setup.sh") "true\n"
        trackedScriptFiles second >>= (@?= [])
