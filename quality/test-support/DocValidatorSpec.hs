{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE ScopedTypeVariables #-}

module DocValidatorSpec (tests, controls) where

import Control.Exception (IOException, bracket, try)
import Control.Monad (forM_)
import qualified Data.ByteString as ByteString
import Data.List (isInfixOf, sort)
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import qualified Data.Text.IO as TextIO
import HostBootstrap.Quality.Digest (DigestError (..), frameWire, measurePathSetDigest, sha256Hex)
import HostBootstrap.Quality.Documentation (
    Violation,
    checkAcceptanceTerminal,
    checkActivePhaseOwnsRemainingWork,
    checkActivePhaseRemainingWork,
    checkArchitectureDrift,
    checkContractOwnership,
    checkDonePhaseRemainingWork,
    checkEntryDocAgreement,
    checkFencedHaskell,
    checkGateEvidence,
    checkGateEvidenceLegs,
    checkGovernedMeta,
    checkIdentifierAllowlistLive,
    checkIdentifierResolution,
    checkImplementationPaths,
    checkLinkAnchors,
    checkLinks,
    checkPhaseHeaderFields,
    checkPhaseOrdering,
    checkRemainingWorkOrdering,
    checkRootDocStatus,
    checkSprintStructure,
    checkGateHardware,
    checkSubstrateBudget,
    checkUtf8Encoding,
    checkValidationCitations,
    findRepoRoot,
    identifierAllowlist,
    phaseHeaderBlock,
    phaseHeaderFieldValue,
    renderViolation,
    vFile,
    validateRepo,
 )
import System.Directory (
    Permissions (readable, searchable),
    createDirectoryIfMissing,
    doesFileExist,
    getCurrentDirectory,
    getPermissions,
    listDirectory,
    setPermissions,
 )
import System.FilePath ((</>))
import System.IO (IOMode (WriteMode), hSetEncoding, utf8, withFile)
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

{- | The documentation validator runs through the canonical code-check: the
governed @documents/@ suite, root docs, and the @DEVELOPMENT_PLAN/@ phase plan
must conform to @documents/documentation_standards.md@.
-}
tests :: IO TestTree
tests = do
    cwd <- getCurrentDirectory
    mroot <- findRepoRoot cwd
    pure $
        testGroup
            "DocValidatorSpec"
            ( [ testCase "governed documentation conforms to the standard" (realRepoCase cwd mroot)
              , testCase "every refusal that names a plan file to rewrite names one that exists" (rewriteTargetCase cwd mroot)
              ]
                ++ fixtureCases
            )

controls :: TestTree
controls = testGroup "Documentation rules" fixtureCases

fixtureCases :: [TestTree]
fixtureCases =
    [ testCase "validator flags missing metadata, links, and sections" negativeCase
    , testGroup "split sprint citations" splitSprintCitationCases
    , testGroup "phase-level Remaining Work rules" remainingWorkRuleCases
    , testCase "architecture drift guards reject obsolete authority and numeric citations" architectureCase
    , architectureBoundaryControls
    , testCase "implementation citations and Done evidence are checked against the tree" citationCase
    , testCase "wrapped header fields are read whole, in the spelling the plan uses" fieldReadingCase
    , testCase "backticked identifiers resolve against the tree, with a reviewed allowlist" identifierCase
    , testCase "every allowlisted identifier is cited by some governed page" allowlistLiveCase
    , testCase "a substrate declaration is a list of vocabulary tokens with at most one beyond the baseline" substrateTokenCase
    , testCase "a phase names at most one gate hardware set, and the set its substrate implies" gateHardwareCase
    , testCase "a plan standard with no contracts heading, or no lettered contract, is refused" contractScopeCase
    , testCase "an Active sprint without a Remaining Work section, and a sprint without a body status, are refused" sprintStructureCase
    , testCase "the phase header block ends at the first heading of level two or deeper" headerBlockCase
    , testCase "a Remaining Work section cites no later phase, in prose or through a ./ link" remainingWorkOrderingCase
    , testCase "a root document may summarize the plan's status and may not contradict it" rootStatusCase
    , testCase "the two entry documents differ only by the declared audience words" entryDocCase
    , testCase "a link fragment names a heading the target document has" anchorCase
    , testCase "CommonMark references resolve inside GFM tables" referenceLinkCase
    , testCase "metadata values and their order are checked in the opening block" governedMetadataCase
    , testCase "paths resolve with the case they were written in, on every host" exactCaseCase
    , testCase "every governed read decodes strict UTF-8 and reads CRLF as LF" strictReaderCase
    , testCase "a Done sprint's Validation cites suites and cases that exist" validationCitationCase
    , testCase "a fenced haskell block restating a declaration is refused, a usage block is not" fencedHaskellCase
    , testCase "the numbered-citation policy reads documentation comments, not code or runtime literals" citationPolicyCase
    , testCase "a phase header carries no field the standard does not declare" headerFieldCase
    , testCase "an evidence row records every leg its gate names" gateLegCase
    , testCase "covers digests refuse unavailable paths and detect source drift" digestCase
    , testCase "each gate-evidence mode refuses the other mode's covers value and a missing covers path" deferredEvidenceCase
    , testCase "SHA-256 and wire framing match known-answer vectors" digestVectorCase
    ]

architectureBoundaryControls :: TestTree
architectureBoundaryControls =
    testGroup
        "architecture boundary source homes"
        [ testCase "current home reports every forbidden authority shape" (architectureBoundaryHomesCase ["src"])
        , testCase "private home reports every forbidden authority shape at its actual path" (architectureBoundaryHomesCase ["internal/authority"])
        , testCase "simultaneous homes check every matching module" (architectureBoundaryHomesCase ["src", "internal/authority"])
        , testCase "only exact production module suffixes are checked" architectureBoundaryScopeCase
        ]

slashPath :: FilePath -> FilePath
slashPath = map (\character -> if character == '\\' then '/' else character)

splitSprintCitationCases :: [TestTree]
splitSprintCitationCases =
    [ testCase label (withSystemTempDirectory "hb-docval-split-sprint" (verifySplitSprintCitation citation expected))
    | (label, citation, expected) <-
        [ ("an active split is distinct from its done parent", "- Sprint 15.42a: owed.", [])
        ,
            ( "a done parent does not borrow its active split"
            , "- Sprint 15.42: owed."
            , ["cites no Active sprint"]
            )
        ,
            ( "an unknown split does not borrow its parent's definition"
            , "- Sprint 15.42b: owed."
            , ["cites Sprint 15.42b, which this phase does not define", "cites no Active sprint"]
            )
        , ("multiple citations preserve every complete label", "- Sprint 15.42 and Sprint 15.42a: owed.", [])
        , ("a longer suffix and possessive punctuation keep the full label", "- Sprint 15.42aa's validation is owed.", [])
        ]
    ]

verifySplitSprintCitation :: String -> [String] -> FilePath -> IO ()
verifySplitSprintCitation citation expected root = do
    let path = root </> "phase-15-fixture.md"
        document =
            unlines
                [ "# Phase 15"
                , "**Status**: Active"
                , "## Sprints"
                , "### Sprint 15.42: Parent [Done]"
                , "**Status**: Done"
                , "### Sprint 15.42a: First split [Active]"
                , "**Status**: Active"
                , "### Sprint 15.42aa: Nested split [Active]"
                , "**Status**: Active"
                , "## Remaining Work"
                , citation
                ]
    writeUtf8 path document
    messages <- map renderViolation <$> checkActivePhaseOwnsRemainingWork root path
    length messages @?= length expected
    forM_ expected $ \fragment ->
        assertBool ("missing exact citation refusal: " <> unlines messages) (any (fragment `isInfixOf`) messages)

{- | One fixture per branch of the phase-level Remaining Work rules, each asserted as exactly one violation so a
guard deleted or inverted turns its case red.
-}
remainingWorkRuleCases :: [TestTree]
remainingWorkRuleCases =
    [ testCase label (withSystemTempDirectory "hb-docval-remaining-work" (verifyRemainingWorkRule check header body expected))
    | (label, check, header, body, expected) <-
        [
            ( "an Active phase whose Remaining Work cites no sprint is refused"
            , checkActivePhaseOwnsRemainingWork
            , activeHeader
            , ["## Remaining Work", "- The run is owed."]
            , ["names no sprint"]
            )
        ,
            ( "an Active phase citing a sprint it does not define is refused"
            , checkActivePhaseOwnsRemainingWork
            , activeHeader
            , ["## Remaining Work", "- Sprint 99.1: owed."]
            , ["which this phase does not define", "cites no Active sprint"]
            )
        ,
            ( "an Active phase with a blank Remaining Work section is refused"
            , checkActivePhaseRemainingWork
            , activeHeader
            , ["## Remaining Work", ""]
            , ["has an empty '## Remaining Work' section"]
            )
        ,
            ( "a Done phase declaring remaining work is refused"
            , checkDonePhaseRemainingWork
            , ["# Phase 11", "**Status**: Done"]
            , ["## Remaining Work", "", "Closes later."]
            , ["Done phase declares remaining work"]
            )
        ]
    ]
  where
    activeHeader = ["# Phase 11", "**Status**: Active", "## Sprints", "### Sprint 11.1: Owed [Active]", "**Status**: Active"]

verifyRemainingWorkRule :: (FilePath -> FilePath -> IO [Violation]) -> [String] -> [String] -> [String] -> FilePath -> IO ()
verifyRemainingWorkRule check header body expected root = do
    let path = root </> "phase-11-fixture.md"
    writeUtf8 path (unlines (header ++ body))
    messages <- map renderViolation <$> check root path
    length messages @?= length expected
    forM_ expected (verifyRefusal messages)
  where
    verifyRefusal messages needle =
        assertBool (concat ["missing the exact refusal ", show needle, ": ", unlines messages]) (any (needle `isInfixOf`) messages)

realRepoCase :: FilePath -> Maybe FilePath -> IO ()
realRepoCase cwd mroot = case mroot of
    Nothing ->
        assertFailure ("could not locate repo root (documents/ + DEVELOPMENT_PLAN/) from " ++ cwd)
    Just root -> do
        violations <- validateRepo root
        case violations of
            [] -> pure ()
            vs ->
                assertFailure (concat ["documentation validator found ", show (length vs), " violation(s):\n", unlines (map renderViolation vs)])

{- | A refusal that tells the author to rewrite a plan file is only as good as the file it names. Read every
quoted @phase-<n>-<name>.md@ literal out of the validator's own source, which is where its rewrite targets and
owning-phase names live, and require the real repository to have each, so a renamed or imagined plan file cannot
sit in a message unnoticed.
-}
rewriteTargetCase :: FilePath -> Maybe FilePath -> IO ()
rewriteTargetCase cwd mroot = case mroot of
    Nothing -> assertFailure ("could not locate repo root from " ++ cwd)
    Just root -> do
        let validator = root </> "quality/src/HostBootstrap/Quality/Documentation.hs"
        bytes <- ByteString.readFile validator
        source <- either (assertFailure . show) pure (TextEncoding.decodeUtf8' bytes)
        let literals = [Text.unpack token | token <- Text.splitOn (Text.pack "\"") source, Text.pack "phase-" `Text.isPrefixOf` token, Text.pack ".md" `Text.isSuffixOf` token]
        assertBool "the validator names at least one plan file" (not (null literals))
        forM_ literals $ \target -> do
            present <- doesFileExist (root </> "DEVELOPMENT_PLAN" </> target)
            assertBool ("the validator names DEVELOPMENT_PLAN/" ++ target ++ ", which does not exist") present

{- | Build a deliberately broken miniature repo and assert the validator reports
the expected violation classes, proving the checks are not vacuous.
-}
negativeCase :: IO ()
negativeCase = withSystemTempDirectory "hb-docval" verifyRejectedDocumentation

verifyRejectedDocumentation :: FilePath -> IO ()
verifyRejectedDocumentation root = do
    createDirectoryIfMissing True (root </> "documents" </> "architecture")
    createDirectoryIfMissing True (root </> "DEVELOPMENT_PLAN")
    -- A governed doc missing every metadata line and with a broken link.
    writeUtf8
        (root </> "documents" </> "architecture" </> "broken.md")
        (unlines ["Not a heading", "[dangling](does_not_exist.md)"])
    -- YAML front matter is refused even when the metadata block follows it.
    writeUtf8
        (root </> "documents" </> "architecture" </> "yaml_header.md")
        ( unlines
            [ "---"
            , "title: YAML header"
            , "---"
            , "# YAML header"
            , "**Status**: Authoritative source"
            , "**Supersedes**: N/A"
            , "**Referenced by**: x"
            , "> **Purpose**: y"
            , "## TL;DR"
            , "- z"
            ]
        )
    -- Example links inside a fenced block do not need to resolve.
    writeUtf8
        (root </> "documents" </> "architecture" </> "fenced_example.md")
        ( unlines
            [ "# Fenced example"
            , "**Status**: Authoritative source"
            , "**Supersedes**: N/A"
            , "**Referenced by**: x"
            , "> **Purpose**: y"
            , "## TL;DR"
            , "- z"
            , "```markdown"
            , "[example](fenced_target_missing.md)"
            , "```"
            ]
        )
    -- README missing the DEVELOPMENT_PLAN reference and not a proper root block.
    writeUtf8 (root </> "README.md") (unlines ["# hostbootstrap", "see documents/ only"])
    writeUtf8 (root </> "AGENTS.md") (unlines ["# Agents", "**Status**: Governed entry document", "**Supersedes**: N/A", "**Canonical homes**: x", "> **Purpose**: y"])
    writeUtf8 (root </> "CLAUDE.md") (unlines ["# Claude", "**Status**: Governed entry document", "**Supersedes**: N/A", "**Canonical homes**: x", "> **Purpose**: y"])
    -- The cross-phase table deliberately omits phase 9, duplicates phase 12,
    -- contains one malformed row, and disagrees with phase 10's local header.
    -- This proves status harmony cannot pass merely because a table exists.
    writeUtf8
        (root </> "DEVELOPMENT_PLAN" </> "README.md")
        ( unlines
            [ "# Development Plan"
            , ""
            , "## Current Phase Status"
            , ""
            , "| # | Phase | Status | Substrate | Open |"
            , "|---|-------|--------|-----------|------|"
            , "| 10 | [Doctrine](phase-10-doctrine.md) | Done | linux-cpu | — |"
            , "| 12 | [Later](phase-12-later.md) | Planned | linux-cpu | — |"
            , "| 12 | [Later duplicate](phase-12-later.md) | Planned | linux-cpu | — |"
            , "| banana | no phase link | Maybe | linux-cpu | — |"
            , ""
            , "## Notes"
            , ""
            ]
        )
    -- A phase doc missing its Documentation Requirements section and every § G
    -- header field. Its number is 9, so with no phase-0..8 present the numbering
    -- check also fires on the gap.
    writeUtf8 (root </> "DEVELOPMENT_PLAN" </> "phase-9-x.md") (unlines ["# the canonical-quantities-and-reconcile-results phase", "body"])
    -- A phase doc that violates every plan-doctrine rule at once (§ A, § C, § G,
    -- § II): it depends on a HIGHER-numbered phase, declares two non-baseline
    -- substrates, carries a reversal in a sprint title, gives that sprint a
    -- `Blocked by` field, tags it with a status outside the closed vocabulary, and
    -- leaves an Active sprint's Remaining Work empty.
    writeUtf8
        (root </> "DEVELOPMENT_PLAN" </> "phase-10-doctrine.md")
        ( unlines
            [ "# Phase 10 — doctrine violations"
            , ""
            , "**Status**: Blocked"
            , "**Depends on**: [Phase 9](phase-9-x.md), [Phase 12](phase-12-later.md)"
            , "**Substrates**: linux-cpu, apple-silicon, nvidia"
            , "**Gate**: none"
            , ""
            , "## Sprints"
            , ""
            , "### Sprint 10.1: Retire the old surface [Superseded]"
            , ""
            , "**Status**: Active"
            , "**Blocked by**: Sprint 12.1"
            , ""
            , "#### Remaining Work"
            , ""
            , "## Documentation Requirements"
            , ""
            ]
        )
    -- An Active phase with no phase-level Remaining Work at all, and (below) one
    -- whose section carries the drifted spelling. 94w C requires the section; the
    -- spelling is what makes one defect report as one correction rather than as a
    -- second missing section.
    writeUtf8
        (root </> "DEVELOPMENT_PLAN" </> "phase-13-no-remaining.md")
        ( unlines
            [ "# Phase 13 — active, owing nothing it says"
            , ""
            , "**Status**: Active"
            , "**Depends on**: none"
            , "**Substrates**: linux-cpu"
            , "**Gate**: none"
            , ""
            , "## Documentation Requirements"
            , ""
            ]
        )
    writeUtf8
        (root </> "DEVELOPMENT_PLAN" </> "phase-14-drifted-heading.md")
        ( unlines
            [ "# Phase 14 — active, with the drifted heading"
            , ""
            , "**Status**: Active"
            , "**Depends on**: none"
            , "**Substrates**: linux-cpu"
            , "**Gate**: none"
            , ""
            , "## Phase Remaining Work"
            , ""
            , "Everything."
            , ""
            , "## Documentation Requirements"
            , ""
            ]
        )
    -- A phase whose sprints break the Done-sprint rules two different ways: one
    -- Done sprint still declares work, and another has no Remaining Work section
    -- at all. Its phase-level section is deliberately present and non-empty, so
    -- neither Done-sprint violation can be confused with a phase-level one.
    writeUtf8
        (root </> "DEVELOPMENT_PLAN" </> "phase-11-done-sprints.md")
        ( unlines
            [ "# Phase 11 — Done sprints that are not done"
            , ""
            , "**Status**: Active"
            , "**Depends on**: none"
            , "**Substrates**: linux-cpu"
            , "**Gate**: none"
            , ""
            , "## Sprints"
            , ""
            , "### Sprint 11.1: a sprint that still owes work [Done]"
            , ""
            , "**Status**: Done"
            , ""
            , "#### Remaining Work"
            , ""
            , "Waits on the [later phase](phase-12-later.md)."
            , ""
            , "### Sprint 11.2: a sprint with no section at all [Done]"
            , ""
            , "**Status**: Done"
            , ""
            , "#### Validation"
            , ""
            , "The [later phase](phase-12-later.md) confirms it live."
            , ""
            , "## Remaining Work"
            , ""
            , "Closes when the [later phase](phase-12-later.md) lands."
            , ""
            , "## Documentation Requirements"
            , ""
            ]
        )
    writeUtf8
        (root </> "DEVELOPMENT_PLAN" </> "phase-12-later.md")
        (unlines ["# Phase 12 — later", "", "**Status**: Planned", "**Depends on**: none", "**Substrates**: linux-cpu", "**Gate**: none", "", "## Documentation Requirements", ""])
    -- A mis-named governed doc (not snake_case) under a valid category; it carries
    -- a complete metadata block so only the naming check fires on it.
    writeUtf8
        (root </> "documents" </> "architecture" </> "BadName.md")
        ( unlines
            [ "# Bad"
            , "**Status**: Authoritative source"
            , "**Supersedes**: N/A"
            , "**Referenced by**: x"
            , "> **Purpose**: y"
            , "## TL;DR"
            , "- z"
            ]
        )
    -- A well-formed architecture doc that intentionally omits TL;DR / Executive
    -- Summary, so the broad-doctrine structure check fires directly.
    writeUtf8
        (root </> "documents" </> "architecture" </> "no_summary.md")
        ( unlines
            [ "# No Summary"
            , "**Status**: Authoritative source"
            , "**Supersedes**: N/A"
            , "**Referenced by**: x"
            , "> **Purpose**: y"
            , "## Current Status"
            , "- z"
            ]
        )
    -- A documents/ category outside the canonical taxonomy.
    createDirectoryIfMissing True (root </> "documents" </> "reference")
    -- A minimal standards document. Only the contract sections beneath the
    -- hostbootstrap-Specific Contracts heading owe an owning phase; the core
    -- principles above it are doctrine about how the plan is written and own no
    -- phase, so a check that flagged them would be flagging the wrong thing.
    writeUtf8
        (root </> "DEVELOPMENT_PLAN" </> "development_plan_standards.md")
        ( unlines
            [ "# Standards"
            , ""
            , "## Core Principles"
            , ""
            , "### A. A principle that owns no phase"
            , ""
            , "Doctrine, not a contract."
            , ""
            , "## hostbootstrap-Specific Contracts"
            , ""
            , "### K. An owned contract"
            , ""
            , "**Owning phase**: [doctrine](phase-10-doctrine.md)"
            , ""
            , "Body."
            , ""
            , "### N. A contract that only mentions a phase"
            , ""
            , "The [doctrine phase](phase-10-doctrine.md) is cited here, but nothing"
            , "says it owns this."
            , ""
            ]
        )
    -- A legacy ledger with one unowned row, one naming a phase that does not
    -- exist. \194\167 I permits the ledger only because every row names a deleting
    -- phase; a row without one is a standing cleanup obligation, which is the
    -- repair log the section forbids, and a row with two is the same failure
    -- wearing a different hat, because neither phase's completion empties it.
    -- The two-owner row's targets both resolve, so the arity violation is proved
    -- to fire independently of the resolution one.
    writeUtf8
        (root </> "DEVELOPMENT_PLAN" </> "legacy_tracking_for_deletion.md")
        ( unlines
            [ "# Legacy"
            , ""
            , "| Shape | Location | Why | Deleted by |"
            , "|---|---|---|---|"
            , "| a shape | `src/X.hs` | reason | nobody in particular |"
            , "| another | `src/Y.hs` | reason | [a phase](phase-99-missing.md) |"
            , "| a third | `src/Z.hs` | a phase cited here does not count "
                ++ "([not this one](phase-10-doctrine.md)) "
                ++ "| [one](phase-10-doctrine.md) and [two](phase-12-later.md) |"
            , "| a fourth | `src/W.hs` | [not this one](phase-10-doctrine.md) | |"
            , "| a fifth | `src/V.hs` | [phase](phase-10-doctrine.md) |"
            ]
        )
    violations <- validateRepo root
    let msgs = map renderViolation violations
        expect needle =
            assertBool
                ("expected a violation matching " ++ show needle ++ " in:\n" ++ unlines msgs)
                (any (needle `isInfixOf`) msgs)
    forM_
        [ "missing **Status**: line"
        , "first non-empty line is not a '# Title' heading"
        , "YAML front-matter"
        , "unresolved relative link: does_not_exist.md"
        , "does not reference DEVELOPMENT_PLAN/"
        , "phase document missing '## Documentation Requirements' section"
        , "broad doctrine doc missing"
        , "file name is not lowercase snake_case: BadName.md"
        , "category not in the canonical taxonomy"
        , -- Plan doctrine (development_plan_standards.md § A, § C, § G, § II).
          "phase numbering is not contiguous from 0"
        , "phase document missing '**Depends on**:' header field"
        , "phase status is not one of Done|Active|Planned: Blocked"
        , "Current Phase Status table is missing phase 9 row"
        , "duplicate Current Phase Status row for phase number 12"
        , "malformed Current Phase Status row"
        , "phase status mismatch for phase 10: README has Done but the phase header has Blocked"
        , "depends on phase 12, which is not strictly lower"
        , "phase declares more than one non-baseline substrate"
        , "phase narrative reverses earlier work"
        , "sprint carries a '**Blocked by**' field"
        , "sprint title has no [Done|Active|Planned] tag"
        , "an Active Sprint 10.1 has an empty '#### Remaining Work' section"
        , -- \194\167 I: a ledger row must name a deleting phase, and it must resolve.
          "legacy ledger row names no deleting phase"
        , "legacy ledger row names an unresolvable deleting phase: phase-99-missing.md"
        , "legacy ledger row names 2 deleting phases"
        , -- 94w C and 94w G: a Done sprint owes nothing and says so.
          "Done Sprint 11.1 declares remaining work"
        , "Done Sprint 11.2 has no '#### Remaining Work' section"
        , -- 94w C: an Active phase owes a section, spelled one way.
          "an Active phase has no '## Remaining Work' section"
        , "phase-level remaining work is headed '## Phase Remaining Work'"
        , -- 94w A: a Remaining Work section never cites a later phase.
          "Sprint 11.1's '#### Remaining Work' cites phase 12"
        , "the phase's '## Remaining Work' cites phase 12"
        , -- Each contract names its owning phase, in a declared field.
          "contract section N names no owning phase"
        ]
        expect
    assertBool
        ("fenced example links must be exempt:" ++ unlines msgs)
        (not (any ("fenced_target_missing.md" `isInfixOf`) msgs))
    -- Scope is the whole precision of that check. Sprint 11.2's Validation cites
    -- the same later phase and must stay legal, so exactly two citations are
    -- reported: a third would mean the check reads sections it has no business in.
    length (filter ("cites phase 12" `isInfixOf`) msgs) @?= 2
    -- The two scopings of that check, each proved by an absence. A core principle
    -- is not asked for an owner, and a contract that merely cites a phase is not
    -- credited with naming one -- the second is what makes the declared field
    -- worth requiring at all.
    forM_ ["contract section A ", "contract section K "] $ \needle ->
        assertBool
            (concat ["no violation should mention ", show needle, ":", unlines msgs])
            (not (any (needle `isInfixOf`) msgs))
    -- The arity check reads the Deleted by cell only. The third row cites a phase
    -- in its Why column too, and that citation must not be counted: a row reported
    -- as naming three deleting phases would mean the scoping is not there.
    assertBool
        ("the Why column must not count toward the deleting-phase arity:" ++ unlines msgs)
        (not (any ("names 3 deleting phases" `isInfixOf`) msgs))
    length (filter ("legacy ledger row names no deleting phase" `isInfixOf`) msgs) @?= 2
    -- A row with three cells is malformed, not skipped for having too few pipes.
    length (filter ("legacy ledger row has 3 cells" `isInfixOf`) msgs) @?= 1

{- | The identifier-resolution check fires on a name no source declares, stays
silent on one that resolves, and stays silent on a reviewed allowlist entry.

The positive half matters as much as the negative one: a check that flags every
abbreviation would be turned off within a week, and then the vocabulary it was
installed to catch walks back in.
-}
identifierCase :: IO ()
identifierCase = withSystemTempDirectory "hb-identifier" verifyIdentifierResolution

verifyIdentifierResolution :: FilePath -> IO ()
verifyIdentifierResolution root = do
    let source = root </> "core" </> "hostbootstrap-core" </> "src" </> "HostBootstrap"
        governance = root </> "quality" </> "src"
    createDirectoryIfMissing True source
    createDirectoryIfMissing True governance
    createDirectoryIfMissing True (root </> "documents" </> "architecture")
    writeUtf8
        (source </> "Example.hs")
        (unlines ["module HostBootstrap.Example where", "", "realProducer :: Int", "realProducer = 1", "", "data RealType = RealType"])
    writeUtf8
        (governance </> "PolicyFixture.hs")
        (unlines ["module PolicyFixture where", "", "standaloneProducer :: Int", "standaloneProducer = 1"])
    -- A page naming only things that exist, plus one allowlisted abbreviation.
    writeUtf8
        (root </> "documents" </> "architecture" </> "clean.md")
        ( unlines
            [ "# Clean"
            , ""
            , "`RealType` is produced by `realProducer`, and `HostBootstrap.Example` owns both."
            , "The governance package declares `standaloneProducer`."
            , "The `OneShot` shape is a label rather than a dispatch value."
            , ""
            , "```"
            , "`NoSuchTypeAtAll` is named only inside a bare fence"
            , "```"
            , ""
            , "> ```haskell"
            , "> a quoted fence naming `noSuchQuoted` is not checked either"
            , "> ```"
            ]
        )
    checkIdentifierResolution root >>= (@?= [])
    -- The same page with one name nothing declares.
    writeUtf8
        (root </> "documents" </> "architecture" </> "drifted.md")
        (unlines ["# Drifted", "", "The `vanishedProducer` mints a `RealType`."])
    violations <- checkIdentifierResolution root
    let messages = map renderViolation violations
    length messages @?= 1
    assertBool
        ("the refusal names the dead identifier: " ++ unlines messages)
        (any ("vanishedProducer" `isInfixOf`) messages)
    assertBool
        ("the refusal names the allowlist as the reviewed escape: " ++ unlines messages)
        (any ("identifierAllowlist" `isInfixOf`) messages)

    -- The corpus is declarations, not words: a name that appears only in a comment or a string literal resolves
    -- nowhere, and the validator's own spec is left out of the corpus by name.
    writeUtf8
        (source </> "Commented.hs")
        (unlines ["module HostBootstrap.Commented where", "", "-- onlyInComment is prose, not a declaration", "label :: String", "label = \"onlyInLiteral\""])
    createDirectoryIfMissing True (root </> "core" </> "hostbootstrap-core" </> "test")
    writeUtf8
        (root </> "core" </> "hostbootstrap-core" </> "test" </> "DocValidatorSpec.hs")
        (unlines ["module DocValidatorSpec where", "", "spuriousSpecFixture :: Int", "spuriousSpecFixture = 1"])
    writeUtf8
        (root </> "documents" </> "architecture" </> "drifted.md")
        (unlines ["# Drifted", "", "A `onlyInComment`, an `onlyInLiteral` and a `spuriousSpecFixture` name nothing declared."])
    refused <- map renderViolation <$> checkIdentifierResolution root
    forM_ ["onlyInComment", "onlyInLiteral", "spuriousSpecFixture"] $ \name -> do
        let expected = concat [" ", name, " "]
        assertBool (concat ["the refusal names ", name, ": ", unlines refused]) (any (expected `isInfixOf`) refused)
    length refused @?= 3

    -- Long options resolve against what the parsers register, and snake_case against Python declarations; the root
    -- documents are read too.
    writeUtf8
        (source </> "Options.hs")
        (unlines ["module HostBootstrap.Options where", "", "projectRoot :: Parser String", "projectRoot = strOption (long \"project-root\")"])
    createDirectoryIfMissing True (root </> "hostbootstrap")
    writeUtf8 (root </> "hostbootstrap" </> "builder.py") (unlines ["def build_binary():", "    parser.add_argument(\"--offline\")"])
    writeUtf8 (root </> "documents" </> "architecture" </> "drifted.md") (unlines ["# Clean again", "", "Uses `RealType`."])
    writeUtf8
        (root </> "README.md")
        (unlines ["# hostbootstrap", "", "Pass `--project-root` and `--offline`, call `build_binary`, never `--no-such-flag` or `no_such_name`."])
    rootRefusals <- map renderViolation <$> checkIdentifierResolution root
    length rootRefusals @?= 2
    assertBool ("the undeclared flag is refused: " ++ unlines rootRefusals) (any ((" --no-such-flag " `isInfixOf`)) rootRefusals)
    assertBool ("the undeclared snake_case name is refused: " ++ unlines rootRefusals) (any ((" no_such_name " `isInfixOf`)) rootRefusals)
    assertBool "the refusals name the root document" (all ("README.md" `isInfixOf`) rootRefusals)

    -- The plan documents are read too. A Done sprint's citation is a claim about the tree; a Planned sprint's and the
    -- phase's Remaining Work name what is still to be built, and the rationale is the home of rejected names. A
    -- double-backtick span does not invert the reading of what follows it, and an async def declares its name.
    writeUtf8 (root </> "README.md") (unlines ["# hostbootstrap"])
    writeUtf8 (root </> "hostbootstrap" </> "runner.py") (unlines ["async def run_tool():", "    return None"])
    createDirectoryIfMissing True (root </> "DEVELOPMENT_PLAN")
    writeUtf8 (root </> "DEVELOPMENT_PLAN" </> "rationale.md") (unlines ["# Rationale", "", "No `rejectedShape`."])
    let sprint label status name =
            [ concat ["### Sprint ", label, ": Work [", status, "]"]
            , ""
            , "**Status**: " ++ status
            , ""
            , "#### Validation"
            , ""
            , "``a ` tick`` precedes `run_tool` and `" ++ name ++ "`."
            , ""
            ]
        phaseDoc = root </> "DEVELOPMENT_PLAN" </> "phase-1-example.md"
    writeUtf8
        phaseDoc
        ( unlines
            ( concat
                [ ["# Phase 1", ""]
                , sprint "1.1" "Done" "deadProducer"
                , sprint "1.2" "Planned" "deadProducer"
                , sprint "1.3" "Active" "unbuiltProducer"
                , ["## Remaining Work", "", "Build `owedProducer`."]
                ]
            )
        )
    planRefusals <- map renderViolation <$> checkIdentifierResolution root
    length planRefusals @?= 1
    assertBool
        ("the Done sprint's dead name is refused: " ++ unlines planRefusals)
        (all (\message -> "phase-1-example.md" `isInfixOf` message && " deadProducer " `isInfixOf` message) planRefusals)
    writeUtf8 phaseDoc (unlines (["# Phase 1", ""] ++ sprint "1.2" "Planned" "deadProducer"))
    checkIdentifierResolution root >>= (@?= [])

{- | A Remaining Work section states only what this phase owes. A later phase named in prose, or linked with a leading
@./@, is the same forbidden claim as a bare @phase-NN-@ link, so each is refused; an earlier phase is not.
-}
remainingWorkOrderingCase :: IO ()
remainingWorkOrderingCase = withSystemTempDirectory "hb-remaining-order" verifyRemainingWorkOrdering

verifyRemainingWorkOrdering :: FilePath -> IO ()
verifyRemainingWorkOrdering root = do
    let check name line = do
            let file = root </> ("phase-3-" ++ name ++ ".md")
            writeUtf8 file (unlines ["# Phase 3", "", "**Status**: Active", "", "## Remaining Work", "", line])
            map renderViolation <$> checkRemainingWorkOrdering root file
    check "earlier" "- Phase 2 and [it](./phase-2-earlier.md) are already closed." >>= (@?= [])
    prose <- check "prose" "- This waits for Phase 12 to land."
    length prose @?= 1
    assertBool ("prose citation is refused: " ++ unlines prose) (any ("cites phase 12" `isInfixOf`) prose)
    dotted <- check "dotted" "- See [the later phase](./phase-12-later.md)."
    length dotted @?= 1
    assertBool ("a ./ link is refused: " ++ unlines dotted) (any ("cites phase 12" `isInfixOf`) dotted)

{- | The header block ends at the first heading of level two or deeper. A @### Sprint@ placed before any @## @
heading therefore cannot supply a missing phase @**Status**@, and a gate-evidence line that only a sprint body carries
is not the phase's evidence.
-}
headerBlockCase :: IO ()
headerBlockCase = withSystemTempDirectory "hb-header-block" verifyHeaderBoundaries

verifyHeaderBoundaries :: FilePath -> IO ()
verifyHeaderBoundaries root = do
    let early = ["# Phase 3", "", "### Sprint 3.1: Early [Done]", "", "**Status**: Done"]
    phaseHeaderFieldValue "Status" early @?= Nothing
    phaseHeaderBlock early @?= ["# Phase 3", ""]
    createDirectoryIfMissing True (root </> "DEVELOPMENT_PLAN")
    let file = root </> "DEVELOPMENT_PLAN" </> "phase-3-body-evidence.md"
    writeUtf8
        file
        ( unlines
            [ "# Phase 3"
            , ""
            , "**Status**: Done"
            , "**Gate kind**: self-verifying"
            , ""
            , "## Sprints"
            , ""
            , "### Sprint 3.1: Quoted [Done]"
            , ""
            , "**Status**: Done"
            , "**Gate evidence**: 2026-01-01 ; a gate host ; `cabal test all` ; pass ; covers in-gate"
            ]
        )
    messages <- map renderViolation <$> checkGateEvidence root file
    length messages @?= 1
    assertBool ("only the header block records evidence: " ++ unlines messages) (any ("records no '**Gate evidence**' row" `isInfixOf`) messages)

{- | An @Active@ sprint with no @#### Remaining Work@ section, and a sprint whose body declares no @**Status**@, each
give exactly one refusal; a well-formed pair gives none.
-}
sprintStructureCase :: IO ()
sprintStructureCase = withSystemTempDirectory "hb-sprint-structure" verifySprintMetadata

verifySprintMetadata :: FilePath -> IO ()
verifySprintMetadata root = do
    let check name body = do
            let file = root </> ("phase-3-" ++ name ++ ".md")
            writeUtf8 file (unlines (["# Phase 3", "", "**Status**: Active", "", "## Sprints", ""] ++ body))
            map renderViolation <$> checkSprintStructure root file
    check
        "well-formed"
        ["### Sprint 3.1: Owed [Active]", "", "**Status**: Active", "", "#### Remaining Work", "", "- the run is owed."]
        >>= (@?= [])
    noSection <- check "no-section" ["### Sprint 3.1: Owed [Active]", "", "**Status**: Active"]
    length noSection @?= 1
    assertBool ("the missing section is named: " ++ unlines noSection) (any ("Active Sprint 3.1 has no '#### Remaining Work' section" `isInfixOf`) noSection)
    noStatus <- check "no-status" ["### Sprint 3.1: Owed [Done]", "", "#### Remaining Work", "", "None."]
    length noStatus @?= 1
    assertBool ("the missing body status is named: " ++ unlines noStatus) (any ("Sprint 3.1 has no '**Status**' field" `isInfixOf`) noStatus)

{- | The ownership check is scoped to the contracts heading, so a renamed heading used to leave it reading nothing and
passing. Each of the two scope failures is now refused, and an owned contract beneath the heading is clean.
-}
contractScopeCase :: IO ()
contractScopeCase = withSystemTempDirectory "hb-contract-scope" verifyContractHeadings

verifyContractHeadings :: FilePath -> IO ()
verifyContractHeadings root = do
    createDirectoryIfMissing True (root </> "DEVELOPMENT_PLAN")
    let standards = root </> "DEVELOPMENT_PLAN" </> "development_plan_standards.md"
        check body = do
            writeUtf8 standards (unlines body)
            map renderViolation <$> checkContractOwnership root
    check
        [ "# Standards"
        , ""
        , "## hostbootstrap-Specific Contracts"
        , ""
        , "### K. Host tools"
        , ""
        , "**Owning phase**: [Phase 3](phase-3-host-tools.md)"
        ]
        >>= (@?= [])
    renamed <- check ["# Standards", "", "## Specific Contracts", "", "### K. Host tools", "", "**Owning phase**: [Phase 3](phase-3-host-tools.md)"]
    length renamed @?= 1
    assertBool ("a renamed heading is named: " ++ unlines renamed) (any ("no '## hostbootstrap-Specific Contracts' heading" `isInfixOf`) renamed)
    empty <- check ["# Standards", "", "## hostbootstrap-Specific Contracts", "", "Prose only."]
    length empty @?= 1
    assertBool ("an empty contracts section is named: " ++ unlines empty) (any ("holds no lettered level-3 contract section" `isInfixOf`) empty)

{- | The standard permits a combined declaration such as @linux-cpu, nvidia@. Each token is read against the closed
vocabulary and the one-accelerator budget counts tokens, so the three shapes below are the three outcomes.
-}
substrateTokenCase :: IO ()
substrateTokenCase = withSystemTempDirectory "hb-substrate-tokens" verifySubstrateTokens

verifySubstrateTokens :: FilePath -> IO ()
verifySubstrateTokens root = do
    createDirectoryIfMissing True (root </> "DEVELOPMENT_PLAN")
    let check name declaration = do
            let file = root </> "DEVELOPMENT_PLAN" </> ("phase-3-" ++ name ++ ".md")
            writeUtf8 file (unlines ["# Phase 3", "", "**Status**: Active", "**Substrates**: " ++ declaration])
            map renderViolation <$> checkSubstrateBudget root file
    check "baseline-plus-one" "linux-cpu, nvidia" >>= (@?= [])
    over <- check "two-accelerators" "nvidia, windows"
    length over @?= 1
    assertBool ("only the over-budget refusal: " ++ unlines over) (any ("more than one non-baseline substrate" `isInfixOf`) over)
    unknown <- check "unknown-token" "linux-cpu, banana"
    length unknown @?= 1
    assertBool ("the unknown token is named: " ++ unlines unknown) (any ("banana" `isInfixOf`) unknown && any ("not one of" `isInfixOf`) unknown)

{- | The allowlist excuses only names a governed page actually writes. A tree whose one page cites a single entry
leaves every other entry uncited, and each is reported by name; the cited one is not.
-}
allowlistLiveCase :: IO ()
allowlistLiveCase = withSystemTempDirectory "hb-allowlist-live" verifyIdentifierAllowlist

verifyIdentifierAllowlist :: FilePath -> IO ()
verifyIdentifierAllowlist root = do
    createDirectoryIfMissing True (root </> "documents")
    writeUtf8 (root </> "documents" </> "page.md") (unlines ["# Page", "", "The `OneShot` shape is a label."])
    messages <- map renderViolation <$> checkIdentifierAllowlistLive root
    length messages @?= length identifierAllowlist - 1
    assertBool "the cited entry is not reported" (not (any (" OneShot " `isInfixOf`) messages))
    assertBool ("an uncited entry is named: " ++ unlines messages) (any (" serveWeb " `isInfixOf`) messages)

-- | A root document that repeats the table's status is compared against it.
rootStatusCase :: IO ()
rootStatusCase = withSystemTempDirectory "hb-root-status" verifyRootStatusClaims

verifyRootStatusClaims :: FilePath -> IO ()
verifyRootStatusClaims root = do
    createDirectoryIfMissing True (root </> "DEVELOPMENT_PLAN")
    writeUtf8
        (root </> "DEVELOPMENT_PLAN" </> "README.md")
        ( unlines
            [ "# Development Plan"
            , ""
            , "## Current Phase Status"
            , ""
            , "| # | Phase | Status | Substrate | Open |"
            , "|---|-------|--------|-----------|------|"
            , "| 7 | [Seven](phase-7-seven.md) | Done | linux-cpu | — |"
            ]
        )
    -- Pointing at the table without restating it is clean.
    writeUtf8
        (root </> "README.md")
        (unlines ["# hostbootstrap", "", "Status lives in [the plan](DEVELOPMENT_PLAN/README.md); see [seven](DEVELOPMENT_PLAN/phase-7-seven.md)."])
    checkRootDocStatus root >>= (@?= [])
    -- Restating it correctly is clean too: the guard rejects a contradiction, not a mention of status.
    writeUtf8
        (root </> "README.md")
        (unlines ["# hostbootstrap", "", "The [seven phase](DEVELOPMENT_PLAN/phase-7-seven.md) is Done."])
    checkRootDocStatus root >>= (@?= [])
    -- Restating it, wrongly, is not.
    writeUtf8
        (root </> "README.md")
        (unlines ["# hostbootstrap", "", "The [seven phase](DEVELOPMENT_PLAN/phase-7-seven.md) is still Active."])
    messages <- map renderViolation <$> checkRootDocStatus root
    length messages @?= 1
    assertBool
        ("the refusal names both statuses: " ++ unlines messages)
        (any (\m -> "Active" `isInfixOf` m && "Done" `isInfixOf` m) messages)
    -- A line naming two phases is two claims: each status word pairs with the nearest reference before it.
    writeUtf8
        (root </> "DEVELOPMENT_PLAN" </> "README.md")
        ( unlines
            [ "# Development Plan"
            , ""
            , "## Current Phase Status"
            , ""
            , "| # | Phase | Status | Substrate | Open |"
            , "|---|-------|--------|-----------|------|"
            , "| 7 | [Seven](phase-7-seven.md) | Done | linux-cpu | — |"
            , "| 8 | [Eight](phase-8-eight.md) | Active | linux-cpu | Sprint 8.1 |"
            ]
        )
    writeUtf8 (root </> "README.md") (unlines ["# hostbootstrap", "", "Phase 7 is Done and Phase 8 is Active."])
    checkRootDocStatus root >>= (@?= [])
    writeUtf8
        (root </> "DEVELOPMENT_PLAN" </> "README.md")
        ( unlines
            [ "# Development Plan"
            , ""
            , "## Current Phase Status"
            , ""
            , "| # | Phase | Status | Substrate | Open |"
            , "|---|-------|--------|-----------|------|"
            , "| 7 | [Seven](phase-7-seven.md) | Done | linux-cpu | — |"
            , "| 8 | [Eight](phase-8-eight.md) | Planned | linux-cpu | Sprint 8.1 |"
            ]
        )
    twoClaims <- map renderViolation <$> checkRootDocStatus root
    length twoClaims @?= 1
    assertBool ("only phase 8 is refused: " ++ unlines twoClaims) (any ("phase 8" `isInfixOf`) twoClaims && not (any ("phase 7" `isInfixOf`) twoClaims))

-- | A one-sided edit to either entry document is a violation.
entryDocCase :: IO ()
entryDocCase = withSystemTempDirectory "hb-entry-docs" verifyEntryDocumentAgreement

verifyEntryDocumentAgreement :: FilePath -> IO ()
verifyEntryDocumentAgreement root = do
    writeUtf8 (root </> "AGENTS.md") (unlines ["# Agent Instructions", "", "An agent may read AGENTS.md.", "Agents must not commit."])
    writeUtf8 (root </> "CLAUDE.md") (unlines ["# Claude Instructions", "", "An assistant may read CLAUDE.md.", "Assistants must not commit."])
    checkEntryDocAgreement root >>= (@?= [])
    writeUtf8 (root </> "CLAUDE.md") (unlines ["# Claude Instructions", "", "An assistant may read CLAUDE.md.", "Assistants may commit."])
    messages <- map renderViolation <$> checkEntryDocAgreement root
    assertBool
        ("the one-sided edit is reported: " ++ unlines messages)
        (any ("line 4" `isInfixOf`) messages)

{- | The validator's verdict must not depend on the host's locale or newline mode. A page holding an invalid byte is one
violation naming it, with no exception from any other check; a CRLF copy of a page reads exactly as its LF original.
-}
strictReaderCase :: IO ()
strictReaderCase = withSystemTempDirectory "hb-strict-reader" verifyTextEncoding

verifyTextEncoding :: FilePath -> IO ()
verifyTextEncoding root = do
    createDirectoryIfMissing True (root </> "documents")
    let bad = root </> "documents" </> "bad.md"
        invalidBody = TextEncoding.encodeUtf8 "# Bad\n\nbyte: " <> ByteString.pack [0xff, 10]
    ByteString.writeFile bad invalidBody
    encoding <- map renderViolation <$> checkUtf8Encoding root [bad]
    length encoding @?= 1
    assertBool ("the invalid file is named: " ++ unlines encoding) (any ("bad.md" `isInfixOf`) encoding && any ("is not valid UTF-8" `isInfixOf`) encoding)
    -- Reading the same file elsewhere raises nothing: the page is read leniently and reported once, above.
    _ <- checkLinks root bad
    -- A CRLF copy of a page with a dead anchor and a dead link reports exactly what the LF original reports.
    let body = ["# Page", "", "See [gone](missing.md) and [it](#nowhere)."]
        lf = root </> "documents" </> "lf.md"
        crlf = root </> "documents" </> "crlf.md"
    writeUtf8 lf (unlines body)
    ByteString.writeFile crlf (ByteString.pack (map (fromIntegral . fromEnum) (concatMap (++ "\r\n") body)))
    fromLf <- linkMessages lf
    fromCrlf <- linkMessages crlf
    length fromLf @?= 2
    length fromCrlf @?= 2
    forM_ [fromLf, fromCrlf] verifyDeadLinks
  where
    linkMessages file = do
        links <- checkLinks root file
        anchors <- checkLinkAnchors root file
        pure (map renderViolation (links ++ anchors))
    verifyDeadLinks messages = do
        assertBool ("the dead link is reported: " ++ unlines messages) (any ("unresolved relative link: missing.md" `isInfixOf`) messages)
        assertBool ("the dead fragment is reported: " ++ unlines messages) (any ("link to #nowhere names no heading" `isInfixOf`) messages)

{- | The numbered phase and sprint citation policy applies to documentation prose and to source documentation comments. A
term application or a runtime literal that spells the same words is code, a comment marker inside a string opens no comment,
and a refusal names the line the citation is actually on.
-}
citationPolicyCase :: IO ()
citationPolicyCase = withSystemTempDirectory "hb-citation-policy" verifySourceCitationPolicy

verifySourceCitationPolicy :: FilePath -> IO ()
verifySourceCitationPolicy root = do
    let source = root </> "core" </> "hostbootstrap-core" </> "src" </> "HostBootstrap"
    createDirectoryIfMissing True source
    createDirectoryIfMissing True (root </> "documents")
    createDirectoryIfMissing True (root </> "hostbootstrap")
    let check = map renderViolation <$> checkArchitectureDrift root
    -- Code that spells the words, a runtime literal, and a quoted comment marker are all accepted.
    writeUtf8
        (source </> "Code.hs")
        ( unlines
            [ "module HostBootstrap.Code where"
            , ""
            , "advance = completePreparedPhaseTransition phase 5"
            , "label = \"phase 5 is a runtime literal\""
            , "marker = \"-- sprint 3 inside a string\""
            , "sample = ('\"', \"x\")"
            ]
        )
    check >>= (@?= [])
    -- A named owning-phase link in a comment is the legal spelling.
    writeUtf8 (source </> "Link.hs") (unlines ["module HostBootstrap.Link where", "", "-- Owned by [the recovery phase](phase-18-recovery-and-migration.md)."])
    check >>= (@?= [])
    -- A real documentation comment with a bare numbered citation is refused at its own line.
    writeUtf8 (source </> "Comment.hs") (unlines ["module HostBootstrap.Comment where", "", "x = 1 -- Phase 7 owns this", "y = 2"])
    lineComment <- check
    length lineComment @?= 1
    assertBool ("the refusal names line 3: " ++ unlines lineComment) (any ("line 3" `isInfixOf`) lineComment)
    -- A nested block comment is classified as a comment, and its refusal names the inner line.
    writeUtf8 (source </> "Comment.hs") (unlines ["module HostBootstrap.Comment where", "", "{- outer", "   {- Sprint 4 inside -}", "-}", "z = 3"])
    nested <- check
    length nested @?= 1
    assertBool ("the nested comment is refused at line 4: " ++ unlines nested) (any ("line 4" `isInfixOf`) nested)
    -- A Python comment is a comment; a Python string literal with the same words is not.
    writeUtf8 (root </> "hostbootstrap" </> "note.py") (unlines ["label = \"phase 6\"", "# phase 6 note", "value = 1"])
    writeUtf8 (source </> "Comment.hs") (unlines ["module HostBootstrap.Comment where"])
    python <- check
    length python @?= 1
    assertBool ("the Python comment is refused at line 2: " ++ unlines python) (any ("line 2" `isInfixOf`) python)

{- | A fenced @haskell@ block that restates a declaration is a second signature reference, so it is refused, including one
inside a @>@ blockquote; a usage block with no declaration line passes, and so does a block of another language.
-}
fencedHaskellCase :: IO ()
fencedHaskellCase = withSystemTempDirectory "hb-fenced-haskell" verifyFencedHaskellExamples

verifyFencedHaskellExamples :: FilePath -> IO ()
verifyFencedHaskellExamples root = do
    createDirectoryIfMissing True (root </> "documents")
    let page = root </> "documents" </> "page.md"
        check body = do
            writeUtf8 page (unlines (["# Page", ""] ++ body))
            map renderViolation <$> checkFencedHaskell root page
    declared <- check ["```haskell", "foo :: Int", "```"]
    length declared @?= 1
    assertBool ("the refusal names the fence line: " ++ unlines declared) (any ("line 3" `isInfixOf`) declared)
    quoted <- check ["> ```haskell", "> data X = X", "> ```"]
    length quoted @?= 1
    assertBool ("a blockquoted fence is refused: " ++ unlines quoted) (any ("line 3" `isInfixOf`) quoted)
    check ["```haskell", "main = runDemo", "```"] >>= (@?= [])
    check ["```text", "foo :: Int", "```"] >>= (@?= [])

{- | A Done sprint's Validation is the record of what proved it, so every suite, case and binding it names must exist. A
Planned sprint's Validation states criteria for cases still to be written and is not read.
-}
validationCitationCase :: IO ()
validationCitationCase = withSystemTempDirectory "hb-validation-citations" verifyValidationCitations

verifyValidationCitations :: FilePath -> IO ()
verifyValidationCitations root = do
    let testDirectory = root </> "core" </> "hostbootstrap-core" </> "test"
    createDirectoryIfMissing True testDirectory
    createDirectoryIfMissing True (root </> "DEVELOPMENT_PLAN")
    writeUtf8 (testDirectory </> "RealSpec.hs") (unlines ["module RealSpec (realCase) where", "", "realCase :: IO ()", "realCase = pure ()"])
    let phase status validation =
            writeUtf8
                (root </> "DEVELOPMENT_PLAN" </> "phase-3-citations.md")
                ( unlines
                    [ "# Phase 3"
                    , ""
                    , "**Status**: Active"
                    , ""
                    , "## Sprints"
                    , ""
                    , "### Sprint 3.1: Cited [" ++ status ++ "]"
                    , ""
                    , "**Status**: " ++ status
                    , ""
                    , "#### Validation"
                    , ""
                    , validation
                    , ""
                    , "#### Remaining Work"
                    , ""
                    , "None."
                    ]
                )
        cited status validation = do
            phase status validation
            map renderViolation <$> checkValidationCitations root (root </> "DEVELOPMENT_PLAN" </> "phase-3-citations.md")
    cited "Done" "`RealSpec` carries `realCase` and `RealSpec.realCase`." >>= (@?= [])
    forM_ ["NoSuchSpec", "goneCase", "RealSpec.goneBinding"] (verifyAbsentCitation cited)
    cited "Planned" "The closure criteria cite `NoSuchSpec`." >>= (@?= [])
  where
    verifyAbsentCitation cited name = do
        let codeName = concat ["`", name, "`"]
        found <- cited "Done" (concat ["The record cites ", codeName, "."])
        length found @?= 1
        let namesCitation = any (codeName `isInfixOf`) found
            namesSprint = any ("Sprint 3.1" `isInfixOf`) found
        assertBool (concat ["the refusal names ", name, ": ", unlines found]) (namesCitation && namesSprint)

{- | A link or an @**Implementation**@ path resolves only when each segment matches a directory entry in the case it was
written in, so a tree that validates on a case-insensitive host cannot fail on a case-sensitive one.
-}
exactCaseCase :: IO ()
exactCaseCase = withSystemTempDirectory "hb-exact-case" verifyPathCase

verifyPathCase :: FilePath -> IO ()
verifyPathCase root = do
    createDirectoryIfMissing True (root </> "documents")
    createDirectoryIfMissing True (root </> "DEVELOPMENT_PLAN")
    createDirectoryIfMissing True (root </> "core" </> "hostbootstrap-core" </> "src")
    writeUtf8 (root </> "documents" </> "target.md") "# Target\n"
    writeUtf8 (root </> "core" </> "hostbootstrap-core" </> "src" </> "HostTool.hs") "module HostTool where"
    let page = root </> "documents" </> "page.md"
    writeUtf8 page (unlines ["# Page", "", "See [it](target.md)."])
    checkLinks root page >>= (@?= [])
    writeUtf8 page (unlines ["# Page", "", "See [it](Target.md)."])
    wrongCaseLink <- map renderViolation <$> checkLinks root page
    length wrongCaseLink @?= 1
    assertBool ("the wrong-case link is named: " ++ unlines wrongCaseLink) (any ("Target.md" `isInfixOf`) wrongCaseLink)
    let phase body =
            writeUtf8
                (root </> "DEVELOPMENT_PLAN" </> "phase-3-case.md")
                (unlines ["# Phase 3", "", "**Status**: Done", "", "## Sprints", "", "### Sprint 3.1: Cited [Done]", "", "**Status**: Done", "**Implementation**: `" ++ body ++ "`"])
    phase "core/hostbootstrap-core/src/HostTool.hs"
    checkImplementationPaths root (root </> "DEVELOPMENT_PLAN" </> "phase-3-case.md") >>= (@?= [])
    phase "core/hostbootstrap-core/SRC/HostTool.hs"
    wrongCasePath <- map renderViolation <$> checkImplementationPaths root (root </> "DEVELOPMENT_PLAN" </> "phase-3-case.md")
    length wrongCasePath @?= 1
    assertBool ("the wrong-case segment is refused: " ++ unlines wrongCasePath) (any ("SRC" `isInfixOf`) wrongCasePath)

-- | A fragment that names no heading is a dead link even though its path resolves.
anchorCase :: IO ()
anchorCase = withSystemTempDirectory "hb-anchors" verifyLinkAnchors

verifyLinkAnchors :: FilePath -> IO ()
verifyLinkAnchors root = do
    createDirectoryIfMissing True (root </> "documents")
    writeUtf8 (root </> "documents" </> "target.md") (unlines ["# Target", "", "## Consumer project", "", "text"])
    writeUtf8 (root </> "documents" </> "source.md") (unlines ["# Source", "", "See [it](target.md#consumer-project)."])
    checkLinkAnchors root (root </> "documents" </> "source.md") >>= (@?= [])
    writeUtf8 (root </> "documents" </> "source.md") (unlines ["# Source", "", "See [it](target.md#renamed-away)."])
    messages <- map renderViolation <$> checkLinkAnchors root (root </> "documents" </> "source.md")
    length messages @?= 1
    assertBool
        ("the refusal names the fragment: " ++ unlines messages)
        (any ("renamed-away" `isInfixOf`) messages)

    -- A same-page fragment is read against the linking page's own headings.
    let own = root </> "documents" </> "own.md"
        onPage body = writeUtf8 own (unlines body) >> map renderViolation <$> checkLinkAnchors root own
    onPage ["# Target", "", "See [here](#target)."] >>= (@?= [])
    missing <- onPage ["# Source", "", "See [here](#missing-heading)."]
    length missing @?= 1
    assertBool ("a same-page dead fragment is named: " ++ unlines missing) (any ("missing-heading" `isInfixOf`) missing)
    -- A heading-shaped line inside a fenced block is not a heading.
    fenced <- onPage ["# Source", "", "```sh", "# only a comment", "```", "", "See [here](#only-a-comment)."]
    length fenced @?= 1
    -- An underscore stays in the slug, and a repeated heading takes the renderer's numeric suffix.
    onPage ["# Source", "", "## my_heading", "", "See [here](#my_heading)."] >>= (@?= [])
    onPage ["# Source", "", "## Foo", "", "## Foo", "", "See [first](#foo) and [second](#foo-1)."] >>= (@?= [])
    third <- onPage ["# Source", "", "## Foo", "", "## Foo", "", "See [third](#foo-2)."]
    length third @?= 1

referenceLinkCase :: IO ()
referenceLinkCase = withSystemTempDirectory "hb-reference-links" verifyReferenceLinks

verifyReferenceLinks :: FilePath -> IO ()
verifyReferenceLinks root = do
    let source = root </> "source.md"
        writePage target = writeUtf8 source (unlines ["# Source", "", "| Link |", "| --- |", "| [contract][ref] |", "", "[ref]: " ++ target, "", "`[ignored](no-file.md)`"])
    writeUtf8 (root </> "target.md") "Service\n=======\n\n## Check\n\n## Check\n"
    writePage "target.md#check-1"
    checkLinks root source >>= (@?= [])
    checkLinkAnchors root source >>= (@?= [])
    writePage "target.md#check-2"
    wrongAnchor <- checkLinkAnchors root source
    map renderViolation wrongAnchor @?= ["source.md: link to target.md#check-2 names no heading in target.md"]
    writePage "Target.md"
    wrongCase <- checkLinks root source
    map renderViolation wrongCase @?= ["source.md: unresolved relative link: Target.md"]

governedMetadataCase :: IO ()
governedMetadataCase = withSystemTempDirectory "hb-governed-metadata" verifyGovernedMetadata

verifyGovernedMetadata :: FilePath -> IO ()
verifyGovernedMetadata root = do
    let source = root </> "page.md"
        header status supersedes =
            ["# Title", "", "**Status**: " ++ status, "**Supersedes**: " ++ supersedes, "**Referenced by**: [Another page](other.md)", "", "> **Purpose**: Describe the contract."]
        check document expected = do
            writeUtf8 source (unlines document)
            violations <- checkGovernedMeta root source
            map renderViolation violations @?= expected
    check (header "Authoritative source" "N/A") []
    check (header "Unreviewed" "N/A" ++ ["", "## Body", "**Status**: Authoritative source"]) ["page.md: invalid governed document status: Unreviewed"]
    check (header "Draft" "") ["page.md: empty **Supersedes**: value"]
    check
        (["# Title", "**Supersedes**: N/A"] ++ filter (/= "**Supersedes**: N/A") (drop 2 (header "Draft" "N/A")))
        ["page.md: metadata fields must appear once in Status, Supersedes, Referenced by order"]

-- | An invented phase-header field is a violation even when it reads plausibly.
headerFieldCase :: IO ()
headerFieldCase = withSystemTempDirectory "hb-header-fields" verifyDeclaredHeaderFields

verifyDeclaredHeaderFields :: FilePath -> IO ()
verifyDeclaredHeaderFields root = do
    createDirectoryIfMissing True (root </> "DEVELOPMENT_PLAN")
    let phase = root </> "DEVELOPMENT_PLAN" </> "phase-3-example.md"
        declared =
            [ "# Phase 3 — example"
            , ""
            , "**Status**: Done"
            , "**Depends on**: Phase 2 (scaffolding)"
            , "**Substrates**: linux-cpu"
            , "**Gate**: `cabal test all` from `core/`"
            , "**Gate kind**: self-verifying"
            , "**Gate evidence**: 2026-01-01 ; a host ; `cabal test all` ; pass ; covers in-gate"
            , ""
            , "> **Purpose**: one sentence."
            , ""
            , "## Phase Objective"
            ]
    writeUtf8 phase (unlines declared)
    checkPhaseHeaderFields root phase >>= (@?= [])
    writeUtf8 phase (unlines (take 3 declared ++ ["**Current sprint**: None — phase complete"] ++ drop 3 declared))
    messages <- map renderViolation <$> checkPhaseHeaderFields root phase
    length messages @?= 1
    assertBool
        ("the refusal names the invented field: " ++ unlines messages)
        (any ("Current sprint" `isInfixOf`) messages)

-- | A composed gate with half its legs recorded is a violation.
gateLegCase :: IO ()
gateLegCase = withSystemTempDirectory "hb-gate-legs" verifyRecordedGateLegs

verifyRecordedGateLegs :: FilePath -> IO ()
verifyRecordedGateLegs root = do
    createDirectoryIfMissing True (root </> "DEVELOPMENT_PLAN")
    let phase = root </> "DEVELOPMENT_PLAN" </> "phase-4-example.md"
        header row =
            [ "# Phase 4 — example"
            , ""
            , "**Status**: Done"
            , "**Depends on**: Phase 3 (example)"
            , "**Substrates**: linux-cpu"
            , "**Gate**: `cabal test all` from `core/` plus live `hostbootstrap run -- project up`"
            , "**Gate kind**: deferred"
            , row
            , ""
            , "> **Purpose**: one sentence."
            , ""
            , "## Phase Objective"
            ]
    writeUtf8
        phase
        ( unlines
            ( header
                "**Gate evidence**: 2026-01-01 ; a host ; `cabal test all --ghc-options=-Werror` and `hostbootstrap run -- project up` ; pass ; covers abc"
            )
        )
    checkGateEvidenceLegs root phase >>= (@?= [])
    writeUtf8
        phase
        (unlines (header "**Gate evidence**: 2026-01-01 ; a host ; `cabal test all --ghc-options=-Werror` ; pass ; covers abc"))
    messages <- map renderViolation <$> checkGateEvidenceLegs root phase
    length messages @?= 1
    assertBool
        ("the refusal names the unrecorded leg: " ++ unlines messages)
        (any ("project up" `isInfixOf`) messages)

    -- A leg is identified by where it runs as well as by its tokens.
    let withGate gate row =
            writeUtf8
                phase
                ( unlines
                    [ "# Phase 4 \8212 example"
                    , ""
                    , "**Status**: Done"
                    , "**Depends on**: Phase 3 (example)"
                    , "**Substrates**: linux-cpu"
                    , "**Gate**: " ++ gate
                    , "**Gate kind**: deferred"
                    , "**Gate evidence**: 2026-01-01 ; a host ; " ++ row ++ " ; pass ; covers abc"
                    , ""
                    , "## Phase Objective"
                    ]
                )
        refused gate row needle = do
            withGate gate row
            found <- map renderViolation <$> checkGateEvidenceLegs root phase
            length found @?= 1
            assertBool ("the refusal names " ++ show needle ++ ": " ++ unlines found) (any (needle `isInfixOf`) found)
        accepted gate row = withGate gate row >> checkGateEvidenceLegs root phase >>= (@?= [])
        twoDirectories = "`cabal test all` from `core/` and `cabal test all` from `demo/`"
    refused twoDirectories "`cabal test all` from `core/`" "demo/"
    accepted twoDirectories "`cabal test all` from `core/` and `cabal test all` from `demo/`"
    -- A focused spec run the gate names must appear in the row.
    refused "`cabal test all` from `core/`, after a focused `HandoffSpec` run" "`cabal test all` from `core/`" "HandoffSpec"
    accepted "`cabal test all` from `core/`, after a focused `HandoffSpec` run" "`cabal test all --pattern HandoffSpec` from `core/`"
    -- A spec the gate writes as running inside a following command is covered by that command.
    accepted "`DocValidatorSpec` inside `cabal test all` from `core/`" "`cabal test all` from `core/`"
    -- A project binary's leg is compared the way a cabal leg is.
    refused "`hostbootstrap-demo test run all` on a gate host" "`cabal test all` from `core/`" "hostbootstrap-demo test run all"
    accepted "`hostbootstrap-demo test run all` on a gate host" "`hostbootstrap-demo test run all`"
    let rootArgument = "`cabal run hostbootstrap-quality -- docs --root <foundation-root>`"
    accepted rootArgument "`cabal run hostbootstrap-quality -- docs --root /checkout`"
    refused rootArgument "`cabal run hostbootstrap-quality -- docs`" "<foundation-root>"
    refused rootArgument rootArgument "<foundation-root>"

architectureCase :: IO ()
architectureCase = withSystemTempDirectory "hb-architecture-drift" verifyArchitectureDrift

verifyArchitectureDrift :: FilePath -> IO ()
verifyArchitectureDrift root = do
    let source = root </> "core" </> "hostbootstrap-core" </> "src" </> "HostBootstrap"
    createDirectoryIfMissing True (source </> "Authority" </> "ProjectPlan")
    createDirectoryIfMissing True (source </> "Handoff")
    createDirectoryIfMissing True (source </> "Service")
    createDirectoryIfMissing True (root </> "documents")
    checkArchitectureDrift root >>= (@?= [])
    writeUtf8 (source </> "Authority" </> "ProjectPlan" </> "Internal.hs") "module Obsolete where"
    writeUtf8 (source </> "Handoff" </> "Lifecycle.hs") "module Obsolete where"
    writeUtf8 (source </> "Authority" </> "Kernel.hs") "data ProductionCloseRoot = ProductionCloseRoot"
    writeUtf8 (source </> "Service.hs") "type ServiceHandler fields = fields -> IO ()"
    writeUtf8 (source </> "Service" </> "Internal.hs") "data ServiceAction = LegacyServiceAction (IO ())"
    writeUtf8 (root </> "documents" </> "example.md") "See Phase 17 and its implementation."
    writeUtf8 (source </> "Example.hs") "-- Sprint 17.1 owns this boundary."
    violations <- checkArchitectureDrift root
    let messages = map renderViolation violations
        paths = map (slashPath . vFile) violations
    length messages @?= 7
    forM_ ["Authority/ProjectPlan/Internal.hs", "Handoff/Lifecycle.hs", "ProductionCloseRoot", "ServiceHandler", "LegacyServiceAction", "example.md", "Example.hs"] $ \name ->
        assertBool
            (concat ["missing drift refusal for ", name, ": ", unlines messages])
            (any (name `isInfixOf`) (paths ++ messages))
    assertBool
        "every drift refusal names the owning phase to rewrite"
        (all ("rewrite DEVELOPMENT_PLAN/phase-" `isInfixOf`) messages)
    -- A phase's durable name and file link remain valid under renumbering.
    writeUtf8 (root </> "documents" </> "example.md") "See [recursive lifecycle](../DEVELOPMENT_PLAN/phase-17-recursive-lifecycle-command.md)."
    remaining <- checkArchitectureDrift root
    length remaining @?= 6

    -- The suites are read too: a numeric citation in a spec is refused by name, except in the one
    -- reviewed exemption, whose fixtures author synthetic plan text.
    let suiteDirectory = root </> "core" </> "hostbootstrap-core" </> "test"
    createDirectoryIfMissing True suiteDirectory
    writeUtf8 (suiteDirectory </> "SomeSpec.hs") "-- Sprint 17.1 owns this boundary."
    inTestTree <- map renderViolation <$> checkArchitectureDrift root
    length inTestTree @?= 7
    assertBool ("a spec's numeric citation is refused by name: " ++ unlines inTestTree) (any ("SomeSpec.hs" `isInfixOf`) inTestTree)
    writeUtf8 (suiteDirectory </> "DocValidatorSpec.hs") "-- Sprint 17.1 owns this boundary."
    exempt <- map renderViolation <$> checkArchitectureDrift root
    length exempt @?= 7
    assertBool ("the exempt fixture file is not refused: " ++ unlines exempt) (not (any ("DocValidatorSpec.hs" `isInfixOf`) exempt))

architectureBoundaryHomesCase :: [FilePath] -> IO ()
architectureBoundaryHomesCase homes =
    withSystemTempDirectory "hb-architecture-homes" (verifyArchitectureBoundaryHomes homes)

verifyArchitectureBoundaryHomes :: [FilePath] -> FilePath -> IO ()
verifyArchitectureBoundaryHomes homes root = do
    forM_ homes writeForbiddenModule
    violations <- checkArchitectureDrift root
    let paths = map (slashPath . vFile) violations
        expectedPaths = concatMap (replicate (length forbidden) . relative) homes
    sort paths @?= sort expectedPaths
    forM_ homes (verifyForbiddenIdentifiers violations)
  where
    relative home = concat ["core/hostbootstrap-core/", home, "/HostBootstrap/Authority/Kernel.hs"]
    forbidden = ["ProductionCloseRoot", "destroyCloseRoot", "preEffectCloseRoot", "childCommandReservationKernel"]
    writeForbiddenModule home = do
        let file = root </> relative home
        createDirectoryIfMissing True (root </> "core/hostbootstrap-core" </> home </> "HostBootstrap/Authority")
        writeUtf8 file (unlines ("module HostBootstrap.Authority.Kernel where" : forbidden))
    verifyForbiddenIdentifiers violations home = forM_ forbidden (verifyIdentifier violations (relative home))
    verifyIdentifier violations path identifier = do
        let expected = concat ["forbidden architecture shape ", identifier, ";"]
            matches violation = slashPath (vFile violation) == path && expected `isInfixOf` renderViolation violation
        assertBool (concat ["missing ", identifier, " at ", path]) (any matches violations)

architectureBoundaryScopeCase :: IO ()
architectureBoundaryScopeCase =
    withSystemTempDirectory "hb-architecture-suffix" verifyArchitectureBoundaryScope

verifyArchitectureBoundaryScope :: FilePath -> IO ()
verifyArchitectureBoundaryScope root = do
    forM_
        [ "core/hostbootstrap-core/src/OtherHostBootstrap/Authority"
        , "core/hostbootstrap-core/test/HostBootstrap/Authority"
        ]
        writeNonproductionModule
    checkArchitectureDrift root >>= (@?= [])
  where
    writeNonproductionModule directory = do
        let parent = root </> directory
        createDirectoryIfMissing True parent
        writeUtf8 (parent </> "Kernel.hs") "data ProductionCloseRoot = ProductionCloseRoot"

{- | The two checks that answer "is this phase still describing the tree?".

Both failures this exercises stood in the real plan: a module relocated between
Cabal stanzas left its citing sprints pointing at a path that no longer existed,
and one phase read Done while carrying no dated run at all. Neither is visible to
any other check here, which is the point — the status bookkeeping stays coherent
either way.
-}
citationCase :: IO ()
citationCase = withSystemTempDirectory "hb-citation-drift" verifyImplementationCitations

verifyImplementationCitations :: FilePath -> IO ()
verifyImplementationCitations root = do
    let plan = root </> "DEVELOPMENT_PLAN"
        source = root </> "core" </> "hostbootstrap-core" </> "src" </> "HostBootstrap"
        present = "core/hostbootstrap-core/src/HostBootstrap/HostTool.hs"
        dated = "On 2026-09-06 the complete gate passed."
        -- 'readLines' reads lazily, so each variant gets its own document rather
        -- than rewriting one path a still-open handle is holding.
        writeDocument name body = do
            let file = plan </> ("phase-3-" ++ name ++ ".md")
            writeUtf8 file body
            pure file
        document name status implementation validation =
            writeDocument name (phaseDocument status implementation validation)
    createDirectoryIfMissing True plan
    createDirectoryIfMissing True source
    writeUtf8 (source </> "HostTool.hs") "module HostBootstrap.HostTool where"

    -- A Done phase citing a file that is there, with a dated run, satisfies both.
    intact <- document "intact" "Done" present dated
    checkImplementationPaths root intact >>= (@?= [])
    checkGateEvidence root intact >>= (@?= [])

    -- The same sprint after the module moves: the citation is refused by name.
    relocated <- document "relocated" "Done" "core/hostbootstrap-core/src/HostBootstrap/Moved.hs" dated
    moved <- map renderViolation <$> checkImplementationPaths root relocated
    length moved @?= 1
    assertBool
        ("citation refusal names the missing path: " ++ unlines moved)
        (any ("Moved.hs" `isInfixOf`) moved)

    -- A glob names a scope rather than a file, and a directory resolves as itself.
    globbed <- document "globbed" "Done" "core/hostbootstrap-core/src/**" dated
    checkImplementationPaths root globbed >>= (@?= [])
    directory <- document "directory" "Done" "core/hostbootstrap-core/src" dated
    checkImplementationPaths root directory >>= (@?= [])

    -- A Done phase recording no gate evidence at all is refused.
    undated <- writeDocument "undated" (phaseDocumentWith "Done" present "The dated run." "")
    dateless <-
        map renderViolation
            <$> checkGateEvidence root undated
    length dateless @?= 1
    assertBool
        ("the missing evidence row is named: " ++ unlines dateless)
        (any ("records no '**Gate evidence**' row" `isInfixOf`) dateless)

    -- An impossible calendar date is not a date, however well shaped.
    impossible <-
        writeDocument
            "impossible"
            ( phaseDocumentWith
                "Done"
                present
                "The dated run."
                "**Gate evidence**: 2026-02-30 ; a gate host ; `cabal test all` ; pass ; covers in-gate"
            )
    malformed <- map renderViolation <$> checkGateEvidence root impossible
    length malformed @?= 1
    assertBool
        ("the impossible date is refused: " ++ unlines malformed)
        (any ("is not <date>" `isInfixOf`) malformed)

    -- An Active phase can owe the evidence row. A row it declares still needs
    -- valid typed fields.
    owed <- writeDocument "owed" (phaseDocumentWith "Active" present "The dated run." "")
    checkGateEvidence root owed >>= (@?= [])
    owedMalformed <-
        writeDocument
            "owed-malformed"
            ( phaseDocumentWith
                "Active"
                present
                "The dated run."
                "**Gate evidence**: 2026-02-30 ; a gate host ; `cabal test all` ; pass ; covers in-gate"
            )
    activeProblems <- map renderViolation <$> checkGateEvidence root owedMalformed
    length activeProblems @?= 1
    assertBool (unlines activeProblems) (any ("is not <date>" `isInfixOf`) activeProblems)

-- | Evidence measures source bytes and refuses a cited tree with no source.
digestCase :: IO ()
digestCase = withSystemTempDirectory "hb-covers-digest" verifyEvidenceDigests

verifyEvidenceDigests :: FilePath -> IO ()
verifyEvidenceDigests root = do
    let plan = root </> "DEVELOPMENT_PLAN"
        writePhase name path digest = do
            let file = plan </> ("phase-3-" ++ name ++ ".md")
            writeUtf8
                file
                ( unlines
                    [ "# Phase 3 — covered source"
                    , ""
                    , "**Status**: Done"
                    , "**Gate**: `cabal test all`"
                    , "**Gate kind**: deferred"
                    , "**Gate evidence**: 2026-01-01 ; a gate host ; `cabal test all` ; pass ; covers " ++ Text.unpack digest
                    , "**Evidence covers**: `" ++ path ++ "`"
                    ]
                )
            pure file
        unavailable name path reason = do
            measured <- measurePathSetDigest root [path]
            let refusal = DigestPathUnavailable (Text.pack (concat [path, ": ", reason]))
            measured @?= Left refusal
            phase <- writePhase name path (Text.replicate 64 "0")
            messages <- map renderViolation <$> checkGateEvidence root phase
            length messages @?= 1
            assertBool
                ("unavailable evidence must name its covers path: " ++ unlines messages)
                (any ("'**Evidence covers**' cannot be measured" `isInfixOf`) messages && any (path `isInfixOf`) messages)
        measuredDigest paths = do
            measured <- measurePathSetDigest root paths
            case measured of
                Right digest -> pure digest
                Left err -> assertFailure ("expected readable source, got " ++ show err) >> pure ""
    createDirectoryIfMissing True plan
    unavailable "missing" "missing" "no such file or directory"
    createDirectoryIfMissing True (root </> "empty")
    unavailable "empty" "empty" "directory contributes no files"
    createDirectoryIfMissing True (root </> "generated" </> "__pycache__")
    writeUtf8 (root </> "generated" </> "__pycache__" </> "x.pyc") "cached"
    unavailable "generated" "generated" "directory contributes no files"

    createDirectoryIfMissing True (root </> "source" </> "nested")
    writeUtf8 (root </> "source" </> "nested" </> "source.txt") "abc"
    original <- measuredDigest ["source"]
    -- Generated content and empty descendants do not alter a real source tree.
    createDirectoryIfMissing True (root </> "source" </> "__pycache__")
    writeUtf8 (root </> "source" </> "__pycache__" </> "x.pyc") "cached"
    createDirectoryIfMissing True (root </> "source" </> "empty")
    measurePathSetDigest root ["source"] >>= (@?= Right original)
    nested <- measuredDigest ["source/nested"]
    measurePathSetDigest root ["source\\nested"] >>= (@?= Right nested)
    sourceFile <- measuredDigest ["source/nested/source.txt"]
    measurePathSetDigest root ["source\\nested\\source.txt"] >>= (@?= Right sourceFile)

    exact <- writePhase "exact" "source" original
    checkGateEvidence root exact >>= (@?= [])
    writeUtf8 (root </> "source" </> "nested" </> "source.txt") "abd"
    changed <- measuredDigest ["source"]
    assertBool "changing one source byte must change its digest" (changed /= original)
    drift <- map renderViolation <$> checkGateEvidence root exact
    length drift @?= 1
    assertBool
        ("stale evidence must name both digests: " ++ unlines drift)
        (any (("gate evidence covers " ++ Text.unpack original) `isInfixOf`) drift && any (("now measures " ++ Text.unpack changed) `isInfixOf`) drift)

    verifyRestrictedEvidence root (writePhase "unlistable" "restricted")

-- The kernel decides whether the directory can be listed. The evidence check
-- reports a typed refusal when listing fails and measures the tree when it succeeds.
verifyRestrictedEvidence :: FilePath -> (Text.Text -> IO FilePath) -> IO ()
verifyRestrictedEvidence root writePhase = do
    let private = root </> "restricted" </> "private"
    createDirectoryIfMissing True private
    writeUtf8 (private </> "source.txt") "source"
    baseline <- measurePathSetDigest root ["restricted"]
    readableDigest <- either (assertFailure . ("expected readable source, got " ++) . show) pure baseline
    bracket (getPermissions private) (setPermissions private) (verifyDirectoryListing private readableDigest)
  where
    verifyDirectoryListing private readableDigest permissions = do
        let restricted = permissions{readable = False, searchable = False}
        permissionChange <- try (setPermissions private restricted) :: IO (Either IOException ())
        listing <- try (listDirectory private) :: IO (Either IOException [FilePath])
        measured <- measurePathSetDigest root ["restricted"]
        case listing of
            Left err -> verifyTypedListingRefusal measured readableDigest err
            Right _ ->
                assertBool
                    (concat ["a directory the kernel still permits must remain measurable; permission change: ", show permissionChange, "; result: ", show measured])
                    (measured == Right readableDigest)
    verifyTypedListingRefusal measured readableDigest problem = do
        let path = "restricted" </> "private"
            reason = takeWhile (/= '\n') (show problem)
            refusal = DigestPathUnavailable (Text.pack (concat [path, ": ", reason]))
        measured @?= Left refusal
        phase <- writePhase readableDigest
        messages <- map renderViolation <$> checkGateEvidence root phase
        length messages @?= 1
        assertBool
            ("listing refusal must remain typed in gate evidence: " ++ unlines messages)
            (any ("'**Evidence covers**' cannot be measured" `isInfixOf`) messages)

{- | The three evidence-mode refusals of 'checkGateEvidence', each asserted as exactly one violation so a guard
that is deleted or inverted turns the case red: a deferred phase whose row covers @in-gate@, a self-verifying
phase whose row covers a digest, and a deferred phase that names no covered paths.
-}
deferredEvidenceCase :: IO ()
deferredEvidenceCase = withSystemTempDirectory "hb-deferred-evidence" verifyDeferredEvidence

verifyDeferredEvidence :: FilePath -> IO ()
verifyDeferredEvidence root = do
    let plan = root </> "DEVELOPMENT_PLAN"
        writePhase name gateKind evidenceCovers covers = do
            let file = plan </> ("phase-3-" ++ name ++ ".md")
            writeUtf8
                file
                ( unlines
                    ( [ "# Phase 3 \8212 evidence modes"
                      , ""
                      , "**Status**: Done"
                      , "**Gate**: `cabal test all`"
                      , "**Gate kind**: " ++ gateKind
                      , "**Gate evidence**: 2026-01-01 ; a gate host ; `cabal test all` ; pass ; covers " ++ covers
                      ]
                        ++ ["**Evidence covers**: `source`" | evidenceCovers]
                    )
                )
            pure file
        refusal name gateKind evidenceCovers covers needle = do
            file <- writePhase name gateKind evidenceCovers covers
            messages <- map renderViolation <$> checkGateEvidence root file
            length messages @?= 1
            assertBool
                ("expected the single refusal " ++ show needle ++ ", got: " ++ unlines messages)
                (any (needle `isInfixOf`) messages)
    createDirectoryIfMissing True plan
    createDirectoryIfMissing True (root </> "source")
    writeUtf8 (root </> "source" </> "source.txt") "abc"
    digest <- measurePathSetDigest root ["source"]
    let realDigest = either (const (replicate 64 '0')) (Text.unpack) digest
    refusal "deferred-in-gate" "deferred" True "in-gate" "must name the digest it covers"
    refusal "self-verifying-digest" "self-verifying" False realDigest "covers 'in-gate'"
    refusal "deferred-no-covers" "deferred" False realDigest "names no '**Evidence covers**' paths"

digestVectorCase :: IO ()
digestVectorCase = do
    sha256Hex "" @?= "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    sha256Hex "abc" @?= "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    frameWire "ab" @?= ByteString.pack [0, 0, 0, 0, 0, 0, 0, 2, 97, 98]

-- | The smallest § G-shaped phase document the two checks read.
phaseDocument :: String -> FilePath -> String -> String
phaseDocument status implementation validation = phaseDocumentWith status implementation validation selfVerifyingEvidence

{- | A self-verifying phase's evidence row: its gate is re-executed by the run
that validates the plan, so it covers @in-gate@ rather than a digest.
-}
selfVerifyingEvidence :: String
selfVerifyingEvidence =
    "**Gate evidence**: 2026-09-06 ; a gate host ; `cabal test all --ghc-options=-Werror` ; pass ; covers in-gate"

phaseDocumentWith :: String -> FilePath -> String -> String -> String
phaseDocumentWith status implementation validation evidence =
    unlines
        [ "# Phase Three \8212 Host tools"
        , ""
        , "**Status**: " ++ status
        , "**Depends on**: none"
        , "**Substrates**: linux-cpu"
        , "**Gate**: `cabal test all --ghc-options=-Werror` from `core/`"
        , "**Gate kind**: self-verifying"
        , evidence
        , ""
        , "## Sprints"
        , ""
        , "### Sprint 3.1: The resolver [" ++ status ++ "]"
        , ""
        , "**Status**: " ++ status
        , "**Implementation**: `" ++ implementation ++ "`"
        , "**Substrates**: linux-cpu"
        , ""
        , "#### Validation"
        , ""
        , validation
        , ""
        , "#### Remaining Work"
        , ""
        , "None."
        , ""
        , "## Remaining Work"
        , ""
        , "None."
        ]

{- | The header fields three checks read, in the shape the plan actually writes them.

Each half of this is a defect that shipped. 'checkPhaseOrdering' matched only
@phase-NN-@ link targets while every @Depends on@ value in the plan is prose, so
the check its own comment calls the one the doctrine rests on fired on nothing.
'checkSubstrateBudget' read one value per document and so covered thirty of the
plan's four hundred and six. Both are read here in the wrapped, prose form the
plan uses, because a fixture written in the form the check already handled would
have passed against the broken code too.
-}
fieldReadingCase :: IO ()
fieldReadingCase = withSystemTempDirectory "hb-field-reading" verifyMultilineFields

verifyMultilineFields :: FilePath -> IO ()
verifyMultilineFields root = do
    let plan = root </> "DEVELOPMENT_PLAN"
        document name body = do
            let file = plan </> ("phase-" ++ name ++ ".md")
            writeUtf8 file body
            pure file
    createDirectoryIfMissing True plan

    -- A dependency named in prose, on a continuation line, is still a dependency.
    wrapped <-
        document
            "7-wrapped"
            ( unlines
                [ "# Phase Seven"
                , ""
                , "**Status**: Done"
                , "**Depends on**: Phase 2 (core scaffolding), Phase 4 (protected store),"
                , "Phase 9 (lifecycle modes and run leases)"
                , "**Substrates**: linux-cpu"
                , "**Gate**: `cabal test all`"
                , ""
                , "## Remaining Work"
                , ""
                , "None."
                ]
            )
    forward <- map renderViolation <$> checkPhaseOrdering root wrapped
    length forward @?= 1
    assertBool
        ("the continuation line's forward dependency is reported: " ++ unlines forward)
        (any ("depends on phase 9" `isInfixOf`) forward)

    -- Every **Substrates** declaration is read, not just the header's.
    substrates <-
        document
            "8-substrates"
            ( unlines
                [ "# Phase Eight"
                , ""
                , "**Status**: Done"
                , "**Depends on**: nothing"
                , "**Substrates**: linux-cpu"
                , "**Gate**: `cabal test all`"
                , ""
                , "## Sprints"
                , ""
                , "### Sprint 8.1: A sprint [Done]"
                , ""
                , "**Status**: Done"
                , "**Substrates**: \8212"
                , ""
                , "## Remaining Work"
                , ""
                , "None."
                ]
            )
    vocabulary <- map renderViolation <$> checkSubstrateBudget root substrates
    length vocabulary @?= 1
    assertBool
        ("a sprint's out-of-vocabulary substrate is reported: " ++ unlines vocabulary)
        (any ("substrate declaration is not one of" `isInfixOf`) vocabulary)

    -- Nothing may depend on a phase that declares a non-baseline substrate.
    _ <-
        document
            "6-acceptance"
            ( unlines
                [ "# Phase Nine"
                , ""
                , "**Status**: Done"
                , "**Depends on**: nothing"
                , "**Substrates**: nvidia"
                , "**Gate**: live acceptance"
                , ""
                , "## Remaining Work"
                , ""
                , "None."
                ]
            )
    dependent <-
        document
            "10-dependent"
            ( unlines
                [ "# Phase Ten"
                , ""
                , "**Status**: Done"
                , "**Depends on**: Phase 6 (the accelerator acceptance)"
                , "**Substrates**: linux-cpu"
                , "**Gate**: `cabal test all`"
                , ""
                , "## Remaining Work"
                , ""
                , "None."
                ]
            )
    plan' <- pure [wrapped, substrates, plan </> "phase-6-acceptance.md", dependent]
    terminal <- map renderViolation <$> checkAcceptanceTerminal root plan'
    length terminal @?= 1
    assertBool
        ("the edge into the acceptance phase is reported: " ++ unlines terminal)
        (any ("acceptance phases terminal" `isInfixOf`) terminal)

{- | The one-machine rule as it reads a whole phase document (§ A, § C, § II).

Each fixture is written in the wrapped prose form the plan uses, with the gate and the sprint declarations
continuing across lines, because a fixture in a form the check already handled would pass against a broken
reader too. Three refusals and one acceptance cover the budget; two refusals and one acceptance cover the
gate hardware.
-}
gateHardwareCase :: IO ()
gateHardwareCase = withSystemTempDirectory "hb-gate-hardware" verifyGateHardware

-- | One phase document: its header substrate, each sprint's substrate, and the lines of its gate.
data PhaseShape = PhaseShape
    { shapeName :: String
    , shapeHeader :: String
    , shapeSprints :: [String]
    , shapeGate :: [String]
    }

writeShapedPhase :: FilePath -> PhaseShape -> IO FilePath
writeShapedPhase root shape = do
    let plan = root </> "DEVELOPMENT_PLAN"
        file = plan </> ("phase-" ++ shapeName shape ++ ".md")
    createDirectoryIfMissing True plan
    writeUtf8 file (unlines (phaseFixture shape))
    pure file

budgetOf :: FilePath -> FilePath -> IO [String]
budgetOf root file = map renderViolation <$> checkSubstrateBudget root file

hardwareOf :: FilePath -> FilePath -> IO [String]
hardwareOf root file = map renderViolation <$> checkGateHardware root file

-- | Exactly one refusal, and it says what the case is about.
expectOneRefusal :: String -> String -> [String] -> IO ()
expectOneRefusal label needle refusals = do
    length refusals @?= 1
    assertBool (label ++ ": " ++ unlines refusals) (any (needle `isInfixOf`) refusals)

verifyGateHardware :: FilePath -> IO ()
verifyGateHardware root = do
    verifyAgreeing root
    verifyBaselineHeaders root
    verifyAcceleratorPairs root
    verifyGateSets root

-- | A header, sprints and gate that agree pass both checks.
verifyAgreeing :: FilePath -> IO ()
verifyAgreeing root = do
    agreeing <- writeShapedPhase root (PhaseShape "26-agreeing" "apple-silicon" ["linux-cpu", "apple-silicon"] ["`cabal test all` on a macos/arm", "machine, then the host static gate"])
    budgetOf root agreeing >>= (@?= [])
    hardwareOf root agreeing >>= (@?= [])

-- | A baseline header over a sprint declaring an accelerator is two machines, whichever baseline spelling it uses.
verifyBaselineHeaders :: FilePath -> IO ()
verifyBaselineHeaders root =
    forM_ [("8-baseline-windows", "linux-cpu", "windows"), ("0-none", "none", "nvidia"), ("0-none-static", "none (static)", "nvidia")] (verifyBaselineOverSprint root)

verifyBaselineOverSprint :: FilePath -> (String, String, String) -> IO ()
verifyBaselineOverSprint root (name, header, sprint) = do
    file <- writeShapedPhase root (PhaseShape name header ["linux-cpu", sprint] ["`cabal test all`"])
    refusals <- budgetOf root file
    expectOneRefusal ("a " ++ header ++ " header names the baseline") ("header declares the baseline but a sprint declares " ++ sprint) refusals

-- | An accelerator header over a different accelerator sprint is two machines.
verifyAcceleratorPairs :: FilePath -> IO ()
verifyAcceleratorPairs root = do
    file <- writeShapedPhase root (PhaseShape "26-apple-nvidia" "apple-silicon" ["nvidia"] ["`cabal test all` on a macos/arm machine"])
    budgetOf root file >>= expectOneRefusal "the pair is named" "more than one non-baseline substrate: apple-silicon nvidia"

-- | Two sets in one gate, the wrong set for the substrate, and the baseline phase that may name one.
verifyGateSets :: FilePath -> IO ()
verifyGateSets root = do
    bothSets <- writeShapedPhase root (PhaseShape "27-both-sets" "nvidia" ["nvidia"] ["`cabal test all` on a linux/cuda machine and then", "on a windows/cuda machine"])
    named <- hardwareOf root bothSets
    assertBool ("both sets are named: " ++ unlines named) (any ("more than one gate hardware set: linux/cuda windows/cuda" `isInfixOf`) named)
    wrongSet <- writeShapedPhase root (PhaseShape "28-wrong-set" "windows" ["windows"] ["`cabal test all` on a linux/cuda machine"])
    hardwareOf root wrongSet >>= expectOneRefusal "the substrate's own hardware is named" "gate hardware is windows/cuda"
    baselineGate <- writeShapedPhase root (PhaseShape "15-baseline-cuda" "linux-cpu" ["linux-cpu"] ["`cabal test all` and, on a linux/cuda host,", "the Incus gate"])
    hardwareOf root baselineGate >>= (@?= [])

phaseFixture :: PhaseShape -> [String]
phaseFixture shape = preamble ++ concat (zipWith sprintBlock [1 :: Int ..] (shapeSprints shape)) ++ ["## Remaining Work", "", "None."]
  where
    (gateFirst, gateRest) = splitAt 1 (shapeGate shape)
    preamble =
        ["# Phase", "", "**Status**: Active", "**Depends on**: nothing", "**Substrates**: " ++ shapeHeader shape]
            ++ ["**Gate**: " ++ unwords gateFirst]
            ++ gateRest
            ++ ["", "## Sprints", ""]

-- | A closed sprint whose dated narrative names other machines, which no check reads.
sprintBlock :: Int -> String -> [String]
sprintBlock index declared =
    [ "### Sprint 1." ++ show index ++ ": A sprint [Done]"
    , ""
    , "**Status**: Done"
    , "**Substrates**: " ++ declared
    , ""
    , "#### Validation"
    , ""
    , "Ran on a macos/arm machine and then a windows/cuda machine."
    , ""
    ]

writeUtf8 :: FilePath -> String -> IO ()
writeUtf8 path content =
    withFile path WriteMode $ \handle -> do
        hSetEncoding handle utf8
        TextIO.hPutStr handle (Text.pack content)
