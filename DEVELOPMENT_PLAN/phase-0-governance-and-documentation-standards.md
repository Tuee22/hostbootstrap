# Phase 0 — Governance and documentation standards

**Status**: Done
**Depends on**: nothing
**Substrates**: none (static)
**Gate**: From the standalone quality workspace run `cabal run hostbootstrap-quality -- docs --root <foundation-root>`
and `cabal test governance-controls`. The controls validate a clean governance prefix, a consumer-shaped
fixture, a broken later component, the documentation predicate mutation and evidence updates (Sprints 0.7–0.10).
**Gate kind**: self-verifying
**Gate evidence**: 2026-12-17 ; matt-caledon-desktop, native Ubuntu 24.04.5 x86_64, GHC 9.12.4, Cabal 3.16.1.0 ; `cabal run hostbootstrap-quality -- docs --root /home/matt/hostbootstrap` and `cabal test governance-controls --test-show-details=direct` from `quality/` ; pass ; covers in-gate

> **Purpose**: Establish the metadata standard, the plan tree, and the machine-checked documentation
> validator that every later phase is judged against.

## Phase Objective

Before application code is written, deliver the complete foundation suite specified in the documentation standard: one metadata block on every governed
document, one authoritative plan tree, one taxonomy for `documents/`, and one validator that fails the
build when a document drifts from the standard. Governance precedes construction because a standard that
is not enforced is a preference.

The governance prefix includes its own minimal Cabal project and complete documentation runner. The target
package is hostbootstrap-quality in `quality/`, with its own Cabal project. From that workspace run
both steps below against the candidate. The controls exercise the prefix and independent consumer:

```text
cabal run hostbootstrap-quality -- docs --root <foundation-root>
cabal test governance-controls
```

The implementation citations below locate the current checks in this checkout. The standalone package owns the same rules in the construction prefix.
The suite covers the real authored tree, a clean prefix, the broken-later-component control and the governance
predicate mutant. It requires neither a product compilation nor the later general mutation scheduler.
It can read the plan tree while future implementation is still declared `Planned`. Project entrypoints,
other library components, and consumer tests join the workspace only when their own phases build them.

## Sprints

### Sprint 0.1: The governed metadata block [Done]

**Status**: Done
**Implementation**: `documents/documentation_standards.md`
**Substrates**: none
**Contracts checked**: `documents/documentation_standards.md`, `documents/README.md`

#### Objective

Give every governed document one machine-checkable header.

#### Deliverables

- Each document under `documents/` opens with an `# Title` line, then `**Status**:`, `**Supersedes**:`,
  and `**Referenced by**:`, then a `> **Purpose**:` blockquote.
- YAML front matter is not used, so the header is readable as prose and diffable as text.
- `documents/README.md` is the taxonomy index and names each family's canonical home.

#### Validation

`DocValidatorSpec` runs `checkGovernedMeta` over every Markdown file under `documents/` in the live
repository. It checks the opening title, the ordered metadata fields, their values, the purpose and the
absence of YAML front matter. The governance controls exercise the accepted and refused forms.

#### Remaining Work

None. The YAML front-matter refusal's negative fixture is Sprint 0.3's.

### Sprint 0.2: The plan tree and its standards [Done]

**Status**: Done
**Implementation**: `DEVELOPMENT_PLAN/development_plan_standards.md`, `DEVELOPMENT_PLAN/README.md`,
`DEVELOPMENT_PLAN/00-overview.md`, `DEVELOPMENT_PLAN/system-components.md`,
`DEVELOPMENT_PLAN/rationale.md`
**Substrates**: none
**Contracts checked**: `DEVELOPMENT_PLAN/development_plan_standards.md`

#### Objective

Fix the plan's own structure: one continuous constructive narrative in numerical order.

#### Deliverables

- `development_plan_standards.md` § A–§ J and § II define the doctrine: phase numbers are the execution
  order, the narrative is strictly additive, a design error rewrites the phase that introduced it, and a
  phase declares at most one substrate beyond `linux-cpu`.
- `README.md` carries the single cross-phase status table, one short cell per phase.
- `00-overview.md` explains phase responsibilities and the dependency flow without duplicating status.
- `system-components.md` inventories the implementation surfaces.
- `rationale.md` holds non-normative design justification, including the shapes the project rejects.
- § K–§ NN state the normative technical contracts once, in final form.

#### Validation

The tree is contiguous from `phase-0` with no gaps, and every relative link resolves.

#### Remaining Work

None.

### Sprint 0.3: The documentation validator [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Documentation.hs`,
`quality/test-support/DocValidatorSpec.hs`, `core/cabal.project`,
`core/hostbootstrap-core/hostbootstrap-core.cabal`, `core/hostbootstrap-core/test/Spec.hs`
**Substrates**: none
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Make the standard mechanical rather than aspirational.

#### Deliverables

- `validateRepo` checks governed metadata on `documents/`, the taxonomy, naming, and that every relative
  markdown link resolves across `documents/`, `DEVELOPMENT_PLAN/`, and the governed root documents.
- Fenced code blocks are stripped before link checking, so example templates are exempt.
- Every phase document carries a `## Documentation Requirements` section.
- The doctrine checks a field can express: a phase's `Depends on` names only strictly lower phases; no
  phase title or sprint title carries reversal vocabulary (`checkNoReversal` scans only `# Phase ` and
  `### Sprint ` heading lines, because body prose legitimately says "release removes the directory");
  sprint structure and the closed status vocabulary hold; a phase declares at most one non-baseline
  substrate; each phase's status matches its README row; the phase set is contiguous. The doctrine that
  lives in prose rather than in a field is Sprint 0.4's.
- A negative fixture proves every check is non-vacuous: each refusal fires on a miniature repository built
  to trip it, and the fenced-code exemption is proved by an asserted absence.
- The workspace builds and invokes the documentation validator and its fixtures on its own. The suite
  runner acquires additional test groups when the phases that own them are built.

#### Validation

`DocValidatorSpec`'s `validator flags missing metadata, links, and sections` case
(`negativeCase`) asserts the YAML front-matter refusal even when the full metadata block follows it,
and asserts that no violation mentions `fenced_target_missing.md` from the fenced example. The
`governed documentation conforms to the standard` case validates the live repository.

On 2026-10-26, native x86_64 Windows 11 (`DESKTOP-R6BTBVS`), GHC 9.12.4 and Cabal 3.16.1.0,
plain `cabal test all` from `core/` passed all 2,550 core cases, including all 13 `DocValidatorSpec`
cases. The provider-live component reported its declared unrequested-lane `Unsupported`; no live
provider acceptance is claimed.

#### Remaining Work

None.

### Sprint 0.4: The doctrine checks a green build can hide [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Documentation.hs`,
`quality/test-support/DocValidatorSpec.hs`,
`DEVELOPMENT_PLAN/development_plan_standards.md`
**Substrates**: none
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Check the parts of § A, § C and § I that a `Depends on` field cannot express, so a plan that reads
correct and orders wrong fails the build rather than passing it.

#### Deliverables

- One section parser is what every structural check reads. A markdown section runs to the next heading of
  any level, and a level-two heading closes the enclosing sprint — so a phase's trailing
  `## Remaining Work` belongs to the phase rather than to the last sprint above it, which is exactly the
  attribution a sprint-only split gets wrong and the reason those checks were vacuous where it mattered.
- `checkRemainingWorkOrdering`: no `Remaining Work` section cites a higher-numbered phase. This is § A's
  rule where it is actually broken — "this closes when phase 15 lands" is the forbidden claim in prose,
  and the `Depends on` field never sees it. The scope is the precision: a forward link in
  `## Phase Objective` or `#### Validation` may describe a later consumer. It never makes that consumer
  a prerequisite of the earlier gate.

#### Validation

DocValidatorSpec's existing negative fixture proves the doctrine guards and their scoped absences.
Its ledger rows with no deleting-phase link remain exact refusals.

The split-sprint citation group adds five cases: an Active split beside its Done parent is recognized;
citing only the parent still refuses; an undefined sibling names its entire label and refuses;
multiple citations retain each label; and a longer suffix followed by possessive punctuation is
recognized. The implementation changes seven non-empty production Haskell lines in one module.
The classifier consumes the complete suffix before scanning the rest of the line. All other production
modules and all 702 compile-fail fixtures retain their baseline bytes.

On 2026-11-05, the closing documentation selection for the host-provider report sprint identifies
the truncated split label. All three native builds of the complete-label implementation pass with
GHC 9.12.4/Cabal 3.16.1.0. The first Windows documentation selection then identifies five unintended
Remaining Work edits in unrelated governance sprints; those five sections are restored byte-for-byte
from the baseline before the passing selections below. All 22 documentation cases pass on Linux and
Windows, including the live repository scan and the five new controls.

| Build or selection, 2026-11-05 | Start UTC | End UTC | Wall seconds | Result |
|---|---|---|---|---|
| Linux core build | 2026-11-05T15:30:29.499580+00:00 | 2026-11-05T15:31:27.276529+00:00 | 57.776946 | PASS; exit 0 |
| Linux demo build | 2026-11-05T15:30:29.481855+00:00 | 2026-11-05T15:30:59.125293+00:00 | 29.643439 | PASS; exit 0 |
| Windows core build | 2026-11-05T15:30:29.481774+00:00 | 2026-11-05T15:30:48.401923+00:00 | 18.920173 | PASS; exit 0 |
| Linux documentation selection | 2026-11-05T15:32:11.238582+00:00 | 2026-11-05T15:32:17.468036+00:00 | 6.229454 | 22 cases; exit 0 |
| Windows documentation selection | 2026-11-05T15:32:11.238525+00:00 | 2026-11-05T15:32:18.786670+00:00 | 7.548144 | 22 cases; exit 0 |

The declared governance gate and complete host-static gate are recorded below.

The declared governance gate passes on 2026-11-05: all 22 DocValidatorSpec cases run inside
the complete `cabal test all` from `core/`. The complete four-command host-static gate also passes
in hostbootstrap-linux, Ubuntu 24.04.5 x86_64 under WSL2, as hostbootstrap (UID 1000), with
GHC 9.12.4/Cabal 3.16.1.0/Poetry 2.4.3.

| Command | Start UTC | End UTC | Wall seconds | Result |
|---|---|---|---|---|
| `cabal test all` from `core/` | 2026-11-05T15:33:05.069120+00:00 | 2026-11-05T15:43:34.912562+00:00 | 629.843441 | 4467 core cases, including all 22 DocValidatorSpec cases; exit 0 |
| `cabal test all` from `demo/` | 2026-11-05T15:33:05.068957+00:00 | 2026-11-05T15:43:10.106531+00:00 | 605.037575 | 4467 core cases and 167 demo cases; exit 0 |
| `poetry run python -m hostbootstrap.check_code` | 2026-11-05T15:33:05.079968+00:00 | 2026-11-05T15:33:06.346134+00:00 | 1.266165 | ruff, black and mypy; exit 0 |
| `poetry run python -m hostbootstrap.test_all` | 2026-11-05T15:33:05.095227+00:00 | 2026-11-05T15:33:12.924129+00:00 | 7.828902 | 376 cases; 100% coverage; exit 0 |

All four commands verify the same 1165 source/build/document files before and after in both trees.
Python covers all 1585 statements and 460 branches. Cabal holds -Werror. The other 196 production
Haskell modules and all 702 compile-fail fixtures match the baseline. Changed files retain LF endings.

#### Remaining Work

None.

### Sprint 0.5: A covers digest refuses a path that contributes nothing [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/ownership/HostBootstrap/Digest.hs`,
`quality/src/HostBootstrap/Quality/Documentation.hs`,
`quality/test-support/DocValidatorSpec.hs`
**Substrates**: none
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

`measurePathSetDigest` is what every deferred phase's `**Evidence covers**` digest is measured with, and
its contract is that a cited path that cannot be read is a typed `DigestPathUnavailable` refusal naming
the path, never a digest over nothing and never an escaped exception. This sprint makes the directory
branch of `collect` hold that contract and proves every refusal and the drift comparison with fixtures.

#### Deliverables

- A directory named directly in the covers set that contributes no file — empty, or holding only
  `generatedNames` entries such as `__pycache__` — is refused as `DigestPathUnavailable "<path>: directory contributes no files"`, so a
  covers set whose source was deleted cannot keep a stable digest.
- `listDirectory` in the directory branch of `collect` runs under `try`; a listing failure (permission
  denied, or the directory removed between `doesDirectoryExist` and the listing) becomes
  `DigestPathUnavailable (path <> ": " <> firstLine (show err))`, the same shape `readBytes` produces, so
  `measurePathSetDigest` returns `Left` rather than throwing.
- The `generatedNames` filter and the forward-slash normalisation of framed paths are proved by tests.
- The `HostBootstrap.Digest` module header states what the module supplies — the lowercase-hex
  `sha256Hex`, the 8-byte big-endian length prefix `frameWire`, and `measurePathSetDigest`, which
  `DocValidator` measures `**Evidence covers**` sets with — and names `Build.measureSourceDigest` as the
  separate measurement of a build's source context.
- A known-answer case pins `sha256Hex` and `frameWire` to their published values, so every module that
  imports them hashes and frames against a fixed reference.

#### Validation

`DocValidatorSpec`'s `covers digests refuse unavailable paths and detect source drift` case
(`digestCase`) checks missing, empty and generated-only cited paths as typed refusals and as
`checkGateEvidence` violations. Generated cache files and empty descendants leave a real source tree's
digest unchanged. Directory and file citations agree across forward-slash and backslash separators.
Matching evidence passes; changing one source byte reports the recorded and newly measured digests.
The permission probe compares the real kernel's listing result with the digest result and restores
permissions with `bracket`.

"SHA-256 and wire framing match known-answer vectors" (digestVectorCase) pins the SHA-256 digests of the empty string and “abc”, and the eight-byte big-endian length prefix for a two-byte payload.

On 2026-10-26, plain `cabal test all` from `core/` passed all 2,550 core cases on native x86_64
Windows 11 (`DESKTOP-R6BTBVS`), GHC 9.12.4 and Cabal 3.16.1.0. Both new cases passed. This Windows
run does not establish the POSIX permission-denied branch; the fixture keeps the case present and
asserts the actual kernel result on every gate host.

#### Remaining Work

None.

### Sprint 0.6: Every tracked text file has a declared line ending [Done]

**Status**: Done
**Implementation**: `.gitattributes`
**Substrates**: none
**Contracts checked**: `CLAUDE.md`, `AGENTS.md`

#### Objective

`.gitattributes` is the authoritative line-ending policy: LF for all text, CRLF for Windows scripts, and
no dependence on a machine's `core.autocrlf`. The policy holds only where an attribute names an `eol`, so
the default rule names one too.

#### Deliverables

- The default rule reads `* text=auto eol=lf`, so a tracked text file no pattern lists (such as
  `.editorconfig`) checks out LF regardless of `core.autocrlf`, while the `*.bat`, `*.cmd` and `*.ps1`
  rules keep CRLF and the binary rules keep their files untouched.

#### Validation

On 2026-10-26, `git ls-files --eol` audited all 977 tracked files: every text file has an explicit
`eol=lf` or `eol=crlf` attribute, and every tracked non-script text file has `i/lf`. `.editorconfig`
reports `attr/text=auto eol=lf`. The change carries no line-ending churn. `AGENTS.md` and `CLAUDE.md`
already state the authoritative LF policy and need no text change.

The complete host static gate (§ JJ) passed on `DESKTOP-R6BTBVS`, native x86_64 Windows 11
10.0.26300.9457, GHC 9.12.4, Cabal 3.16.1.0, Poetry 2.4.1, Python 3.14.7:

- `cabal test all` from `core/`: 2,550 core cases passed (387.19 seconds).
- `cabal test all` from `demo/`: 164 consumer cases passed (5.76 seconds) and the included 2,550 core
  cases passed (361.31 seconds). Both Cabal legs compile the provider-live component, which reports its
  declared unrequested-lane `Unsupported`; these runs establish no live provider acceptance.
- `poetry run python -m hostbootstrap.check_code`: Ruff, Black and strict mypy passed.
- `poetry run python -m hostbootstrap.test_all`: 251 cases passed (5.30 seconds).

The initial demo attempt stopped while printing a test title containing `§` through the command
console's CP437 encoding. The successful full demo command initializes that console with `chcp 65001`
and restores its original code page afterward; no case or assertion is removed. The demo driver's own
locale obligation is unchanged.

#### Remaining Work

None.

### Sprint 0.7: Standalone governance package [Done]

**Status**: Done
**Implementation**: `quality/cabal.project`, `quality/hostbootstrap-quality.cabal`,
`quality/app/Main.hs`, `quality/src/HostBootstrap/Quality/Documentation.hs`,
`quality/src/HostBootstrap/Quality/Digest.hs`, `quality/test/Main.hs`,
`quality/test-support/DocValidatorSpec.hs`
**Substrates**: none (static)
**Contracts checked**: [documentation standard](../documents/documentation_standards.md), [plan standard](development_plan_standards.md).

#### Objective

Build the quality package with its own Cabal project, explicit project-root argument and independently installable documentation component. Separate portable Markdown/plan rules from foundation source adapters.

#### Deliverables

A Cabal library, docs executable and governance-controls test component in the standalone quality workspace. Both entries accept an explicit checkout root and work offline on a prepared toolchain.

#### Validation

On 2026-12-14, native Ubuntu 24.04.5 x86_64 on matt-caledon-desktop with GHC 9.12.4 and Cabal
3.16.1.0 ran the standalone docs command against the authored checkout. An offline build in a
temporary prefix also passed the same command with only the quality workspace and governance files.

The governance-controls sweep passed 39 cases and found two missing linked configuration files in
the prefix fixture. After both files were included, the exact “the authored foundation and clean
prefix agree” case passed in 30.53 seconds, including its unbuildable-later-component control.
The same sweep passed “a consumer prefix ignores an unbuildable later component” and “a missing
root is refused with a useful diagnostic”. The temporary checkouts were removed. The core ownership
component also built successfully against the shared digest library.

#### Remaining Work

None.

### Sprint 0.8: Policy release and authored project scopes [Done]

**Status**: Done
**Implementation**: `quality/profile.yaml`, `quality/policy/`, `quality/hostbootstrap-quality.cabal`,
`quality/src/HostBootstrap/Quality/Policy.hs`, `quality/src/HostBootstrap/Quality/Documentation.hs`,
`quality/test/Main.hs`
**Substrates**: none (static)
**Contracts checked**: [documentation standard](../documents/documentation_standards.md), [plan standard](development_plan_standards.md).

#### Objective

Package the two standards, schema, rule IDs and controls under one immutable release. Provide a foundation profile, bounded target claims and local strengthening.

#### Deliverables

A closed policy schema, one authoritative version declaration, packaged standards, a foundation profile and an example consumer profile that adds a local rule.

#### Validation

On 2026-12-14, the standalone documentation command passed offline against the foundation on
Ubuntu 24.04.5 x86_64 with GHC 9.12.4 and Cabal 3.16.1.0. The exact clean-prefix case passed, including
the bad later package. The eight selected consumer and project-profile cases passed offline. They
include refusal of an unknown release, an unknown rule, a weakening key, an empty topic ID, a missing
owner and a duplicate key. The control also observed the consumer's additive rule refusing a missing
validation section. Cabal's package check reported no errors or warnings.

#### Remaining Work

None.

### Sprint 0.8a: Markdown and governed metadata [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Markdown.hs`,
`quality/src/HostBootstrap/Quality/Documentation.hs`, `quality/test-support/DocValidatorSpec.hs`
**Substrates**: none (static)
**Contracts checked**: [documentation standard](../documents/documentation_standards.md).

#### Objective

Validate rendered Markdown references and heading anchors and enforce governed metadata values.

#### Deliverables

CommonMark link and heading discovery, a rule for duplicate-heading anchors, and metadata checks
that enforce the defined status vocabulary.

#### Validation

On 2026-12-14 on Ubuntu 24.04.5 x86_64 with GHC 9.12.4 and Cabal 3.16.1.0, three selected
governance-controls cases passed offline in 62.21 seconds. They compared the authored foundation with
the clean and broken-later-component prefixes, accepted a CommonMark reference to a duplicate
heading in a GFM table, refused the missing anchor and wrong-case path, and checked the opening
metadata's value and field order. The first attempt was stopped while repeatedly parsing link targets
under a noncanonical root. The passing run canonicalized the root and reused the parsed pages.

#### Remaining Work

None.

### Sprint 0.9: Closure fields and gate identity [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/GateScope.hs`,
`quality/src/HostBootstrap/Quality/Digest.hs`, `quality/src/HostBootstrap/Quality/Documentation.hs`,
`quality/test/ScopeSpec.hs`
**Substrates**: none (static)
**Contracts checked**: [documentation standard](../documents/documentation_standards.md), [plan standard](development_plan_standards.md).

#### Objective

Classify the normative plan, typed closure fields and implementation claims separately. Verify the complete suite and normalize only declared progress fields for semantic gate identity.

#### Deliverables

A parser for phase input manifests and a canonical serialization of gate selectors, policy, ownership and oracles. Hash the resolved source bytes. Validate status transitions and receipts independently of this projection.

#### Validation

On 2026-12-14 on Ubuntu 24.04.5 x86_64 with GHC 9.12.4 and Cabal 3.16.1.0, all eight selected
identity and digest cases passed offline. “Closure records preserve candidate identity” exercised
changes to status, sprint evidence, remaining work and the status table. The scoped controls
expired evidence on selector, oracle and untracked-source edits, refused a different owner,
checked malformed Active evidence, and distinguished canonical YAML fields from formatting.
The fixtures ran with no product build or live receipts. The first sweep found that the title
ended the phase-header projection before its progress fields, and the exact failing case passed
after the projection started the body at a level-two or deeper heading.

#### Remaining Work

None.

### Sprint 0.10: Documentation adequacy and release qualification [Done]

**Status**: Done
**Implementation**: `quality/policy/control-inventory.tsv`, `quality/test/QualificationSpec.hs`,
`quality/test-support/DocValidatorSpec.hs`, `quality/app/Main.hs`,
`quality/src/HostBootstrap/Quality/Documentation.hs`
**Substrates**: none (static)
**Contracts checked**: [documentation standard](../documents/documentation_standards.md), [plan standard](development_plan_standards.md).

#### Objective

Ship one accepting and one deliberately broken fixture per mechanical rule and a bounded governance-local means of testing one compiled mutation.

#### Deliverables

A rule-to-fixture inventory and one reproducible, buildable mutation of the dependency check, with an oracle that distinguishes that mutation from a broken toolchain.
The release also exposes its scope measurement through the standalone command so phase owners can
measure their inputs before and after exercising a gate.

#### Validation

On 2026-12-14 on matt-caledon-desktop, native Ubuntu 24.04.5 x86_64 with GHC 9.12.4 and
Cabal 3.16.1.0, both declared gate legs passed on quality policy 0.1.0.0. All 60 governance controls
passed in 129.71 seconds. The inventory resolved every rule's accepting and refusing case.
The dependency control passed on the healthy executable. A scratch build that changed the
forward-dependency predicate produced a different executable and failed the designated
`plan.dependency-order` assertion, with one executed case and one expected failure. The scratch
candidates and prefix fixtures were removed.

The same host replayed the standalone documentation gate after the shared-source controls and the core
fixture were added to the workspace. All 62 governance controls passed in 117.34 seconds, including
the isolated foundation and the compiled forward-dependency mutation.

The original run's quality package sources and project profile had the path-framed SHA-256
367903cf5d05f072e003a959d16aa7d4198b5c9b0d96b80c22f5d45a3f9121a2. The standalone source
distribution also built and installed offline with a prepared store, and the installed command
passed the foundation documentation check. The inherited core documentation conformance entry
passed against the checkout.

#### Remaining Work

None.

### Sprint 0.11: One phase needs at most one machine [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Documentation.hs`,
`quality/src/HostBootstrap/Quality/Policy.hs`, `quality/test-support/DocValidatorSpec.hs`,
`quality/policy/control-inventory.tsv`, `documents/documentation_standards.md`,
`quality/policy/development_plan.md`
**Substrates**: none
**Contracts checked**: [development plan standards](development_plan_standards.md),
[documentation standard](../documents/documentation_standards.md)

#### Objective

The standards (§ A, § C, § II) hold that a phase's gate requires at most one gate hardware set, so no phase is
interrupted by a change of machine. Two things in a phase document carry that rule: its `**Substrates**` declarations
and the gate hardware its `**Gate**` field names. `checkSubstrateBudget` reads every `**Substrates**` declaration but
counts the non-baseline substrates of each declaration alone. A phase whose header is baseline and one of whose sprints
declares `windows` therefore passes it, and so does a phase that declares `apple-silicon` in its header and `nvidia`
in a sprint. Nothing reads the closed set of gate hardware in a `**Gate**` field either, so a gate that names two
machines passes as well. This sprint makes the substrate budget a property of the whole phase document and reads the
gate hardware of each header. Both checks read declarations only: the dated narrative of a Done sprint is history and
is not read for machine names.

#### Deliverables

- `checkSubstrateBudget` collects the non-baseline substrate tokens across a phase's header and every sprint, and
  refuses a phase document that names more than one distinct token.
- A phase whose header declares `linux-cpu`, `none`, or `none (static)` is refused when any of its sprints declares
  `apple-silicon`, `nvidia`, or `windows`.
- A phase whose header declares a non-baseline substrate is refused when a sprint declares a different non-baseline
  substrate.
- A check over each phase header's `**Gate**` field refuses a gate that names more than one of the tokens `macos/arm`,
  `linux/cuda` and `windows/cuda`, and refuses a phase declaring `apple-silicon`, `nvidia` or `windows` whose gate names
  a token other than the one that substrate implies (`macos/arm`, `linux/cuda` and `windows/cuda` respectively).
- The field-reading case of `DocValidatorSpec` gains one fixture per refusal, for the budget and for the gate hardware,
  and one that passes, with a header, sprints and gate that agree. Each fixture is written in the wrapped prose form the
  plan uses.
- The `checkSubstrateBudget` row of `documents/documentation_standards.md`, the row for the gate hardware check, and the
  common development plan policy in `quality/policy/development_plan.md` state the rules.

#### Validation

Run this phase's declared gate: the documentation runner over the repository and `cabal test governance-controls`
from `quality/`, including the new fixtures. Require that no phase document in the repository is refused. The plan as
it stands satisfies both rules: no baseline-headed phase declares a non-baseline sprint, the gates of Phases 15 and 23
name `linux/cuda` alone, and the gates of Phases 26, 27 and 28 name their own hardware alone.

On 2026-12-17 on matt-caledon-desktop, native Ubuntu 24.04.5 x86_64 with GHC 9.12.4 and Cabal 3.16.1.0, both
declared gate legs passed. `checkSubstrateBudget` now counts the non-baseline substrates over the header and every
sprint of a phase document, and refuses a baseline header (`linux-cpu`, `none`, `none (static)`) over a sprint
declaring `apple-silicon`, `nvidia` or `windows`. The new `checkGateHardware` (rule `plan.gate-hardware`, registered in
`Policy.hs` and in `control-inventory.tsv`) reads each phase header's joined `**Gate**` field and refuses a gate naming
more than one of `macos/arm`, `linux/cuda` and `windows/cuda`, and refuses a phase declaring `apple-silicon`, `nvidia`
or `windows` whose gate names another set. The gate-hardware case of the governance fixtures carries the fixtures in the wrapped prose form the plan
uses: an agreeing header, sprints and gate (accepted), a baseline header over a `windows` sprint, `none` and
`none (static)` headers over an `nvidia` sprint, an `apple-silicon` header over an `nvidia` sprint, a gate naming
`linux/cuda` and `windows/cuda`, a `windows` phase whose gate names `linux/cuda` (each refused), and a baseline
phase naming `linux/cuda` once while a sprint's dated prose names other machines (accepted). The documentation runner
reported that no phase document in the repository is refused. All 63 governance controls passed in 106.64 seconds,
including the isolated foundation and the compiled forward-dependency mutation.

The first run of the controls failed 1 of 63 at the clean-prefix case, as it already did on a pristine export of `HEAD`
before this sprint: `documents/engineering/web_service_testing.md` linked
`../../quality/routed-service/inventory.json`, which the case's prefix deliberately omits. The page now spells the
path as code rather than as a link, keeping `documents/` self-contained, and the controls then passed 63 of 63.

The readability checker of the standalone quality package then refused four Hard findings in this sprint's new check and
fixtures (expression depth and one oversized callback), so both were split into named bindings. The gate was run once more on
that final tree on 2026-12-18: the documentation runner passed over the repository and all 63 governance controls passed in 115.91
seconds.

#### Remaining Work

None.

## Recorded runs

These dated rows record earlier commands and the scope they exercised.

**Gate evidence**: 2026-11-05 ; hostbootstrap-linux, Ubuntu 24.04.5 x86_64 under WSL2, UID 1000, GHC 9.12.4, Cabal 3.16.1.0 ; `cabal test all` from `core/` ; pass ; covers in-gate

## Remaining Work

None.

## Documentation Requirements

**Architecture contracts:**
- The complete `documents/` tree, its taxonomy and canonical-home map, including the release, migration,
  source policy, service journeys, native platform contracts, operational guidance and evidence standard.

**Engineering contracts:**
- `documents/documentation_standards.md` — the metadata block, taxonomy, and validator contract.

**Cross-references to verify:**
- `README.md`, `AGENTS.md`, and `CLAUDE.md` point at the canonical governance homes.
- `DEVELOPMENT_PLAN/README.md` and `00-overview.md` defer doctrine to
  [development_plan_standards.md](development_plan_standards.md).
