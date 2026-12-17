{- | Public documentation checks supplied by the standalone quality package.

Project governance runs through the quality workspace. The core keeps this
module for callers of its documented conformance checks.
-}
module HostBootstrap.DocValidator (
    Violation (..),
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

import HostBootstrap.Quality.Documentation
