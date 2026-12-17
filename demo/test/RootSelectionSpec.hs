{- | The demo suite's two roots, and the guard that keeps every demo source on them.

The consumer root is the package directory the suite runs in, and the outer
checkout is the directory around it that holds the foundation. The cases here
select both from the live tree, run the selectors over the nested layout that a
consumer with documentation and plan trees of its own creates, hold each
selector to the file it names and each root type to a newtype of its own whose
constructor stays private, and refuse any demo source that selects a root by
documentation markers or hands a relative literal that climbs out of the package
to one of the filesystem readers the guard lists.
-}
module RootSelectionSpec (tests) where

import Control.Monad (forM_)
import Data.List (intercalate, isInfixOf, isPrefixOf)
import HostBootstrap.DocValidator (findRepoRoot)
import HostBootstrapDemo.Commands (repoRootOfProjectRoot)
import NestedLayout (InnerDocumentation (..), NestedLayout (..), withAloneConsumer, withRoleLayout, writeText)
import RootSelection (
    ConsumerRoot,
    RootRefusal (..),
    consumerMarker,
    consumerPath,
    outerMarker,
    outerPath,
    renderRootRefusal,
    requireConsumerRoot,
    requireOuterCheckout,
    selectConsumerRoot,
    selectOuterCheckout,
 )
import SourceGuard (countHaskellIdentifier, countHaskellTokenSequence, haskellTokens, readHaskellSources)
import System.Directory (canonicalizePath, doesFileExist, getCurrentDirectory, removeDirectoryRecursive, removeFile)
import System.FilePath (addTrailingPathSeparator, dropTrailingPathSeparator, joinPath, makeRelative, splitDirectories, takeDirectory, (</>))
import System.IO (readFile')
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (Assertion, assertBool, assertEqual, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
    testGroup
        "root selection"
        [ testCase "the consumer root is the package directory the suite runs in" consumerRootIsWorkingDirectory
        , testCase "the outer checkout is the consumer's parent and holds the foundation package" outerCheckoutIsConsumerParent
        , testCase "marker-only selection from a nested consumer lands on the consumer, and the selectors do not" markerOnlySelectionDiffersFromSelectors
        , testCase "each selector refuses a directory that is not its root" selectorsRefuseOtherDirectories
        , testCase "the outer checkout is the consumer's parent when that parent holds the foundation package, and only then" outerCheckoutNeedsItsFoundation
        , testCase "a directory is selected by what it is, however its path is spelled" spellingDoesNotChangeSelection
        , testCase "a root is held only through its selector" rootsAreHeldOnlyThroughSelectors
        , testCase "no demo source selects a root by documentation markers or reads above its package by relative literal" demoSourcesStayOnTheirRoots
        ]

consumerRootIsWorkingDirectory :: Assertion
consumerRootIsWorkingDirectory = do
    root <- requireConsumerRoot
    marked <- doesFileExist (consumerPath root [consumerMarker])
    assertBool ("the consumer root holds no " ++ consumerMarker) marked
    cwd <- getCurrentDirectory >>= canonicalizePath
    consumerPath root [] @?= dropTrailingPathSeparator cwd

outerCheckoutIsConsumerParent :: Assertion
outerCheckoutIsConsumerParent = do
    consumer <- requireConsumerRoot
    outer <- requireOuterCheckout
    marked <- doesFileExist (outerPath outer outerMarker)
    assertBool ("the outer checkout holds no " ++ joinPath outerMarker) marked
    outerPath outer [] @?= takeDirectory (consumerPath consumer [])
    outerPath outer [] @?= repoRootOfProjectRoot (consumerPath consumer [])

markerOnlySelectionDiffersFromSelectors :: Assertion
markerOnlySelectionDiffersFromSelectors = do
    withRoleLayout InnerLacksDocumentation barePackageSitsUnderTheCheckoutMarkers
    withRoleLayout InnerHasDocumentation ownTreesMakeTheNearestMarkersItsOwn
    withAloneConsumer aloneConsumerSelectsItself

-- | With no trees of its own the consumer sits under the checkout's markers, which is why marker-only selection worked.
barePackageSitsUnderTheCheckoutMarkers :: NestedLayout -> Assertion
barePackageSitsUnderTheCheckoutMarkers layout = do
    findRepoRoot (layoutInner layout) >>= (@?= Just (layoutOuter layout))
    selectionsAt (layoutInner layout) >>= (@?= (Right (layoutInner layout), Right (layoutOuter layout)))

-- | Once it carries both trees the nearest markers are its own, and a foundation read through them lands where no foundation is.
ownTreesMakeTheNearestMarkersItsOwn :: NestedLayout -> Assertion
ownTreesMakeTheNearestMarkersItsOwn layout = do
    findRepoRoot (layoutInner layout) >>= (@?= Just (layoutInner layout))
    foundation <- doesFileExist (layoutInner layout </> joinPath outerMarker)
    assertBool "the consumer holds the foundation package" (not foundation)
    selectionsAt (layoutInner layout) >>= (@?= (Right (layoutInner layout), Right (layoutOuter layout)))

-- | A consumer with nothing around it selects itself, and there is no outer checkout to select.
aloneConsumerSelectsItself :: FilePath -> Assertion
aloneConsumerSelectsItself consumer = do
    findRepoRoot consumer >>= (@?= Just consumer)
    selectionsAt consumer >>= (@?= (Right consumer, Left (NoOuterCheckout (takeDirectory consumer))))

selectorsRefuseOtherDirectories :: Assertion
selectorsRefuseOtherDirectories = do
    withRoleLayout InnerHasDocumentation checkoutAndInnerDirectoryAreNotConsumers
    withAloneConsumer surroundingDirectoryIsNeitherRoot
    refusalsNameWhatTheyExamined

checkoutAndInnerDirectoryAreNotConsumers :: NestedLayout -> Assertion
checkoutAndInnerDirectoryAreNotConsumers layout = do
    let outer = layoutOuter layout
        documentation = layoutInner layout </> "documents"
    -- The checkout holds both documentation trees and still is not the consumer.
    selectConsumerRoot outer >>= (@?= Left (NotConsumerRoot outer))
    -- No selector walks upward: a directory inside the consumer is not the consumer.
    selectConsumerRoot documentation >>= (@?= Left (NotConsumerRoot documentation))

surroundingDirectoryIsNeitherRoot :: FilePath -> Assertion
surroundingDirectoryIsNeitherRoot consumer = do
    let surrounding = takeDirectory consumer
    selectConsumerRoot surrounding >>= (@?= Left (NotConsumerRoot surrounding))
    root <- consumerAt consumer
    selectOuterCheckout root >>= (@?= Left (NoOuterCheckout surrounding))

-- | A refusal names the directory it examined and the file it found missing.
refusalsNameWhatTheyExamined :: Assertion
refusalsNameWhatTheyExamined = do
    let refusedConsumer = renderRootRefusal (NotConsumerRoot "candidate-root")
        refusedOuter = renderRootRefusal (NoOuterCheckout "candidate-root")
    assertBool "the consumer refusal does not name the directory" ("candidate-root" `isInfixOf` refusedConsumer)
    assertBool "the consumer refusal does not name the marker file" (consumerMarker `isInfixOf` refusedConsumer)
    assertBool "the outer refusal does not name the directory" ("candidate-root" `isInfixOf` refusedOuter)
    assertBool "the outer refusal does not name the marker file" (joinPath outerMarker `isInfixOf` refusedOuter)

outerCheckoutNeedsItsFoundation :: Assertion
outerCheckoutNeedsItsFoundation = do
    withRoleLayout InnerHasDocumentation parentWithoutFoundationIsNoCheckout
    withRoleLayout InnerLacksDocumentation parentWithoutTreesIsTheCheckout
    withRoleLayout InnerLacksDocumentation belowANonCheckoutThereIsNone

-- | A parent that holds both documentation trees and no foundation package is not the outer checkout.
parentWithoutFoundationIsNoCheckout :: NestedLayout -> Assertion
parentWithoutFoundationIsNoCheckout layout = do
    removeFile (layoutOuter layout </> joinPath outerMarker)
    selectionsAt (layoutInner layout) >>= (@?= (Right (layoutInner layout), Left (NoOuterCheckout (layoutOuter layout))))

-- | A parent that holds the foundation package and no documentation tree is the outer checkout.
parentWithoutTreesIsTheCheckout :: NestedLayout -> Assertion
parentWithoutTreesIsTheCheckout layout = do
    forM_ ["documents", "DEVELOPMENT_PLAN"] $ \name -> removeDirectoryRecursive (layoutOuter layout </> name)
    selectionsAt (layoutInner layout) >>= (@?= (Right (layoutInner layout), Right (layoutOuter layout)))

-- | No selector walks upward: below a directory that is not the checkout there is none, whatever sits above it.
belowANonCheckoutThereIsNone :: NestedLayout -> Assertion
belowANonCheckoutThereIsNone layout = do
    let nested = layoutInner layout </> "nested"
    writeText (nested </> consumerMarker) ""
    selectionsAt nested >>= (@?= (Right nested, Left (NoOuterCheckout (layoutInner layout))))

spellingDoesNotChangeSelection :: Assertion
spellingDoesNotChangeSelection =
    withRoleLayout InnerLacksDocumentation $ \layout -> do
        let spelled = addTrailingPathSeparator (layoutInner layout </> ".." </> "demo")
        selectionsAt spelled >>= (@?= (Right (layoutInner layout), Right (layoutOuter layout)))

rootsAreHeldOnlyThroughSelectors :: Assertion
rootsAreHeldOnlyThroughSelectors = do
    exportExtractorReadsCode
    root <- requireConsumerRoot
    source <- readFile' (consumerPath root ["test", "RootSelection.hs"])
    -- A root type exported with its constructor, or declared as an alias of the other, would let a test forge a root from a string.
    forM_ ["ConsumerRoot", "OuterCheckout"] (assertRootTypeIsOpaque source)

-- | The extractor reads an export list the way the guards read a source: a comment is no part of it.
exportExtractorReadsCode :: Assertion
exportExtractorReadsCode = do
    assertBool "a constructor export is not seen" (["T", "("] `isInfixOf` exportTokens "module M (T (..), f) where\n")
    assertBool "a bare export reads as a constructor export" (not (["T", "("] `isInfixOf` exportTokens "module M (T, f) where\n"))
    assertBool "a comment reads as a constructor export" (not (["T", "("] `isInfixOf` exportTokens "module M (T, -- T (..)\n f) where\n"))

assertRootTypeIsOpaque :: String -> String -> Assertion
assertRootTypeIsOpaque source name = do
    assertBool (name ++ " is not exported") (name `elem` exportTokens source)
    assertBool (name ++ " is exported with its constructor") (not ([name, "("] `isInfixOf` exportTokens source))
    countHaskellTokenSequence ["newtype", name, "="] source @?= 1

demoSourcesStayOnTheirRoots :: Assertion
demoSourcesStayOnTheirRoots = do
    guardsReadCodeOnly
    root <- requireConsumerRoot
    sources <- concat <$> traverse (\segment -> readHaskellSources (consumerPath root [segment])) ["app", "src", "test"]
    -- A guard that enumerated the wrong directories would assert nothing.
    let relative = relativeSource root
    forM_ ["app", "src", "test"] $ \segment ->
        assertBool ("the guard read no source under " ++ segment) (any ((segment ++ "/") `isPrefixOf`) (map (relative . fst) sources))
    -- Only this module names the nearest-marker selector, because the fixture above compares against it.
    let markers = map relative (markerSelectors sources)
        climbs = [(relative path, literal) | (path, literal) <- parentReads sources]
    (markers, climbs) @?= (["test/RootSelectionSpec.hs"], [])

-- | The guards read what the lexer reads: code, never a comment or the contents of a string literal.
guardsReadCodeOnly :: Assertion
guardsReadCodeOnly = do
    expectSelectors "a call" "main = do\n    root <- findRepoRoot cwd\n    pure root\n" ["Fixture.hs"]
    expectSelectors "a qualified call" "main = Validator.findRepoRoot cwd\n" ["Fixture.hs"]
    expectSelectors "a comment" "-- root <- findRepoRoot cwd\nmain = pure ()\n" []
    expectSelectors "a block comment" "{- findRepoRoot cwd -}\nmain = pure ()\n" []
    expectSelectors "a string literal" "name = \"findRepoRoot\"\n" []
    expectSelectors "a longer name" "main = findRepoRootFor cwd\n" []
    expectReads "a relative file read" "main = readFile \"../core/x\"\n" ["\"../core/x\""]
    expectReads "a parenthesized read" "main = readFile (\"../core\" ++ \"/x\")\n" ["\"../core\""]
    expectReads "a strict read" "main = readFile' \"../core/x\"\n" ["\"../core/x\""]
    expectReads "a read after an application operator" "main = readFile $ \"../core/x\"\n" ["\"../core/x\""]
    expectReads "a probe of the parent directory" "main = doesDirectoryExist \"..\"\n" ["\"..\""]
    expectReads "a handle open" "main = withFile \"../core/x\" ReadMode hGetContents\n" ["\"../core/x\""]
    expectReads "a file probe" "main = doesFileExist \"../core/x\"\n" ["\"../core/x\""]
    expectReads "a directory listing" "main = listDirectory \"..\"\n" ["\"..\""]
    expectReads "a directory contents listing" "main = getDirectoryContents \"..\"\n" ["\"..\""]
    expectReads "a source scan above the package" "main = readHaskellSources \"../core\"\n" ["\"../core\""]
    expectReads "a source listing above the package" "main = listHaskellSources \"..\"\n" ["\"..\""]
    expectReads "a comment" "-- readFile \"../core/x\"\nmain = pure ()\n" []
    expectReads "a string literal" "text = \"readFile \\\"../core/x\\\"\"\n" []
    expectReads "a content needle" "ok = \"../core/x\" `isInfixOf` project\n" []
    expectReads "a package-relative read" "main = readFile \"src/x\"\n" []
    expectReads "a package-relative source scan" "main = readHaskellSources \"src\"\n" []
    expectReads "a name that only starts with two dots" "main = readFile \"..x\"\n" []
    expectReads "a path built from root segments" "main = readFile (outerPath outer [\"core\", \"x\"])\n" []
    expectReads "a read of a bound path" "main = readFile path\n" []
  where
    expectSelectors label source expected =
        assertEqual label expected (markerSelectors [("Fixture.hs", source)])
    expectReads label source expected =
        assertEqual label expected (map snd (parentReads [("Fixture.hs", source)]))

-- | The consumer root of a directory that holds the consumer's package description. A refusal fails the case.
consumerAt :: FilePath -> IO ConsumerRoot
consumerAt directory = selectConsumerRoot directory >>= either (assertFailure . renderRootRefusal) pure

{- | What the selectors answer from a directory, as plain paths: the consumer root it is, and the outer checkout that
root sits in.
-}
selectionsAt :: FilePath -> IO (Either RootRefusal FilePath, Either RootRefusal FilePath)
selectionsAt directory = do
    consumer <- selectConsumerRoot directory
    outer <- either (pure . Left) selectOuterCheckout consumer
    pure (fmap (\root -> consumerPath root []) consumer, fmap (\root -> outerPath root []) outer)

-- | A source path below the consumer root, written with forward slashes whatever the platform's separator.
relativeSource :: ConsumerRoot -> FilePath -> String
relativeSource root = intercalate "/" . splitDirectories . makeRelative (consumerPath root [])

{- | The tokens between a module's opening parenthesis and the @where@ that follows its export list, comments removed.

A module with no export list has none.
-}
exportTokens :: String -> [String]
exportTokens source =
    case break (== "module") (haskellTokens source) of
        (_, _ : _ : "(" : rest) -> takeWhile (/= "where") rest
        _ -> []

{- | The sources that select a root by documentation markers.

The shape is any use of 'findRepoRoot', which answers with the nearest directory
that holds both a documentation tree and a plan tree. A consumer that carries
trees of its own is that directory, so a selection through it never reaches the
checkout around the consumer.
-}
markerSelectors :: [(FilePath, String)] -> [FilePath]
markerSelectors sources = [path | (path, text) <- sources, countHaskellIdentifier "findRepoRoot" text > 0]

{- | The reads of a source that name a relative literal climbing out of the package, each with its path and literal.

A call of one of the listed filesystem readers whose first argument is a string
literal that is the parent directory or starts with it. Such a read depends on
the directory the suite happens to run in and on what sits above it, and a root
is chosen by a selector instead.
-}
parentReads :: [(FilePath, String)] -> [(FilePath, String)]
parentReads sources = [(path, literal) | (path, text) <- sources, literal <- climbingLiterals (haskellTokens text)]

climbingLiterals :: [String] -> [String]
climbingLiterals tokens = case tokens of
    [] -> []
    token : rest
        | token `elem` filesystemReaders
        , argument : _ <- dropWhile (`elem` ["(", "$"]) rest
        , Just content <- stringContent argument
        , content == ".." || "../" `isPrefixOf` content ->
            argument : climbingLiterals rest
        | otherwise -> climbingLiterals rest

{- | The functions that take the file or directory they look at as their first argument: the standard readers and probes,
and the two source scans of this suite.

The list is closed. A read through a function that is not named here is not seen, so a new way to look at the
filesystem is added here together with a self-test of the guard case.
-}
filesystemReaders :: [String]
filesystemReaders =
    [ "readFile"
    , "readFile'"
    , "doesFileExist"
    , "doesDirectoryExist"
    , "listDirectory"
    , "getDirectoryContents"
    , "withFile"
    , "readHaskellSources"
    , "listHaskellSources"
    ]

-- | The characters between the quotation marks of a string-literal lexeme, and nothing for any other lexeme.
stringContent :: String -> Maybe String
stringContent lexeme = case lexeme of
    '"' : rest -> case reverse rest of
        '"' : content -> Just (reverse content)
        _ -> Nothing
    _ -> Nothing
