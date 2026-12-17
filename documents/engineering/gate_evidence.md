# Validation evidence and test costs

**Status**: Authoritative source
**Supersedes**: N/A
**Referenced by**: [engineering index](../README.md)

> **Purpose**: Specify what qualifies a test, a mutation kill, a resumed sweep and a phase verdict.

## TL;DR

Run a full suite only when the working phase declares it. A phase claims only the tests and effects
its gate actually observes. Register the expected cases, qualify their assertions with controlled
mutations, and require a final clean run whenever the phase declares a full suite.

## Current Status

The foundation has registered test cases, isolated harness runs, compile-fail controls, a supervised mutation
executor that classifies one source edit of one run-owned candidate (see the
[harness workflow](../architecture/harness_workflow.md#mutation-execution)), and a supervisor-owned journal that
admits or refuses one attempt on what the supervisor itself observed (see
[run evidence](../architecture/harness_workflow.md#run-evidence)). Markdown evidence rows and coverage
digests record scoped observations. A pure resume selector reads the journals of one sweep and chooses the observed
failures first, the cases that never ran second and one whole-run confirmation only after a clean sweep, and an
admitted whole run alone completes the sweep (see
[repair and resume](../architecture/harness_workflow.md#repair-and-resume)). Driving that selector from the test
command is an implementation obligation of the
[test command owner](../../DEVELOPMENT_PLAN/phase-20-test-and-context-commands.md).

## Validation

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
[Foundation evidence rules](../../DEVELOPMENT_PLAN/development_plan_standards.md#nn-evidence-and-what-cannot-count-as-it)

## Mutation testing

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

The governance phase owns positive/negative document fixtures and a small genuine mutation of an enforcement predicate using
its own minimal test machinery. For example, disabling forward-dependency rejection must make the rule's
negative-control test fail for the expected reason. Editing a fixture to contain a bad link tests the validator
input. Disabling its ability to reject the bad link tests whether the validator's *tests* notice. Later phases
can supply richer scheduling and isolation without becoming prerequisites of this first proof. Keep each
campaign scoped to its phase and affected invariants.

## Full-suite execution and repair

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
