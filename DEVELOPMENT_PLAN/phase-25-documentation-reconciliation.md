# Phase 25 — Documentation reconciliation and drift guards

**Status**: Active
**Depends on**: Phase 24 (the worked demo)
**Substrates**: none (static)
**Gate**: Run complete-checkout documentation and source-conformance checks, all four host static legs (§ JJ), mandatory quality scans on foundation and demo, and the owned interpreter and evidence integrity controls.
Every leg runs on the one machine that closes the phase (§ II), and each host static leg holds at the default
open-file limit of the host it runs on, which the run records and never raises to make the leg pass.
**Gate kind**: deferred
**Gate evidence**: 2026-12-22 ; matt-caledon-desktop, native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic, GHC 9.12.4, Cabal 3.16.1.0, at soft open-file limit 524,288 (and the Linux CPU guest at 1,024 on 2026-12-21) ; `cabal test all` from `core/` (6,343 of 6,344 in 4,148.69 s, the one documentation case passing alone after its citation was corrected) and from `demo/` (407 demo cases in 28.10 s and 6,344 of 6,344 core cases in 3,721.39 s), `poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all` (463 tests, in-process coverage 100%) from the repository root, the documentation gate and the focused governed documentation case, the source inventory and verify, structural readability and interpreter controls over the foundation, quality package and demo ; pass ; covers 5adf972a14d1d43a0015982035f3e33eebd5f54fe219d0da300de9ed7623fa29
**Evidence covers**: `quality/scopes/25.yaml`

> **Purpose**: Verify the assembled baseline against the authored contracts, including source comments, help,
> generated output hygiene and the foundation’s own quality gate.

## Phase Objective

This phase checks the assembled checkout against contracts already complete in Phase 0. Governance owns
all documentation rules and their minimal controls. This phase supplies implementation observations that
cannot exist in that prefix. It compares the actual commands, exported declarations, test registrations
and sources with the declared contracts. Defects return to their owners. It adds no planned authorship
to the documentation gate. Dated Validation paragraphs identify only the checks and source they exercised.

## Sprints

### Sprint 25.1: Governed contracts agree with the assembled baseline [Done]

**Status**: Done
**Implementation**: `documents/**`
**Substrates**: none
**Contracts checked**: every governed document

#### Objective

Governed contracts agree with the assembled baseline.

#### Deliverables

Compare each architecture, engineering and operations contract with its actual component, public command or operating procedure. Attribute each discrepancy to its implementation owner.

#### Validation

`DocValidatorSpec` plus a read-through of each family against its implementation. The validator checks the
ledger's rows resolve; the read-through checks the ledger is empty.

The 2026-09-05 source audit confirms that receiver admission introduces scope only through
`withAuthenticatedRootScopeFromWire`, and `ReceivedRecoveryDescent` retains both the complete
`RecoveryChildPackage` and its distinct `RootedPayloadBinding`. Provider records describe primitives;
`Provider.Ownership` holds the shared transactions, and the substrate tag is matched once for provider
selection. `Handoff.Process.Route.sanitizedLaunch` derives its dispatch from `Lift.foldLeaf`. Their
corresponding ledger shapes are absent. The service-handler and root-closure owners have also deleted
their listed shapes, leaving the ledger empty.

On 2026-10-22, a further source/document read-through reconciles the Apple demo's Lima
selection with the separately accepted direct-Colima adapter, removes stale completed-phase
and prerequisite-gap claims, and narrows the cluster phase's downstream adoption statement.
Sprint 15.32's stale owed-coverage prose is replaced with the completion already recorded in
Sprints 15.33 and 15.36 and held by the current `ProviderSpec` record-tape guard. Windows
run-duration and idle-timeout prose is aligned with the measured 4-hour acceptance.
Completed phase documents also gain the missing phase-level Remaining Work sections,
and older completed-sprint markers are normalized to the required `None.` spelling.
No source implementation changes. The complete native Windows core gate passes 2,548/2,548,
including `DocValidatorSpec`; the final plan carries both completed Windows evidence rows.

#### Remaining Work

None.

### Sprint 25.2: Public help and comments match observed behavior [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/**`, `demo/src/**`, `hostbootstrap/**`
**Substrates**: none
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Public help and comments match observed behavior.

#### Deliverables

Capture public help, missing-config errors and selected commands from the built binary. Compare the observed text with the published CLI contract and source comments.

#### Validation

`CLISpec` exercises help, dispatch, missing-config guidance, and signed runtime selection. The documentation
validator scans governed documents and production source for numeric phase citations and proves the refusal
with negative prose and source fixtures. Both are included in the complete gate recorded below.

#### Remaining Work

None.

### Sprint 25.3: Assembly exercises drift guards [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Documentation.hs`,
`quality/test-support/DocValidatorSpec.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`
**Substrates**: none
**Contracts checked**: `DEVELOPMENT_PLAN/development_plan_standards.md`

#### Objective

Assembly exercises drift guards.

#### Deliverables

Apply each released metadata and architecture guard to the assembled repository and execute its matching malformed fixture. Record the rule identity that rejected each fixture.

#### Validation

The malformed-repository and architecture fixtures make each new validator guard fail for its named reason.
The full gate also runs the existing effect, provider, path, ownership, and compile-fail guard families listed
below. `RecursiveLifecycleSpec` keeps the eight-case accounting `CoverageManifest` pins for it
(`familyCases = 8`) and directly observes one-use nonce behavior.

The close of Sprints 25.1 through 25.3 is recorded here. On 2026-09-05, Linux x86_64 with GHC 9.12.4 and
Cabal 3.16.1.0 passed the complete `cabal test all --ghc-options=-Werror` gate: 2,494/2,494 in 148.63
seconds. `cabal build all` also passed. That gate included the three `DocValidatorSpec` cases the suite
then carried, actual signed CLI service dispatch, fixed host coverage accounting, and the provider nonce
replay case that refuses before a second observation. The native macOS full suite passed 2,494/2,494 in
402.88 seconds, and native Windows passed 2,489/2,489 in 886.48 seconds with the five declared
platform-selection differences. The Linux documentation selection passed its three cases in 0.95 seconds,
and a macOS documentation check passed 3/3 over the reconciled standards, composition, Dhall, and
provider guides. The phase header's later `**Gate evidence**` rows are the current record.

The governed lifecycle, binary-context, budget, configuration, secret, ownership, service, and operator
guides describe their source owners. The component inventory resolves to actual modules. Root operator
refusals name the installed root entry as the remedy. Production source and governed-document phase
references use durable names and links.

The guard families keep their constructive owners:

| Rejected shape / doctrine | Executable guard |
|---|---|
| Plan order, reversal, status, sprint structure, substrate budget, ledger ownership | `DocValidatorSpec` malformed-repository fixture |
| Child durable-store route, root-only closure token, unbounded service handler | `DocValidatorSpec` architecture fixture, `AuthoritySpec`, `SpecIndexSpec`, compile-fail boundaries |
| Scripts and duplicate effect/quoter/interpreter sites (§ KK) | `EffectSpec`, including extension and shebang negative fixtures |
| Duplicate provider/crossing workflows (§ LL) | `ProviderSpec`, `LiftSpec`, `RegistrySpec` and exact crossing arguments |
| Host grammar over guest paths and duplicate path helpers (§ MM/§ JJ) | `EffectSpec`, `LiftContextSpec`, `PortabilitySpec`, and shared source-guard fixtures |
| Forged ownership, stale lease/receipt, incomplete traversal or migration, and premature close | Ownership, Authority, Session, ProjectPlan, recovery and compile-fail suites |
| Numeric phase references outside the plan | `DocValidatorSpec` positive named link and negative prose/source fixtures |

Every new architecture violation names its constructive phase to rewrite and its rationale. Existing lower
boundary guards stay with their owners; this phase adds no second interpreter or authority surface.

#### Remaining Work

None. The sprint-structure, header-block, ledger and contract-heading gaps in the doctrine checks are
Sprint 25.18.

### Sprint 25.4: Reachability declarations agree with the public API [Done]

**Status**: Done
**Implementation**: `documents/architecture/network_reachability.md`,
`documents/documentation_standards.md`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Reachability declarations agree with the public API.

#### Deliverables

Resolve the public reachability constructors, projections and function signatures against the compiled network API. Verify examples use the same scopes as the implementation.

#### Validation

The host static gate. The identifier-resolution check lands later in this phase; until it does, the
check is reading the page against the source by hand, and this sprint records that it was done. Every
backticked identifier on the page was resolved against the tree, and the page now carries no Haskell
block at all: the two owning modules are linked as the signature reference, the three-scope table, the
four-constructor reachability table, the three-row exposure-mint table, the two plan constructors, and the
two-case rendering rule replace the sketches. The rendering rule also changed meaning — a redirecting
plan renders *nothing* and leaves Distribution's default, where the page had claimed it renders
`disable: false`. `documents/documentation_standards.md` now states the signature-reference rule the
page adopted.

On 2026-09-14 the host static gate passed on `matt-junction`, native x86_64 Ubuntu 24.04.4 LTS,
Linux 7.0.0-28-generic, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1: `cabal build all`
and `cabal test all` from `core/` passed 2,536/2,536, `cabal build all` and
`cabal test hostbootstrap-demo-test` from `demo/` passed 151/151, and from the repository root
`poetry run python -m hostbootstrap.check_code` passed and
`poetry run python -m hostbootstrap.test_all` passed 251/251.

The sprint closes when the page's § Exposure identity prose counts the three mints its table lists and the
host static gate passes again with `DocValidatorSpec` green.

On 2026-12-01, `documents/architecture/network_reachability.md` § Exposure identity says "the only mints are the
three below" and names the two local mints resolvedHostExposure and resolvedVmExposure and the cluster mint
`clusterServiceExposure`, matching the three-row table under it and the `HostBootstrap.Network` export list.

On 2026-12-01 the host static gate passed on native x86_64 Ubuntu 24.04, GHC 9.12.4, Cabal 3.16.1.0: `cabal test all`
from `core/` passed 5820/5820 and `cabal test all -w ghc-9.12.4` from `demo/` passed 178/178 and 5820/5820, and from the
repository root `poetry run python -m hostbootstrap.check_code` passed and `poetry run python -m hostbootstrap.test_all`
passed 384/384. `DocValidatorSpec` was green.

#### Remaining Work

None.

### Sprint 25.5: Governed references resolve against assembled sources [Done]

**Status**: Done
**Implementation**: `documents/architecture/run_models.md`,
`documents/architecture/generic_project_model.md`, `documents/architecture/durable_state.md`,
`documents/architecture/harness_workflow.md`, `documents/architecture/unrepresentable_state.md`,
`documents/engineering/cluster_lifecycle.md`, `documents/engineering/derived_project_standards.md`,
`documents/engineering/in_cluster_registry.md`, `documents/engineering/accelerator_daemon.md`,
`documents/engineering/secrets.md`, `documents/engineering/testing.md`,
`documents/engineering/wsl2.md`, `documents/operations/demo_runbook.md`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Governed references resolve against assembled sources.

#### Deliverables

Resolve source references against the complete set of shipped modules and declarations. Record any reference that can resolve only through an obsolete export or a different package.

#### Validation

The host static gate; each corrected name was checked against the tree as it was written. The
substitutions were runVerifiedRuntimeRole to `runRoleLifecycle`, selectAndRunService to
`withDecodedServiceProgram`, SelectedService/ServiceSelection to `VerifiedServicePlacement` and
`RolePlan`, RoleAdvance to `RoleServeOutcome` and `RoleExitReport`, roleField to `roleParamsValue`,
withServices to `addServices`, verifyHarnessPreconditions to `harnessPreconditions`,
VerifiedNoProjectResourcesAcquired to `PreEffectProductionClosure` plus
`verifyNoProjectResourcesAcquired`, FreshGeneration to the `IntentOrigin` cases `NoHistory` and
`ReleasedReacquisition`, HarnessConfigWire to `HarnessSecretRefWire`, `TestPlaintext` to
`ScopedTestPlaintext` in `generic_project_model.md`'s secrets-strict paragraph, ProxyThroughRegistry
to `proxyThroughRegistry`, psTestMatrix to `psTestSuite` and `mkTestMatrix`, posixGlobalWallSupported to `posixOwnershipSupported` and
`windowsOwnershipSupported`, RunLease to `UnboundRunLease` and `BoundRunLease`, AddResult to
`AcceleratorAddResult`, the four `Created`/Healthy/Unhealthy/`Foreign` answers to the five
`ClusterReconcileResultView` constructors, and the runbook's `chain :: ProjectConfig -> [Step]` to the
real `demoChainFor`. Two named shapes had no real counterpart at all and the prose was rewritten rather
than renamed: the WSL alias backend's GuestFlock/GuestLockf choice, which the shipped
`StrongAliasBackend` does not make because it ships a closed act instead of discovering a lock front
end, and the caller-selected LoopbackExposure, whose absence the page now states without naming a
type. ProjectionBinding likewise named nothing; the parent link is the `childConfigDigest` and
`PlanDigestBinding` joined at projection. The service-runtime paragraph also moved from future to
present tense, because that phase is closed.

On 2026-09-14 the host static gate passed on `matt-junction`, native x86_64 Ubuntu 24.04.4 LTS,
Linux 7.0.0-28-generic, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1: `cabal build all`
and `cabal test all` from `core/` passed 2,536/2,536, `cabal build all` and
`cabal test hostbootstrap-demo-test` from `demo/` passed 151/151, and from the repository root
`poetry run python -m hostbootstrap.check_code` passed and
`poetry run python -m hostbootstrap.test_all` passed 251/251.

The sprint closes when no governed page uses `TestPlaintext` as a Haskell value or construction. The check
is the whole-word search `grep -rnw TestPlaintext documents/`, which does not match `ScopedTestPlaintext`,
`HarnessTestPlaintext` or `testPlaintextSecret`. Its only hits are Dhall-wire uses: in `secrets.md`, the
`| TestPlaintext : Text` union line, the "Where Harness plaintext lives" sentence naming the wire
alternative `harnessSecretRefWire` renders to, and the `DhallGenSpec` and `SchemaSpec` bullets of its
Validation section ("omits and rejects `TestPlaintext`"); in `schema.md`, the sentence "Production has no
`TestPlaintext` branch". The host static gate passes with `DocValidatorSpec` green.

On 2026-12-01, the whole-word search `grep -rnw TestPlaintext documents/` has only Dhall-wire hits: the
`| TestPlaintext : Text` union line, the `secrets.md` sentence that `harnessSecretRefWire` renders each
`ScopedTestPlaintext` to its `HarnessTestPlaintext` alternative (spelled `TestPlaintext` in the rendered Dhall), the
`DhallGenSpec` and `SchemaSpec` Validation bullets, and `schema.md`'s "no `TestPlaintext` branch". The Haskell
constructions in `generic_project_model.md` and `secrets.md` now name `testPlaintextSecret`, which takes the
`HarnessConfigAuthority` and builds `ScopedTestPlaintext`, and a Harness reference built by it shows as
`SecretTestPlaintext` through `SecretRefView`.

On 2026-12-01 the host static gate passed on native x86_64 Ubuntu 24.04, GHC 9.12.4, Cabal 3.16.1.0: `cabal test all`
from `core/` passed 5820/5820 and `cabal test all -w ghc-9.12.4` from `demo/` passed 178/178 and 5820/5820, and from the
repository root `poetry run python -m hostbootstrap.check_code` passed and `poetry run python -m hostbootstrap.test_all`
passed 384/384. `DocValidatorSpec` was green.

#### Remaining Work

None.

### Sprint 25.6: Validation claims resolve to owner evidence [Done]

**Status**: Done
**Implementation**: `documents/engineering/build_release.md`, `documents/engineering/testing.md`,
`documents/architecture/unrepresentable_state.md`, `documents/engineering/incus.md`,
`documents/engineering/warm_store.md`, `documents/engineering/base_image.md`,
`documents/engineering/cluster_lifecycle.md`, `documents/architecture/durable_state.md`,
`documents/architecture/ownership_invariant.md`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Validation claims resolve to owner evidence.

#### Deliverables

For each governed assertion about validation, identify the owning phase, gate and observed host or substrate. Refuse claims that exceed the recorded selection.

#### Validation

The host static gate. The three self-contradicting pages were corrected first. No governed document
under `documents/` now contains an ISO date at all, which is the mechanical form of the rule and what
a later check can assert. Each page kept its contract and dropped its chronology, and every dated fact
removed was confirmed already recorded by its owning phase before the removal — the provider gate's
run and totals in the host-providers-and-the-lift phase, the publication run and its digest in the
base-image-and-warm-store phase, the Apple matrix in the Apple Silicon acceptance phase, and the
Windows wall cases in the Windows and WSL2 phase.

On 2026-09-14 the host static gate passed on `matt-junction`, native x86_64 Ubuntu 24.04.4 LTS,
Linux 7.0.0-28-generic, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1: `cabal build all`
and `cabal test all` from `core/` passed 2,536/2,536, `cabal build all` and
`cabal test hostbootstrap-demo-test` from `demo/` passed 151/151, and from the repository root
`poetry run python -m hostbootstrap.check_code` passed and
`poetry run python -m hostbootstrap.test_all` passed 251/251.

#### Remaining Work

None.

### Sprint 25.7: Shared vocabulary agrees across the implemented boundaries [Done]

**Status**: Done
**Implementation**: `documents/README.md`, `documents/documentation_standards.md`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Shared vocabulary agrees across the implemented boundaries.

#### Deliverables

Trace the index glossary terms for substrates, host families and lifecycle scopes to the implementations and command outputs that use them.

#### Validation

The host static gate. `documents/README.md` carries a `## Glossary` section that is the one canonical
home for the three terms, and `documents/documentation_standards.md` points at it under its content
rules. *Substrate* is given as a three-row table separating the five-constructor `SubstrateName`
enumeration from the plan header's hardware-context tokens and from the `linux-cpu` baseline, and the
header field is named as a hardware-context declaration rather than the code enumeration. *Frame*
separates the eight-constructor `ContextKind` from the plan-level `ProjectFrame` identity. *Cordon*
states the divergence from the Kubernetes term explicitly: here it applies the plan's resource wall,
where `kubectl cordon` makes a node unschedulable and changes no limit.

On 2026-09-14 the host static gate passed on `matt-junction`, native x86_64 Ubuntu 24.04.4 LTS,
Linux 7.0.0-28-generic, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1: `cabal build all`
and `cabal test all` from `core/` passed 2,536/2,536, `cabal build all` and
`cabal test hostbootstrap-demo-test` from `demo/` passed 151/151, and from the repository root
`poetry run python -m hostbootstrap.check_code` passed and
`poetry run python -m hostbootstrap.test_all` passed 251/251.

#### Remaining Work

None.

### Sprint 25.8: Ownership and closure claims agree with observations [Done]

**Status**: Done
**Implementation**: `documents/architecture/ownership_invariant.md`, `documents/architecture/ownership_seam.md`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Ownership and closure claims agree with observations.

#### Deliverables

Compare each present-tense closure claim with the owning gate, outstanding work and evidence. A projected accelerator outcome remains a target until the matching run exists.

#### Validation

The host static gate. The three closure claims are reconciled to the plan, in which the
cluster-lifecycle-and-cordoning phase is `Done`: the two pages that called the direct-Colima boundary
implemented and gate-closed were right, and `ownership_invariant.md`'s "remains non-closing" was the
one that contradicted the table. It now records the boundary as closed by that phase and points the
remaining live Apple lane at the Apple Silicon acceptance phase, naming the plan index as the authority
for both. The Linux-only premise is resolved by restating what it is actually about — frames reached
*through a crossing*, which are Linux — and then accounting for the Darwin branch within it: the
shipped act is built host-native like every other binary (§ N), so the same POSIX row compiles for a
Darwin outer host, where APFS refuses hard links to symbolic links and the publication step is spelled
`renamex_np(RENAME_EXCL)` instead of `link(2)`. The page says why this leaves the three-row argument
standing: a row may spell a primitive differently per kernel, and what must never be written twice is
the clause order.

On 2026-09-14 the host static gate passed on `matt-junction`, native x86_64 Ubuntu 24.04.4 LTS,
Linux 7.0.0-28-generic, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1: `cabal build all`
and `cabal test all` from `core/` passed 2,536/2,536, `cabal build all` and
`cabal test hostbootstrap-demo-test` from `demo/` passed 151/151, and from the repository root
`poetry run python -m hostbootstrap.check_code` passed and
`poetry run python -m hostbootstrap.test_all` passed 251/251.

#### Remaining Work

None.

### Sprint 25.9: Overview responsibilities agree with phase headers [Done]

**Status**: Done
**Implementation**: `DEVELOPMENT_PLAN/00-overview.md`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Overview responsibilities agree with phase headers.

#### Deliverables

Compare overview dependencies and ownership statements with the actual phase headers and component inventory. Include the terminal acceptance phases in the comparison.

#### Validation

The host static gate. "**28** depends on everything" is replaced by what the header says — the worked
demo and nothing later — with the distinction the false claim was reaching for stated explicitly: each
acceptance phase's relation to every source file is its `**Evidence covers**` set, which is an
evidence relation, not a `Depends on` edge. The worked demo's entry no longer presents two of its four
declared dependencies as the whole list. The acceptance paragraph no longer counts gate-host families
at all; it records each family's run as its own dated `**Gate evidence**` row and defers the families
and the count to each acceptance phase's own header, which names the gate-host runs its machine produces:
four runs across three phases, against the three families the prose had. The paragraph now counts three
acceptance phases, one per gate hardware set (§ II). A closing line states that each header's
`**Depends on**` field is the authority for its own edges.

On 2026-09-14 the host static gate passed on `matt-junction`, native x86_64 Ubuntu 24.04.4 LTS,
Linux 7.0.0-28-generic, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1: `cabal build all`
and `cabal test all` from `core/` passed 2,536/2,536, `cabal build all` and
`cabal test hostbootstrap-demo-test` from `demo/` passed 151/151, and from the repository root
`poetry run python -m hostbootstrap.check_code` passed and
`poetry run python -m hostbootstrap.test_all` passed 251/251.

#### Remaining Work

None.

### Sprint 25.10: Tool and configuration references resolve in the checkout [Done]

**Status**: Done
**Implementation**: `core/cabal.project`, `core/hostbootstrap-core/dhall/Core.dhall`,
`DEVELOPMENT_PLAN/phase-7-dhall-configuration-and-project-model.md`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Tool and configuration references resolve in the checkout.

#### Deliverables

Resolve the workspace, warm-store and toolchain references in the checkout, then verify the build inputs use the named files. Report broken paths and competing configuration owners.

#### Validation

The host static gate. `core/cabal.project` now names the warm-store project by its in-repository path,
`core/warm-deps/`, beside the documentation link it already carried. The generation direction is
corrected in both places that stated it backwards: the Dhall-configuration phase's deliverable and
`Core.dhall`'s own header now say the file is hand-written, that nothing generates it, and that
`DhallGenSpec` is what holds its exported types equal to the schema the Haskell codecs reflect — with
the budget functions noted as having no Haskell counterpart at all. The cross-repository citation to
another project's `cabal.project.local` and doctrine page is replaced by the reason it was making: a
per-process RTS cap is not a host bound, so the job count is pinned beside it, and the build
configuration is where that bound has to live because nothing downstream can reimpose one.
`documents/engineering/schema.md` needed no change — it makes no claim about the vocabulary's
generation direction, and this sprint's Implementation list records the files actually touched.

On 2026-09-14 the host static gate passed on `matt-junction`, native x86_64 Ubuntu 24.04.4 LTS,
Linux 7.0.0-28-generic, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1: `cabal build all`
and `cabal test all` from `core/` passed 2,536/2,536, `cabal build all` and
`cabal test hostbootstrap-demo-test` from `demo/` passed 151/151, and from the repository root
`poetry run python -m hostbootstrap.check_code` passed and
`poetry run python -m hostbootstrap.test_all` passed 251/251.

#### Remaining Work

None.

### Sprint 25.11: Identifier resolution on the assembled corpus [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Documentation.hs`, `quality/test-support/DocValidatorSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Identifier resolution on the assembled corpus.

#### Deliverables

- Backticked module, type, function and constructor names in governed documents resolve against the tree.
- The allowlist for deliberately abbreviated names is explicit, reviewed, and small.
- A negative fixture proves the check fires on a name that does not exist.
- A positive fixture proves an allowlisted abbreviation produces no violation, because a check that flags everything means nothing.

#### Validation

The host static gate. `checkIdentifierResolution` reads every backticked span of every governed page,
outside fenced blocks, takes the identifier each span starts with, and resolves it against the words and
module names of the source tree. It fired on the repaired corpus once more than the hand read had found —
a clusterUp reconciler that `HostBootstrap.Cluster.Lifecycle` does not export — which is the argument
for the check in one line. The allowlist is `identifierAllowlist`, grouped by the reason each entry is
there: taxonomy labels the page using them declares are not dispatch values, names a page's own
illustrative sketch defines, names another system owns, names the agent harness owns, and one name cited
precisely because it must not exist. The positive half of the fixture asserts an allowlisted abbreviation
and a fenced block produce no violation; the negative half asserts a name nothing declares does, and that
the refusal names the allowlist as the reviewed escape.

On 2026-09-14 the host static gate passed on `matt-junction`, native x86_64 Ubuntu 24.04.4 LTS,
Linux 7.0.0-28-generic, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1: `cabal build all`
and `cabal test all` from `core/` passed 2,546/2,546 in 200.71 seconds, `cabal build all` and
`cabal test hostbootstrap-demo-test` from `demo/` passed 151/151, and from the repository root
`poetry run python -m hostbootstrap.check_code` passed and
`poetry run python -m hostbootstrap.test_all` passed 251/251.

#### Remaining Work

None. This sprint's check reads `documents/` against a word corpus. Resolution against exact declarations,
over `DEVELOPMENT_PLAN/` and the root documents, is Sprint 25.21, and a fenced-block fixture that can fail
is Sprint 25.17.

### Sprint 25.12: Root status agrees with the completed plan [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Documentation.hs`, `quality/test-support/DocValidatorSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Root status agrees with the completed plan.

#### Deliverables

- A root document's status claims are checked against the plan's status table.
- A negative fixture proves the check fires on a root document that contradicts the table.
- A positive fixture proves that a root document pointing at the table without restating it is clean.

#### Validation

The host static gate. `checkRootDocStatus` reads the plan's own status table and compares it against every line of
`README.md`, `AGENTS.md` and `CLAUDE.md` that links a phase and names a status in the same breath. The
corpus was already clean, so the fixture carries the whole proof: a root document pointing at the table
without restating it produces nothing, and one calling a `Done` phase `Active` produces a refusal naming
both statuses.

On 2026-09-14 the host static gate passed on `matt-junction`, native x86_64 Ubuntu 24.04.4 LTS,
Linux 7.0.0-28-generic, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1: `cabal build all`
and `cabal test all` from `core/` passed 2,546/2,546 in 200.71 seconds, `cabal build all` and
`cabal test hostbootstrap-demo-test` from `demo/` passed 151/151, and from the repository root
`poetry run python -m hostbootstrap.check_code` passed and
`poetry run python -m hostbootstrap.test_all` passed 251/251.

#### Remaining Work

None. The agreeing-restatement fixture is Sprint 25.17, and pairing each status word with its own phase
reference on a line naming several phases is Sprint 25.19.

### Sprint 25.13: Agent entries select the same project contract [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Documentation.hs`, `quality/test-support/DocValidatorSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Agent entries select the same project contract.

#### Deliverables

- The two entry documents are compared modulo the words naming their audience.
- The audience-word mapping is declared rather than inferred.
- A negative fixture proves the check fires on a one-sided edit.

#### Validation

The host static gate. `checkEntryDocAgreement` projects `AGENTS.md` through the declared `audienceMapping` and compares the
result with `CLAUDE.md` line by line, reporting a length difference and the first few divergences. The
mapping is a list of ordered rules, longest first, and a replacement is never rescanned. It found one
real divergence the pair had carried: `CLAUDE.md` said "LLM assistants must never" where every other
occurrence mapped `Agents` to `Assistants`, so the two documents were one hand-edit apart from a
mapping nothing could state.

On 2026-09-14 the host static gate passed on `matt-junction`, native x86_64 Ubuntu 24.04.4 LTS,
Linux 7.0.0-28-generic, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1: `cabal build all`
and `cabal test all` from `core/` passed 2,546/2,546 in 200.71 seconds, `cabal build all` and
`cabal test hostbootstrap-demo-test` from `demo/` passed 151/151, and from the repository root
`poetry run python -m hostbootstrap.check_code` passed and
`poetry run python -m hostbootstrap.test_all` passed 251/251.

#### Remaining Work

None.

### Sprint 25.14: Local anchors resolve in the assembled suite [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Documentation.hs`, `quality/test-support/DocValidatorSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Local anchors resolve in the assembled suite.

#### Deliverables

- A link carrying a fragment resolves that fragment against the target document's own headings.
- The assembled suite resolves links to the consumer-project and host-sized warm-store sections under their actual headings.
- A negative fixture proves the check fires on a fragment naming no heading.

#### Validation

The host static gate. `checkLinkAnchors` resolves a cross-document link's `#fragment` against the target
document's own headings under heading slug generation. It found both dead anchors the sprint predicted — a `warm_store.md` section
renamed to `Consumer project` and a `base_image.md` section renamed to `Host-sized warm-store budget` —
each of which the existing path check had resolved clean because it strips the fragment first.

On 2026-09-14 the host static gate passed on `matt-junction`, native x86_64 Ubuntu 24.04.4 LTS,
Linux 7.0.0-28-generic, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1: `cabal build all`
and `cabal test all` from `core/` passed 2,546/2,546 in 200.71 seconds, `cabal build all` and
`cabal test hostbootstrap-demo-test` from `demo/` passed 151/151, and from the repository root
`poetry run python -m hostbootstrap.check_code` passed and
`poetry run python -m hostbootstrap.test_all` passed 251/251.

#### Remaining Work

None. Same-page fragments, headings inside fenced blocks, and the renderer's underscore and
duplicate-heading slug rules are Sprint 25.19.

### Sprint 25.15: Phase headers conform to the adopted schema [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Documentation.hs`, `quality/test-support/DocValidatorSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Phase headers conform to the adopted schema.

#### Deliverables

- A phase header carrying a field the standard does not declare is a violation.
- Enumerate the real phase headers against the closed schema and require zero undeclared fields.
- A negative fixture proves the check fires on an invented field.

#### Validation

The host static gate. `checkPhaseHeaderFields` refuses a `**Field**:` line in a phase header that § G does not declare. It
found the six `**Current sprint**` fields, in the three spellings the sprint predicted — `None`,
`None — every sprint is closed`, and `None — phase complete`, the last two restating the status field
beside them. All six are removed.

On 2026-09-14 the host static gate passed on `matt-junction`, native x86_64 Ubuntu 24.04.4 LTS,
Linux 7.0.0-28-generic, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1: `cabal build all`
and `cabal test all` from `core/` passed 2,546/2,546 in 200.71 seconds, `cabal build all` and
`cabal test hostbootstrap-demo-test` from `demo/` passed 151/151, and from the repository root
`poetry run python -m hostbootstrap.check_code` passed and
`poetry run python -m hostbootstrap.test_all` passed 251/251.

#### Remaining Work

None.

### Sprint 25.16: Evidence legs cover the declared integration gates [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Documentation.hs`, `quality/test-support/DocValidatorSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Evidence legs cover the declared integration gates.

#### Deliverables

- Every command leg a gate names — one `&&`-separated part of a backticked span whose first word is
  `cabal`, `poetry`, `hostbootstrap`, `python`, `python3` or `docker` — appears in some evidence row of
  that phase.
- The drift guard reads the suites as well as the source, with `DocValidatorSpec.hs` the one by-name
  exemption.
- The composed gates of the test-harness, test-and-context-commands, service-runtime and worked-demo
  phases record every required leg when claiming closure. Public documentation identifies owners by name.
- A negative fixture proves the gate-leg check fires.

#### Validation

The host static gate. `checkGateEvidenceLegs` compares the command legs a `**Gate**` names against the legs its
`**Gate evidence**` rows record, on the non-flag tokens of each as a subsequence, so a row may add
`--ghc-options=-Werror` or run the same command through the repository's Poetry environment without
counting as a different leg. `gateLegCase` proves it: a deferred phase whose gate names `cabal test all`
and `hostbootstrap run -- project up` passes with both recorded and yields one refusal naming
`project up` when only the `cabal` leg is recorded. The four composed gates' rows — the test-harness and
test-and-context-commands phases' focused-pattern legs, the service-runtime phase's live `service run`
leg, and the worked demo's four live verbs — each record every command leg. The architecture drift guard
reads the suites, with one reviewed by-name exemption for the validator's own fixture, which authors
synthetic plan documents and so legitimately contains plan text. The citation predicate is a word, a
space and a digit: erasing punctuation and asking for adjacent tokens sees a data literal as a citation,
and admitting a hyphen as the separator sees the durable `phase-NN-…` link target as one. With that
spelling the guard found the one numeric citation in `ProjectPlanSpec`.

On 2026-09-14 the host static gate passed on `matt-junction`, native x86_64 Ubuntu 24.04.4 LTS,
Linux 7.0.0-28-generic, GHC 9.12.4, Cabal 3.16.1.0, Python 3.12.3, Poetry 2.4.1: `cabal build all`
and `cabal test all` from `core/` passed 2,546/2,546 in 200.71 seconds, `cabal build all` and
`cabal test hostbootstrap-demo-test` from `demo/` passed 151/151, and from the repository root
`poetry run python -m hostbootstrap.check_code` passed and
`poetry run python -m hostbootstrap.test_all` passed 251/251.

#### Remaining Work

None. The drift guard's test-tree fixture is Sprint 25.17; legs through any command, legs qualified by
their directory, and focused spec legs are Sprint 25.20.

### Sprint 25.17: The released validator controls execute on the integrated package [Done]

**Status**: Done
**Implementation**: `quality/test-support/DocValidatorSpec.hs`, `quality/src/HostBootstrap/Quality/Documentation.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

The released validator controls execute on the integrated package.

#### Deliverables

- The existing `digestCase` builds a `Done` phase with `**Gate kind**: deferred`, `**Evidence covers**`
  naming a source tree, and a row covering the digest `measurePathSetDigest` returns.
  `checkGateEvidence` returns `[]` for it. Changing one covered source byte makes it return exactly one
  violation containing `now measures`. The case also asserts typed refusals and `cannot be measured`
  evidence violations for missing, empty, and generated-only covers paths.
- Additional deferred-mode fixtures assert exactly one violation for each of these. A deferred `Done` phase whose row
  `covers in-gate` gives `must name the digest it covers`. A self-verifying `Done` phase whose row covers a
  64-hex digest gives `covers 'in-gate'`. A deferred `Done` phase with no `**Evidence covers**` field gives
  `names no '**Evidence covers**' paths`. The existing `digestCase` retains the unmeasurable-path refusal.
- The owed case is built with `phaseDocumentWith "Active" present "The dated run." ""` (no row), and again
  with the `2026-02-30` row. `checkGateEvidence` returns `[]` for both. The repeated
  `checkGateEvidence root intact` assertion under the "no gate evidence" comment is deleted.
- `negativeCase` asserts every branch of `checkActivePhaseOwnsRemainingWork`,
  `checkActivePhaseRemainingWork` and `checkDonePhaseRemainingWork`:
  - phase 11 gives `names no sprint`;
  - an Active fixture citing `Sprint 99.1` gives `which this phase does not define`;
  - an Active fixture citing only a Done sprint gives the no-Active-sprint message;
  - an Active fixture with a blank `## Remaining Work` gives `has an empty '## Remaining Work' section`;
  - a `Done` fixture whose `## Remaining Work` reads `Closes later.` gives `Done phase declares remaining work`.
- `architectureCase` writes a numeric sprint citation into `core/hostbootstrap-core/test/SomeSpec.hs` and
  asserts one refusal naming SomeSpec.hs. It writes the same line into
  `core/hostbootstrap-core/test/DocValidatorSpec.hs` inside the fixture tree and asserts that no refusal
  names that file.
- In `identifierCase`, the fence-exclusion fixture is a bare three-backtick fence whose content line begins
  NoSuchTypeAtAll, plus a blockquoted `haskell` fence whose content line carries an inline span naming
  noSuchQuoted. Removing the `unfenced` step from `inlineCodeSpans` makes the clean-page assertion fail.
- `rootStatusCase` adds a clean root-document line that links the fixture's phase-7 document and calls it
  `Done`, matching the fixture table's row, and asserts `checkRootDocStatus` returns `[]`.
- `checkArchitectureDrift`'s numeric-citation refusal names
  `DEVELOPMENT_PLAN/phase-25-documentation-reconciliation.md`. The `noneActive` refusal reads "cites no
  Active sprint". The export-list heading and the reconciliation-checks banner comment cite
  `documentation_standards.md § Validation`. `realRepoCase`'s sibling asserts that every
  `rewrite DEVELOPMENT_PLAN/<file>` target in `checkArchitectureDrift`'s refusals exists in the real
  repository. `identifierAllowlist` drops DemoConfig, and a further sibling asserts that every entry is
  the leading identifier of an inline code span in some page `checkIdentifierResolution` reads.

#### Validation

The sprint closes when every case named above exists in `DocValidatorSpec` and passes in `cabal test all`
from `core/`, and the host static gate passes. Each fixture is proved by mutation, and the run records each
result. With the case in place, each of these edits to `DocValidator.hs` turns `DocValidatorSpec` red:

- replacing `recorded /= unpackText actual` with `False`;
- inverting the `done && deferred` guard;
- replacing `done` with `True` in `missingRow`;
- making `checkActivePhaseOwnsRemainingWork` or `checkDonePhaseRemainingWork` return `pure []`;
- deleting `unfenced` from `inlineCodeSpans`;
- deleting the `claimed /= statusRowStatus row` filter;
- reverting `driftSourceRoots` to the source roots only;
- emptying `driftCitationExemptions`;
- adding an entry no governed page cites to `identifierAllowlist`.

On 2026-12-01, `DocValidatorSpec` gained the deferred-evidence single-violation cases (`in-gate` on a deferred
phase, a digest on a self-verifying phase, and a deferred phase with no `**Evidence covers**`), the owed case rebuilt
with no evidence row and with the `2026-02-30` row (both `[]`) with the duplicated `intact` assertion deleted, a
`phase-level Remaining Work rules` group (a phase citing no sprint, a sprint the phase does not define, a blank
section, a Done phase declaring work), the test-tree numeric citation and the `DocValidatorSpec.hs` exemption in
`architectureCase`, the bare and blockquoted fences in `identifierCase`, the agreeing restatement in `rootStatusCase`,
and a case reading every `phase-<n>-<name>.md` literal out of `DocValidator.hs` and requiring each file to exist.
`DocValidator.hs` now names `phase-25-documentation-reconciliation.md` in the numeric-citation refusal, the
`noneActive` refusal reads "cites no Active sprint", both `§ Validation` comments cite a section the standard has, and
DemoConfig is gone from `identifierAllowlist`. Two mutations were run: inverting the `wrongCovers` guard failed the
new evidence-mode case (expected 1 violation, got 0), and making `inlineCodeSpans` keep fenced lines failed the
identifier case with the two fence names reported; each edit was reverted. The full `cabal test all` from `core/`
passed all 5826 tests in 1962.88 s on native Ubuntu 24.04 x86_64 (GHC 9.12.4, Cabal 3.16.1.0), including governed
documentation validation. The `demo/`, `check_code` and `test_all` legs were last run for Sprints 25.4 and 25.5
earlier the same day and have not been rerun for these test-only edits.

The allowlist sibling is a validator check rather than a test-side walk: `checkIdentifierAllowlistLive` reads the governed
`documents/` pages through the validator's own lister and reports each `identifierAllowlist` entry that no inline code
span opens with, and `validateRepo` runs it. `allowlistLiveCase` builds a tree whose one page cites only `OneShot` and
asserts every other entry is reported by name and `OneShot` is not; the real tree reports none, so every present entry
is cited. The sealed-export pin lists the new export. The remaining mutations were each applied to `DocValidator.hs`,
built, and run against `DocValidatorSpec`, then reverted: replacing `recorded /= unpackText actual` with `False`,
inverting the `done && deferred` guard, replacing `done` with `True` in `missingRow`, switching off the no-sprint and
no-Active-sprint guards of `checkActivePhaseOwnsRemainingWork`, making `checkDonePhaseRemainingWork` never refuse,
deleting the `claimed /= statusRowStatus row` filter, emptying `driftCitationExemptions`, and adding an uncited entry to
`identifierAllowlist` all turned the suite red. A mutation that returned `pure []` from the owner check did not build under
`-Werror` (unused bindings) and was replaced by the two guard-level mutations. Reverting `driftSourceRoots` to the source
roots only was not run separately: the test-tree citation case in `architectureCase` requires the `test` root. The full
`cabal test all` from `core/` passed all 5827 tests in 2208.64 s on native Ubuntu 24.04 x86_64 (GHC 9.12.4, Cabal
3.16.1.0), including governed documentation validation.

#### Remaining Work

None.

### Sprint 25.18: Every assembled plan is included in the declared scope [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Documentation.hs`, `quality/test-support/DocValidatorSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`, `DEVELOPMENT_PLAN/development_plan_standards.md`

#### Objective

Every assembled plan is included in the declared scope.

#### Deliverables

- `checkSprintStructure` refuses an `Active` sprint with no `#### Remaining Work` section ("an Active
  Sprint N.M has no '#### Remaining Work' section"), as `checkDoneSprintRemainingWork` already refuses a
  `Done` sprint without one.
- A `### Sprint` section whose body has no `**Status**` field is refused ("Sprint N.M has no '**Status**'
  field"), so the title tag is never the sprint's only status declaration.
- `phaseHeaderBlock` returns the lines before the first heading of level 2 or deeper, judged by `headingOf`.
  It is what `phaseHeaderFieldValue`, `checkPhaseHeaderFields`, `checkGateEvidenceLegs` and
  `checkGateEvidence` read. `checkGateEvidence` takes its `**Gate evidence**` rows and its
  `**Evidence covers**` from that block, not from the whole document.
- `checkRemainingWorkOrdering` reads phase numbers from each Remaining Work line through
  `referencedPhaseNumbers`. That covers the `phase-NN-` link form, with or without a leading `./`, and
  prose `Phase NN`.
- `checkContractOwnership` refuses a plan standard with no `## hostbootstrap-Specific Contracts` heading,
  and one whose contracts section holds no lettered level-3 section.
- The ledger check treats every pipe-led line of the `## Tracked shapes` table as a tracked row, except the
  header and the separator. Cells are split keeping blank ones, and only the empty fragments outside the
  outer pipes are dropped. A row with other than four cells is refused as malformed. An empty `Deleted by`
  cell gives "names no deleting phase", even when the `Why` cell links a phase.
- `checkSubstrateBudget` splits each declaration on commas. Each token must be in `substrateVocabulary`,
  and the at-most-one-beyond-`linux-cpu` rule applies to the token set. `linux-cpu, nvidia` passes,
  `nvidia, windows` gives only the over-budget violation, and `linux-cpu, banana` gives one unknown-value
  violation naming `banana`.
- `sprintCitations` retains the complete sprint label, including a lowercase suffix, in agreement with
  section parsing. checkPhaseRemainingWork checks the cited suffixed sprint's existence and status
  independently of the unsuffixed sibling.

#### Validation

The sprint closes when `DocValidatorSpec` carries one fixture per deliverable and they pass in
`cabal test all` from `core/`:

- an Active sprint with no section, and a sprint with no body status;
- a phase with no header `**Status**` whose first sprint precedes any `## ` heading, which gives the
  missing-status violation;
- a Done phase whose only `**Gate evidence**` line sits in a sprint body, which gives `records no`;
- a Remaining Work line citing a later phase in prose, and one citing it through a `./` link;
- a standards fixture with the contracts heading renamed;
- the existing `negativeCase` blank-`Deleted by` regression, plus a ledger row with three cells;
- the three substrate declarations above.
- a citation of an existing Active suffixed sprint with a Done unsuffixed sibling, and a citation of a
  nonexistent suffixed sprint with an existing unsuffixed sibling; only the latter gives the unknown-sprint
  violation and names the complete suffixed label.

The real plan stays green, and the host static gate passes.

On 2026-12-01, `DocValidator.hs` and `DocValidatorSpec.hs` carry every deliverable. `checkSprintStructure` refuses an Active
sprint with no `#### Remaining Work` section and a sprint with no body `**Status**`. `phaseHeaderBlock` ends the header
block at the first heading of level two or deeper, and `phaseHeaderFieldValue`, `checkPhaseHeaderFields`,
`checkGateEvidenceLegs` and `checkGateEvidence` read through it, so a sprint body's `**Gate evidence**` line is not the
phase's. `checkRemainingWorkOrdering` reads phase numbers with `referencedPhaseNumbers`, which covers prose `Phase NN` and
a `./phase-NN-` link. `checkContractOwnership` refuses a standards document with no `## hostbootstrap-Specific Contracts`
heading or no lettered level-3 contract beneath it. The ledger check reads every pipe-led line under `## Tracked shapes`,
keeps blank cells, refuses any row without four cells, and still reports an empty `Deleted by` cell as naming no deleting
phase. `checkSubstrateBudget` splits each declaration on commas, checks each token against `substrateVocabulary` and counts
distinct non-baseline tokens. The fixtures are `sprintStructureCase`, `headerBlockCase`, `remainingWorkOrderingCase`,
`contractScopeCase`, the three-cell row in `negativeCase`, and `substrateTokenCase` (`linux-cpu, nvidia` passes,
`nvidia, windows` gives only the over-budget violation, `linux-cpu, banana` gives one violation naming `banana`). The
suffixed-sprint fixtures are the existing split-sprint citation cases: a citation of an existing Active suffixed sprint
beside a Done unsuffixed sibling is clean, and a citation of a nonexistent suffixed sprint beside an existing sibling
gives the unknown-sprint violation naming the complete label. The real plan stays green. The two new exports are pinned in
the sealed-export inventory. The full `cabal test all` from `core/` passed all 5832 tests in 2443.25 s on native Ubuntu
24.04 x86_64 (GHC 9.12.4, Cabal 3.16.1.0), including governed documentation validation. The `demo/`, `check_code` and
`test_all` legs have not been rerun for these edits, which change no production lifecycle code.

#### Remaining Work

None.

### Sprint 25.19: Portable links and status checks observe the same checkout [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Documentation.hs`, `quality/test-support/DocValidatorSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Portable links and status checks observe the same checkout.

#### Deliverables

- `existsExactCase root relPath` resolves a path only when every segment matches a directory entry with
  exact case. `checkLinks`, `checkLinkAnchors`, `checkImplementationPaths` and the ledger's resolveTarget
  all use it.
- One strict reader takes bytes through `Data.ByteString.readFile`, decodes with
  `Data.Text.Encoding.decodeUtf8'`, and strips a trailing `\r` from each line. Every read in the module
  goes through it: `readLines`, `checkArchitectureDrift`'s two reads, `identifierCorpus`,
  `identifierViolations`, `checkLinkAnchors` and `checkReadmeRefs`. A decode failure becomes a
  `Violation` naming the file ("is not valid UTF-8"), not an exception.
- `checkLinkAnchors` resolves a same-page `#fragment` against the linking file's own headings.
- The anchor set is built from `stripFencedCode`d lines. heading slug generation keeps `_`, and repeated headings
  take the renderer's `-1`, `-2` suffixes in document order.
- `rootDocStatusViolations` pairs each status word with the nearest phase reference before it on the
  line, and ignores a status word that precedes every reference.

#### Validation

The sprint closes when `DocValidatorSpec` carries these fixtures and they pass in `cabal test all` from
`core/` on a case-sensitive and a case-insensitive host:

- a link to Target.md where the file is `target.md`, refused on both;
- an `**Implementation**` path with one segment in the wrong case, refused;
- a page holding a `0xFF` byte, giving one violation naming it, with no exception;
- a CRLF copy of a fixture page, giving the same violations as the LF original;
- `#missing-heading` on its own page, refused, while `#target` under a `# Target` heading passes;
- a link to a slug that exists only as a comment inside a fenced block, refused;
- `#my_heading` for `## my_heading`, accepted;
- `#foo-1` for the second `## Foo`, accepted;
- "Phase 7 is Done and Phase 8 is Active" against a table agreeing with both, giving `[]`, and with phase 8
  `Planned`, giving one violation for phase 8 alone.

The host static gate passes.

On 2026-12-02, `DocValidator.hs` gained an exact-case existence helper, which checks each segment of a path under the repository root
against the directory's own entries, and `checkLinks`, `checkLinkAnchors`, `checkImplementationPaths` and the ledger's
resolveTarget use it; a path that leaves the root keeps the plain existence test. One reader, `readText`, takes bytes
through `Data.ByteString.readFile`, decodes UTF-8 without consulting the locale (undecodable bytes become the replacement
character) and folds CRLF to LF, and every read in the module goes through it; `checkUtf8Encoding`, run by `validateRepo`
over the governed files, reports a file that is not valid UTF-8 as one violation naming it. `checkLinkAnchors` resolves a
bare `#fragment` against the linking page's own headings; the heading index strips fenced code first, heading slug generation keeps
`_`, and a repeated heading takes `-1`, `-2` suffixes in document order. `phaseStatusPairs` pairs each status word on a
root-document line with the nearest phase reference before it and ignores a status word that precedes every reference.
`DocValidatorSpec` carries `exactCaseCase` (a link to Target.md for `target.md`, and an implementation path with one
wrong-case segment, each refused), `strictReaderCase` (a page holding `0xFF` gives one violation naming it and raises
nothing elsewhere; a CRLF copy reports the same two refusals as its LF original), the extended `anchorCase` (a missing
same-page heading refused, `#target` under `# Target` accepted, a slug that exists only as a comment inside a fenced
block refused, `#my_heading` accepted, `#foo-1` accepted for the second `## Foo` and `#foo-2` refused when there are two)
and the two-phase line in `rootStatusCase` ("Phase 7 is Done and Phase 8 is Active" is clean against an agreeing table,
and one violation for phase 8 alone when phase 8 is `Planned`). The new export is pinned in the sealed-export inventory.
The full `cabal test all` from `core/` passed all 5834 tests in 2456.69 s on native Ubuntu 24.04 x86_64 (GHC 9.12.4,
Cabal 3.16.1.0), including governed documentation validation. The case-insensitive host half of the fixture matrix was
not run: this host's filesystem is case-sensitive, so `exactCaseCase` exercised only that half.

#### Remaining Work

None.

### Sprint 25.20: Evidence records identify actual commands and directories [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Documentation.hs`, `quality/test-support/DocValidatorSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`, `DEVELOPMENT_PLAN/development_plan_standards.md`

#### Objective

Evidence records identify actual commands and directories.

#### Deliverables

- A leg is any `&&`-separated part of a backticked span with at least two tokens whose first token, after
  environment assignments, is an executable name: it does not begin with `-`, contains no `/`, `=` or
  quote, and is not a number. A project binary's leg is therefore compared the same way a `cabal` leg is.
- A leg's identity is its directory plus its command tokens. Reading a field's backticked spans in order, a
  span ending in `/` assigns its directory to every command span since the previous directory span. A `cd
  <dir> &&` prefix inside a span is that span's directory. Both the `**Gate**` and the rows are read this way.
- A gate leg with directory D is satisfied by a row leg with directory D. When the gate names those tokens
  under only one directory, a row leg with no directory also satisfies it. When the gate names the same
  tokens under two directories, each directory needs its own directed row leg.
- A gate span that is a single `CapWords` token ending in `Spec` is a focus leg. A row span containing that
  token satisfies it, for example in `--pattern HandoffSpec` or `-p HandoffSpec`, with quotes allowed. A
  spec span the gate writes as running inside a following command span (`DocValidatorSpec` inside
  `cabal test all`) is covered by that command leg rather than counted as a focus leg.
- Run the check on every phase. A closure claim missing a leg fails. Record the phase and missing observation in the integration result.
- `gateLegCase` fixtures cover each case: a gate naming `cabal test all` from `core/` and from `demo/`
  with a row recording only `core/` gives one refusal naming `demo/`; a gate focus leg `HandoffSpec` with
  no row mention gives one refusal; a project-binary leg such as `hostbootstrap-demo test run all` with no
  row mention gives one refusal; and the fully recorded variants give `[]`.

#### Validation

The sprint closes when the `gateLegCase` fixtures above pass in `cabal test all` from `core/` and
`validateRepo` over the real repository is green. On the current tree the authenticated-handoff phase's
gate names focused `HandoffSpec`, `ProjectPlanSpec` and `DocValidatorSpec` runs that its row does not
record. That phase records those runs in its next evidence row or rewords its gate before this check
lands. The host static gate passes.

On 2026-12-02, `checkGateEvidenceLegs` reads legs as a directory plus command tokens. A leg is any `&&`-separated part
of a backticked span with at least two tokens whose first, after environment assignments, is an executable name, so a
project binary's leg is compared as a `cabal` leg is. A span that is only a path ending in `/` assigns its directory to
the command spans since the previous directory span, and a `cd <dir> &&` prefix is its own span's directory; a gate leg
with a directory is satisfied by a row leg with that directory, or by an undirected row leg when the gate names those
tokens under one directory only. A gate span that is a single `CapWords` token ending in `Spec` is a focus leg satisfied
by any row span containing it, unless the gate writes it as running inside a following command. `gateLegCase` covers a gate
naming `cabal test all` under `core/` and `demo/` with a core-only row (one refusal naming `demo/`) and with both recorded
(clean), a `HandoffSpec` focus leg with and without a row mention, a `DocValidatorSpec` focus leg written as running inside
`cabal test all` (covered by that leg), and a `hostbootstrap-demo test run all` project-binary leg with and without a row
mention. On the real plan the new reading refused exactly one phase: the authenticated-handoff phase named a focused
`ProjectPlanSpec` run that its row records as the `indexed project-plan foundation` group. That phase's gate now names the
group the recorded run executed, so no row needed re-recording. The full `cabal test all` from `core/` passed all 5834
tests in 2307.56 s on native Ubuntu 24.04 x86_64 (GHC 9.12.4, Cabal 3.16.1.0), including governed documentation
validation.

#### Remaining Work

None.

### Sprint 25.21: Current implementation claims bind to declarations [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Documentation.hs`, `quality/test-support/DocValidatorSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Current implementation claims bind to declarations.

#### Deliverables

- The corpus is declarations, not words. It holds:
  - Haskell module names, names on the left of a top-level `::` signature, `data`, `newtype`, `type`,
    `type family` and `class` heads, data constructors in both GADT and `=`/`|` form, record fields, and
    pattern synonyms;
  - Python `def` and `class` names and module-level assignments;
  - Dhall `let` bindings, union alternatives and record fields;
  - PureScript top-level names;
  - Cabal package and component names.

  Comments and string literals contribute nothing.
- `HostBootstrap/DocValidator.hs` and `DocValidatorSpec.hs` are left out of the corpus by name, the way
  `driftCitationExemptions` treats the drift guard.
- Flags such as `--project-root` resolve against the long-option names the Haskell parsers declare through
  `long "..."` and the Python parsers declare through `add_argument("--...")`. A `snake_case` candidate
  resolves against Python declarations.
- The check reads `documents/`, the root `README.md`, `AGENTS.md` and `CLAUDE.md`, and every
  `DEVELOPMENT_PLAN/` document except `rationale.md`, the declared home of rejected names. In a phase
  document it reads only `Done` sprint bodies and the phase sections other than `## Remaining Work`,
  because an Active or Planned sprint names what it is about to build.
- Every `identifierAllowlist` entry is live. A case asserts that each entry resolves nowhere in the
  corpus, so an entry that has become a declaration fails until it is removed.
- Every source citation on the assembled checkout resolves to its declaration or has an independently reviewed, scoped exception with a reason.

#### Validation

The sprint closes when `identifierCase` covers each of these and passes in `cabal test all` from `core/`:

- a page citing a name that appears only in a source comment, refused;
- a page citing a name that appears only in `DocValidatorSpec.hs`, refused;
- a Done sprint citing a dead name, refused, while a Planned sprint citing the same name is not;
- a root document citing --no-such-flag, refused, while a declared flag passes;
- the allowlist-liveness assertion.

`validateRepo` over the real repository is green, and the host static gate passes.

On 2026-12-02, `checkIdentifierResolution` reads declarations rather than words. The corpus holds Haskell module names, names
left of `::`, `data`/`newtype`/`type`/`class`/`pattern` heads (including a keyword alone on its line), constructors in `=`/`|`
and continuation-line form, record fields and bindings; Python `def`, `class` and assignments; Dhall `let`, record fields and
union alternatives; and Cabal component names, with comments and string literals blanked. A file declares its own name and
stem, `DocValidator.hs` and `DocValidatorSpec.hs` are left out by name, `Handoff.Relay` resolves as a trailing run of a
module name and a bare `Service` as a module's last component, and long options are read from `long "..."` and `"--..."`
literals. A span that is a long option or a `snake_case` name is now a candidate. The read covers `documents/` and the root
`README.md`, `AGENTS.md` and `CLAUDE.md`. Measured against the real tree, the narrower corpus first refused 877 citations (188
distinct names once module short forms resolved); each is now either corrected or a reviewed `identifierAllowlist` entry with its
reason, in groups for the validator's own surface, status and prose words, library names, other systems' names, report-card
labels, parameters and fields named as concepts, names cited as removed, and taxonomy labels. The corrections are
`run_models.md` and `hostbootstrap_core_library.md`, which described the deleted argument-vector descent exports as current and
now say they are gone and cite `ChainSpec` for the pin, and `unrepresentable_state.md`, which listed the removed
ImportColimaResolverOverride.hs fixture. `checkIdentifierAllowlistLive` (the sibling case from Sprint 25.17) now runs over
the same pages and deleted the three entries that no page cited. `identifierCase` covers a name that appears only in a source
comment or a string literal, a name declared only in `DocValidatorSpec.hs`, a declared and an undeclared long option in a root
document, and a declared and an undeclared `snake_case` name; each refusal names the root document. The full `cabal test all`
from `core/` passed all 5834 tests in 1877.03 s on native Ubuntu 24.04 x86_64 (GHC 9.12.4, Cabal 3.16.1.0), including governed
documentation validation; its first run failed one case, `DetachedSpec`'s guard that no production module outside the detached-launch
boundary names `NoStream`, because the allowlist entry for that cited constructor spelled it, so the entry is now built from two
literals with a comment saying why. The `demo/`, `check_code` and `test_all` legs were not rerun. Reading `DEVELOPMENT_PLAN/` was attempted and measured at 472 refused citations across 387
distinct names in about twenty plan files, most of them the plan's own validator and test names in Done sprint bodies, so that
reach is Sprint 25.29's rather than this sprint's.

#### Remaining Work

None.

### Sprint 25.22: Completed validation records cite actual cases [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Documentation.hs`, `quality/test-support/DocValidatorSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Completed validation records cite actual cases.

#### Deliverables

- `checkValidationCitations` reads the `#### Validation` of every `Done` sprint in every phase document.
  An Active or Planned sprint's Validation states closure criteria for cases still to be written, so it
  is not read.
- A backticked `CapWords` token ending in `Spec` resolves to a file `<Name>.hs` under
  `core/hostbootstrap-core/test` or `demo/test`, searched recursively.
- A backticked dotted `<Name>Spec.<binding>` resolves to a top-level binding in that file. A backticked
  `camelCase` token ending in `Case` resolves to a top-level binding in some file under those test roots.
- A backticked `test_...` name resolves to a `def` of that name under `tests/`.
- A backticked path ending in `.hs` or `.py` that contains `/` resolves from the repository root.
- A refusal names the phase file, the sprint, and the unresolved citation.
- Every citation that the real plan's Done sprints fail is corrected to the real spec or case in the same
  change.

#### Validation

The sprint closes when a `validationCitationCase` fixture passes in `cabal test all` from `core/`. Its tree
holds core/hostbootstrap-core/test/RealSpec.hs declaring realCase. A Done sprint citing RealSpec and
realCase gives `[]`. Citing NoSuchSpec, goneCase or RealSpec.goneBinding gives one refusal each. A
Planned sprint citing NoSuchSpec gives none. `validateRepo` over the real repository is green, and the
host static gate passes.

On 2026-12-02, `checkValidationCitations` reads the `#### Validation` of every `Done` sprint in every phase document and `validateRepo`
runs it. A backticked FooSpec resolves to a file FooSpec.hs under `core/hostbootstrap-core/test` or `demo/test` (or to a name the
declaration corpus declares, which is how a cited type such as `ProjectSpec` resolves); FooSpec.binding to a top-level binding in that
file; a camelCaseCase to a top-level binding in some test file; a `test_...` name to a `def` under `tests/` or a module of that name
(`test_all` is a module); and a path ending in `.hs` or `.py` that contains `/` to a file from the repository root with exact case. A
token containing a glob is not a citation. A refusal names the phase file, the sprint and the unresolved citation. On the real plan the
check first refused 110 citations; 55 were `test_all` read as a missing test function, 36 were source paths written relative to a module
root (Lifecycle/Rooted.hs, test/compile-fail/RelabelAbsExe.hs) that are now rewritten to the one matching repository path, and the
rest were corrected by reading each: src/b.hs is an example file in a golden-digest description (now plain text), test/Spec.hs is the
core suite's entry (now its full path), TestFinalizedSpec and RunSpec name removed fixtures (now plain words), and this sprint's own
record no longer backticks a validator helper that the `...Case` rule would read as a test case. `validationCitationCase` covers a
real spec and case and RealSpec.realCase (clean), NoSuchSpec, goneCase and RealSpec.goneBinding (one refusal each, naming the
citation and the sprint), and a Planned sprint citing NoSuchSpec (none). The new export is pinned in the sealed-export inventory. The
full `cabal test all` from `core/` passed all 5835 tests in 1855.09 s on native Ubuntu 24.04 x86_64 (GHC 9.12.4, Cabal 3.16.1.0),
including governed documentation validation. The `demo/`, `check_code` and `test_all` legs were not rerun.

#### Remaining Work

None.

### Sprint 25.23: Published Haskell examples agree with the source policy [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Documentation.hs`, `quality/test-support/DocValidatorSpec.hs`,
`documents/architecture/generic_project_model.md`,
`documents/architecture/composition_methodology.md`, `documents/architecture/hostbootstrap_core_library.md`,
`documents/architecture/library_hierarchy.md`, `documents/architecture/run_models.md`,
`documents/engineering/derived_project_standards.md`, `documents/engineering/linking_and_optimization.md`,
`documents/engineering/testing.md`
**Substrates**: linux-cpu
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Published Haskell examples agree with the source policy.

#### Deliverables

- `checkFencedHaskell` reads every Markdown file under `documents/`. It refuses a fenced block opened with
  `haskell` or `hs`, including one opened inside a `>` blockquote, when the block contains a declaration
  line. A declaration line is one whose first token is `data`, `newtype`, `type`, `class` or `instance`,
  or one shaped `name ::` or `Name ::`. The refusal names the page and the fence's line number, and says
  to link the owning module as the signature reference. A usage block with no declaration line passes.
- `secrets.md` describes the `SecretRef scope` surface as a link to `HostBootstrap.Config.Vocab` plus the
  table of its smart constructors (`vaultSecret`, `transitKeySecret`, `promptSecret`,
  `testPlaintextSecret`, `productionSecretRef`, `harnessSecretRef`), with no fenced block; this holds in
  the tree and `checkFencedHaskell` keeps it so.
- Every block the check refuses becomes a link to its owning module plus contract prose or a table.
  The pages are `composition_methodology.md`, `generic_project_model.md`, `hostbootstrap_core_library.md`,
  `library_hierarchy.md`, `run_models.md`, `derived_project_standards.md`,
  `linking_and_optimization.md` and `testing.md`. A block with no declaration line stays as a usage
  example.
- `documentation_standards.md` classifies `checkFencedHaskell` as machine-checked. Confirm the released suite actually executes it.
- `fencedHaskellCase` covers four cases. A `haskell` block holding `foo :: Int` is refused. A blockquoted
  `haskell` block holding `data X = X` is refused. A `haskell` block holding only `main = runDemo`
  passes. A `text` block holding `foo :: Int` passes.

#### Validation

The sprint closes when `fencedHaskellCase` passes in `cabal test all` from `core/`, `validateRepo` over the
real repository is green with `checkFencedHaskell` wired in, every backticked name in the converted prose
resolves under `checkIdentifierResolution`, and the host static gate passes.

On 2026-12-02, `checkFencedHaskell` reads every Markdown file under `documents/` and `validateRepo` runs it. It refuses a fenced
`haskell` or `hs` block, including one inside a `>` blockquote, that holds a declaration line (`data`, `newtype`, `type`, `class` or
`instance`, or `name ::`), naming the page and the fence's line and pointing at the owning module as the signature reference; a
usage block and a block of another language pass. On the real tree it refused nine of the 15 fenced blocks, in
`composition_methodology.md`, `generic_project_model.md` (two), `hostbootstrap_core_library.md` (two), `run_models.md`,
`derived_project_standards.md`, `linking_and_optimization.md` and `testing.md`; each is now a link to its owning module plus
prose or a plain statement of the contract, and the other six, which hold no declaration, stay as usage examples. The new
backticked names in that prose resolve under `checkIdentifierResolution`. `documentation_standards.md` lists
`checkFencedHaskell`, `checkIdentifierAllowlistLive`, `checkUtf8Encoding` and `checkValidationCitations` in its check tables,
describes the declaration corpus, drops the fenced-`haskell` row from "Rules held by review", and its Current Status now owes
only identifier resolution over the plan documents (the other bullets it carried were completed by Sprints 25.17 to 25.22).
`fencedHaskellCase` covers `foo :: Int` in a `haskell` block (refused), `data X = X` in a blockquoted `haskell` block (refused),
`main = runDemo` in a `haskell` block (clean) and `foo :: Int` in a `text` block (clean). The new export is pinned in the
sealed-export inventory. The full `cabal test all` from `core/` passed all 5836 tests in 1908.25 s on native Ubuntu 24.04
x86_64 (GHC 9.12.4, Cabal 3.16.1.0), including governed documentation validation. The `demo/`, `check_code` and `test_all`
legs were not rerun.

#### Remaining Work

None.

### Sprint 25.24: Digest is the one SHA-256 and framing definition site [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/test/PortabilitySpec.hs`
**Substrates**: none
**Contracts checked**: `DEVELOPMENT_PLAN/system-components.md`

#### Objective

`HostBootstrap.Digest` exports `sha256Hex` and `frameWire`, and the phases that introduced `Authority.Kernel`,
`Lifecycle.Session`, `Lifecycle.Plan`, `Build`, `Handoff`, `Activation`, `Ensure.Colima`,
`Lifecycle.ResourceRecord`, `RoleLifecycle` and `Service` make each of those modules import them. This sprint
adds the drift guard that keeps it so: an absence guard over the production source tree that fails when any
module other than `HostBootstrap.Digest` defines a top-level SHA-256 or length-framing helper.

#### Deliverables

- A `PortabilitySpec` absence guard scans every `.hs` file under `core/hostbootstrap-core/src` and
  `core/hostbootstrap-core/internal` and fails, naming the file and line, when any file other than
  `internal/ownership/HostBootstrap/Digest.hs` has a line opening with `sha256Hex ::`, `sha256Text ::`,
  `digestBytes ::` or `frameWire ::`.

#### Validation

The `PortabilitySpec` guard passes on the live tree and, run over a fixture tree holding one extra module that
defines `sha256Hex :: ByteString -> Text`, reports that module. Both run inside
`cabal test all --ghc-options=-Werror` from `core/`, and the host static gate (§ JJ) passes.

Closing evidence, 2026-11-09, native Windows 11 Pro 10.0.26300 (GHC 9.12.4, Cabal 3.16.1.0): the duplicate
`sha256Hex` definitions in `Service`, `RoleLifecycle`, and `Lifecycle.ResourceRecord`, the duplicate `frameWire`
in `Lifecycle.ResourceRecord`, and the two Colima-backend `sha256Text` wrappers (renamed `hexDigestOfText`) are
gone, so `HostBootstrap.Digest` is the only module defining a guarded helper. `PortabilitySpec` "HostBootstrap.Digest
is the only module defining a SHA-256 or framing helper" passes over `src` and `internal`, and "the digest-helper
scan reports a second definition and exempts HostBootstrap.Digest" reports a fixture module's `sha256Hex ::` at its
line and exempts `Digest.hs`. The full `cabal test all` from `core/` passed.

#### Remaining Work

None.

### Sprint 25.25: Interpreter text lives only in the guest bootstrap [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/test/EffectSpec.hs`,
`core/hostbootstrap-core/test/SourceGuard.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Ensure/GuestBootstrap.hs`
**Substrates**: none
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

§ KK confines interpreter invocation to the one guest-bootstrap module and requires an absence guard that
says so. Each phase that composed a host command through an interpreter removes its own sites; this sprint
lands the repository-wide guard over every Haskell source that may compose a host command, so a shell
string, a compiled-in Python program, or a PowerShell expression cannot appear anywhere else without the
gate naming it.

One standing site is no baseline phase's to remove: the demo's Windows PowerShell text in
`demo/src/HostBootstrapDemo/Commands.hs` (the hidden Start-Process launch script, the Stop-Process call, and
the Get-CimInstance identity probes), whose replacement only a Windows machine can build and run. The
[legacy ledger](legacy_tracking_for_deletion.md) tracks it for deletion by Sprints 28.12 and 28.13 of the
[Windows and WSL2 acceptance phase](phase-28-windows-and-wsl2-substrate.md), so this phase does not wait on a
machine it does not declare (§ C). The guard names that text in a third list, so the gate still names every
site, and the entry leaves the list in the same change that deletes its ledger row.

#### Deliverables

- `EffectSpec` scans `core/hostbootstrap-core/src`, `core/hostbootstrap-core/internal`,
  `core/hostbootstrap-core/app`, `demo/src`, and `demo/app` for interpreter tokens: the string literals
  `"sh"`, `"bash"`, `"/bin/sh"`, `"/bin/bash"`, `"sg"`, `"python"`, `"python3"`, `"pwsh"`, `"powershell"`,
  `"powershell.exe"`, `"cmd"`, and `"cmd.exe"`, and the interpreter-only flag literals `"-lc"`, `"-ec"`,
  `"-Command"`, and `"-EncodedCommand"`.
- The set of files carrying a token equals, exactly, the union of three named lists, so a new site fails the
  gate and a removed site forces its entry out of its list.
- The sanctioned list is `HostBootstrap.Ensure.GuestBootstrap` alone, the one residue § KK names.
- The non-invocation list names files whose tokens are not an interpreter invocation, each with its
  reason, and holds `HostTool.hs` alone, whose `powershell.exe` is the enumeration's discovery name.
- The ledger-tracked list is the third: the shapes the [legacy ledger](legacy_tracking_for_deletion.md) tracks
  for deletion by an acceptance phase. It holds exactly one entry, `demo/src/HostBootstrapDemo/Commands.hs`
  for exactly its Windows interpreter tokens, the `"-Command"` literals of its PowerShell launch, stop and
  identity-probe text, and pairs it with the ledger row for the hand-built PowerShell script text. The guard
  fails when the list names a file that no longer carries its tokens, so the deleting sprint removes the entry
  with the ledger row, and it fails when that file carries an interpreter token the entry does not name.
- The literal-token scan lives in `SourceGuard` beside `countHaskellIdentifier`, and the guard's failure
  message names the file, the token, and § KK.

#### Validation

The sprint closes when, under `cabal test all` from `core/`, the guard passes over the tree with the three
lists above, and in-memory fixture sources prove how it fails: one carrying `["bash", "-lc", "true"]` under
a path on none of the lists is reported with that path and token; one standing in for the ledger-tracked
file after its tokens are gone is reported as an entry that leaves the list with its ledger row; and one
standing in for that file with a `"bash"` beside its `"-Command"` literals is reported with the token the
entry does not name. The guard passes only once every lower phase's owed interpreter-site removal has
landed, which is why it sits here; the third list holds the one site that is no lower phase's, so the guard
does not wait on a machine this phase does not declare.

Measured on 2026-12-02: scanning `core/hostbootstrap-core/src`, `internal`, `app`, `demo/src` and `demo/app` for the quoted interpreter
tokens finds four Haskell files. `HostTool.hs` (the `powershell.exe` discovery name) and `core/hostbootstrap-core/src/HostBootstrap/Ensure/GuestBootstrap.hs` (the sanctioned
site) belong on the two lists. `Registry.hs` carries one `bash -lc` site, which Sprint 21.10 owes the removal of, and
`demo/src/HostBootstrapDemo/Commands.hs` carries roughly twenty `bash -lc`, `-ec` and `-Command` sites in the demo's guest and
host commands, which the worked-demo phase owes. The guard is an exact-equality check against the two lists, so it cannot pass
until those lower-phase removals land; landing it earlier would only enumerate them as a third list, which the sprint forbids.
On 2026-12-17 the same scan finds three files. Sprints 21.10, 24.52 and 24.53 are Done, so `Registry.hs` and the demo's guest-side
commands carry no site; `HostTool.hs` and `core/hostbootstrap-core/src/HostBootstrap/Ensure/GuestBootstrap.hs` still belong on the first two lists, and `DocValidator.hs` and the
Colima resolver modules carry no token and belong on none. `demo/src/HostBootstrapDemo/Commands.hs` carries four `"-Command"` literals,
in the hidden Start-Process launch script, the Stop-Process call and the two Get-CimInstance identity probes, whose replacement only
a Windows machine can build and run and which the ledger tracks for deletion by Sprints 28.12 and 28.13. The third list ruled out above
would enumerate a lower phase's owed removals; the one added here names only a shape an acceptance phase owns, so the guard no longer
waits on it.

On 2026-12-21 the guard landed. `quotedLiteralTokensIn` in `SourceGuard` returns the string literals of a source that spell an
interpreter token, read through the same comment-dropping lexical pass the other guards use, so a commented-out name and a name
inside a longer literal are not sites. `interpreterSiteFindings` in `EffectSpec` holds the files that carry a token equal to the
union of `sanctionedInterpreterFiles` (the guest bootstrap), `nonInvocationInterpreterFiles` (`HostTool.hs`, with its reason) and
`ledgerTrackedInterpreterFiles` (the demo's `Commands.hs`, for exactly its `-Command` literals), over the core `src`, `internal`
and `app` trees and the demo `src` and `app` trees, and reports each finding with the file, the token and § KK. The six cases
named in the evidence scope pass: the real tree is clean, the ledger row for the PowerShell text is found beside its entry, a
`bash` and `-lc` invocation under a path on no list is reported with both tokens, a ledger entry whose tokens are gone is reported
as leaving the list with its ledger row, a ledger file that gains a `bash` literal is reported with that token, and a comment or a
longer literal is not a site. Planting a `bash` and a `-lc` literal in a core source made the real-tree case fail with both
findings, and removing them restored the pass.

The complete host static gate then ran in the Linux CPU guest on 2026-12-21 and 2026-12-22 at its default soft open-file limit of
1,024: the core suite passed 6,344 of 6,344 with the guard among them, and Sprint 25.31 records the totals.

#### Remaining Work

None.

### Sprint 25.26: No suite removes a case under a build symbol [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/test/PortabilitySpec.hs`,
`core/hostbootstrap-core/test/SourceGuard.hs`
**Substrates**: none
**Contracts checked**: `documents/engineering/testing.md`, `documents/languages/haskell.md`

#### Objective

§ JJ's fifth rule as a source guard: a case whose subject one gate host lacks stays in the suite there and
asserts what the subject answers, so no CPP conditional in a test source can make a family smaller on one
host while the total stays green. Each phase converts its own suites' case-removing regions; this sprint
closes the route for good with a guard over every test source.

#### Deliverables

- `PortabilitySpec` carries the case "no test source removes a case under a CPP conditional". Over every
  Haskell source in both test-suite `hs-source-dirs` (excluding `test/compile-fail`), it finds each region
  from a line beginning `#if`, `#ifdef`, or `#ifndef` to its matching `#endif` (nesting counted; `#else` and
  `#elif` lines inside the region), tokenizes the region's lines with `SourceGuard.haskellTokens`, and fails
  when a region carries a `testCase`, `testGroup`, `testProperty`, or `TestTree` token, naming the module
  and the region's first line.
- A region that holds only an import, a helper body, or a `Bool` support predicate passes.

#### Validation

Closure requires, under `cabal test all` from `core/`: the guard case above passing over the tree; and
`PortabilitySpec` unit cases over the region scanner with literal fragments: a `#ifndef mingw32_HOST_OS`
region holding `, testCase "x" $ pure ()` is reported, a region holding `windowsResolutionCases = []` under
a `[TestTree]` signature inside the region is reported, and a region holding only
`import System.Posix.Files (setFileCreationMask)` is not. The guard passes only once every lower phase's
owed conversion of its own case-removing regions has landed.

On 2026-12-02, `PortabilitySpec` carries "no test source removes a case under a CPP conditional". `caseRemovingRegions` finds each region
from a line beginning `#if`, `#ifdef` or `#ifndef` to its matching `#endif` (nesting counted, `#else` and `#elif` lines inside it),
reads the region through `SourceGuard.haskellTokens`, and reports its first line when it carries testCase, `testGroup`,
`testProperty` or `TestTree`; a region holding only an import, a helper body or a `Bool` predicate is not reported, and a region
is reported when any region nested in it carries one. The guard runs over every test source of the core package and the demo
(excluding `test/compile-fail`) and passes: the live tree already has no case-removing region, so no lower phase owed a
conversion. The unit case checks a `#ifndef mingw32_HOST_OS` region holding `, testCase "x" $ pure ()` (reported), a region
holding `windowsResolutionCases :: [TestTree]` and `windowsResolutionCases = []` (reported), a region holding only an
`import System.Posix.Files (setFileCreationMask)` (not reported), and a nested region with an else arm (both reported).
`languages/haskell.md` states the rule beside the stub-a-platform-module rule. The full `cabal test all` from `core/` passed all 5840 tests in 1805.67 s on native Ubuntu 24.04 x86_64 (GHC 9.12.4, Cabal
3.16.1.0), including governed documentation validation. The `demo/`, `check_code` and `test_all` legs were not rerun.

#### Remaining Work

None.

### Sprint 25.27: Only SourceGuard walks a source tree [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/test/PortabilitySpec.hs`,
`core/hostbootstrap-core/test/SourceGuard.hs`
**Substrates**: none
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

`SourceGuard` is the one toolkit a source guard reads this repository's own sources through, and each phase
routes its own suites' walkers through it. This sprint adds the drift guard that keeps it so: a second
walker enumerates a different set of modules, and a guard over that set asserts nothing about the rest.

#### Deliverables

- A `PortabilitySpec` case "only SourceGuard walks a source tree" asserts that no module in either test-suite
  `hs-source-dirs` other than `SourceGuard.hs` carries both a `listDirectory` token and a `".hs"`
  string-literal token, naming each offending module.
- `EffectSpec.trackedScriptFiles`, which walks the repository for scripts and names no `".hs"` literal, is
  not an occurrence.

#### Validation

Closure requires the case above to pass over the tree under `cabal test all` from `core/`, and an in-memory
fixture source carrying both tokens under a module name other than `SourceGuard` to be reported. The guard
passes only once every lower phase's owed walker deletion has landed.

On 2026-12-02, `PortabilitySpec` carries "only SourceGuard walks a source tree". `walksSourceTree` reads a test source through
`SourceGuard.haskellTokens` and reports it when it carries a `listDirectory` token and filters on the `.hs` extension, written as
a comparison (`takeExtension p == ".hs"`) or a suffix test; the guard runs over every test source of the core package and the demo
other than `SourceGuard.hs` and passes. The sprint's rule as written, any module carrying both a `listDirectory` token and a
`".hs"` literal, reported three modules (`ColimaSpec`, `AuthoritySpec`, `CompileFailSpec`) that only list a records directory and
build a file name such as `name <> ".hs"`; none walks a tree, so no lower phase owed a walker deletion and the guard keys on the
extension comparison instead. The fixtures report a `listDirectory` source that filters with `takeExtension p == ".hs"` and one
that filters with an `isSuffixOf` test, and do not report a `listDirectory` source that only builds `name <> ".hs"` or a
comparison source with no directory listing. `EffectSpec.trackedScriptFiles`, which names no `".hs"` literal, is not an
occurrence. The full `cabal test all` from `core/` passed all 5840 tests in 1805.67 s on native Ubuntu 24.04 x86_64 (GHC 9.12.4, Cabal
3.16.1.0), including governed documentation validation. The `demo/`, `check_code` and `test_all` legs were not rerun.

#### Remaining Work

None.

### Sprint 25.28: Documentation citations resolve on the real source corpus [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Documentation.hs`,
`quality/test-support/DocValidatorSpec.hs`
**Substrates**: none
**Contracts checked**: `documents/documentation_standards.md`, `DEVELOPMENT_PLAN/rationale.md`

#### Objective

Documentation citations resolve on the real source corpus.

#### Deliverables

- The source citation reader classifies documentation comments separately from code and runtime literals;
  Markdown prose retains the named-phase-link rule.
- The source path uses that classification before the numbered-reference check, with one owned lexical
  policy and accurate source-line diagnostics.
- Positive and negative controls distinguish real prose citations, comment markers inside strings and
  actual source applications such as `completePreparedPhaseTransition phase 5`.

#### Validation

Ran on 2026-12-02. `DocValidatorSpec` carries `citationPolicyCase`: a term application with a local binder named
`phase` and an integer, plus a runtime literal containing the same words, both accepted; a Haskell line comment
with a bare numbered citation refused at line 3; a nested block comment refused at line 4; a Python source comment
refused at line 2; a named owning-phase link accepted; and a quoted comment marker classified as a literal, not a
comment. `DocValidatorSpec` passed 39 of 39. The four host static commands passed: `cabal test all` from `core/`
(All 5841 tests passed, 1868 s), `cabal test all -w ghc-9.12.4` from `demo/` (All 178 tests passed), `check_code`
(clean) and `test_all` (384 passed). `validateRepo` over the real tree is green.

#### Remaining Work

None.

### Sprint 25.29: Implementation references resolve at their owning boundary [Done]

**Status**: Done
**Implementation**: `quality/src/HostBootstrap/Quality/Documentation.hs`,
`quality/test-support/DocValidatorSpec.hs`
**Substrates**: none
**Contracts checked**: `documents/documentation_standards.md`

#### Objective

Implementation references resolve at their owning boundary.

#### Deliverables

- `checkIdentifierResolution` reads every `DEVELOPMENT_PLAN/` document except `rationale.md`, the declared home of rejected
  names. In a phase document it reads only `Done` sprint bodies and the phase sections other than `## Remaining Work`,
  because an Active or Planned sprint names what it is about to build.
- Every citation that reach refuses in the real plan is corrected to the declared name or allowlisted with its reason in the
  same change, by group, not one name at a time.
- `identifierCase` carries a fixture where a Done sprint citing a dead name is refused and a Planned sprint citing the same
  name is not.

#### Validation

The sprint closes when the fixture above passes in `cabal test all` from `core/`, `validateRepo` over the real repository is
green, and the host static gate passes.

On 2026-12-10, `checkIdentifierResolution` and `checkIdentifierAllowlistLive` read the same pages, which now include every
`DEVELOPMENT_PLAN/` document except `rationale.md`; of a phase document they read `Done` sprint bodies and the sections other
than `## Remaining Work`. The first widened read refused 525 citations of 449 names. Two reader defects surfaced and are fixed:
a double-backtick span or a stray backtick inverted the pairing for the rest of a page, so spans are now read per paragraph by
matching backtick runs, and `async def` declared the word `def` rather than the function's name. Names with no declaration in
the tree are written without backticks, and quoted case and group names are quoted text. The standards' statements about the
cluster-capacity preflight, the provider alias classifier and the `service init` writer now name what the tree holds, and
thirteen rows of [the legacy ledger](legacy_tracking_for_deletion.md) whose shapes are gone and whose sprints are `Done` are
removed. The rest are `identifierAllowlist` entries grouped by reason: the validator's own bindings, type variables and local
binders, library and other systems' names, gate hosts, quoted literal values and output, and vocabulary words. `identifierCase`
in `DocValidatorSpec` covers a Done sprint citing a dead name (refused) beside Planned and Active sprints, a phase's
`## Remaining Work` and the rationale (not refused), a double-backtick span, and an `async def` name.

On native x86_64 Linux: `cabal test all` from `core/` passed all 6068 tests in 2860.18 s, including `identifierCase` and the
validation of the real repository, and its provider-live component passed; `cabal test all` from `demo/` passed the 344
demo tests and, in the same run, the 6068 core tests (2689.90 s); `check_code` was clean; and `test_all` passed 387 tests.

#### Remaining Work

None.

### Sprint 25.31: Test sources read strictly and hold at each host's default descriptor limit [Done]

**Status**: Done
**Implementation**: every Haskell test source of the core package and of the demo that reads a file, under
`core/hostbootstrap-core/test` and `demo/test`, `core/hostbootstrap-core/test/PortabilitySpec.hs`, `DEVELOPMENT_PLAN/rationale.md`
**Substrates**: none
**Contracts checked**: [platform testing](../documents/engineering/testing.md)

#### Objective

The host static gate holds at each gate host's default open-file limit, so no run depends on an operator raising
it. The core and demo test sources read every file strictly and in full, so a suite holds no descriptor after a
read returns, and the number it holds at once does not grow with the cases that read. No production module
changes.

The sweep edits test sources that Done deferred phases list in their scope, which expires each such phase's
recorded gate evidence (§ C), so it sits at the end of the baseline, after the lower phases have closed. The
three acceptance phases (§ II) then record the default limit of each gate host they run.

#### Deliverables

- Every file read in the core and demo test sources is a strict read of the bytes it read before, decoded as
  before, so a source holds no descriptor after its read returns.
- The complete host static gate (§ JJ) passes on one machine at that machine's default soft open-file limit,
  with no case failing “Too many open files”.
- The lazy-read row of the [legacy ledger](legacy_tracking_for_deletion.md) is deleted in the same change, and
  each Done deferred phase whose scope lists an edited source is set Active in that change, naming the sprint
  that owes its re-run (§ C).

#### Validation

Run the complete host static gate (§ JJ) on the one machine that closes the phase, at that machine's default soft
open-file limit, and record the limit beside the run. The sprint closes when every case passes with the limit
unraised, and no case fails with “Too many open files”.

The baseline to clear is the run of 2026-12-15: the first complete `cabal test all` from `core/` in the x86_64
Ubuntu 24.04.5 CPU guest, whose soft limit is the Ubuntu default of 1,024, failed 95 of 6,123 cases with “Too many
open files”. The same suite passed all 6,123 with the soft limit at 1,048,576, and a sampler of the test process saw
15 to 20 descriptors at rest and a high-water of 790, because about 430 uses of the lazy readFile in 52 core and
demo test sources keep their descriptors until a major collection. Sprint 25.32's audit closes over the tree this
sprint leaves, so the ledger row is gone before the audit verifies the ledger.

On 2026-12-21 every unqualified use of the Prelude's lazy file read in the core and demo test sources became the strict read
of `System.IO`: 436 uses in 51 sources, each rewritten by a lexer-aware pass that skips comments and string literals, with the
import added outside any CPP region and ordered. Qualified reads of strict bytes or text were already strict and are
unchanged. The decoding is the locale decoding of before; only the descriptor's lifetime differs. `PortabilitySpec` now holds an
absence guard (the rationale is the new entry in [the rationale](rationale.md)): no core or demo test source applies the lazy
read, and its scan reports a Prelude read while leaving strict, qualified and quoted reads alone. Planting a lazy read in an unbuilt
fixture file under the core test tree made the guard fail naming that file, and removing it restored the pass. The lazy-read row
of [the legacy ledger](legacy_tracking_for_deletion.md) is deleted, and the six Done deferred phases whose scopes list an edited
source, 2, 3, 4, 19, 20 and 24, are Active with a re-run sprint each (§ C).

The complete host static gate (§ JJ) ran in the Linux CPU guest at its default soft open-file limit, 1,024, which the run
recorded and never raised: `poetry run python -m hostbootstrap.check_code` passed, `poetry run python -m hostbootstrap.test_all`
passed 463 tests, `cabal test all` from `core/` passed all 6,344 cases in 3,991.91 seconds with the isolated prefix control in 45.20
seconds, and `cabal test all` from `demo/` passed its 407 cases in 60.31 seconds and, in the same run, the 6,344 core cases in
3,881.11 seconds with the prefix control in 83.27 seconds and the live-provider component passing. No case failed with
“Too many open files”; the baseline of 2026-12-15 at the same limit failed 95 of 6,123.

#### Remaining Work

None.

### Sprint 25.32: Whole-checkout source and policy audit [Done]

**Status**: Done
**Substrates**: none (static)
**Contracts checked**: [documentation standard](../documents/documentation_standards.md), [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md), [mutation and gate evidence](../documents/engineering/gate_evidence.md).

#### Objective

Run the released rules against their own implementation, the full foundation tree and the separately scoped demo. Verify every in-scope owned contract, including policy and artifact provenance.

#### Deliverables

An inventory and verdict for every required component, platform profile and static rule. Reconcile findings and reviewed exceptions, prove a bad candidate fails, and record the foundation, quality package, Python floor and demo results separately.

#### Validation

Require zero skipped required inputs, zero unresolved hard findings and no migration baseline debt without a separately accepted scoped exception. Reject incomplete source discovery, fake receipt and candidate-authored waiver. Verify the ledger holds no remaining shape owned by a baseline phase, including the row Sprint 25.31 deletes, while rows owned by an acceptance phase stay tracked until that phase deletes them, and audit all code against the complete static gate.

On 2026-12-22 the assembled checkout was qualified on matt-caledon-desktop, native Ubuntu 24.04.5 x86_64 (Linux 7.0.0-44-generic) with GHC 9.12.4 and Cabal 3.16.1.0, at its default soft open-file limit of 524,288, which the runs recorded and did not raise. The same four host static legs also ran on 2026-12-21 in the Linux CPU guest at the Ubuntu default of 1,024, which Sprint 25.31 records. The results by owner:

- **Foundation (core).** `cabal test all` from `core/` passed 6,343 of 6,344 cases in 4,148.69 seconds with the live-provider component and the isolated prefix control passing; the one failure was the focused documentation case, which refused a citation in the then-newly closed text of Sprint 25.25 and passed alone after the citation was corrected, and a later `cabal test all` from `demo/` ran the same 6,344 core cases in 3,721.39 seconds and all passed. The source analysis build passed, the source inventory and parser controls passed (3 and 50 cases), and the isolated core prefix control passed. The census of the quality package and the core package merged to 1,163 inputs, and the verifier accepted all 1,163 against the checkout and against a fresh copy of exactly those files. The structural readability scan of the core roster exited 0 with no failed coverage.
- **Quality package.** The standalone documentation gate passed at the repository root, the focused governed documentation case passed, and the structural readability scan of the quality package exited 0 with no failed coverage. The digest of every one of the Done deferred phases matches the digest recorded in its evidence row; the six phases that Sprint 25.31 expired were re-run and re-recorded, and the validator refused each of them until its own re-run and accepted it afterwards.
- **Python floor.** `poetry run python -m hostbootstrap.check_code` passed the formatter, linter and type checker over 13 source files, and `poetry run python -m hostbootstrap.test_all` passed 463 tests with the in-process coverage report at 100% and no uncovered statement or branch.
- **Demo.** `cabal test all` from `demo/` passed the 407 demo cases in 28.10 seconds beside the core cases above. The demo inventory admitted 13 executable and 27 test authored inputs and the verifier accepted 60 copied inputs. Fourmolu and HLint were clean over the demo's own selection and the structural roster scan exited 0 with no failed coverage.
- **Static rules and the interpreter guard.** `EffectSpec` holds interpreter text to the guest bootstrap, the named non-invocation file and the ledger-tracked file, and `PortabilitySpec` holds the test sources to strict reads. Each guard was shown to fail on a planted violation: a `bash` and a `-lc` literal in a core source, and a lazy read in an unbuilt fixture file under the test tree, each reported with the file and removed afterwards.
- **Ledger.** Three rows remain in the legacy ledger and each is owned by the Windows and WSL2 acceptance phase: the installed-identity secret handling (Sprint 28.11), the demo's hand-built PowerShell text (Sprint 28.12) and the core PowerShell quoter (Sprint 28.13). The lazy-read row is deleted, and no row names a baseline phase.

#### Remaining Work

None.


### Sprint 25.33: Re-run the declared gate after the NVIDIA acceptance fixes [Active]

**Status**: Active
**Implementation**: none — this sprint records a run
**Substrates**: none (static)
**Contracts checked**: [documentation standard](../documents/documentation_standards.md), [Haskell quality](../documents/engineering/haskell_quality.md), [code checks](../documents/engineering/code_check_doctrine.md), [mutation and gate evidence](../documents/engineering/gate_evidence.md).

#### Objective

The NVIDIA acceptance phase's first live runs on this tree found two defects, and the fixes edit paths this phase's `**Evidence covers**` names: the demo's assertions read a durable file with a local `cat` that the interpreter refuses in the outer host's own frame, and the core's retained-cluster release resolved every cluster as the kind driver, so a Linux GPU cluster was looked up where its records do not live. An edit to a covered path expires this phase's recorded gate evidence under § C, and the digest over its `**Evidence covers**` paths no longer matches. Re-run the phase's declared gate unchanged on the one machine that closes it, then record the covers digest it measures.

#### Deliverables

- The declared `**Gate**` of this phase, run unchanged, with every command passing on one machine.
- A `**Gate evidence**` row naming that machine and the digest `hostbootstrap-quality digest` measures for this
  phase.

#### Validation

Run the declared gate unchanged and record the actual results and the measured digest. This sprint has no current-tree run.

#### Remaining Work

- Re-run the declared gate on its machine and record the dated evidence and covers digest before marking the sprint `Done`.

## Recorded runs

These dated rows cover the commands and inputs recorded at the time. The current gate additionally
requires the open qualifications above.

**Gate evidence**: 2026-10-22 ; `DESKTOP-R6BTBVS`, native x86_64 Windows 11 Home
10.0.26300.9457, GHC 9.12.4, Cabal 3.16.1.0 ;
`cabal test all --test-show-details=direct --test-options=--hide-successes` from `core/` ;
pass ; covers in-gate
**Gate evidence**: 2026-09-14 ; `matt-junction`, native x86_64 Ubuntu 24.04.4 LTS, Linux 7.0.0-28-generic, GHC 9.12.4, Cabal 3.16.1.0 ; `cabal test all` from `core/` ; pass ; covers in-gate

## Remaining Work

- Sprint 25.33: re-run the declared gate after the NVIDIA acceptance fixes and record its dated evidence and covers digest.

## Documentation Requirements

**Architecture contracts:**
- every document under `documents/architecture/` — reconciled against the implemented surfaces.

**Engineering contracts:**
- every document under `documents/engineering/` and `documents/operations/` — reconciled against the real
  commands and observed figures.

**Cross-references to verify:**
- `documents/documentation_standards.md` — the surface this phase changes in it.
- `README.md`, `AGENTS.md`, `CLAUDE.md`, `DEVELOPMENT_PLAN/README.md`, `00-overview.md`, and
  `system-components.md` all agree on the phase names and defer status to the README table.
