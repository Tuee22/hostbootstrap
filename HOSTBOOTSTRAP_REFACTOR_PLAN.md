# Hostbootstrap refactor plan

**Status**: Proposal for adoption after the current foundation is complete
**Supersedes**: The standalone Haskell readability proposal
**Canonical homes on adoption**: [Documentation standards](documents/documentation_standards.md), [development-plan standards](DEVELOPMENT_PLAN/development_plan_standards.md), [derived project standards](documents/engineering/derived_project_standards.md), [testing](documents/engineering/testing.md)

> **Purpose**: Give any Haskell project a common way to document its design, build it in dependency order, check its code, and demonstrate that its tests can detect a broken implementation.

## Recommendation

Ship a versioned Haskell quality component with hostbootstrap. Use it to validate hostbootstrap itself, its
worked consumer in `demo/`, and independently located downstream projects. Give every project its own readable
documentation standard, development-plan standard, source tree and acceptance cases. Put the common rules, their
implementation, and their positive and negative controls in hostbootstrap. A consumer declares its roots,
components, services, phase owners and additional checks. An upgrade to the common policy is a reviewable
change.

**Phase 0 delivers the whole documentation suite and passes the complete documentation gate.** Write the
architecture, public contracts, operations, test strategy, acceptance criteria and entire ordered plan at that
point. Later phases implement those contracts and record what they validated in their phase documents. Run the
fast documentation checks again after recording evidence. A phase can close without rewriting a word of the
design it implements.

Reserve an expensive full-suite invocation for a phase whose declared gate expressly requires it. Use exact case
selection for repairs, a record of which cases still need to run, and one fresh unfiltered confirmation after a
clean sweep. Every web service has routed Playwright E2E coverage. Every project qualifies its important tests
with mutations. macOS, Ubuntu and Windows 11 each have native acceptance obligations.

This proposal supplies the decisions to integrate into the [existing plan](DEVELOPMENT_PLAN/README.md). That
index remains the execution queue. The milestones below describe dependencies and tests for the revised build
recipe. They confer no completion status.

**Find a policy** · [Survey](#what-the-cross-project-survey-found) ·
[Project layout](#project-layout-and-policy-ownership) · [Phase 0 and ordering](#the-phase-0-contract) ·
[Generated files](#source-builds-and-the-git-boundary) · [Haskell policy](#haskell-coding-policy) ·
[AST checker](#the-hostbootstrap-ast-checker)

**Find a gate or adoption step** · [Gate scopes](#one-quality-implementation-with-explicit-gate-scopes) ·
[Evidence controls](#what-qualifies-a-validation-result) · [Mutation testing](#mutation-testing-is-standard) ·
[Full-suite repair](#full-suite-execution-and-repair) · [Web services](#web-services-and-playwright) ·
[Demo](#the-worked-demo-is-the-reference-consumer) · [Platforms](#first-class-hosts-and-substrate-acceptance) ·
[Delivery order](#implementation-order-and-acceptance-gates) ·
[Migration](#migrating-an-existing-haskell-project)

## What the cross-project survey found

The survey covered the live working trees of the foundation and seven prospective consumers. It compared entry
documents, both standards where present, phase gates, Cabal or other package layouts, checker source, test entry
points, and representative fixtures or browser cases. All eight have `documents/documentation_standards.md`.
Seven have `DEVELOPMENT_PLAN/development_plan_standards.md` and tracked Haskell source. The eighth has a single
root development plan and a Python/TypeScript application. Its browser and migration experience is relevant even
without a Cabal package. These are source-inspection findings. A documented target or a dated receipt was not
counted as a fresh execution.

| Surveyed implementation | Practice worth adopting | Decision for the common standard |
| --- | --- | --- |
| Foundation with a separate Cabal core, Python bootstrapper and worked consumer | The documentation validator checks status harmony, backward dependencies, identifiers, links, evidence coverage and deliberately broken miniature repositories. Style checks already enter through the builder. | Extract its reusable rules. Supply its hard-coded package roots, host contracts and identifier exceptions through an explicit foundation profile. |
| Haskell infrastructure CLI with a reviewed mutation catalog | A mutation is bound to a source change, a test path and the assertion expected to fail. The classifier distinguishes build failure, isolation and test outcomes. | Require a green original and an independently observed intended failure in an isolated, built variant. Keep live acceptance on the unmodified application. |
| Python launcher with native Haskell components | The gate design assigns cases and mutants to owners, compares collected and executed identities, and reserves the verdict for a supervising process. Its testing-cost method repairs one failing node before continuing. | Take the identity checks and repair procedure. Make the selection for closure depend on the phase contract, so a routine check never becomes implicit permission to run everything. |
| Haskell infrastructure library with a document linter and mutation driver | A positive documentation tree plus declarative edits tests individual rule IDs. The native mutation driver distinguishes timeouts, invalid builds and surviving variants. The doctrine separates closure sets from the full inventory. | Require both accepting and refusing fixtures per rule, bounded runs and explicit closure selection. Platform-specific process supervision belongs behind a native adapter. |
| Routed service with multiple accelerator environments | Its browser tests exercise login, user isolation, WebSocket errors, uploads and real service outcomes. Its validation doctrine assigns independently failing groups to the phase that introduced them. | Use a service and journey inventory with explicit dependencies. A broken later browser group cannot suppress an earlier producer's verdict. |
| Multi-backend workload with a browser result reporter | A CommonMark-based checker resolves headings and canonical owners. The browser reporter binds results to catalog rows, workload identity and run identity. Its validation doctrine distinguishes target campaign behavior from implemented capabilities. | Compare planned, collected and finished rows. Keep large reports and generated attestations outside Git. Publish narrow, human-authored closure summaries. |
| Multi-language Haskell CLI with native backends | Its check-code entry delegates to a lint aggregate. Its testing policy uses semantic parity and temporary test data so a clean checkout can run without generated transcripts. It also illustrates the cost of a separate, copied CLI doctrine. | Keep semantic oracles and native-backend extensions. Depend on a released policy and typed extension surface for shared behavior. |
| Web application with a single plan and several language runners | End-to-end cases exercise operator tutorials, user roles, session expiry, multi-tab updates and cleanup. Its general code checker also invokes formatters that can edit files. | Admit a single-plan starting point for migration. Require read-only checks and an explicit edit/format action. Keep browser assertions at the user boundary. |

Three conflicts matter in practice. Some suites routinely run everything, others select a phase's owned cases.
Some check in generated reference, snapshots or attestations, others recreate them in scratch directories. Some
keep progress in architecture pages as well as the plan. Adopt **phase-scoped execution, authored inputs only in
Git, and one status index with local phase evidence**. These choices let a fresh checkout validate Phase 0
without a product binary, generated reference, historical run directory or later implementation.

## Project layout and policy ownership

Use this layout for a conventional consumer. In a multi-package workspace the Cabal components each retain their
own source roots. The quality component must discover and validate those roots. Hostbootstrap retains its root
Poetry project, `core/` workspace and independent `demo/` workspace.

```text
README.md                         orientation and supported entry points
AGENTS.md / CLAUDE.md             thin agent entry documents
documents/
  README.md                       taxonomy and topic owners
  documentation_standards.md      adopted common policy and local scope
  architecture/                   domain, boundaries, public contracts
  engineering/                    code, testing, build and release
  operations/                     use, recovery and platform requirements
DEVELOPMENT_PLAN/
  README.md                       sole cross-phase status table
  development_plan_standards.md   adopted plan policy and local contracts
  00-overview.md                  construction order and responsibilities
  system-components.md            component and contract ownership
  rationale.md                    decisions and rejected designs
  legacy_tracking_for_deletion.md migration removals and their owners
  phase-0-….md                    one file per contiguous phase
app/Main.hs                       thin executable entry
src/                              project library and interpreters
test/                             authored cases, assertions and fixtures
cabal.project / <project>.cabal   workspace, components and warning policy
docker/                           authored derived image inputs, when used
playwright/                       web journeys, when a web service exists
```

1. **Hostbootstrap owns the common release.** Ship the normative common text, rule IDs, schemas, checker,
   formatter configuration and control fixtures from the same source release. Make the documentation and plan
   standards independently readable offline, including at Phase 0. Resolve the release through an authored
   dependency declaration and verify its identity. A developer's home directory, a mutable remote default branch
   or a running container is an unsuitable authority.
2. **Each project owns its contract.** Both standard files are human-authored adoption documents. Name the
   common release, how to read its packaged standards, the local taxonomy, source roots, supported substrates,
   web surfaces and owners. Local rules may tighten or add domain checks. Validate configuration against a
   closed schema, reject unknown keys, unrecognized versions, missing roots or an overlay that disables a
   mandatory rule. Use one declaration as the version authority and validate any visible references against it.
3. **Each rule has one home.** Use the standards for normative rules, the index for orientation, topic pages for
   design and operations, and phase files for completion. Each shared rule declares which violations the checker
   detects, the proof cases for it, and what still needs human review. A new consumer adds configuration and
   cases without copying a validator or introducing consumer names in shared code.
4. **Keep the command boundary.** A Haskell project contributes an admitted project specification, step plan,
   test cases, services, config and extra checks. Keep the single selected project executable, the Python
   pre-binary discovery/build floor and the inherited command vocabulary. A library-only or multi-package
   project can add a thin adapter package selecting one executable while retaining its domain libraries, tools
   and tests in their own components. Foreign-language work stays in its native toolchain behind the project's
   checks. [Derived project contract](documents/engineering/derived_project_standards.md),
   [project binary guide](documents/engineering/authoring_project_binaries.md),
   [language boundary](documents/architecture/python_haskell_boundary.md)

## The Phase 0 contract

**Completeness has a concrete test.** Starting with just the authored documents, plan, adopted policy and
minimal governance runner, a reader can locate every promised capability, its target semantics, the phase that
constructs it, prerequisites, failure behavior and the gate that will prove it. The whole document tree exists.
Every internal link and anchor resolves, every normative topic has one owner, and the entire documentation
checker runs successfully. Empty pages, placeholder links and a list of pages to write later fail this gate.

Write the target and its stable identifiers as a contract. Give each planned capability one owner and declare it
as a target before it is implemented. Bind claims of *current* commands, paths, identifiers or successful
executions to observations appropriate to their owner. A Phase 0 target may name a future module in a typed plan
field or example. A live link must already resolve. A statement that the module exists today requires its
declaration. At adoption, move changing implementation status out of topic pages into the plan and link to the
responsible contract by name. This keeps the architecture useful while implementation is incomplete.

| Material | Required at Phase 0 | Allowed on ordinary later closure |
| --- | --- | --- |
| Governance and project documentation | Complete standards, taxonomy, architecture and boundaries, operator guidance, platform matrix, test and mutation policy, service journeys and generated-output rules for the declared scope | Read and validate. Record an unforeseen design change through its original owner. |
| Plan definition | All phase objectives, dependency edges, gate inputs, test subjects, resource classes, mutation obligations, sprint deliverables and documentation requirements | Implement the defined slice. Its documentation requirement normally says to verify alignment and update its validation record. |
| Progress and evidence | Phase and sprint records exist. Future work has honest status and a specified gate. Evidence is required for completed work only. | Update the sprint's Validation, Remaining Work and status, phase Gate evidence, phase Remaining Work and the matching summary row. |
| Current implementation checks | Validate actual declarations for subjects present in the completed prefix. Exercise the full documentation rule set, including evidence and source-reference rules, on owned positive and negative fixtures. | Validate concrete source/adoption claims as the owning implementation comes into existence. Later gates give evidence for that integration. |

**Provide a real documentation-only entry point.** Build a small Cabal quality package that can run against an
explicit project root before the product or its Python launcher exists. For hostbootstrap's own clean-room
prefix, its minimal package, required document rules, harness and fixtures belong to the governance owner.
Consumers use the released tool at Phase 0. Put expensive product compilation, provider discovery, browser
installation and live service availability outside its dependency graph. Extend the existing validator while
preserving its live tests and read-only behavior. The current gate is specified as `DocValidatorSpec` inside the
core suite. Selecting a test from a binary that still has to build later product modules would leave the
dependency unresolved. [Governance phase](DEVELOPMENT_PLAN/phase-0-governance-and-documentation-standards.md),
[current validator](core/hostbootstrap-core/src/HostBootstrap/DocValidator.hs)

Keep Phase 0's verdict separate from implementation conformance as the checkout grows. The docs-only checker
reads every governed page and validates target references against authored contracts. A later phase's
source-binding check can fail when the implementation diverges. That failure belongs to the implementation
owner. If a later edit makes a page itself invalid, fix the edit and rerun the documentation check. Require
source-backed assertions for completed implementation claims in the phase that owns them. This separation keeps
the full Phase 0 check executable with zero product modules.

**Check the whole document set.** Parse Markdown structure, link references, anchors, duplicate headings, fenced
examples and relative paths using defined CommonMark/GFM semantics. Validate UTF-8, canonical naming, header
fields and values, taxonomy, owner uniqueness, root-entry agreement where both agent guides exist, and whether
referenced files are inside their declared scope. Use curated conceptual consumers for `Referenced by`. Example
text and code fences must have explicit parsing semantics. A link, identifier, command or file named as live
must resolve at its claimed boundary. Read-only drift checks must never fix their own input. Use target
declarations with bounded scope and owners so an entire page cannot opt out of verification.

**Enforce well-ordered construction.** For phase *n*, take the transitive closure of its gate's packages,
programs, policy release, selected cases, test data, generators, services, platform requirements and cleanup.
Every project-owned input belongs to phases 0 through *n*. Only strictly earlier phases may be dependencies. For
each reusable producer, test with its own small real client or fixture. Let the first actual consumer prove
adoption in its own phase. Exercise the earlier gate in a clean prefix and in a checkout containing a
deliberately incomplete later component. The selection and verdict for the earlier contract must agree. Use
phase ownership to select inputs before build and discovery, including Cabal workspace resolution. A filter on
the results of building or starting everything is too late.

The plan builds the final design in numerical order. A later phase may extend a contract at an extension point
that Phase 0 already describes. A planned reversal, deletion of a shape an earlier phase prescribes, or later
task to complete essential documentation means the recipe needs repair before execution. Rewrite the original
owner constructively and renumber when dependencies move. Track legacy shapes found in an *existing checkout*
against their removal owners. Keep the supported contracts and their names stable across numbering changes. Keep
only `Planned`, `Active` and `Done`, and work the lowest eligible active phase. Terminal hardware phases each
stand alone. [Well-ordered construction and honest completion](DEVELOPMENT_PLAN/development_plan_standards.md)

**Updating evidence is part of closing the phase that ran.** Record date, host and substrate, actual entry point
and selection, candidate and policy identity, expected and observed outcomes, cleanup, and any external receipt
identifier. Set `Remaining Work` to `None.` only after the declared gate passes. Update phase header and index
together. Rerun the fast static documentation checks on the edited tree. Designate only the defined progress
fields as mutable for evidence identity. Hash the semantic contract, gate and selection inputs separately.
Validate the actual bytes and contents of progress fields on every documentation check. Excluding an entire plan
directory from checks would allow a changed gate to masquerade as a bookkeeping edit.

For example, recording a successful routed test in its phase and changing that phase's status must leave Phase 0
`Done`. Removing that test from the declared gate must change the gate identity and invalidate its dependent
proof. Breaking a link in the evidence must fail documentation validation until fixed. A genuinely wrong Phase 0
design or a broken Phase 0 checker returns to the governance owner. Ordinary validation entries, recurring
static checks and refinements already specified by the contract do not reopen it. Preserve hostbootstrap's
existing deferred-phase rule for changes to covered implementation inputs. No evidence can authenticate itself
by including its own final digest.

## Source, builds and the Git boundary

Track human-authored source, tests, expectations, schemas, generator specifications, build declarations and
documentation. **Do not version binaries or generated files.** This includes native executables/libraries,
bytecode, generated bindings and clients, bundled web assets, rendered charts, generated reference pages and
snapshots, tool output, dependency stores, lock/freeze outputs under this repository's policy, coverage,
screenshots, browser traces, mutation reports and validation journals. A checked-in phase summary is authored
evidence. The runner's raw output belongs in a private run directory or external artifact store. Preserve the
existing Git-history boundary for agents.
[Source and state exclusions](documents/engineering/gitignore_guardrails.md),
[repository instructions](AGENTS.md)

Give each generator an authored input set, output root and regeneration entry point. Register producers and add
ignore rules. Build into an ignored or run-owned directory, verify expected outputs in scratch, and run from
clean source with empty output directories. Author small semantic fixtures or expectations independently.
Generate large datasets and test inputs in temporary storage. Publish exportable HTML or binary releases outside
the source repository with their source identity. Where a legacy standard embeds generated inventories inside
tracked Markdown, keep a handwritten contract and link to the generator or published reference. Build and
compare the derived view in scratch.

Enforce both sides of the rule. Audit the Git index (including already tracked or force-added files) against
producer roots, output patterns and binary/content classification. Also inventory actual working-tree source,
including new and modified files, for quality gates. Inspect file contents and declared producers for renamed
binaries or generated text outside the expected root. Reject unclassified artifacts and report their owning
path. Never confuse an executable permission bit with a binary format. On builds whose context lacks Git
metadata, verify the upstream audited source manifest and its binding to the copied inputs. Test a previously
tracked ignored output, a renamed binary, a generated text file, a legitimate authored fixture, and a clean
build that leaves tracked inputs untouched. A matching ignore pattern alone proves none of these properties.

## Haskell coding policy

| Concern | Common rule | How to check it |
| --- | --- | --- |
| Domain model | Represent alternatives with closed sums, independent quantities with specific types, validated inputs with smart constructors and hidden constructors. Use type indices for meaningful program-controlled transitions. Treat external state as an observation that may fail or change. | Build with exhaustive-pattern warnings. Test accepted and refused inputs. For a promised static boundary, compile a positive client and a negative client that fails for the intended reason. |
| Pure decisions and effects | Keep parsing, planning, state transitions and result classification total where possible. Interpret typed effects at narrow boundaries. Pass explicit dependencies and structured arguments. Render typed errors once at the user boundary. | Exercise real pure functions with unit and property tests. Check import/export boundaries. Prove filesystem, process, network and service claims at those boundaries. |
| Failure and lifetime | Distinguish invalid input, unsupported capability, refusal and unexpected I/O failure. Preserve cancellation. Use scoped acquisition, bounded retries and deadlines, supervised children and observed cleanup. Make partial failure or retry leave consistent state. | Inject ordinary values into pure decisions. Test interrupt, timeout, retry, cleanup and contention using the actual boundary the claim covers. |
| Public interfaces | Keep `Main` thin. Give exported operations useful signatures and explicit exports. Hide implementation modules through Cabal boundaries where the type guarantees depend on it. Keep library entry points usable by existing callers. | Compile a real client against the public interface. Check all declared components under the project's warning stanza. |
| Tools and style | Use the family GHC pin, a common Cabal warnings stanza and `-Werror` for first-party libraries, executables, tests and benchmarks. Start from the foundation's Fourmolu configuration. Select HLint hints by policy and expose their severity. | Run formatting in check mode, lint, compile with warnings enabled and apply the structural rules below. Changes to config, hints and parser support are policy changes. |
| Behavioral tests | Use named pure examples, properties, parser tests, bounded real integration and compile-fail controls according to the claim. A Tasty tree with HUnit and QuickCheck fits the existing Haskell suites. Unit coverage alone cannot attest the deployed behavior. | Register cases under stable ownership and exercise the public route as well as the pure kernel. Preserve existing language-specific checks, including the Python floor's Ruff, Black, mypy and configured coverage requirement. |

Use total operations and explicit failure at decoding boundaries. Review partial patterns, unchecked indexing,
`read`, `head`, `fromJust`, `error` and `undefined` as defects in reachable production paths. Make a proven
precondition visible in the type or local exhaustive match. A compiler, a lexical scan, a coverage percentage
and a mutation campaign each answer different questions. A project-specific domain rule belongs in an extension
with a named test, owner and proof boundary. [Type discipline](documents/architecture/unrepresentable_state.md),
[Haskell toolchain](documents/languages/haskell.md)

### Writing readable expressions

Limit how much unnamed computation someone must understand at one use site. Extract a substantial nested
argument, predicate, transformation, branch handler or callback when its name explains the operation. A
single-use helper is worthwhile on those terms. Keep simple selectors and small obvious lambdas inline. Use
`where` for local supporting definitions, `let` near the first use of an intermediate value, and a top-level
helper for an independently meaningful interface. Add local signatures when they clarify a type boundary. Check
the extracted body as well as the caller. A row traversal with a named `prepareRow` is easier to inspect when
the row operation decodes, validates and builds a result.

Choose notation from the flow of values. Use `<$>` or `fmap` for a pure mapping in context, `>>=` for a
contextual value followed by a contextual operation, `>=>` or `<=<` for short same-monad pipelines, `.` for pure
composition and `traverse` or `traverse_` for element-wise effects. Use `do` where a name explains a transition
or several intermediate values remain live. For example, when all three stages return `Either RequestError` and
each failure propagates unchanged:

```haskell
prepareRequest = decodeRequest >=> validateRequest >=> compileRequest
prepareBatch = traverse prepareRequest

placeOrder request = do
    account <- loadAccount (requestAccountId request)
    quote <- priceOrder account request
    saveOrder account quote
    pure quote
```

Review pipelines that mix directions, contain substantial anonymous stages or carry tuples solely to eliminate a
name. Keep a shallow constructor table together. Judge a helper by its name, arguments, captured values and
effect scope. Avoid moving unrelated inputs into a big environment or fragmenting one definition into `step1`,
`step2` and `step3`. Conventional local worker names such as `go` can be clear. Line counts, parenthesis depth,
point-free percentages, operator quotas and the number of helpers are poor substitutes for this judgment.

Preserve effect order, execution count, strictness, laziness, sharing and retention, resource lifetime, error
decoration, recovery, refutable patterns, capture, local generalization and types. Binding an action once and
executing it twice still performs two effects. Reusing its first *result* can change retries, clocks,
allocations or reads. Apply a fish suggestion only if the lambda input is absent from the functions being
composed and the operators and constructors resolve as expected. Check custom bind, shadowing, fixities,
`QualifiedDo` and `RebindableSyntax` before proposing equivalence. Typecheck and run behavioral tests at the
affected scope.
[GHC qualified do-notation](https://ghc.gitlab.haskell.org/ghc/doc/users_guide/exts/qualified_do.html)

### The hostbootstrap AST checker

Own the checker as a Haskell library and diagnostic executable in the foundation's quality package. Package it
for host-native and builder use. Separate it from the runtime dependency graph of a shipped application.
Fourmolu owns layout. HLint supplies established hints and configurable rewrites, including bind and Kleisli
composition. The current foundation suppresses several such hints, including `Use >=>` and `Use =<<`. Evaluate
them as advisory during calibration and keep optional eta reduction subordinate to a useful argument name. Scope
any custom HLint rewrite away from the helper that implements it. Homplexity's function/decision metrics and
Stan's HIE-based inspections are relevant prior art. The proposed per-expression budgets require an explicit
source model. [Current HLint policy](.hlint.yaml),
[HLint hints](https://github.com/ndmitchell/hlint/blob/master/hints.md),
[HLint configuration and limits](https://github.com/ndmitchell/hlint),
[Homplexity](https://hackage-content.haskell.org/package/homplexity-0.4.8.1),
[Stan](https://github.com/kowainik/stan)

**Version the measurements.** Start with these provisional thresholds. A metric must be *greater than* the
stated maximum to trigger its severity. Calibrate against reviewed code before enforcement.

| ID | Metric | Working maximum | Hard maximum | Typical repair |
| --- | --- | ---: | ---: | --- |
| READ001 | Inline expression nodes | 30 | 60 | Name a meaningful intermediate operation or value. |
| READ002 | Normalized computation depth | 3 | 5 | Extract a nested argument or transformation. |
| READ003 | Inline decision depth | 2 | 3 | Name a branch handler or simplify unchanged failure propagation. |
| READ004 | Anonymous callback body nodes | 12 | 24 | Name the element or resource operation. |
| READ005 | Recognized homogeneous pipeline stages | 4 | 7 | Group stages by a recognizable domain operation. Enable after fixity and chain calibration. |

Retain READ006–READ010 as advisory. READ006 finds nested substantial callbacks. READ007 finds two or more
substantial inline arguments to one call. READ008 finds at least two nonoverlapping, structurally identical
subtrees of at least eight nodes. READ009 flags mixed pipeline families or directions. READ010 flags a small
outer body delegating to an unusually large collection of local helpers. Define “substantial” and each advisory
threshold in the versioned rule catalog. Naming, abstraction quality and semantic equivalence remain review
decisions.

**Parser and scope.** Resolve real Cabal components, source directories, per-component extensions, module
pragmas, enabled flags, CPP profiles/includes and available fixities. Cover library, executable, test,
benchmark, private and applicable foreign-generated Haskell inputs according to declared origin. Use a pinned
compatible `ghc-lib-parser` adapter, evaluating `ghc-lib-parser-ex` for helpers. Preserve source spans and
original syntax. A small internal tree supplies a scope index and metrics independent of GHC constructor churn.
Use renamed/typechecked information for rules needing binding identity or types. HIE or optimized Core cannot
stand in for the source notation a reader sees. Required parse errors, unsupported syntax and uncovered required
CPP branches are analysis failures. Report analyzed, explicitly excluded and failed inputs separately, including
the supported platform/configuration for each.
[ghc-lib and its parser example](https://github.com/digital-asset/ghc-lib),
[parser utilities](https://hackage.haskell.org/package/ghc-lib-parser-ex)

**Normalization contract**

1. Variables, constructors and literals cost one node each. A flattened call costs one plus its function and
   arguments. An ordinary infix application costs one plus its operands. A lambda, decision or recognized
   pipeline costs one plus its inline children. Ignore locations, layout, parentheses and transparent wrappers.
   Keep visible type applications for semantics and fingerprints even if size ignores them. Specify how
   patterns, guards, type annotations and every supported expression form are treated. Unknown forms must
   surface a diagnostic.
2. An atom has computation depth zero. A call has depth one plus the largest depth of its function or arguments.
   Thus `f a b c` has depth one and `f (g (h x))` has depth three. Give equivalent standard `$` and reverse
   application `&` the same structure after resolving identity and fixity. Define recurrences for other
   constructs with fixtures before enabling their hard ceilings. Flatten only recognized homogeneous pipelines.
   Count every stage, including anonymous stages and their internal work.
3. Measure declaration right-hand sides, local `let`/`where` bindings, statement expressions, alternative
   bodies, callbacks and computed fields as useful diagnostic regions. A named binding starts its own budget.
   Preserve nesting through inline alternatives, lambdas and guards. A flat multi-alternative case, lambda-case,
   multi-way conditional or set of guards adds one decision layer. Nested decisions in a condition or body add
   depth.
4. Treat source `do` as a sequence. Check each statement and keep long sequences visible as a separate advisory
   footprint. For READ004, aggregate the entire callback across statements and branches, excluding only
   separately checked named implementations. New diagnostic regions cannot make the parent callback disappear.
   Distinguish declarative breadth from computation in tables, records, simple applicative construction and test
   lists. Still analyze computed elements.
5. Group overlapping diagnostics at the smallest actionable region with related metrics. For clone suggestions,
   remove spans, comments and redundant parentheses, alpha-normalize locally bound variables, preserve free and
   referenced binding identities and type applications, then hash nonoverlapping subtrees. Show representative
   locations. Unresolved matches are tentative. Keep general anti-unification and automatic extraction outside
   the initial implementation.

**Diagnostics and trust.** Offer deterministic human text and versioned JSON. Include source-relative path and
span, module/binding, region role, stable fingerprint, rule, metric and threshold versions, measurement, related
measurements, severity, disposition, extraction suggestion, configuration and coverage. For example, READ004 on
the callback passed to `traverse` in `importRows`, at 47 nodes against 12/24, is a hard finding with a concrete
extraction site. Use exit 0 for an accepted selection, 1 for outstanding policy violations and 2 for
configuration, analysis or required coverage failure. A lower-target warning can coexist with exit 0. Define and
test a small policy schema. For example, the following proposed fragment describes one structural rule. It
belongs to the shared checker, separate from HLint configuration.

```yaml
policy_version: 1
metric_version: 1
rules:
  READ004:
    metric: callback_body_nodes
    warning_above: 12
    error_above: 24
gate:
  fail_on_new_or_worsened_errors: true
  fail_on_required_input_analysis_error: true
  fail_on_warnings: false
```

A retained warning can say “READ001, renderStatusTable, 33 nodes. These are atomic entries of one lookup table
reviewed together.” Display the source span for navigation and use the fingerprint for identity. Granting an
exception above the hard ceiling requires the trusted review path.

Analyze complete affected definitions during iteration and the whole required component inventory at its owning
gate. Cache using content, parser, policy, extensions, fixities and CPP configuration. Compute metrics in one
walk where practical. Keep the first release diagnostic-only. The editor or coding agent chooses names and edits
source.

**Baseline and exceptions.** Record reviewed pre-existing hard findings by rule and metric version, module,
enclosing binding, region role, normalized fingerprint, accepted maximum and checker/parser/policy versions.
Match independently of line movement, reject ambiguous matches and expire an exemption when its scope or
structure changes. Gate new and worsened hard findings. An accepted, unchanged legacy finding may remain until
its owner repairs it. Keep retained working warnings visible with a short binding-specific rationale. Review
narrow profiles for generated inputs, DSLs, shallow tables or a resource callback whose shape expresses its
lifetime. A proposed exception needs an independent acceptance record for one rule and scope. An editable
approval field, blanket path exemption or baseline refresh cannot authorize itself.

**Calibration and release.** Review 15–30 accepted, rejected and borderline examples, reserving some for
evaluation. Include a wide shallow case, a small lambda, a record, a DSL, a clear recursive worker, named
pipelines, reused values in `do`, a long callback, deep arguments, mixed operators and meaningless helper
chains. Implement READ001–004 first. Run advisory trials on foundation and representative fixtures, inspect
actual refactors, agree a baseline, then enable each calibrated ceiling. Add READ005 and advisory clones once
their normalization and binding identities are reliable. Put the provisional numbers in the quality component’s
versioned policy data. Phase 0 defines the meanings of the rules, their maturity states and how an independent
review promotes a calibrated rule. Promotion changes a versioned policy input and re-owes its affected checks. A
changed parser or metric needs an explicit impact report and reviewed baseline migration.

Acceptance tests cover 30/31/60/61 nodes and exact boundaries for each other rule, formatting invariance,
standard versus shadowed operators, sequential binds versus nested decisions, a long `do` callback, a helper
checked after extraction, distinct free identifiers, distinct visible type applications, inactive CPP branches
and unsupported required syntax. Assess the usefulness and location of the advice separately from the count.
During ordinary edits, format, lint, inspect the structural report, address hard findings, explain retained
warnings, compile and run focused behavior tests. Report what ran and any policy or baseline edits. If two tools
cause an edit loop, resolve the conflict in policy review. Never weaken a gate in the change it is meant to
evaluate.

## One quality implementation, with explicit gate scopes

Use the same quality library for the Phase 0 executable, the foundation's Cabal tests, the base publisher's
preflight and the inherited project `check-code`. The Python bootstrapper can launch the Cabal component before
a project binary exists. Keep policy decisions in Haskell. Replace the current arrangement in which each
`ProjectSpec` supplies an arbitrary check body with a common mandatory action followed by typed, additive
project checks. Provide an adapter for existing project checks as extensions and test it through the existing
entry point. The bare foundation executable and the base image, which has no selected project, have explicitly
distinct scopes. [Current code-check doctrine](documents/engineering/code_check_doctrine.md),
[demo check body](demo/src/HostBootstrapDemo/Commands.hs), [publisher preflight](hostbootstrap/cli.py)

| Gate | Entry and inputs | Claim and cost |
| --- | --- | --- |
| Documentation | Proposed standalone quality entry, e.g. `cabal run hostbootstrap-quality -- docs --root PROJECT` from a workspace providing the quality package. Resolve the same release for an independent consumer. | Whole governed document set and plan structure. Fast, offline after tool provisioning and safe to repeat on evidence edits. A filtered diagnostic cannot close Phase 0. |
| Code quality | Existing `<project> check-code` in the authenticated builder. Invoke Fourmolu check mode, selected HLint, structural checker, warning-clean component build, shared source hygiene, docs and project/language extensions over a declared inventory. | A read-only source gate. Compile test components as needed. Executing every test or starting services needs its own declared gate. |
| Host static | Keep the four complete-checkout legs in § JJ as one named gate. The two Cabal suites run in their respective `core/` and `demo/` workspaces. The Python checks use the two supported Poetry module entry points. | Native behavior on the named host. Declare the full four-leg gate only where the entire checkout exists and running those suites is expressly due. Earlier phases own narrower selections. |
| Base publication | Existing maintainer preflight, source/build checks, native build, compatibility consumer, registry push, pull and digest smoke. Put the future quality tool in that supply path. | The publication owner's declared gate includes its expensive test legs. A documentation edit never launches publication. Record the actual tool versions and pulled digest for each affected native flavor/arch. |
| Phase behavior | Stable case IDs and dependencies registered in the project test suite. Focused Haskell, Python, mutation and browser cases execute through their supported runners. | A phase owns its selected implementation, behavior, adequacy and cleanup. Missing later applications or hardware cannot make that selection larger. |
| Full or live acceptance | Only a phase declaring the exact aggregate or live matrix. For the worked application, retain the bootstrapper's `test init`, `test run all` and required `project up` routes. | Complete inventory on the specified host, substrate and services. Counts and successful focused runs alone cannot close this gate. |

Today Fourmolu and HLint run in the publisher preflight and derived image, outside the ordinary four-leg host
static gate. Keep those execution boundaries explicit. Test the AST tool's portability natively while running
its project-wide enforcement in the source-quality paths. Include required docs, policy, tests and parser
settings in the authenticated image-build context. Reject an absent declared root instead of silently shortening
a tool's argument list. Preserve prefix-owned source and smoke fixtures for the publisher. If image or
warm-store inputs change during implementation, follow the normal native build, republish and pull contract.
[Static gate definition](DEVELOPMENT_PLAN/development_plan_standards.md#jj-host-portable-static-gate-and-test-harness),
[base image](documents/engineering/base_image.md)

### What qualifies a validation result

**A gate proves a named behavior of a particular candidate under stated conditions.** Keep human-readable gate
declarations, but evaluate a typed description of exact commands/arguments, working directories, tools,
applicable hosts, phase owners, case IDs, fixtures, oracle and expected observations. The current evidence
checker compares command tokens and covered-source digests. Those checks detect drift and malformed records.
Anyone able to edit a result row can also recompute a digest. A closure claim needs a trusted observer of
execution.

| Question | Required control | Fixture that must refuse closure |
| --- | --- | --- |
| What should run? | Derive an independent expected inventory from the reviewed gate contract. Compare with Cabal components, test discovery, public service routes and applicable lane declarations. Require unique, stable case identities, including parameter and browser. | An omitted case, a duplicate ID, an empty selector, a narrowed filter, or an undeclared component. |
| What actually ran? | Have a supervising runner resolve and identify tools and the built candidate, start a fresh attempt, collect per-case completion plus actual exit status, and check finalizers. Bind the result to the current source bytes, including eligible uncommitted and untracked inputs, config, test/oracle digest, policy, dependencies, lane and run ID. | A stale installed binary, an old success from another source, a wrong working directory, an interrupted run or a successful child with a missing required case. |
| Who observed success? | Exercise the public entry or real pure function. Use independent expectations and observable outputs. For external claims, check with a real client, kernel or provider readback. Keep adjudication and receipt storage outside the product's write authority. Authenticate receipts crossing a trust boundary with a verifier the subject cannot modify. | A child printing a success marker, a product reporting its own health while the route is unavailable, or a receipt issued for a different run or host. |
| Did the test discriminate? | Pair a known-good subject with a controlled bad one and assert the exact rule, behavior or diagnostic. For compile-fail cases, compile a healthy sibling with the same dependencies and match the expected diagnostic on the intended construct. | Both examples fail because a tool is missing, an unrelated import fails, or the oracle calls the same implementation to compute its answer. |
| Did everything finish? | Reconcile planned, collected, started and terminal IDs. Preserve failures, timeouts, cancellations, unsupported capabilities, skips and missing evidence distinctly. Observe release of run-owned resources. | Missing teardown, unexpected skip/xfail, flaky retry reported as a clean pass, incomplete group or an absent GPU labeled as a successful GPU run. |
| Can the candidate weaken the gate? | Verify a trusted release or separately reviewed revision of rules, runner, fixtures, expected inventory, exclusions and baseline. Record policy deltas. Run validator controls against changes to the gate itself. | Deleting the sole negative control, moving a case outside discovery, a candidate-authored waiver, or changing a profile to hide the failing branch. |

Printed success, a nonce, a signature and a green parent exit each have a limited meaning. A signature
identifies the issuer. It cannot certify an observation the issuer never made. State who controls the host,
toolchain, runner, oracle and review policy. Locally editable, unsigned summaries can report local runs. Release
or cross-host claims require independently verifiable receipts or an independent rerun. Keep raw outputs private
and bounded. Attribute environment failures honestly, verify cleanup even on failure, and never turn an
unobserved platform effect into a pass. Controlled fixtures may prove a pure decision about an external result.
Keep test-only success branches, crash switches and execution overrides out of production. A fake executable on
the product's search path cannot prove that the real tool works.
[Foundation evidence rules](DEVELOPMENT_PLAN/development_plan_standards.md#nn-evidence-and-what-cannot-count-as-it)

### Mutation testing is standard

Every phase declares the important invariant it introduces, the observed behavior that would change if it broke,
and the test capable of detecting that change. Maintain reviewed mutation definitions in authored source or a
small catalog with stable IDs. Bind each to an owner, exact target/preimage, one intended change, relevant build
configuration, selected test and expected assertion. Prioritize validators and evidence admission, public
refusals, type boundaries, cleanup, state transitions, persistence, routing and user-visible outcomes. Expand
the catalog as behavior grows. Treat a mutation score as a diagnostic alongside the list of surviving
obligations.

1. In an isolated workspace for the **actual working-tree candidate**, build the original and run the exact
   selected test successfully. Verify the target and selector each match as declared. Use independently written
   expected values or observable effects.
2. Apply one mutation to that workspace. Verify the intended diff, rebuild the affected component, identify the
   artifact actually exercised and run the same test with the same oracle. Use run-owned state, bounded
   resources and observed cleanup. Keep mutated artifacts out of release images and external live deployments.
3. Count a behavioral mutant as **killed** only when the variant builds, the intended case runs, and the
   designated assertion detects the fault. Record **survived**, **reviewed equivalent**, **compile-invalid**,
   **timeout**, **infrastructure/analysis error**, **wrong assertion** or **not run** separately. Invalid,
   missing or inconclusive executions give no kill credit. Fix surviving required mutants by testing the missing
   observation or by independently reviewing genuine equivalence.
4. Prove the mutation runner with a known kill, a real compiled survivor, a compile-invalid variant, an
   unrelated failure and a failed cleanup. Changing a mutant, observer, selector, gate or relevant
   implementation re-owes the affected controls. Publish counts by outcome and owning invariant. A denominator
   lowered by deleting surviving mutants cannot satisfy the gate.

Phase 0 owns positive/negative document fixtures and a small genuine mutation of an enforcement predicate using
its own minimal test machinery. For example, disabling forward-dependency rejection must make the rule's
negative-control test fail for the expected reason. Editing a fixture to contain a bad link tests the validator
input. Disabling its ability to reject the bad link tests whether the validator's *tests* notice. Later phases
can supply richer scheduling and isolation without becoming prerequisites of this first proof. Keep each
campaign scoped to its phase and affected invariants.

### Full-suite execution and repair

The phase gate is the authority to start a full suite. “Before finishing,” “after editing tests,” a convenience
wrapper, an available host, or an ordinary static recheck provides no independent trigger. Declare the exact
inventory, prerequisites, lanes, budgets and what counts as closure before execution. Associate each approved
full selection with its phase and gate identity. The managed runner should refuse an aggregate request without
that declaration, and report its expected cases, prerequisites and cost before acquiring resources. A wrapper
that transitively starts the full suite has the same cost and authorization rule. Keep routine selectors
available through the normal harness. Use exact Tasty paths through the owning Cabal test component, pytest node
IDs through the supported Python module runner, and Playwright case/project selectors within the run-owned
service fixture. Enumerate before running and verify exact matches. Extend the inherited test runner’s internal
selection where today's public case covers multiple rows. A diagnostic selector that silently reacquires and
runs the whole matrix defeats the repair procedure. Identify each Haskell case by component and full test path,
each Python case by node ID, and each browser case by service, journey, variant and engine.

1. **Start the declared run.** Freeze its expected case IDs and dependency order. The run-owned journal records
   passes, observed failures and cases that have never completed, including tests blocked by failed setup. Treat
   setup and teardown as observed obligations. Keep attempt IDs and selection separate from the full-run
   verdict.
2. **Repair only observed failures.** After making a fix, rerun only those failing IDs through the same harness,
   with the minimum setup needed. Each must pass. If another fails, fix it and rerun that case. Restarting the
   complete suite here wastes the successful work.
3. **Resume only what did not run.** Once the observed failures pass, run the previously unrun cases whose
   prerequisites now hold. Continue from that set, repeating the failure/repair step as necessary. Preserve
   successes across process or observer restarts. A retry-eligible result needs an actual successful execution.
   A missing receipt, partial case or interrupted setup leaves work outstanding.
4. **Reconcile the sweep.** Require a successful observation for every ID in the expected inventory and no
   missing group or unresolved failure. Earlier passes are progress for diagnosis across the repair sequence.
   Preserve their source identities. If discovery, tests, fixtures or the contract changed, reconcile
   added/changed identities as outstanding, record removals for review, and never combine incompatible host or
   matrix obligations. This sweep is the condition for attempting a confirmation.
5. **Confirm from the beginning.** Only after a clean sweep, perform one fresh, unfiltered full run for the
   phase on the final unchanged candidate and its specified environment. A clean initial full run already
   satisfies the requirement. If confirmation fails, save its actual results and return to step 2. A phase can
   close on the complete successful invocation and its cleanup. Stitching together results from several
   revisions cannot produce that verdict.

For example, if cases A and B pass, C fails and D/E never start, run C after the fix, then D/E. If D fails,
repair and rerun D and finish E. Only then run A–E together on the final candidate. If some independent cases
already finished past the first failure, resume from the journal's outstanding set, not a guessed position in
printed output. Test the scheduler with this example, multiple failures, an empty selection, changed collection,
interrupted writes and concurrent attempts. Journal writes must be atomic and attempts must never overwrite
another run's result.

## Web services and Playwright

Every web service registers its externally observable HTTP, UI and supported realtime behavior, the actors who
can use it, and the project phases that introduce it. Map those contracts to Playwright journeys. The gate
checks coverage in both directions: every promised journey has an executable case and every required case ran
against the built service at its declared route. Services with no browser UI still use Playwright's request
client against their actual HTTP interface. For a UI contract, drive a browser and assert what the user sees. A
project without a web service declares an empty service inventory and validates that against its
component/deployment model.

| Surface, where offered | Required examples |
| --- | --- |
| Navigation and main work | Start from the supported entry URL, navigate by a user-visible control, perform the principal workflow, assert the result, and revisit or reload to check intended persistence. |
| Authentication and authorization | Use real login, logout and expiry paths. Exercise role boundaries, denied operations, user isolation and a second independent browser context. |
| Forms, APIs and state changes | Exercise valid and invalid input, domain errors, stored effects and their readback. Include retries, duplicate requests and recovery when the service promises them. |
| Realtime, failure and lifecycle | Drive the actual connection, observe updates and reconnection, verify degraded or unavailable dependencies and cleanup. Exercise browser-visible handling of server failures. |
| Browser and deployment matrix | Run applicable UI journeys on Chromium, Firefox and WebKit. Enumerate any additional supported device, configuration or service variants and state what behavior differs. Bind engine, project, case and deployment identities in the result. [Playwright projects](https://playwright.dev/docs/test-projects) |

Use stable role/label locators or explicitly owned test IDs, observable readiness and bounded condition-based
waits. Isolate test data, sessions, ports and resources per run. Diagnose using bounded redacted traces in
private output. Live acceptance uses the deployed production path and real dependencies for the asserted
behavior. A local intercepted response can prove a UI reaction in a separately labeled component test.
Port-forwarding past the ingress, mocked login, screenshots alone or an HTTP 200 without the required state
cannot close a routed journey. Refuse unexpected skip, `only`, missing browser, zero collection and unreported
outcomes. A retry is diagnostic until the affected behavior passes the required clean confirmation.

## The worked demo is the reference consumer

The demo already has an independent Cabal workspace, project executable, typed configuration, image-build check,
Haskell tests and a Playwright suite that reaches the deployed Kind service. The browser configuration names
three engines. The suite checks tab presence, budget, the configurable message and accelerator behavior. The
Haskell launcher currently maps a successful Playwright process exit directly to `AssertionPass`. The demo has
no project-local documentation suite or development-plan directory in the surveyed tree. These facts provide
concrete acceptance work. [Demo checker and browser launcher](demo/src/HostBootstrapDemo/Commands.hs),
[browser cases](demo/playwright/tests/demo.spec.ts),
[browser configuration](demo/playwright/playwright.config.ts)

| Deliverable | Proof required of the demo |
| --- | --- |
| Independent governance | Author `demo/README.md`, agent entry guidance, `demo/documents/README.md`, `demo/documents/documentation_standards.md`, topic pages and a complete `demo/DEVELOPMENT_PLAN/` including its own standards, index and Phase 0. Explain the actual demo's contracts and what each platform proves. Run the common docs checker with the demo as root. The foundation's earlier governance gate uses its own fixture. A broken demo link is attributed to the demo. |
| Consumer wiring and readable code | Preserve `demo/cabal.project` and the selected executable. Apply the released-quality interface to every required demo component through `demoCheckCode`, then run the applicable web-language checks. Include the policy and authored docs in the builder context. Review large callbacks in the command/configuration modules, register any accepted pre-existing debt and make at least one representative improvement with behavior preserved. A hard structural violation and a missing source root must each fail through the real check-code entry. |
| Hygiene and reproducible build | Build the Haskell-to-web bridge, web bundle, native binary and deployable inputs from authored sources in a clean consumer workspace. Exercise the tracked-output audit and verify that running the application, browser suite and mutations leaves source unchanged. |
| Mutation and evidence | Bind a genuine budget or route mutation to a failing public assertion, and a weakened checker to its negative control. Prove a survivor and an invalid build are classified correctly. Run the product's public tests against the original candidate. A wrong binary, stale run ID, absent variant or dropped result must prevent a successful closure. |
| Browser completeness | Assert the actual contents of Overview, Budget and Status, both configured message variants, accelerator success with the observed backend on supported hardware and the real unavailable response on CPU. Exercise the durable marker's absent/read/write/method-refusal behavior and route errors through the public service. Isolate marker state. Test browser-facing behavior and request-only endpoints at their appropriate levels. Keep daemon ingress private. Use an independent case/engine/variant census and terminal results in addition to the Playwright exit status. [Public routes](demo/src/HostBootstrapDemo/Web/Server.hs), [rendered UI](demo/web/src/Main.purs) |
| Real operation and cost policy | Demonstrate a selected failing case, repair, resumption over outstanding cases and final authorized confirmation. Exercise the configured bootstrapper, image, service and teardown. Run the existing full worked-demo matrix only in its declared validation phase. Record what ran in the demo plan and the foundation's adoption phase at their respective scopes. |

The demo passes adoption when the same shared tools accept it as an independently selected project root, the
same tools reject intentionally broken consumer fixtures, and a fresh consumer can follow its documents without
inheriting a path, an exemption or a copied checker from the foundation checkout.

## First-class hosts and substrate acceptance

| Host | Native obligation | Additional acceptance |
| --- | --- | --- |
| macOS | Build host-native with the pinned toolchain. Run the documentation tool, AST tool and declared static gate on the outer host. Test native process, path, encoding and cleanup behavior. | Exercise the supported Linux CPU realization. Exercise Apple Silicon/Metal and its service/browser result on the actual Apple hardware when declared. |
| Ubuntu | Run the same native obligations on supported x86_64 and arm64 Ubuntu hosts. | Exercise native Linux CPU. Run provider/KVM or NVIDIA-specific obligations on the declared capable machine. A CPU receipt proves only CPU behavior. |
| Windows 11 | Build and run the same tools and native static cases as Windows processes. Cover drive and UNC paths, separators, spaces, Unicode, long paths, process lifetime, file replacement and cleanup under Windows semantics. | Exercise the supported WSL2 Linux CPU and applicable Windows CUDA paths separately. A guest or a Linux container does not provide native Windows coverage. |

Use host-native path handling for host files and explicit POSIX handling for guest paths. Use
repository-relative normalized names in inventories, bytes for source hashing, explicit UTF-8 for authored text
and the repository's LF policy. Declare supported CPP/build configurations and cover each required branch on a
capable host. Assert typed refusal on a host where a capability is unavailable. Keep the positive live proof
owed on the owning hardware. Record OS, architecture, toolchain, actual substrate and relevant hardware in the
evidence. Set per-leg budgets from real gate measurements, allocate run-owned resources and give long runs
durable supervision and an exit sentinel where the harness requires them. Keep each hardware acceptance
independently terminal so collecting Apple evidence can never demand unfinished Windows work.
[Portability acceptance](DEVELOPMENT_PLAN/phase-29-host-portability-acceptance.md),
[Windows long runs](documents/engineering/durable_windows_runs.md)

## Implementation order and acceptance gates

Integrate this design into the constructive plan when the current development work is complete. Assign each
deliverable to the phase that first introduces its contract, adjusting the owners' objectives and gates in
place. Put a new prerequisite at its numerical dependency position, renumber successors and update links/status
together. Keep terminal acceptances last. Do not append a phase that undoes the existing architecture, or treat
open phases as already validated. Split implementation sprints at the existing production Haskell/module budget.
The following are work packages for that edit, not a second status table.

| Sequence and owner | Deliverable and permitted inputs | Gate the owner must declare |
| --- | --- | --- |
| 0 · Governance | Complete foundation documentation, final common policy text, migration guide and contracts for all later work. Factor the standalone documentation package, its minimal runner, fixtures, scope schema and governance mutation into the governance prefix. Consumers' own Phase 0 uses the packaged release. | Run the complete docs gate on the prefix and the literal project root. Validate a fresh consumer-shaped fixture, an incomplete later component, an evidence-only update, a malformed update, a changed normative gate, and the expected governance mutant kill. No product, demo or external service dependency. |
| 1 · Quality tooling | Implement Cabal component/source discovery, checked-in artifact controls, a parser adapter, normalized measurements, diagnostics and case identities. Use small fixtures owned here. Calibrate READ001–004, introduce trusted baselines and scoped exceptions, then qualify READ005 and the advisory rules. | Warning-clean build, positive and negative component/AST/hygiene controls and real targeted kills. Test checker self-application. Missing required input and altered policy must produce the specified nonzero outcomes. |
| 2 · Test harness and evidence | Extend the existing suite registry and harness with owned selectors, mutation execution, independent expected rosters, run journals, evidence admission, repair and confirmation. Define browser result ingestion using a small owned HTTP service and Playwright cases. | Run named scheduler, gate-integrity, interruption and mutation controls plus a bounded real routed fixture. Verify refusal of stale, partial or wrong-engine evidence and the A–E resumption example. A general full product suite is unnecessary here. |
| 3 · Foundation integration and distribution | Wire the common checks into the foundation, `ProjectSpec`, publisher preflight, source manifests and derived builder. Supply policy data and checker at one identifiable release. Preserve existing core contracts, the bootstrap floor and supported Python entry points. | Run the declared prefix-specific static and image compatibility gates using the publisher's own representative consumer. If base inputs are affected, run native build/publish/pull and digest-bound smoke on each affected available architecture. |
| 4 · Worked consumer adoption | Supply the entire independent demo contract, including its Phase 0 and ordered implementation gates, then exercise it via the same public interfaces a downstream project uses. Demonstrate docs, code quality, mutations, browser matrix and generated-output checks. | Run the demo adoption proofs above, the declared four-leg completed-checkout static gate, and the expressly budgeted `test init`, `test run all` and `project up` on its baseline substrate. Record the actual observations and cleanup. |
| Terminal · Native and hardware acceptance | Apply the common host matrix and existing independent substrate contracts. Each host owns its native evidence. Each specialized phase owns at most its declared additional substrate. | For each phase, execute exactly its declared gate on its named host/hardware, including applicable routed E2E. Keep absent capabilities outstanding. Record and remeasure covered inputs independently for deferred evidence. |

Apply that ordering to the existing owners when redrafting the plan:

- The [governance phase](DEVELOPMENT_PLAN/phase-0-governance-and-documentation-standards.md) owns the final
  suite and every documentation rule needed for its green gate. Move any planned authorship or policy definition
  now deferred to [documentation reconciliation](DEVELOPMENT_PLAN/phase-25-documentation-reconciliation.md) into
  governance. A later integration audit may check already-authored contracts against the assembled system. It
  may not finish writing the design or supply a missing Phase 0 validator.
- The [core scaffolding phase](DEVELOPMENT_PLAN/phase-2-haskell-core-scaffolding.md) owns warning-clean
  component boundaries and the native test harness floor. The
  [run-ownership phase](DEVELOPMENT_PLAN/phase-19-test-harness-and-run-ownership.md) and
  [test command phase](DEVELOPMENT_PLAN/phase-20-test-and-context-commands.md) supply the supervised run,
  selectors and resume semantics at the boundary that first needs them. The
  [service runtime phase](DEVELOPMENT_PLAN/phase-22-service-runtime.md) proves its reusable service boundary
  with its own fixture.
- The [base image phase](DEVELOPMENT_PLAN/phase-23-base-image-and-warm-store.md) packages and qualifies the
  shared quality tools. The [worked demo phase](DEVELOPMENT_PLAN/phase-24-worked-demo.md) proves downstream
  adoption. Existing hardware and portability phases close last, against their expressly declared gates.

The foundation's document suite at 0 describes how the demo and downstream suites work. The demo's *own*
complete documentation suite is its first deliverable when the worked consumer is introduced. The earlier
governance phase proves reuse with its own fixture. Building the eventual demo or scanning its future source at
Phase 0 would violate the ordering this plan requires.

## Migrating an existing Haskell project

1. **Inventory the existing contract.** Identify public commands and libraries, Cabal components, foreign
   backends, services, supported platforms, data and upgrade semantics, documentation owners, checkers, test
   IDs, mutation obligations and generated or tracked artifacts. Map each item to “preserve”, “adapt” or an
   explicitly owned removal. Capture current behavior with independent examples. Existing completion labels do
   not carry across as proof.
2. **Write the complete local Phase 0.** Keep the two familiar standards paths and `src/` convention. Adopt the
   common release, publish the final architecture and gate contracts locally, and turn a single-file plan or
   competing queues into the ordered plan and one status index. Run the complete standalone doc gate before
   introducing a dependency on the project executable. Validate documents from the consumer root in a clean
   workspace.
3. **Adopt the foundation through Cabal.** Select the adapter executable and compatible GHC, declare the core
   and quality dependencies at the same immutable hostbootstrap revision, and supply the local domain
   implementation through the project spec. Independent consumers use an immutable remote package reference.
   Only the in-repository demo uses sibling source. Use one host-compatible `cabal.project` inside and outside
   containers, the published native base where applicable, and hostbootstrap's supported bootstrap/configuration
   flow. Preserve existing library APIs and user-visible behavior at their declared adapters.
   [Cabal adoption example](documents/engineering/derived_project_standards.md#worked-compliant-dockerfile-and-cabalproject)
4. **Migrate checks by behavior.** Put shared docs, code and source hygiene under the common gate. Register
   remaining domain and language checks explicitly. Compare positive and deliberately failing cases through old
   and new entries before retiring duplicated validators. Map each public invariant to a test and relevant
   mutant. Introduce browser journeys for every web service. Replace generated Git inputs with authored
   generators and clean-build verification.
5. **Prove the conversion.** Validate a clean source-only build, selected domain and integration tests, expected
   mutations and native host behavior. Exercise all declared services from an actual client. Run a full suite
   only in the phase that names it, using the repair protocol above. Update phase records and rerun fast static
   checks. Remove legacy implementations in their owning migration slice after parity is proven. Downstream
   services, business logic and project-specific policies remain project-owned.

**Completion condition.** A new adopter can start with documentation alone, run the same hostbootstrap checker,
build a native Haskell project on all three host families, add project checks without weakening common ones, and
reproduce the documented gates from authored source. A reviewer can determine exactly what a green result
proves, which failures the tests can detect, which cases ran on which platform, and which evidence is still
owed. The worked demo must demonstrate the entire contract before the refactor is marked complete.
