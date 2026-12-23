# Phase 19 — Test harness and exclusive run ownership

**Status**: Done
**Depends on**: Phase 18 (recovery and migration)
**Substrates**: linux-cpu
**Gate**: `cabal test all` from `core/`, plus on a realized linux-cpu host
`cabal test hostbootstrap-core:test:hostbootstrap-core-test --test-options='--pattern recovery-interruption'`
from `core/`
Also run the isolated mutation, journal recovery, receipt and exact repair-selection controls on owned candidates.
**Gate kind**: deferred
**Gate evidence**: 2026-12-22 ; matt-caledon-desktop, native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic, and its dedicated x86_64 Ubuntu 24.04.5 Linux CPU guest with Linux 6.8.0-151, nested KVM and Incus 6.0.0, both with GHC 9.12.4 and Cabal 3.16.1.0 ; workstation `cabal test all --test-show-details=direct --test-options=--hide-successes --test-options=--color=never` from `core/` (6,343 of 6,344 in 4,148.69 s at soft descriptor limit 524,288, the one failure being the focused documentation case that refused a citation in newly closed text and passed alone after the citation was corrected, with the isolated mutation, recovery, receipt, and exact repair-selection controls, plus passing provider and quality components) and guest `cabal test hostbootstrap-core:test:hostbootstrap-core-test --test-options='--pattern recovery-interruption'` from `core/` (21 of 21 in 99.68 s at soft descriptor limit 1,024) ; pass ; covers 2f800947dff763f02a59ccb7a41152767d2b6e9eb04c40089c9f9b91f63efaf0
**Evidence covers**: `quality/scopes/19.yaml` `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Harness.hs` `core/hostbootstrap-core/src/HostBootstrap/Harness` `core/hostbootstrap-core/internal/harness-lifecycle` `core/hostbootstrap-core/test/RecoveryInterruptionSpec.hs`

> **Purpose**: Make a test run an exclusively owned transaction whose failures are isolated per variant and
> whose cleanup cannot delete foreign or concurrently replaced state.

## Phase Objective

A test run mutates real infrastructure, so it needs everything the lower phases built: an exclusive mode, a
recoverable lease, clause-holding ownership of the objects it generates, and a sweep that resolves whatever a
killed predecessor left. What this phase adds is the engine on top: per-variant isolation, a structured report
card, and a cleanup driven by receipts rather than by paths.

The harness has no route to Production. The command constructs and retains one exact Harness `ProjectPlan`
for each admitted variant, then gives the engine an opaque lifecycle over that plan. A project's `TestSuite`
owns only the safety probe, assertion-environment opener, typed case matrix, per-case assertion, and
post-reverse absence assertion; it receives no lifecycle callback or Production planning path. The exact plan
is retained through lifecycle interpretation, while the demo's cluster profile, durable root, and port terms
still enter through its independently derived run profile. Making those terms exact plan projections belongs
to the [worked-demo phase](phase-24-worked-demo.md).

The [worked demo](phase-24-worked-demo.md) owns the consumer adoption of this phase’s Harness registration and assertion verdicts.
This phase’s gate exercises the reusable contracts in core.

## Sprints

### Sprint 19.1: Exclusive run ownership [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Harness.hs`,
`core/hostbootstrap-core/internal/harness-close/HostBootstrap/Harness/Ownership/Internal.hs`,
`core/hostbootstrap-core/test/AuthoritySpec.hs`,
`core/hostbootstrap-core/test/HarnessSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`

#### Objective

One bracket that owns everything a run touches, in one order.

#### Deliverables

- In order, a run takes the project-wide liveness lock and holds it for the whole run; sweeps every abandoned
  run; evaluates the project-supplied Production-state safety probe; takes the Harness mode and its lease in
  one compare-and-swap with the sibling-config safety recheck inside it; takes ownership of its own
  `.test_data/<runId>` generation; and takes ownership of its generated sibling config. Production
  reverse-root kernels take the same liveness lock name on the same store, so contention on it is refused
  with a message naming a held liveness lock, not a second test run.
- On exit it settles **both** owned objects and only then closes the lease and releases the mode, because the
  sweep enumerates incomplete *leases* and a record outliving its own lease is unreachable forever — see
  [rationale.md](rationale.md). A refusal or exception between the mode compare-and-swap and data-root
  ownership still reclaims the run's data-root record and closes its fresh lease and mode before the bracket
  returns, so a refused run never leaves the project held in Harness mode.
- When the body throws, the bracket still runs that settlement and hands its verdict to the engine together
  with the body's exception, so an unresolved release is never reported as a clean one.
- The shared data-root parent is scaffolding: created if missing, never owned, never removed. The run's
  generation is derived from its typed `RunId`, and the sibling directory and the data parent cross the
  ownership boundary as distinct role types, so neither can stand in for the other.
- A conflict on either object is reported and the object left intact; the run's report card carries the row.
- The config existence refusal derives its subject from installed project identity and runs *after* the
  sweep, so an interrupted run's own config is reclaimed before anything can refuse on it, while an operator's
  config still refuses the run and survives it untouched. Two checks hold it: `harnessPreconditions`
  rechecks the sibling `<project>.dhall` inside the mode compare-and-swap, and `acquireOwnedRunConfig` refuses
  an object already at the path before any mutation, closing the window between that recheck and acquisition.
- The Production-state probe also runs after the sweep, while project liveness is still held and before any
  fresh run lease, data root, config, or plan is allocated. Provider state owned by the abandoned Harness run
  is therefore a recovery subject rather than a false Production conflict, and each later variant repeats the
  same recovery-then-safety ordering.

#### Validation

`HarnessSpec` covers the acquisition order, both settlements, the conflict reports, the config-existence
refusal ("an operator's production config still refuses the run, and survives it"), admission after an
abandoned provider release, a hard kill holding each owned object, and a racing-harness probe converging on
one acquisition. Replacement fixtures keep the original directory alive at a sibling path so their new object
has a distinct kernel identity.

The sprint closes when the `HarnessSpec` cases and the `CompileFailSpec` fixture named in Remaining Work
exist and pass, together with the existing ownership cases, under `cabal test all` from `core/` and from
`demo/`.

On 2026-09-17, the replaced-data-root bracket case passes 20 consecutive focused runs. The complete
native Linux gate passes 2,552 core cases in 176.58 seconds, the full demo workspace passes 2,552 core
cases and 151 demo cases, and the Python code check and all 251 Python tests pass. In `hb-linux-cpu`,
the exact recovery-interruption command in the header passes all five real-process interruption cases
and its coverage-manifest check, six tests in 1.18 seconds. The remeasured seven-file covers digest
matches the header; these fixture changes are outside that production/recovery path set.

On 2026-11-30 the ownership admission changes landed, and the full `HarnessSpec`, `CLISpec` and compile-fail groups passed
(198 tests): `runOwned` now settles a refused or thrown data-root acquisition through `reclaimAbandonedDataRoot` and the
terminal close, reporting either failure; `HarnessRunAborted` carries the body's synchronous exception with the
finalizer's verdict while asynchronous exceptions propagate unchanged; the post-sweep Production-state refusal and
`testSafetyPreconditions` are covered; the liveness refusal names any hostbootstrap invocation; and
`SiblingDirectory`/`DataParent` newtypes and a `RunId`-typed `testDataGeneration` (now exported from
`HostBootstrap.Harness.Ownership`) replace the bare `FilePath`/`Text` coordinates, pinned by the
`SwapOwnershipDirectories` compile-fail fixture. The full gate has not yet re-run after these edits.

On 2026-12-04 `HarnessSpec` gained "an asynchronous cancellation after the data root was replaced keeps the owned root and the unresolved
lease", which cancels a run asynchronously once its owned generation was replaced, so the release cannot prove the root. It asserts that the
original generation stays on disk and that a successor is refused as still owning state. It passes alone.

On 2026-12-06 UTC, the ownership finalizer began checking bound close evidence before releasing the data
generation and generated config. The real protected-store cancellation case interrupts after durable resource
acquisition, checks that the resource, data and bound lease survive, and drives the next run's recovery through
the exact release before the data generation disappears.
The cancellation case and both recursive recovery cases passed the focused desktop run in 6.48
seconds. All 1,252 transferred files matched the dedicated CPU guest before its recovery gate.
The guest's declared `recovery-interruption` selector passed all 21 cases in 51.75 seconds on
x86_64 Ubuntu 24.04.5 with Linux 6.8.0-151, GHC 9.12.4, and Cabal 3.16.1.0. It had six vCPUs,
12 GiB of memory, no NVIDIA device or driver-version file, and a soft descriptor limit of 524,288.
The desktop and guest measured `864feceafcbed2b7712219a382024f535deaf7be98276fe3f57ac2b562741780`
over the six covered files. The guest's nested instance inventory was empty, and the guest was stopped.

The full native core workspace passed all 5,945 cases in 2,184.24 seconds. The full demo
workspace gate passed, with the same 5,945 core cases in 2,180.37 seconds. All 1,117 tracked and new
core and demo paths matched the gate checkout. The working-tree documentation case passed in
44.40 seconds, and the covered-source digest remained the one measured in the guest.

#### Remaining Work

None.

### Sprint 19.2: The engine and per-variant isolation [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Harness.hs`,
`core/hostbootstrap-core/internal/harness-lifecycle/HostBootstrap/Harness/Lifecycle/Internal.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/test/HarnessSpec.hs`, `core/hostbootstrap-core/test/CLISpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Run the matrix so one variant's failure does not hide another's result, while a declaratively restart-spanning
case retains one report row across two fresh lifecycle generations of the same run.

#### Deliverables

- Pure stable variant drafts are validated first; then a fresh generative run and lease open for each distinct
  config variant. Cases sharing a variant share its stack, and no later variant starts while the prior lease is
  unresolved.
- Each chosen case carries exactly one engine-classified outcome, so a bring-up failure and an assertion failure
  are distinct rows rather than one aggregate. `runMatrix` records a throwing case body as `LifecycleFailed`
  and a throwing teardown as that case's own `TeardownFailed` row, so neither aborts the remaining cases.
- Cleanup failures are their own rows: a data-root cleanup failure, a generated-config cleanup failure, and a
  mode-close failure are separately named, whether the variant body returned or threw. An exception that
  escapes an entered ownership bracket blocks every later variant exactly as a returned cleanup failure does,
  and the command's generated-config release conflict reaches the card as the `generated-config cleanup` row
  with the variant's assertion rows intact.
- The report card renders every case for every variant, including a suite with no cases. A post-sweep safety
  refusal stops the run before that variant acquires anything: that variant and every later one render as
  `REFUSED` rows naming the refusal, and the rows of variants that already ran are kept.
- The engine consumes one opaque lifecycle supplied by the command and orders forward, assertions, reverse,
  and post-reverse verification without constructing or reopening a project plan.
- Each case declares `AssertOnce` or `AssertAcrossRestart`. After all initial assertions pass, the latter class
  alone drives the opaque lifecycle's intermediate reverse/fresh-forward transition, reopens its assertion
  environment as `AfterRestart`, and merges that result into the case's existing row.
- The final reverse and post-reverse verification still run exactly once. A failed initial assertion never
  requests a restart, and a restart-spanning case whose after-restart assertion did not run carries no `PASS`
  row. A failed restart is classified as a forward failure is — `SafetyRefusal` to `REFUSED`, a marked cause
  to its own row, anything else to `BROKEN` `same-run restart failed: <cause>` — and stays isolated to its
  variant's restart-spanning rows.
- A project's `TestSuite` contains only the safety probe, assertion-environment opener, typed cases, case
  assertion, and post-reverse absence assertion. It receives neither lifecycle actions nor a Production plan.

#### Validation

`HarnessSpec` covers per-case classification, each returned cleanup-failure row, the empty suite, variant
sequencing, engine ordering around an opaque lifecycle, and one-row restart-spanning assertion across fresh
lifecycle generations for a single passing case. The public-signature/source guard proves that `TestSuite`
cannot invoke project lifecycle operations or obtain a Production plan.

The sprint closes when the `HarnessSpec` and `CLISpec` cases named in Remaining Work exist and pass under
`cabal test all` from `core/` .

On 2026-08-24 the focused 45-case Harness gate and complete 2,454/2,454 core host-static gate passed;
the real command-level fixture separately passed both variants across two forward/reverse generations while
retaining one result row per restart-spanning case.

#### Remaining Work

None.

On 2026-11-30 every item previously listed here was implemented with its named test: a generated-config release
conflict no longer raises out of the variant (`CLISpec` "a generated-config release conflict is cleanup, not a broken
variant"); `HarnessRunAborted` and any exception escaping an entered bracket block later variants (`HarnessSpec`
"an aborted bracket's verdict blocks later variants"); a post-sweep safety refusal keeps completed rows and refuses
the rest ("a post-sweep safety refusal keeps completed rows and refuses the rest"); restart failures classify, with
`SafetyRefusal` carrying a marker-free `displayException`, and a sibling failure leaves the restart unexercised
("restart failures classify and a sibling failure leaves the restart unexercised"); and a throwing `runMatrix`
teardown becomes that case's `TeardownFailed` row ("a throwing teardown is that case's own row and the matrix
continues"). The full gate then passed: core and demo each 5798 of 5798, `check_code` clean, `test_all` 384.

### Sprint 19.3: Exact Harness project-plan command adoption [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Harness.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Chain.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`,
`core/hostbootstrap-core/internal/harness-lifecycle/HostBootstrap/Harness/Lifecycle/Internal.hs`,
`core/hostbootstrap-core/test/HarnessSpec.hs`, `core/hostbootstrap-core/test/CLISpec.hs`,
`core/hostbootstrap-core/test/ChainSpec.hs`, `core/hostbootstrap-core/test/CompileFailSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/run_models.md`,
`documents/architecture/harness_workflow.md`

#### Objective

Retain one exact Harness project plan through generated-config ownership and drive the common lifecycle
interpreter through its closed command-owned entry.

#### Deliverables

- The Harness scope-finalized spec, lifecycle profile, and validated Harness config produce
  `ProjectPlan (Harness projectId runId) ...`.
- The generated `runId` remains in every draft, frame, snapshot, lease, journal, cursor, authority, and
  interpreted node index.
- The generated-config bracket retains that exact plan while the hidden fixed root-Up entry and exact reverse interpreter run.
- `TestSuite` owns the case matrix and assertions, while project lifecycle resides in the plan and command
  interpreter.
- Harness dispatch uses the common `forward`, `topology`, snapshot, resource, and Chain foundations through
  the Sprint 17.8 hidden root-Up entry; only that entry derives raw execute evidence.
- Test case selection remains outside project-plan construction.
- Production evidence cannot enter the Harness path, and an `OwnedHarnessRoot` that a body returns out of its
  ownership bracket cannot install a generated config: `acquireOwnedRunConfig` acquires only while that run's
  lease is open and the project is held in that run's Harness mode.
- A failure inside the command's `variantWithLifecycle` raises `LifecycleFailure` carrying its message, so the
  report card names the cause of a broken variant rather than `ExitFailure 1`.

#### Validation

`HarnessSpec`, `CLISpec`, and compile-fail fixtures cover exact run identity, direct shared interpretation,
generated-config lifetime, and Production/Harness separation. A source guard rejects lifecycle-owned
`project up` or `project destroy` self-invocation from `TestSuite`. The sprint closes when the escaped-root
`HarnessSpec` case and the assembly-refusal `CLISpec` case named in Remaining Work exist and pass under
`cabal test all` from `core/` and from `demo/`.

Dated host-static evidence: on 2026-08-09 (aarch64-osx, GHC 9.12.4), the focused `HarnessSpec`, `CLISpec`,
`ChainSpec`, and `ProviderAliasSpec` groups passed 41/41, 47/47, 39/39, and 16/16 respectively; all 234
public compile-fail boundaries passed; the changed demo consumer's `hostbootstrap-demo-test` suite passed
123/123; and `cabal test all --ghc-options=-Werror` from `core/` passed 1421/1421 cases in 67.44 seconds,
including 2/2 governed-documentation checks. This is the static half of this phase's gate; the realized
linux-cpu leg is recorded in Sprints 19.6 through 19.8 and in the header's gate evidence.

2026-12-02: `acquireOwnedRunConfig` reads the run's lease and the project's mode record inside its protected entry and
refuses once the lease is closed or the mode record no longer names the run (`HarnessSpec` "an escaped root cannot
acquire a generated config after its run closed"). Every failure path inside `variantWithLifecycle` raises
`LifecycleFailure`, with substrate detection through a variant-only `variantHostConfig` (`CLISpec` "a variant's own
failure reaches the card instead of a bare ExitFailure"). The full host static gate passed: `core/` 5,849 tests in
1,942 s, `demo/` 178, `check_code` clean, `test_all` at 100% coverage.

#### Remaining Work

None.

### Sprint 19.4: Reconciler-produced report rows [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Harness.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs`,
`core/hostbootstrap-core/test/HarnessSpec.hs`, `core/hostbootstrap-core/test/StepSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Let the report card carry what the reconcilers actually observed.

#### Deliverables

- An acquisition conflict, a safety refusal, and an unsupported backend are distinct structured rows —
  `CONFLICT`, `REFUSED`, `SKIPPED` — so a lane the substrate cannot run reads as skipped rather than broken,
  and state an operator must resolve reads as a conflict rather than a break.
- `classifyLifecycleReason` is what produces them, and it reads the cause the interpreted chain already
  reported. Only the marker that opens the failing node's observation counts — at the start of the cause, or
  directly after the `— <label>: ` separator of the node row the chain renders — so a marker word inside a
  free-form reason or a quoted tool error does not reclassify the row. A cause naming none of the three stays
  an ordinary `BROKEN` row rather than being guessed into one.
- The three markers live with the shared `HostBootstrap.Step` observation vocabulary. Harness imports and
  reexports those exact values, and `observationDetail` renders with them, so the row the chain interpreter
  printed and the row the report card classifies cannot drift apart. `HostBootstrap.Step` imports no
  `HostBootstrap.Harness` module in any form — plain, qualified, or `{-# SOURCE #-}`.
- None of the new rows is a pass: a skipped lane did not do what was asked, and `caseResultPassed` stays total
  so a later outcome cannot be silently counted as success.
- A `ManagedResult` retains its managed handle and teardown receipt while a `ForeignResult` exposes only an
  unmanaged handle, and the guest-alias release accepts only the managed one — that is the result algebra's,
  and `ForeignGuestAliasRelease.hs` pins that a foreign handle does not type-check at teardown.
- Independent variants continue when it is safe to do so, and a teardown failure turns its own variant red
  without aborting the others.

#### Validation

`HarnessSpec` covers each row's label and reason on the rendered card, that every non-passing outcome is
counted as a failure, that each of the three causes classifies to its own row while an unrelated cause does
not, and that `observationDetail`'s own rendering of each observation classifies back to the matching row.
`CompileFailSpec`'s `ForeignGuestAliasRelease.hs` pins the foreign-handle teardown refusal. The sprint closes
when the anchored-marker cases and the token-level `StepSpec` layering guard named in Remaining Work exist and
pass under `cabal test all` from `core/`.

Closing evidence, 2026-11-09, native Windows 11 Pro 10.0.26300 (GHC 9.12.4, Cabal 3.16.1.0):
`classifyLifecycleReason` (`Harness.hs`) now classifies a marker only at the start of the cause or immediately after
the first node-row separator, so `HarnessSpec` "a bring-up failure carries the node's own outcome into its row" asserts
that a refusal quoting "existing volume conflict" classifies as `Refused` and that
`"docker build failed: unsupported: --platform flag"` classifies as `Nothing`, with the three node-row causes and the
`observationDetail` round trip unchanged. `StepSpec` "the step algebra owns its observation markers below the
harness" now reads `SourceGuard.haskellImports` over `Step.hs`, refuses `HostBootstrap.Harness` and every
`HostBootstrap.Harness.` module, and shows the guard sees both the qualified `import ... as G` and the
`{-# SOURCE #-}` forms. The full `cabal test all` from `core/` passed.

#### Remaining Work

None.

### Sprint 19.5: Harness root-scope capsule production [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`,
`documents/architecture/binary_context_config.md`

#### Objective

Supply the exact generative Harness run evidence to the authenticated root-scope capsule without making the
child reconstruct a `runId` or authority from text.

#### Deliverables

- `harnessHandoffScope ownedProject authority` combines the live `HarnessAuthority projectId runId` with the
  installed project identity to construct the matching `HandoffScope (Harness projectId runId)`. `Command.hs`
  builds it at each of the five Harness entries into the common lifecycle — forward, reverse, the restart's
  destroy and fresh forward, and the fresh reverse — and passes it to `runExactProjectUp` or
  `withExactHarnessDestroyGeneration`, which hand that scope and its live typed `RootBroker` to the generic
  capsule producer.
- Production and Harness capsule production remain closed branches; a Production identity cannot substitute
  for generative Harness run evidence.
- The capsule's exact seven frames carry only codec domain/version, installed project, closed Harness kind,
  canonical run text, installed-key digest, and signature; it does not bind store, broker generation, verb,
  Offer, edge, payload, or plan coordinates and never serializes `HarnessAuthority` or a signing key.
- A child obtains its existential Harness scope only through the lower authenticated scope-first receiver;
  verified run text introduces a fresh `runId` but never reconstructs `HarnessAuthority`, while `argv`, config
  text, and envelope-supplied keys introduce no phantom.
- The sprint changes at most two production modules, adds no named type, adopts the scope through one
  constructor, targets at most 300 production lines, and splits before exceeding 400.

#### Validation

`HarnessSpec`, `HandoffSpec`, and compile-fail fixtures cover Production/Harness separation, wrong-run,
cross-scope and mismatched-live-broker refusal, signature tampering, rank-2 scope non-escape, and absence of a
caller-supplied scope or key route. The capsule tests assert that store/generation/verb/edge coordinates remain
outside this scope-only value; the host-static full suite closes the sprint.

Dated host-static evidence: on 2026-08-22 (linux-cpu, GHC 9.12.4), `HarnessSpec` passed 44/44,
`HandoffSpec` passed 107/107, and all 506 public compile-fail boundaries passed. After the governed
documentation was reconciled, `cabal test all --ghc-options=-Werror
--test-options='--hide-successes' --test-show-details=direct` from `core/` passed all 2364 tests in
148.12 seconds.

#### Remaining Work

None.

### Sprint 19.6: Realized-Linux harness acceptance [Done]

**Status**: Done
**Implementation**: none — this sprint changes no source
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Record the realized-linux confirmation this phase's construction owes, as a sprint rather than as a
footnote nothing counts, without making an earlier phase depend on the worked demo's later provider,
workload, reverse-adopter, or same-run recreate work.

#### Deliverables

- Zero production lines. Every deliverable of Sprints 19.1 through 19.5 closes on the host static gate;
  what is left is running them where their effects are real.
- The recovery phase's deterministic interruption matrix is rerun inside a realized Linux substrate with
  `cabal test hostbootstrap-core:test:hostbootstrap-core-test --ghc-options=-Werror
  --test-options='--pattern recovery-interruption'` from `core/`. That group is deterministic subprocess
  and sentinel fixtures, so it needs a Linux substrate and no provider, cluster, or Docker state.
- The complete core gate reruns on the same realized substrate, covering the exact Harness plan consumer,
  ownership bracket, process competitors, interruption fixtures, report engine, and governed-document validator.
- Provider, cluster, workload, exact reverse-adopter, and same-run destroy/up/readback acceptance remain the
  worked-demo phase's own Sprints 24.3, 24.27, and 24.30. This sprint does not make Phase 19 wait on Phase 24.
- Dated evidence records both results together, naming the substrate realization and the outer host.

#### Validation

The two runs. This sprint asserts nothing the suites do not already assert; it confirms that what they
assert holds where the phase says it holds.

Dated realized-host evidence: on 2026-08-22, inside a disposable Ubuntu 24.04 amd64 Incus VM on a Linux
outer host, the deterministic `recovery-interruption` group passed 5/5. On the same linux-cpu realization,
the complete `cabal test all --ghc-options=-Werror` core gate passed all 2366 tests in 151.83 seconds,
including the exact Harness consumer, POSIX ownership/process rows, public compile-fail boundaries, and both
governed-documentation checks.

#### Remaining Work

None.

### Sprint 19.7: The realized-host recovery-interruption run [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Record the dated recovery-interruption selection on a realized linux-cpu host.

#### Deliverables

- one dated run of `cabal test hostbootstrap-core:test:hostbootstrap-core-test --ghc-options=-Werror
  --test-options='--pattern recovery-interruption'` inside a realized linux-cpu host.

#### Validation

On 2026-09-06, the recovery-interruption selection passed `6/6` on a realized `linux-cpu` host: the
published `basecontainer-cpu-arm64` base at digest `sha256:3634916e85b1fda411ae671a4bca2f72745e0bd106e2e9efebccc25415e0bc49`,
reporting "Linux aarch64" with GHC 9.12.4 and Cabal 3.16.1.0, the pinned toolchain the outer host also
carries. The five interruption cases — `owned-resource-settled`, `migration-frozen`,
`migration-committed`, `closing-persisted`, and `destroy-settled` — each survived a real process death
and converged, the last with a terminal lease and mode. The sixth is `CoverageManifest`'s declaration
for this family, which reported `5 cases, 1 exercising the row against this gate host's kernel`, so the
family's size was checked rather than assumed.

The realization is a container rather than metal, which § JJ admits as a Linux gate host in its own
right: the process, its kernel calls, and the deaths it survives are Linux's. The repository was mounted
read-only and the build directed to a container-local path, so the run observed the working tree without
writing to it.

#### Remaining Work

None.

### Sprint 19.8: The run-ownership gate against the current tree [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

This phase's evidence covers the harness modules and the run-ownership internals. The shared record
tape reaches two of them, so the covered tree changes and the phase's claim expires with it. The claim
is re-established by re-running the gate, not by assuming the change was harmless.

#### Deliverables

- The phase's declared gate is re-run in full — the static suite and the realized `linux-cpu` leg, not one of the two.
- A gate-evidence row records both legs, the gate host, and the command as run.
- The covers digest is re-measured over this phase's own paths and recorded.

#### Validation

The phase's own gate, both legs. Re-recording the digest without re-running is the one thing this
sprint may not do.

#### Remaining Work

None. On 2026-09-13 both legs ran against the current tree. The static leg is the complete
2,536/2,536 `cabal test all` from `core/` on the x86_64 Linux gate host. The realized `linux-cpu` leg is
the five-case `recovery-interruption` selection plus its manifest row, 6/6, built and run inside an
x86_64 Linux container from the published `basecontainer-cpu-amd64` base with no accelerator device
visible — the cases kill real processes and observe convergence under a real project root, so their
effects executed in that Linux rather than beside it. The covers digest was re-measured over this
phase's own paths and recorded as
`5a8bbee429919f037959e3874bfd897864a16efd867b4e4d9411919fb7087aae`.

The published `basecontainer-cpu-amd64` base carries the GHC that GHCup's `recommended` tag named on
its build date, which is 9.10.3, while `core/cabal.project` selects 9.12.4 as a workspace compatibility
choice — the split
[the Cabal layout page](../documents/engineering/cabal_layout.md) describes rather than a drift. The
realized leg therefore mounted the pinned toolchain into the container instead of using the base's own.

### Sprint 19.9: Harness specs pin the exact outcome they name [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/test/HarnessSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Each `HarnessSpec` case asserts the exact outcome, path, and mechanism its name claims, so a mutation of the
property under test turns it red instead of passing on an incidental route.

#### Deliverables

- Sweep cases abandon their predecessor by a hard kill and prove the predecessor's state is still present
  before the successor runs; in-process exception cases are named as finalizer cases.
- Precondition assertions run outside any `try` that would swallow an HUnit failure.
- Refusals and exceptions are matched by their exact constructor, key, or message, not by a common word.
- The racing-harness case synchronizes its competitors on a barrier and asserts each loser's stated exclusion.
- Identifier, empty-suite, bring-up-row, and Cabal-privacy guards exercise the rule they name.

#### Validation

Every case named in Remaining Work exists in its corrected form and passes under `cabal test all` from
`core/` and from `demo/`; no production module changes.

On 2026-11-26, the test-only corrections that needed no new fixture landed in `HarnessSpec`: the identifier guard pins
`-a` and `.v`; the per-run generation case asserts the generation is named by the run's own id; the two
exception-propagation cases match the seeded `IOException` message and `ThreadKilled` exactly; the empty-suite case
asserts the empty matrix selects no variant; and the bring-up case compares the whole row to
`bring-up failed: <cause>`. The migration-effect case's `"effect"` match was superseded when a harness run
recording a migration kind began being refused by scope, so it is dropped.
The full `cabal test all` suite from `core/` passed all 5,731 tests on linux-cpu (1,838 s); the `demo/` leg named in
Validation was not run.

The in-process exception case is renamed "an in-process body exception releases everything before a successor
starts", its comments describe the finalizers it exercises, and it asserts the data parent is empty before the
successor runs. The Cabal privacy guard already slices the named `harness-lifecycle-internal` stanza and checks its
`visibility` field; it now also asserts the slice and the main library's exposed modules are non-empty before the
negative checks. The full `cabal test all` suite from `core/` passed all 5,731 tests on linux-cpu (1,830 s); the
`demo/` leg was not run.

The generated-config case now raises and catches only a dedicated `SeededKill` exception, returns the acquisition
result and the file's presence out of the body, and asserts the file existed at the same `configPath` it checks
afterwards, so a failed acquisition is no longer swallowed with the kill.
The full `cabal test all` suite from `core/` passed all 5,731 tests on linux-cpu (1,831 s).

The racing-harness probe's winner now holds its reservation until three competitors have written their refusal
files instead of sleeping a fixed three seconds, and a competitor exits 3 only when its reason states the live-run
exclusion ("liveness lock is held") and 5 otherwise; the case asserts each of the three loser reasons contains that
text. It passed 8 consecutive focused runs.
The full `cabal test all` suite from `core/` passed all 5,731 tests on linux-cpu (1,841 s).

The bound-run sweep case is now a real-process case: a `--hostbootstrap-harness-bound-abandon-probe` subprocess
persists and binds its plan snapshot, writes its run id to the ready file, and sleeps; the parent hard-kills it,
asserts `.test_data/<runId>` still exists, then asserts the successor returns `Right ("second run", Nothing)` and
`.test_data` is empty (the focused case passes).

On 2026-11-27, the full `cabal test all` suite from `core/` passed all 5,731 tests on linux-cpu (1,823 s), and the
`demo/` leg passed: the demo workspace runs the same 5,731 core tests (1,799 s) and the demo's own suite passed
all 178. On this host the default `ghc` is 9.14.1, which cannot resolve the demo project's dependencies, so the
`demo/` leg is run with `-w ghc-9.12.4`, the compiler `core/cabal.project` already pins.

The empty-suite case now builds its run input from the selection itself: it selects from `emptyTestMatrix`, asserts
no variant is chosen, and drives `runSuiteSelection` from that (empty) selection. After the last change the core
gate passed all 5,731 tests (1,801 s), the demo workspace the same 5,731 (1,801 s), and the demo suite 178.

#### Remaining Work

None.

### Sprint 19.10: Harness module contracts state what the code does [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Harness.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`,
`core/hostbootstrap-core/src/HostBootstrap/CLI/Bare.hs`,
`core/hostbootstrap-core/test/HarnessSpec.hs`,
`core/hostbootstrap-core/test/CLISpec.hs`, `core/hostbootstrap-core/test/ContextSpec.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`,
`documents/architecture/harness_workflow.md`

#### Objective

The Haddock and module headers of the harness engine and its ownership bracket describe the behaviour the
code has, and the `Case` record carries its ID and lifecycle. The
[worked demo](phase-24-worked-demo.md) holds its own config and test registration to these interfaces.

#### Deliverables

- The `HostBootstrap.Harness.Ownership` module header lists every branch the sweep resolves.
- The config-existence comment in `Ownership.hs` describes the same division of labour between the recheck and
  the acquisition-time refusal that the `Harness.hs` and `Command.hs` comments describe.
- The `Refused` Haddock covers late refusals after acquisition.
- The `TestSuite` and `emptySuite` Haddocks name `bareClusterLiveSuite` in `HostBootstrap.CLI.Bare`, with its
  one cluster-live Kind case, as the suite the bare binary ships.
- `Case` carries an id and a `CaseLifecycle` only.

#### Validation

A `HarnessSpec` source guard asserts caseWeight and caseIndivisible are absent from `Harness.hs`, and
`cabal test all` from `core/` passes with the bare suite and the core fixtures. The source guards
check the pure variant and lifecycle boundaries with the generic fixtures.

Closing evidence, 2026-11-09, native Windows 11 Pro 10.0.26300 (GHC 9.12.4, Cabal 3.16.1.0): the
`HostBootstrap.Harness.Ownership` header lists the five resolved sweep branches and says only the executor's refusal or
an unresolved ownership error blocks the new run; `acquireOwnedRunConfig`'s Haddock names `harnessPreconditions` as the
authoritative recheck and itself as the acquisition-time refusal; the `Refused` Haddock covers late refusals after
acquisition; the `TestSuite` and `emptySuite` Haddocks name `bareClusterLiveSuite`; and `Case` carries an id and a
`CaseLifecycle` only, with every construction updated (`CLI.Bare`, `HarnessSpec`, `CLISpec`, `ContextSpec`,
`ChainSpec`, `RecursiveLifecycleSpec`, and the demo's cases and `CommandsSpec`). `HarnessSpec` "a Case carries an id
and a lifecycle only, with no per-case budget fields" asserts caseWeight and caseIndivisible are absent from
`Harness.hs`. The warning-clean `cabal test all` from `core/` and from `demo/` passed.

On 2026-11-27, the `HostBootstrap.Harness.Ownership` header and the `resolveBoundRun` Haddock were rewritten to match
the branches the code now takes (pre-effect close, persisted `Closing` finalization, recovered-forest teardown, and a
recovery-scope refusal for any migration kind), after the harness sweep stopped resuming or discarding migrations.
The core gate then passed all 5,731 tests (1,789 s), the demo workspace the same 5,731 (1,799 s), and the demo suite 178.

On 2026-12-07 the two core source guards read the core package only: the `HarnessSpec` guards use the generic
fixtures and `Harness.hs`, `core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`, and `core/hostbootstrap-core/src/HostBootstrap/CLI/Bare.hs`, and no core test reads `demo/` source, config, or
commands. The demo's own `CommandsSpec` holds the demo's config and test registration to these interfaces. The static leg
(`cabal test all` from the desktop `core/`) and the realized `recovery-interruption` leg (21 cases, 61.76 s in the CPU
guest) ran against the digest `d9282f356968e3b0ba70976425b0b4cf8411aff01e6c97b1c26b5c99dbd1326b`.

The desktop's single full `cabal test all` passed 5,971 of 5,972 cases; its one failure was the plan-document
validator while these plan edits were in progress, and `DocValidatorSpec` then passed 39 of 39 alone. The same tree's full
run in the CPU guest passed 5,972 of 5,972 cases in 2,273 s.

#### Remaining Work

None.

### Sprint 19.11: A multi-frame Harness test run crosses the authenticated child boundary [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command/Child.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`, `core/hostbootstrap-core/test/HandoffSpec.hs`
**Production modules**: `HostBootstrap.Handoff`, `HostBootstrap.Command.Child` (2; cap 3)
**Sprint budget**: one pure capsule-parse function moved behind an exposed name and no new behaviour; at most
80 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`,
`documents/architecture/harness_workflow.md`

#### Objective

A Harness test run whose plan places steps in VM and container frames crosses the same authenticated process
boundaries a Production `project up` does: each child admits the Harness root-scope capsule, interprets its
frame under the exact run, and the normal and recovery reverses unwind child-first. The child's capsule read is
a pure parse a unit test can reach.

#### Deliverables

- `HostBootstrap.Handoff` exports `harnessScopeCapsuleRun :: ByteString -> Either Text Text`, the seven-frame
  parse of a rendered Harness root-scope capsule. It accepts exactly seven frames whose kind field is `harness`
  and whose run field is UTF-8, and refuses with "the authenticated Harness scope run is not UTF-8", "the
  authenticated Harness scope capsule differs", or "the authenticated Harness scope capsule has trailing
  bytes". `harnessConfigAuthorityFromEdge` in `HostBootstrap.Command.Child` mints its authority from that
  result and holds no parse of its own.
- The recursive POSIX fixture in `RecursiveLifecycleSpec` runs a Harness `test run all` across the root, VM, and
  container frames, so `runHarness` admits each child frame and the reverse unwinds both child-first.

#### Validation

`HandoffSpec` carries the capsule-parse case and `RecursiveLifecycleSpec` the forward Harness process case; they
exist and pass under `cabal test all` from `core/` on a POSIX gate host, where `withLocalGuestFrame` runs them
rather than skipping. The recovery half of the original scope moved to Sprint 19.16.

2026-12-02: `harnessScopeCapsuleRun` is exported from `HostBootstrap.Handoff` and `harnessConfigAuthorityFromEdge`
calls it; "the Harness scope capsule parse yields the run or one of three exact refusals" and "a Harness test run
crosses two real authenticated process boundaries and reverses them child-first" pass. The full host static gate
passed with them: `core/` 5,849 tests, `demo/` 178, `check_code` clean, `test_all` at 100% coverage.

#### Remaining Work

None.

### Sprint 19.12: The harness precondition recheck holds both halves it names [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`,
`core/hostbootstrap-core/test/AuthoritySpec.hs`, `core/hostbootstrap-core/test/CompileFailSpec.hs`
**Production modules**: `HostBootstrap.Lifecycle.Mode`, `HostBootstrap.Harness.Ownership` (2; cap 3)
**Sprint budget**: no new named type, one export narrowed, and one call-site probe adoption; at most 60
production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`

#### Objective

`withHarnessRoot` rechecks both hard safety preconditions — no sibling production config and no running
production cluster — inside the protected entry that takes the Harness mode, using the project's real
Production-state probe; no caller outside `HostBootstrap.Lifecycle.Mode` can replace the assembled probe; and
the `HarnessPreconditions` Haddock names which inputs the caller supplies.

#### Deliverables

- `HostBootstrap.Lifecycle.Mode` exports `HarnessPreconditions` abstractly: the `harnessPreconditionProbe` field
  label leaves the export list, so record update cannot replace the assembled probe outside the module.
- The `HarnessPreconditions` and `harnessPreconditions` Haddocks say the sibling directory and the
  production-cluster liveness probe are caller-supplied inputs — the command derives the directory from the
  executable's own path and the project supplies the probe — and that the producer assembles both checks into
  one probe the mode entry runs.
- `ownProjectRun` in `HostBootstrap.Harness.Ownership` passes the suite's Production-state probe into
  `harnessPreconditions` as `isLeft <$> safety` instead of `pure False`, so the in-entry recheck covers the
  cluster half as well as the sibling config; the comment at that call states this.
- A live production cluster observed inside the entry refuses with `ModeHarnessRefused ProductionClusterRunning`
  and writes no mode or lease record.

#### Validation

The `AuthoritySpec` case, the `CompileFailSpec` fixture, and the `HarnessSpec` double-probe case exist and pass, the existing
`HarnessSpec` ownership cases still pass with the real probe threaded through, and `cabal test all` from
`core/` and from `demo/` passes.

2026-11-09 (native Windows, GHC 9.12.4): `harnessPreconditionProbe` no longer leaves the `HostBootstrap.Lifecycle.Mode`
export list (and the sealed export inventory), and the `HarnessPreconditions` and `harnessPreconditions` Haddocks state
that the directory and the liveness probe are caller-supplied inputs the producer assembles into one probe the mode
entry runs. `ReplaceHarnessPreconditionProbe.hs` is refused with "Not in scope: record field
'harnessPreconditionProbe'". `ownProjectRun` passes `isLeft <$> safety` into `harnessPreconditions`, with its comment
updated. `AuthoritySpec` "a running production cluster refuses the harness mode inside the entry" asserts
`Left (ModeHarnessRefused ProductionClusterRunning)`, no body run, and an unchanged store image. The full
`cabal test all` from `core/` passed.

On 2026-12-02, `HarnessSpec` gained "a production cluster that appears after the first safety probe refuses inside the
mode entry". It drives `runWithOwnedRunAfterRecovery` with a counted probe that returns `Right ()` once and then
`Left "cluster appeared"`, and asserts the refusal `test run refused: a production cluster is already running;
refusing to touch production state`, two probe calls, a body that never ran, no sibling `<project>.dhall`, no
`.test_data` generation, and no `mode.`, `config.`, `dataroot.`, or `lease.` record in the store. The full
`cabal test all` from `core/` passed all 5,845 tests on linux-cpu (1,880 s) and from `demo/` (`-w ghc-9.12.4`)
passed all 178 tests.

#### Remaining Work

None.

### Sprint 19.13: Harness run closure is recoverable at every crash point [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/test/AuthoritySpec.hs`
**Production modules**: `HostBootstrap.Lifecycle.Mode` (1; cap 3)
**Sprint budget**: no new named type and one sweep branch; at most 80 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`

#### Objective

Verify recoverable Harness close through the harness suite and add the remaining
`AuthoritySpec` assertions. [Phase 18 Sprint 18.1](phase-18-recovery-and-migration.md)
implements and tests the liveness-guarded release of a retained Harness mode whose exact lease
is Closed or absent.

#### Deliverables

- The Phase 18 split-close cases pass in both the core and demo gates.

- The abandoned-unbound sweep case proves the mode is released and the project admits a fresh Harness run.
- The refused settled-close authorization is proven to leave the protected store unchanged.
- The short-close case is named for the end state it checks, and a separate case constructs the interrupted
  lease-closed, mode-held state and proves the sweep recovers it.

#### Validation

The four `AuthoritySpec` cases named in Remaining Work exist in their stated form and pass under
`cabal test all` from `core/` and from `demo/`.

2026-12-02: the three `AuthoritySpec` changes landed. "an abandoned unbound lease is swept and its mode released" now
reads the mode record after the sweep (`Right Nothing`) and admits a fresh `withHarnessRoot` run with a different run
id; "a pre-effect proof cannot authorize settled close, and its short close frees the project for the next run" takes
the protected store image (`protectedStoreImageIn`) before and after the refused `authorizeHarnessClose` and asserts
the two equal, so no `Closing` epoch is written before the closure-kind guard. Both pass, and the full host static gate
passed: `core/` 5,849 tests in 2,177 s, `demo/` 178 plus the 5,849-test core suite, `check_code` clean, `test_all` at
100% coverage.

#### Remaining Work

None.

### Sprint 19.14: Project assertions return a pass/fail verdict [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Harness.hs`, `core/hostbootstrap-core/src/HostBootstrap/CLI/Bare.hs`, `core/hostbootstrap-core/test/HarnessSpec.hs`, `core/hostbootstrap-core/test/CLISpec.hs`, `core/hostbootstrap-core/test/ContextSpec.hs`, `core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`, `core/hostbootstrap-core/test/CompileFailSpec.hs`
**Production modules**: `HostBootstrap.Harness`, `HostBootstrap.CLI.Bare`, `HostBootstrapDemo.Commands` (3; cap 3)
**Sprint budget**: one new named type and one engine mapping, with every assertion call site retyped; at most
120 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`, `documents/engineering/testing.md`

#### Objective

A project assertion can say only pass or fail. `REFUSED`, `CONFLICT`, `SKIPPED`, `BROKEN`, and `LEAKED?` rows
are the engine's classification of lifecycle and cleanup outcomes, so the type of a `TestSuite` assertion
cannot produce them. Today `CaseResult` exports all seven constructors, the assertion has type
`env -> Case -> IO CaseResult`, and `assertSeams` hands its value to the card unchanged, so the `CaseResult`
Haddock's claim that "a project assertion cannot label itself a refusal or a teardown failure" does not hold.

#### Deliverables

- `HostBootstrap.Harness` exports `AssertionVerdict` with exactly two constructors, `AssertionPass` and
  `AssertionFail String`.
- The `TestSuite` per-case assertion has type `env -> Case -> IO AssertionVerdict`, and `assertSeams` maps
  `AssertionPass` to `Pass` and `AssertionFail reason` to `Fail reason`; no other `CaseResult` constructor is
  reachable from a project assertion.
- `emptySuite`, `bareClusterLiveSuite`, `demoAssert` and the demo assertion helpers it calls, and every core
  test suite fixture return `AssertionVerdict`.
- The `CaseResult` Haddock states that the assertion's type is what keeps the engine-classified constructors
  out of a project's reach.

#### Validation

The `CompileFailSpec` fixture and the `HarnessSpec` cases named in Remaining Work exist and pass, and
`cabal test all` from `core/` proves the contract with the generic fixtures.

On 2026-11-27, `AssertionVerdict` (`AssertionPass`, `AssertionFail String`) was added to `HostBootstrap.Harness`; the
`TestSuite` assertion field has type `env -> Case -> IO AssertionVerdict` and `assertSeams` maps the verdict to `Pass`
or `Fail`. `emptySuite`, `bareClusterLiveSuite`'s `assertLive`, `demoAssert`, `assertReachable`, `assertE2EInVM`,
`assertRegistrySurvivesRestart`, `assertDurableReadback`, and the fixtures in `HarnessSpec`, `CLISpec`,
`ContextSpec`, `ChainSpec`, and `RecursiveLifecycleSpec` were retyped, and the `CaseResult` Haddock now says the
assertion's type is what keeps the engine-classified constructors out of a project's reach.
`core/hostbootstrap-core/test/compile-fail/AssertionReturnsRefused.hs` is refused with "Couldn't match expected type
'HostBootstrap.Harness.AssertionVerdict'", and `HarnessSpec` asserts an assertion returning `AssertionPass` for one
case and `AssertionFail "no"` for another renders `[v0] a` `Pass` and `[v0] b` `Fail "no"`.

The first gate runs after the retype failed two cases in each of `core/` and `demo/`: the sealed-export pin for
`HostBootstrap.Harness`, now updated to list `AssertionVerdict (..)`, and the documentation validator, which reported
that the retype of `HostBootstrap.CLI.Bare`, a path in Phase 16's `**Evidence covers**` set, expired that phase's
evidence. Phase 16 is therefore `Active` with its Sprint 16.109 owing the live-gate re-run (§ C).

After the pin update the gate is clean: `cabal test all` from `core/` passed all 5,733 tests (1,792 s), the demo workspace
the same 5,733 (1,817 s), and the demo suite 178 (run with `-w ghc-9.12.4`).

#### Remaining Work

None.

### Sprint 19.15: A Harness run trips on changed production state [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Harness.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/test/HarnessSpec.hs`, `core/hostbootstrap-core/test/CLISpec.hs`
**Production modules**: `HostBootstrap.Harness`, `HostBootstrap.Command` (2; cap 3)
**Sprint budget**: one new named type and one engine argument; at most 150 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`, `documents/engineering/testing.md`

#### Objective

Safety-contract item 6 — a Harness run neither opens, mounts, reconciles, nor deletes `.data` or the production
cluster — rests on profile derivation alone: `profileDataSegments` gives a Harness profile `.test_data/<run>`
and the run-scoped cluster name, so no Harness plan names a production target, but nothing observes a run that
changes one anyway. This sprint adds a runtime tripwire that fails the run when production state changed
across a variant. Read access stays excluded by profile derivation; the tripwire observes changes.

#### Deliverables

- `HostBootstrap.Harness` exports `ProductionStateObservation` and
  `observeProductionState :: FilePath -> IO Bool -> IO ProductionStateObservation`, which records the recursive
  listing of the given `.data` path (relative path, entry kind, size, and modification time, with an absent
  directory as its own value) together with the production-cluster liveness probe's answer.
- `runSuiteSelection` takes the project's production `.data` path. Around each variant's ownership bracket the
  engine observes production state, with the suite's own safety probe as the cluster half, before the bracket
  is entered and after it returns.
- A changed observation appends a `[vN] production-state tripwire` `TeardownFailed` row naming the first
  changed path or "a production cluster started", and every later variant renders `REFUSED` with "a prior
  variant changed production state" without entering its ownership.
- The `test run` command passes `durableDataPath` over the canonical project root, the same derivation
  Production uses, so the tripwire watches the directory a Production run owns.

#### Validation

2026-12-02: `observeProductionState` and `productionStateChange` landed in `HostBootstrap.Harness`, and
`runSuiteSelection` now takes the production `.data` path first; the `test run` command passes `durableDataPath`
over the canonical project root. Three `HarnessSpec` cases pass (a variant that writes `.data/leak` trips the wire
and every later variant renders `REFUSED`; a production cluster that starts during a variant trips it; two quiet
variants raise no tripwire row), as does the `CLISpec` command-level case. The sealed export pin for
`HostBootstrap.Harness` gained the three new names. Host static gate: `cabal test all` from `core/` (5,849 tests),
from `demo/` with `-w ghc-9.12.4` (178), `check_code` clean, `test_all` at 100% coverage.

#### Remaining Work

None.

### Sprint 19.16: A hard-killed Harness test run is reversed child-first by the next run [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`, `documents/architecture/harness_workflow.md`

#### Objective

A Harness test run hard-killed after its child frames came up is reversed by the next `test run`'s sweep through
the recovery descent. This is the recovery half of Sprint 19.11, using the production executor wired in Sprint
18.16i.

#### Deliverables

- A recovery Harness process case over the recursive fixture proves the production route issues recovery
  descent child-first after the earlier process dies.

#### Validation

The recovery process case named in Remaining Work exists and passes under `cabal test all` from `core/` on a
POSIX gate host.

On 2026-12-06 UTC, the real Harness fixture began publishing readiness after acquisition and waiting for
process termination. The next public test run drives the configured recovery route. The case checks
child Docker removal before root Incus deletion, closure of the exact abandoned lease, and no remaining
Harness mode. The companion refusal retains the exact bound lease and provider when the child's native
inventory includes a foreign resource. The prepared child operation remains unresolved.
Both process cases passed in the three-case desktop selection recorded in Sprint 19.1.

Both full workspace gates passed, including the two recursive cases on the native POSIX host.
The realized linux-cpu interruption suite passed as recorded in Sprint 19.1.

#### Remaining Work

None.

### Sprint 19.17: Refresh evidence after the formatter conformance pass [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

#### Objective

Re-run the declared gate against the covered sources that changed when the core sources were brought back to the
committed style contract of § R: `core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`.

#### Deliverables

- Record the re-run's host, command, and the new covered-source digest as a `**Gate evidence**` row.

#### Validation

On 2026-12-11 the core sources were brought back to the committed style contract with `fourmolu` 0.19.0.1 (layout and import order only, no behaviour change); `hlint` 3.10 is clean. The gate ran in the aarch64 Ubuntu 24.04 Lima guest on the Apple M1 Max host: `cabal test all --test-show-details=direct` from guest `core/` (6071 of 6071 cases in 1,238 s, the `provider-live` component passing with its live provider run not requested), then the guest's `cabal test hostbootstrap-core:test:hostbootstrap-core-test --test-options='--pattern recovery-interruption'` (21 cases). The covered files measured `a5deec816f85b7051665ca6dc15d68083fea505db2e816b7744e1219f5b4fac7`, identically on the host and in the guest. The same pass found and fixed macOS portability defects in uncovered test and effect sources, recorded under Sprint 23.12; the host's full `cabal test all` also passed.

#### Remaining Work

None.

### Sprint 19.18: Reviewed mutation execution [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Harness/Mutation.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Supervised.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Mutation/Run.hs`,
`core/hostbootstrap-core/test/MutationExecutionSpec.hs`, `core/hostbootstrap-core/hostbootstrap-core.cabal`,
`core/hostbootstrap-core/test/Spec.hs`, `core/hostbootstrap-core/test/AuthoritySpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`, `quality/mutation-controls/fixture`,
`quality/mutation-controls/cores/mutation`, `quality/mutation-controls/mutations`, `quality/scopes/19.yaml`
**Production modules**: `HostBootstrap.Harness.Mutation`, `HostBootstrap.Harness.Supervised`, `HostBootstrap.Harness.Mutation.Run` (3; cap 3)
**Sprint budget**: one supervised mutation-executor contract, `MutationOutcome`, with the types that make up its
vocabulary; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: [mutation and gate evidence](../documents/engineering/gate_evidence.md), [harness workflow](../documents/architecture/harness_workflow.md), [testing](../documents/engineering/testing.md).

#### Objective

Bind a source mutation, baseline build, scoped test and failing assertion to one run-owned candidate. Bound processes, files, time and cleanup.

#### Deliverables

- `HostBootstrap.Harness.Mutation` is pure. It carries one reviewed exact-line mutation definition with the
  refusals of its edit (an absent, repeated, multi-line or unchanged preimage) and a total
  `classifyMutation` from the observed run and the cleanup observation to one terminal outcome: killed,
  survived, reviewed equivalent, compile-invalid, wrong assertion, timed out, an infrastructure error naming
  its cause, or a cleanup failure.
- A kill requires the variant to build, a rebuilt executable that differs from the baseline's and is unchanged
  through the run, an unchanged checkout, a failing designated case whose standard output carries both declared
  fragments, and a released workspace. A cleanup failure dominates every other result.
- `HostBootstrap.Harness.Supervised` runs one child as one bounded step (wall time, output bytes, a closed
  environment), returning its standard output beside everything it printed, because a test program prints its
  summary on standard output and a line on standard error must not hide it. It opens and releases one run-owned
  workspace through the protected store, observing the path absent independently of the release.
- `HostBootstrap.Harness.Mutation.Run` stages the candidate's files into that workspace, builds and runs the
  baseline case, applies the edit to the staged copy only, rebuilds, runs the same case, and measures the
  checkout and the executable again.

#### Validation

On 2026-12-16, in the dedicated x86_64 Ubuntu 24.04.5 CPU guest (Linux 6.8.0-151, GHC 9.12.4, Cabal 3.16.1.0), `MutationExecutionSpec` passed 43 of 43 cases inside the unfiltered `cabal test all` from `core/`: eight classification cases on values (a kill needs a rebuilt artifact that is unchanged through the run, every inconclusive observation gives no kill credit, a step that stops is told apart by how it stopped, a kill needs each declared fragment and a blank fragment proves nothing, a workspace that was not released dominates every result, reviewed equivalence needs the same mutation and both lines, the last line of a run decides its summary, and the persisted vocabulary round-trips), three line-edit, three staging, five owned-workspace and six supervised-step cases, fifteen compiled-fixture cases against real `cabal build`s of `quality/mutation-controls/fixture` (a known kill, a survivor and its review, an invalid build, a wrong assertion, a timeout, an unhealthy baseline, a baseline that does not build, a selector that matches no case, a checkout edited after staging, an edit that cannot be written, a replaced workspace, a closed environment, an interrupted build and the parse of every shipped definition) and the three standing mutants of `quality/mutation-controls/cores/mutation`, each killed through the executor. The fixture program prints a diagnostic line on standard error, so every compiled-fixture case reads its summary past one, and “the summary of a step is read from its standard output, which a line on standard error cannot hide” holds the same for one supervised step. During implementation, one-change mutants of the executor and of the summary parser (the step's standard output, the three reads of it, and five digit guards) were each killed by the case written for them, and the one survivor, a baseline diagnostic that `classifyMutation` discards, is equivalent; those runs were made in the implementation sessions and were not repeated in the gate. The sprint's production Haskell is 399 significant lines in 3 modules (comments and blanks excluded, as the source guard counts them). On 2026-12-16 the publisher's formatter and linter gates, replayed over the audited census of the final tree with `fourmolu` 0.19.0.1 and `hlint` 3.10, passed all eleven groups with none failed.

The compiled-fixture cases need the fixture project's own dependency set in the gate host's offline package store, because the executor builds the fixture offline: the fixture resolves tasty 1.5.5, tasty-hunit 0.10.2 and tagged 0.9, versions the core suite's own plan does not use. The first unfiltered run after these modules landed, made earlier on 2026-12-16 in the same guest, failed 12 of 6311 cases, every one a compiled-fixture case ending in “InfrastructureError (BaselineUnhealthy BuildBaseline)” about three seconds in, because the guest's store lacked those packages. One online `cabal build` of a scratch copy of the fixture project filled the store, the group then passed 15 of 15 in 123.23 seconds, and the unfiltered run over the final tree passed all 6323 cases in 5,021.94 seconds. The failure was a missing prerequisite of the host, not a defect of the executor, and a gate host's offline store must hold the fixture's dependency set at the fixture's unoptimized configuration before its run.

#### Remaining Work

None.

### Sprint 19.19: Independent run inventory and receipts [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Harness/Evidence.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Evidence/Store.hs`,
`core/hostbootstrap-core/test/RunEvidenceSpec.hs`, `core/hostbootstrap-core/test/MutationExecutionSpec.hs`,
`core/hostbootstrap-core/hostbootstrap-core.cabal`, `core/hostbootstrap-core/test/Spec.hs`,
`core/hostbootstrap-core/test/AuthoritySpec.hs`, `core/hostbootstrap-core/test/SealedExportInventory.hs`,
`core/hostbootstrap-core/test/CompileFailSpec.hs`,
`core/hostbootstrap-core/test/compile-fail/ForgeAdmittedAttempt.hs`,
`core/hostbootstrap-core/test/compile-fail/ForgeAdmittedAttemptByUpdate.hs`, `quality/mutation-controls/cases`,
`quality/mutation-controls/cores/evidence`, `quality/mutation-controls/mutations`, `quality/scopes/19.yaml`
**Production modules**: `HostBootstrap.Harness.Evidence`, `HostBootstrap.Harness.Evidence.Store` (2; cap 3)
**Sprint budget**: one run-evidence contract, `AdmittedAttempt`, with the types that make up its vocabulary and the
store that keeps its journals; at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: [mutation and gate evidence](../documents/engineering/gate_evidence.md), [harness workflow](../documents/architecture/harness_workflow.md), [testing](../documents/engineering/testing.md).

#### Objective

Have the supervisor observe the expected, collected, started and terminal case IDs plus tool, build, host, source, oracle and finalizer identities. This sprint owns the journal that records them and the admission that reads it; Sprint 19.19a owns the supervisor that writes it.

#### Deliverables

- `HostBootstrap.Harness.Evidence` is pure. It carries the reviewed inventory (every case in run order with the
  earlier cases it needs, never empty or repeated), the identity an attempt is bound to (lane, host, build, source,
  oracle and tools), the journal events (opened, collected, finished, declined, closed), a total `foldAttempt` that
  accepts only an ordered prefix of opened, collected, case records and closed, and one total `admitAttempt` that
  reports every refusal rather than the first.
- A journal is admitted only when it was opened, collected and closed, its identity equals the one measured now in every
  field (the build digest at the close included), its recorded and collected inventory equal the reviewed one, every
  planned case has one result or one recorded refusal to run and each result has the claim that granted it, and its
  workspace was released. An omitted, duplicate, unplanned or unclaimed case, another lane or host, and a finalizer
  residue each refuse. A case passes only on a zero exit together with a one-test summary, so printed text can refuse
  a run and never admit one.
- `AdmittedAttempt` has no exported constructor and no exported field, its parts being read through plain accessor
  functions that a record update cannot reach, so only `admitAttempt` makes one.
- `HostBootstrap.Harness.Evidence.Store` publishes every journal entry and every case claim as one immutable record
  through the protected store, against an absent key only, in a root that overlaps no directory a child can write. A
  record that does not decode, sits under a key its own fields do not name, or breaks the journal order refuses its
  attempt and is never skipped.
- A claim is per sweep and case and ordered by generation. A live peer that holds a case it has not finished keeps it;
  any other case is granted at the next generation. An attempt holds a run-liveness lock for its whole life, which the
  kernel releases with its process.
- The five-case inventory, an `evidence` oracle project and three standing mutation definitions (an omitted case, a
  printed success, another lane) are reviewed fixtures that the mutation executor kills.
- `RunEvidenceSpec` states the admission rules on values and checks the journal and the claims in a real protected
  store; the compile-fail fixtures `ForgeAdmittedAttempt.hs` and `ForgeAdmittedAttemptByUpdate.hs` and the exact export
  pin of `Evidence.Store` hold the boundary.

#### Validation

On 2026-12-16, in the dedicated x86_64 Ubuntu 24.04.5 CPU guest (Linux 6.8.0-151, GHC 9.12.4, Cabal 3.16.1.0), `RunEvidenceSpec` passed, inside the unfiltered `cabal test all` from `core/`, its 14 admission cases on values (an omitted planned case, a case claimed, finished or declined twice, success without an observed zero exit and the summary, an unclosed attempt or a residual finalizer, a closing digest that differs from the program now, a whole attempt that is not one unfiltered run over the whole reviewed inventory, an inventory that differs from the reviewed one, an unplanned case and a result with no claim, evidence from another lane or host, an empty, duplicate or forward-dependent expected inventory, a case name that cannot be quoted into a selector, the round trip of every journal event, entry and claim, and the order of a journal and of a whole attempt), its 7 journal and claim cases in a real protected store (a second writer of one key loses and nothing is rewritten, a stray temporary file and a truncated record are never a pass, a record under another attempt's key, a claim granted at the next generation unless a live peer holds the case unfinished, an identifier that could name another attempt's records, an attempt or sweep whose name begins another's, and a store root that overlaps a directory the child can write) and its 4 standing-mutant cases (the shipped definitions parse and their lines occur once, and the three standing mutants of `quality/mutation-controls/cores/evidence` are each killed through the executor). The seal of an admitted attempt is held by two compile-fail cases of `CompileFailSpec`, `ForgeAdmittedAttempt.hs` for the constructor and `ForgeAdmittedAttemptByUpdate.hs` for a record update through an exported field; during implementation the second was checked to fail its case when the record's field export was put back. The sprint's production Haskell is 344 significant lines in 2 modules (comments and blanks excluded, as the source guard counts them). On 2026-12-16 the publisher's formatter and linter gates, replayed over the audited census of the final tree with `fourmolu` 0.19.0.1 and `hlint` 3.10, passed all eleven groups with none failed.

#### Remaining Work

None.

### Sprint 19.19a: Supervised attempts and interruption [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Harness/Evidence/Supervise.hs`,
`core/hostbootstrap-core/test/RunEvidenceSpec.hs`, `core/hostbootstrap-core/hostbootstrap-core.cabal`,
`core/hostbootstrap-core/test/Spec.hs`, `core/hostbootstrap-core/test/AuthoritySpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`, `quality/scopes/19.yaml`
**Production modules**: `HostBootstrap.Harness.Evidence.Supervise` (1; cap 3)
**Sprint budget**: one supervised-attempt contract, `superviseAttempt`, writing the journal of the previous sprint; at
most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: [mutation and gate evidence](../documents/engineering/gate_evidence.md), [harness workflow](../documents/architecture/harness_workflow.md), [testing](../documents/engineering/testing.md).

#### Objective

Run one attempt under a supervisor that writes down what it itself observed of the program, its tools, its sources, each case and the release of its workspace. The run-evidence work outgrew one sprint's budget with the supervisor in it, so the supervisor is split off here rather than the sprint stretched.

#### Deliverables

- `HostBootstrap.Harness.Evidence.Supervise` measures the identity itself, takes the liveness, opens the journal and a
  run-owned workspace, lists the program's cases, then claims and runs each planned case as one bounded step with a
  closed environment, recording the process's own exit and summary. It then releases the workspace, observes the path
  gone, hashes the program again and closes. The listing and the summary are read from standard output alone, so a line
  on standard error can hide neither.
- The program supervised is this suite's own executable run as a five-case probe whose cases do what a state directory
  says, so a supervisor can be held, killed and raced as a separate process.
- `RunEvidenceSpec` runs the supervisor over that probe: an admitted attempt with its workspace released, printed
  success with a non-zero exit, a case declined after a failure, receipts of other source, build, oracle, tools, lane or
  host, a case cut off at its bound, and an attempt that cannot be identified, housed or listed; then a supervisor that is
  hard-killed, an exception inside an attempt, a workspace that cannot be released, a supervisor killed at any moment and
  two racing attempts. The exact export pin of `Supervise` holds the boundary.

#### Validation

On 2026-12-16, in the dedicated x86_64 Ubuntu 24.04.5 CPU guest (Linux 6.8.0-151, GHC 9.12.4, Cabal 3.16.1.0), `RunEvidenceSpec` passed, inside the unfiltered `cabal test all` from `core/`, its 8 supervised-attempt cases over the five-case probe (an attempt admitted with its workspace released, printed success with a non-zero exit and forged event text that writes no record, “a line on standard error cannot hide the names of a listing or the summary of a case or of a whole run”, a case declined after a failure, a receipt for other source, build, oracle or tools, evidence from another lane or host, a case that overruns its wall or output bound, and an attempt that cannot be identified, housed or listed) and its 5 interruption and contention cases (a hard-killed supervisor, an exception inside a running attempt, a workspace that could not be released, a supervisor killed at any moment, and two racing attempts). During implementation the listing and summary reads and the contended-case rule were mutated one change at a time and each mutant was killed; those runs were made in the implementation sessions and were not repeated in the gate. The sprint's production Haskell is 100 significant lines in 1 module (comments and blanks excluded, as the source guard counts them). On 2026-12-16 the publisher's formatter and linter gates, replayed over the audited census of the final tree with `fourmolu` 0.19.0.1 and `hlint` 3.10, passed all eleven groups with none failed.

#### Remaining Work

None.

### Sprint 19.20: Failure repair and resume [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Harness/Resume.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Evidence.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Evidence/Supervise.hs`,
`core/hostbootstrap-core/test/ResumeSelectionSpec.hs`, `core/hostbootstrap-core/test/RunEvidenceSpec.hs`,
`core/hostbootstrap-core/hostbootstrap-core.cabal`, `core/hostbootstrap-core/test/Spec.hs`,
`core/hostbootstrap-core/test/AuthoritySpec.hs`, `core/hostbootstrap-core/test/SealedExportInventory.hs`,
`core/hostbootstrap-core/test/CompileFailSpec.hs`,
`core/hostbootstrap-core/test/compile-fail/ForgeFullRunVerdict.hs`,
`core/hostbootstrap-core/test/compile-fail/ForgeSweepView.hs`, `quality/mutation-controls/cores/resume`,
`quality/mutation-controls/cores/evidence`, `quality/mutation-controls/mutations`, `quality/scopes/19.yaml`
**Production modules**: `HostBootstrap.Harness.Resume`, `HostBootstrap.Harness.Evidence`, `HostBootstrap.Harness.Evidence.Supervise` (3; cap 3)
**Sprint budget**: one resume-selection contract, `selectNext`, with the types that make up its vocabulary; at most 400
production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: [mutation and gate evidence](../documents/engineering/gate_evidence.md), [harness workflow](../documents/architecture/harness_workflow.md), [testing](../documents/engineering/testing.md).

#### Objective

Maintain a run-owned journal that selects failed IDs first, unrun eligible IDs second and a fresh confirmation only after a clean sweep.

#### Deliverables

- `HostBootstrap.Harness.Resume` is pure. It folds the attempts of one sweep into a view that gives every case in
  run order one standing: unrun, in flight with a live peer, interrupted (its owner is gone), passed, failed, or
  blocked behind a prerequisite that has not passed. The claim of the highest generation decides a case, and an
  owner whose liveness cannot be probed is a live owner.
- An attempt of another lane, host, oracle or tools, an unreadable record and an attempt that never opened are
  excluded and listed, never combined. An attempt of another source or build still reports progress but only as
  earlier: its passes show what to diagnose and never count toward the verdict. A case added since an attempt is
  unrun, and a case removed is listed and selects nothing.
- One `selectNext`, first match wins: an admitted whole run completes the sweep and a live one is awaited; every
  observed failure is repaired together before any unrun case; the unrun and interrupted cases follow, those behind
  an unpassed prerequisite excepted; the cases a live peer holds are awaited and never handed out twice; then, every
  case having passed, exactly one whole confirmation, unless the whole run of this revision already failed and
  awaits review.
- `FullRunVerdict` has no exported constructor, and `confirmFullRun` takes one admitted whole attempt: a single
  unfiltered process over the whole reviewed inventory that exited zero and reported every case passing. A union of
  attempts, a selected run or a count that differs never confirms. A `SweepView` has no exported constructor either, so
  `selectNext` reads only views that `foldSweep` built.
- `HostBootstrap.Harness.Evidence` gains the whole scope and its one `WholeRan` record, ordered opened, collected,
  one run, closed, with no claim, result or refusal in it. Admission plans every reviewed case, accounts for them by
  that one run and owns none.
- `HostBootstrap.Harness.Evidence.Supervise` gains `loadSweepView`, which measures the identity, probes each owner
  before it reads that attempt's journal and folds the view, and `reclaimDeadAttempts`, which releases a dead
  attempt's workspace through its ownership record, closes its journal only once the release is observed and leaves
  it open for the next reclaim otherwise. A dead attempt whose journal cannot be read still has its workspace released
  and is reported, and its damaged journal is never written to. A whole attempt runs the program's own arguments, and
  an argument that selects cases is refused before anything is recorded.
- A `resume` oracle project and three standing mutation definitions (a repair that also runs the unrun cases, a
  confirmation chosen while a case is outstanding, a selection that combines the receipts of another lane) are
  reviewed fixtures that the mutation executor kills.
- `ResumeSelectionSpec` states the validation: A and B pass, C fails, D and E remain, only C then D and E are
  selected, D fails and is repaired, E finishes and one whole confirmation is admitted. It runs against the real
  probe program and store, kills an attempt during discovery, changes the inputs and sets incompatible receipts
  aside; the compile-fail fixtures `ForgeFullRunVerdict.hs` and `ForgeSweepView.hs` and the exact export pin of
  `Supervise` hold the boundary.

#### Validation

On 2026-12-16, in the dedicated x86_64 Ubuntu 24.04.5 CPU guest (Linux 6.8.0-151, GHC 9.12.4, Cabal 3.16.1.0), `ResumeSelectionSpec` passed 31 of 31 cases inside the unfiltered `cabal test all` from `core/`: 13 selection cases on values (after A and B pass and C fails only C is selected, D and E follow in inventory order, several failures are repaired together before any unrun case, a failed D is selected before the unrun E, a case recorded twice stands as a pass only when it passed both times, an unrun case behind an unpassed prerequisite is not selected, a case held by a peer that cannot be probed is held by a live peer, a clean sweep authorizes one whole confirmation and no sooner, an admitted confirmation completes the sweep, a failed confirmation is reviewed until the revision changes, a whole run that is still running is awaited and one that died counts for nothing, a confirmed whole run outranks a live one and a live one a failed one, and selection is total, deterministic and ordered over every assignment of five cases), 5 obligation and revision cases on values (receipts of another lane, host, oracle or tools excluded and listed, attempts read in the order of their keys, results of several revisions giving progress but no verdict, a pass current only for the source and build measured now, and added and removed cases), 9 cases against real processes and the real store (an attempt killed during listing reclaimed from its record, a live peer's cases never selected twice, a dead attempt's workspace released and its journal closed only then, a dead attempt with a damaged journal released without writing to it, two reclaimers closing each dead attempt once, receipts set aside in a real store, a whole attempt refused when its arguments select cases, a whole run awaited or counted for nothing in a real store, and the A to E scenario against the real probe suite) and 4 standing-mutant cases (the shipped definitions parse and their lines occur once, and the three standing mutants of `quality/mutation-controls/cores/resume` are each killed through the executor). The unreachable forgeries are held by `ForgeFullRunVerdict.hs` and `ForgeSweepView.hs` in the same compile-fail group. During implementation, mutants of the order and tie rule (4), of the precedence among whole runs (3) and of the reclaim (3) were each killed; those runs were made in the implementation sessions and were not repeated in the gate. The sprint's production Haskell is 223 significant lines in 3 modules (comments and blanks excluded, as the source guard counts them). On 2026-12-16 the publisher's formatter and linter gates, replayed over the audited census of the final tree with `fourmolu` 0.19.0.1 and `hlint` 3.10, passed all eleven groups with none failed.

The final unfiltered run is the confirming run for a failure that did not reproduce. The implementers' first broad run of every case of the core suite except the compile-fail group ended “2 out of 5083 tests failed (3325.55s)”; the two names were lost to a `tail` of the output, and a second run over the same bytes passed “All 5083 tests passed (3105.85s)”. The two failures did not reproduce in the narrower runs of the repair, in the guest's first unfiltered run after these modules landed (whose only failures were the twelve compiled-fixture cases explained under Sprint 19.18, which have a different cause), or in the final unfiltered run, which passed all 6323 cases in 5,021.94 seconds. The likeliest cause is a loaded shared machine under a single-threaded, timing-sensitive suite, which is an inference and not an observation; the two failing cases are unidentified.

#### Remaining Work

None.

### Sprint 19.21: Re-run the declared gate under the one-machine standards [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: [development plan standards](development_plan_standards.md)

#### Objective

The one-machine-per-phase standards (§ A, § C, § II) revise the standards file that every deferred phase's
covers digest measures, which expires this phase's recorded gate evidence under § C. Re-run the phase's declared
gate unchanged on the one machine that closes it, then record the covers digest it measures.

#### Deliverables

- The declared `**Gate**` of this phase, run unchanged, with every command passing on one machine.
- A `**Gate evidence**` row naming that machine and the digest `hostbootstrap-quality digest` measures for this
  phase.

#### Validation

Run the declared gate. Record the date, the machine, each command, its totals, and the covers digest measured
before and after the run so the row names the tree it tested. Nothing in this phase's behavior changes with the
standards edit.

On 2026-12-18 the declared gate ran unchanged on this desktop and its dedicated guest. `cabal test all` from `core/` is the clean guest sweep over the same tree: 6,324 of 6,324 cases passed in 5,726.65 seconds (109 minutes of wall time with the build) in the dedicated x86_64 Ubuntu 24.04.5 CPU guest of this desktop (Linux 6.8.0-151, nested KVM, Incus 6.0.0, Docker 29.1.3, Kind 0.32.0, kubectl 1.36.1, Helm 4.3.1) with the soft open-file limit at 1,048,576 and `HOSTBOOTSTRAP_PROVIDER_LIVE_CONFIRM=incus-direct-host` set, after the same command passed on the desktop itself (Sprint 2.15 and Sprint 13.73). In the guest, `cabal test hostbootstrap-core:test:hostbootstrap-core-test --test-options='--pattern recovery-interruption'` passed all 21 cases in 170.02 seconds. The mutation, journal recovery, receipt and exact repair-selection controls are groups of the full sweep, which passed whole. No source covered by this phase was edited during these runs; the Phase 19 covers digest measured d86116f96b68cabf003eff38d42e2424e35ef7938a8b7261de5017390d347dca after them and again after the closure edits.

#### Remaining Work

None.

### Sprint 19.22: Retained Harness providers use the installed release adapter [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`
**Production modules**: `HostBootstrap.Harness.Ownership` (1; cap 3)
**Sprint budget**: one adapter selection, at most 10 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`

#### Objective

The abandoned Harness sweep releases a root provider when the retained VM step declares its own
reverse action and the plan proves the exact installed native provider route.

#### Deliverables

The compatibility branch routes only `core:deploy-vm` at adapter revision 1 to the existing
native provider release. The release still verifies the plan's provider probe, the owned predecessor,
and the exact prepared generation before touching the provider.

#### Validation

The 2026-12-20 Linux CPU control in Sprint 24.120 reached the recovery adapter selection after its
terminal guest-bootstrap refusal. The bound Harness lease and live Incus VM remained owned when the
unavailable adapter refused. Qualify recovery against this exact retained run and re-run the declared gate.

The next public retry deleted the original run's Incus VM through the installed adapter and recorded its
`core:deploy-vm` generation 1 `released`. Lease `run-4e3ca9de2dc8` reached Closed at version 7 and
its data root was reclaimed. The command admitted `run-4ec673b08684` for the same case and variant.

The pre-gate covered-source digest measured `af2bf31ade5f21c2b1a1fdcce5825b7538b92705363ab1ce30c822a400f433ab`.
The recovery-interruption leg started in a separate working-tree mirror on the dedicated Linux CPU guest,
using the prior gate's soft descriptor limit of 1,048,576.

Six focused lifecycle and recovery cases passed in 76.67 seconds on the native x86_64 workstation,
including configless release of the retained step-declared provider and the exact acquired-prefix cases.
The workstation then started `cabal test all` from `core/`.

The guest's first recovery-interruption run passed all 21 cases in 186.96 seconds. The mirror was then
refreshed to the full-suite candidate and matched the workstation across all 1,592 authored paths at
`c97f28d2755f0f6d4a9b4d3527a9efe1b157840f6e1480ee99ab682723435cf1` before the confirmation run.
The final guest command `cabal test hostbootstrap-core:test:hostbootstrap-core-test --test-options='--pattern recovery-interruption'`
passed all 21 cases in 192.40 seconds at soft descriptor limit 1,048,576.

The workstation's first full core run completed 6,337 cases in 4,798.36 seconds with three failures.
The recursive fixture's declared and observed family counts each detected the extra registered scenario.
The sealed reverse-root source inventory detected the new terminal Down encoding and decoding sites.
The refused-Up scenario now runs inside the existing Down-to-Destroy fixture under its single conditional
registration. The source inventory names the added private receipt sites. The affected checks and their
conditional prerequisites passed, 592 of 592 in 688.24 seconds on native Linux. The recursive family
recorded the declared 45 Linux row completions. Cabal then started the remaining provider and quality suites
before the unfiltered confirmation.

The remaining provider component passed with its live lane unrequested. `core-prefix-controls` passed
1 of 1 in 58.00 seconds and `source-inventory-controls` passed 3 of 3 in 0.02 seconds. The unfiltered
workstation confirmation started. The final source mirror matched all 1,592 authored paths at
`f446c09ffa36fdd98acf196f4839031fe1ed11ac2470d50cc3f887cf15e5bd2d` for the guest lane.
That guest run passed 21 of 21 recovery-interruption cases in 222.36 seconds at soft descriptor limit
1,048,576.

The workstation's unfiltered confirmation passed all 6,336 core cases in 4,839.19 seconds. The provider
component and both quality suites passed, including `core-prefix-controls` 1 of 1 in 41.45 seconds and
`source-inventory-controls` 3 of 3 in 0.02 seconds. The pre- and post-gate covered-source digests were
both `af2bf31ade5f21c2b1a1fdcce5825b7538b92705363ab1ce30c822a400f433ab`.

#### Remaining Work

None.

### Sprint 19.23: Re-run the declared gate after the strict test reads and the interpreter guard [Done]

**Status**: Done
**Implementation**: none — this sprint records a run
**Substrates**: linux-cpu
**Contracts checked**: [development plan standards](development_plan_standards.md), [platform testing](../documents/engineering/testing.md)

#### Objective

The documentation reconciliation phase edits the core test sources it covers: it adds the
interpreter-token guard and replaces every lazy file read in the core and demo test sources with a strict
read. An edit to a covered path expires this phase's recorded gate evidence under § C, and the digest over its
`**Evidence covers**` paths no longer matches. Nothing in this phase's behavior changes. Re-run the phase's declared
gate unchanged on the one machine that closes it, then record the covers digest it measures.

#### Deliverables

- The declared `**Gate**` of this phase, run unchanged, with every command passing on one machine.
- A `**Gate evidence**` row naming that machine and the digest `hostbootstrap-quality digest` measures for this
  phase.

#### Validation

On 2026-12-22 the declared gate ran unchanged. On matt-caledon-desktop, native Ubuntu 24.04.5 x86_64 (Linux 7.0.0-44-generic) with GHC 9.12.4 and Cabal 3.16.1.0, `cabal test all` from `core/` passed 6,343 of 6,344 cases in 4,148.69 seconds at the default soft open-file limit of 524,288; the one case that failed was the focused documentation case, which refused a citation in the then-newly closed text of the documentation reconciliation phase, and it passed alone in 71.08 seconds after the citation was corrected. The isolated mutation, recovery, receipt and exact repair-selection controls, the live-provider component and the quality components ran inside that run and passed. In the Linux CPU guest, whose soft open-file limit is 1,024, the same `cabal test all` passed all 6,344 cases in 3,991.91 seconds, and the focused recovery-interruption selection passed 21 of 21 in 99.68 seconds. The covers digest measured before and after the runs was unchanged.

#### Remaining Work

None.


## Recorded runs

These dated rows cover the commands and inputs recorded at the time. The current gate additionally
requires the open qualifications above.

**Gate evidence**: 2026-12-18 ; matt-caledon-desktop (native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic) and a dedicated x86_64 Ubuntu 24.04.5 CPU guest with Linux 6.8.0-151, nested KVM, Incus 6.0.0 and QEMU 8.2.2, GHC 9.12.4 and Cabal 3.16.1.0, Docker 29.1.3, Kind 0.32.0, Kubernetes and kubectl 1.36.1 and Helm 4.3.1 ; `cabal test all --test-show-details=direct` from guest `core/` with the soft open-file limit at 1,048,576 (6324 of 6324 cases in 5,726.65 s), then the guest's `cabal test hostbootstrap-core:test:hostbootstrap-core-test --test-options='--pattern recovery-interruption'` (21 cases in 170.02 s) ; pass ; covers d86116f96b68cabf003eff38d42e2424e35ef7938a8b7261de5017390d347dca
**Gate evidence**: 2026-12-16 ; matt-caledon-desktop (native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic) and a dedicated x86_64 Ubuntu 24.04.5 CPU guest with Linux 6.8.0-151, nested KVM, Incus 6.0.0 and QEMU 8.2.2, GHC 9.12.4 and Cabal 3.16.1.0, Docker 29.1.3, Kind 0.32.0, Kubernetes and kubectl 1.36.1 and Helm 4.3.1 ; `cabal test all --test-show-details=direct` from guest `core/` with the soft open-file limit at 1,048,576 (6323 of 6323 cases in 5,021.94 s, the mutation, run-evidence and resume groups among them with 43, 38 and 31 cases), then the guest's `cabal test hostbootstrap-core:test:hostbootstrap-core-test --test-options='--pattern recovery-interruption'` (21 cases in 132.26 s) ; pass ; covers 6d73a08eb2cd3a7a24ef7d0cfccc7d0adb320d3a33253cd39005bcef29f9321d
**Gate evidence**: 2026-12-11 ; Apple M1 Max macOS host (Darwin 27.2) running a dedicated aarch64 Ubuntu 24.04 Lima VZ guest with Linux 6.8.0-117-generic, GHC 9.12.4 and Cabal 3.16.1.0, Docker 29.1.3 and Kind 0.33.0 ; `cabal test all --test-show-details=direct` from guest `core/` (6071 of 6071 cases in 1,238 s, the `provider-live` component passing with its live provider run not requested), then the guest's `cabal test hostbootstrap-core:test:hostbootstrap-core-test --test-options='--pattern recovery-interruption'` (21 cases) ; pass ; covers a5deec816f85b7051665ca6dc15d68083fea505db2e816b7744e1219f5b4fac7

## Remaining Work

None.

## Documentation Requirements

**Architecture contracts:**
- `documents/architecture/binary_context_config.md` — the surface this phase changes in it.
- `documents/architecture/harness_workflow.md` — the ownership bracket, the sweep, and the engine.
- `documents/architecture/run_models.md` — execution shape is the lifecycle plan.

**Engineering contracts:**
- `documents/engineering/testing.md` — the report card, per-variant isolation, and what the static suites cannot
  cover.

**Cross-references to verify:**
- `development_plan_standards.md` §§ W, Y, and Z name this phase as the owner of the Harness command consumer
  and assertion engine.
