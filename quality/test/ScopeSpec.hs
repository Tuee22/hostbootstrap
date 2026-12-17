module ScopeSpec (tests) where

import Control.Monad (forM_)
import Data.List (isInfixOf)
import qualified Data.Text as Text
import HostBootstrap.Quality.Documentation (checkGateEvidence, measureDeclaredPhase)
import HostBootstrap.Quality.GateScope (measurePhaseScope, normativePhase, phaseScopePath)
import System.Directory (createDirectoryIfMissing)
import System.FilePath (takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
    testGroup
        "Phase identity"
        [ testCase "closure records preserve candidate identity" closureCase
        , testCase "changing the selector, oracle, or source tree expires the proof" driftCase
        , testCase "the authored YAML is measured by its canonical fields" canonicalCase
        , testCase "empty, missing, escaping and duplicate inputs are refused" inputRefusalCase
        , testCase "a manifest cannot claim a different owning phase" ownerCase
        , testCase "malformed progress evidence is refused on an active phase" progressRefusalCase
        , testCase "a shared source fragment seals its owned bytes across unrelated edits" fragmentIdentityCase
        , testCase "fragment paths and markers must select complete unambiguous ranges" fragmentRefusalCase
        ]

phaseDoc :: FilePath
phaseDoc = "DEVELOPMENT_PLAN/phase-1-fixture.md"

manifest :: FilePath
manifest = phaseScopePath 1

covers :: [FilePath]
covers = [manifest, "DEVELOPMENT_PLAN/README.md"]

scope :: [String]
scope =
    [ "phase: 1"
    , "release: \"0.1.0.0\""
    , "commands:"
    , "  - directory: ."
    , "    argv: [cabal, test, phase-gate]"
    , "cases: [phase-fixture]"
    , "mutations: [remove-refusal]"
    , "tools: [[cabal, \"3.16.1.0\"]]"
    , "inputs: [src]"
    , "oracles: [test/oracle.txt]"
    ]

phase :: String -> String -> [String] -> [String]
phase status validation evidence =
    [ "# Phase 1 — Fixture"
    , "**Status**: " ++ status
    , "**Depends on**: Phase 0"
    , "**Substrates**: none"
    , "**Gate**: `cabal test phase-gate`"
    , "**Gate kind**: deferred"
    , "**Evidence covers**: `" ++ manifest ++ "` `DEVELOPMENT_PLAN/README.md`"
    ]
        ++ evidence
        ++ [ ""
           , "> **Purpose**: Qualify the fixture."
           , "## Phase Objective"
           , "A file contains the agreed input."
           , "## Sprints"
           , "### Sprint 1.1: Author the input [" ++ status ++ "]"
           , "**Status**: " ++ status
           , "#### Objective"
           , "The input has one expected value."
           , "#### Validation"
           , validation
           , "#### Remaining Work"
           , if status == "Done" then "None." else "Run the fixture."
           , "## Remaining Work"
           , if status == "Done" then "None." else "- Sprint 1.1: Run the fixture."
           , "## Documentation Requirements"
           , "Describe the input in the local standard."
           ]

index :: String -> String -> [String]
index status open =
    [ "# Plan"
    , "## Current Phase Status"
    , "| # | Phase | Status | Substrate | Open |"
    , "| --- | --- | --- | --- | --- |"
    , "| 1 | [Fixture](phase-1-fixture.md) | " ++ status ++ " | none | " ++ open ++ " |"
    ]

withScope :: (FilePath -> IO a) -> IO a
withScope action = withSystemTempDirectory "hb-gate-scope" (writeScopeFixture action)

writeScopeFixture :: (FilePath -> IO a) -> FilePath -> IO a
writeScopeFixture action root = do
    writeInput root manifest scope
    writeInput root phaseDoc (phase "Active" "Record the planned observation." [])
    writeInput root "DEVELOPMENT_PLAN/README.md" (index "Active" "Sprint 1.1")
    writeInput root "quality/profile.yaml" ["release: \"0.1.0.0\""]
    writeInput root "DEVELOPMENT_PLAN/development_plan_standards.md" ["# Plan rules"]
    writeInput root "documents/documentation_standards.md" ["# Documentation rules"]
    writeInput root "src/subject.txt" ["case input"]
    writeInput root "test/oracle.txt" ["expected refusal"]
    action root

writeInput :: FilePath -> FilePath -> [String] -> IO ()
writeInput root path content = do
    let target = root </> path
    createDirectoryIfMissing True (takeDirectory target)
    writeFile target (unlines content)

digest :: FilePath -> IO String
digest root = measurePhaseScope root 1 phaseDoc covers >>= either assertFailure pure

evidenceRow :: String -> String
evidenceRow value =
    "**Gate evidence**: 2026-12-14 ; fixture host ; `cabal test phase-gate` ; pass ; covers " ++ value

closureCase :: IO ()
closureCase = withScope verifyClosureIdentity

verifyClosureIdentity :: FilePath -> IO ()
verifyClosureIdentity root = do
    before <- digest root
    measureDeclaredPhase root 1 >>= (@?= Right before)
    let active = phase "Active" "Record the planned observation." []
        closed = phase "Done" "Observed the required refusal." [evidenceRow before]
        projection = normativePhase . Text.pack . unlines
    projection closed @?= projection active
    writeInput root phaseDoc closed
    digest root >>= (@?= before)
    writeInput root "DEVELOPMENT_PLAN/README.md" (index "Done" "—")
    digest root >>= (@?= before)
    checkGateEvidence root (root </> phaseDoc) >>= (@?= [])
    writeInput root phaseDoc (phase "Done" "Observed the required refusal." [evidenceRow before] ++ ["", "A new normative instruction."])
    after <- digest root
    assertBool "the documentation requirements are normative" (after /= before)

driftCase :: IO ()
driftCase = withScope verifyScopeDrift

verifyScopeDrift :: FilePath -> IO ()
verifyScopeDrift root = do
    before <- digest root
    writeInput root phaseDoc (phase "Done" "Fixture passed." [evidenceRow before])
    writeInput root "test/oracle.txt" ["different oracle"]
    different before
    writeInput root "test/oracle.txt" ["expected refusal"]
    writeInput root manifest (swap "cases: [phase-fixture]" "cases: [different-selection]" scope)
    different before
    writeInput root manifest scope
    writeInput root "src/untracked-input.txt" ["additional source in the scope"]
    different before
  where
    different before = do
        after <- digest root
        assertBool "the source change must change the candidate identity" (before /= after)
        violations <- checkGateEvidence root (root </> phaseDoc)
        assertBool "the unchanged receipt must be stale" (not (null violations))

canonicalCase :: IO ()
canonicalCase = withScope verifyCanonicalScope

verifyCanonicalScope :: FilePath -> IO ()
verifyCanonicalScope root = do
    before <- digest root
    writeInput root manifest ("# Formatting and key order" : drop 1 scope ++ take 1 scope)
    digest root >>= (@?= before)

inputRefusalCase :: IO ()
inputRefusalCase = withScope verifyInputRefusals

verifyInputRefusals :: FilePath -> IO ()
verifyInputRefusals root =
    forM_
        [ ("inputs: []", "authored inputs must be nonempty")
        , ("inputs: [src, src]", "authored inputs must be nonempty, unique")
        , ("inputs: [../escaped]", "invalid repository input")
        , ("inputs: [absent]", "no such file or directory")
        ]
        $ \(line, expected) -> do
            writeInput root manifest (swap "inputs: [src]" line scope)
            refused root expected

ownerCase :: IO ()
ownerCase = withScope $ \root -> do
    writeInput root manifest (swap "phase: 1" "phase: 2" scope)
    refused root "scope owner is 2"

progressRefusalCase :: IO ()
progressRefusalCase = withScope verifyMalformedProgress

verifyMalformedProgress :: FilePath -> IO ()
verifyMalformedProgress root = do
    writeInput root phaseDoc (phase "Active" "Gate owed." ["**Gate evidence**: unsupported syntax"])
    violations <- checkGateEvidence root (root </> phaseDoc)
    assertBool "malformed evidence must be refused while active" (not (null violations))

refused :: FilePath -> String -> IO ()
refused root expected = do
    outcome <- measurePhaseScope root 1 phaseDoc covers
    case outcome of
        Left problem -> assertBool problem (expected `isInfixOf` problem)
        Right actual -> assertFailure ("unexpected identity: " ++ actual)

fragmentIdentityCase :: IO ()
fragmentIdentityCase = withScope verifyFragmentIdentity

verifyFragmentIdentity :: FilePath -> IO ()
verifyFragmentIdentity root = do
    writeInput root manifest (fragmentScope [fragment "src/shared.hs" "owned :: Int" "later :: Int"])
    let writeShared before owned later = writeInput root "src/shared.hs" (before ++ ["owned :: Int", owned, "later :: Int", later])
    writeShared [] "owned = 1" "later = 2"
    original <- digest root
    writeShared ["-- New context"] "owned = 1" "later = 3"
    digest root >>= (@?= original)
    writeShared ["-- Same context"] "owned = 4" "later = 3"
    changed <- digest root
    assertBool "changing an owned declaration expires the evidence" (changed /= original)

fragmentRefusalCase :: IO ()
fragmentRefusalCase = withScope verifyFragmentRefusals

verifyFragmentRefusals :: FilePath -> IO ()
verifyFragmentRefusals root = do
    writeInput root "src/shared.hs" ["owned", "bridge", "later", "later", "end"]
    let wholeDirectory = scope ++ ["fragments:"] ++ fragment "src/shared.hs" "owned" "end"
    writeInput root manifest wholeDirectory
    refused root "source fragment also selects the whole file"
    forM_ cases verify
  where
    cases =
        [ ([fragment "src/shared.hs" "owned" "later"], "source marker must appear exactly once: later")
        , ([fragment "src/shared.hs" "absent" "end"], "source marker must appear exactly once: absent")
        , ([fragment "src/shared.hs" "end" "owned"], "source fragment end precedes its start")
        , ([fragment "src/shared.hs" "owned" "end", fragment "src/shared.hs" "bridge" "end"], "source fragments overlap")
        , ([fragment "quality/profile.yaml" "owned" "end"], "source fragment also selects the whole file")
        , ([fragment "test" "owned" "end"], "source fragment requires a file")
        ]
    verify (fragments, expected) = do
        writeInput root manifest (fragmentScope fragments)
        refused root expected

fragmentScope :: [[String]] -> [String]
fragmentScope fragments = concat [completeInputs, ["fragments:"], concat fragments]
  where
    completeInputs = swap "inputs: [src]" "inputs: [src/subject.txt]" scope

fragment :: FilePath -> String -> String -> [String]
fragment path begin end =
    [ "  - path: " ++ show path
    , "    start: " ++ show begin
    , "    end: " ++ show end
    ]

swap :: String -> String -> [String] -> [String]
swap before after = map (\line -> if line == before then after else line)
