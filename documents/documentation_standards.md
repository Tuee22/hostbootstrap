# Documentation Standards

**Status**: Authoritative source
**Supersedes**: prior YAML-front-matter documentation convention for this repository
**Referenced by**: [README.md](README.md), [../CLAUDE.md](../CLAUDE.md), [../AGENTS.md](../AGENTS.md)
**Policy release**: 0.1.0.0

> **Purpose**: Define how the governed `documents/` suite is structured, updated, and kept aligned
> with `DEVELOPMENT_PLAN/`, `README.md`, and the `hostbootstrap` implementation.

## TL;DR

- `documents/` is the only canonical documentation root for `hostbootstrap`.
- Every governed doc starts with a metadata block (`Status` / `Supersedes` / `Referenced by` /
  purpose blockquote); root docs use the governed-root block (`Canonical homes`).
- Broad doctrine docs use stronger structure: summary first, an explicit `Current Status` note
  when current and target behavior mix, and a `Validation` section when a gate proves the
  contract.
- Hostbootstrap and every consumer adopt the same versioned rules. This file is the foundation's
  adoption document. Each project owns a local standard at the same path, declares the release and
  its own topic owners, and applies the common checker to its own root.

## Documentation before implementation

The governance phase delivers the entire authored suite for the project's declared scope: architecture,
public behavior, failure and recovery, operations, platforms, source policy, testing and the complete
ordered plan. Every target has one owner, prerequisites, observable acceptance and an existing linked
contract. Empty pages, links to future files, placeholders and planned completion of the design in a
later phase fail the gate. The same requirements apply to the foundation that distributes the policy.

Pin the common text, schemas, stable rule IDs, checker and its accepting/refusing controls as one release.
During development this repository's two local standards are the authored release inputs. Their working-tree
bytes and the rule and fixture identities identify a candidate. Publication gives the same inputs an immutable
release identity. Consumers resolve it through their declared dependency and compare it with both adoption files.
Keep the local adoption files readable offline. A consumer declares its Cabal roots, taxonomy, technical
contracts and additive checks. An unknown version, missing declared root, unknown key or overlay weakening
a mandatory rule refuses validation. The baseline layout and adoption sequence are in the
[migration guide](engineering/project_migration.md).

The released checker reads the closed project profile at `quality/profile.yaml`. Its release
matches the `**Policy release**` field in both local standards. The profile declares the taxonomy,
broad categories, technical contract heading, source scope, topics and additive rules. Each required
topic records its contract, owning phase, prerequisite topics and observable acceptance. Source scope
lists authored corpus, drift, production, test and Cabal inputs for product checks. An adopting
project can enable `local.require-validation-section` to require a validation section in every
broad doctrine page. Diagnostics include the stable rule ID.

Validate the full Markdown tree and all rules against the governance prefix before product code exists.
A planned identifier is a target in its owning contract. A working link resolves now. A claim about the
implemented product requires the owning phase's source or runtime observation. Source conformance of later
components is a separate selection. Run the governance gate on a clean prefix and again with an incomplete
later component. Both runs must select the same rules and reach the same verdict.

## Metadata Block

Every governed Markdown document under `documents/` starts with this block:

```markdown
# Title

**Status**: Authoritative source | Supporting reference | Draft
**Supersedes**: N/A | relative/path/to/old.md | short statement of the description this page replaces
**Referenced by**: [name](relative/link.md), [other](relative/other.md)

> **Purpose**: One-sentence summary.
```

Rules:

- the `# Title` line is the first non-empty line in the file
- `**Status**:` is required
- `**Supersedes**:` is required; use `N/A` when nothing is superseded, a relative path when a file is,
  and a short statement when the page replaces a description that had no file of its own
- `**Referenced by**:` is required, even when there is only one cross-reference
- `**Referenced by**:` is a curated, non-exhaustive ownership/navigation list of documents that
  conceptually consume the page's contract; it is not a mechanically reciprocal graph, and a listed
  consumer need not contain a literal return link
- the purpose blockquote is required
- Document metadata uses the metadata block, not YAML front-matter

## Broad Doctrine Structure

Broad governed docs that define repository doctrine use stronger structure than a short reference
page.

Rules:

- include `## TL;DR` or `## Executive Summary` when the topic is broad; this is a recommended
  convention everywhere, but the mechanical validator only gates it for `documents/architecture/`
  docs (see `## Validation`) — elsewhere it is convention, not an enforced requirement
- include `## Current Status` when implemented behavior and target direction appear in the same
  document
- include `## Validation` when a gate (the code-check, the test runner, or a doc validator) proves
  the contract
- use explicit tables or matrices when ownership, substrate behavior, or a model summary is part of
  the contract
- answer these questions directly when relevant: what is the rule, what is current versus target,
  how is it validated, and what is `hostbootstrap`-internal detail versus a consumer-facing contract

## Governed Root Documents

The governed root documents use a parallel metadata block so readers and automation can distinguish
orientation or entry guidance from canonical topic ownership.

```markdown
# Title

**Status**: Governed orientation document | Governed entry document
**Supersedes**: short statement describing the root-level duplication this file replaces, or N/A
**Canonical homes**: [documents/...](documents/...), [DEVELOPMENT_PLAN/README.md](DEVELOPMENT_PLAN/README.md)

> **Purpose**: One-sentence summary.
```

Rules:

- `README.md` uses `**Status**: Governed orientation document`
- `AGENTS.md` and `CLAUDE.md` use `**Status**: Governed entry document`
- every governed root doc carries both `**Supersedes**:` and `**Canonical homes**:` lines
- root docs summarize and link; they do not become parallel canonical homes for design or
  engineering topics

## Taxonomy

The canonical suite layout is:

```text
documents/
├── README.md
├── documentation_standards.md
├── architecture/
├── engineering/
├── operations/
└── languages/
```

Rules:

- `documents/` is the only canonical documentation root
- `docs/` is not introduced
- `languages/` is a documented extra category that holds per-language toolchain guidance
  (`haskell.md`, `python.md`, `cuda.md`, …); it is reference material for what the base image ships
- new top-level categories require an update to this file and to `documents/README.md` in the same
  change that adds the directory

## Source Of Truth

- `DEVELOPMENT_PLAN/` owns phase order, current implementation status, and closure criteria.
- `documents/` owns architecture and engineering guidance once the relevant document exists.
- Each project adopts this common standard in its own local document and supplies its own scope.
- When current-state or closure claims in `documents/` conflict with `DEVELOPMENT_PLAN/`, reconcile
  the governed docs to `DEVELOPMENT_PLAN/`; do not use `documents/` as a parallel implementation
  status authority.
- `README.md` is a governed orientation layer and points to canonical documents instead of
  duplicating them.
- `AGENTS.md` and `CLAUDE.md` are governed entry documents and must stay aligned with the
  repository-level rules they summarize.

## Documentation links and source citations

All internal Markdown links in the governance prefix resolve against documents, plan files or governance
inputs already present. Cite a product module, Cabal file, Dockerfile or generated output as a repository-relative
source path in code font. The owning phase checks that citation against actual code at implementation time.
This convention keeps the whole suite navigable before any project binary or source tree exists. On a
completed implementation, check the source citations as well as the documentation links. The source scope
includes private components, generated-output producers and their tests.

## Naming And Linking

- under `documents/`, file names are lowercase `snake_case` with a `.md` suffix, and `README.md` is the
  one exception
- at the repository root, `README.md`, `AGENTS.md`, `CLAUDE.md`, and `LICENSE` are the only ALL-CAPS
  file names
- these naming rules do not govern other trees: `DEVELOPMENT_PLAN/` phase documents follow the plan standard's
  `phase-NN-name.md` form, and source files follow their language's conventions
- avoid dates and version numbers in `documents/` file names — they rot; name the topic, which may be
  a component of this repository
- relative Markdown links are required for in-repo references; references to consuming repositories
  use absolute URLs
- each governed doc links to at least one other governed source
- module names, commands, paths, types, and binaries use backticks

## Content Rules

- state implemented behavior and target contracts declaratively, and label the boundary between them;
  keep implementation chronology out of governed topic documents
- keep one canonical home per topic
- *substrate*, *frame*, and *cordon* are defined once, in the
  [documents index](README.md#glossary). A page using one of them in a narrower sense says which sense
  it means rather than redefining the term; for *frame*, the glossary names three senses (topology,
  host frame, frame table), and an unqualified "frame" means the topology sense
- keep mutable phase/sprint status, dependency order, closure criteria, and dated implementation
  evidence in `DEVELOPMENT_PLAN/`; a topic document may summarize the current defect only as needed to
  prevent its target contract from being mistaken for implemented behavior
- outside `DEVELOPMENT_PLAN/`, cite a phase by its name and a link to its phase document, never by a
  bare number, and do not cite sprints
  ([§ J](../DEVELOPMENT_PLAN/development_plan_standards.md#j-readme-and-documents-harmony)). The rule
  covers comments and strings in the source and test trees as well as `documents/`, and
  `checkArchitectureDrift` refuses the word "phase" or "sprint" followed by a space and a digit there
  (see [Validation](#validation))
- describe `hostbootstrap` as the reusable host-management layer: a Haskell `hostbootstrap-core`
  library plus a thin Python bootstrapper, consumed by project binaries that extend the core
- the supported configuration format is typed Dhall; no governed doc may present shell-inherited
  environment values as a supported configuration source. The one environment input the Python
  bootstrapper sets on the project binary is the host statement — the detected substrate and
  architecture pair — which is a statement about the host, not configuration; its canonical home is
  [who detects the host](architecture/python_haskell_boundary.md#who-detects-the-host)
- when a rule is non-obvious, a tight WRONG/RIGHT example pair is encouraged, but a WRONG example
  must always be paired with the reason it is wrong
- cite the repository-relative source path of the owning module as the signature reference and describe its contract; do not maintain a
  second set of illustrative Haskell signatures beside it. A sketch is unchecked by the compiler, so
  it drifts silently, and a reader designing against a drifted sketch designs against nothing. Named
  types, constructors and functions in backticks, a table of the cases a closed kind admits, and a
  source citation for the module are the supported way to describe an API; a fenced `haskell` block restating its
  declarations is not. The fenced declaration rule is checked by `checkFencedHaskell`.

## Brevity

If a governed document grows past roughly 300 lines, ask whether it should split. Two focused
documents are easier to skim than one combined one.

This one is **advisory and deliberately unchecked**. Several governed documents are legitimately longer
than the guideline because their subject is a single contract that does not decompose, and a mechanical
limit would report those every run — a check that flags what it cannot fix trains a reader to ignore
it. Ask the question; do not expect the validator to ask it for you.

## Update Rules

Ordinary implementation verifies the already authored contract and records validation in the sprint and
phase that ran. Update the corresponding index row and rerun the fast documentation checks. These
edits preserve the governance phase's completion. A broken evidence link still fails the current check.

A changed public contract or a discovered design error goes to its original owner. Update its authoritative
page and plan in the same change, identify dependent evidence, and reopen only the work actually owed.
The scope and evidence rules are defined in [plan standards](../DEVELOPMENT_PLAN/development_plan_standards.md).
Keep target statements explicitly identified and put changing statuses and dated results in the plan.
Architecture pages can point to an implementation gap and its owner without maintaining a progress table.

## Validation

The `hostbootstrap-quality` package supplies the documentation entry point. From `quality/`, run
`cabal run hostbootstrap-quality -- docs --root <checkout-root>` and `cabal test governance-controls`.
The first command checks the authored tree at the supplied path. The controls exercise the foundation
and a consumer-shaped prefix, including a later package with invalid source. Both commands work with
only the quality workspace, its prepared dependencies and the governance files.

The core's `HostBootstrap.DocValidator` module provides the existing `validateRepo` interface for
product conformance. It includes the checks over implementation paths, source identifiers and cited
test cases. A `Violation` contains a repository-relative file and a diagnostic, which `renderViolation`
prints. The inherited core test entry uses `findRepoRoot` to locate its fixture tree.

`DocValidatorSpec`, in the `hostbootstrap-core-test` suite, runs `validateRepo` over this repository and
fails on any violation. The validator therefore runs wherever `cabal test all` runs from `core/`: the
first leg of the host static gate
([§ JJ](../DEVELOPMENT_PLAN/development_plan_standards.md#jj-host-portable-static-gate-and-test-harness)),
and one of the repository quality gates that `hostbootstrap base build` and
`hostbootstrap base build-and-push` complete before any image is built.
`poetry run python -m hostbootstrap.check_code` does not run it. `cabal test all` is the test leg, not
the whole Haskell quality gate: [code-check doctrine](engineering/code_check_doctrine.md) is the
canonical home of where the formatter and linter run, and every `cabal build` already holds `-Werror`
through each package's `common warnings` stanza.

### Checks over governed documents

| Check | Rule | What it reads |
|---|---|---|
| `checkGovernedMeta` | The first nonempty line is a title. The opening block contains one status, supersession and reference field in that order, with nonempty values and a purpose. Status uses the governed vocabulary. YAML front matter is refused. | every Markdown file under `documents/` |
| `checkBroadDoctrine` | A `## TL;DR` or `## Executive Summary` heading is present. | `documents/architecture/` only |
| `checkNaming` | The file name is lowercase `snake_case` with a `.md` suffix; `README.md` is exempt. | `documents/` |
| `checkTaxonomy` | Every directory directly under `documents/` is one of `allowedTaxonomy`: `architecture`, `engineering`, `operations`, `languages`. | `documents/` |
| `checkRootDoc` | The document exists; its first non-empty line is a `# Title`; its `**Status**:` line reads `Governed orientation document` (`README.md`) or `Governed entry document` (`AGENTS.md`, `CLAUDE.md`); the `**Supersedes**:` and `**Canonical homes**:` lines and the purpose blockquote are present. | the three root documents |
| `checkReadmeRefs` | The root `README.md` mentions both `documents/` and `DEVELOPMENT_PLAN/`. | root `README.md` |
| `checkLinks` | Each rendered relative link resolves to an exact-case file or directory. The CommonMark parser reads inline links and reference definitions in GitHub-flavored Markdown. Code examples produce no links. | `documents/`, every Markdown file under `DEVELOPMENT_PLAN/`, and the root documents |
| `checkLinkAnchors` | A fragment resolves to the rendered heading ID of its Markdown target, including same-page links, references and duplicate-heading suffixes. `checkLinks` checks target paths. | the same files as `checkLinks` |
| `checkIdentifierResolution` | The leading token of each inline code span, when it is shaped `CapWords`, `camelCase`, `snake_case`, dotted, or a long option such as `--project-root`, is a declaration in the source corpus, a module name or a trailing run of one, or is in `identifierAllowlist`. | inline code spans outside fenced blocks, in `documents/`, the governed root documents and every `DEVELOPMENT_PLAN/` document but `rationale.md`; of a phase document, only `Done` sprint bodies and the sections other than `## Remaining Work` |
| `checkIdentifierAllowlistLive` | Every `identifierAllowlist` entry is the leading token of an inline code span in some page `checkIdentifierResolution` reads, so an entry that excuses nothing is deleted. | the same pages |
| `checkFencedHaskell` | No fenced `haskell` or `hs` block, including one inside a `>` blockquote, holds a declaration line (`data`, `newtype`, `type`, `class` or `instance`, or `name ::`). The owning source module is the signature reference; a usage block with no declaration passes. | every Markdown file under `documents/` |
| `checkUtf8Encoding` | Every governed file is valid UTF-8; a file that is not is one violation naming it, and every other read decodes without consulting the locale and folds CRLF to LF. | every governed document |
| `checkRootDocStatus` | A line that both references a phase by number (a `phase-NN-` link, or "Phase" followed by the number) and names `Done`, `Active` or `Planned` agrees with that phase's row in [the plan index](../DEVELOPMENT_PLAN/README.md). A status claim with no numbered reference is not seen. | the three root documents |
| `checkEntryDocAgreement` | `AGENTS.md` and `CLAUDE.md` have the same number of lines, and each `CLAUDE.md` line equals its `AGENTS.md` line after the declared `audienceMapping` replacements. | `AGENTS.md`, `CLAUDE.md` |
| `checkArchitectureDrift` | Two rules. The modules the architecture removed do not exist, and the forbidden boundary names do not appear in the modules that once carried them; each refusal names the phase document to rewrite and its rationale anchor. And no line carries the word "phase" or "sprint" followed by a space and a digit; in a source file only its documentation comments are read (Haskell line and nested block comments, Python comments and docstrings), so a term application or a runtime literal that spells the words is not a citation. | the named source modules; then `documents/` and every `.hs` and `.py` file under `driftSourceRoots` — `src`, `internal`, `app`, `test` and `provider-live` of `hostbootstrap-core`, the demo's `src`, `app` and `test`, `hostbootstrap/` and `tests/` — except `DocValidatorSpec.hs`, the one name in `driftCitationExemptions` |

`checkIdentifierResolution` asks whether a name is declared, not whether somebody wrote it. Its corpus is the
declarations of the `.hs`, `.py`, `.dhall` and `.cabal` files under `corpusRoots` (the source, internal, app, test,
provider-live and Dhall trees of `hostbootstrap-core`, the demo's source, app, test and web-source trees,
`hostbootstrap/`, and `tests/`): Haskell module names, names left of `::`, `data`, `newtype`, `type`, `class` and
`pattern` heads, constructors, record fields and bindings; Python `def`, `class` and assignments; Dhall bindings, fields
and union alternatives; and Cabal component names. Comments and string literals contribute nothing, a file declares its own
name, and `DocValidator.hs` and `DocValidatorSpec.hs` are left out by name because they carry the allowlist and the
invented fixture names. A long option resolves against the `long "..."` and `"--..."` literals the parsers register, and a
`snake_case` name against the declarations. What it cannot resolve is compared against `identifierAllowlist` — reviewed,
grouped by reason, and kept to names that belong to other systems, status words, parameters named as concepts, and the
like — rather than skipped.

A span is read as CommonMark reads it: it closes on a backtick run as long as the one that opened it and never crosses
a blank line. The plan documents are read because a backticked name there claims that the tree declares it today.
`rationale.md` is left out as the home of rejected names, and so are a phase's `## Remaining Work` and the body of every
sprint that is not `Done`, which name what is about to be built. A test case is cited as quoted text beside its
backticked spec file, and a name since removed is written without backticks.

### Checks over the development plan

These hold the doctrine that
[development_plan_standards.md](../DEVELOPMENT_PLAN/development_plan_standards.md) states, because a
doctrine nothing checks is a preference. Each reads the `phase-NN-*.md` documents unless the table says
otherwise.

| Check | Rule (plan section) |
|---|---|
| `checkDocRequirements` | Every phase document has a `## Documentation Requirements` section (§ C). |
| `checkPhaseNumbering` | The phase documents are numbered contiguously from 0, with no duplicate (§ E). |
| `checkPhaseHeader` | The `**Status**`, `**Depends on**`, `**Substrates**`, `**Gate**` and `**Gate kind**` header fields are present; the status is `Done`, `Active` or `Planned`; the gate kind is `self-verifying` or `deferred` (§ G). |
| `checkPhaseHeaderFields` | The header carries no field outside the declared set: those five plus `**Gate evidence**` and `**Evidence covers**` (§ G). |
| `checkPhaseStatusHarmony` | The status table in `DEVELOPMENT_PLAN/README.md` has exactly one well-formed row per phase, joined on number and link, and each row's status equals that phase's header (§ J). |
| `checkPhaseOrdering` | `**Depends on**` names only strictly lower-numbered phases (§ A). |
| `checkAcceptanceTerminal` | No phase depends on a phase whose `**Substrates**` is `apple-silicon`, `nvidia` or `windows` (§ II). |
| `checkRemainingWorkOrdering` | No phase-level `## Remaining Work` or sprint-level `#### Remaining Work` links a higher-numbered phase document. A forward link in `## Phase Objective` or `#### Validation` says who owns what and stays legal (§ A). |
| `checkNoReversal` | No phase or sprint title carries a reversal word such as `Superseded`, `Historical` or `Retired` (§ A). |
| `checkSprintStructure` | Every sprint title carries a `Done`, `Active` or `Planned` tag that equals its `**Status**` field; no sprint carries `**Blocked by**`; an `Active` sprint's `#### Remaining Work` is not empty (§ C, § G). |
| `checkDoneSprintRemainingWork` | A `Done` sprint has a `#### Remaining Work` that begins with `None` (§ C, § G). |
| `checkDonePhaseRemainingWork` | A `Done` phase's `## Remaining Work` begins with `None`, the same shape as the sprint rule (§ C). |
| `checkActivePhaseRemainingWork` | An `Active` phase has a non-empty section headed exactly `## Remaining Work` (§ C). |
| `checkActivePhaseOwnsRemainingWork` | An `Active` phase's `## Remaining Work` names at least one sprint, every sprint it names is defined in the phase, and at least one of them is `Active` (§ C). |
| `checkSubstrateBudget` | Every `**Substrates**` value is one of `none`, `none (static)`, `linux-cpu`, `apple-silicon`, `nvidia`, `windows`. The budget is counted over the whole phase document, header and every sprint together: a phase names at most one non-baseline substrate, and a header declaring `linux-cpu`, `none` or `none (static)` is refused when any sprint declares `apple-silicon`, `nvidia` or `windows` (§ II). |
| `checkGateHardware` | A phase header's `**Gate**` names at most one of the gate hardware sets `macos/arm`, `linux/cuda` and `windows/cuda`, and a phase declaring `apple-silicon`, `nvidia` or `windows` names no set other than `macos/arm`, `linux/cuda` or `windows/cuda` respectively. Only the header is read; the dated narrative of a Done sprint is history (§ A, § C, § II). |
| `checkImplementationPaths` | Every path a sprint's `**Implementation**` field cites exists from the repository root; a globbed citation is a scope and is not resolved (§ D). |
| `checkGateEvidence` | Each header evidence row contains a date, a host, a backticked command, a pass result and a covers value. A `Done` phase records a row. Self-verifying evidence uses `in-gate`. Deferred evidence names its input manifest and SHA-256 coverage. Product conformance measures the manifest and its resolved, nonempty inputs after projecting typed progress fields out of governed plan text. |
| `checkGateEvidenceLegs` | Every declared gate leg appears in the evidence, compared on non-flag tokens as a subsequence. A declared angle-bracket argument takes a concrete value in the recorded invocation. A leg is an executable command in a backticked span, with `&&` marking separate commands. |
| `checkValidationCitations` | A backticked suite, case, binding, Python test or source path in a `Done` sprint's `#### Validation` resolves: a `...Spec` to a test file, `...Spec.binding` and a `...Case` to a top-level binding, a `test_...` name to a Python test or module, and a path ending `.hs` or `.py` from the repository root. An Active or Planned sprint's Validation is not read. | `phase-NN-*.md` |
| `checkLegacyLedger` | Each row of [the legacy ledger](../DEVELOPMENT_PLAN/legacy_tracking_for_deletion.md) names exactly one deleting phase in its `Deleted by` cell, and that phase document exists (§ I). Reads the ledger. |
| `checkContractOwnership` | Every lettered section beneath `## hostbootstrap-Specific Contracts` carries an `**Owning phase**:` line linking one phase document. Reads the plan standard. |

`checkImplementationPaths`, `checkArchitectureDrift`, `checkIdentifierResolution` and `checkGateEvidence`
relate a document to the tree rather than to another document, which is what makes a green run mean
something: the first three ask whether a name is still there, and the last asks whether the source a run
measured has changed since — the question a status field cannot answer about itself.

The validator checks that `**Referenced by**:` exists and that its links resolve. It deliberately does
not enforce literal backlink reciprocity: this field is curated conceptual-consumer metadata, not a
complete graph. Remove an entry when the named document no longer consumes the contract conceptually;
do not manufacture a reciprocal prose link solely to satisfy metadata.

### Negative fixtures

`DocValidatorSpec` also builds miniature repositories in temporary directories and asserts that each
broken shape produces its violation, so a check that silently stops firing fails the suite. Every check
in the two tables has such a fixture except those [Current Status](#current-status) lists. The following
fixtures also assert an **absence**, because a check that flags everything means nothing:

- `checkLinks`: a link inside a fenced example produces no unresolved-link violation.
- `checkRemainingWorkOrdering`: a sprint's `#### Validation` that links a higher-numbered phase produces
  no violation; only the two `Remaining Work` citations are reported.
- `checkContractOwnership`: a core principle with no owner, and a contract that declares its
  `**Owning phase**:` line, produce no violation, while a contract that only mentions a phase is still
  reported. Citing a phase inside a contract does not stand in for the declared field.
- `checkLegacyLedger`: a phase cited in a row's reason column does not count toward that row's deleting
  phases.

### Rules held by review

These rules of this standard are not read by any check. A green validator says nothing about them.

| Rule | Why no check reads it |
|---|---|
| `**Supersedes**:` accurately describes the content it supersedes | The checker requires a value and resolves any Markdown links. Review confirms the relationship. |
| A broad page outside `documents/architecture/` carries a summary section | convention there; `checkBroadDoctrine` reads only `documents/architecture/` |
| A page mixing current and target behaviour carries `## Current Status`; a gated contract carries `## Validation` | needs a judgement about the page's content |
| An earlier phase's gate is independent of later implementation and every gate input belongs to its completed prefix | inspect the actual commands, test subjects, and fixtures, including transitive inputs |
| Each governed page links at least one other governed source | not implemented; reviewed |
| `**Referenced by**:` is reciprocal | deliberately not a rule (above) |
| One canonical home per topic, declarative present tense, no chronology, a narrower sense of a glossary term is declared | needs a judgement about the prose |
| A page past roughly 300 lines asks whether it should split | advisory ([Brevity](#brevity)) |

## Current Status

The standalone entry, project profile and release controls run independently of product builds. The
[governance phase](../DEVELOPMENT_PLAN/phase-0-governance-and-documentation-standards.md) owns these
checks and their fixtures. Human review checks whether the text specifies a complete contract. Each
subsequent phase owns the checks that require its product implementation.

The checks in the tables above are implemented and run in every `cabal test all` from `core/`.

The active-phase work check reads complete sprint labels, including the suffix of a split sprint.
An active split cannot be cited through its done parent, and an undefined sibling is reported by its
own full label. The governance phase holds these cases beside the validator's structural controls.
