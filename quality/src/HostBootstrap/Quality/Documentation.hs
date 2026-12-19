{- | The mechanical documentation validator for the governed plan.

'validateRepo' walks the governed @documents/@ suite, the governed root
documents (@README.md@, @AGENTS.md@, @CLAUDE.md@), and the @DEVELOPMENT_PLAN/@
phase plan, and returns the structural violations defined by
@documents/documentation_standards.md § Validation@:

  * required metadata lines for governed @documents/@ content
  * required structure for the broad doctrine docs (architecture suite)
  * governed root-document metadata lines
  * relative-link resolution for governed docs, root docs, and all
    @DEVELOPMENT_PLAN/@ docs
  * root @README.md@ references to both @documents/@ and @DEVELOPMENT_PLAN/@
  * @DEVELOPMENT_PLAN/@ phase docs retaining @## Documentation Requirements@
  * phase-header status harmony with @DEVELOPMENT_PLAN/README.md@'s status table
  * @snake_case@ file naming under @documents/@ (only @README.md@ is exempt)
  * the canonical @documents/@ taxonomy (no top-level category outside the
    declared set)
  * every path a sprint's @**Implementation**@ field cites resolving in the tree
  * a @Done@ phase recording gate evidence, carrying a covers digest when
    its gate is not re-executed by the run performing this check
  * no phase depending on an acceptance phase (§ II makes them terminal)
  * an Active phase naming the sprint that owns its owed work

The standalone documentation gate reads authored documents. Product suites
also run the implementation conformance checks over the product sources.
-}
module HostBootstrap.Quality.Documentation (
    Violation (..),
    Finding (..),
    renderFinding,
    measureDeclaredPhase,
    validateGovernance,
    validateRepo,
    renderViolation,
    findRepoRoot,
    allowedTaxonomy,

    -- * Reusable per-check functions (the family doc-floor)
    checkGovernedMeta,
    checkRootDoc,
    checkBroadDoctrine,
    checkDocRequirements,
    checkLinks,
    checkReadmeRefs,
    checkNaming,
    checkTaxonomy,

    -- * Plan-doctrine checks (development_plan_standards.md § A, § C, § G, § II)
    checkPhaseNumbering,
    checkPhaseHeader,
    checkPhaseStatusHarmony,
    checkPhaseOrdering,
    checkRemainingWorkOrdering,
    checkNoReversal,
    checkSprintStructure,
    checkActivePhaseRemainingWork,
    checkActivePhaseOwnsRemainingWork,
    checkDoneSprintRemainingWork,
    checkDonePhaseRemainingWork,
    checkSubstrateBudget,
    checkGateHardware,
    checkLegacyLedger,
    checkContractOwnership,
    checkArchitectureDrift,
    checkAcceptanceTerminal,
    checkImplementationPaths,
    checkFencedHaskell,
    checkGateEvidence,
    checkValidationCitations,
    checkUtf8Encoding,
    phaseHeaderBlock,
    phaseHeaderFieldValue,

    -- * Reconciliation checks (documentation_standards.md § Validation)
    checkIdentifierResolution,
    checkIdentifierAllowlistLive,
    identifierAllowlist,
    checkRootDocStatus,
    checkEntryDocAgreement,
    audienceMapping,
    checkLinkAnchors,
    checkPhaseHeaderFields,
    checkGateEvidenceLegs,
)
where

import Control.DeepSeq (force)
import Control.Exception (evaluate)
import Control.Monad (filterM)
import qualified Data.ByteString as ByteString
import Data.Char (isAlphaNum, isDigit, toLower)
import Data.List (find, isInfixOf, isPrefixOf, isSuffixOf, nub, sort, sortOn, tails)
import qualified Data.Map.Strict as Map
import Data.Maybe (fromMaybe, isJust, isNothing)
import qualified Data.Set as Set
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import qualified Data.Text.Encoding.Error as TextEncodingError
import HostBootstrap.Quality.Digest (measurePathSetDigest, renderDigestError)
import HostBootstrap.Quality.GateScope (measurePhaseScope, phaseScopePath)
import HostBootstrap.Quality.Markdown (LocalDestination (..), Markdown (..), localDestination, parseMarkdown)
import HostBootstrap.Quality.Policy (ProjectProfile (..), Rule (..), SourceScope (..), loadProfile, ruleId)
import System.Directory (
    canonicalizePath,
    doesDirectoryExist,
    doesFileExist,
    listDirectory,
 )
import System.FilePath (
    addTrailingPathSeparator,
    isAbsolute,
    joinPath,
    makeRelative,
    normalise,
    splitDirectories,
    takeBaseName,
    takeDirectory,
    takeExtension,
    takeFileName,
    (</>),
 )

{- | A single structural violation: the offending file (repo-relative) and a
one-line description.
-}
data Violation = Violation
    { vFile :: FilePath
    , vMessage :: String
    }
    deriving (Eq, Show)

renderViolation :: Violation -> String
renderViolation v = vFile v ++ ": " ++ vMessage v

data Finding = Finding Rule Violation
    deriving (Eq, Show)

renderFinding :: Finding -> String
renderFinding (Finding rule violation) = "[" ++ ruleId rule ++ "] " ++ renderViolation violation

-- | Measure the scope named by one deferred phase in the authored plan.
measureDeclaredPhase :: FilePath -> Int -> IO (Either String String)
measureDeclaredPhase requestedRoot number = do
    root <- canonicalizePath requestedRoot
    files <- listMarkdown (root </> "DEVELOPMENT_PLAN")
    case [file | file <- files, isPhaseDoc file, phaseNumberOf file == Just number] of
        [file] -> do
            header <- phaseHeaderBlock <$> readLines file
            let covers = maybe [] backtickedTokens (fieldBlockValue "Evidence covers" header)
                relative = map (\c -> if c == '\\' then '/' else c) (rrel root file)
            case fieldValue "Gate kind" header of
                Just "deferred" -> measurePhaseScope root number relative covers
                _ -> pure (Left "scope measurement requires a deferred phase")
        [] -> pure (Left ("no phase document found for " ++ show number))
        _ -> pure (Left ("multiple phase documents found for " ++ show number))

-- | Validate the foundation's documentation and its product source claims.
validateRepo :: FilePath -> IO [Violation]
validateRepo requestedRoot = do
    root <- canonicalizePath requestedRoot
    exists <- doesFileExist (root </> "quality" </> "profile.yaml")
    profile <- if exists then loadProfile root else pure (Left [])
    case profile of
        Left errors@(_ : _) -> pure [Violation "quality/profile.yaml" message | message <- errors]
        Left [] -> map findingViolation <$> validateWith ProductConformance Nothing root
        Right project -> map findingViolation <$> validateWith ProductConformance (Just project) root
  where
    findingViolation (Finding _ violation) = violation

-- | Evaluate the documentation contract without acquiring product inputs.
validateGovernance :: FilePath -> IO [Finding]
validateGovernance requestedRoot = do
    root <- canonicalizePath requestedRoot
    let required = ["documents", "DEVELOPMENT_PLAN"]
    missing <- filterM (fmap not . doesDirectoryExist . (root </>)) required
    if null missing
        then do
            loaded <- loadProfile root
            case loaded of
                Left errors -> pure [Finding Profile (Violation "quality/profile.yaml" message) | message <- errors]
                Right profile -> validateWith GovernancePrefix (Just profile) root
        else pure [Finding Scope (Violation path ("required documentation directory is missing under " ++ requestedRoot)) | path <- missing]

data ValidationSelection = GovernancePrefix | ProductConformance

validateWith :: ValidationSelection -> Maybe ProjectProfile -> FilePath -> IO [Finding]
validateWith selection profile root = do
    docFiles <- listMarkdown (root </> "documents")
    planFiles <- listMarkdown (root </> "DEVELOPMENT_PLAN")
    let rootDocs = map (root </>) governedRootDocuments
        phaseDocs = filter isPhaseDoc planFiles
        categories = maybe ["architecture"] profileBroadCategories profile
        broadDocs = [file | file <- docFiles, any (\category -> isUnderDirectory (root </> "documents" </> category) file) categories]
        source = maybe foundationSourceScope profileSource profile
    existingRootDocs <- filterM doesFileExist rootDocs
    let markdown = docFiles ++ planFiles ++ existingRootDocs
    parsed <- Map.fromList <$> traverse (\file -> (,) file <$> readMarkdown root file) markdown
    let entries = Map.toList parsed
        taxonomy = maybe allowedTaxonomy profileTaxonomy profile
        contracts = maybe "hostbootstrap-Specific Contracts" profileContractHeading profile
        markdownChecks =
            [ (Metadata, each docFiles checkGovernedMeta)
            , (RootMetadata, each rootDocs checkRootDoc)
            , (DoctrineSummary, each broadDocs checkBroadDoctrine)
            , (DocumentationRequirements, each phaseDocs checkDocRequirements)
            , (RelativeLink, concatMapM (uncurry (checkParsedLinks root)) entries)
            , (ReadmeReferences, checkReadmeRefs root)
            , (FileNaming, pure (concatMap (checkNaming root) docFiles))
            , (Taxonomy, checkTaxonomyWith taxonomy root)
            ]
        phaseChecks =
            [ (PhaseNumbering, pure (checkPhaseNumbering root phaseDocs))
            , (PhaseHeader, each phaseDocs checkPhaseHeader)
            , (PhaseStatus, checkPhaseStatusHarmony root phaseDocs)
            , (DependencyOrder, each phaseDocs checkPhaseOrdering)
            , (RemainingWorkOrder, each phaseDocs checkRemainingWorkOrdering)
            , (ConstructiveHeadings, each phaseDocs checkNoReversal)
            ]
        sprintChecks =
            [ (SprintStructure, each phaseDocs checkSprintStructure)
            , (DoneSprintWork, each phaseDocs checkDoneSprintRemainingWork)
            , (ActivePhaseWork, each phaseDocs checkActivePhaseRemainingWork)
            , (DonePhaseWork, each phaseDocs checkDonePhaseRemainingWork)
            , (ActiveSprintOwner, each phaseDocs checkActivePhaseOwnsRemainingWork)
            ]
        ownershipChecks =
            [ (SubstrateBudget, each phaseDocs checkSubstrateBudget)
            , (GateHardware, each phaseDocs checkGateHardware)
            , (LegacyLedger, checkLegacyLedger root)
            , (ContractOwner, checkContractOwnershipWith contracts root)
            , (TerminalAcceptance, checkAcceptanceTerminal root phaseDocs)
            , (GateEvidence, each phaseDocs (checkGateEvidenceWith selection))
            ]
        entryChecks =
            [ (Utf8Encoding, checkUtf8Encoding root markdown)
            , (FencedHaskell, each docFiles checkFencedHaskell)
            , (RootStatus, checkRootDocStatus root)
            , (EntryAgreement, checkEntryDocAgreement root)
            , (LinkAnchor, concatMapM (uncurry (checkParsedAnchors root parsed)) entries)
            ]
        releaseChecks =
            [ (HeaderFields, each phaseDocs checkPhaseHeaderFields)
            , (GateLegs, each phaseDocs checkGateEvidenceLegs)
            , (Profile, maybe (pure []) (checkAdoption root) profile)
            , (RequireValidationSection, localRules broadDocs)
            ]
    common <- runChecks (concat [markdownChecks, phaseChecks, sprintChecks, ownershipChecks, entryChecks, releaseChecks])
    sourceFindings <- case selection of
        GovernancePrefix -> runChecks [(NumberedCitation, each docFiles checkNumberedPhaseReferences)]
        ProductConformance ->
            runChecks
                [ (NumberedCitation, checkArchitectureDriftWith source root)
                , (ImplementationPath, each phaseDocs checkImplementationPaths)
                , (IdentifierResolution, checkIdentifierResolutionWith source root)
                , (IdentifierAllowlist, checkIdentifierAllowlistLive root)
                , (ValidationCitation, each phaseDocs (checkValidationCitationsWith source))
                ]
    pure (sortOn order (common ++ sourceFindings))
  where
    each files check = concatMapM (check root) files
    localRules files
        | RequireValidationSection `elem` maybe [] profileLocalRules profile = each files checkLocalValidationSection
        | otherwise = pure []
    runChecks = concatMapM (\(rule, check) -> map (Finding rule) <$> check)
    order (Finding rule violation) = (vFile violation, vMessage violation, rule)

checkAdoption :: FilePath -> ProjectProfile -> IO [Violation]
checkAdoption root profile =
    concatMapM check ["documents/documentation_standards.md", "DEVELOPMENT_PLAN/development_plan_standards.md"]
  where
    check path = do
        exists <- doesFileExist (root </> path)
        header <- if exists then takeWhile (not . ("## " `isPrefixOf`)) <$> readLines (root </> path) else pure []
        let observed = [value | line <- header, Just value <- [fieldValue "Policy release" [line]]]
        pure [Violation path ("adoption must declare **Policy release**: " ++ profileRelease profile) | observed /= [profileRelease profile]]

checkLocalValidationSection :: FilePath -> FilePath -> IO [Violation]
checkLocalValidationSection root file = do
    sections <- documentSections <$> readLines file
    pure [Violation (rrel root file) "broad doctrine must include a nonempty Validation section" | not (any qualifies sections)]
  where
    qualifies section = sectionLevel section == 2 && sectionTitle section == "Validation" && any (not . null . trim) (sectionBody section)

{- | Architecture reconciliation adds absence guards to the lower doctrine
checks. Each refusal points to the owning phase and the design rationale.
Boundary checks follow every matching module suffix under the public and private
production roots. Missing modules remain valid while earlier phases are constructed.
-}
checkArchitectureDrift :: FilePath -> IO [Violation]
checkArchitectureDrift = checkArchitectureDriftWith foundationSourceScope

checkArchitectureDriftWith :: SourceScope -> FilePath -> IO [Violation]
checkArchitectureDriftWith scope root = do
    removed <- concatMapM removedModule obsoleteModules
    sources <- concatMapM sourceFiles (map (root </>) (scopeDrift scope))
    boundaries <- concatMapM (boundary (filter isProductionSource sources)) forbiddenBoundaries
    docs <- listMarkdown (root </> "documents")
    let citable = filter ((`notElem` driftCitationExemptions) . takeFileName) sources
    references <- concatMapM (checkNumberedPhaseReferences root) (docs ++ citable)
    pure (removed ++ boundaries ++ references)
  where
    obsoleteModules =
        [ ("Authority/ProjectPlan/Internal.hs", "phase-17-recursive-lifecycle-command.md", "a-generic-protected-store-rpc-cannot-stand-in-for-rooted-coordination")
        , ("Handoff/Lifecycle.hs", "phase-17-recursive-lifecycle-command.md", "a-shared-lifecycle-authority-mount-is-not-a-recursive-transport")
        ]
    forbiddenBoundaries =
        [ ("Service.hs", ["ServiceHandler", "serviceDefinition", "withSelectedServiceRequest", "selectServiceAction", "LegacyServiceAction"], "phase-22-service-runtime.md", "a-service-handler-returns-a-closed-effect-indexed-program")
        , ("Service/Internal.hs", ["ServiceHandler", "LegacyServiceAction"], "phase-22-service-runtime.md", "a-service-handler-returns-a-closed-effect-indexed-program")
        , ("Authority/Kernel.hs", ["ProductionCloseRoot", "destroyCloseRoot", "preEffectCloseRoot", "childCommandReservationKernel"], "phase-18-recovery-and-migration.md", "only-a-proven-pre-effect-refusal-takes-the-short-close")
        ]
    sourcePath name = root </> "core" </> "hostbootstrap-core" </> "src" </> "HostBootstrap" </> name
    productionRoots =
        map
            (splitDirectories . normalise . (root </>))
            (scopeProduction scope)
    isProductionSource file =
        any (`isPrefixOf` splitDirectories (normalise file)) productionRoots
    refusal file shape owner rationale = Violation (rrel root file) message
      where
        message = concat ["forbidden architecture shape ", shape, "; rewrite DEVELOPMENT_PLAN/", owner, "; rationale: DEVELOPMENT_PLAN/rationale.md#", rationale]
    removedModule (name, owner, rationale) = do
        let file = sourcePath name
        exists <- doesFileExist file
        pure [refusal file name owner rationale | exists]
    boundary sources (name, forbidden, owner, rationale) =
        concatMapM check [file | file <- sources, suffix `isSuffixOf` splitDirectories (normalise file)]
      where
        suffix = splitDirectories (normalise ("HostBootstrap" </> name))
        check file = do
            contents <- readText file
            let identifiers = words (map (\c -> if isAlphaNum c || c == '_' || c == '\'' then c else ' ') contents)
            pure [refusal file identifier owner rationale | identifier <- forbidden, identifier `elem` identifiers]
    sourceFiles directory = do
        exists <- doesDirectoryExist directory
        if not exists
            then pure []
            else do
                entries <- sort <$> listDirectory directory
                concatMapM
                    ( \entry -> do
                        let path = directory </> entry
                        isDirectory <- doesDirectoryExist path
                        if isDirectory then sourceFiles path else pure [path | takeExtension path `elem` [".hs", ".py"]]
                    )
                    entries

-- Markdown is prose throughout. Source citations are read from documentation comments.
checkNumberedPhaseReferences :: FilePath -> FilePath -> IO [Violation]
checkNumberedPhaseReferences root file = do
    contents <- readText file
    let prose = case takeExtension file of
            ".md" -> zip [1 :: Int ..] (lines contents)
            extension -> sourceCommentLines extension contents
    pure
        [ Violation
            (rrel root file)
            ("bare phase/sprint number on line " ++ show lineNumber ++ "; cite the owning phase by name and link; rewrite DEVELOPMENT_PLAN/phase-25-documentation-reconciliation.md")
        | (lineNumber, line) <- prose
        , hasNumberedPhaseReference line
        ]

{- | Locate the repository root by walking up from @start@ until a directory
containing both @documents/@ and @DEVELOPMENT_PLAN/@ is found.
-}
findRepoRoot :: FilePath -> IO (Maybe FilePath)
findRepoRoot start = go (normalise start) (32 :: Int)
  where
    go _ 0 = pure Nothing
    go dir n = do
        hasDocs <- doesDirectoryExist (dir </> "documents")
        hasPlan <- doesDirectoryExist (dir </> "DEVELOPMENT_PLAN")
        if hasDocs && hasPlan
            then pure (Just dir)
            else
                let parent = takeDirectory dir
                 in if parent == dir then pure Nothing else go parent (n - 1)

-- ---------------------------------------------------------------------------
-- Individual checks
-- ---------------------------------------------------------------------------

checkGovernedMeta :: FilePath -> FilePath -> IO [Violation]
checkGovernedMeta root file = do
    ls <- readLines file
    let rel = rrel root file
        header = takeWhile (not . startsSection) ls
        purpose = takeWhile (not . startsPurpose) header
        labels = ["Status", "Supersedes", "Referenced by"]
        values name = fieldBlockValues name purpose
        observed = [name | line <- purpose, name <- headerFieldName line, name `elem` labels]
        missing name = [Violation rel ("missing **" ++ name ++ "**: line") | null (values name)]
        empty name = [Violation rel ("empty **" ++ name ++ "**: value") | "" `elem` values name]
        emptyPurpose = null . trim . drop purposeWidth . trim
        purposeWidth = length ("> **Purpose**:" :: String)
    pure $
        concat
            [ [Violation rel "first non-empty line is not a '# Title' heading" | not (firstIsTitle ls)]
            , concatMap missing labels
            , concatMap empty labels
            , [Violation rel "metadata fields must appear once in Status, Supersedes, Referenced by order" | all (`elem` observed) labels, observed /= labels]
            , [Violation rel ("invalid governed document status: " ++ status) | status <- values "Status", status `notElem` governedStatuses]
            , [Violation rel "missing > **Purpose**: blockquote" | not (any startsPurpose header)]
            , [Violation rel "empty > **Purpose**: blockquote" | line <- filter startsPurpose header, emptyPurpose line]
            , [Violation rel "YAML front-matter is no longer permitted" | hasYamlFrontMatter ls]
            ]
  where
    startsSection line = maybe False ((>= 2) . fst) (headingOf line)
    startsPurpose = ("> **Purpose**:" `isPrefixOf`) . trim
    governedStatuses = ["Authoritative source", "Supporting reference", "Draft"]

checkRootDoc :: FilePath -> FilePath -> IO [Violation]
checkRootDoc root file = do
    exists <- doesFileExist file
    if not exists
        then pure [Violation (rrel root file) "required root document is missing"]
        else checkRootDocPresent root file

checkRootDocPresent :: FilePath -> FilePath -> IO [Violation]
checkRootDocPresent root file = do
    ls <- readLines file
    let rel = rrel root file
        name = takeFileName file
        expectedStatus
            | name == "README.md" = "Governed orientation document"
            | otherwise = "Governed entry document"
        statusOk = fieldValue "Status" (phaseHeaderBlock ls) == Just expectedStatus
        missing label present = [Violation rel ("missing " ++ label) | not present]
    pure $
        concat
            [ [Violation rel "first non-empty line is not a '# Title' heading" | not (firstIsTitle ls)]
            , [Violation rel ("**Status**: must read '" ++ expectedStatus ++ "'") | not statusOk]
            , missing "**Supersedes**: line" (anyLineStarts "**Supersedes**:" ls)
            , missing "**Canonical homes**: line" (anyLineStarts "**Canonical homes**:" ls)
            , missing "> **Purpose**: blockquote" (anyLineStarts "> **Purpose**:" ls)
            ]

checkBroadDoctrine :: FilePath -> FilePath -> IO [Violation]
checkBroadDoctrine root file = do
    ls <- readLines file
    let rel = rrel root file
        hasSummary = anyLineStarts "## TL;DR" ls || anyLineStarts "## Executive Summary" ls
    pure [Violation rel "broad doctrine doc missing '## TL;DR' or '## Executive Summary'" | not hasSummary]

checkDocRequirements :: FilePath -> FilePath -> IO [Violation]
checkDocRequirements root file = do
    ls <- readLines file
    let rel = rrel root file
    pure [Violation rel "phase document missing '## Documentation Requirements' section" | not (anyLineStarts "## Documentation Requirements" ls)]

-- ---------------------------------------------------------------------------
-- Plan doctrine
--
-- @development_plan_standards.md@ § A makes phase numbers the execution order,
-- so these checks are what stop the plan from drifting back into a repair log
-- whose numbering means nothing. They are mechanical on purpose: the doctrine is
-- only real if a violation fails the build.
-- ---------------------------------------------------------------------------

{- | § E: the @phase-NN-*.md@ set is contiguous from 0 with no gaps and no
duplicates. A gap means a phase was deleted without renumbering; a duplicate
means two documents claim one execution position.
-}
checkPhaseNumbering :: FilePath -> [FilePath] -> [Violation]
checkPhaseNumbering root phaseDocs =
    duplicates ++ gaps
  where
    numbered = [(n, f) | f <- phaseDocs, Just n <- [phaseNumberOf f]]
    ns = sort (map fst numbered)
    rel = rrel root
    duplicates =
        [ Violation (rel f) ("duplicate phase number " ++ show n)
        | (n, f) <- numbered
        , length (filter (== n) ns) > 1
        ]
    gaps = case ns of
        [] -> []
        _ ->
            [ Violation "DEVELOPMENT_PLAN" ("phase numbering is not contiguous from 0: missing " ++ show missing)
            | let missing = [0 .. maximum ns] `without` ns
            , not (null missing)
            ]
    without xs ys = [x | x <- xs, x `notElem` ys]

{- | § G: a phase document carries the required header fields. @Depends on@ and
@Substrates@ are what the ordering and substrate-budget checks read, so a missing
field is a hole in both.
-}
checkPhaseHeader :: FilePath -> FilePath -> IO [Violation]
checkPhaseHeader root file = do
    ls <- readLines file
    let rel = rrel root file
        missing field =
            [ Violation rel ("phase document missing '**" ++ field ++ "**:' header field")
            | isNothing (phaseHeaderFieldValue field ls)
            ]
        badStatus =
            [ Violation rel ("phase status is not one of Done|Active|Planned: " ++ observed)
            | Just observed <- [phaseHeaderFieldValue "Status" ls]
            , observed `notElem` ["Done", "Active", "Planned"]
            ]
        badGateKind =
            [ Violation rel ("phase gate kind is not self-verifying|deferred: " ++ observed)
            | Just observed <- [phaseHeaderFieldValue "Gate kind" ls]
            , observed `notElem` ["self-verifying", "deferred"]
            ]
    pure
        ( concatMap missing ["Status", "Depends on", "Substrates", "Gate", "Gate kind"]
            ++ badStatus
            ++ badGateKind
        )

{- | One parsed row from @DEVELOPMENT_PLAN/README.md@'s status table.

The link label is deliberately discarded. Phase titles are prose and can be
edited without changing identity; the numeric cell and normalized link path
are the stable join key shared with the phase documents.
-}
data PhaseStatusRow = PhaseStatusRow
    { statusRowNumber :: Int
    , statusRowPath :: FilePath
    , statusRowStatus :: String
    }

{- | § J: every phase document's header status agrees with the one
cross-phase status source of truth.

Rows are joined to phase documents by both the numeric cell and the normalized
link target. This catches a correctly numbered row that points at the wrong
document without depending on the human-facing phase title. Table structure is
validated here as well so a missing, duplicate, or malformed row cannot make
the comparison vacuously pass.
-}
checkPhaseStatusHarmony :: FilePath -> [FilePath] -> IO [Violation]
checkPhaseStatusHarmony root phaseDocs = do
    let readme = root </> "DEVELOPMENT_PLAN" </> "README.md"
        readmeRel = rrel root readme
    exists <- doesFileExist readme
    if not exists
        then pure [Violation readmeRel "required Current Phase Status source is missing"]
        else do
            readmeLines <- readLines readme
            documents <- mapM readPhaseDocument phaseDocs
            let (rows, tableViolations) = parsePhaseStatusTable root readme readmeLines
                numberedDocuments =
                    [ (number, rrel root file, status)
                    | (file, Just number, status) <- documents
                    ]
                malformedDocumentViolations =
                    [ Violation
                        (rrel root file)
                        "phase status cannot be matched because the phase filename has no numeric phase identity"
                    | (file, Nothing, _status) <- documents
                    ]
                duplicateNumberViolations =
                    [ Violation
                        readmeRel
                        ("duplicate Current Phase Status row for phase number " ++ show number)
                    | number <- nub (map statusRowNumber rows)
                    , length (filter ((== number) . statusRowNumber) rows) > 1
                    ]
                duplicatePathViolations =
                    [ Violation
                        readmeRel
                        ("duplicate Current Phase Status row for path " ++ path)
                    | path <- nub (map statusRowPath rows)
                    , length (filter ((== path) . statusRowPath) rows) > 1
                    ]
                missingRowViolations =
                    [ Violation
                        readmeRel
                        ( "Current Phase Status table is missing phase "
                            ++ show number
                            ++ " row for "
                            ++ path
                        )
                    | (number, path, _status) <- numberedDocuments
                    , null (matchingRows number path rows)
                    ]
                missingHeaderStatusViolations =
                    [ Violation
                        path
                        ( "phase status harmony cannot compare phase "
                            ++ show number
                            ++ " because the phase header is missing '**Status**:'"
                        )
                    | (number, path, Nothing) <- numberedDocuments
                    ]
                unmatchedRowViolations =
                    [ Violation
                        readmeRel
                        (concat ["Current Phase Status row for phase ", show (statusRowNumber row), " and path ", statusRowPath row, " does not match any phase document"])
                    | row <- rows
                    , not
                        ( any
                            (\(number, path, _status) -> number == statusRowNumber row && path == statusRowPath row)
                            numberedDocuments
                        )
                    ]
                mismatchViolations =
                    [ Violation
                        path
                        (concat ["phase status mismatch for phase ", show number, ": README has ", tableStatus, " but the phase header has ", documentStatus])
                    | (number, path, Just documentStatus) <- numberedDocuments
                    , tableStatus <- nub (map statusRowStatus (matchingRows number path rows))
                    , tableStatus /= documentStatus
                    ]
            pure
                ( concat
                    [ tableViolations
                    , malformedDocumentViolations
                    , duplicateNumberViolations
                    , duplicatePathViolations
                    , missingRowViolations
                    , missingHeaderStatusViolations
                    , unmatchedRowViolations
                    , mismatchViolations
                    ]
                )
  where
    readPhaseDocument file = do
        ls <- readLines file
        pure (file, phaseNumberOf file, phaseHeaderFieldValue "Status" ls)

matchingRows :: Int -> FilePath -> [PhaseStatusRow] -> [PhaseStatusRow]
matchingRows number path =
    filter (\row -> statusRowNumber row == number && statusRowPath row == path)

{- | Parse only the table beneath the exact status-section heading. Other
tables in the plan README are irrelevant to the status contract.
-}
parsePhaseStatusTable :: FilePath -> FilePath -> [String] -> ([PhaseStatusRow], [Violation])
parsePhaseStatusTable root readme ls =
    case currentPhaseStatusSection ls of
        Nothing -> ([], [Violation rel "missing '## Current Phase Status' section"])
        Just section ->
            case dropWhile (not . isTableLine) section of
                [] -> ([], [Violation rel "Current Phase Status section has no markdown table"])
                tableStart ->
                    let tableLines = takeWhile isTableLine tableStart
                        headerCells = firstTableCells tableLines
                        expectedWidth = max 3 (length headerCells)
                        headerViolations =
                            [ Violation rel "malformed Current Phase Status table header; expected #, Phase, and Status columns"
                            | take 3 headerCells /= ["#", "Phase", "Status"]
                            ]
                        separatorCells = case drop 1 tableLines of
                            (separator : _) -> case splitTableRow separator of
                                Just cells -> cells
                                Nothing -> []
                            [] -> []
                        separatorViolations =
                            [ Violation rel "malformed Current Phase Status table separator"
                            | length separatorCells /= expectedWidth
                                || not (all isSeparatorCell separatorCells)
                            ]
                        parsed = map (parsePhaseStatusRow root readme expectedWidth) (drop 2 tableLines)
                        rows = [row | Right row <- parsed]
                        malformedRowViolations = [violation | Left violation <- parsed]
                     in (rows, headerViolations ++ separatorViolations ++ malformedRowViolations)
  where
    rel = rrel root readme
    firstTableCells tableLines = case tableLines of
        (header : _) -> case splitTableRow header of
            Just cells -> cells
            Nothing -> []
        [] -> []

parsePhaseStatusRow :: FilePath -> FilePath -> Int -> String -> Either Violation PhaseStatusRow
parsePhaseStatusRow root readme expectedWidth row =
    case splitTableRow row of
        Nothing -> malformed "row must begin and end with '|'"
        Just cells
            | length cells /= expectedWidth ->
                malformed (concat ["expected ", show expectedWidth, " cells but found ", show (length cells)])
            | numberCell : phaseCell : statusCell : _ <- cells -> parseCells numberCell phaseCell statusCell
            | otherwise -> malformed "row has fewer than the required #, Phase, and Status cells"
  where
    rel = rrel root readme
    malformed reason = Left (Violation rel (concat ["malformed Current Phase Status row (", reason, "): ", trim row]))
    parseCells numberCell phaseCell statusCell = do
        number <- maybe (malformed "the # cell is not a non-negative integer") Right (parsePhaseNumber numberCell)
        target <- case extractLinkTargets phaseCell of
            [link] | isCheckableTarget link -> Right link
            _ -> malformed "the Phase cell must contain exactly one relative markdown link"
        let linkedPath = rrel root (takeDirectory readme </> takeWhile (/= '#') target)
        validateLink number linkedPath statusCell
    validateLink number linkedPath statusCell = case phaseNumberOf linkedPath of
        Nothing -> malformed "the Phase link does not target a phase-N-*.md document"
        Just linkedNumber
            | linkedNumber /= number -> malformed (concat ["phase number ", show number, " does not match linked path ", linkedPath])
            | statusCell `notElem` ["Done", "Active", "Planned"] -> malformed ("the Status cell is not one of Done|Active|Planned: " ++ statusCell)
            | otherwise -> Right (PhaseStatusRow number linkedPath statusCell)

currentPhaseStatusSection :: [String] -> Maybe [String]
currentPhaseStatusSection ls =
    case dropWhile ((/= "## Current Phase Status") . trim) ls of
        [] -> Nothing
        (_heading : rest) -> Just (takeWhile (not . isLevelTwoHeading) rest)
  where
    isLevelTwoHeading line = "## " `isPrefixOf` trim line

isTableLine :: String -> Bool
isTableLine = ("|" `isPrefixOf`) . trim

splitTableRow :: String -> Maybe [String]
splitTableRow row =
    case trim row of
        '|' : rest
            | not (null rest)
            , last rest == '|' ->
                Just (map trim (splitOnPipe (init rest)))
        _ -> Nothing
  where
    splitOnPipe [] = [""]
    splitOnPipe input =
        let (cell, remainder) = break (== '|') input
         in cell : case remainder of
                [] -> []
                (_pipe : more) -> splitOnPipe more

isSeparatorCell :: String -> Bool
isSeparatorCell cell =
    not (null cell) && all (`elem` ("-:" :: String)) cell

parsePhaseNumber :: String -> Maybe Int
parsePhaseNumber raw =
    case reads raw of
        [(number, "")]
            | number >= 0 -> Just number
        _ -> Nothing

{- | § A: a phase depends only on strictly lower-numbered phases.

This is the check the whole doctrine rests on, and until the field was read in
both of its spellings it rested on nothing: every @Depends on@ value in the plan
is prose, so a link-only reader matched none of them.
-}
checkPhaseOrdering :: FilePath -> FilePath -> IO [Violation]
checkPhaseOrdering root file = do
    ls <- readLines file
    let rel = rrel root file
    pure $ case (phaseNumberOf file, fieldBlockValue "Depends on" ls) of
        (Just self, Just raw) ->
            [ Violation
                rel
                (concat ["phase ", show self, " depends on phase ", show dep, ", which is not strictly lower"])
            | dep <- referencedPhaseNumbers raw
            , dep >= self
            ]
        _ -> []

{- | § II: acceptance phases are terminal — nothing depends on them.

An acceptance phase is one whose header declares a non-baseline substrate: it
confirms a hardware realization nobody's baseline closure may wait on. A
dependency edge into one re-couples the whole plan to hardware § C says a phase
may not owe, and it is exactly the edge no other check could see while
'checkPhaseOrdering' matched nothing.

The rule is about the edge, not about status: it holds whether the acceptance
phase reads Done or Active, so it cannot be satisfied by re-closing the target.
-}
checkAcceptanceTerminal :: FilePath -> [FilePath] -> IO [Violation]
checkAcceptanceTerminal root phaseDocs = do
    entries <- mapM readEntry phaseDocs
    let acceptance =
            [ number
            | PhaseEdges{edgePhase = Just number, edgeSubstrates = Just substrates} <- entries
            , substrates `elem` ["apple-silicon", "nvidia", "windows"]
            ]
    pure
        [ Violation
            (rrel root (edgeFile entry))
            ( concat
                [ "phase "
                , show number
                , " depends on acceptance phase "
                , show dependency
                , "; § II makes acceptance phases terminal so no phase waits on hardware it does not declare"
                ]
            )
        | entry <- entries
        , Just number <- [edgePhase entry]
        , dependency <- edgeDependencies entry
        , dependency `elem` acceptance
        , dependency /= number
        ]
  where
    readEntry file = do
        ls <- readLines file
        pure
            PhaseEdges
                { edgeFile = file
                , edgePhase = phaseNumberOf file
                , edgeSubstrates = phaseHeaderFieldValue "Substrates" ls
                , edgeDependencies = maybe [] referencedPhaseNumbers (fieldBlockValue "Depends on" ls)
                }

-- | One phase's identity, declared substrate, and dependency edges.
data PhaseEdges = PhaseEdges
    { edgeFile :: FilePath
    , edgePhase :: Maybe Int
    , edgeSubstrates :: Maybe String
    , edgeDependencies :: [Int]
    }

{- | § A: the narrative is strictly additive, so no phase document announces a
removal, a retirement, or a correction. A hit here means a reversal crept back
in, and the fix is to rewrite the phase that introduced the surface.
-}
checkNoReversal :: FilePath -> FilePath -> IO [Violation]
checkNoReversal root file = do
    ls <- readLines file
    let rel = rrel root file
        -- Only sprint titles and phase titles are scanned. Prose legitimately says
        -- "release removes the directory"; a *title* that announces a removal is
        -- the signal that a phase is undoing an earlier one.
        titles = [l | l <- ls, "### Sprint " `isPrefixOf` trim l || "# Phase " `isPrefixOf` trim l]
    pure
        [ Violation rel (concat ["phase narrative reverses earlier work: ", word, " in ", trim l])
        | l <- titles
        , word <- reversalVocabulary
        , word `isInfixOf` l
        ]

{- | The vocabulary that marks a phase as undoing another (§ A).

Deliberately narrow. @Reopen@ is /not/ here: reopening an abandoned run is the
recovery phase's own domain vocabulary, and banning the word would force a worse
title rather than catch a reversal. The phase-reopening case this check exists
for is already covered by @Superseded@ and @Historical@, and by the ordering
check — a genuine reopening shows up as a dependency that is not strictly lower.
-}
reversalVocabulary :: [String]
reversalVocabulary =
    [ "Historical"
    , "Superseded"
    , "Retire"
    , "Retired"
    , "Deprecat"
    , "Remove the"
    , "Removal of"
    , "Corrected"
    , "Reproduced"
    ]

{- | § C and § G: every sprint declares a status from the closed vocabulary, an
@Active@ sprint has a non-empty @#### Remaining Work@, and no sprint carries a
@Blocked by@ field (there is nothing later to wait on).
-}
checkSprintStructure :: FilePath -> FilePath -> IO [Violation]
checkSprintStructure root file = do
    ls <- readLines file
    let rel = rrel root file
        blocked =
            [ Violation rel "sprint carries a '**Blocked by**' field, but a phase depends only on lower phases"
            | any (\l -> "**Blocked by**:" `isPrefixOf` trim l) ls
            ]
        titles =
            [ (title, trim (drop 1 (dropWhile (/= '[') title)))
            | l <- ls
            , "### Sprint " `isPrefixOf` trim l
            , let title = trim l
            ]
        badTag =
            [ Violation rel ("sprint title has no [Done|Active|Planned] tag: " ++ title)
            | (title, tag) <- titles
            , takeWhile (/= ']') tag `notElem` ["Done", "Active", "Planned"]
            ]
        sections = documentSections ls
        activeWithoutWork =
            [ Violation rel ("an Active " ++ sprint ++ " has an empty '#### Remaining Work' section")
            | sprint <- activeSprints sections
            , s <- remainingWorkOf sections sprint
            , all (null . trim) (sectionBody s)
            ]
        -- The title tag and the body field are two independent declarations of one
        -- fact, and every other sprint check reads the body while this one reads
        -- the tag. Disagreement would let a sprint present as Done in the plan's
        -- own table of contents while every rule that constrains a Done sprint
        -- looked at the other value and skipped it.
        tagDisagreement =
            [ Violation
                rel
                (sprint ++ " title tag is [" ++ tag ++ "] but its '**Status**' reads " ++ body)
            | s <- sections
            , sectionLevel s == 3
            , "Sprint " `isPrefixOf` sectionTitle s
            , Just sprint <- [sectionSprint s]
            , let tag = takeWhile (/= ']') (drop 1 (dropWhile (/= '[') (sectionTitle s)))
            , Just body <- [fieldValue "Status" (sectionBody s)]
            , tag /= body
            ]
        -- An Active sprint owes work, so a missing section is refused exactly as a Done sprint's is.
        activeWithoutSection =
            [ Violation rel ("an Active " ++ sprint ++ " has no '#### Remaining Work' section")
            | sprint <- activeSprints sections
            , null (remainingWorkOf sections sprint)
            ]
        -- The body field is the sprint's status; the title tag is only its echo, so a sprint with no body
        -- field has no status at all.
        missingBodyStatus =
            [ Violation rel (sprint ++ " has no '**Status**' field")
            | s <- sections
            , sectionLevel s == 3
            , "Sprint " `isPrefixOf` sectionTitle s
            , Just sprint <- [sectionSprint s]
            , isNothing (fieldValue "Status" (sectionBody s))
            ]
    pure (concat [blocked, badTag, activeWithoutWork, activeWithoutSection, missingBodyStatus, tagDisagreement])

{- | § A: a Remaining Work section never cites a later phase.

@Depends on@ is not the only place a phase can claim a later one gates it.
"This closes when a later phase lands", written in a @Remaining Work@ section, is the
same claim in prose, and 'checkPhaseOrdering' cannot see it. That is the claim
§ A forbids outright — there is nothing later for a phase to wait on — so a
document making it is describing an order the numbering does not have.

The scope is the whole precision of the check. A forward link in
@## Phase Objective@ or @#### Validation@ is a __scope statement__ — "the row
that ships a transaction to another frame is the providers phase's" — and stays
legal, because saying who owns what is not saying what blocks you. No predicate
over prose can separate the two, so the section a sentence sits in is what
decides: Remaining Work states what /this/ phase owes, and a boundary belongs
where the phase says what it is.
-}
checkRemainingWorkOrdering :: FilePath -> FilePath -> IO [Violation]
checkRemainingWorkOrdering root file = do
    ls <- readLines file
    let rel = rrel root file
    pure $ case phaseNumberOf file of
        Nothing -> []
        Just self ->
            [ Violation
                rel
                ( concat
                    [ scopeLabel section
                    , " cites phase "
                    , show linked
                    , "; a Remaining Work section states only what this phase owes, so a scope boundary belongs in the Objective"
                    ]
                )
            | section <- documentSections ls
            , sectionLevel section `elem` [2, 4]
            , isRemainingWorkTitle (sectionTitle section)
            , line <- sectionBody section
            , linked <- nub (referencedPhaseNumbers line)
            , linked > self
            ]
  where
    scopeLabel section = case sectionSprint section of
        Just sprint -> sprint ++ "'s '#### Remaining Work'"
        Nothing -> "the phase's '## Remaining Work'"

{- | § C: an @Active@ phase carries a non-empty @## Remaining Work@, spelled one
way.

§ C says "@Active@ requires a @Remaining Work@ section" without fixing the
heading, and the plan drifted into two spellings. The presence test accepts both,
so a drifted document reports its spelling and nothing else; a separate violation
is what makes @## Phase Remaining Work@ illegal. Splitting it that way keeps one
defect to one message with the correction in it — treating the drifted spelling
as /absent/ would tell an author to add a second section.

The status comes from 'phaseHeaderFieldValue', never 'fieldValue': a sprint's own
@**Status**: Active@ must not decide whether the phase owes a section.
-}
checkActivePhaseRemainingWork :: FilePath -> FilePath -> IO [Violation]
checkActivePhaseRemainingWork root file = do
    ls <- readLines file
    let rel = rrel root file
        sections =
            [ section
            | section <- documentSections ls
            , sectionLevel section == 2
            , isRemainingWorkTitle (sectionTitle section)
            ]
        drift =
            [ Violation
                rel
                "phase-level remaining work is headed '## Phase Remaining Work'; § C's section is '## Remaining Work'"
            | section <- sections
            , sectionTitle section == "Phase Remaining Work"
            ]
        active = phaseHeaderFieldValue "Status" ls == Just "Active"
        missing =
            [ Violation rel "an Active phase has no '## Remaining Work' section"
            | active
            , null sections
            ]
        empty =
            [ Violation rel "an Active phase has an empty '## Remaining Work' section"
            | active
            , section <- sections
            , all (null . trim) (sectionBody section)
            ]
    pure (drift ++ missing ++ empty)

{- | § C: an Active phase names the sprint that owns its owed work.

An Active phase's @## Remaining Work@ is where the plan says what is still owed,
and until it names a sprint the owed run has nowhere to be recorded — the phase
would close by deleting a paragraph rather than by filling in a sprint's
@#### Validation@. Requiring the citation makes closing the phase the same act as
closing the sprint that owns the run, which is the only reading under which a
reopened phase has a defined way back to Done.
-}
checkActivePhaseOwnsRemainingWork :: FilePath -> FilePath -> IO [Violation]
checkActivePhaseOwnsRemainingWork root file = do
    ls <- readLines file
    let rel = rrel root file
        sections = documentSections ls
        active = phaseHeaderFieldValue "Status" ls == Just "Active"
        phaseWork =
            [ s
            | s <- sections
            , sectionLevel s == 2
            , isRemainingWorkTitle (sectionTitle s)
            ]
        cited = nub (concatMap (concatMap sprintCitations . sectionBody) phaseWork)
        known = [sprint | s <- sections, Just sprint <- [sectionSprint s]]
        stillActive = activeSprints sections
        missingCitation =
            [ Violation
                rel
                "an Active phase's '## Remaining Work' names no sprint; the owed run has no '#### Validation' to land in"
            | active
            , null cited
            ]
        unknownSprint =
            [ Violation
                rel
                ("an Active phase's '## Remaining Work' cites " ++ sprint ++ ", which this phase does not define")
            | active
            , sprint <- cited
            , sprint `notElem` known
            ]
        noneActive =
            [ Violation
                rel
                "an Active phase's '## Remaining Work' cites no Active sprint; the sprint owning the owed run is Active"
            | active
            , not (null cited)
            , all (`notElem` stillActive) cited
            ]
    pure (missingCitation ++ unknownSprint ++ noneActive)

-- | Every complete @Sprint N.M@ label, including a split sprint's suffix.
sprintCitations :: String -> [String]
sprintCitations = go
  where
    go [] = []
    go s
        | "Sprint " `isPrefixOf` s
        , (major@(_ : _), '.' : afterDot) <- span isDigit (drop 7 s)
        , (minor@(_ : _), afterMinor) <- span isDigit afterDot =
            let (suffix, remaining) = span isAlphaNum afterMinor
             in ("Sprint " ++ major ++ "." ++ minor ++ suffix) : go remaining
        | otherwise = go (drop 1 s)

{- | § C and § G: a @Done@ sprint has a @#### Remaining Work@ and it reads
"None".

§ C says @Done@ requires "no remaining work in its scope", and § G makes the
section mandatory. The convention the plan already keeps is @None. <scope
note>@ — the note says which phase owns what this sprint does not, which is
useful and is not work this sprint owes. So the check pins the first word rather
than demanding an empty section.

A sprint that genuinely still owes something is not @Done@; a sprint whose owed
item is a live confirmation belongs to the acceptance phase that declares the
hardware (§ II), named there rather than parked here.
-}
checkDoneSprintRemainingWork :: FilePath -> FilePath -> IO [Violation]
checkDoneSprintRemainingWork root file = do
    ls <- readLines file
    let rel = rrel root file
        sections = documentSections ls
        done = sprintsWithStatus "Done" sections
        missing =
            [ Violation rel ("Done " ++ sprint ++ " has no '#### Remaining Work' section")
            | sprint <- done
            , null (remainingWorkOf sections sprint)
            ]
        declaresWork =
            [ Violation
                rel
                ( "Done "
                    ++ sprint
                    ++ " declares remaining work; a Done sprint's '#### Remaining Work' begins with 'None'"
                )
            | sprint <- done
            , section <- remainingWorkOf sections sprint
            , not (beginsWithNone (sectionBody section))
            ]
    pure (missing ++ declaresWork)
  where
    beginsWithNone body = case dropWhile (null . trim) body of
        (l : _) -> "None" `isPrefixOf` trim l
        [] -> False

{- | A @Done@ phase declares no phase-level remaining work (§ C).

'checkDoneSprintRemainingWork' holds every *sprint* to this rule and
'checkActivePhaseRemainingWork' holds an @Active@ *phase* to its converse, but
nothing read a phase-level @## Remaining Work@ against the phase's own
@**Status**@ — so the one combination left unchecked was the one that actually
occurred. On 2026-09-08 the worked-demo phase
(@DEVELOPMENT_PLAN\/phase-24-worked-demo.md@) was found sitting @Done@, with a
current @**Gate evidence**@ row, above a phase-level section still naming its
live matrix run as owed — while the sprint that owns that run was itself
@[Done]@ with its own remaining work @None@. It was stale text left behind at closure
rather than real owed work, but § C is unambiguous that @Done@ requires \"no
remaining work in its scope\", and a reader had no way to tell the two apart.

The rule is deliberately the same shape as the sprint rule — the section must
begin with @None@ — so that closing a phase means writing the same word in both
places rather than deleting a section.
-}
checkDonePhaseRemainingWork :: FilePath -> FilePath -> IO [Violation]
checkDonePhaseRemainingWork root file = do
    ls <- readLines file
    let rel = rrel root file
        sections = documentSections ls
        phaseRemaining =
            [ s
            | s <- sections
            , sectionLevel s == 2
            , isRemainingWorkTitle (sectionTitle s)
            ]
    pure
        [ Violation
            rel
            ( "Done phase declares remaining work; a Done phase's '## "
                ++ sectionTitle s
                ++ "' begins with 'None'"
            )
        | fieldValue "Status" ls == Just "Done"
        , s <- phaseRemaining
        , not (beginsWithNone (sectionBody s))
        ]
  where
    beginsWithNone body = case dropWhile (null . trim) body of
        (l : _) -> "None" `isPrefixOf` trim l
        [] -> False

{- | § II: every @**Substrates**@ declaration draws from the closed set, and the
phase /document/ as a whole declares at most one substrate beyond the
@linux-cpu@ baseline, so no phase is unclosable on a single machine.

A declaration is a comma-separated list of tokens (@linux-cpu, nvidia@ is the
baseline plus one accelerator); each token must be in 'substrateVocabulary'.
The budget is counted across the header and every sprint together, because the
machine a phase closes on is the one its whole document needs: a header that
declares the baseline above a sprint declaring @windows@, or an @apple-silicon@
header above an @nvidia@ sprint, each budget one declaration at a time and
together need two machines. A baseline header (@linux-cpu@, @none@ or
@none (static)@) is therefore also refused when any sprint declares an
accelerator, since the phase's gate would then wait on hardware its header does
not name. The dated narrative of a sprint is history and is not read.

Every declaration is read, not one value per document: reading one value covered
30 of the plan's 406 and is why an em-dash stood in a sprint's substrate field.
-}
checkSubstrateBudget :: FilePath -> FilePath -> IO [Violation]
checkSubstrateBudget root file = do
    ls <- readLines file
    let rel = rrel root file
        header = phaseHeaderBlock ls
        headerDeclarations = fieldBlockValues "Substrates" header
        sprintDeclarations = fieldBlockValues "Substrates" (drop (length header) ls)
        declarations = headerDeclarations ++ sprintDeclarations
        accelerators declared = nub [t | raw <- declared, t <- substrateTokens raw, t `elem` acceleratorSubstrates]
        headerSpecial = accelerators headerDeclarations
        sprintSpecial = accelerators sprintDeclarations
        wholeDocument = accelerators declarations
        overBudget =
            [ Violation
                rel
                ("phase declares more than one non-baseline substrate: " ++ unwords wholeDocument)
            | length wholeDocument > 1
            ]
        baselineHeader =
            [ Violation
                rel
                ( "phase header declares the baseline but a sprint declares "
                    ++ unwords sprintSpecial
                    ++ "; the header names the machine the phase needs"
                )
            | null headerSpecial
            , not (null sprintSpecial)
            ]
        unknown raw =
            [ Violation
                rel
                ("substrate declaration is not one of " ++ unwords substrateVocabulary ++ ": " ++ token)
            | token <- if null (substrateTokens raw) then [raw] else substrateTokens raw
            , token `notElem` substrateVocabulary
            ]
    pure (overBudget ++ baselineHeader ++ concatMap unknown declarations)

-- | The tokens of one @**Substrates**@ declaration, split on commas.
substrateTokens :: String -> [String]
substrateTokens raw = filter (not . null) (map trim (splitOnComma raw))
  where
    splitOnComma text = case break (== ',') text of
        (token, []) -> [token]
        (token, _ : rest) -> token : splitOnComma rest

-- | The substrates that need hardware beyond the @linux-cpu@ baseline.
acceleratorSubstrates :: [String]
acceleratorSubstrates = ["apple-silicon", "nvidia", "windows"]

{- | § A, § C, § II: a phase's gate names at most one gate hardware set, and the one
a non-baseline phase names is the one its substrate implies.

The closed set is @macos/arm@, @linux/cuda@ and @windows/cuda@ (see
'gateHardwareFor'). The phase header's @**Gate**@ field is read whole, as its
continuation lines are joined first, and a token counts wherever it appears in
it. Two sets is the failure the standard names: a gate that waits for one
machine and then another is the interruption by a change of hardware the
one-machine rule exists to prevent. A header that declares @apple-silicon@,
@nvidia@ or @windows@ is further refused when its gate names a set other than
@macos/arm@, @linux/cuda@ or @windows/cuda@ respectively. A baseline phase may
name one set (the Incus and base-image gates name @linux/cuda@); a gate that
names none is not read as a refusal, because the baseline gates are pure-static
or @linux-cpu@ ones.

Only the header's declarations are read. A sprint's @Validation@ is dated history,
and the sprint narrative is free to name any machine that produced it.
-}
checkGateHardware :: FilePath -> FilePath -> IO [Violation]
checkGateHardware root file = do
    ls <- readLines file
    let rel = rrel root file
        header = phaseHeaderBlock ls
        gate = fromMaybe "" (fieldBlockValue "Gate" header)
        named = [token | token <- gateHardwareTokens, token `isInfixOf` gate]
        declared = nub [t | raw <- fieldBlockValues "Substrates" header, t <- substrateTokens raw, t `elem` acceleratorSubstrates]
        tooMany = [Violation rel ("gate names more than one gate hardware set: " ++ unwords named) | length named > 1]
    pure (tooMany ++ concatMap (wrongGateHardware rel named) declared)

-- | The refusals for a gate that names hardware other than the one a declared substrate implies.
wrongGateHardware :: FilePath -> [String] -> String -> [Violation]
wrongGateHardware rel named substrate = case gateHardwareFor substrate of
    Nothing -> []
    Just expected -> [Violation rel (describe token expected) | token <- named, token /= expected]
  where
    describe token expected =
        "gate names "
            ++ token
            ++ " but the phase declares "
            ++ substrate
            ++ ", whose gate hardware is "
            ++ expected

-- | The closed set of gate hardware a @**Gate**@ field may name.
gateHardwareTokens :: [String]
gateHardwareTokens = ["macos/arm", "linux/cuda", "windows/cuda"]

-- | The gate hardware a non-baseline substrate implies.
gateHardwareFor :: String -> Maybe String
gateHardwareFor substrate = lookup substrate [("apple-silicon", "macos/arm"), ("nvidia", "linux/cuda"), ("windows", "windows/cuda")]

{- | The closed set a @**Substrates**@ declaration draws from.

@none (static)@ is spelled out rather than parsed apart: it is the value the plan
uses for a phase that declares no substrate and says why, and admitting a
parenthetical suffix generally would admit any suffix.
-}
substrateVocabulary :: [String]
substrateVocabulary =
    [ "none"
    , "none (static)"
    , "linux-cpu"
    , "apple-silicon"
    , "nvidia"
    , "windows"
    ]

{- | The plan standards' rule that each contract names its owning phase.

Read as "any @phase-NN-@ link somewhere in the section", the rule would be
satisfied by a citation that means nothing — § O mentions ten phases and is owned
by one — so the naming is a declared field and this reads that field. A contract
whose owner is not stated is a contract nobody's closure makes true.

Scoped to the sections beneath @## hostbootstrap-Specific Contracts@. § A–§ J and
§ II are core principles about how the plan is written; they own no phase and
must not be asked to.
-}
checkContractOwnership :: FilePath -> IO [Violation]
checkContractOwnership = checkContractOwnershipWith "hostbootstrap-Specific Contracts"

checkContractOwnershipWith :: String -> FilePath -> IO [Violation]
checkContractOwnershipWith heading root = do
    let standards = root </> "DEVELOPMENT_PLAN" </> "development_plan_standards.md"
        rel = rrel root standards
    exists <- doesFileExist standards
    if not exists
        then pure [Violation rel "required plan standards document is missing"]
        else do
            ls <- readLines standards
            let marker = "## " ++ heading
                contractLines = takeWhile (not . ("## " `isPrefixOf`) . trim) (drop 1 (dropWhile ((/= marker) . trim) ls))
                hasHeading = any ((== marker) . trim) ls
                lettered =
                    [ letters
                    | section <- documentSections contractLines
                    , sectionLevel section == 3
                    , Just letters <- [letteredSection (sectionTitle section)]
                    ]
                -- A check scoped to a heading reads nothing when the heading is renamed, so the heading and at
                -- least one lettered contract beneath it are themselves required.
                missingScope
                    | not hasHeading =
                        [Violation rel ("the plan standards have no '" ++ marker ++ "' heading, so no contract is checked")]
                    | null lettered =
                        [Violation rel ("'" ++ marker ++ "' holds no lettered level-3 contract section")]
                    | otherwise = []
            pure
                ( missingScope
                    ++ [ Violation
                            rel
                            ( "contract section "
                                ++ letters
                                ++ " names no owning phase; each contract opens with an '**Owning phase**:' line linking one"
                            )
                       | section <- documentSections contractLines
                       , sectionLevel section == 3
                       , Just letters <- [letteredSection (sectionTitle section)]
                       , null
                            [ target
                            | line <- sectionBody section
                            , "**Owning phase**:" `isPrefixOf` trim line
                            , target <- linkTargets line
                            , isJust (phaseNumberOf target)
                            ]
                       ]
                )

{- | @"K. Host-Tool Resolution Doctrine"@ yields @Just "K"@.

Only an all-caps run followed by a period and a space counts, so an ordinary
prose heading inside the contracts is not mistaken for one.
-}
letteredSection :: String -> Maybe String
letteredSection title = case span (\c -> c >= 'A' && c <= 'Z') title of
    (letters@(_ : _), '.' : ' ' : _) -> Just letters
    _ -> Nothing

{- | § I: every row of the legacy ledger names a __deleting phase__ that resolves.

The ledger is permitted only because it records repository state — code still
standing that the architecture does not want — rather than a plan obligation. An
unowned row is exactly how that distinction collapses: with no phase whose
completion removes it, a row becomes a standing cleanup obligation, which is the
repair log § A forbids. So a row whose link does not resolve to a real phase
document fails the build, and the ledger's absence is not a violation because an
empty ledger is the healthy end state.
-}
checkLegacyLedger :: FilePath -> IO [Violation]
checkLegacyLedger root = do
    let ledger = root </> "DEVELOPMENT_PLAN" </> "legacy_tracking_for_deletion.md"
        rel = rrel root ledger
    exists <- doesFileExist ledger
    if not exists
        then pure []
        else do
            ls <- readLines ledger
            let rows = [l | l <- trackedTableLines ls, isTrackedRow l]
                malformed =
                    [ Violation
                        rel
                        (concat ["legacy ledger row has ", show cells, " cells; the ledger declares four columns (Shape, Location, Why, Deleted by): ", trim row])
                    | row <- rows
                    , let cells = length (tableCells row)
                    , cells /= 4
                    ]
            owned <- concatMapM (rowViolations root rel) [row | row <- rows, length (tableCells row) == 4]
            pure (malformed ++ owned)

{- | The pipe-led lines of the @## Tracked shapes@ table, or of the whole file when that heading is absent, so a
renamed heading cannot hide the rows.
-}
trackedTableLines :: [String] -> [String]
trackedTableLines ls =
    [ l
    | l <- scoped
    , "|" `isPrefixOf` trimStart l
    ]
  where
    scoped = case dropWhile ((/= "## Tracked shapes") . trim) ls of
        [] -> ls
        (_ : rest) -> takeWhile (not . ("## " `isPrefixOf`) . trimStart) rest

{- | A table row that tracks a shape, as opposed to the header or its separator. Any other pipe-led line counts,
however few cells it has, so a short row is reported as malformed rather than skipped.
-}
isTrackedRow :: String -> Bool
isTrackedRow l =
    not ("| Shape" `isPrefixOf` trimStart l)
        && not ("|---" `isPrefixOf` filter (/= ' ') (trimStart l))

-- | The cells of one table row, keeping blank ones and dropping only the empty fragments outside the outer pipes.
tableCells :: String -> [String]
tableCells row = inner (splitOn '|' (trim row))
  where
    inner fragments = dropOuter (dropOuterFront fragments)
    dropOuterFront ("" : rest) = rest
    dropOuterFront other = other
    dropOuter fragments = case reverse fragments of
        ("" : rest) -> reverse rest
        _ -> fragments

{- | The deleting phase a row names must resolve, and there must be exactly one.

Read from the row's last cell — its @Deleted by@ column — rather than from the
whole line, so a phase cited in the @Why@ column can neither satisfy the
requirement nor inflate the count.

Two owners is the same failure as none. A row is the unit of "who removes this",
and a shape whose pieces two phases remove is two shapes; leaving them in one row
means neither phase's completion empties it, which is the standing cleanup
obligation § A forbids. The fix is always to split the row.
-}
rowViolations :: FilePath -> FilePath -> String -> IO [Violation]
rowViolations root rel row =
    case linkTargets (deletingCell row) of
        [] ->
            pure
                [ Violation
                    rel
                    "legacy ledger row names no deleting phase; § I requires every row to name one"
                ]
        targets -> do
            unresolved <- concatMapM (resolveTarget root rel) targets
            let arity =
                    [ Violation
                        rel
                        ( "legacy ledger row names "
                            ++ show (length targets)
                            ++ " deleting phases; § I requires exactly one, so split the row: "
                            ++ unwords targets
                        )
                    | length targets > 1
                    ]
            pure (arity ++ unresolved)
  where
    resolveTarget r f target = do
        let candidate = r </> "DEVELOPMENT_PLAN" </> target
        present <- existsExactCase r candidate doesFileExist
        pure
            [ Violation f ("legacy ledger row names an unresolvable deleting phase: " ++ target)
            | not present
            ]

{- | A ledger row's @Deleted by@ cell.

The table's declared shape is four columns between leading and trailing pipes.
Taking the last cell rather than indexing keeps this robust to a pipe inside an
earlier cell's code span.
-}
deletingCell :: String -> String
deletingCell row = case reverse (splitOn '|' (trim row)) of
    ("" : cell : _) -> cell
    (cell : _) -> cell
    [] -> row

splitOn :: Char -> String -> [String]
splitOn sep xs = case break (== sep) xs of
    (chunk, _ : rest) -> chunk : splitOn sep rest
    (chunk, []) -> [chunk]

-- | Markdown link targets in one line, unadorned by anchors or titles.
linkTargets :: String -> [String]
linkTargets = go
  where
    go [] = []
    go (c : rest)
        | c == '(' =
            let (target, remainder) = break (== ')') rest
             in [takeWhile (/= '#') target | isPhaseTarget target] ++ go remainder
        | otherwise = go rest
    isPhaseTarget t = "phase-" `isPrefixOf` t && ".md" `isInfixOf` t

checkReadmeRefs :: FilePath -> IO [Violation]
checkReadmeRefs root = do
    let readme = root </> "README.md"
        rel = rrel root readme
    exists <- doesFileExist readme
    if not exists
        then pure [Violation rel "required root document is missing"]
        else do
            contents <- readText readme
            pure $
                concat
                    [ [Violation rel "root README.md does not reference documents/" | not ("documents/" `isInfixOf` contents)]
                    , [Violation rel "root README.md does not reference DEVELOPMENT_PLAN/" | not ("DEVELOPMENT_PLAN/" `isInfixOf` contents)]
                    ]

{- | The canonical top-level categories under @documents/@. A directory outside
this set is a taxonomy violation; adding a category requires updating
@documents/documentation_standards.md § Taxonomy@ and this list in the same
change (see @development_plan_standards.md@).
-}
allowedTaxonomy :: [String]
allowedTaxonomy = ["architecture", "engineering", "operations", "languages"]

{- | Governed @documents/@ files use lowercase @snake_case@ names with a @.md@
suffix; @README.md@ is the only permitted exception under @documents/@ (the
other ALL-CAPS root names live at the repository root). Pure.
-}
checkNaming :: FilePath -> FilePath -> [Violation]
checkNaming root file =
    let rel = rrel root file
        name = takeFileName file
     in [ Violation rel ("file name is not lowercase snake_case: " ++ name)
        | name /= "README.md"
        , not (isSnakeCaseMd name)
        ]

{- | A name is @snake_case.md@ when the stem is non-empty and uses only
lowercase letters, digits, and underscores.
-}
isSnakeCaseMd :: String -> Bool
isSnakeCaseMd name =
    case reverse <$> stripPrefix' "dm." (reverse name) of
        Nothing -> False
        Just stem -> not (null stem) && all isSnakeChar stem
  where
    isSnakeChar c = isDigit c || c == '_' || (c >= 'a' && c <= 'z')
    stripPrefix' p s = if p `isPrefixOf` s then Just (drop (length p) s) else Nothing

{- | Every immediate subdirectory of @documents/@ must be a declared taxonomy
category ('allowedTaxonomy'). Files directly under @documents/@ (the suite
@README.md@ and @documentation_standards.md@) are unconstrained here.
-}
checkTaxonomy :: FilePath -> IO [Violation]
checkTaxonomy = checkTaxonomyWith allowedTaxonomy

checkTaxonomyWith :: [String] -> FilePath -> IO [Violation]
checkTaxonomyWith taxonomy root = do
    let docsDir = root </> "documents"
    exists <- doesDirectoryExist docsDir
    if not exists
        then pure []
        else do
            entries <- listDirectory docsDir
            subdirs <- filterM (doesDirectoryExist . (docsDir </>)) entries
            pure
                [ Violation
                    ("documents" </> d)
                    ("documents/ category not in the canonical taxonomy " ++ show taxonomy)
                | d <- subdirs
                , d `notElem` taxonomy
                ]

checkLinks :: FilePath -> FilePath -> IO [Violation]
checkLinks root file = readMarkdown root file >>= checkParsedLinks root file

readMarkdown :: FilePath -> FilePath -> IO (Either Violation Markdown)
readMarkdown root file = do
    source <- readText file
    case parseMarkdown file source of
        Left problem -> pure (Left (Violation (rrel root file) ("cannot parse Markdown: " ++ problem)))
        Right summary -> do
            (links, headings) <- evaluate (force (linkDestinations summary, headingIds summary))
            pure (Right (Markdown links headings))

checkParsedLinks :: FilePath -> FilePath -> Either Violation Markdown -> IO [Violation]
checkParsedLinks _ _ (Left violation) = pure [violation]
checkParsedLinks root file (Right markdown) = concatMapM check (localLinks markdown)
  where
    check (target, LocalDestination path _) = do
        let resolved = resolveLinkPath file path
        present <- if null path then pure True else existsExactCase root resolved pathExists
        pure [Violation (rrel root file) ("unresolved relative link: " ++ target) | not present]
    pathExists path = do
        isFile <- doesFileExist path
        if isFile then pure True else doesDirectoryExist path

localLinks :: Markdown -> [(String, LocalDestination)]
localLinks markdown = [(target, local) | target <- nub (linkDestinations markdown), Just local <- [localDestination target]]

resolveLinkPath :: FilePath -> FilePath -> FilePath
resolveLinkPath file path
    | null path = file
    | otherwise = normalise (takeDirectory file </> path)

-- ---------------------------------------------------------------------------
-- Link extraction
-- ---------------------------------------------------------------------------

{- | A target is checkable when it is a relative in-repo path: not an external
URL, not a pure anchor, and not a placeholder ("...", angle brackets, spaces).
-}
isCheckableTarget :: String -> Bool
isCheckableTarget t =
    and [not (null t), relative, not ("..." `isInfixOf` t), validCharacters, nonemptyPath]
  where
    relative = not (any (`isPrefixOf` t) ["http://", "https://", "mailto:", "#", "/"])
    validCharacters = not (any (`elem` ("<> " :: String)) t)
    nonemptyPath = takeWhile (/= '#') t /= ""

-- | Extract every @](target)@ target from a line.
extractLinkTargets :: String -> [String]
extractLinkTargets = go
  where
    go [] = []
    go (']' : '(' : rest) =
        let (target, rest') = break (== ')') rest
         in target : go (drop 1 rest')
    go (_ : rest) = go rest

{- | Drop lines inside fenced code blocks (``` fences) so example links in the
standards docs are not treated as real references.
-}
stripFencedCode :: [String] -> [String]
stripFencedCode = go False
  where
    go _ [] = []
    go inside (l : rest)
        | "```" `isPrefixOf` trimStart l = go (not inside) rest
        | inside = go inside rest
        | otherwise = l : go inside rest

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

isPhaseDoc :: FilePath -> Bool
isPhaseDoc f = "phase-" `isPrefixOf` takeFileName f && ".md" `isSuffixOf` f

-- | The execution position a phase document's filename declares.
phaseNumberOf :: FilePath -> Maybe Int
phaseNumberOf f = case span isDigit (drop (length ("phase-" :: String)) (takeFileName f)) of
    (digits@(_ : _), '-' : _) -> Just (read digits)
    _ -> Nothing

{- | The value of a @**Field**: value@ header line, trimmed. Only the first
occurrence is read, so a sprint-level field cannot shadow the phase header.
-}
fieldValue :: String -> [String] -> Maybe String
fieldValue field ls = case [trim (drop (length prefix) (trim l)) | l <- ls, prefix `isPrefixOf` trim l] of
    (v : _) -> Just v
    [] -> Nothing
  where
    prefix = "**" ++ field ++ "**:"

{- | Read a field only from the phase-level header block. A sprint's own
@**Status**@ must never stand in for a missing phase status.
-}
phaseHeaderFieldValue :: String -> [String] -> Maybe String
phaseHeaderFieldValue field = fieldValue field . phaseHeaderBlock

{- | The lines before the first heading of level two or deeper. A literal @## @ ended the block only at a section
heading, so a first @### Sprint@ placed before any @## @ was read as part of the header and its fields filled in
for a phase that declared none.
-}
phaseHeaderBlock :: [String] -> [String]
phaseHeaderBlock = takeWhile (not . startsSection)
  where
    startsSection line = case headingOf line of
        Just (level, _) -> level >= 2
        Nothing -> False

{- | Every phase number a @Depends on@ value mentions.

Two spellings, because the plan uses one and this read the other. A @phase-NN-@
link target is the durable form; @Phase NN@ in prose is what all thirty fields
actually contain, so reading links alone made 'checkPhaseOrdering' — the check
its own comment calls the one the doctrine rests on — match nothing and fire
never. The prose form requires a word boundary before @Phase@ so a word ending
in those letters contributes nothing.
-}
referencedPhaseNumbers :: String -> [Int]
referencedPhaseNumbers = go True
  where
    go boundary s = case s of
        [] -> []
        (c : rest)
            | Just after <- stripPrefix' "phase-" s
            , (digits@(_ : _), '-' : _) <- span isDigit after ->
                read digits : go False rest
            | boundary
            , Just after <- stripPrefix' "Phase " s
            , (digits@(_ : _), remainder) <- span isDigit (dropWhile (== ' ') after)
            , not (startsWithDot remainder) ->
                read digits : go False rest
            | otherwise -> go (not (isAlphaNum c || c == '-')) rest
    -- A sprint identifier ("Sprint" then a dotted number) is not a dependency;
    -- a phase number is never followed by a dot and a digit.
    startsWithDot ('.' : d : _) = isDigit d
    startsWithDot _ = False
    stripPrefix' p xs
        | p `isPrefixOf` xs = Just (drop (length p) xs)
        | otherwise = Nothing

{- | One markdown section: its heading level, its title, the sprint it sits
inside, and its body up to the next heading of __any__ level.

Sprint attribution is the subtle part. A phase's own @## Remaining Work@ follows
the last @### Sprint@ heading in the file, so a scan that splits only on sprint
headings attributes it to that sprint and every phase-level check over it goes
vacuous. A level-two heading therefore closes the enclosing sprint, so a
phase-level section is attributed to the phase and a sprint-level one to its
sprint, and one parser serves both.
-}
data DocSection = DocSection
    { sectionLevel :: Int
    , sectionTitle :: String
    , sectionSprint :: Maybe String
    -- ^ @Just a sprint label@ when the section sits inside one.
    , sectionBody :: [String]
    }

{- | Every section of a document.

Fenced code is removed first, so a comment inside a @```@ block cannot
masquerade as a heading and truncate a body.
-}
documentSections :: [String] -> [DocSection]
documentSections = go Nothing . stripFencedCode
  where
    go _ [] = []
    go sprint (l : rest) = case headingOf l of
        Nothing -> go sprint rest
        Just (level, title) ->
            let sprint'
                    | level <= 2 = Nothing
                    | "Sprint " `isPrefixOf` title = Just (trim (takeWhile (/= ':') title))
                    | otherwise = sprint
                (body, remainder) = break (isJust . headingOf) rest
             in DocSection level title sprint' body : go sprint' remainder

-- | @(level, title)@ for an ATX heading line.
headingOf :: String -> Maybe (Int, String)
headingOf raw = case span (== '#') (trim raw) of
    (hashes@(_ : _), ' ' : title) -> Just (length hashes, trim title)
    _ -> Nothing

{- | The sprints a document declares with a given @**Status**@.

The status is read from the sprint heading's own body — the lines between
@### Sprint N.M@ and its first @####@ subsection — which is exactly where § G
puts it. 'fieldValue' takes the first occurrence, so a later field cannot shadow
it.
-}
sprintsWithStatus :: String -> [DocSection] -> [String]
sprintsWithStatus status sections =
    [ sprint
    | s <- sections
    , sectionLevel s == 3
    , Just sprint <- [sectionSprint s]
    , "Sprint " `isPrefixOf` sectionTitle s
    , fieldValue "Status" (sectionBody s) == Just status
    ]

activeSprints :: [DocSection] -> [String]
activeSprints = sprintsWithStatus "Active"

-- | The @#### Remaining Work@ sections belonging to one sprint.
remainingWorkOf :: [DocSection] -> String -> [DocSection]
remainingWorkOf sections sprint =
    [ s
    | s <- sections
    , sectionLevel s == 4
    , isRemainingWorkTitle (sectionTitle s)
    , sectionSprint s == Just sprint
    ]

{- | Both spellings the plan has used for a remaining-work heading.

'checkActivePhaseRemainingWork' is what makes the second one illegal; every
other check accepts both, so a spelling drift reports as one violation naming
the correction rather than as a missing section.
-}
isRemainingWorkTitle :: String -> Bool
isRemainingWorkTitle t = t `elem` ["Remaining Work", "Phase Remaining Work"]

firstIsTitle :: [String] -> Bool
firstIsTitle ls = case dropWhile (null . trim) ls of
    (l : _) -> "# " `isPrefixOf` l
    [] -> False

hasYamlFrontMatter :: [String] -> Bool
hasYamlFrontMatter ls = case dropWhile (null . trim) ls of
    (l : _) -> trim l == "---"
    [] -> False

anyLineStarts :: String -> [String] -> Bool
anyLineStarts p = any ((p `isPrefixOf`) . trimStart)

readLines :: FilePath -> IO [String]
readLines f = lines <$> readText f

{- | The one reader every governed read goes through: bytes, then UTF-8 decoding that never consults the process
locale, then CRLF folded to LF so a Windows checkout reads as the LF original does. Undecodable bytes become the
replacement character here and are reported by name by 'checkUtf8Encoding' rather than raised as an exception.
-}
readText :: FilePath -> IO String
readText file = do
    bytes <- ByteString.readFile file
    pure (Text.unpack (Text.replace (Text.pack "\r\n") (Text.pack "\n") (TextEncoding.decodeUtf8With TextEncodingError.lenientDecode bytes)))

-- | Every governed file must be valid UTF-8; a file that is not is one violation naming it, not an exception.
checkUtf8Encoding :: FilePath -> [FilePath] -> IO [Violation]
checkUtf8Encoding root files =
    fmap concat . mapM check $ files
  where
    check file = do
        exists <- doesFileExist file
        if not exists
            then pure []
            else do
                bytes <- ByteString.readFile file
                pure
                    [ Violation (rrel root file) "is not valid UTF-8"
                    | Left _ <- [TextEncoding.decodeUtf8' bytes]
                    ]

-- | Recursively list @.md@ files under a directory (sorted, repo-stable).
listMarkdown :: FilePath -> IO [FilePath]
listMarkdown dir = do
    exists <- doesDirectoryExist dir
    if not exists
        then pure []
        else do
            entries <- listDirectory dir
            let paths = map (dir </>) entries
            files <- filterM doesFileExist paths
            subdirs <- filterM doesDirectoryExist paths
            nested <- concatMapM listMarkdown subdirs
            pure (sort (filter ((== ".md") . takeExtension) files ++ nested))

rrel :: FilePath -> FilePath -> FilePath
rrel root = makeRelative (normalise root) . normalise

{- | § D: every path a sprint's @**Implementation**@ field cites resolves in the tree.

A sprint names the files it builds, and until now nothing re-read that name. When a
later change moves a module between Cabal stanzas or consolidates one away, the
citation keeps pointing at a path that is no longer there while the phase stays
@Done@ and its prose stays plausible — the drift is invisible precisely because the
suite that would catch it is green. The check is deliberately literal: it resolves
the cited path from the repository root and says nothing about the contents,
because what rots here is always a name that stopped existing.

A citation carrying a glob is a scope rather than a file and is left alone; a
directory resolves as itself.
-}
checkImplementationPaths :: FilePath -> FilePath -> IO [Violation]
checkImplementationPaths root file = do
    ls <- readLines file
    let rel = rrel root file
        cited = nub (concatMap citedPaths (implementationBlocks ls))
    missing <- filterM (fmap not . resolves) cited
    pure
        [ Violation rel ("'**Implementation**' cites a path that does not exist: " ++ path)
        | path <- missing
        ]
  where
    resolves path = do
        isFile <- existsExactCase root (root </> path) doesFileExist
        isDirectory <- existsExactCase root (root </> path) doesDirectoryExist
        pure (isFile || isDirectory)

{- | § II: a @Done@ phase records gate evidence, and a deferred one records what
tree that evidence covered.

The distinction this turns on is whether the run that validates the plan also
re-executes the phase's gate. Eighteen phases close on the host static gate, so
the same @cabal test all@ that runs this check re-establishes their currency;
their evidence records @covers in-gate@ and needs no digest, because a stamp
re-proved on every run protects nothing.

The other twelve declare something that run does not perform — a live provider, a
realized host, a three-family portability claim, the Python suite. Their evidence
is a claim about a tree that is no longer being tested, so it carries a digest of
exactly the paths the phase declares in @**Evidence covers**@. When those paths
change the digest stops matching and the phase is refused until its gate is re-run
and re-recorded. That is the currency rule in @DEVELOPMENT_PLAN/README.md@ made
mechanical rather than hand-computed, which is what it was when ten phases had to
be reopened by hand.

What this cannot do is prove the run happened: the digest is recomputable without
executing anything. It raises the cost of a stale claim from nothing to
deliberately recording a result that was not obtained, and absent continuous
integration that is the honest ceiling.
-}
checkGateEvidence :: FilePath -> FilePath -> IO [Violation]
checkGateEvidence = checkGateEvidenceWith ProductConformance

checkGateEvidenceWith :: ValidationSelection -> FilePath -> FilePath -> IO [Violation]
checkGateEvidenceWith selection root file = do
    ls <- readLines file
    profiled <- doesFileExist (root </> "quality" </> "profile.yaml")
    let rel = rrel root file
        stripped = stripFencedCode ls
        done = phaseHeaderFieldValue "Status" stripped == Just "Done"
        deferred = phaseHeaderFieldValue "Gate kind" stripped == Just "deferred"
        -- Both come from the header block: a sprint body that quotes a row or a covers line is not evidence.
        header = phaseHeaderBlock stripped
        rows = fieldBlockValues "Gate evidence" header
        parsed = [row | Just row <- map parseEvidenceRow rows]
        cited = map unquote (maybe [] words (fieldBlockValue "Evidence covers" header))
        missingRow =
            [ Violation rel "a Done phase records no '**Gate evidence**' row"
            | done
            , null rows
            ]
        malformed =
            [ Violation
                rel
                ( "'**Gate evidence**' is not <date> ; <host> ; <command> ; pass ; covers <digest|in-gate>: "
                    ++ row
                )
            | row <- rows
            , isNothing (parseEvidenceRow row)
            ]
        wrongCovers =
            [ Violation
                rel
                ( if deferred
                    then "a deferred phase's gate evidence must name the digest it covers, not 'in-gate'"
                    else "a self-verifying phase's gate evidence covers 'in-gate'; the validating run re-executes its gate"
                )
            | done
            , (_, evidenceCovers) <- parsed
            , deferred == (evidenceCovers == "in-gate")
            ]
        missingCovers =
            [ Violation rel "a deferred Done phase names no '**Evidence covers**' paths"
            | done
            , deferred
            , null cited
            ]
        missingScope =
            [ Violation rel ("a deferred Done phase must name " ++ phaseScopePath number ++ " in '**Evidence covers**'")
            | done
            , deferred
            , profiled
            , Just number <- [phaseNumberOf file]
            , phaseScopePath number `notElem` cited
            ]
    measured <- case selection of
        ProductConformance
            | done && deferred && not (null cited) && null missingScope ->
                Just <$> case phaseNumberOf file of
                    Just number
                        | phaseScopePath number `elem` cited ->
                            measurePhaseScope root number (map (\c -> if c == '\\' then '/' else c) rel) cited
                    _ -> either (Left . renderDigestError) (Right . unpackText) <$> measurePathSetDigest root cited
        _ -> pure Nothing
    let stale = case measured of
            Just (Left err) ->
                [Violation rel ("'**Evidence covers**' cannot be measured: " ++ err)]
            Just (Right actual) ->
                [ Violation
                    rel
                    (concat ["gate evidence covers ", recorded, " but '**Evidence covers**' now measures ", actual, "; re-run this phase's gate and re-record it"])
                | (_, recorded) <- parsed
                , recorded /= "in-gate"
                , recorded /= actual
                ]
            Nothing -> []
    pure (concat [missingRow, malformed, wrongCovers, missingCovers, missingScope, stale])

{- | A @Done@ sprint's @#### Validation@ is the record of what proved it, so the suites and cases it names must still exist.
A backticked @FooSpec@ is a file under the test roots, @FooSpec.binding@ a top-level binding in it, a @camelCaseCase@ a
top-level binding in some test file, a @test_name@ a Python test, and a path ending in @.hs@ or @.py@ a file from the
repository root. An Active or Planned sprint's Validation states closure criteria for cases still to be written and is not
read.
-}
checkValidationCitations :: FilePath -> FilePath -> IO [Violation]
checkValidationCitations = checkValidationCitationsWith foundationSourceScope

checkValidationCitationsWith :: SourceScope -> FilePath -> FilePath -> IO [Violation]
checkValidationCitationsWith scope root file = do
    ls <- readLines file
    let sections = documentSections ls
        done = sprintsWithStatus "Done" sections
        citations =
            nub
                [ (sprint, token)
                | s <- sections
                , sectionLevel s == 4
                , sectionTitle s == "Validation"
                , Just sprint <- [sectionSprint s]
                , sprint `elem` done
                , line <- sectionBody s
                , token <- backtickedTokens line
                , ' ' `notElem` token
                ]
    testFiles <- concatMapM (listSourceFiles [".hs"] . (root </>)) (scopeHaskellTests scope)
    pythonFiles <- concatMapM (listSourceFiles [".py"] . (root </>)) (scopePythonTests scope)
    (declared, _) <- identifierCorpus scope root
    let resolves token = resolveCitation root declared testFiles pythonFiles token
    unresolved <- filterM (fmap not . resolves . snd) citations
    pure
        [ Violation
            (rrel root file)
            ( concat
                [ "Done "
                , sprint
                , "'s '#### Validation' cites `"
                , token
                , "`, which resolves to no suite, case, test or file in the tree; cite what exists"
                ]
            )
        | (sprint, token) <- unresolved
        ]

-- | The test roots a Validation citation resolves against.
validationTestRoots :: [FilePath]
validationTestRoots = ["quality/test-support", "quality/test", "core/hostbootstrap-core/test", "demo/test"]

{- | Whether one backticked token names something that exists; a token of no recognised shape is not a citation and
resolves.
-}
resolveCitation :: FilePath -> Set.Set String -> [FilePath] -> [FilePath] -> String -> IO Bool
resolveCitation root declared testFiles pythonFiles token
    | '*' `elem` token = pure True
    | Just (name, binding) <- dottedSpec token = resolveSpecBinding name binding
    | isSpecName token = pure (matchesFilename testFiles || Set.member token declared)
    | isCaseName token = or <$> mapM (fileDeclares token) testFiles
    | isPythonTest token = resolvePythonTest
    | sourcePath = existsExactCase root (root </> token) doesFileExist
    | otherwise = pure True
  where
    sourcePath = '/' `elem` token && any (`isSuffixOf` token) [".hs", ".py"]
    resolveSpecBinding name binding = or <$> mapM (fileDeclares binding) matches
      where
        matches = [file | file <- testFiles, takeBaseName file == name]
    -- A @test_...@ name is a test function under @tests/@ or a module of that name (@test_all@ is a module).
    resolvePythonTest = do
        declarations <- mapM (fileHas (concat ["def ", token, "("])) pythonFiles
        pure (matchesFilename pythonFiles || or declarations)
    isSpecName t = case t of
        (c : _) -> c >= 'A' && c <= 'Z' && "Spec" `isSuffixOf` t && all isAlphaNum t
        [] -> False
    isCaseName t = case t of
        (c : _) -> c >= 'a' && c <= 'z' && "Case" `isSuffixOf` t && all isAlphaNum t
        [] -> False
    isPythonTest t = "test_" `isPrefixOf` t && all (\c -> isAlphaNum c || c == '_') t
    dottedSpec t = case break (== '.') t of
        (name, '.' : binding) | isSpecName name, binding `notElem` ["hs", "py"], not (null binding), all (\c -> isAlphaNum c || c == '\'') binding -> Just (name, binding)
        _ -> Nothing
    matchesFilename = any ((== token) . takeBaseName)
    fileDeclares binding f = do
        contents <- readText f
        let declares line = take 1 (words line) == [binding] && take 1 line /= " "
        pure (any declares (lines contents))
    fileHas needle f = do
        contents <- readText f
        pure (needle `isInfixOf` contents)

{- | A governed page links the owning module as its signature reference; a fenced @haskell@ block that restates
declarations is a second copy that can name a type the tree does not have, and the identifier check skips fenced blocks.
A block opened with @haskell@ or @hs@, including one inside a @>@ blockquote, is refused when it holds a declaration line:
one whose first token is @data@, @newtype@, @type@, @class@ or @instance@, or one shaped @name ::@. A usage block with no
declaration passes, and so does a block of another language.
-}
checkFencedHaskell :: FilePath -> FilePath -> IO [Violation]
checkFencedHaskell root file = do
    ls <- readLines file
    pure
        [ Violation
            (rrel root file)
            ( "line "
                ++ show lineNumber
                ++ " opens a fenced haskell block that restates a declaration; link the owning module as the signature"
                ++ " reference and describe the contract in prose or a table"
            )
        | (lineNumber, body) <- fences (zip [1 :: Int ..] (map unquote' ls))
        , any isDeclaration (map snd body)
        ]
  where
    unquote' line = case trimStart line of
        ('>' : rest) -> trimStart rest
        other -> other
    fences [] = []
    fences ((number, line) : rest)
        | Just language <- fenceLanguage line =
            let (body, remainder) = break (isFence . snd) rest
             in [(number, body) | language `elem` ["haskell", "hs"]] ++ fences (drop 1 remainder)
        | otherwise = fences rest
    isFence = isJust . fenceLanguage
    fenceLanguage line = case line of
        ('`' : '`' : '`' : language) -> Just (takeWhile (\c -> isAlphaNum c || c == '-') (trimStart language))
        _ -> Nothing
    isDeclaration line = case words line of
        (keyword : _) | keyword `elem` ["data", "newtype", "type", "class", "instance"] -> True
        (name : "::" : _) -> all (\c -> isAlphaNum c || c `elem` ("_'" :: String)) name
        _ -> False

{- | One @**Gate evidence**@ row: its date and what it covers.

Five @ ; @-separated positions — date, gate host, backticked command, @pass@, and
@covers <value>@. Only the first and last are read mechanically; the middle three
are what a person needs in order to judge the run, and stay prose.
-}
parseEvidenceRow :: String -> Maybe (String, String)
parseEvidenceRow row = case map trim (splitOnChar ';' row) of
    [date, host, command, "pass", coversField]
        | isIsoDate date
        , not (null host)
        , any (not . null) (backtickedTokens command)
        , Just value <- stripKeyword "covers" coversField
        , value == "in-gate" || isSha256Hex value ->
            Just (date, value)
    _ -> Nothing
  where
    stripKeyword keyword value = case words value of
        (first : rest) | first == keyword, not (null rest) -> Just (unwords rest)
        _ -> Nothing

{- | A real ISO calendar date.

No clock is consulted. A validator that compared against the current time would
fail on a gate host whose clock is skewed, and "is this date in the past" is not
the question — currency is the digest's job.
-}
isIsoDate :: String -> Bool
isIsoDate raw = case splitOnChar '-' raw of
    [y, m, d]
        | length y == 4
        , length m == 2
        , length d == 2
        , all isDigit (y ++ m ++ d) ->
            let year = read y :: Int
                month = read m :: Int
                day = read d :: Int
             in month >= 1 && month <= 12 && day >= 1 && day <= daysIn year month
    _ -> False
  where
    daysIn :: Int -> Int -> Int
    daysIn year month
        | month `elem` [4, 6, 9, 11] = 30
        | month == 2 = if leap year then 29 else 28
        | otherwise = 31
    leap year = (year `mod` 4 == 0 && year `mod` 100 /= 0) || year `mod` 400 == 0

isSha256Hex :: String -> Bool
isSha256Hex value =
    length value == 64 && all (`elem` ("0123456789abcdef" :: String)) value

unpackText :: Text.Text -> String
unpackText = Text.unpack

splitOnChar :: Char -> String -> [String]
splitOnChar separator raw = case break (== separator) raw of
    (chunk, []) -> [chunk]
    (chunk, _ : rest) -> chunk : splitOnChar separator rest

unquote :: String -> String
unquote = reverse . dropWhile (== '`') . reverse . dropWhile (== '`')

{- | Every occurrence of one bold field, each with the continuation lines that
belong to it.

§ G's fields wrap freely, so a block runs to the next blank line, bold field, or
heading. Reading a field one line at a time is the defect this replaces: seven
@**Depends on**@ fields and six @**Gate**@ fields wrap today, and a line-at-a-time
reader silently drops everything after the first, which is how a check can look
green while covering a fraction of what it names.
-}
fieldBlocks :: String -> [String] -> [[String]]
fieldBlocks field = go
  where
    marker = "**" ++ field ++ "**"
    go [] = []
    go (l : rest)
        | marker `isPrefixOf` trim l =
            let (body, remaining) = span continuation rest
             in (l : body) : go remaining
        | otherwise = go rest
    continuation candidate =
        let t = trim candidate
         in not (null t) && not ("**" `isPrefixOf` t) && not ("#" `isPrefixOf` t)

-- | The @**Implementation**@ field and its continuation lines.
implementationBlocks :: [String] -> [[String]]
implementationBlocks = fieldBlocks "Implementation"

{- | One wrapped field read as a single string.

The continuation lines are joined with a space before anything tokenizes them, so
a backticked token split across two lines stays one token. Tokenizing per line
inverts backtick parity on the continuation and yields garbage, which the
host-providers phase's @**Gate**@ does today by splitting a backticked command
across lines.
-}
fieldBlockValue :: String -> [String] -> Maybe String
fieldBlockValue field ls = case fieldBlocks field ls of
    (block : _) -> Just (joinFieldBlock field block)
    [] -> Nothing

-- | Every occurrence of a wrapped field, each joined into one string.
fieldBlockValues :: String -> [String] -> [String]
fieldBlockValues field ls = map (joinFieldBlock field) (fieldBlocks field ls)

joinFieldBlock :: String -> [String] -> String
joinFieldBlock field block = case block of
    (l : rest) ->
        let prefix = "**" ++ field ++ "**:"
            headValue =
                if prefix `isPrefixOf` trim l
                    then trim (drop (length prefix) (trim l))
                    else trim l
         in unwords (filter (not . null) (headValue : map trim rest))
    [] -> ""

{- | Repository-relative paths named between backticks in one field block.

The block is joined before tokenizing so a path split across a line break stays
one token; mapping the tokenizer over the lines would invert backtick parity on
the continuation.
-}
citedPaths :: [String] -> [String]
citedPaths block =
    [ token
    | token <- backtickedTokens (joinFieldBlock "Implementation" block)
    , '/' `elem` token
    , '*' `notElem` token
    ]

-- | Every backtick-delimited token on one line.
backtickedTokens :: String -> [String]
backtickedTokens line = case break (== '`') line of
    (_, '`' : rest) -> case break (== '`') rest of
        (token, '`' : remaining) -> trim token : backtickedTokens remaining
        _ -> []
    _ -> []

trim :: String -> String
trim = trimStart . reverse . trimStart . reverse

trimStart :: String -> String
trimStart = dropWhile (`elem` (" \t" :: String))

concatMapM :: (Monad m) => (a -> m [b]) -> [a] -> m [b]
concatMapM f xs = concat <$> mapM f xs

isUnderDirectory :: FilePath -> FilePath -> Bool
isUnderDirectory parent child =
    let prefix = addTrailingPathSeparator (normalise parent)
        candidate = normalise child
     in prefix `isPrefixOf` candidate

-- ---------------------------------------------------------------------------
-- Reconciliation checks
--
-- @documents/documentation_standards.md § Validation@
-- states each of these as normative prose; the functions below are what make
-- them mechanical. Every one carries a negative fixture in @DocValidatorSpec@,
-- because a check nothing has seen fail is a check nobody has tested.
-- ---------------------------------------------------------------------------

{- | A backticked identifier in governed prose names something that exists.

This is the check with the widest reach in the suite. Every other documentation
check reads a document against another document; this one reads a document
against the tree, which is the only way to catch the failure it exists for — a
canonical contract page describing a vocabulary the compiler has never seen. The
reachability page did exactly that: a client sum, an exposure type, a
reachability witness and two delivery constructors under names no module
exported, with every structural check green above them.

Prose legitimately names things abbreviated or owned elsewhere, so resolution is
deliberately generous — a dotted name resolves through its module or its last
component — and what remains is an explicit reviewed 'identifierAllowlist'
rather than a silent skip, because a skip nobody can enumerate is how the next
dead vocabulary gets in.

The plan documents are read too, except the rationale, which is the declared home
of rejected names; 'identifierPages' says which part of a phase document counts.
-}
checkIdentifierResolution :: FilePath -> IO [Violation]
checkIdentifierResolution = checkIdentifierResolutionWith foundationSourceScope

checkIdentifierResolutionWith :: SourceScope -> FilePath -> IO [Violation]
checkIdentifierResolutionWith scope root = do
    pages <- identifierPages root
    corpus <- identifierCorpus scope root
    concatMapM (\(file, select) -> identifierViolations root corpus select file) pages

{- | Every page whose citations are claims about the tree, each with the selection of its text that makes those
claims: the governed pages and root documents whole, every plan document but the rationale whole, and of a phase
document only what 'recordedPhaseText' keeps.
-}
identifierPages :: FilePath -> IO [(FilePath, String -> String)]
identifierPages root = do
    docs <- listMarkdown (root </> "documents")
    rootDocs <- filterM doesFileExist (map (root </>) governedRootDocuments)
    planDocs <- listMarkdown (root </> "DEVELOPMENT_PLAN")
    pure
        ( [(file, id) | file <- docs ++ rootDocs]
            ++ [ (file, if isPhaseDoc file then recordedPhaseText else id)
               | file <- planDocs
               , takeFileName file /= "rationale.md"
               ]
        )

{- | A phase document without what it says is still to be built: the body of every sprint that is not @Done@ and the
phase's @## Remaining Work@ are dropped, because they name what is about to exist.
-}
recordedPhaseText :: String -> String
recordedPhaseText contents = unlines (go False False ls)
  where
    ls = lines contents
    done = sprintsWithStatus "Done" (documentSections ls)
    -- @fenced@ keeps a heading-shaped line inside a fence from opening or closing anything.
    go _ _ [] = []
    go fenced owed (l : rest)
        | "```" `isPrefixOf` trimStart l = [l | not owed] ++ go (not fenced) owed rest
        | fenced = [l | not owed] ++ go fenced owed rest
        | otherwise =
            let owed' = case headingOf l of
                    Just (level, title)
                        | level == 3
                        , "Sprint " `isPrefixOf` title ->
                            trim (takeWhile (/= ':') title) `notElem` done
                        | level <= 3 -> isRemainingWorkTitle title
                    _ -> owed
             in [l | not owed'] ++ go fenced owed' rest

{- | Every word and every module name the tree declares.

The corpus is words rather than an exported-symbol table on purpose: a symbol
table would need a Haskell parser, and the question here is "does this name
appear in the sources at all", which is the weakest question that still refuses
a name nobody has ever written.
-}
identifierCorpus :: SourceScope -> FilePath -> IO (Set.Set String, Set.Set String)
identifierCorpus scope root = do
    files <- concatMapM (listSourceFiles sourceExtensions) (map (root </>) (scopeCorpus scope))
    packages <- filterM doesFileExist (map (root </>) (scopeCabal scope))
    -- The validator and its spec carry the allowlist and the invented fixture names, so they declare nothing a
    -- governed page may cite: the exemption is by name, as the drift guard's is.
    chunks <- mapM readChunk (filter ((`notElem` corpusExemptions) . takeFileName) (files ++ packages))
    pure (Set.unions (map fst chunks), Set.unions (map snd chunks))
  where
    readChunk file = do
        contents <- readText file
        let (names, modules) = sourceDeclarations (takeExtension file) contents
        -- A file declares its own name, which is how a prose reference to a fixture or a Dhall file resolves, and the
        -- long options its parsers register (read from the raw text, because they are string literals).
        let fileNames = [takeFileName file, takeBaseName file]
            found = concat [fileNames, flagDeclarations contents, names]
        pure (Set.fromList found, Set.fromList modules)

{- | The long options a source file registers: @long "name"@ in an optparse parser, and a @"--name"@ string literal in a
Python parser. Spelt with their leading hyphens, so a flag in prose is looked up exactly as written.
-}
flagDeclarations :: String -> [String]
flagDeclarations contents =
    [ "--" ++ name
    | rest <- tails contents
    , Just after <- [stripPrefixOf "long \"" rest]
    , let name = takeWhile (/= '"') after
    , not (null name)
    ]
        ++ [ "--" ++ name
           | rest <- tails contents
           , Just after <- [stripPrefixOf "\"--" rest]
           , let name = takeWhile (\x -> isAlphaNum x || x == '-') after
           , not (null name)
           ]
  where
    stripPrefixOf prefix text = if prefix `isPrefixOf` text then Just (drop (length prefix) text) else Nothing

-- | The files left out of the declaration corpus by name.
corpusExemptions :: [FilePath]
corpusExemptions = ["DocValidator.hs", "DocValidatorSpec.hs"]

{- | The names a source file declares, and the module names it declares, by extension. Comments and string literals
contribute nothing, so a name that appears only in prose or in a literal does not resolve.
-}
sourceDeclarations :: String -> String -> ([String], [String])
sourceDeclarations extension contents = case extension of
    ".py" -> (pythonDeclarations code, [])
    ".dhall" -> (dhallDeclarations code, [])
    ".cabal" -> (cabalDeclarations code, [])
    _ -> haskellDeclarations code
  where
    code = lines (stripNonCode extension contents)

-- | The source with comments and string literals blanked, newlines preserved so line structure survives.
stripNonCode :: String -> String -> String
stripNonCode extension = go
  where
    pythonStyle = extension == ".py"
    go [] = []
    go ('{' : '-' : rest) | not pythonStyle = blockComment (1 :: Int) rest
    go ('-' : '-' : rest)
        | not pythonStyle, startsLineComment rest = lineComment rest
    go ('#' : rest) | pythonStyle = lineComment rest
    go ('"' : '"' : '"' : rest) | pythonStyle = tripleQuoted rest
    go ('"' : rest) = quoted '"' rest
    go (c : rest) = c : go rest
    startsLineComment rest = case rest of
        (c : _) -> c `elem` (" \t|^\n-" :: String)
        [] -> True
    lineComment rest = let (_, remainder) = break (== '\n') rest in go remainder
    blockComment 0 rest = go rest
    blockComment depth ('-' : '}' : rest) = blockComment (depth - 1) rest
    blockComment depth ('{' : '-' : rest) = blockComment (depth + 1) rest
    blockComment depth ('\n' : rest) = '\n' : blockComment depth rest
    blockComment depth (_ : rest) = blockComment depth rest
    blockComment _ [] = []
    tripleQuoted ('"' : '"' : '"' : rest) = go rest
    tripleQuoted ('\n' : rest) = '\n' : tripleQuoted rest
    tripleQuoted (_ : rest) = tripleQuoted rest
    tripleQuoted [] = []
    quoted quote ('\\' : _ : rest) = quoted quote rest
    quoted quote (c : rest)
        | c == quote = go rest
        | c == '\n' = '\n' : go rest
        | otherwise = quoted quote rest
    quoted _ [] = []

isIdentChar :: Char -> Bool
isIdentChar c = isAlphaNum c || c == '_' || c == '\''

identifiersIn :: String -> [String]
identifiersIn = filter (not . null) . map (filter isIdentChar) . words . map (\c -> if isIdentChar c || c == '.' then c else ' ')

-- | Haskell and PureScript declarations: modules, signatures, type heads, constructors, record fields and definitions.
haskellDeclarations :: [String] -> ([String], [String])
haskellDeclarations ls = (concatMap declared ls ++ continuationConstructors ls ++ bareKeywordHeads ls, [name | l <- ls, Just name <- [moduleName l]])
  where
    moduleName l = case words l of
        ("module" : name : _) -> Just (takeWhile (\c -> isAlphaNum c || c == '.') name)
        _ -> Nothing
    declared l =
        signatureNames l ++ headNames l ++ constructorNames l ++ definitionName l ++ bindingName l
    -- A local or record binding: an indented lowercase word followed by an @=@ that is not part of @==@ or @=>@.
    bindingName l = case words (trim l) of
        (w@(c : _) : rest)
            | c >= 'a' && c <= 'z'
            , all isIdentChar w
            , w `notElem` haskellKeywords
            , any (== "=") (takeWhile (`notElem` ["::", "<-", "->"]) rest) ->
                [w]
        _ -> []
    -- Everything left of a @::@ on a line: a top-level or class-method signature, a GADT constructor, a record field.
    signatureNames l = case breakOn "::" l of
        Just (before, _) -> concatMap (identifiersIn . stripParens) (splitComma before)
        Nothing -> []
    splitComma = map trim . splitOn ','
    stripParens = filter (`notElem` ("()" :: String))
    headNames l = case words l of
        (keyword : rest)
            | keyword `elem` ["data", "newtype", "type", "class", "pattern"]
            , (name : _) <- filter (/= "family") (dropContext keyword rest) ->
                identifiersIn name
        _ -> []
    dropContext "class" rest = case break (== "=>") rest of
        (_, _ : after) -> after
        _ -> rest
    dropContext _ rest = rest
    constructorNames l =
        let t = trim l
            afterEquals = case breakOn "=" t of
                Just (before, after) | any (`isPrefixOf` t) ["data ", "newtype "] -> Just (before, drop 1 after)
                _ -> Nothing
         in case () of
                _
                    | Just (_, after) <- afterEquals -> alternatives after
                    | "|" `isPrefixOf` t || "=" `isPrefixOf` t -> alternatives (drop 1 t)
                    | otherwise -> []
    alternatives text = [c | part <- splitOn '|' text, c <- take 1 (capitalized part)]
    capitalized part = [w | w <- identifiersIn (filter (\ch -> ch `notElem` ("!{}()" :: String)) part), (c : _) <- [w], c >= 'A', c <= 'Z']
    -- A column-zero lowercase word begins a definition even where its signature was omitted.
    definitionName l = case l of
        (c : _)
            | c >= 'a' && c <= 'z'
            , (w : _) <- identifiersIn l
            , w `notElem` haskellKeywords ->
                [w]
        _ -> []
    haskellKeywords = ["module", "import", "data", "newtype", "type", "class", "instance", "deriving", "where", "foreign", "infixl", "infixr", "infix", "default", "pattern", "if", "then", "else", "case", "of", "let", "in", "do"] :: [String]

-- | A declaration keyword alone on its line, with the name on the next (@data@ then a wrapped head).
bareKeywordHeads :: [String] -> [String]
bareKeywordHeads (l : next : rest)
    | trim l `elem` ["data", "newtype", "type", "class"] = take 1 (identifiersIn next) ++ bareKeywordHeads (next : rest)
bareKeywordHeads (_ : rest) = bareKeywordHeads rest
bareKeywordHeads [] = []

{- | Constructors written one per line after a bare @=@ or @|@, with no marker on the line itself: while a @data@ or
@newtype@ declaration is open, a continuation line that begins with a capitalised word names a constructor.
-}
continuationConstructors :: [String] -> [String]
continuationConstructors = go False
  where
    go _ [] = []
    go inside (l : rest)
        | isDeclarationStart l = go True rest
        | inside && startsColumnZero l = go False (l : rest)
        | inside && isContinuation l = take 1 (capitalizedHead l) ++ go True rest
        | otherwise = go inside rest
    isDeclarationStart l = any (`isPrefixOf` l) ["data ", "newtype "]
    startsColumnZero l = case l of
        (c : _) -> c /= ' ' && c /= '\t'
        [] -> False
    isContinuation l = not (null (trim l)) && not (any (`isPrefixOf` trim l) ["deriving", "->", "::", "}", ")"])
    capitalizedHead l = case identifiersIn (filter (`notElem` ("!{}()=|" :: String)) (trim l)) of
        (w@(c : _) : _) | c >= 'A' && c <= 'Z' -> [w]
        _ -> []

breakOn :: String -> String -> Maybe (String, String)
breakOn needle text = go [] text
  where
    go _ [] = Nothing
    go acc rest@(c : more)
        | needle `isPrefixOf` rest = Just (reverse acc, rest)
        | otherwise = go (c : acc) more

pythonDeclarations :: [String] -> [String]
pythonDeclarations ls = concatMap declared ls
  where
    declared l = case words l of
        ("async" : "def" : name : _) -> take 1 (identifiersIn name)
        (keyword : name : _) | keyword `elem` ["def", "class"] -> take 1 (identifiersIn name)
        (name : "=" : _) -> identifiersIn name
        (name : ":" : _) -> identifiersIn name
        (name : _) | not (null name), last name == ':' -> identifiersIn name
        _ -> []

dhallDeclarations :: [String] -> [String]
dhallDeclarations ls = concatMap declared ls
  where
    declared l = letNames l ++ fieldNames l ++ alternativeNames l
    letNames l = case words l of
        ("let" : name : _) -> identifiersIn name
        _ -> []
    fieldNames l = [name | token <- splitOn ',' (map (\c -> if c == '{' then ',' else c) l), Just (before, _) <- [firstOf [":", "="] token], name <- identifiersIn (trim before)]
    alternativeNames l = [w | part <- splitOn '|' (map (\c -> if c == '<' then '|' else c) l), w <- take 1 (identifiersIn (takeWhile (/= ':') part)), (c : _) <- [w], c >= 'A', c <= 'Z']
    firstOf needles token = case [r | n <- needles, Just r <- [breakOn n token]] of
        (r : _) -> Just r
        [] -> Nothing

cabalDeclarations :: [String] -> [String]
cabalDeclarations ls = concatMap declared ls
  where
    declared l = case words l of
        [kind, name] | kind `elem` ["library", "executable", "test-suite", "benchmark", "common"] -> [name]
        ("name:" : name : _) -> [name]
        _ -> []

corpusRoots :: [FilePath]
corpusRoots =
    [ "quality/src"
    , "core/hostbootstrap-core/src"
    , "core/hostbootstrap-core/internal"
    , "core/hostbootstrap-core/app"
    , "core/hostbootstrap-core/test"
    , "core/hostbootstrap-core/provider-live"
    , "core/hostbootstrap-core/dhall"
    , "demo/src"
    , "demo/app"
    , "demo/test"
    , "demo/web/src"
    , "hostbootstrap"
    , "tests"
    ]

-- Foundation adapters for the legacy per-rule core entry points.
foundationSourceScope :: SourceScope
foundationSourceScope =
    SourceScope
        { scopeCorpus = corpusRoots
        , scopeDrift = driftSourceRoots
        , scopeProduction = ["core/hostbootstrap-core/src", "core/hostbootstrap-core/internal"]
        , scopeHaskellTests = validationTestRoots
        , scopePythonTests = ["tests", "hostbootstrap"]
        , scopeCabal = []
        }

sourceExtensions :: [String]
sourceExtensions = [".hs", ".py", ".dhall", ".purs", ".cabal"]

{- | Every reviewed allowlist entry must still excuse something: some governed page must open an inline code span
with it. An entry no page cites is a standing exemption nobody needs, so the list is kept to what the prose uses.
-}
checkIdentifierAllowlistLive :: FilePath -> IO [Violation]
checkIdentifierAllowlistLive root = do
    pages <- identifierPages root
    contents <- mapM (\(file, select) -> select <$> readText file) pages
    let cited = Set.fromList [c | text <- contents, span' <- inlineCodeSpans text, Just c <- [leadingIdentifier span']]
    pure
        [ Violation
            "core/hostbootstrap-core/src/HostBootstrap/DocValidator.hs"
            ("identifierAllowlist entry " ++ entry ++ " is cited by no governed page; delete it")
        | entry <- identifierAllowlist
        , not (Set.member entry cited)
        ]

identifierViolations :: FilePath -> (Set.Set String, Set.Set String) -> (String -> String) -> FilePath -> IO [Violation]
identifierViolations root (names, modules) select file = do
    contents <- select <$> readText file
    let candidates = nub [c | span' <- inlineCodeSpans contents, Just c <- [leadingIdentifier span']]
    pure
        [ Violation
            (rrel root file)
            ( "backticked identifier "
                ++ candidate
                ++ " resolves nowhere in the tree; name what the sources export, or add it to identifierAllowlist with the reason"
            )
        | candidate <- candidates
        , not (resolves candidate)
        ]
  where
    resolves candidate
        | candidate `elem` identifierAllowlist = True
        | '.' `elem` candidate =
            Set.member candidate modules
                || any (isQualifiedSuffixOf candidate) (Set.toList modules)
                || Set.member (lastComponent candidate) names
                || Set.member candidate names
        | otherwise = Set.member candidate names || Set.member candidate modules || any (isModuleLastComponent candidate) (Set.toList modules)
    lastComponent = reverse . takeWhile (/= '.') . reverse
    -- @Handoff.Relay@ names the module @HostBootstrap.Handoff.Relay@: a trailing run of whole components.
    isQualifiedSuffixOf candidate modulePath = ('.' : candidate) `isSuffixOf` modulePath
    -- A bare @Service@ names a module by its last component, the short form the prose uses.
    isModuleLastComponent candidate modulePath = lastComponent modulePath == candidate

{- | The reviewed allowlist: names governed prose may write in backticks that no
source file in this repository declares.

Each group is here for one stated reason. The list is meant to stay short; a new
entry is a decision that this name is genuinely not ours, not a way to quiet the
check.
-}
identifierAllowlist :: [String]
identifierAllowlist =
    -- The validator and its spec are left out of the declaration corpus, so a page that cites the validator's own
    -- surface (the standard names the checks it states) cannot resolve it there.
    [ "allowedTaxonomy"
    , "audienceMapping"
    , "checkAcceptanceTerminal"
    , "checkActivePhaseOwnsRemainingWork"
    , "checkActivePhaseRemainingWork"
    , "checkArchitectureDrift"
    , "checkBroadDoctrine"
    , "checkContractOwnership"
    , "checkDocRequirements"
    , "checkDonePhaseRemainingWork"
    , "checkDoneSprintRemainingWork"
    , "checkEntryDocAgreement"
    , "checkGateEvidence"
    , "checkGateEvidenceLegs"
    , "checkGateHardware"
    , "checkFencedHaskell"
    , "checkIdentifierAllowlistLive"
    , "checkUtf8Encoding"
    , "checkValidationCitations"
    , "checkGovernedMeta"
    , "checkIdentifierResolution"
    , "checkImplementationPaths"
    , "checkLegacyLedger"
    , "checkLinkAnchors"
    , "checkLinks"
    , "checkNaming"
    , "checkNoReversal"
    , "checkPhaseHeader"
    , "checkPhaseHeaderFields"
    , "checkPhaseNumbering"
    , "checkPhaseOrdering"
    , "checkPhaseStatusHarmony"
    , "checkReadmeRefs"
    , "checkRemainingWorkOrdering"
    , "checkRootDoc"
    , "checkRootDocStatus"
    , "checkSprintStructure"
    , "checkSubstrateBudget"
    , "checkTaxonomy"
    , "corpusRoots"
    , "driftCitationExemptions"
    , "driftSourceRoots"
    , "findRepoRoot"
    , "identifierAllowlist"
    , "renderViolation"
    , "validateRepo"
    , "Violation"
    , "DocValidatorSpec"
    , "DocValidatorSpec.hs"
    , "DocValidator.hs"
    , "HostBootstrap.DocValidator"
    , -- Status and prose words the standard writes in backticks to name a vocabulary rather than a declaration.
      "Active"
    , "Planned"
    , "None"
    , "Referenced"
    , "Remaining"
    , "Retired"
    , "Superseded"
    , "Supersedes"
    , "Historical"
    , "Governed"
    , "Current"
    , "Canonical"
    , "Deleted"
    , "Validation"
    , "camelCase"
    , "CapWords"
    , "N"
    , -- Library and standard names the prose cites; the dependencies are not part of this tree.
      "Char"
    , "Float"
    , "Num"
    , "Show"
    , "Eq"
    , "IOError"
    , "IOException"
    , "CreateProcess"
    , "readFile"
    , "throwTo"
    , "isAbsolute"
    , "getExecutablePath"
    , "getProcessExitCode"
    , "unsetEnv"
    , "setLocaleEncoding"
    , "ExitFailure"
    , "Data.Char"
    , "System.FilePath.Posix"
    , "System.Info.os"
    , "OsPath"
    , "Posix"
    , "FromDhall"
    , "ToDhall"
    , "UseHandle"
    , -- Spelt in two parts: a source-shape guard keeps that constructor name out of every production module but the
      -- detached-launch boundary, and this entry is data about a page rather than a use of it.
      "No" ++ "Stream"
    , "Inherit"
    , "CreatePipe"
    , -- Operating-system, shell, container, HTTP and Kubernetes names that belong to other systems.
      "PATH"
    , "USER"
    , "LOGNAME"
    , "USERPROFILE"
    , "SystemRoot"
    , "System32"
    , "ProgramFiles"
    , "Win32"
    , "LockFileEx"
    , "CreateHardLinkW"
    , "fileID"
    , "deviceID"
    , "getFileInformationByHandle"
    , "flushFileBuffers"
    , "moveFileEx"
    , "hLock"
    , "hTryLock"
    , "Flock"
    , "Lockf"
    , "LongPathsEnabled"
    , "SIGKILL"
    , "SIGTERM"
    , "GET"
    , "PUT"
    , "POST"
    , "PATCH"
    , "HEAD"
    , "OPTIONS"
    , "Get"
    , "FROM"
    , "RUN"
    , "COPY"
    , "ARG"
    , "ENTRYPOINT"
    , "DOCKER"
    , "NOPASSWD"
    , "Microsoft.WSL"
    , "Ubuntu"
    , "Python3"
    , "Cargo.lock"
    , "C"
    , "CC"
    , "LLVM.LLVM"
    , "Nvidia.CUDA"
    , "X.Y.Z"
    , "GiB"
    , "CPUs"
    , "Invoke"
    , "Start"
    , "Recreate"
    , "STOPPED"
    , "RUNNING"
    , "Deployment"
    , "ClusterIP"
    , "NodePort"
    , "RuntimeClass"
    , "runtimeClassName"
    , "imagePullPolicy"
    , "extraPortMappings"
    , "hostPort"
    , "iU"
    , "Location"
    , -- The harness report card's outcome labels, which are rendered text rather than constructors.
      "BROKEN"
    , "CONFLICT"
    , "FAIL"
    , "LEAKED"
    , "PASS"
    , "REFUSED"
    , "SKIPPED"
    , -- Governed root documents and the downstream vocabulary layers, named by file where no corpus file carries the name.
      "AGENTS.md"
    , "CLAUDE.md"
    , "README.md"
    , "App.dhall"
    , "Daemon.dhall"
    , -- Prose labels: reconcile-result and tool-output words, section words, and the like, written in backticks.
      "Filename"
    , "Executable"
    , "Found"
    , "Foreign"
    , "Consumed"
    , "Local"
    , "No"
    , -- Names cited as removed: a module and a set of forbidden names the suites assert are absent.
      "HostTarget"
    , "ClusterExec"
    , -- Parameters, variables and fields a page names as a concept, which are bound in a signature rather than declared.
      "candidateSpecDigest"
    , "permittedEffects"
    , "progName"
    , "rejectsWith"
    , "serviceConfig"
    , -- Names that belong to other systems or are declared as string literals: a Windows configuration key, a Metal API
      -- call, and the Dhall registry artifact names `artifactOf` registers by string.
      "vmIdleTimeout"
    , "makeLibrary"
    , "kindNode"
    , "podResources"
    , -- Command-line options and snake_case names that belong to other tools or systems: cabal and docker flags, kernel
      -- modules, macOS and POSIX calls, coverage and Claude Code settings, and the architecture triple.
      "--atomic"
    , "--enable-executable-dynamic"
    , "--enable-executable-static"
    , "--enable-split-sections"
    , "--gpus"
    , "fail_under"
    , "kvm_amd"
    , "kvm_intel"
    , "node_modules"
    , "renamex_np"
    , "run_in_background"
    , "sun_path"
    , "system_profiler"
    , "use_process_jobs"
    , "x86_64"
    , -- Names from the agent harness and the Windows drive-letter convention that the root instructions cite.
      "bypassPermissions"
    , "dangerousRemoval"
    , "D"
    , -- A documentation page named by its stem, and the word the standard uses for the naming rule itself.
      "binary_context_config"
    , "snake_case"
    , -- Taxonomy labels the pages that use them declare are not dispatch values.
      "HostDaemon"
    , "OneShot"
    , "HostNative"
    , "serveWeb"
    , "appSteps"
    , "searchOne"
    , "A1"
    , -- Names another system owns: Docker, Kubernetes, GHC, base, the shells.
      "LABEL"
    , "SHELL"
    , "RollingUpdate"
    , "credsStore"
    , "credHelpers"
    , "INLINABLE"
    , "SPECIALISE"
    , "IsString"
    , "CXX"
    , "PYTHONPYCACHEPREFIX"
    , "GetLastError"
    , "REF"
    , "SHA256SUMS"
    , "LICENSE"
    , "jitML"
    , -- Names the agent harness owns; they are configuration of the tool that
      -- reads this repository rather than of the repository.
      "Bash"
    , "PreToolUse"
    , "ScheduleWakeup"
    , "OutputDir"
    , "ParentProcessId"
    , -- Cited precisely because it must not exist. A check that refused this
      -- would forbid stating an absence, which is the stronger claim.
      "HostBootstrap.Readiness.Internal"
    , -- The validator and its spec are left out of the declaration corpus, so the plan sprints that cite their
      -- current bindings and the validator's own local findings resolve here.
      "allowlistLiveCase"
    , "anchorCase"
    , "architectureCase"
    , "citationPolicyCase"
    , "contractScopeCase"
    , "digestCase"
    , "DocValidator"
    , "exactCaseCase"
    , "existsExactCase"
    , "fencedHaskellCase"
    , "gateLegCase"
    , "headerBlockCase"
    , "headingOf"
    , "identifierCase"
    , "identifierCorpus"
    , "identifierViolations"
    , "inlineCodeSpans"
    , "missingRow"
    , "negativeCase"
    , "noneActive"
    , "phaseDocumentWith"
    , "phaseHeaderBlock"
    , "phaseHeaderFieldValue"
    , "phaseStatusPairs"
    , "readLines"
    , "readText"
    , "realRepoCase"
    , "referencedPhaseNumbers"
    , "remainingWorkOrderingCase"
    , "rootDocStatusViolations"
    , "rootStatusCase"
    , "sprintCitations"
    , "sprintStructureCase"
    , "strictReaderCase"
    , "stripFencedCode"
    , "substrateTokenCase"
    , "substrateVocabulary"
    , "validationCitationCase"
    , "wrongCovers"
    , -- Type variables, local binders, where-bound functions and Cabal mixin aliases, which the tree has today
      -- and the corpus reader does not collect as declarations.
      "admitRoot"
    , "baseCodec"
    , "baseManifest"
    , "builderPath"
    , "cfgPath"
    , "childConfigId"
    , "directLift"
    , "finishCommitted"
    , "fixedPersistFailure"
    , "foreignPlanId"
    , "newPlanDigest"
    , "newPlanId"
    , "observationsRef"
    , "originId"
    , "pinnedBase"
    , "preparedPhase"
    , "preparedTransition"
    , "requireCondition"
    , "requireLegalChild"
    , "roleKind"
    , "rolePlanDigest"
    , "secretDigest"
    , "sendReport"
    , "sharedGuestClient"
    , "wallEpoch"
    , "wallSpecId"
    , "TestReversePolicy"
    , "TestTeardownExecutor"
    , "TestTeardownInternal"
    , -- Haskell libraries and language extensions this repository depends on, cited by the plan.
      "Bounded"
    , "Crypto.Hash"
    , "CryptoFailed"
    , "Data.Bits"
    , "Data.ByteString.readFile"
    , "Data.Coerce"
    , "Data.Coerce.coerce"
    , "Data.Text.Encoding.decodeUtf8'"
    , "decodeUtf8'"
    , "defaultMain"
    , "doesFileExist"
    , "EmptyCase"
    , "Enum"
    , "ErrorCall"
    , "ExtractErrors"
    , "findExecutable"
    , "forkIO"
    , "fromMaybe"
    , "getArgs"
    , "getEnv"
    , "getNumCapabilities"
    , "GHC"
    , "GHC.IO.Handle"
    , "Handle"
    , "hGetContents"
    , "HUnitFailure"
    , "ioeGetErrorString"
    , "isAlreadyInUseError"
    , "isControl"
    , "isRegularFile"
    , "isSuffixOf"
    , "localOption"
    , "lookupEnv"
    , "MalformedResponse"
    , "Monad"
    , "MonadIO"
    , "NonEmpty.toList"
    , "onException"
    , "openBinaryTempFile"
    , "OverloadedStrings"
    , "PackageImports"
    , "progDesc"
    , "removeLink"
    , "renameFile"
    , "rtsSupportsBoundThreads"
    , "setEnv"
    , "SomeAsyncException"
    , "SomeException"
    , "StdStream"
    , "System.Directory"
    , "System.Posix.Files"
    , "System.Process.Typed"
    , "System.Timeout"
    , "takeExtension"
    , "testCase"
    , "testGroup"
    , "testProperty"
    , "TestTree"
    , "Text.Encoding.encodeUtf8"
    , "TextEncoding.decodeUtf8'"
    , "Text.filter"
    , "ThreadKilled"
    , "tryAny"
    , "TypeError"
    , "withSystemTempDirectory"
    , "createLink"
    , "createNamedPipe"
    , "fileSynchronise"
    , "close_fds"
    , "create_group"
    , "new_session"
    , "detach_console"
    , "delegate_ctlc"
    , -- Python names from the standard library and Click.
      "add_argument"
    , "assert_never"
    , "CliRunner"
    , "FileNotFoundError"
    , "KeyError"
    , "Mapping"
    , "RuntimeError"
    , "short_help"
    , "UnicodeEncodeError"
    , -- Operating-system, PowerShell, container, Kubernetes and toolchain names that belong to other systems.
      "AppExecutionAlias"
    , "CreateDirectoryW"
    , "C.UTF"
    , "EACCES"
    , "EAGAIN"
    , "EBUSY"
    , "ECONNABORTED"
    , "EINTR"
    , "EISDIR"
    , "EMFILE"
    , "EMLINK"
    , "ENFILE"
    , "ENOENT"
    , "ENOTDIR"
    , "ENOTSUP"
    , "EPERM"
    , "EXDEV"
    , "EscapeSingleQuotedStringContent"
    , "ExecutablePath"
    , "EXPOSE"
    , "extraMounts"
    , "fieldRef"
    , "FlushFileBuffers"
    , "FORWARD"
    , "containerPath"
    , "hostPath"
    , "nodePort"
    , "GetDiskFreeSpaceExW"
    , "GetFileInformationByHandleEx"
    , "GetLogicalProcessorInformationEx"
    , "GetSystemInfo"
    , "ghc_worker"
    , "GlobalMemoryStatusEx"
    , "HOME"
    , "ImagePullBackOff"
    , "IsProcessorFeaturePresent"
    , "libHSghc"
    , "MemAvailable"
    , "MoveFileEx"
    , "nFileIndex"
    , "Ports"
    , "PPid"
    , "RepoDigests"
    , "secure_path"
    , "ShutdownSend"
    , "SIGPIPE"
    , "STATE"
    , "StatefulSet"
    , "TEMP"
    , "VC"
    , "vmmemWSL"
    , "Xwayland"
    , "--builddir"
    , "--hide-successes"
    , "--init"
    , "--list-tests"
    , "--pattern"
    , "--test-option"
    , "--test-options"
    , "--user"
    , -- Gate hosts named in the plan's evidence rows.
      "DESKTOP"
    , "MacBookPro"
    , -- Literal values a plan record quotes: byte sequences, fixture keys and names, and placeholders.
      "a_b"
    , "aB"
    , "Alpha"
    , "CASE"
    , "CON"
    , "E0"
    , "E2"
    , "ED"
    , "F0"
    , "F4"
    , "M"
    , "Name"
    , "NaN"
    , "NN"
    , "R"
    , "Renamed.hs"
    , "Agents"
    , "Assistants"
    , -- First words of compiler, tool and command output a plan record quotes verbatim.
      "Available"
    , "Couldn't"
    , "Hello"
    , "Illegal"
    , "Invalid"
    , "Module"
    , "Not"
    , "Permission"
    , "Release"
    , "The"
    , "Type"
    , "Up"
    , -- Document, status and field words the plan writes in backticks to name a vocabulary.
      "Acknowledged"
    , "Authoritative"
    , "Blocked"
    , "Closes"
    , "Closing"
    , "Consumer"
    , "Corrected"
    , "Depends"
    , "Docs"
    , "Documentation"
    , "Evidence"
    , "FAILED"
    , "HostBootstrap"
    , "Non"
    , "Objective"
    , "Open"
    , "Sprint"
    , "Why"
    ]

{- | The inline code spans of a Markdown document, with fenced blocks removed.

Fences are stripped first, and a fence opened inside a blockquote counts, because the governed pages use
@> ```haskell@. A span is read as CommonMark reads it: it closes on a backtick run as long as the one that opened
it, and it never crosses a blank line, so a double-backtick span or one stray backtick cannot invert the reading
of the rest of a document.
-}
inlineCodeSpans :: String -> [String]
inlineCodeSpans contents = concatMap (spans . unwords) (paragraphs (unfenced False (lines contents)))
  where
    unfenced _ [] = []
    unfenced inside (l : rest)
        | "```" `isPrefixOf` trimStart (dropQuote l) = unfenced (not inside) rest
        | inside = unfenced inside rest
        | otherwise = l : unfenced inside rest
    dropQuote l = case trimStart l of
        ('>' : more) -> more
        other -> other
    paragraphs ls = case dropWhile (null . trim) ls of
        [] -> []
        body -> let (paragraph, rest) = break (null . trim) body in paragraph : paragraphs rest
    spans text = case span (== '`') (dropWhile (/= '`') text) of
        ([], _) -> []
        (opening, rest) -> case closing (length opening) rest of
            Just (body, after) -> trim body : spans after
            Nothing -> spans rest
    closing width text = case break (== '`') text of
        (_, []) -> Nothing
        (before, ticks) ->
            let (run, after) = span (== '`') ticks
             in if length run == width
                    then Just (before, after)
                    else do
                        (body, remainder) <- closing width after
                        pure (before ++ run ++ body, remainder)

{- | The identifier a code span starts with, when it is shaped like one.

A span may be a whole applied type (@RolePlan scope specDigest planId@) or one
name; either way the first token is the name the prose is claiming exists. Three
shapes count: @CapWords@, @camelCase@, and a dotted qualification of either.
-}
leadingIdentifier :: String -> Maybe String
leadingIdentifier span'
    | Just flag <- longFlag (trimStart span') = Just flag
    | otherwise =
        let token = takeWhile (\c -> isAlphaNum c || c `elem` ("_.'" :: String)) (trimStart span')
         in if identifierShaped token || snakeCase token then Just token else Nothing
  where
    -- A long option such as @--project-root@: two hyphens, then lowercase words, digits and single hyphens.
    longFlag text = case text of
        ('-' : '-' : rest@(c : _))
            | c >= 'a' && c <= 'z'
            , let name = takeWhile (\x -> (x >= 'a' && x <= 'z') || isDigit x || x == '-') rest
            , not (null name)
            , last name /= '-' ->
                Just ("--" ++ name)
        _ -> Nothing
    -- A Python-style name: lowercase words and digits joined by underscores, at least one underscore.
    snakeCase token =
        and ['_' `elem` token, '.' `notElem` token, all snakeCharacter token, nonemptyWords, take 1 token /= "_"]
      where
        nonemptyWords = all (not . null) (splitOn '_' token)
    snakeCharacter x = (x >= 'a' && x <= 'z') || isDigit x || x == '_'
    identifierShaped token = case token of
        [] -> False
        (c : rest)
            | '.' `elem` token -> dotted token
            | isUpper' c -> all bodyChar rest
            | otherwise -> camel token
    camel token = case span isLower' token of
        (lower@(_ : _), upper@(c : _)) -> not (null lower) && isUpper' c && all bodyChar upper
        _ -> False
    dotted token = case splitDots token of
        parts@(first : _ : _) -> all component parts && startsUpper first
        _ -> False
    component part = case part of
        [] -> False
        (c : rest) -> (isUpper' c || isLower' c) && all bodyChar rest
    startsUpper part = case part of
        (c : _) -> isUpper' c
        [] -> False
    splitDots s = case break (== '.') s of
        (part, '.' : rest) -> part : splitDots rest
        (part, _) -> [part]
    bodyChar x = isAlphaNum x || x == '\''
    isUpper' c = c >= 'A' && c <= 'Z'
    isLower' c = c >= 'a' && c <= 'z'

-- | Recursively list source files under a directory, filtered by extension.
listSourceFiles :: [String] -> FilePath -> IO [FilePath]
listSourceFiles extensions directory = do
    exists <- doesDirectoryExist directory
    if not exists
        then pure []
        else do
            entries <- sort <$> listDirectory directory
            concatMapM
                ( \entry -> do
                    let path = directory </> entry
                    isDirectory <- doesDirectoryExist path
                    if isDirectory
                        then listSourceFiles extensions path
                        else pure [path | takeExtension path `elem` extensions]
                )
                entries

{- | A root document may summarize status and must not restate it.

Nothing compared root-document prose against the plan's table, which is how the
front page came to describe closed contracts as planned repairs while every
phase header and the table agreed they were done. A root document is read the
only way a reader reads it — a line that links a phase and names a status from
the closed vocabulary in the same breath is making a claim, and that claim is
compared against the row.
-}
checkRootDocStatus :: FilePath -> IO [Violation]
checkRootDocStatus root = do
    let readme = root </> "DEVELOPMENT_PLAN" </> "README.md"
    exists <- doesFileExist readme
    if not exists
        then pure []
        else do
            readmeLines <- readLines readme
            let (rows, _) = parsePhaseStatusTable root readme readmeLines
            concatMapM (rootDocStatusViolations root rows) (map (root </>) governedRootDocuments)

governedRootDocuments :: [FilePath]
governedRootDocuments = ["README.md", "AGENTS.md", "CLAUDE.md"]

rootDocStatusViolations :: FilePath -> [PhaseStatusRow] -> FilePath -> IO [Violation]
rootDocStatusViolations root rows file = do
    exists <- doesFileExist file
    if not exists
        then pure []
        else do
            ls <- readLines file
            pure
                [ Violation
                    (rrel root file)
                    (message lineNumber number claimed (statusRowStatus row))
                | (lineNumber, line) <- zip [1 :: Int ..] ls
                , (number, claimed) <- nub (phaseStatusPairs line)
                , row <- take 1 (filter ((== number) . statusRowNumber) rows)
                , claimed /= statusRowStatus row
                ]
  where
    message lineNumber number claimed recorded =
        concat
            [ "line "
            , show lineNumber
            , " calls phase "
            , show number
            , " '"
            , claimed
            , "' but DEVELOPMENT_PLAN/README.md's table says '"
            , recorded
            , "'; a root document summarizes status and does not restate it"
            ]

{- | Each status word on a line paired with the nearest phase reference before it. A line naming two phases and two
statuses is read as two claims rather than four, and a status word that precedes every reference claims nothing.
-}
phaseStatusPairs :: String -> [(Int, String)]
phaseStatusPairs = go Nothing True
  where
    go _ _ [] = []
    go current boundary s@(c : rest)
        | Just number <- referenceAt s = go (Just number) False rest
        | boundary
        , Just word <- statusWordAt s =
            [(number, word) | Just number <- [current]] ++ go current False (drop (length word) s)
        | otherwise = go current (not (isAlphaNum c || c == '-')) rest
    referenceAt s
        | ("phase-" `isPrefixOf` s || "Phase " `isPrefixOf` s)
        , (number : _) <- referencedPhaseNumbers s
        , referencedPhaseNumbers s /= referencedPhaseNumbers (drop 1 s) =
            Just number
        | otherwise = Nothing
    statusWordAt s = find (completeWord s) ["Done", "Active", "Planned"]
    completeWord s word = word `isPrefixOf` s && not (startsWithAlphaNum suffix)
      where
        suffix = drop (length word) s
    startsWithAlphaNum (x : _) = isAlphaNum x
    startsWithAlphaNum [] = False

{- | @AGENTS.md@ and @CLAUDE.md@ are one document with two audiences.

They were kept in step by hand, and the pair is long enough that a one-sided
edit would not be obvious. The mapping between the two audiences is declared
here rather than inferred, because an inferred mapping would quietly accept the
drift it exists to catch: any difference the rules below do not explain is a
violation.
-}
checkEntryDocAgreement :: FilePath -> IO [Violation]
checkEntryDocAgreement root = do
    let agents = root </> "AGENTS.md"
        claude = root </> "CLAUDE.md"
    haveAgents <- doesFileExist agents
    haveClaude <- doesFileExist claude
    if not (haveAgents && haveClaude)
        then pure []
        else do
            agentLines <- readLines agents
            claudeLines <- readLines claude
            let projected = map applyAudienceMapping agentLines
                rel = rrel root claude
                agentLength = length agentLines
                claudeLength = length claudeLines
                mismatches =
                    [ (n, expected, actual)
                    | (n, expected, actual) <- zip3 [1 :: Int ..] projected claudeLines
                    , expected /= actual
                    ]
                lengthViolation =
                    [ Violation
                        rel
                        ( concat
                            [ "AGENTS.md has "
                            , show agentLength
                            , " lines and CLAUDE.md has "
                            , show claudeLength
                            , "; the two entry documents differ only in the words naming their audience"
                            ]
                        )
                    | agentLength /= claudeLength
                    ]
            pure
                ( lengthViolation
                    ++ [ Violation
                            rel
                            (entryMismatchMessage n expected actual)
                       | (n, expected, actual) <- take 5 mismatches
                       ]
                )
  where
    entryMismatchMessage n expected actual =
        concat
            [ "line "
            , show n
            , " does not follow from AGENTS.md under the declared audience mapping; expected "
            , show expected
            , " but found "
            , show actual
            ]

{- | The declared audience mapping, applied to @AGENTS.md@ to produce
@CLAUDE.md@. Longest rule first; a replacement is never rescanned.
-}
audienceMapping :: [(String, String)]
audienceMapping =
    [ ("Instructions for coding agents working in this repository.", "Instructions for Claude and other LLM-based coding assistants working in this repository.")
    , ("Agent Instructions", "Claude Instructions")
    , ("coding agents", "Claude-style agents")
    , ("AGENTS.md", "CLAUDE.md")
    , ("Agents", "Assistants")
    , ("agents", "assistants")
    , ("Agent", "Assistant")
    , ("agent", "assistant")
    ]

applyAudienceMapping :: String -> String
applyAudienceMapping = go
  where
    go [] = []
    go input@(c : rest) = case [(from, to) | (from, to) <- audienceMapping, from `isPrefixOf` input] of
        ((from, to) : _) -> to ++ go (drop (length from) input)
        [] -> c : go rest

-- | Validate fragments pointing at Markdown headings, including same-page links.
checkLinkAnchors :: FilePath -> FilePath -> IO [Violation]
checkLinkAnchors root file = do
    parsed <- readMarkdown root file
    checkParsedAnchors root (Map.singleton file parsed) file parsed

checkParsedAnchors :: FilePath -> Map.Map FilePath (Either Violation Markdown) -> FilePath -> Either Violation Markdown -> IO [Violation]
checkParsedAnchors _ _ _ (Left _) = pure []
checkParsedAnchors root parsed file (Right markdown) =
    concatMapM check [(target, local) | (target, local) <- localLinks markdown, not (null (destinationFragment local))]
  where
    check (target, LocalDestination path anchor) = do
        let resolved = resolveLinkPath file path
        present <- existsExactCase root resolved doesFileExist
        if present && takeExtension resolved == ".md"
            then do
                destination <- maybe (readMarkdown root resolved) pure (Map.lookup (collapsePath resolved) parsed)
                pure $ case destination of
                    Left violation -> [violation]
                    Right summary ->
                        [ Violation (rrel root file) (concat ["link to ", target, " names no heading in ", rrel root resolved])
                        | Set.notMember anchor (headingIds summary)
                        ]
            else pure []

{- | Whether a path exists with the case it was written in, on every host. The filesystem's own rule decides whether
@Target.md@ finds @target.md@, so a tree could validate on one host and fail on another; this checks each segment under
the repository root against the directory's actual entries instead. A path that leaves the root cannot be checked that
way and is judged by the existence test alone.
-}
existsExactCase :: FilePath -> FilePath -> (FilePath -> IO Bool) -> IO Bool
existsExactCase root path exists = do
    present <- exists path
    if not present
        then pure False
        else
            let relative = makeRelative root path
             in if isAbsolute relative
                    then pure True
                    else walk root (splitDirectories (collapsePath relative))
  where
    walk _ [] = pure True
    walk _ (".." : _) = pure True
    walk dir (segment : rest) = do
        entries <- listDirectory dir
        if segment `elem` entries then walk (dir </> segment) rest else pure False

collapsePath :: FilePath -> FilePath
collapsePath = joinPath . reverse . foldl step [] . splitDirectories . normalise
  where
    step acc "." = acc
    step (top : acc) ".." | top /= ".." = acc
    step acc segment = segment : acc

{- | A phase header carries the fields § G declares and no others.

Six phases carried an undeclared field in three different spellings, two of
which restated the status field beside it — a convention one phase invented and
the others did not share. An undeclared field is not harmless: a reader cannot
tell it from a governed one, and nothing reads it.
-}
checkPhaseHeaderFields :: FilePath -> FilePath -> IO [Violation]
checkPhaseHeaderFields root file = do
    ls <- readLines file
    let header = phaseHeaderBlock ls
    pure
        [ Violation
            (rrel root file)
            ( "phase header carries '**"
                ++ field
                ++ "**:', which development_plan_standards.md § G does not declare"
            )
        | field <- nub (concatMap headerFieldName header)
        , field `notElem` declaredPhaseHeaderFields
        ]

headerFieldName :: String -> [String]
headerFieldName line = case trim line of
    ('*' : '*' : rest) -> case break (== '*') rest of
        (name@(_ : _), '*' : '*' : ':' : _) -> [name]
        _ -> []
    _ -> []

declaredPhaseHeaderFields :: [String]
declaredPhaseHeaderFields =
    [ "Status"
    , "Depends on"
    , "Substrates"
    , "Gate"
    , "Gate kind"
    , "Gate evidence"
    , "Evidence covers"
    ]

{- | Every leg a gate names appears in that phase's evidence row.

§ G says an evidence row records every leg its gate names, and the row parser
checked only that the command contained a backtick — so a phase could name a
composed gate and record one half of it, which the worked demo did: four live
verbs in the gate, one of them in the row. A leg is a backticked command; the
comparison is on its non-flag tokens as a subsequence, so a row may add
@--ghc-options=-Werror@ or run the same command through the repository's Poetry
environment without being called a different leg.
-}
checkGateEvidenceLegs :: FilePath -> FilePath -> IO [Violation]
checkGateEvidenceLegs root file = do
    ls <- readLines file
    let header = phaseHeaderBlock ls
        gate = fieldBlockValue "Gate" header
        gateLegs = maybe [] (legsOf . backtickedTokens) gate
        focusLegs = maybe [] focusSpecs gate
        rows = fieldBlockValues "Gate evidence" header
        rowSpans = concatMap backtickedTokens rows
        rowLegs = concatMap (legsOf . backtickedTokens) rows
        recorded leg = any (\row -> isSubsequenceOfTokens (legTokens leg) (legTokens row) && directoryAgrees leg row) rowLegs
        directoryAgrees gateLeg rowLeg = case legDirectory gateLeg of
            Nothing -> True
            Just directory ->
                legDirectory rowLeg == Just directory
                    || (isNothing (legDirectory rowLeg) && singleDirectory (legTokens gateLeg))
        -- A gate that names the same tokens under two directories needs a directed row leg for each.
        singleDirectory tokens = length (nub [legDirectory leg | leg <- gateLegs, legTokens leg == tokens]) == 1
        describe leg = unwords (legTokens leg) ++ maybe "" (\directory -> "` from `" ++ directory ++ "/") (legDirectory leg)
    pure $
        [ Violation
            (rrel root file)
            (concat ["the gate names the leg `", describe leg, "` and no '**Gate evidence**' row records it; § G requires every leg the gate names"])
        | not (null rows)
        , leg <- nubLegs gateLegs
        , not (recorded leg)
        ]
            ++ [ Violation
                    (rrel root file)
                    ( "the gate names the focused run `"
                        ++ spec
                        ++ "` and no '**Gate evidence**' row records it; § G requires every leg the gate names"
                    )
               | not (null rows)
               , spec <- nub focusLegs
               , not (any (spec `isInfixOf`) rowSpans)
               ]

-- | One gate or evidence leg: the directory it runs in, when the text says, and its identifying tokens.
data GateLeg = GateLeg {legDirectory :: Maybe FilePath, legTokens :: [String]}
    deriving (Eq)

nubLegs :: [GateLeg] -> [GateLeg]
nubLegs = nub

{- | The legs a field's backticked spans declare, read in order. A span that is only a path ending in @/@ assigns its
directory to every command span since the previous directory span, and a @cd <dir> &&@ prefix inside a span is that
span's own directory.
-}
legsOf :: [String] -> [GateLeg]
legsOf = go [] []
  where
    go done pending [] = done ++ pending
    go done pending (span' : rest)
        | Just directory <- directorySpan span' = go (done ++ map (assign directory) pending) [] rest
        | otherwise = go done (pending ++ spanLegs span') rest
    assign directory leg = case legDirectory leg of
        Nothing -> leg{legDirectory = Just directory}
        Just _ -> leg
    directorySpan span' = case words span' of
        [token] | "/" `isSuffixOf` token, '&' `notElem` token -> Just (init token)
        _ -> Nothing

-- | The legs of one span: its @&&@-separated parts, each with the directory a leading @cd@ part set.
spanLegs :: String -> [GateLeg]
spanLegs span' = walk Nothing (splitCommands span')
  where
    walk _ [] = []
    walk directory (part : rest) = case words part of
        ["cd", target] -> walk (Just (stripSlash target)) rest
        _ ->
            let tokens = commandTokens part
             in [GateLeg directory tokens | isCommandLeg tokens] ++ walk directory rest
    stripSlash target = if "/" `isSuffixOf` target then init target else target

{- | The focused spec runs a gate names: a span that is a single @CapWords@ token ending in @Spec@. A spec the gate
writes as running inside a following command ("@DocValidatorSpec@ inside @cabal test all@") is covered by that command's
leg and is not a leg of its own.
-}
focusSpecs :: String -> [String]
focusSpecs gate =
    [ token
    | (token, tailText) <- spansWithTail gate
    , isSpecToken token
    , not ("inside" `isInfixOf` tailText)
    ]
  where
    isSpecToken token = case token of
        (c : _) -> c >= 'A' && c <= 'Z' && "Spec" `isSuffixOf` token && all isAlphaNum token
        [] -> False

-- | Each backticked span with the text that follows it up to the next span.
spansWithTail :: String -> [(String, String)]
spansWithTail line = case break (== '`') line of
    (_, '`' : rest) -> case break (== '`') rest of
        (token, '`' : remaining) -> (trim token, takeWhile (/= '`') remaining) : spansWithTail remaining
        _ -> []
    _ -> []

splitCommands :: String -> [String]
splitCommands s = go s ""
  where
    go [] acc = [reverse acc]
    go ('&' : '&' : rest) acc = reverse acc : go rest ""
    go (c : rest) acc = go rest (c : acc)

{- | The tokens of a command that identify it: flags, anything carrying an @=@
or a quote, and the bare @--@ separator are dropped, because they vary between
the gate's spelling and the run's without naming a different leg.
-}
commandTokens :: String -> [String]
commandTokens part =
    [ token
    | token <- words part
    , not ("-" `isPrefixOf` token)
    , '=' `notElem` token || isEnvironmentAssignment token
    , '\'' `notElem` token
    , '"' `notElem` token
    ]

isEnvironmentAssignment :: String -> Bool
isEnvironmentAssignment token = case break (== '=') token of
    (name@(_ : _), '=' : _) -> all (\c -> (c >= 'A' && c <= 'Z') || isDigit c || c == '_') name
    _ -> False

{- | A leg is a command: at least two tokens whose first, after environment assignments, is an executable name. A
project binary's leg is compared the same way a @cabal@ leg is. A path, a directory and a number are not executable
names, and @cd@ names where a leg runs rather than the leg.
-}
isCommandLeg :: [String] -> Bool
isCommandLeg tokens = case dropWhile isEnvironmentAssignment tokens of
    (command : _ : _) -> executableShaped command
    _ -> False
  where
    executableShaped command =
        and [not (null command), command /= "cd", not ("-" `isPrefixOf` command), validCharacters, not (all isDigit command)]
      where
        validCharacters = all (`notElem` command) ("/=\"'" :: String)

isSubsequenceOfTokens :: [String] -> [String] -> Bool
isSubsequenceOfTokens [] _ = True
isSubsequenceOfTokens _ [] = False
isSubsequenceOfTokens (x : xs) (y : ys)
    | matches x y = isSubsequenceOfTokens xs ys
    | otherwise = isSubsequenceOfTokens (x : xs) ys
  where
    matches declared observed
        | placeholder declared = not (placeholder observed)
        | otherwise = declared == observed
    placeholder ('<' : rest) = case reverse rest of
        '>' : (_ : _) -> True
        _ -> False
    placeholder _ = False

{- | The trees the architecture drift guard reads.

It read the source tree and not the test tree, which is a rule about where the
check looks rather than a rule about how source may cite a phase — and a numeric
citation duly sat in a spec file. The suites are read too.
-}
driftSourceRoots :: [FilePath]
driftSourceRoots =
    [ "core/hostbootstrap-core/src"
    , "core/hostbootstrap-core/internal"
    , "core/hostbootstrap-core/app"
    , "core/hostbootstrap-core/test"
    , "core/hostbootstrap-core/provider-live"
    , "demo/src"
    , "demo/app"
    , "demo/test"
    , "hostbootstrap"
    , "tests"
    ]

{- | The one file exempt from the numeric-citation rule: the validator's own
fixture authors synthetic phase documents, whose whole purpose is to contain
plan text. The exemption is by name and reviewed, not a directory nobody reads.
-}
driftCitationExemptions :: [FilePath]
driftCitationExemptions = ["DocValidatorSpec.hs"]

{- | The documentation comments of a source file, each with its own line number: Haskell @--@ comments and nested
@{\- -\}@ blocks, and Python @#@ comments and triple-quoted docstrings. String and character literals are skipped, so a
comment marker inside a quoted string does not open a comment, and code outside a comment contributes nothing. A block
comment contributes one entry per line, so a refusal names the line the citation is on.
-}
sourceCommentLines :: String -> String -> [(Int, String)]
sourceCommentLines extension = go 1
  where
    python = extension == ".py"
    go :: Int -> String -> [(Int, String)]
    go _ [] = []
    go n ('\n' : rest) = go (n + 1) rest
    go n ('{' : '-' : rest) | not python = block n 1 "" rest
    go n ('-' : '-' : rest)
        | not python, startsComment rest = let (text, remainder) = break (== '\n') rest in (n, text) : go n remainder
    go n ('#' : rest)
        | python = let (text, remainder) = break (== '\n') rest in (n, text) : go n remainder
    go n ('"' : '"' : '"' : rest) | python = docstring n "" rest
    go n ('"' : rest) = go n (skipLiteral '"' rest)
    go n ('\'' : x : '\'' : rest) | x /= '\\' = go n rest
    go n ('\'' : '\\' : _ : '\'' : rest) = go n rest
    go n (_ : rest) = go n rest
    -- A @--@ opens a comment only when the next character is not part of an operator symbol.
    startsComment rest = case rest of
        (c : _) -> c `notElem` ("!#$%&*+./<=>?@\\^|~:" :: String) || c == '|' || c == '^'
        [] -> True
    skipLiteral quote input = case input of
        ('\\' : _ : rest) -> skipLiteral quote rest
        (c : rest) | c == quote -> rest
        ('\n' : _) -> input
        (_ : rest) -> skipLiteral quote rest
        [] -> []
    block n depth acc input = case input of
        ('-' : '}' : rest) | depth == (1 :: Int) -> flush n acc ++ go n rest
        ('-' : '}' : rest) -> block n (depth - 1) acc rest
        ('{' : '-' : rest) -> block n (depth + 1) acc rest
        ('\n' : rest) -> flush n acc ++ block (n + 1) depth "" rest
        (c : rest) -> block n depth (c : acc) rest
        [] -> flush n acc
    docstring n acc input = case input of
        ('"' : '"' : '"' : rest) -> flush n acc ++ go n rest
        ('\n' : rest) -> flush n acc ++ docstring (n + 1) "" rest
        (c : rest) -> docstring n (c : acc) rest
        [] -> flush n acc
    flush n acc = [(n, reverse acc) | not (null acc)]

{- | A numeric phase or sprint citation: the word, then one or more spaces, then
a digit.

Two readings are wrong in opposite directions. Erasing punctuation and asking
for adjacent tokens sees @("execute phase", [(7, "teardown")])@ as a citation,
which is a data literal; admitting a hyphen as the separator sees the durable
@phase-27-…@ link target as one, which is exactly the spelling § J asks for. A
space is what a citation in prose actually uses.
-}
hasNumberedPhaseReference :: String -> Bool
hasNumberedPhaseReference = go True
  where
    go _ [] = False
    go atBoundary input@(c : rest)
        | atBoundary
        , Just after <- stripCaseInsensitive "phase" input
        , startsWithNumber after =
            True
        | atBoundary
        , Just after <- stripCaseInsensitive "sprint" input
        , startsWithNumber after =
            True
        | otherwise = go (not (isAlphaNum c || c == '_' || c == '\'')) rest
    startsWithNumber after = case after of
        (' ' : more) -> case dropWhile (== ' ') more of
            (d : _) -> isDigit d
            [] -> False
        _ -> False
    stripCaseInsensitive word input
        | map toLower (take (length word) input) == word = Just (drop (length word) input)
        | otherwise = Nothing
