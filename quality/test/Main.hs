module Main (main) where

import Control.Monad (forM_)
import Data.List (isInfixOf)
import DocValidatorSpec (controls)
import GHC.IO.Encoding (setLocaleEncoding, utf8)
import HostBootstrap.Quality.Documentation (renderFinding, validateGovernance)
import Paths_hostbootstrap_quality (getDataFileName)
import QualificationSpec (copyTree, dependencyCaseName)
import qualified QualificationSpec
import qualified ScopeSpec
import System.Directory (
    copyFile,
    createDirectoryIfMissing,
    makeAbsolute,
 )
import System.Environment (getArgs, withArgs)
import System.Exit (die)
import System.FilePath (takeDirectory, (</>))
import System.IO (readFile')
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty (TestTree, defaultMain, testGroup)
import Test.Tasty.HUnit (assertBool, testCase, (@?=))

main :: IO ()
main = do
    setLocaleEncoding utf8
    arguments <- getArgs
    (root, tastyArguments) <- case arguments of
        "--root" : directory : rest | not (null directory) -> pure (directory, rest)
        "--root" : _ -> die "Expected --root <checkout-root>"
        _ -> pure ("..", arguments)
    checkout <- makeAbsolute root
    let cases =
            [ testCase "the authored foundation and clean prefix agree" (prefixCase checkout)
            , testCase "a consumer prefix ignores an unbuildable later component" consumerCase
            , testCase "a missing root is refused with a useful diagnostic" missingRootCase
            , testCase "root entry metadata uses the governed status" rootMetadataCase
            , testCase dependencyCaseName dependencyCase
            , testCase "dependencies cannot address an acceptance phase" acceptanceCase
            , profileCases
            , ScopeSpec.tests
            , controls
            ]
    withArgs tastyArguments . defaultMain $
        testGroup "Governance controls" (cases ++ [QualificationSpec.tests checkout cases])

prefixCase :: FilePath -> IO ()
prefixCase checkout = withSystemTempDirectory "hb-governance-prefix" (verifyCleanPrefix checkout)

verifyCleanPrefix :: FilePath -> FilePath -> IO ()
verifyCleanPrefix checkout prefix = do
    forM_ ["README.md", "AGENTS.md", "CLAUDE.md", "LICENSE", ".editorconfig", ".gitattributes", "documents", "DEVELOPMENT_PLAN", profilePath] $
        copyTree checkout prefix
    actual <- validateGovernance checkout
    actual @?= []
    validateGovernance prefix >>= (@?= actual)
    addBrokenComponent prefix
    validateGovernance prefix >>= (@?= actual)

consumerCase :: IO ()
consumerCase = withConsumer $ \root -> do
    before <- validateGovernance root
    before @?= []
    addBrokenComponent root
    validateGovernance root >>= (@?= before)

profilePath :: FilePath
profilePath = "quality/profile.yaml"

withConsumer :: (FilePath -> IO a) -> IO a
withConsumer action = withSystemTempDirectory "hb-governance-consumer" (prepareConsumerFixture action)

prepareConsumerFixture :: (FilePath -> IO a) -> FilePath -> IO a
prepareConsumerFixture action root = do
    writeFixture
        root
        "README.md"
        [ "# Example project"
        , "**Status**: Governed orientation document"
        , "**Supersedes**: N/A"
        , "**Canonical homes**: [Documentation](documents/README.md), [Plan](DEVELOPMENT_PLAN/README.md)"
        , "> **Purpose**: Provide the project entry point."
        ]
    forM_ ["AGENTS.md", "CLAUDE.md"] $ \path ->
        writeFixture
            root
            path
            [ "# Project instructions"
            , "**Status**: Governed entry document"
            , "**Supersedes**: N/A"
            , "**Canonical homes**: [Documentation](documents/README.md), [Plan](DEVELOPMENT_PLAN/README.md)"
            , "> **Purpose**: Identify the governed files."
            ]
    writeFixture
        root
        "documents/README.md"
        [ "# Example documentation"
        , "**Status**: Supporting reference"
        , "**Supersedes**: N/A"
        , "**Referenced by**: [Project](../README.md)"
        , "> **Purpose**: Define the service design."
        ]
    writeFixture
        root
        "documents/documentation_standards.md"
        [ "# Local documentation standard"
        , "**Status**: Authoritative source"
        , "**Supersedes**: N/A"
        , "**Referenced by**: [Project](../README.md)"
        , "**Policy release**: 0.1.0.0"
        , "> **Purpose**: Adopt the documentation standard."
        ]
    writeFixture root "documents/architecture/service.md" serviceDocument
    writeFixture
        root
        "DEVELOPMENT_PLAN/README.md"
        [ "# Development plan"
        , "## Current Phase Status"
        , "| # | Phase | Status | Substrate | Open |"
        , "| --- | --- | --- | --- | --- |"
        , "| 0 | [Governance](phase-0-governance.md) | Planned | none | — |"
        ]
    writeFixture
        root
        "DEVELOPMENT_PLAN/development_plan_standards.md"
        [ "# Local development plan standard"
        , "**Policy release**: 0.1.0.0"
        , "## Example project contracts"
        , "### K. Documentation"
        , "**Owning phase**: [Governance](phase-0-governance.md)"
        ]
    writeFixture
        root
        "DEVELOPMENT_PLAN/phase-0-governance.md"
        [ "# Phase 0 — Governance"
        , "**Status**: Planned"
        , "**Depends on**: nothing"
        , "**Substrates**: none"
        , "**Gate**: `cabal test governance-controls`"
        , "**Gate kind**: self-verifying"
        , "> **Purpose**: Deliver the documentation gate."
        , "## Documentation Requirements"
        , "[Documentation](../documents/README.md)"
        ]
    sample <- getDataFileName "policy/example-consumer.yaml"
    createDirectoryIfMissing True (takeDirectory (root </> profilePath))
    copyFile sample (root </> profilePath)
    action root

serviceDocument :: [String]
serviceDocument =
    [ "# Service"
    , "**Status**: Authoritative source"
    , "**Supersedes**: N/A"
    , "**Referenced by**: [Documentation](../README.md)"
    , "> **Purpose**: Describe the public service."
    , "## TL;DR"
    , "The service presents the status of an owned run."
    , "## Validation"
    , "A client observes the recorded run status."
    ]

profileCases :: TestTree
profileCases =
    testGroup
        "Project profiles"
        [ profileRefusal "an unknown release is refused" "release: \"0.1.0.0\"" "release: \"99.0\"" "unknown policy release"
        , profileRefusal "an unknown rule is refused" "local_rules: [local.require-validation-section]" "local_rules: [docs.unknown]" "unknown or non-additive local rule"
        , profileRefusal "a mandatory rule cannot be configured away" "local_rules: [local.require-validation-section]" "disabled_rules: [plan.dependency-order]" "unknown keys"
        , profileRefusal "an empty topic ID is refused" "  - id: architecture" "  - id: \"\"" "invalid governed topic ID"
        , profileRefusal "a missing topic owner is refused" "    owner: DEVELOPMENT_PLAN/phase-0-governance.md" "    owner: DEVELOPMENT_PLAN/phase-1-missing.md" "has no owning phase"
        , profileRefusal "a duplicate key is refused" "release: \"0.1.0.0\"" "release: \"0.1.0.0\"\nrelease: \"0.1.0.0\"" "DuplicateKey"
        , testCase "a consumer may strengthen the mandatory scope" (withConsumer verifyLocalRule)
        ]

verifyLocalRule :: FilePath -> IO ()
verifyLocalRule root = do
    writeFixture root "documents/architecture/service.md" (takeWhile (/= "## Validation") serviceDocument)
    findings <- map renderFinding <$> validateGovernance root
    let servicePath = "documents" </> "architecture" </> "service.md"
    findings @?= [concat ["[local.require-validation-section] ", servicePath, ": broad doctrine must include a nonempty Validation section"]]

profileRefusal :: String -> String -> String -> String -> TestTree
profileRefusal label before after expected = testCase label (withConsumer (verifyProfileRefusal before after expected))

verifyProfileRefusal :: String -> String -> String -> FilePath -> IO ()
verifyProfileRefusal before after expected root = do
    changeLine root profilePath before after
    messages <- map renderFinding <$> validateGovernance root
    assertBool (unlines messages) (any (expected `isInfixOf`) messages)

rootMetadataCase :: IO ()
rootMetadataCase = withConsumer verifyRootMetadata

verifyRootMetadata :: FilePath -> IO ()
verifyRootMetadata root = do
    validateGovernance root >>= (@?= [])
    changeLine root "README.md" "**Status**: Governed orientation document" "**Status**: Draft"
    messages <- map renderFinding <$> validateGovernance root
    messages @?= ["[docs.root-metadata] README.md: **Status**: must read 'Governed orientation document'"]

dependencyCase :: IO ()
dependencyCase = withTwoPhases verifyForwardDependencyRefusal

verifyForwardDependencyRefusal :: FilePath -> IO ()
verifyForwardDependencyRefusal root = do
    validateGovernance root >>= (@?= [])
    changeLine root firstPhase "**Depends on**: nothing" "**Depends on**: Phase 1"
    messages <- map renderFinding <$> validateGovernance root
    messages
        @?= [ "[plan.dependency-order] "
                ++ ("DEVELOPMENT_PLAN" </> "phase-0-governance.md")
                ++ ": phase 0 depends on phase 1, which is not strictly lower"
            ]

acceptanceCase :: IO ()
acceptanceCase = withTwoPhases verifyTerminalAcceptance

verifyTerminalAcceptance :: FilePath -> IO ()
verifyTerminalAcceptance root = do
    validateGovernance root >>= (@?= [])
    changeLine root firstPhase "**Substrates**: none" "**Substrates**: apple-silicon"
    messages <- map renderFinding <$> validateGovernance root
    length messages @?= 1
    assertBool (unlines messages) (any ("[plan.terminal-acceptance]" `isInfixOf`) messages)

firstPhase :: FilePath
firstPhase = "DEVELOPMENT_PLAN/phase-0-governance.md"

withTwoPhases :: (FilePath -> IO a) -> IO a
withTwoPhases action = withConsumer (prepareDependentPhase action)

prepareDependentPhase :: (FilePath -> IO a) -> FilePath -> IO a
prepareDependentPhase action root = do
    original <- lines <$> readFile' (root </> firstPhase)
    let second line = case line of
            "# Phase 0 — Governance" -> "# Phase 1 — Consumer"
            "**Depends on**: nothing" -> "**Depends on**: Phase 0"
            _ -> line
    writeFixture root "DEVELOPMENT_PLAN/phase-1-consumer.md" (map second original)
    let index = "DEVELOPMENT_PLAN/README.md"
    rows <- lines <$> readFile' (root </> index)
    writeFixture root index (rows ++ ["| 1 | [Consumer](phase-1-consumer.md) | Planned | none | — |"])
    action root

changeLine :: FilePath -> FilePath -> String -> String -> IO ()
changeLine root path before after = do
    source <- lines <$> readFile' (root </> path)
    case break (== before) source of
        (prefix, _ : suffix) -> writeFixture root path (prefix ++ (after : suffix))
        _ -> fail ("missing fixture line " ++ before)

missingRootCase :: IO ()
missingRootCase = withSystemTempDirectory "hb-governance-no-root" verifyMissingRoot

verifyMissingRoot :: FilePath -> IO ()
verifyMissingRoot parent = do
    let missing = parent </> "absent"
        expected = [concat ["[policy.scope] ", path, ": required documentation directory is missing under ", missing] | path <- ["documents", "DEVELOPMENT_PLAN"]]
    messages <- map renderFinding <$> validateGovernance missing
    assertBool "both diagnostics identify the requested root" (messages == expected)

addBrokenComponent :: FilePath -> IO ()
addBrokenComponent root = do
    writeFixture root "cabal.project" ["packages: core/hostbootstrap-core/hostbootstrap-core.cabal"]
    writeFixture root "core/hostbootstrap-core/hostbootstrap-core.cabal" ["this Cabal stanza is invalid"]
    writeFixture root "core/hostbootstrap-core/src/HostBootstrap/Service.hs" ["ServiceHandler = invalid"]

writeFixture :: FilePath -> FilePath -> [String] -> IO ()
writeFixture root path contents = do
    let target = root </> path
    createDirectoryIfMissing True (takeDirectory target)
    writeFile target (unlines contents)
