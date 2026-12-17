# Haskell source quality

**Status**: Authoritative source
**Supersedes**: N/A
**Referenced by**: [engineering index](../README.md)

> **Purpose**: Define the common Haskell coding policy, structural metrics and acceptance rules.

## TL;DR

Use total domain types, small named computations and a narrow effect boundary. Fourmolu checks layout,
HLint checks selected idioms, and the shared source-AST rules measure unnamed computation. This policy
applies to foundation code, its checker, the worked demo and downstream Haskell components.

## Current Status

The Cabal warning stanzas, formatter and linter are in use. The quality package supplies
`hostbootstrap-readability` through its `source-analysis` flag. The
[core scaffolding phase](../../DEVELOPMENT_PLAN/phase-2-haskell-core-scaffolding.md) records its
calibration and source enforcement status.

## Coding rules

| Concern | Common rule | How to check it |
| --- | --- | --- |
| Domain model | Represent alternatives with closed sums, independent quantities with specific types, validated inputs with smart constructors and hidden constructors. Use type indices for meaningful program-controlled transitions. Treat external state as an observation that may fail or change. | Build with exhaustive-pattern warnings. Test accepted and refused inputs. For a promised static boundary, compile a positive client and a negative client that fails for the intended reason. |
| Pure decisions and effects | Keep parsing, planning, state transitions and result classification total where possible. Interpret typed effects at narrow boundaries. Pass explicit dependencies and structured arguments. Render typed errors once at the user boundary. | Exercise real pure functions with unit and property tests. Check import/export boundaries. Prove filesystem, process, network and service claims at those boundaries. |
| Failure and lifetime | Distinguish invalid input, unsupported capability, refusal and unexpected I/O failure. Preserve cancellation. Use scoped acquisition, bounded retries and deadlines, supervised children and observed cleanup. Make partial failure or retry leave consistent state. | Inject ordinary values into pure decisions. Test interrupt, timeout, retry, cleanup and contention using the actual boundary the claim covers. |
| Public interfaces | Keep `Main` thin. Give exported operations useful signatures and explicit exports. Hide implementation modules through Cabal boundaries where the type guarantees depend on it. Keep library entry points usable by existing callers. | Compile a real client against the public interface. Check all declared components under the project's warning stanza. |
| Tools and style | Use the family GHC pin, a common Cabal warnings stanza and `-Werror` for first-party libraries, executables, tests and benchmarks. Start from the foundation's Fourmolu configuration. Select HLint hints by policy and expose their severity. | Run formatting in check mode, lint, compile with warnings enabled and apply the structural rules below. Changes to config, hints and parser support are policy changes. |
| Behavioral tests | Use named pure examples, properties, parser tests, bounded real integration and compile-fail controls according to the claim. A Tasty tree with HUnit and QuickCheck fits the existing Haskell suites. Unit coverage alone cannot attest the deployed behavior. | Register cases under stable ownership and exercise the public route as well as the pure kernel. Preserve existing language-specific checks, including the Python floor's Ruff, Black, mypy and configured coverage requirement. |

Use total operations and explicit failure at decoding boundaries. Review partial patterns, unchecked indexing,
`read`, `head`, the partial Maybe accessor, `error` and `undefined` as defects in reachable production paths. Make a proven
precondition visible in the type or local exhaustive match. A compiler, a lexical scan, a coverage percentage
and a mutation campaign each answer different questions. A project-specific domain rule belongs in an extension
with a named test, owner and proof boundary. [Type discipline](../../documents/architecture/unrepresentable_state.md),
[Haskell toolchain](../../documents/languages/haskell.md)

## Writing readable expressions

Limit how much unnamed computation someone must understand at one use site. Extract a substantial nested
argument, predicate, transformation, branch handler or callback when its name explains the operation. A
single-use helper is worthwhile on those terms. Keep simple selectors and small obvious lambdas inline. Use
`where` for local supporting definitions, `let` near the first use of an intermediate value, and a top-level
helper for an independently meaningful interface. Add local signatures when they clarify a type boundary. Check
the extracted body as well as the caller. A row traversal with a named row preparation function is easier to inspect when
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
qualified do-notation and rebindable syntax before proposing equivalence. Typecheck and run behavioral tests at the
affected scope.
[GHC qualified do-notation](https://ghc.gitlab.haskell.org/ghc/doc/users_guide/exts/qualified_do.html)

## The hostbootstrap AST checker

Own the checker as a Haskell library and diagnostic executable in the foundation's quality package. Package it
for host-native and builder use. Separate it from the runtime dependency graph of a shipped application.
Fourmolu owns layout. HLint supplies established hints and configurable rewrites, including bind and Kleisli
composition. The current foundation suppresses several such hints, including the bind and fish hints. Evaluate
them as advisory during calibration and keep optional eta reduction subordinate to a useful argument name. Scope
any custom HLint rewrite away from the helper that implements it. Homplexity's function/decision metrics and
Stan's HIE-based inspections are relevant prior art. The proposed per-expression budgets require an explicit
source model. Current HLint policy (`.hlint.yaml`),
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
   application `&` the same structure after resolving identity and fixity. An ordinary infix application,
   a recognized pipeline or a standard applicative constructor adds one layer over its deepest child.
   Decisions, lambdas and sequences use the deepest child computation and preserve decision depth
   separately. Flatten only recognized homogeneous pipelines. Count every stage, including anonymous
   stages and their internal work.
3. Measure declaration right-hand sides, local `let`/`where` bindings, statement expressions, alternative
   bodies, callbacks and computed fields as useful diagnostic regions. A named binding starts its own budget.
   Preserve nesting through inline alternatives, lambdas and guards. A flat multi-alternative case, lambda-case,
   multi-way conditional or set of guards adds one decision layer. Nested decisions in a condition or body add
   depth.
4. Treat source `do` as a sequence. Check each statement and keep long sequences visible as a separate advisory
   footprint. For READ004, aggregate the entire callback across statements and branches, excluding only
   separately checked named implementations. New diagnostic regions cannot make the parent callback disappear.
   Distinguish declarative breadth from computation in tables, records, simple applicative construction and test
   lists. When every element needs at most five nodes and one computation layer, a list, record,
   alternative table or resolved applicative constructor counts the largest element plus one container
   node at the use site. Computed elements retain individual checks and callbacks retain the aggregate node count.
5. Group overlapping diagnostics at the smallest actionable region with related metrics. For clone suggestions,
   remove spans, comments and redundant parentheses, alpha-normalize locally bound variables, preserve free and
   referenced binding identities and type applications, then hash nonoverlapping subtrees. Show representative
   locations. Unresolved matches are tentative. Keep general anti-unification and automatic extraction outside
   the initial implementation.

**Diagnostics and trust.** Offer deterministic human text and versioned JSON. Include source-relative path and
span, module/binding, region role, stable fingerprint, rule, metric and threshold versions, measurement, related
measurements, severity, disposition, extraction suggestion, configuration and coverage. For example, READ004 on
the callback passed to `traverse` in a row importer, at 47 nodes against 12/24, is a hard finding with a concrete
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

Run `hostbootstrap-readability` from the `quality/` Cabal workspace with the `source-analysis` flag.

```bash
cabal run -fsource-analysis hostbootstrap-readability -- \
  --root .. --package core/hostbootstrap-core/hostbootstrap-core.cabal \
  --catalog quality/policy/readability.json --sources quality/scopes/core-readability.txt --json
```

The sources roster selects project-relative paths. For shared files, put a tab and a top-level binding
name after the path to select its entire definition, including local bindings. Repeat the path with
distinct names to select several definitions. The full source must parse and each selected definition
must exist. The JSON report includes source configuration, coverage and per-rule dispositions.
The checker accepts Cabal flag overrides and an explicit Cabal architecture and OS. Its help lists
those options and the paired review file and digest arguments. Obtain the acceptance record and its
SHA-256 from the independent review channel. The review pins the configuration and versions and names
one file, binding, region fingerprint and rule per decision. Exceptions carry an expiry date.

**Calibration and release.** Review 15–30 accepted, rejected and borderline examples, reserving some for
evaluation. Include a wide shallow case, a small lambda, a record, a DSL, a clear recursive worker, named
pipelines, reused values in `do`, a long callback, deep arguments, mixed operators and meaningless helper
chains. Implement READ001–004 first. Run advisory trials on foundation and representative fixtures, inspect
actual refactors, agree a baseline, then enable each calibrated ceiling. Add READ005 and advisory clones once
their normalization and binding identities are reliable. Put the provisional numbers in the quality component’s
versioned policy data. The documentation standard defines the meanings of the rules, their maturity states and how an independent
review promotes a calibrated rule. Promotion changes a versioned policy input and re-owes its affected checks. A
changed parser or metric needs an explicit impact report and reviewed baseline migration.

## Validation

Acceptance tests cover 30/31/60/61 nodes and exact boundaries for each other rule, formatting invariance,
standard versus shadowed operators, sequential binds versus nested decisions, a long `do` callback, a helper
checked after extraction, distinct free identifiers, distinct visible type applications, inactive CPP branches
and unsupported required syntax. Assess the usefulness and location of the advice separately from the count.
During ordinary edits, format, lint, inspect the structural report, address hard findings, explain retained
warnings, compile and run focused behavior tests. Report what ran and any policy or baseline edits. If two tools
cause an edit loop, resolve the conflict in policy review. Never weaken a gate in the change it is meant to
evaluate.
