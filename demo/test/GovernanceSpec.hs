{- | The demo's own governance, held beside its application.

The demo carries a documentation tree, a development plan and a profile of its
own, and the common documentation release checks them from the demo's root with
no binary, service or build. The cases here run that check on the live tree, on a
copy that stands alone, and on copies broken one input at a time. Each broken copy
is paired with the healthy copy it came from, and the demo's root and the
checkout around it are checked separately, so a finding belongs to the root that
carries the broken input and to no other.
-}
module GovernanceSpec (tests) where

import Control.Exception (try)
import Control.Monad (filterM, forM_)
import qualified Data.ByteString as ByteString
import qualified Data.ByteString.Char8 as Char8
import Data.List (isInfixOf, isPrefixOf, nub)
import HostBootstrap.Quality.Documentation (renderFinding, validateGovernance)
import HostBootstrap.Quality.Policy (ProjectProfile (..), Rule (..), SourceScope (..), loadProfile)
import NestedLayout (
    NestedLayout (..),
    appendText,
    changeOnce,
    truncateBefore,
    withGovernedLayout,
    withRelocated,
    writeText,
 )
import RootSelection (ConsumerRoot, consumerPath, requireConsumerRoot)
import System.Directory (doesPathExist)
import System.FilePath (splitDirectories, (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (Assertion, HUnitFailure (..), assertBool, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
    testGroup
        "demo governance"
        [ testCase "the demo's governed tree passes the common release at the consumer root" governedTreePasses
        , testCase "the governed prefix validates alone in a clean workspace and ignores an unbuildable component" prefixValidatesAlone
        , testCase "a broken demo link fails at the demo owner and leaves the outer checkout green" brokenLinkFailsAtDemoOwner
        , droppedBroadCategoryIsRefused
        , unknownOverlayKeyIsRefused
        , nonAdditiveRuleIsRefused
        , validationSectionIsEnforced
        , testCase "the demo's overlay keeps its strengthening and its declared scopes exist" overlayKeepsItsStrengthening
        , testCase "a link that leaves the consumer passes in place and fails in a relocated copy" outwardLinkFailsWhenRelocated
        , testCase "an edit that does not find exactly one place refuses and leaves the file as it was" refusedEditsLeaveTheFile
        ]

governedTreePasses :: Assertion
governedTreePasses = do
    root <- requireConsumerRoot
    findingsAt (consumerPath root []) >>= (@?= [])

prefixValidatesAlone :: Assertion
prefixValidatesAlone = do
    root <- requireConsumerRoot
    withRelocated root unbuildableApplicationIsIgnored

unbuildableApplicationIsIgnored :: FilePath -> Assertion
unbuildableApplicationIsIgnored consumer = do
    findingsAt consumer >>= (@?= [])
    -- An application that cannot build is not an input of the documentation check.
    writeText (consumer </> "hostbootstrap-demo.cabal") "this Cabal stanza is invalid\n"
    writeText (consumer </> "src" </> "Broken.hs") "module Broken where\nbroken = = =\n"
    findingsAt consumer >>= (@?= [])

brokenLinkFailsAtDemoOwner :: Assertion
brokenLinkFailsAtDemoOwner = withGoverned linkBreaksOneRootAtATime

linkBreaksOneRootAtATime :: NestedLayout -> Assertion
linkBreaksOneRootAtATime layout = do
    let inner = layoutInner layout
        outer = layoutOuter layout
        operations = "documents" </> "operations" </> "demo_operations.md"
        unresolved = ["[docs.relative-link] " ++ operations ++ ": unresolved relative link: ../architecture/demo_service_gone.md"]
        redirect from to directory = changeOnce (directory </> operations) ("(" ++ from ++ ")") ("(" ++ to ++ ")")
    assertHealthy layout
    redirect "../architecture/demo_service.md" "../architecture/demo_service_gone.md" inner
    findingsAt inner >>= (@?= unresolved)
    findingsAt outer >>= (@?= [])
    -- Restoring the input repairs the demo, and nothing else moved.
    redirect "../architecture/demo_service_gone.md" "../architecture/demo_service.md" inner
    findingsAt inner >>= (@?= [])
    -- The same input broken in the checkout alone fails the checkout the same way and leaves the demo green.
    redirect "../architecture/demo_service.md" "../architecture/demo_service_gone.md" outer
    findingsAt outer >>= (@?= unresolved)
    findingsAt inner >>= (@?= [])

-- | The overlay stops naming the architecture broad category, which the common release refuses.
droppedBroadCategoryIsRefused :: TestTree
droppedBroadCategoryIsRefused =
    controlled
        "an overlay that drops the architecture broad category is refused at the demo owner"
        (\inner -> changeOnce (inner </> profilePath) "broad_categories: [architecture]" "broad_categories: []")
        (@?= ["[policy.profile] quality/profile.yaml: architecture is a broad category when declared"])

-- | The overlay gains a key the common release does not know.
unknownOverlayKeyIsRefused :: TestTree
unknownOverlayKeyIsRefused =
    controlled
        "an overlay with an unknown key is refused at the demo owner"
        (\inner -> appendText (inner </> profilePath) "\ndisabled_rules: [plan.dependency-order]\n")
        (profileRefusal "unknown keys")

-- | The overlay enables a local rule that is not additive.
nonAdditiveRuleIsRefused :: TestTree
nonAdditiveRuleIsRefused =
    controlled
        "an overlay enabling a non-additive rule is refused at the demo owner"
        (\inner -> changeOnce (inner </> profilePath) "local_rules: [local.require-validation-section]" "local_rules: [docs.relative-link]")
        (profileRefusal "unknown or non-additive local rule docs.relative-link")

-- | The architecture page loses its Validation section, which the demo's additive rule requires.
validationSectionIsEnforced :: TestTree
validationSectionIsEnforced =
    controlled
        "the local Validation-section rule is enforced by the demo's overlay"
        (\inner -> truncateBefore (inner </> architecturePage) "\n## Validation\n")
        (@?= ["[local.require-validation-section] " ++ architecturePage ++ ": broad doctrine must include a nonempty Validation section"])

overlayKeepsItsStrengthening :: Assertion
overlayKeepsItsStrengthening = do
    root <- requireConsumerRoot
    profile <- profileAt (consumerPath root [])
    overlayWeaknesses profile @?= []
    undeclaredScopePaths root profile >>= (@?= [])
    emptyScopes profile @?= []
    -- The guards report a scope that was emptied and the weakening of a profile that was never refused.
    emptyScopes profile{profileSource = (profileSource profile){scopeCorpus = []}} @?= ["corpus"]
    overlayWeaknesses profile{profileLocalRules = []} @?= [validationWeakness]
    withRelocated root weakenedOverlayIsReported

weakenedOverlayIsReported :: FilePath -> Assertion
weakenedOverlayIsReported consumer = do
    changeOnce (consumer </> profilePath) "local_rules: [local.require-validation-section]" "local_rules: []"
    findingsAt consumer >>= (@?= [])
    profileAt consumer >>= (@?= [validationWeakness]) . overlayWeaknesses

outwardLinkFailsWhenRelocated :: Assertion
outwardLinkFailsWhenRelocated = do
    root <- requireConsumerRoot
    let readme = "documents" </> "README.md"
        outward = "\n[outer](../../README.md)\n"
    withGovernedLayout root $ \layout -> do
        assertHealthy layout
        appendText (layoutInner layout </> readme) outward
        -- The checkout around the consumer has a README of its own, so the link resolves in place.
        findingsAt (layoutInner layout) >>= (@?= [])
    withRelocated root $ \consumer -> do
        appendText (consumer </> readme) outward
        findingsAt consumer >>= (@?= ["[docs.relative-link] " ++ readme ++ ": unresolved relative link: ../../README.md"])

refusedEditsLeaveTheFile :: Assertion
refusedEditsLeaveTheFile = withSystemTempDirectory "hostbootstrap-edit-refusal" assertEditRefusals

-- | Edits that cannot find exactly one place fail the case with their reason, and each leaves the page as it was.
assertEditRefusals :: FilePath -> Assertion
assertEditRefusals directory = do
    writeText page content
    forM_ refusals assertRefusedAndUnchanged
    -- The one place that exists is edited, which is what every control relies on.
    changeOnce page "beta" "gamma"
    ByteString.readFile page >>= (@?= Char8.pack "alpha\ngamma\nalpha\n")
  where
    page = directory </> "page.md"
    content = "alpha\nbeta\nalpha\n"
    refusals =
        [ ("a text that is absent", changeOnce page "gamma" "delta", "holds 0 occurrences")
        , ("a text that occurs twice", changeOnce page "alpha" "delta", "holds 2 occurrences")
        , ("an empty text", changeOnce page "" "delta", "the text to find is empty")
        , ("a heading that is absent", truncateBefore page "gamma", "holds 0 occurrences")
        , ("a heading that occurs twice", truncateBefore page "alpha", "holds 2 occurrences")
        ]
    assertRefusedAndUnchanged (label, edit, reason) = do
        message <- failureMessage edit
        case message of
            Nothing -> assertFailure (label ++ " was edited and not refused")
            Just refusal -> assertBool (label ++ " was refused for another reason: " ++ refusal) (reason `isInfixOf` refusal)
        ByteString.readFile page >>= (@?= Char8.pack content)

-- | What the common release reports at a root, one rendered line for each finding.
findingsAt :: FilePath -> IO [String]
findingsAt directory = map renderFinding <$> validateGovernance directory

{- | The message of the case failure that an action raises, and nothing when the action completes.

The edit helpers refuse by failing the case, so the control that holds a refusal catches that one exception.
-}
failureMessage :: IO () -> IO (Maybe String)
failureMessage action = either (\(HUnitFailure _ message) -> Just message) (const Nothing) <$> try action

-- | Run an action over a governed layout built from the live consumer.
withGoverned :: (NestedLayout -> IO a) -> IO a
withGoverned action = requireConsumerRoot >>= \root -> withGovernedLayout root action

{- | The healthy sibling of every control: before any input is touched, both roots of the layout pass, so a finding that
follows an edit can only come from the edit.
-}
assertHealthy :: NestedLayout -> IO ()
assertHealthy layout = do
    findingsAt (layoutInner layout) >>= (@?= [])
    findingsAt (layoutOuter layout) >>= (@?= [])

{- | A control: break one input of the demo's copy and the demo reports what the expectation names, while the checkout
around it, which holds the same files unbroken, stays green.
-}
controlled :: String -> (FilePath -> IO ()) -> ([String] -> IO ()) -> TestTree
controlled label breakInput expected = testCase label (withGoverned control)
  where
    control layout = do
        assertHealthy layout
        breakInput (layoutInner layout)
        findingsAt (layoutInner layout) >>= expected
        findingsAt (layoutOuter layout) >>= (@?= [])

{- | Exactly one finding, a refusal of the profile that holds a text. The YAML decoder wraps its message, so the text is
searched for and not compared.
-}
profileRefusal :: String -> [String] -> IO ()
profileRefusal fragment findings = case findings of
    [finding] ->
        assertBool
            ("the profile refusal does not hold " ++ show fragment ++ ": " ++ finding)
            ("[policy.profile] quality/profile.yaml:" `isPrefixOf` finding && fragment `isInfixOf` finding)
    _ -> assertFailure ("expected one profile refusal holding " ++ show fragment ++ ", found " ++ show findings)

-- | The overlay that declares the demo's release, topics, source scope and additive rule, relative to a root.
profilePath :: FilePath
profilePath = "quality" </> "profile.yaml"

-- | The one architecture page of the demo, relative to a root, which the additive rule holds to a Validation section.
architecturePage :: FilePath
architecturePage = "documents" </> "architecture" </> "demo_service.md"

-- | The profile a root declares. A refusal fails the case with the refusals it holds.
profileAt :: FilePath -> IO ProjectProfile
profileAt directory = loadProfile directory >>= either (assertFailure . unlines) pure

-- | The text that reports a profile which no longer requires the Validation section.
validationWeakness :: String
validationWeakness = "the overlay does not require a Validation section on broad doctrine"

{- | What a profile gives up that the common release does not refuse.

The release rejects an overlay that is unknown, disables a rule or drops the
broad category. An overlay that stops enabling its additive rule is still a valid
profile, so the demo states that strengthening itself.
-}
overlayWeaknesses :: ProjectProfile -> [String]
overlayWeaknesses profile =
    [validationWeakness | RequireValidationSection `notElem` profileLocalRules profile]

{- | The source scopes a profile declares and leaves empty, which makes every check over them read nothing and pass.

The demo has no Python component, so its Python test scope is the one scope that is empty by design.
-}
emptyScopes :: ProjectProfile -> [String]
emptyScopes profile = [name | (name, paths) <- named, null paths]
  where
    scope = profileSource profile
    named =
        [ ("corpus", scopeCorpus scope)
        , ("drift", scopeDrift scope)
        , ("production", scopeProduction scope)
        , ("haskell_tests", scopeHaskellTests scope)
        , ("cabal", scopeCabal scope)
        ]

{- | The paths a profile declares as source scope that the consumer root does not hold.

A scope that names a directory the demo does not have would make every source check
over it read nothing and pass.
-}
undeclaredScopePaths :: ConsumerRoot -> ProjectProfile -> IO [FilePath]
undeclaredScopePaths root profile =
    filterM (fmap not . doesPathExist . consumerPath root . splitDirectories) (nub declared)
  where
    scope = profileSource profile
    declared =
        concat
            [ scopeCorpus scope
            , scopeDrift scope
            , scopeProduction scope
            , scopeHaskellTests scope
            , scopePythonTests scope
            , scopeCabal scope
            ]
