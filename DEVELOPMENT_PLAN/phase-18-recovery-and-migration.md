# Phase 18 — Recovery and migration

**Status**: Active
**Depends on**: Phase 17 (the recursive lifecycle command)
**Substrates**: linux-cpu
**Gate**: `cabal test all` from `core/`
**Gate kind**: self-verifying
**Gate evidence**: 2026-09-06 ; arm64 macOS 26.6.2 (build 25G83), GHC 9.12.4, Cabal 3.16.1.0 ; `cabal test all --ghc-options=-Werror` ; pass ; covers in-gate

> **Purpose**: Let the next invocation resolve whatever a killed predecessor left, without ever adopting state
> it cannot attribute.

## Phase Objective

Every durable record the lower phases write exists so that this phase can act on it. An interrupted invocation
leaves a mode, a lease, ownership records, sessions, fences, and possibly real resources. Recovery classifies
each of those totally, resolves the branches it can prove safe, and stays fail-closed on the rest — naming
exactly what an operator must resolve rather than deleting on a guess.

## Sprints

### Sprint 18.1: The abandoned-run sweep [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/harness_workflow.md`

#### Objective

Enumerate every incomplete lease at one store version and settle it, under the liveness lock.

#### Deliverables

- The sweep runs inside `withRunLiveness`, which is the only thing that can tell it a lease's owner is dead.
- `VerifiedIncompleteRunLease` has a private constructor, so a caller cannot manufacture a run to skip.
- `recoverAbandonedHarnessRuns` takes two separate callbacks of type
  `VerifiedIncompleteRunLease projectId -> IO (Either ModeError ())`, one for unbound and one for bound
  members; an unbound member's owned objects are reclaimed from their durable origin records **before** its
  lease closes, while the run is still identifiable.
- An unbound lease closes only behind `verifyUnboundLeaseHasNoEffects`; a stray effect-shaped record refuses.
- The sweep re-reads the set after the callbacks, so a fold that resolved nothing cannot report a vacuous
  success, and only an empty final set mints the `ClosedAbandonedHarnessRuns` proof (carrying the swept
  count) that `withHarnessRoot` consumes after `sweptSetStillEmpty` re-checks emptiness in its own entry.
- The sweep enumerates only harness leases: the reserved Production invocation lease is shaped identically but
  belongs to the other profile's recovery — see [rationale.md](rationale.md).
- Harness close releases mode after the lease closes. Under the same protected entry as its initial
  scan, the liveness-guarded sweep releases a stranded `harness:<run>` mode when that exact lease is
  Closed or absent. An undecodable lease, or a lease key whose run segment fails `parseRunKey`, refuses
  the sweep with `ModeMalformedRecord` naming the key.

#### Validation

`AuthoritySpec` covers the unbound close, the effect-record refusal, the vacuous-success refusal, and the
live-Production exclusion. `HarnessSpec` ("racing harnesses converge on exactly one authoritative
acquisition") starts four real processes together and proves exactly one acquires the run.

The sprint closes when `AuthoritySpec` also carries: a split-close case that leaves a harness lease
`LeaseClosed` while the mode record still reads `harness:<run>` (the state a death between the lease write and
the mode write of `finalizeHarnessClose`, `closeHarnessRun`, or the sweep's unbound branch leaves), then runs
`recoverAbandonedHarnessRuns` and `withHarnessRoot` and asserts the successor is admitted and the mode record is
absent — or, if the two writes become one coordinator transaction, an interrupted-transaction fixture at every
prefix that converges to closed lease plus absent mode; a malformed-lease case writing `not-a-lease` at a harness
lease key and a well-formed lease under a 49-character run segment, each asserting `recoverAbandonedHarnessRuns`
and `withHarnessRoot` refuse with `ModeMalformedRecord` naming the key and leave the record intact; and a
stale-proof case that mints `ClosedAbandonedHarnessRuns` on an empty store, then abandons a bound run and
releases that run's mode (so `acquireHarnessMode` cannot be the refusing guard), then calls `withHarnessRoot`
with the stale proof and asserts `Left (ModeRecoveryRequired <run>)`, that the callback is not entered, and
that the mode and lease records are unchanged. `cabal test all` from `core/` passes.

2026-11-25: The abandoned-run AuthoritySpec cases, four-process Harness acquisition race,
and documentation validator passed 43 cases in 14.08 seconds on native Ubuntu 24.04.5 x86_64
with GHC 9.12.4 and Cabal 3.16.1.0. The split-close fixtures reconstruct both the Closed and absent
lease states. The sweep checks the retained mode inside its protected scan and preserves the
lease bytes. The full core gate passed all 5,654 cases in 1,929.00 seconds and the provider
baseline.

#### Remaining Work

None.

### Sprint 18.2: Reopening a bound abandoned run [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Classify and reopen one sweep-proved bound run under fresh, destroy-only recovery authority.

#### Deliverables

- `withAbandonedHarnessRun` rechecks the sweep-minted bound lease, immutable snapshot, mode, and durable
  invocation classification before allocating a fresh broker generation.
- Its rank-2 continuation retains the old snapshot, bound lease and mode, destroy-only root, recovery kind,
  close root, broker, old-permit fence set, verified session/operation manifest, recorded-session
  interpretation, and current-broker session admission as one consistent package.
- `Closing` resumes only its recorded epoch. An ordinary or incomplete-migration revision closes only after
  `verifyNoProjectResourcesAcquired`; a completed migration follows the stable migration key rather than
  current config.
- Fence rotation enumerates authority-bearing operation keys before superseding the epoch; manifest verification
  pairs the independent complete session and operation sets, including zero-operation sessions.
- Recorded-session interpretation rebinds Open sessions to the fresh generation, settles each recognized
  disposition, leaves committed and terminal work unchanged, and refuses an unknown phase.
- Snapshot/lease divergence is a substitution refusal (Sprint 18.22 removes the harness migration exception).
- A Production terminal acknowledgment (`InvocationAcknowledged`) under a Harness run refuses with
  `ModeWrongRecoveryScope "harness" _`, and `resumeHarnessClose` refuses it with `ModeClosureMismatch`.

#### Validation

`AuthoritySpec`, `SessionSpec`, and `HarnessSpec` cover the yielded shape, close resumption, no-effect
settlement, all recovery kinds, exact-set session interpretation, wrong bindings and epochs, and successor
admission through the production ownership bracket.

The sprint closes when: `AuthoritySpec` carries a scope-crossing case that abandons a bound Harness run, writes
`ack\t<key>` at its invocation record, and asserts `withAbandonedHarnessRun` and `recoverAbandonedHarnessRuns`
refuse with `ModeWrongRecoveryScope "harness" _` and `resumeHarnessClose` with `ModeClosureMismatch`, mode and
lease unchanged; the cases "reopening an abandoned bound run yields destroy-only authority on a fresh
generation", "a persisted closing epoch is reopened as the closing branch", "a run with no persisted close has
nothing to resume", and "an unbound lease cannot be reopened; only the sweep may close it" each count their
callback invocations in an `IORef` and assert exactly one after the sweep; "a persisted closing epoch is resumed,
and only at its own epoch" also presents `epoch - 1` and asserts the same mismatch; "a closing project admits no
new session, and only its own epoch resumes" also presents epoch 5 against the persisted 7 and snapshots every
protected record (key, version, bytes) before the same-epoch resume and asserts the store is unchanged after it,
and "only the matching closing epoch can become closed" also presents epoch 5; those cases also assert
`harnessCloseRun`, `harnessCloseEpoch`, `harnessCloseOrigin`, `incompleteRunLeaseRunText`, and
`incompleteRunLeaseKind` against the run and epoch they set up; and `HarnessSpec` carries a persisted-Closing
case that drives a Harness run through `authorizeHarnessClose`, abandons it before `finalizeHarnessClose`, runs
the next run through `protectedProjectRunOwnership`, and asserts the successor is admitted, the abandoned run's
data-root generation and generated config are gone, and its lease reads `LeaseClosed`. `cabal test all` from
`core/` passes.

2026-11-25: The focused Authority, persisted-Closing Harness process, and documentation cases
passed 47 tests in 11.93 seconds under GHC 9.12.4 and Cabal 3.16.1.0 on native Ubuntu 24.04.5 x86_64.
The torn mode/lease refusal left the broker and protected records intact, and the successor Harness run
removed the abandoned config and data generation before admission. The full core gate passed 5,657
cases in 1,877.78 seconds and the provider baseline.

#### Remaining Work

None.

### Sprint 18.3: The durable migration barrier [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Persist and classify both sides of the migration activation barrier.

#### Deliverables

- `withProjectUpMigrationProfile` is a pure check over the Production `ProjectUp` root, mode lease, old bound
  lease, and verified snapshot: it refuses a root/mode broker-epoch mismatch (`ModeEpochMismatch`), a
  run-key mismatch, a bound lease whose binding origin is not `FreshBinding`, and a spec or plan digest that
  differs from the snapshot (each `ModeSnapshotMismatch`); it carries no plan.
- `withProspectiveMigrationPlan` records a non-authorizing digest candidate under the stable migration key and
  reads it back; the same-plan case refuses and retry converges on the same key.
- `withPlanMigration` records `IncompleteMigration` before compare-and-swapping the lease from bound to frozen,
  so a pre-barrier crash retains the old lineage and cannot prepare through the frozen lease.
- `commitMigrationActivation` switches the frozen lineage to the candidate-bound lease, records
  `CompletedMigration`, and idempotently completes the record after a post-swap crash.
- `withCompletedMigrationRecovery` selects only the completed branch and recovers the superseded digest from
  the stable key; `RecoveredProductionLifecycleProfile` cannot become a fresh or teardown profile.

#### Validation

`AuthoritySpec` covers stable candidate identity, same-plan refusal, incomplete freeze, completed lineage
switch, idempotent commit, both crash classifications, and configless digest recovery. `SessionSpec` covers
the recorded-session evidence retained beside the barrier.

The sprint closes when `AuthoritySpec`'s migration group carries one case per `withProjectUpMigrationProfile`
refusal branch, each calling the function directly and matching the exact constructor: broker-epoch mismatch
→ `ModeEpochMismatch`, run-key mismatch → `ModeSnapshotMismatch`, a non-`FreshBinding` bound lease →
`ModeSnapshotMismatch "fresh lease binding" "recovered or migrated lease binding"` (presented twice: once with
the `ExistingBinding` lease `cancelIncompletePlanMigrationForTeardown` returns, once with the `MigratedBinding`
lease `commitMigrationActivation` returns), and spec- and plan-digest mismatch → `ModeSnapshotMismatch`; the
migration cases also assert `migrationProfileRun`, `migrationProfileOldSpecDigest`, `migrationProfileEpoch`,
`frozenMigrationRun`, `migrationBarrierKey`, and `prospectiveSnapshotConfigDigest` against the values their
fixture set up; and `cabal test all` from `core/` passes.

2026-11-25: The focused migration, session, and documentation run passed 356 tests in 43.69 seconds
on native Ubuntu 24.04.5 x86_64 with GHC 9.12.4 and Cabal 3.16.1.0. Separate verified snapshots
exercise run, spec, and plan mismatches. Existing and migrated binding fixtures call the migration
profile directly. The snapshot retains the verified run key, allowing the mismatched-run fixture
to reach the runtime check. The full core gate passed 5,660 cases in 1,930.08 seconds and the
provider baseline.

#### Remaining Work

None.

### Sprint 18.4: Verified resource-record bundles [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/ResourceRecord.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Reconcile.hs`,
`core/hostbootstrap-core/test/ResourceRecordSpec.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Bind each durable resource disposition to the exact plan, frame, operation, generation, and ownership
evidence recovery needs.

#### Deliverables

- Opaque `VerifiedResourceRecordBundle` is the sole verified view of one canonical resource record.
- The canonical bytes carry the plan digest, frame and resource keys, generation, ownership operation key,
  record version, phase, adapter revision, and disposition; protected verification checks every binding.
- Its eliminator yields a receipt only for an owned member and a verified tombstone only for a released member;
  malformed versions and any substitution refuse.

#### Validation

`ResourceRecordSpec` pins canonical round trips and every wrong-binding refusal. `CompileFailSpec` pins the
hidden constructor and the separation between owned receipts and released tombstones.

On 2026-08-22, the focused resource-record group passed all five runtime and compile-fail cases, and
`cabal test all --ghc-options=-Werror` passed all 2,319 tests on linux-cpu.

The sprint closes when `ResourceRecordSpec`'s key case uses identities that share a long common prefix and
differ only in the last character, plus a same-resource-in-two-frames pair and a split-boundary pair
(`("ab", "c")` against `("a", "bc")`), asserting each key is `Right` and the pair differs; and the format,
trailing-byte, and noncanonical-word cases each match the refusal's cause text ("resource record format version
differs", "resource record has trailing bytes", "not a canonical positive word") instead of accepting any
`Left`, with added cases substituting the domain field (index 0, "resource record domain differs"), emptying
the phase field ("resource record phase is empty"), and putting invalid UTF-8 in the frame field ("resource
record frame key is not UTF-8"); and `cabal test all` from `core/` passes.

2026-11-25: The resource-record and document validation group passed all 31 cases in 10.78 seconds
on native Ubuntu 24.04.5 x86_64 with GHC 9.12.4 and Cabal 3.16.1.0. Each collision pair constructs
two bounded keys and compares them. The malformed records assert their exact failure and recovery
disposition. The full core gate passed 5,660 cases in 2,065.65 seconds and the provider baseline.

#### Remaining Work

None.

### Sprint 18.5: Typed resource settlement phases [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Reconcile.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Cluster/Reconcile.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider/Reconcile.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Derive the durable resource phase from its handle index and the predecessor phase from
verified transition evidence.

#### Deliverables

- All resource settlement APIs take a typed phase, and managed phase settlement retains the
  checked `PhaseAdvance` evidence identifying its predecessor.
- The provider and cluster callers enter those APIs without writing phase text.
- Released records retain the handle's last owned phase with a released disposition.

#### Validation

The demo suite passed all 178 cases in 2.30 s. The focused core run passed all 510 cases in
304.29 s across `ChainSpec`, `ReconcileSpec` (including cluster and provider fixtures),
`ProviderBackendSpec`, the documentation validator, and the compile-fail case that demonstrates
that a Stopped handle cannot select a Running settlement. The ordinary `cabal test all`
gate passed all 5,661 core cases in 2,329.74 s and the provider baseline. Phase 15.70 restored the
confirmed Incus and Direct evidence before Phase 16.107 restored the bare cluster-live evidence.

#### Remaining Work

None.

### Sprint 18.5a: Remove managed authority at release [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Reconcile.hs`,
`core/hostbootstrap-core/internal/lifecycle-representation/HostBootstrap/Lifecycle/Execution/Core.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Execution/Internal.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Retain the exact release for publication and withhold managed authority from dependency readers.

#### Deliverables

- The settlement carrier retains released bytes for the same writer. All managed resource and
  receipt openers refuse the released member.
- Managed phase and released settlement for a resource outside the node's view both return the
  out-of-view conflict before rendering its bytes.

#### Validation

On 2026-11-25, the focused `ReconcileSpec`, `ChainSpec`, and documentation validator run
passed all 243 cases in 257.71 s. The release case retained the canonical publication bytes and
their exact predecessor while all three managed readback paths refused. Out-of-view phase and
release settlement both returned the view conflict despite an invalid adapter and left the prior
owned entry intact. The bare cluster leg passed 1/1 in `run-82f9e685b8`. The full core gate
passed all 5,661 cases in 2,706.83 s and the provider baseline. Phase 16.108 restored the
covered-source evidence.

#### Remaining Work

None.

### Sprint 18.6: The complete resource-record set [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/ResourceRecord.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Prove that recovery and migration hold exactly the resource members declared by the bound snapshot.

#### Deliverables

- Opaque `VerifiedResourceRecordSet` is minted only by a protected exact-set fold over the bound
  snapshot and resource key space. The versioned snapshot determines membership and the bound
  witness or a rank-2 continuation fixes the local plan identity.
- Missing, duplicate, extra, unknown, wrong-plan and wrong-key members refuse. An existing
  digest-only snapshot has its own malformed-snapshot refusal.
- The set digest includes the plan digest after the domain tag and the canonical records sorted
  by (frame, resource). Empty sets therefore bind to their plans.
- Fixture rendering rejects missing planned operations and resource-kind refusals. Singleton and
  two-member fixtures assert their exact record counts, including the fixtures used by the harness.

#### Validation

On 2026-08-22, all six focused `ResourceRecordSpec` cases passed, including exact-set success, missing and
extra refusal, canonical member refusals, and stable immutable read-back. The two public compile-fail cases
proved that callers could neither construct `VerifiedResourceRecordSet` nor combine snapshot evidence
from distinct plan digests. `cabal test all --ghc-options=-Werror` passed all 2,329 tests on linux-cpu,
including governed documentation validation.

On 2026-11-25, all 108 focused resource-record, recovery, harness, and documentation cases
passed in 30.08 s. They checked wrong-plan, partial membership, wrong-key, cross-store, mismatched
bound snapshot, digest-only, malformed step and duplicate-member refusals. Forward and reverse
writes agreed. Changing only generation or disposition changed the digest, as did changing
the plan of an empty set. The fixed two-member digest was
`7dd9c4c8a032189f7b90aafa87aee96f48c6d0123302f8d4997faeea04b6ecdf`. The first full core gate
ran 5,672 cases in 2,453.87 s and failed the plan-kernel import audit. The audit now lists the
resource-record verifier and pins its exact snapshot-type and read-only membership imports.
The revised audit and both public resource-set compile-fail cases passed together. On
2026-11-26, the full core rerun passed all 5,672 cases in 2,068.67 s and the provider baseline.

#### Remaining Work

None.

### Sprint 18.6a: Cross-check resource disposition against the journal [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/ResourceRecord.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Establish that the durable resource disposition agrees with the committed ownership settlement
read through the same protected store entry.

#### Deliverables

- The exact-set fold reads the committed journal settlement for each member's ownership
  operation key within the same protected entry and refuses a disagreement.
- Fixtures author the matching journal settlement explicitly and exercise both disagreement
  directions with exact `ModeMalformedRecord` refusals.
- A recovered teardown publishes its definite release under the same protected entry. A retry
  finishes the exact pending resource-record write and keeps any newer generation intact.

#### Validation

On 2026-11-26, the focused resource-record, recovery, harness, session, and documentation cases
passed all 427 checks. They exercised both disposition disagreements, superseding committed
outcomes independent of session-name order, and replay of the precise recovered release.
A changed resource generation stayed untouched. The full core gate passed all 5,676 cases
in 1,878.31 s and the provider baseline.

#### Remaining Work

None.

### Sprint 18.7: Broker-bound resource rehydration [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/ResourceRecord.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Rebind the complete durable set to fresh local identities and the recovery broker.

#### Deliverables

- The opaque `RehydratedResourceSet` binds the verified set, snapshot plan digest, record-set digest,
  and recovery broker generation after rereading every protected member and matching its bytes.
- The recovery broker must match the store's current allocation. A superseded broker cannot rebind.
- Any changed or missing member refuses the entire set and names that member. The callback cannot
  open any member of a refused set.
- The owned eliminator alone yields the rebound handle and receipt. The released eliminator alone
  yields the tombstone. Raw records and receipts cannot authorize rehydration or rollover.

#### Validation

On 2026-08-22, all eight focused `ResourceRecordSpec` cases passed, including mixed owned/released
rehydration and wrong-store refusal. Three focused public compile-fail cases proved the rehydrated set
is unforgeable, raw ownership receipts cannot become rehydrated receipts, and broker indices are nominal.
`cabal test all --ghc-options=-Werror` passed all 2,334 tests on linux-cpu, including governed
documentation validation.

On 2026-11-26, all 497 focused resource-record, recovery, harness, migration, compile-fail,
and documentation cases passed in 48.21 s. They covered changed and deleted members, refused
the entire set before exposing authority, and checked wrong-store and superseded-broker refusal.
The full core gate passed all 5,679 cases in 1,975.06 s and the provider baseline.

#### Remaining Work

None.

### Sprint 18.7a: Carry the verified plan through recovered release [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/ResourceRecord.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Derive recovered release from the exact rehydrated handle and receipt.

#### Deliverables

- Each rehydrated handle retains the set's plan digest. The release transition derives its key
  and bytes from that digest.
- Remove the unused `withVerifiedResourceRecordSetKernel`, `rehydratedHandleResourceKernel`,
  and `rehydratedTombstoneResourceKernel` exports. Document the rehydrated receipt minting path.

#### Validation

On 2026-11-26, all 117 focused resource-record, recovery, harness, compile-fail, and documentation
cases passed in 24.64 s. The mixed fixture released the owned provider through its rehydrated
handle and receipt, verified the canonical provider release, and read back the original released
cluster bytes. The full core gate passed all 5,679 cases in 1,925.29 s and the provider baseline.

#### Remaining Work

None.

### Sprint 18.8: Scope-correct prospective migration [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/test/AuthoritySpec.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Build and persist the prospective revision from the scope-correct config and non-empty plan draft before the
old revision freezes.

#### Deliverables

- `withProspectiveMigrationPlan` consumes the exact migration profile and old-bound package together with the
  scope-correct codec, verified config wire, validated config, and non-empty draft.
- The bracket creates one local candidate plan, digest binding, and non-authorizing
  `ProspectivePlanSnapshot`, then fsyncs and authoritatively reads back their exact canonical bytes and binding.
- Same-plan, empty-draft, read-back, or config/draft mismatch refuses before freeze; a pre-freeze crash leaves
  only the stable, unreferenced candidate record.

#### Validation

`AuthoritySpec` covers the scope-correct success path, byte-identical read-back, every mismatch, same-plan and
empty-draft refusal, and a crash after candidate persistence with the old revision still active.

On 2026-08-22, all 12 focused plan-migration authority cases passed, including scope-correct canonical
construction, same-plan refusal, exact authoritative read-back, conflicting persisted bytes, config/draft
mismatch, and the pre-freeze active-revision invariant. Two focused public compile-fail cases proved that an
empty draft list and cross-config wire/config evidence cannot enter the bracket. `cabal test all
--ghc-options=-Werror` passed all 2,339 tests on linux-cpu, including governed documentation validation.

On 2026-11-26, the focused authority, documentation, and prospective migration compile-fail
run passed all 404 cases in 31.23 s. The same-plan case entered at the original root and
configuration, asserted both refusal digest fields, and found no candidate. After the success
continuation the old bound lease bytes and version were unchanged, the revision was
`NormalRevision`, and exactly one prospect held the expected canonical record. The
configuration/draft mismatch reported both exact digests and left no prospective record.
The full core gate passed all 5,679 cases in 1,997.64 s and the provider baseline.

#### Remaining Work

None.

### Sprint 18.9: Configful completed-plan reconstruction [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/test/AuthoritySpec.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Rebuild configful forward state only when the supplied config and draft render the exact persisted candidate.

#### Deliverables

- `withCompletedMigrationPlan` loads the prospective snapshot named by the completed migration's stable key;
  no caller supplies candidate bytes or chooses either digest.
- The bracket consumes the exact new-bound recovery profile, scope-correct codec and config, and non-empty
  draft, yielding migration-local plan/binding authority only after exact canonical equality.
- Every metadata or byte mismatch, missing/malformed/unknown candidate, and authority substitution refuses while
  retaining the committed lease and mode.

#### Validation

`AuthoritySpec` ("completed-plan reconstruction refuses changed inputs and missing candidate state") covers
exact reconstruction and changed config, changed draft (`ModeInvalidIdentity`), a candidate overwritten with
arbitrary bytes (`ModeMalformedRecord`), and a deleted candidate (`ModeSnapshotMissing`), with the committed
lease retained.

On 2026-08-22, the focused migration group passed, including exact configful reconstruction, changed
config/draft refusal, malformed and missing candidate refusal, and retention of the committed lease. The
public constructor-forging boundary for the completed recovery profile also passed. `cabal test all
--ghc-options=-Werror` passed all 2,341 tests on linux-cpu, including governed documentation validation.

On 2026-11-26, all 404 focused authority, completed-migration compile-fail, and documentation
cases passed in 39.24 s. The refusal cases checked a changed config with matching drafts, a
different implementation revision, a distinct real completed migration key, a candidate with
an unknown wire version, malformed bytes, and a missing record. The committed lease and mode
bytes and versions stayed unchanged. The full core gate tested the final barrier-key lookup
and passed all 5,680 cases in 1,899.61 s and the provider baseline.

#### Remaining Work

None.

### Sprint 18.10: Complete-set migration freeze [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/ResourceRecord.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Freeze the old revision only while holding its exact session, operation, preparation, and resource sets.

#### Deliverables

- `withPlanMigration` derives the complete old `VerifiedResourceRecordSet` internally and records its digest
  with the same stable migration key that freezes the lease and revokes session admission.
- Session opening and freeze contend on the same revision version; freeze settles only after every independently
  enumerated session is Closed and every prepared operation is drained or authoritatively fenced.
- The exact-set fold verifies each owned or released member once and the frozen lease (`LeaseFrozen`) pins
  the resulting set digest, which commit and frozen recovery recompute and compare; no per-member staging
  record is written. Incomplete/inconsistent sets retain the old revision, while retry converges only for the
  same stable key, candidate, and set digest.
- Before it settles the old revision or writes the revision kind, `withPlanMigration` validates the lease (bound
  to the profile's old digests at the profile's epoch, or already frozen under the same key, set digest, and
  epoch) and checks the candidate's key equals `stableMigrationKeyFor profile (prospectiveSnapshotPlanDigest
  candidate)`; a refused freeze leaves the revision kind, sessions, and permits untouched.

#### Validation

`AuthoritySpec` and `SessionSpec` cover session/freeze races, prepared-operation drainage, every exact-set
refusal, retry convergence, and kills before and after the atomic freeze.

On 2026-08-22, the focused migration group passed all 20 cases. The migration fixture now uses a canonical
old plan and its exact protected resource record; freeze derives membership from the snapshot retained by the
sole profile producer, runs the established fence/manifest/interpreter/Closed-session chain, and persists the
64-character SHA-256 set digest in the frozen lease. Exact stable-key/set retry converged. The existing
`ResourceRecordSpec` and `SessionSpec` exact-set, independently enumerated session, prepared-operation fence,
and crash-retry cases passed as part of the full gate. `cabal test all --ghc-options=-Werror` passed all 2,341
tests on linux-cpu, including governed documentation validation.

On 2026-11-26, the first focused run exercised 748 cases. It verified the exact frozen lease,
refused ordinary binding, and checked stale epochs on bound and frozen leases. A second key and a
candidate from another profile both refused with the protected record image unchanged. The
placement audit needed to recognize the key check before ordinary project admission. The focused
rerun passed all 748 cases after the audit was updated. The full core gate passed all 5,683
cases in 1,868.56 s and the provider baseline.

#### Remaining Work

None.

### Sprint 18.11: Frozen migration recovery [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/test/AuthoritySpec.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Resume or cancel the exact frozen old-active migration named by a `FrozenMigrationRunLease`, rereading every
durable record before acting on it. `withPlanMigration` is the only producer of that capability, so these
functions serve the invocation that froze the lease; the durable-state opener that mints the capability for a
later invocation after a pre-commit process death is Sprint 18.21's.

#### Deliverables

- `withRecoveredMigrationPlanSnapshot` is reachable only from `IncompleteMigration` with the matching frozen
  lease; it loads the prospective snapshot and resource-set digest named by the durable stable key.
- A fresh rank-2 migration identity rebuilds only byte-identical supplied config/drafts. Typed down/destroy
  cancellation (`cancelIncompletePlanMigrationForTeardown`) refuses `ProjectUp`, requires the recorded revision
  kind to be `IncompleteMigration` with the frozen stable key (or `NormalRevision` beside the exact restored
  old-bound lease on retry), compare-and-swaps the frozen lease back to the old-bound lease, and records
  `NormalRevision`; the stable-keyed candidate record stays behind as a non-authorizing, unreferenced record.
- Both readers report a revision kind the same way: `IncompleteMigration` naming another key refuses with
  `ModeSnapshotMismatch <frozen key> <recorded key>`; `NormalRevision` beside a still-frozen lease and
  `CompletedMigration` refuse with `ModeWrongRecoveryScope "incomplete-migration" <openRevisionKindName kind>`.
- Epoch agreement is a type-level fact: the recovery epoch and the frozen lease share the `brokerGeneration`
  index, and every `BrokerEpoch` at one index carries one word, so cancellation's term-level
  `ModeEpochMismatch` comparison is defence in depth that no public caller can reach.
- Missing, changed, or unknown candidate/set state retains the freeze; neither recovery branch opens a session,
  issues preparation authority, or creates a second candidate.

#### Validation

`AuthoritySpec` covers post-freeze configful resume through `withRecoveredMigrationPlanSnapshot` (success
path only) and down/destroy cancellation with retry convergence ("down cancellation restores only the
old-bound lineage and converges").

On 2026-08-22, the focused migration group passed. Frozen reconstruction rereads and matches the incomplete
revision kind, full frozen lease tuple, stable-keyed prospective bytes, canonical old snapshot, and recomputed
exact-set digest before the rank-2 configful plan continuation; it exposes no session/preparation authority.
Typed down/destroy cancellation restored only the old bound digest and converged across both verbs.
`cabal test all --ghc-options=-Werror` passed all 2,342 tests on linux-cpu, including governed documentation
validation.

Every case below starts from the real `withPlanMigration` bracket and uses the `FrozenMigrationRunLease` it
returns. A test changes the revision kind by locating the run's `migration.<project>.<run>` record through
`listProtectedRecords` and compare-and-swapping well-formed bytes into it (`normal`, `incomplete<TAB><key>`,
`completed<TAB><key>`), and replaces the lease by compare-and-swapping `bound<TAB><epoch><TAB><old spec
digest><TAB><candidate plan digest>` into the lease record: a `LeaseBound` that is neither the frozen tuple nor
the restored old-bound lease.

The sprint closes when `AuthoritySpec`'s `migrationCases` carries these `withRecoveredMigrationPlanSnapshot`
refusal cases, each asserting the exact constructor and that the lease record's version and bytes are
unchanged:

- changed config wire → `ModeSnapshotMismatch <persisted config digest> <wire config digest>`;
- candidate record overwritten with undecodable bytes → `ModeMalformedRecord <prospective record key>`;
- candidate record overwritten with the well-formed prospective bytes a second `withProspectiveMigrationPlan`
  call with a changed config persists under its own key →
  `ModeSnapshotMismatch "recovered migration candidate" "changed prospective snapshot"`;
- the single resource bundle re-rendered with a different generation through `renderResourceRecordBundle` →
  `ModeSnapshotMismatch <frozen set digest> <recomputed set digest>`;
- recorded revision kind `NormalRevision`, and separately `CompletedMigration <frozen key>` →
  `ModeWrongRecoveryScope "incomplete-migration" <kind name>`;
- recorded `IncompleteMigration` naming another key → `ModeSnapshotMismatch <frozen key> <recorded key>`;
- lease replaced as above → `ModeSnapshotMismatch "frozen migration lease" "different durable lease"`.

It also carries these `cancelIncompletePlanMigrationForTeardown` refusal cases, each asserting the exact
constructor and that the lease record's version and bytes and the revision-kind record are unchanged:
`ProjectUp` → `ModeWrongRecoveryScope "down-or-destroy" "up"`; a session on another protected store →
`ModeSnapshotMismatch "frozen migration store" "different protected store"`; the lease replaced as above →
`ModeSnapshotMismatch "frozen migration lease" "different durable lease"`; `NormalRevision` over the still-frozen
lease, and separately `CompletedMigration <frozen key>` → `ModeWrongRecoveryScope "incomplete-migration" <kind
name>`; and `IncompleteMigration` naming another key → `ModeSnapshotMismatch <frozen key> <recorded key>`. No
case targets the recovery-epoch comparison, which the shared `brokerGeneration` index makes unreachable.

On 2026-11-26, all 750 focused authority, session, resource-record, and documentation cases
passed in 75.01 s. The frozen fixtures exercised all listed refusal constructors, including
the exact recomputed digest for a changed generation. The tests compared every protected record
and version before and after each refusal. Down cancellation followed by destroy retry left the
restored records unchanged. The full core gate passed all 5,685 cases in 2,074.01 s and
the provider baseline.

#### Remaining Work

None.

### Sprint 18.12: Complete-set migration commit [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Transaction.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Lifecycle/Session/Testing.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Switch revision lineage only by consuming the frozen lease and the exact staged resource set together.

#### Deliverables

- `commitMigrationActivation` consumes the frozen lease, stable-keyed candidate proof, and exact staged set;
  none can be selected independently.
- One protected transaction swaps the frozen lease to the strict `migrated-bound` lease (`LeaseMigrated`,
  carrying the stable key, set digest, and both old/new spec-plan pairs) and records `CompletedMigration` under
  the same stable key, yielding the new-bound lease and the `PlanMigrationBarrier`. The old resource records
  stay in place under the superseded plan digest with their owned/released dispositions; nothing is archived.
- Ordinary admission replays a partly applied migration descriptor before classification. It then
  sees the whole frozen pair or the whole completed pair. Retry converges on the same barrier, and
  old and new preparation authority never coexist.

#### Validation

`AuthoritySpec` covers the lineage switch, candidate and resource changes after freeze (each
`ModeSnapshotMismatch` with the old lineage retained), and idempotent re-commit.

On 2026-08-22, the focused migration group passed all 23 cases, including post-freeze candidate and exact-set
corruption refusal, stable barrier/set-digest equality, the pre-CAS frozen side, and idempotent post-CAS repair.
The commit CAS now writes a strict `migrated-bound` lease frame containing the stable key, set digest, and both
old/new spec-plan pairs; completed recovery recomputes and compares the exact set before yielding its barrier.
Owned/released dispositions remain in their unchanged canonical resource records. `cabal test all
--ghc-options=-Werror` passed all 2,344 tests on linux-cpu, including governed documentation validation.

On 2026-11-26, all 750 focused authority, session, resource-record, and documentation cases passed
in 66.07 s. An applying descriptor with only its lease target materialized was replayed before resume,
cancellation, and completed recovery classified the state. The tests also checked manual legacy
lease-only retry, the unchanged migrated lease version and bytes, well-formed changed candidate and
resource refusals, and old-bound and wrong-epoch refusals. The full core gate included the final
commit origin and allocation checks and passed all 5,685 cases in 2,329.68 s and the provider baseline.

#### Remaining Work

None.

### Sprint 18.13: Complete-set migrated activation [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/test/AuthoritySpec.hs`, `core/hostbootstrap-core/test/CompileFailSpec.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Admit the new revision only from its local plan binding and the complete set carried across the barrier.

#### Deliverables

- `activateMigratedPlan` consumes the exact barrier, new-bound lease and active revision, local plan and
  persisted binding, and complete rehydrated set before exposing journal or preparation authority.
- It settles the old revision first (`settleRevision` over the old plan digest: fence old permits, verify the
  session manifest, interpret recorded sessions, and drive every old session to Closed, discarding that
  admission) before minting the new revision's `CurrentBrokerSessionAdmission`; no commit-to-activation kill
  can issue a prepared operation.
- Configful and configless completion share one kernel (`activateMigratedPlanConfigless`) and the same set
  digest and postcondition; a rehydrated set whose digest is not the barrier's set digest refuses with
  `ModeSnapshotMismatch` before a session opens.
- Lineage, plan, binding, and epoch agreement are type-level facts. The barrier, the new-bound lease, and the
  binding share the generative `newPlanDigest` index (`commitMigrationActivation` returns the lease and barrier
  together, and `withCompletedMigrationRecovery` reads the barrier from the presented lease's own run), the plan
  and binding share `newPlanId`, every producer of a value at a named index checks its digest text, and the
  lease and epoch share `brokerGeneration`. The kernel's term-level plan-digest and epoch comparisons and
  `activateMigratedPlan`'s plan and binding comparisons are defence in depth, and no runtime run-key comparison
  is added. A barrier from one migration presented with another migration's lease is a compile error.

#### Validation

`AuthoritySpec` covers configful activation from the commit ("activating the plan admits the new revision's
broker") and from completed recovery ("completed-migration recovery loads the candidate from the durable key"),
both success paths. `SessionSpec` covers fence rotation and stale-permit refusal for `withPreparedGate` in
isolation; no case drives them through activation.

On 2026-08-22, the focused migration group passed all 23 cases. Configful activation now requires the exact
candidate `ProjectPlan`, same-index digest binding, migrated-bound lease/barrier, broker epoch, and complete
broker-rehydrated old set. Completed configless recovery yields that same set from its protected exact-set read
and enters the shared activation kernel. The kernel checks lease plan digest, broker epoch, and set digest
before the established old-session/prepared-permit settlement and new-session admission chain. The focused
ordinary-admission source guard passed after being narrowed to the shared kernel. `cabal test all
--ghc-options=-Werror` passed all 2,344 tests on linux-cpu, including `SessionSpec` race/fence coverage and
governed documentation validation.

The sprint closes when these cases exist and pass, and `cabal test all` from `core/` passes:

- `CompileFailSpec` registers `CrossMigrationBarrierActivation.hs`, a fixture whose function takes a
  `PlanMigrationBarrier projectId oldPlanDigest firstNewPlanDigest` and a `BoundRunLease scope newSpecDigest
  secondNewPlanDigest brokerGeneration` as parameters and passes both to `activateMigratedPlanConfigless`; it is
  registered with the "Couldn't match type" phrase naming the two digest variables, copied from actual stderr.
- `AuthoritySpec` set-digest refusal, for `activateMigratedPlanConfigless` and, separately, `activateMigratedPlan`
  with the candidate plan and binding: after `commitMigrationActivation`, the single old resource bundle is
  re-rendered with a different generation through `renderResourceRecordBundle`, the old set is verified with
  `withVerifiedResourceRecordSet` (from the old `VerifiedPlanSnapshot` and `BoundPlanSnapshot`, which
  `withMigrationProfile` passes to its callback) and rehydrated with `withRehydratedResourceSet` under the
  migration epoch, and that set is presented with the commit's barrier and new-bound lease; activation refuses
  with `ModeSnapshotMismatch <barrier set digest> <presented set digest>` and no old-revision session settles.
- `AuthoritySpec` old-session settlement: before `withPlanMigration`, the test opens an old-revision session
  under the old plan digest (`openProjectJournal`, `openOperationSession`), establishes its fence
  (`establishInitialFence`), and registers one operation intent (`registerOperationIntent`), retaining the
  fence token and the post-intent permit; after `commitMigrationActivation` and `activateMigratedPlan`, that
  session reads Closed, and `withPreparedGate` with the retained token and permit refuses with
  `SessionFenceSuperseded`, so no old-revision operation can prepare once the new admission exists.
- The commit-to-activation kill is the `migration-committed` boundary of Sprint 18.19, whose successor converges
  through `withCompletedMigrationRecovery` and `activateMigratedPlanConfigless` and asserts old-permit refusal.

On 2026-11-26, `AuthoritySpec` verified both activation routes' changed-set refusal and preservation of the
old session. The migrated activation closed the old session and the retained permit failed with
`SessionFenceSuperseded`. `CompileFailSpec` verified the cross-migration digest diagnostic. The focused run
passed 726 cases in 124.22 s. From `core/`, `cabal test all --test-show-details=direct
--test-option=--hide-successes` passed all 5,688 core tests in 2,083.75 s. The provider-live suite reported its
ordinary baseline with live Incus disabled.

#### Remaining Work

None.

### Sprint 18.14: Snapshot-derived resource adapters [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/ResourceRecord.hs`,
`core/hostbootstrap-core/test/RecoverySpec.hs`, `core/hostbootstrap-core/test/HarnessSpec.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Resolve each recovered resource's executable teardown adapter from the bound non-secret snapshot and
complete resource set without reconstructing normal child config.

#### Deliverables

- Opaque `RecoveredProjectFrame` binds one decoded frame, its parent edge, teardown projection, plan digest,
  and exact `RehydratedResourceSet` membership.
- Completed configless recovery loads the exact prospective snapshot named by its stable key together with the
  superseded verified snapshot and supplies both, plus the superseded complete set, to
  `withMigratedRecoveredProjectFrames`, which admits candidate frames only when both snapshots carry identical
  resource membership; it never stops at parsed digest text.
- `withRecoveredProjectFrames` accepts only the bound verified snapshot and the complete rehydrated set of the
  same plan, and admits adapters through a core-fixed closed table (`preserve`, `core-managed`,
  `project-managed`, `step-declared`, each at revision 1); old config is never read and unknown versions
  refuse.
- Resolve each owned resource's reverse adapter from its own operation and frame in the canonical
  snapshot, including operations projected by the owning step.
- Resource eliminators expose only the owned handle/receipt or released tombstone at the forest's exact point;
  raw bytes, frame text, receipts, and adapter names cannot construct the frame.

#### Validation

`RecoverySpec` covers root and nested frames over a linear host→vm plan, released-tombstone elimination, and an
unknown adapter revision through `withRecoveredProjectFrames` (accepting any `Left`). `CompileFailSpec` pins
the hidden frame constructor. `AuthoritySpec` ("completed-migration recovery loads the candidate from the
durable key") drives `withMigratedRecoveredProjectFrames` on the success path.

The sprint closes when `RecoverySpec` carries: a foreign-plan case pairing a snapshot from one fixture plan with
a rehydrated set from another (indices coerced as `SessionSpec`'s drift cases do) asserting
`ModeMalformedRecord` containing "belongs to another plan"; a migrated-frames case over two canonical snapshots
with different resource members asserting "different resource membership"; the unknown-adapter case tightened
to `ModeMalformedRecord` containing "closed table"; a mixed-adapter frame case (a `preserve`
step and a `core-managed` step in one frame) asserting each resource is labelled with its own step's adapter;
and a corrupted-frame case that flips one field the `decodeRecoveryFrame` walk reads (the reverse-adapter kind
or its revision) inside an encoded step, recomputes the plan digest, and asserts `withRecoveredProjectFrames`
refuses with `ModeMalformedRecord`.
The pure "recovery is independent of config presence and contents" case is replaced by the `HarnessSpec` case
named in Remaining Work. `cabal test all` from `core/` passes.

On 2026-08-22, `RecoverySpec` passed all 8 selected cases and the focused migration group passed all 23
cases. Strict canonical decoding now reconstructs the linear root/nested frame topology and reverse-adapter
revision from the verified snapshot. `RecoveredProjectFrame` is nominal and constructor-hidden, retains the
complete broker-rehydrated set, and its fold exposes only an owned handle with its receipt or a released
tombstone at that frame. Completed migration recovery loads both the stable-keyed prospective snapshot and
the superseded verified snapshot; candidate frames are admitted over the superseded set only when their
canonical resource coordinates are identical. The configless harness path performs this frame reconstruction
before migrated activation. Config-present/edited/absent, foreign membership, released disposition, unknown
adapter revision, and constructor-forging cases refuse or eliminate as required. `cabal test all
--ghc-options=-Werror` passed all 2,351 tests on linux-cpu, including governed documentation validation.

On 2026-11-26, the first focused run passed the frame, adapter, and migration cases. The new Harness
case confirmed that an unrelated corrupt production config retains its independent existence guard after
the recovery sweep. The case now checks that both missing and corrupt configs yield the same release
event and that a retry after removal of the unrelated file does not release twice. The focused run
passed all 481 tests in 43.56 s, including `ProjectPlanSpec` and `DocValidatorSpec`.

On 2026-11-26, the full `cabal test all` from `core/` passed all 5,692 tests on linux-cpu (2,015 s); the
provider-live suite reported its documented unsupported skip.

#### Remaining Work

None.

### Sprint 18.14a: Durable recovery descent edges [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`,
`core/hostbootstrap-core/internal/lifecycle-representation/HostBootstrap/Lifecycle/Snapshot/Core.hs`,
`core/hostbootstrap-core/test/RecoverySpec.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Recover parent edges and child-first order from durable descent targets.

#### Deliverables

- The current canonical snapshot (format version 11) encodes each descent as a `descent` record carrying its
  destination frame and lift context.
- The recovery decoder reads the verified edges, admits one rooted, acyclic topology, and refuses conflicting
  parents, a descent into an undeclared frame, a cycle, and a root with a parent.
- Historical version 10 stays admitted and keeps its documented linear interpretation for configless teardown.

#### Validation

`RecoverySpec` asserts the durable edge `host → vm` for the nested plan and refuses a descent into the root
frame (cyclic) and into an undeclared frame. The golden snapshot bytes, version assertions, rehashed-header
fixtures, and the two-member resource-set test vector in `ProjectPlanSpec` and `ResourceRecordSpec` were
re-pinned to version 11. On 2026-11-26 the focused cases passed (`RecoverySpec` 19 of 19; the re-pinned
golden, version, and test-vector cases 9 of 9). The full `cabal test all` from `core/` then
passed all 5,695 tests on linux-cpu (2,450 s), including governed documentation validation.

#### Remaining Work

None. Sibling frames and a version-10 fixture case moved to Sprint 18.14b.

### Sprint 18.14b: Sibling-frame recovery topology [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/test/RecoverySpec.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Let recovery keep one frame as the shared parent of several child frames, independent of step order. The
forward step algebra's matching change is Sprint 18.14c; the durable reader already took destinations from the
version-11 snapshot, so this sprint proves it rather than changing it.

#### Deliverables

- Recovered siblings retain their shared parent independently of step order.
- Conflicting parents refuse, and a hand-built version-10 snapshot recovers as a linear topology.

#### Validation

`RecoverySpec` gained three cases, each reading `canonicalPlanRecoveryEdgesKernel` over a snapshot altered from a
real admitted plan: a host whose two child frames both recover `host` as their parent
(`[("host","vmx"),("host","ctr")]`, built by moving a VM-frame step into the host frame), a frame with two parents
refusing as "conflicting parents", and a version-10 rewrite of the nested plan recovering `[("host","vm")]`. All 26
`RecoverySpec` cases pass, and on 2026-12-01 the core `cabal test all` from `core/` passed all 5805 tests in
2259 s on native Ubuntu 24.04 x86_64 (GHC 9.12.4, Cabal 3.16.1.0), including governed documentation validation.

#### Remaining Work

None.

### Sprint 18.14c: Step algebra admits sibling descents [Planned]

**Status**: Planned
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/test/StepSpec.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Let one frame own several child frames in a plan, so the recovery topology Sprint 18.14b proved is expressible
going forward.

#### Deliverables

- The step algebra admits a frame with more than one descent target; `chainFrames` and `frameDescent` stop
  assuming a single linear chain, and `descentDestination` names each descent's own target instead of the next
  frame in chain order.

#### Validation

`StepSpec` replaces the `DuplicateFrameDescent` and `MissingFrameDescent` cases that pin the linear rule with the
sibling rule, and `cabal test all` from `core/` passes.

#### Remaining Work

- The whole sprint. `Step.hs` (`descentFailure`, `frameDescentCount`, `chainFrames`, `frameDescent`) and the
  chain consumers in `Lifecycle/Plan.hs` assume one chain; the existing refusals in `StepSpec`,
  `ProjectPlanSpec`, and `TeardownSpec` pin that rule and change with it.

### Sprint 18.15: Recovery-wire boundary admission [Active]

**Status**: Active
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Receiver.hs`,
`core/hostbootstrap-core/test/RecoverySpec.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`,
`documents/architecture/harness_workflow.md`

#### Objective

Use the authenticated-handoff phase's recovery wire as the sole nested entry from a recovered parent frame.

#### Deliverables

- The root builds `RecoveryProjectionBindingInput` from the bound snapshot's plan and exact edge through
  `withRecoveredChildProjectionBinding`, encodes the recovered set digest, child frame, adapter kind, and
  revision in the `hostbootstrap/recovered-frame-adapter` wire bytes, and alone calls
  `mkRecoveryProjectionBinding`.
- The child-side receiver (`Handoff/Receiver.hs`) decodes and verifies that recovered-frame adapter wire with
  `withVerifiedRecoveryWire` and its grant, rather than an adapter taken from a child config package;
  `withVerifiedRecoveryHandoff` joins the binding to the typed down/destroy handoff, which the descent entry
  consumes with the forest authorization point. Immediate parents receive no signing key.
- Replay or any plan/edge/frame/digest/payload/verb/phase mismatch refuses before dispatch; the boundary has no
  config handoff and no route to `ProjectUp`.

#### Validation

`RecoverySpec` builds a binding from two recovered frames, checks only that the wire and rendered binding are
non-empty, and refuses a reversed edge. `HandoffSpec` covers the generic recovery-wire refusals (wrong keys,
stores, broker generations, plans, edges, payloads, phases, verbs, replay) over wires that are not
recovered-frame bindings. `CompileFailSpec` pins that config handoff and recovery handoff are not
interchangeable.

The sprint closes when `RecoverySpec` carries: an exact-wire case that rebuilds the expected
`hostbootstrap/recovered-frame-adapter` bytes from the snapshot's set digest, the child frame name, and its
adapter and compares them byte-for-byte, and decodes the rendered binding asserting its plan digest, parent
frame `host`, child frame `vm`, and wire digest; a different-complete-set case asserting
`HandoffBindingMismatch` "the recovered frames do not retain the same complete resource set"; and a round-trip
case that passes the recovered binding and wire through `withVerifiedRecoveryWire` and the receiver, then
refuses a replay and a substituted plan, set digest, and child frame. `HandoffSpec` or `RecursiveLifecycleSpec`
carries one case that crosses a real process boundary with a recovered-frame wire. `cabal test all` from
`core/` passes.

On 2026-08-22, the focused recovery selection passed all 93 cases and `RecoverySpec` passed its 9 cases.
The root-only recovered-edge constructor now checks the exact parent relation and shared complete set, then
canonically frames the set digest, child frame, adapter kind, and revision before calling
`mkRecoveryProjectionBinding` with the root broker. The established authenticated recovery receiver verifies
that wire and its independently signed grant, joins it only to a teardown-phase Down/Destroy handoff, and
refuses wrong keys, stores, broker generations, plans, edges, payloads, phases, verbs, and replay. Existing
compile-fail fixtures keep config grants and recovery grants non-interchangeable. `cabal test all
--ghc-options=-Werror` passed all 2,352 tests on linux-cpu, including governed documentation validation.

#### Remaining Work

On 2026-11-26, `Receiver.classifyRecovery` began decoding any adapter that opens with the
`hostbootstrap/recovered-frame-adapter` tag through `decodeRecoveryAdapterWire` and refusing a malformed wire,
a child frame that differs from the authenticated edge, or an adapter outside the closed table. `RecoverySpec`
gained a case decoding the root-built wire to its child frame, adapter, and revision and refusing truncation,
trailing bytes, and an untagged adapter; it passed 20 of 20, and the existing `HandoffSpec` and
`RecursiveLifecycleSpec` suites passed 295 of 295. `RecoverySpec` also gained a case where frames over different complete sets (a live and a released fixture of
one plan) refuse to form a recovery edge with `the recovered frames do not retain the same complete resource
set`; it passed 21 of 21. Adapters without the tag are still accepted by the receiver, because the live
teardown path builds its adapter with `renderReverseAdapterKernel` from the rooted plan catalog on the same wire
kind, a separate producer from the configless recovered-frame adapter. The full `cabal test all` from
`core/` then passed all 5,697 tests on linux-cpu (2,807 s), including governed documentation validation.

#### Remaining Work

- Sprint 18.16's recovery executor sends the recovered-frame wire as its adapter, after which the receiver
  refuses an untagged adapter on a recovery-originated edge.
- Add the verified round-trip/replay/substitution case (passing the recovered binding and wire through
  `withVerifiedRecoveryWire` and the receiver, then refusing a replay and a substituted plan, set digest, and
  child frame) and the real-process recovered-frame case to `HandoffSpec` or `RecursiveLifecycleSpec`.

- Finding 2026-12-04: the verified round-trip case cannot be written against `withRecoveryRootFixtureFor`, whose root is `VerbUp` while recovery signing admits only Down or Destroy (`handoff: recovery admits only down or destroy, not up`). It needs a Destroy-verb recovery root fixture in `ResourceRecordSpec`, which the first step of the case must add.

### Sprint 18.16: Child-first abandoned-run teardown [Active]

**Status**: Active
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/harness_workflow.md`,
`documents/architecture/lifecycle_state_model.md`

#### Objective

Resolve a bound abandoned run that acquired resources by driving its recovered forest to terminal closure.

#### Deliverables

- The acquired-resource branch of `withAbandonedHarnessRun` opens the recovered frame-indexed forest from the
  bound snapshot and complete rehydrated set.
- The driver consumes one verified recovery handoff for each foreign cursor and settles every child before its
  parent, using exact recovered resources and no backend call for a released member.
- Recovery selects a phase 17 rooted release checkpoint through the verified abandoned session, validates its
  coordinates and resource transition under current authority, and reconciles it with the journal and
  durable resource before deciding whether another backend release is required.
- The production `test run` command path (`Command.hs` → `protectedProjectRunOwnership`) installs a real
  `RecoveredResourceExecutor` that dispatches each owned resource of a foreign frame through
  `withRecoveredChildProjectionBinding` and the authenticated recovery handoff (Sprint 18.15), and each
  resource of the root frame through the root's own reverse adapter; after each successful release
  `recordRecoveredResourceReleased` compare-and-swaps the owned record to its released bytes.
- Only settled destroy plus all sessions Closed authorizes harness closure and reclamation; every unresolved
  outcome retains the lease, mode, snapshot, and records, and the sweep reports the recovery failure that
  actually occurred (store, session, snapshot, closure, authorize, or finalize), not the pre-teardown ownership
  refusal.
- The recovered-resource executor seam is not part of the public library: no consumer can install an executor
  that reports a release the backend did not perform.

#### Validation

`RecoverySpec` covers multi-frame (host→vm) child-before-parent order through `driveRecoveredForest` with an
injected callback, released tombstones without a backend call, a backend refusal that stops before the parent
(accepting any `Left`), and a release callback that calls `recordRecoveredResourceReleased` twice (asserting
only that both calls return `Right`). `HarnessSpec` covers a single-frame (`host`) abandoned owned resource
released and closed, a failed release retained for exact retry, and a released tombstone closing without a
backend call — all through `protectedProjectRunOwnershipWithRecovery` with a test executor; the production
`protectedProjectRunOwnership` installs `refusingRecoveredResourceExecutor`.

The sprint closes when: `HarnessSpec` drives an abandoned bound run holding owned resources in two frames
(host→vm) through the production `protectedProjectRunOwnership` bracket and asserts the successor is admitted,
the vm resource is released before the host resource, both resource records read back as released, and the
lease is closed; `RecoverySpec`'s recorded-release case reads each resource key back from the protected store
after `driveRecoveredForest` returns and asserts its bytes equal the canonical released bytes, and also reads
the record between the two `recordRecoveredResourceReleased` calls and asserts it already holds the released
bytes, so idempotent retry is distinguished from a no-op; the backend-refusal case matches
`Left (ModeOwnershipUnresolved _ reason)` with `reason == "seeded child refusal"`; a `driveRecoveredForest` case over a foreign-plan rehydrated set asserts
`ModeOwnershipUnresolved` containing "belongs to another plan" with zero callback invocations; a
`driveRecoveredForest` case over `unknownAdapterPlan` asserts `ModeOwnershipUnresolved` containing "closed
table" with zero callback invocations; `RecoverySpec` carries two `recordRecoveredResourceReleased` refusal
cases inside the `driveRecoveredForest` callback — the member's record compare-and-swapped to different
canonical bytes (a higher generation) first, asserting `ModeSnapshotMismatch "owned recovery resource record" _`
with the record unchanged, and the record deleted first, asserting `ModeSnapshotMissing`; `HarnessSpec`
carries a case whose test executor releases the run's only resource and then rewrites the abandoned run's lease
record to different well-formed bytes, so the forest settles and `authorizeHarnessClose` refuses, asserting the
sweep returns that refusal rather than `ModeOwnershipUnresolved`; and `cabal test all` from `core/` passes.

On 2026-08-22, `RecoverySpec` passed all 13 cases, the abandoned-run selection passed all 33 cases, and the
focused recovered selection passed all 38 cases. The abandoned bound branch now rehydrates the snapshot's
complete resource set at the reopened broker, drives its frames child-first through the installed closed
recovery executor, skips backend dispatch for released tombstones, and CASes each successful owned release to
its canonical released record. Failure leaves the lease, mode, snapshot, and records recoverable; an exact
retry converges. Only the opaque complete-forest result plus an independently enumerated
`VerifiedAllSessionsClosed` can mint recovered settled-Destroy closure, after which the established persisted
Harness close authorization reclaims the run and finalizes it. `cabal test all --ghc-options=-Werror` passed
all 2,359 tests on linux-cpu, including governed documentation validation.

On 2026-11-26, `closeOrRecoverResources` began returning the recovery failure that actually occurred instead of
the earlier ownership refusal; the `HarnessSpec` case for an incomplete migration that recorded an effect now
asserts that failure (`HarnessSpec` 54 of 54). `RecoverySpec` tightened the backend-refusal case to
`ModeOwnershipUnresolved` with the seeded reason and gained foreign-plan and unknown-adapter
`driveRecoveredForest` cases asserting zero callback invocations (23 of 23). The full `cabal test all` from `core/` passed all
5,699 tests on linux-cpu (2,680 s), including governed documentation validation.

The recovered-resource executor constructor moved into the sealed `HostBootstrap.Lifecycle.Mode`; the public
`HostBootstrap.Harness.Ownership` exports `RecoveredResourceExecutor` abstractly, so no consumer of the library
can install an executor that reports a release the backend did not perform. The test suite builds one through the
sealed module (`HarnessSpec`, `RecoverySpec`, and the sealed-export pins passed, 545 of 545 in the focused run). The full
`cabal test all` from `core/` passed all 5,699 tests on linux-cpu (2,283 s), including governed documentation validation.

Design decision recorded 2026-12-01. The recovery executor is constructed in the command layer and injected into
the Harness ownership bracket; the sealed `RecoveredResourceExecutor` type stays in `HostBootstrap.Lifecycle.Mode`,
whose constructor cannot be reached by library consumers. The type cannot be built in `Mode.hs` itself, because the
executor must spawn each child frame through its lift context and complete the signed recovery handoff, and
`HostBootstrap.Handoff` and the process layer sit above `Mode` and are not imported by it. `HostBootstrap.Command`
already imports both and already builds the Harness ownership with `protectedProjectRunOwnership`, so it is the one
layer that can supply a frame-aware executor. The seam therefore needs one narrow exported constructor in `Mode`
whose callback can only return a settlement proof the handoff layer mints from a verified child release, never a
bare `Right ()`.

Why the root sweep alone cannot settle an abandoned multi-frame run (found while withdrawing the Sprint 19.11
hard-kill case): a root-store sweep sees only root-owned resource records. A child frame's session lives in that
child's store, and `recoverAbandonedSessions` deliberately refuses to sweep a session whose operation was killed
mid-effect, because its outcome is unknown. The next run's forward descent then fails in the child with "an older
session ... is still open" while the root's lease is already closed. Settling the child needs the recovery descent to
reach the child and reverse through its adapter, which is exactly what the executor does.

On 2026-12-02, `RecoverySpec` gained three cases (28 of 28 pass). The recorded-release case now reads the
released-record count from the protected store around each `recordRecoveredResourceReleased` call: it is 1 after
a member's first call and still 1 after its second, then 2 after both members, and the forest asserts
`recoveredForestPlanDigest` equals the snapshot's plan digest. A record rewritten to generation 99 first is
refused with `ModeSnapshotMismatch "owned recovery resource record"` and every record unchanged; a record
deleted first is refused with `ModeSnapshotMissing`. `HarnessSpec` gained a case whose test executor releases the
run's only resource and then persists a different Closing epoch for the run: the forest settles, `authorizeHarnessClose`
refuses, and the sweep returns that refusal (`expected InvocationClosing 7 but observed InvocationClosing 1`)
rather than the ownership refusal. The full `cabal test all` from `core/` passed all 5,844 tests on linux-cpu
(1,885 s), including governed documentation validation.

#### Remaining Work

- Replace `refusingRecoveredResourceExecutor` as the executor `protectedProjectRunOwnership` installs (and
  `ownRun` uses) with the real executor described in Deliverables: for a foreign frame it builds the recovered
  edge with `withRecoveredChildProjectionBinding`, sends the recovery handoff, and releases through the child's
  verified recovery descent (Sprint 18.15's receiver); for the root frame it calls the root's reverse adapter.
  With the refusing executor, any abandoned bound `test run` holding one owned resource fails every sweep with
  "no recovered backend is installed" and the lease, mode, and records stay stuck. Delete
  `refusingRecoveredResourceExecutor` once no caller remains.
- Reconstruct and validate an interrupted rooted release checkpoint against the abandoned session and current
  recovery authority; converge the matching journal and resource without repeating an already-proved release,
  and refuse foreign, stale, incomplete, or contradictory evidence without changing it.
- Add the production-bracket two-frame `HarnessSpec` case named in Validation; it needs the real executor above.
- Assert `recoveredForestPlanDigest` in the remaining existing forest cases (the recorded-release case asserts it).

### Sprint 18.17: Production lifecycle ownership adoption [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/test/LifecycleSpec.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`,
`documents/architecture/harness_workflow.md`

#### Objective

Retain the Production mode, canonical snapshot, binding, and bound invocation lease across the recursive
lifecycle command.

#### Deliverables

- The production command entry uses the composite Production root bracket rather than minting command authority
  beside lifecycle ownership.
- Plan construction persists and authoritatively verifies the exact canonical snapshot before `bindRunLease`
  yields the bound package and normal-active recovery evidence with identical indices through every frame.
- True-pre-effect refusal uses its dedicated close; every later failure remains recoverable, and no callback can
  retain an unbound lease or substitute snapshot/broker identity.
- `closeCompletedProductionInvocation` revalidates the stored Production mode's epoch against the bound lease's
  epoch and closes the invocation lease only at the bound lease's exact version and `LeaseBound` bytes; only an
  uncertain store write maps to `ProductionInvocationCloseUnknown`, and definite refusals return `Left`.

#### Validation

`LifecycleSpec` and `AuthoritySpec` cover the composite entry, snapshot read-back, exact lease binding,
true-pre-effect close, recoverable post-bind failure, and every scope/plan/broker substitution.

On 2026-08-22, the focused Production selection passed all 100 cases. The command's fresh route enters through
one `withProductionRoot`, derives its lifecycle profile and sole `ProjectPlan` beneath that composite root,
and calls `withPersistedPlanSnapshot` before the bound package enters `runExactProjectUp`. The recovered route
admits the existing bound snapshot once, refines the finalized spec/config/drafts under the same generative
plan identity, and threads the root authority, mode, lease, verified snapshot, bound snapshot, digest binding,
plan, current frame, and lifecycle context together. Source-shape and compile-fail cases exclude compatibility
or independently minted plan routes and cover every scope/spec/plan/broker substitution. The unchanged code
was included in the immediately preceding `cabal test all --ghc-options=-Werror` gate, which passed all 2,359
tests on linux-cpu.

The sprint closes when `AuthoritySpec` carries `closeCompletedProductionInvocation` cases for: a mode lease from
an earlier root (`ModeEpochMismatch`); Production mode released before the close (`ModeHeldByAnother "none"
"production"`); a stored Production mode re-epoched by a later invocation, presented with the earlier
invocation's completion proof, asserting refusal with the later invocation's lease untouched; a lease record
rewritten to different well-formed bytes, asserting a definite `Left` rather than
`ProductionInvocationCloseUnknown`; and an uncertain lease-close write, asserting
`ProductionInvocationCloseUnknown key` and that a retry with the same key converges; each successful close also
asserts `productionInvocationCompletedRun`; and `cabal test all` from `core/` passes.

On 2026-11-26, `closeCompletedProductionInvocation` began reading the stored Production mode with its epoch and
refusing a stale completion proof with `ModeEpochMismatch`, and closes the invocation lease through
`closeBoundLeaseExactly`, which compares the record's version and `LeaseBound` bytes to the bound lease. A lease
already closed at the bound epoch is an idempotent success; any other record is a definite refusal, and only a
store failure on the closing write maps to `ProductionInvocationCloseUnknown`. `AuthoritySpec` gained a case
rewriting the lease record before the close and asserting a definite `ModeEvidenceMismatch` rather than
`ProductionInvocationCloseUnknown`. The full `cabal test all` from `core/` passed all 5,700 tests on linux-cpu
(2,330 s), including governed documentation validation.

`AuthoritySpec` also covers a stored Production mode deleted before the close (`ModeHeldByAnother "none" "production"`)
and a stored mode re-epoched by a raw write to a later epoch while the earlier completion proof is presented
(`ModeEpochMismatch` naming the stored epoch); each asserts the invocation lease record is byte-identical before
and after the refused close. The full `cabal test all` suite from `core/` passed all 5,721 tests on linux-cpu
(1,781 s).

On 2026-12-01, `AuthoritySpec` gained "an uncertain lease-close write reports the exact close key and a retry
converges". It records the invocation acknowledgment, makes the store's `records` directory read-only so the
closing write fails, and asserts `ProductionInvocationCloseUnknown` carrying the same `InvocationCloseKey`; after
the directory is restored the same-key retry returns `ProductionInvocationCloseCommitted` for the bound run. The
case skips on Windows (ACLs) and as root (which bypasses mode checks), as its neighbouring denial fixtures do.
The full `cabal test all` from `core/` passed all 5806 tests in 1951.86 s on native Ubuntu 24.04 x86_64 (GHC
9.12.4, Cabal 3.16.1.0), including governed documentation validation.

#### Remaining Work

None.

### Sprint 18.18: Settled Production destroy closure [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Closure.hs`,
`core/hostbootstrap-core/test/LifecycleSpec.hs`, `core/hostbootstrap-core/test/AuthoritySpec.hs`,
`core/hostbootstrap-core/test/HandoffSpec.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Consume the recursive destroy proof at the Production closure boundary and nowhere else.

#### Deliverables

- A sealed `ProductionClosureAuthorization` retains the exact Production root and invocation lease.
  Settled closure requires `ProjectDestroy`, the unique-root `DestroySettled` proof, the bound canonical
  snapshot and an independently complete Closed session set. True-pre-effect closure retains the complete
  unbound Production root and verifies that no acquisition or effect record exists.
- The protected finalizer revalidates project, store, broker epoch, lease version and bytes, snapshot,
  current project journal and all sessions before admitting closure. Stale, substituted, partial or
  open-session evidence refuses without releasing ownership.
- The existing lifecycle redo coordinator commits Closed, the invocation lease close, the retained terminal
  intent and mode release as one logical transaction. Session opening competes on the same coordinator
  version, and ordinary admission recovers an interrupted materialization before exposing authority.
- A fresh, authorized Up can begin a new project journal generation after completed Destroy. Retained
  closure evidence cannot close that successor, and exact close retry performs no second transition.
- The public Production bracket consumes true-pre-effect closure on an unbound refusal or exception;
  bound failures retain their durable recovery state. A pre-effect authorization or release failure in that
  close is surfaced to the caller, never discarded.
- Every closure and completion proof compares its value-level plan digest with the bound lease's, and an
  undecodable reverse-root intent refuses with `ModeMalformedRecord`, not `ModeReverseRootInProgress`.

#### Validation

`LifecycleSpec` and `AuthoritySpec` cover settled destroy closure, down and partial-destroy refusal, wrong-lease
and open-session refusal, retry convergence, and absence of a second close or mode release.

On 2026-08-22, the focused Authority (112), Lifecycle excluding the separately named recursive group
(141), and Handoff (107) suites passed; `cabal test all --ghc-options=-Werror` passed all 2,359 tests on
linux-cpu.

On 2026-09-05, the native macOS arm64 warning-clean focused lifecycle, session, handoff and interruption
selection passed all 345 cases in 75.40 seconds. Production close interruption fixtures reconstruct every
physical prefix of the finalizer's own three-target pre-effect transaction, recover through Session and Mode
entries, and compare exact terminal record versions and bytes with uninterrupted completion. The final
Authority, closure compile-fail, documentation and platform manifest selection passed 141/141 in 2.35 seconds.

On 2026-09-05 (America/Toronto), the complete `cabal test all --ghc-options=-Werror` gate passed
2,492/2,492 in 143.58 seconds on native x86_64 Linux, GHC 9.12.4 and Cabal 3.16.1.0. The reverse
protocol guards cover their owned section while the sealed finalizer consumes that protocol through the
existing transaction coordinator. The focused indexed-plan guards passed 92/92 on macOS in 22.16 seconds.
The changed production lines introduce no HLint findings; the wider scanned modules carry 46 existing findings.

The sprint closes when: `AuthoritySpec` carries a plan-digest refusal case for each of `destroySettledClosure`,
`recoveredDestroySettledClosure` (plus its empty-forest `ModeClosureMismatch`), `completeProductionInvocation`,
`authorizeHarnessClose`, and `authorizeProductionDestroy`, each presenting a `verifyAllSessionsClosed` proof (or
forest or destroy proof) taken for `"other-plan"` and asserting `Left (ModeSnapshotMismatch <bound> "other-plan")`
with no store mutation; "production mode is released, so a harness run may then start" binds the Destroy root's
result, asserts `Right ()`, and asserts the mode record is absent before the harness sweep; the
interrupted-Production-close fixture's `verify` also reads `transaction.<plan>` and asserts `CoordinatorIdle` at
the descriptor's sequence, and every prefix runs through both the Mode admission route and the Session route
rather than splitting by parity; `withInterruptedProductionTransaction` drives a settled-destroy
`releaseProductionMode` (`SettledProductionClosure`, the four-target `TxnFinalizeProductionProject` with the
reverse-root intent target) at each prefix 0..4 and `reopenClosedProductionJournalKernel`
(`TxnReopenProductionProject`) at each of its prefixes, each converging to the uninterrupted bytes; a
settled-release case with an undecodable reverse-root intent asserts `ModeMalformedRecord <intent key>`; and a
`withProductionRoot` case whose pre-effect release fails asserts the failure reaches the caller; "the
Production bracket closes a true pre-effect exception" asserts the caught exception is the callback's own
(`ioeGetErrorString e == "pre-effect fixture"`, or a test-local exception type thrown and caught by type), so an
exception raised inside `closeUnbound` cannot replace it unnoticed; and `cabal test all` from `core/` passes.

On 2026-11-26, `releaseProductionMode`'s `SettledProductionClosure` branch began refusing an undecodable destroy intent
with `ModeMalformedRecord` naming the intent key (decoded non-terminal intents keep `ModeReverseRootInProgress`).
`withProductionRoot`'s pre-effect close now surfaces an authorization or release failure, reported together with
the invocation's original failure as `ModeEvidenceMismatch`, instead of discarding both. `AuthoritySpec`'s
"the Production bracket closes a true pre-effect exception" now asserts that the callback's own exception reaches
the caller. The focused `AuthoritySpec`, `LifecycleSpec`, and `HarnessSpec` selection passed all 655 tests. The full `cabal test all` from `core/` passed all 5,700 tests on linux-cpu (2,398 s),
including governed documentation validation.

`AuthoritySpec` also carries plan-digest refusal cases for `completeProductionInvocation` and `authorizeHarnessClose`,
each presenting a `verifyAllSessionsClosed` proof taken for `"other-plan"` and asserting
`ModeSnapshotMismatch <bound> "other-plan"` with the protected store image unchanged by the refused call. The
settled-destroy cases that already build a destroy proof and a recovered forest now also present an `"other-plan"`
sessions proof to `destroySettledClosure` and `recoveredDestroySettledClosure` and assert the same refusal.
The full `cabal test all` suite from `core/` passed all 5,728 tests on linux-cpu (1,832 s).

On 2026-12-01, `AuthoritySpec` gained: a settled Production destroy case that presents a closed-session proof taken
for `"other-plan"` to `authorizeProductionDestroy` and asserts `ModeSnapshotMismatch <bound> "other-plan"`, then
writes an undecodable reverse-root intent and asserts the settled `releaseProductionMode` returns
`ModeMalformedRecord <intent key>`; an empty-forest case asserting `recoveredDestroySettledClosure` refuses with
`ModeClosureMismatch "non-empty recovered destroy forest" "empty forest"`; the "production mode is released" case now
binds the Destroy root's result, asserts `Right ()`, and asserts the mode record is absent before the harness sweep;
the true pre-effect exception case asserts the callback's own exception by `ioeGetErrorString`; and a failed
pre-effect release case asserts the failure reaches the caller beside the failure that caused it
(`ModeEvidenceMismatch "Production pre-effect release after a failed invocation"`). The interrupted-Production-close
fixture's `verify` now reads `transaction.<plan>` and asserts `CoordinatorIdle` at the applied sequence, and every
prefix 0 to 3 runs through both the Mode admission route and the Session route as separate cases. `LifecycleSpec` also gained `settled Production destroy closure recovers after N materialized targets` for N = 0 to 4:
each seeds a committed destroy intent, opens the plan's project journal, authorizes the settled closure, drives the
four-target `TxnFinalizeProductionProject` finalizer through `withInterruptedProductionTransaction`, and asserts the
journal closes, every target equals the uninterrupted bytes, the coordinator is idle, and a retry changes nothing. `AuthoritySpec` also gained `Production journal reopen recovers after N materialized targets` for N = 0 and 1: a
closed Production journal is reopened through `reopenClosedProductionJournalKernel` under
`withInterruptedProductionTransaction`, which now recognises the one-target `TxnReopenProductionProject`
alongside the two finalize kinds; ordinary admission recovers the interrupted reopen to `OpenProject`, every target
equals the uninterrupted bytes, the coordinator is idle, and a retry changes nothing. The full
`cabal test all` from `core/` passed all 5819 tests in 2307.14 s on native Ubuntu 24.04 x86_64 (GHC 9.12.4, Cabal
3.16.1.0), including governed documentation validation.

#### Remaining Work

None.

### Sprint 18.19: Deterministic interruption fixtures [Active]

**Status**: Active
**Implementation**: `core/hostbootstrap-core/test/RecoveryInterruptionSpec.hs`,
`core/hostbootstrap-core/test/HarnessSpec.hs`,
`core/hostbootstrap-core/test/Spec.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/engineering/testing.md`

#### Objective

Expose deterministic process-death boundaries for every recovery transition the host-static gate exercises.

#### Deliverables

- A subprocess fixture publishes a durable ready sentinel and can be killed after owned-resource settlement,
  migration freeze, migration commit, destroy settlement, or persisted `Closing`.
- A rooted reverse-release fixture kills the producer after its checkpoint and before each subsequent resource
  or journal write, then verifies restarted recovery consumes the checkpoint without a duplicate effect.
- The successor opens the same protected store and verifies exact-once convergence, old-permit refusal,
  child-first release, terminal lease/mode state, and no duplicate effect after real process termination.
- Fixtures use managed temporary artifacts and captured output, create no `.log` or authority bypass, and fail
  loudly on protocol errors, missing sentinels, or unexpected exits.
- The top-level Tasty group is named `recovery-interruption`, giving the later linux-cpu gate one stable,
  targeted test selector.

#### Validation

`cabal test all --ghc-options=-Werror` from `core/` runs the complete deterministic fixture matrix and all
negative protocol cases. The later [test-harness phase](phase-19-test-harness-and-run-ownership.md) reruns it
on linux-cpu from `core/` with
`cabal test hostbootstrap-core:test:hostbootstrap-core-test --ghc-options=-Werror --test-options='--pattern recovery-interruption'`;
that acceptance is not part of this phase's closure gate.

On 2026-08-22, the named `recovery-interruption` group passed all five subprocess cases. Each producer
publishes readiness and is hard-killed; each successor is a separately exec'd test process opening the same
store. The `owned-resource-settled` producer writes a single-frame (`host`) owned resource and is killed before
any settlement, so its expected events are `["host"]`. The `migration-frozen` and `migration-committed`
producers (`abandonBoundRunWithMigration` in `HarnessSpec`) persist a plan snapshot, bind an ordinary lease,
and write only the `IncompleteMigration` or `CompletedMigration` revision kind; no frozen or migrated lease,
prospective snapshot, or barrier exists, and the successor accepts either "converged" or "refused-exactly"
(the completed side passes through the "plan snapshot is persisted" refusal). The `closing-persisted` case
covers fresh-permit refusal, and the destroy case runs a public root/VM/container Destroy followed by a fresh
Up and Destroy; it pins closed Production-lease reuse: only a fresh Up broker may reopen the fixed Production
lease, clear the prior invocation acknowledgment, and consume an older retained terminal intent; Down,
Destroy, and stale generations cannot rearm it. On 2026-08-22 (linux-cpu, GHC 9.12.4),
`cabal test all --ghc-options=-Werror --test-options='--hide-successes' --test-show-details=direct`
from `core/` passed all 2364 tests in 146.93 seconds.

The sprint closes when the `recovery-interruption` group carries: an `owned-resource-settled` producer over a
two-frame (host→vm) owned forest that is killed after the vm release has been recorded and before the host
release, with the successor asserting events `["vm", "host"]` across both processes (the vm resource is
released exactly once) and a closed lease; a `migration-frozen` producer that runs the real
`withPlanMigration` on a Production root and is killed after the frozen lease is written, with the successor
asserting the run resumes or cancels through the Production migration recovery of Sprint 18.21 and ends with
the exact old-bound or new-bound lease; a `migration-committed` producer that runs the real
`commitMigrationActivation` and is killed after it returns, with the successor asserting convergence through
`withCompletedMigrationRecovery` and `activateMigratedPlanConfigless`; and one exact expected successor result
per boundary instead of accepting either result. The `destroy-settled` probe publishes readiness from inside
`project destroy` at the settled boundary (before the closure finalizer), and the parent, after the kill and
before the next `up`, opens the protected store and asserts the invocation lease's terminal state and the
persisted mode; every boundary whose executor must not fire passes `Just []`, with a missing events file read as
the empty list; the `closing-persisted` producer is killed before its Closing entry returns, and its successor
matches `Left (SessionProjectClosing "interruption-plan")` and dies on any other `Left`; and producers publish
readiness by writing a temporary file and renaming it into place, while `awaitFile` polls until the content is
non-empty or the producer has exited (reporting its exit code), with a longer budget for the destroy probe.
`cabal test all` from `core/` passes.

On 2026-11-26, `boundaryCase` takes one expected successor result per boundary (`converged` for
`owned-resource-settled` and `closing-persisted`, `refused-exactly` for the two migration boundaries) instead of
accepting either, and the migration and closing boundaries pass `Just []` with a missing events file read as empty,
so a successor that runs the executor fails. `awaitFile` takes the probe handle and polls until the sentinel is
non-empty, failing with the probe's exit code if it exits first, and the destroy probe gets a longer budget; the
probes already publish readiness by writing a temporary file and renaming it into place (`recovery-interruption`
passed 8 of 8). The full `cabal test all` suite from `core/` passed all 5,724 tests on linux-cpu
(1,816 s). The full `cabal test all` suite
from `core/` passed all 5,724 tests on linux-cpu (1,781 s).

On 2026-12-01, the `recovery-interruption` group gained `owned-forest-partial`: the producer abandons a bound run
that owns resources in two frames (`host` over `vm`), runs the sweep with an executor that records the `vm` release
and then publishes readiness from the `host` release and is hard-killed; the separately exec'd successor sweeps the
same store, finds the `vm` release already recorded, releases `host` once, and the group pins the cross-process
events `["vm","host"]` with the exact result `converged`. The group's manifest family is now 8 cases. The full
`cabal test all` from `core/` passed all 5820 tests in 2355.68 s on native Ubuntu 24.04 x86_64 (GHC 9.12.4, Cabal
3.16.1.0), including governed documentation validation.

#### Remaining Work

- Add rooted release checkpoint kill points and assert exact recovery and resource state at each write boundary.
- Rebuild the `migration-frozen` and `migration-committed` probes on the real `withPlanMigration` and
  `commitMigrationActivation` brackets over a Production root (replacing `abandonBoundRunWithMigration`'s
  synthetic revision records), with successors that assert convergence through the Production migration
  recovery of Sprint 18.21.
- Move the `destroy-settled` readiness sentinel inside `project destroy` at the settled boundary
  (`runDestroyInterruptionProbe` in `RecursiveLifecycleSpec` writes it after destroy returns, so the kill
  interrupts nothing), and assert the lease's terminal state and the mode from the protected store before the
  next `up`.
- Kill the `closing-persisted` producer inside its Closing entry (the successor already matches
  `SessionProjectClosing "interruption-plan"` and dies on any other `Left`; the full `cabal test all` suite from `core/` passed all 5,724 tests on linux-cpu in
  1,854 s).

### Sprint 18.20: Production up carries a compatible revision through the migration barrier [Planned]

**Status**: Planned
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Make the migration brackets of Sprints 18.3 and 18.8–18.13 reachable from the CLI: a Production `up` whose
freshly built plan differs from the active bound revision carries the revision forward through the freeze,
commit, and activation barrier instead of refusing or rebinding.

#### Deliverables

- The Production `up` route in `Command.hs`, after building the new `ProjectPlan` under the composite
  Production root, compares its canonical digest with the active bound snapshot's plan digest; an equal digest
  proceeds unchanged into `runExactProjectUp`.
- A different digest runs, in order and under the same root, `withProjectUpMigrationProfile`,
  `withProspectiveMigrationPlan`, `withPlanMigration`, `commitMigrationActivation`, and the configful
  `activateMigratedPlan`, and only then enters `runExactProjectUp` with the new-bound lease and the new
  revision's `CurrentBrokerSessionAdmission`.
- Any refusal before commit leaves the old revision active and is reported as a typed migration refusal; a
  refusal after commit leaves the completed-migration state for Sprint 18.21's recovery.
- Down and destroy never start a migration.

#### Validation

`LifecycleSpec` carries a case that runs Production `up` with one fixture config, edits the config to a
compatible variant that renders a different plan, runs `up` again through the public command entry, and asserts
the recorded revision kind is `CompletedMigration` with the stable key, the lease is bound to the new plan
digest, and the barrier's set digest equals the old exact-set digest; a same-plan `up` case asserts no
prospective record is written. `cabal test all` from `core/` passes.

#### Remaining Work

- Wire the migration chain named in Deliverables into the Production `up` route; outside `Mode.hs` the brackets
  are referenced only by tests and source guards, and no command freezes a Production revision.
- Add the two `LifecycleSpec` cases named in Validation.

### Sprint 18.21: Production recovery of an interrupted migration [Planned]

**Status**: Planned
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/test/AuthoritySpec.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Give a killed Production migration a recovery path: the next Production invocation classifies the recorded
revision kind, re-mints the frozen capability from durable state, and reaches Sprint 18.11's resume or cancel,
or the completed-migration activation.

#### Deliverables

- The Production recovered route dispatches on the recorded revision kind of the bound run before any other
  recovery: `NormalRevision` keeps the existing recovered route; `IncompleteMigration` and
  `CompletedMigration` take the branches below.
- `withDurableFrozenMigration` (`Mode.hs`) mints a `FrozenMigrationRunLease` from durable state alone, for an
  invocation that never ran `withPlanMigration`. It takes the `ProtectedSession`, the
  `InstalledProjectIdentity projectId`, and the run's `RunIdentity (Production projectId)`; under one ordinary
  project admission it reads the run's `LeaseFrozen` lease record and requires the recorded revision kind to be
  `IncompleteMigration` naming the lease's stable key, then reifies the lease's recorded epoch through
  `withRecordedEpoch` (which accepts only the currently allocated generation, so the route opens the frozen
  migration before it allocates a fresh epoch) and passes the capability and that `BrokerEpoch` to a
  continuation with fresh rank-2 old/new spec and plan digest indices and `brokerGeneration`. Any other lease state refuses with `ModeLeaseNotBindable <run> <state name>`,
  and any other revision kind refuses with the constructors `withRecoveredMigrationPlanSnapshot` uses.
- `IncompleteMigration` opens the frozen capability through `withDurableFrozenMigration`; under `up` it resumes
  through `withRecoveredMigrationPlanSnapshot` (config and drafts must render the persisted candidate) and then
  `commitMigrationActivation`; under `down`/`destroy` it cancels through
  `cancelIncompletePlanMigrationForTeardown` and continues teardown on the restored old-bound lease.
- `CompletedMigration` under `up` rebuilds through `withCompletedMigrationPlan` and activates with
  `activateMigratedPlan`; under `down`/`destroy` it activates configlessly through
  `withCompletedMigrationRecovery` and `activateMigratedPlanConfigless` before teardown.
- A refusal in any branch retains the frozen or migrated lease, mode, snapshot, and records.

#### Validation

`LifecycleSpec` carries one case per branch (incomplete + `up`, incomplete + `down`, completed + `up`,
completed + `destroy`), each starting from the durable state the real brackets leave after an injected failure
at that point and asserting the terminal lease, revision kind, and mode; and one case per branch with the
config edited or deleted between failure and recovery, asserting the configful branches refuse and the
configless branches converge. The `recovery-interruption` migration boundaries of Sprint 18.19 run against
these branches. `AuthoritySpec`'s `migrationCases` carries opener cases that run the real `withPlanMigration`,
discard the returned capability, and open a fresh protected entry on the same store: `withDurableFrozenMigration`
followed by `withRecoveredMigrationPlanSnapshot` and `commitMigrationActivation` reaches `CompletedMigration`;
followed by `cancelIncompletePlanMigrationForTeardown ProjectDown` it restores the old-bound lease and records
`NormalRevision`; a run whose lease is `LeaseBound` refuses with `ModeLeaseNotBindable <run> "bound"`; and a
`LeaseFrozen` run whose revision kind is `NormalRevision` refuses with
`ModeWrongRecoveryScope "incomplete-migration" "normal revision"`, each refusal leaving the lease and
revision-kind records unchanged. `cabal test all` from `core/` passes.

On 2026-11-26, `withDurableFrozenMigration` was added to `Lifecycle.Mode` and its export list (with `RunIdentity` as an
abstract type and `boundRunLeaseIdentity`, so a caller can name the run). It takes the `ProtectedStore` in addition
to the session, project, and run named in Deliverables, because the frozen capability retains a lease location whose
store a session cannot supply. It reads the run's `LeaseFrozen` lease and requires an `IncompleteMigration`
naming its key, reifies the recorded epoch through `withRecordedEpoch`, and refuses any other lease state with
`ModeLeaseNotBindable` and any other revision kind with `ModeWrongRecoveryScope`. `AuthoritySpec` runs the real
`withPlanMigration`, discards the capability, reopens it from durable state alone, and asserts the same key, set
digest, run, and epoch with the store image unchanged; a `LeaseBound` run refuses with
`ModeLeaseNotBindable "production" "bound"` and an unchanged store. Reopened durably, a frozen migration cancels under `ProjectDown` and restores the old-bound
lease recording `NormalRevision`, and a frozen lease whose revision record is absent (a normal revision) refuses
with `ModeWrongRecoveryScope "incomplete-migration" "normal revision"` and an unchanged store.
The full `cabal test all` suite from `core/` passed all 5,728 tests on linux-cpu (1,863 s).
The full `cabal test all` suite from `core/` passed all 5,726 tests on linux-cpu (1,847 s).

#### Remaining Work

- Add the opener's follow-on `withRecoveredMigrationPlanSnapshot` and `commitMigrationActivation` case, which needs
  the route's own codec and drafts rebuilt under the opener's fresh indices.
- Add the revision-kind dispatch and the four branches named in Deliverables to the Production recovered
  route; no Production recovery path dispatches on `IncompleteMigration` or `CompletedMigration`, and the only
  revision-kind dispatcher is the Harness `resolveBoundRun`, whose migration branches Sprint 18.22 turns into
  refusals (its `resumeCompletedMigration` sequence — `withCompletedMigrationRecovery`,
  `withMigratedRecoveredProjectFrames`, `activateMigratedPlanConfigless` — is the configless order this route
  uses).
- Add the `LifecycleSpec` cases named in Validation.

### Sprint 18.22: Harness recovery admits only harness lease states [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`,
`core/hostbootstrap-core/test/HarnessSpec.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/harness_workflow.md`,
`documents/architecture/lifecycle_state_model.md`

#### Objective

Migration is Production-only: `withProjectUpMigrationProfile` consumes the Production root, and the harness sweep
excludes the Production lease. The harness sweep and reopener therefore accept only the lease states a harness
run can reach, and the public Mode surface carries no producer that forges a migration or classification
observation for a harness run.

#### Deliverables

- `abandonedHarnessLeases` filters the reserved Production key before decoding, and a harness lease key holding
  `LeaseFrozen` or `LeaseMigrated` refuses the sweep with `ModeMalformedRecord` naming the key; a live
  Production migration never affects the harness sweep.
- `withAbandonedHarnessRun` compares the bound lease with the verified snapshot's digests under every recorded
  revision kind; no activation-barrier exception exists on the harness path.
- `resolveBoundRun` refuses a harness run whose recorded revision kind is `IncompleteMigration` or
  `CompletedMigration` with `ModeWrongRecoveryScope`, retaining the lease, mode, snapshot, and records;
  Production migration recovery is Sprint 18.21's.
- `HostBootstrap.Lifecycle.Mode` exports neither `recordOpenRevisionMigration` nor `classifyAbandonedBoundRun`,
  and `retainBoundLeaseGeneration` carries one Haddock that matches its comparison.

#### Validation

`AuthoritySpec` carries: a harness lease key holding well-formed `LeaseFrozen` bytes, asserting
`recoverAbandonedHarnessRuns` refuses with `ModeMalformedRecord` naming the key; a frozen Production lease beside
an empty harness key space, asserting the sweep returns `ClosedAbandonedHarnessRuns 0`; and a bound harness run
whose snapshot digests differ from its lease while its revision record (written by a raw protected-record write)
reads `CompletedMigration`, asserting `ModeSnapshotMismatch`. `HarnessSpec` replaces `abandonBoundRunWithMigration`
and its cases with one that writes `IncompleteMigration` and `CompletedMigration` kinds through raw protected
writes and asserts the successor run refuses with `ModeWrongRecoveryScope` and the lease, mode, and snapshot are
unchanged. `cabal test all` from `core/` passes.

On 2026-11-26, the harness sweep began refusing a harness lease holding `LeaseFrozen` or `LeaseMigrated` with
`ModeMalformedRecord` naming the key; `withAbandonedHarnessRun` no longer exempts a crossed activation barrier
from the snapshot-digest comparison; and `resolveBoundRun` refuses a harness run whose recorded revision kind is
`IncompleteMigration` or `CompletedMigration` with `ModeWrongRecoveryScope`, retaining the lease, mode, and
snapshot. `resumeCompletedMigration` is deleted. `HarnessSpec` replaces the three migration cases with one group
asserting that refusal for an incomplete migration, an incomplete migration with a recorded effect, and a
completed migration (54 of 54). The `migration-frozen` and `migration-committed`
interruption successors in `HarnessSpec` now assert the same wrong-scope refusal after a real process death, until
Sprint 18.19 rebuilds those probes over the Production migration brackets (62 of 62 with `recovery-interruption`). The full `cabal test all` from `core/`
passed 5,699 of 5,700 on linux-cpu (1,876 s); the one failure was the governed-documentation validator rejecting a bare
sprint number in a new `HarnessSpec` comment, which was reworded and then passed with `HarnessSpec` (76 of 76). The
whole gate was not re-run after that comment edit.

The unused `classifyAbandonedBoundRun` (which skipped the `leaseStillBoundTo` recheck) is deleted with its export and
pin, and `retainBoundLeaseGeneration` carries one Haddock stating that it compares against the digests the sweep
classified from the lease record; the completed-migration rationale is gone. The focused `AuthoritySpec`,
`HarnessSpec`, `ProjectPlanSpec`, and `DocValidatorSpec` selection passed 467 of 467. The full `cabal test all` suite from
`core/` passed all 5,719 tests on linux-cpu (1,770 s).

`AuthoritySpec` also rewrites a harness lease to well-formed `LeaseFrozen` bytes and asserts the sweep refuses with
`ModeMalformedRecord` naming the lease key and leaves the store image unchanged, and rewrites a Production lease to
frozen bytes beside an empty harness key space and asserts the sweep returns `ClosedAbandonedHarnessRuns 0`, and a
bound harness run whose lease plan digest is rewritten while its revision record reads `CompletedMigration` is
refused with `ModeSnapshotMismatch` by `withAbandonedHarnessRun`.
The full `cabal test all` suite from `core/` passed all 5,731 tests on linux-cpu (1,832 s).

On 2026-12-01, `HostBootstrap.Lifecycle.Mode` stopped exporting `recordOpenRevisionMigration`; the internal keyed
recorder the Mode brackets use stays private. `HarnessSpec` and the completed-migration `AuthoritySpec` case now
write the run's revision record through one raw protected-write helper in `ResourceRecordSpec`
(`writeRawOpenRevision`), and the sealed-export inventory no longer lists the removed name. The full
`cabal test all` from `core/` passed all 5820 tests in 2294.71 s on native Ubuntu 24.04 x86_64 (GHC 9.12.4, Cabal
3.16.1.0), including governed documentation validation.

#### Remaining Work

None.

### Sprint 18.23: Invocation dispositions are write-once [Planned]

**Status**: Planned
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Make every terminal invocation disposition a write-once durable fact whose only producer holds the evidence it
names.

#### Deliverables

- `writeInvocationDispositionForKey` admits `Open` → `Acknowledged`/`Closing`; rewriting an identical value is
  an idempotent success, and any other existing terminal disposition refuses with `ModeEvidenceMismatch` instead
  of being overwritten.
- A harness Closing epoch is the epoch the project journal moved to through `Session.beginClosingProject`, carried
  as typed evidence into `authorizeHarnessClose`; no caller passes a raw `Word64`.
- `authorizeHarnessClose` is the sole producer of a persisted Closing disposition: `recordHarnessClosingEpoch` is
  not exported.

#### Validation

`AuthoritySpec` carries: `Acknowledged k1` then `Acknowledged k2`, `Closing 5` then `Closing 7`, and `Closing`
then `Acknowledged`, each refusing with `ModeEvidenceMismatch` with the record bytes and version unchanged; an
identical rewrite returning `Right` with the version unchanged; a second `authorizeHarnessClose` presenting a
different Closing epoch for a run whose epoch is persisted, refusing; and two harness closes whose persisted
epochs equal the epochs `beginClosingProject` returned for their journals. The persisted-Closing cases ("a
persisted closing epoch is reopened as the closing branch", "a persisted closing epoch is resumed, and only at
its own epoch") reach that state through `authorizeHarnessClose`. `cabal test all` from `core/` passes.

On 2026-11-26, `writeInvocationDispositionForKey` became a write-once transition: only an absent or `Open` record
advances, rewriting the identical value is an idempotent success, and any other existing terminal disposition
refuses with `ModeEvidenceMismatch`, leaving the store unchanged. `AuthoritySpec` gained a case closing a
Production invocation, refusing a different terminal acknowledgment with the store image unchanged, and accepting
an identical rewrite. The full `cabal test all` suite from `core/` passed all 5,701 tests on linux-cpu (1,851 s).

`AuthoritySpec` also persists a harness Closing epoch of 5, refuses a different epoch of 7 with
`ModeEvidenceMismatch` leaving the store image unchanged, and accepts an identical rewrite of 5 as a no-op. The full `cabal test all` suite from `core/` passed all 5,724 tests on
linux-cpu (1,791 s).

#### Remaining Work

- Derive the Closing epoch from `beginClosingProject`'s Closing state and pass it to `authorizeHarnessClose`
  from `Command.hs` and `Harness/Ownership.hs`, which pass the literal `1`; align the
  `HarnessCloseAuthorization` and `authorizeHarnessClose` Haddocks with that evidence.
- Remove `recordHarnessClosingEpoch` from `Mode.hs`'s export list and rewrite the two `AuthoritySpec` cases that
  call it.
- Add the remaining cases named in Validation: `Acknowledged k1` then `Acknowledged k2` beyond the Production
  close case already present, `Closing` then `Acknowledged`, a second `authorizeHarnessClose` with a different
  Closing epoch, and two harness closes whose persisted epochs equal the epochs `beginClosingProject` returned.
### Sprint 18.24: Recorded-session recovery evidence is entry-bound [Planned]

**Status**: Planned
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/test/SessionSpec.hs`,
`core/hostbootstrap-core/test/CompileFailSpec.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/lifecycle_state_model.md`,
`documents/architecture/unrepresentable_state.md`,
`DEVELOPMENT_PLAN/development_plan_standards.md`

#### Objective

Bind the fence set, session manifest, and interpretation that admit the current broker to the protected entry and
plan that produced them, and prove every admission refusal and every interpreter outcome by its durable effect.

#### Deliverables

- `VerifiedSessionManifest`, `OldPermitsFenced`, and `InterpretedRecovery` are indexed by the `ProtectedSession`
  `session` parameter and declare nominal roles for their scope and plan indices, so they cannot leave
  the entry that produced them or be retagged with `coerce`. `OldPermitsFenced` already has nominal scope
  and plan roles from Sprint 10.4; its protected-entry index remains part of this sprint.
- `CurrentBrokerSessionAdmission scope planId brokerGeneration` declares all three roles nominal, with
  independent newtype-alias compile-fail probes for scope, plan, and broker generation. These roles
  prevent re-indexing a held admission; they do not replace the producer's runtime evidence checks.
- Recorded-session rebinding refuses when the re-read session record's membership differs from the manifest's
  set instead of overwriting it.
- `OldPermitsFenced` carries `(SessionId, operationKey)` pairs, and `interpretRecordedSessions` checks each
  manifest operation that holds authority is a member of that set.
- `oldPermitsFencedFrom` names the last Observed epoch, persisted with the `FenceIntentRecorded` record, so a
  resumed interrupted rotation reports the epoch a delayed permit carries.

#### Validation

`SessionSpec` carries: `admitCurrentBroker` refusals for an interpretation of another plan
(`SessionRecoveryPlanMismatch`), an interpretation of an earlier one-session manifest presented with a later
two-session manifest (`SessionRecoveryIncomplete 2 1`), and a session opened between interpretation and admission
(`SessionRecoveryUnresolved`); `verifySessionManifest` refusals for two record names mapping to one session id
(`SessionManifestDuplicateSession`) and a member record deleted before the interpreter reads it
(`SessionManifestMissingRecord`); a membership-changed case registering an operation into a session after the
manifest is verified, asserting the rebind refuses and the record is unchanged; an interrupted-rotation case
resuming a `FenceIntentRecorded` rotation from E and asserting `oldPermitsFencedFrom` is E; an
`OperationAlreadyTerminal` case over an `ObservedForeign` operation with unchanged bytes and version; and
`withInterruptedProductionTransaction` over the `TxnRebindSession` step at each prefix, converging to the
uninterrupted bytes. The admission happy path asserts `admissionBrokerGeneration admission == brokerEpochWord
epoch` and that the closed session record's marker equals that generation; "committed work is left alone rather
than rewritten" compares op-1's bytes and version before and after interpretation (and does the same for a
`TerminalDisposition` phase); "settled as abandoned under the new fence" reads op-1 back and asserts its fields
are `RecoveryAbandoned`, the session, the new fence epoch, and the attempt; and every setup entry runs through
`expect =<< inEntry` so a refused setup fails the case. `CompileFailSpec` carries a fixture that returns a
`VerifiedSessionManifest` out of its entry and one that `coerce`s an `OldPermitsFenced` to another plan, both
failing to type-check. `cabal test all` from `core/` passes.

On 2026-11-26, `rebindAndClose` began refusing with `SessionRecoveryUnresolved` when a session record with exact
membership no longer lists the manifest's operations, instead of overwriting it. `SessionSpec` gained a case that
registers a second operation after the manifest is verified and asserts the interpreter refuses (the focused
session, recovery, and lifecycle selection passed 550 of 550 beforehand, and the new case passes). The full `cabal test all`
suite from `core/` passed all 5,702 tests on linux-cpu (1,846 s).

Also on 2026-11-26, `VerifiedSessionManifest` and `InterpretedRecovery` gained nominal scope and plan roles and
`CurrentBrokerSessionAdmission` gained nominal scope, plan, and broker-generation roles. `CompileFailSpec`
registers one newtype-alias `coerce` probe per axis for the admission and one plan probe each for the manifest
and the interpretation; the 174 `Coerce` cases pass. The full `cabal test all` suite from `core/` passed all
5,707 tests on linux-cpu (1,843 s).

A fence rotation now records the Observed epoch it supersedes in its `FenceIntentRecorded` and `FenceOutcomeUnknown`
records, and `fenceOldPermits` reports that epoch as `oldPermitsFencedFrom` when it resumes an interrupted rotation.
`SessionSpec` resumes a rotation proposed to epoch 3 from epoch 2 and asserts `(from, to)` is `(2, 4)`; the whole
`SessionSpec` suite passes (317 of 317). The full `cabal test all` suite from `core/`
passed all 5,708 tests on linux-cpu (1,796 s).

`OldPermitsFenced` now carries `(sessionId, operationKey)` pairs (`oldPermitsFencedMembers`; the key-only accessor is
derived from them), and `interpretRecordedSessions` refuses an operation that holds authority but is not in the
set fenced for its own session with `SessionRecoveryUnresolved`. `SessionSpec` registers an operation after the
fence is taken and asserts that refusal (the focused `AuthoritySpec` and `SessionSpec` selection passed 708 of 708). The full `cabal test all` suite from
`core/` passed all 5,709 tests on linux-cpu (1,793 s).

#### Remaining Work

- Index `VerifiedSessionManifest`, `OldPermitsFenced`, and `InterpretedRecovery` by the `ProtectedSession`
  parameter (`Session.hs`); their nominal scope and plan roles are already in place, and a compile-fail
  fixture returning a manifest out of its entry and one `coerce`-ing an `OldPermitsFenced` to another plan are
  still owed.
- Add the `SessionSpec` and `CompileFailSpec` cases named in Validation, retain the checked setup in
  "a settled operation holds no authority", and make the plan-mismatch setup fail on refusal.

### Sprint 18.25: Every sole-producer lifecycle witness has a forge fixture [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/test/CompileFailSpec.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`
**Substrates**: none
**Docs to update**: `documents/architecture/unrepresentable_state.md`

#### Objective

The lifecycle modules state a private constructor or a named sole producer for ten witnesses, and the export
lists hide those constructors, but no compile-fail fixture constructs any of them. An export-list edit such as
`ProjectClosureEvidence (..)` would let a consumer forge closure evidence, a sweep proof, or broker admission
with the compile-fail suite still green. The ten witnesses span the session, closure, abandoned-run sweep,
migration, and recovered-forest contracts, the last of which this phase introduces, so the fixtures land here.
This sprint gives each witness a fixture that fails for exactly that reason.

#### Deliverables

- One fixture per witness constructs it directly and is registered with "Illegal term-level use of the type
  constructor '<Type>'" for that type. From `HostBootstrap.Lifecycle.Session`: `CurrentBrokerSessionAdmission`
  (sole producer `admitCurrentBroker`) and `VerifiedAllSessionsClosed`.
- From `HostBootstrap.Lifecycle.Mode`: `ClosedAbandonedHarnessRuns`, `VerifiedIncompleteRunLease`,
  `HarnessCloseRoot` (producers `currentHarnessCloseRoot` and `withAbandonedHarnessRun`),
  `HarnessCloseAuthorization`, `PlanMigrationBarrier`, `ProjectClosureEvidence`, `InvocationCloseKey`, and
  `RecoveredForestSettled` (defined in the hidden `HostBootstrap.Lifecycle.Recovery`, reached through Mode's
  re-export).
- Each fixture takes every other sealed value its constructor needs as a function parameter, so the forged
  constructor is the file's only diagnostic.

#### Validation

The host static gate (`cabal test all` from `core/`). Closure criteria: the ten fixtures are registered in
`CompileFailSpec`, each passes with its phrase copied from actual stderr, and exporting any one of the ten
constructors with `(..)` from its exposed module turns exactly that fixture red (checked once by hand for one
type when the sprint closes, then reverted).

On 2026-11-26, the ten forge fixtures (`ForgeCurrentBrokerSessionAdmission`, `ForgeVerifiedAllSessionsClosed`,
`ForgeClosedAbandonedHarnessRuns`, `ForgeVerifiedIncompleteRunLease`, `ForgeHarnessCloseRoot`,
`ForgeHarnessCloseAuthorization`, `ForgePlanMigrationBarrier`, `ForgeProjectClosureEvidence`,
`ForgeInvocationCloseKey`, `ForgeRecoveredForestSettled`) were added and registered in `CompileFailSpec` with the
"Illegal term-level use of the type constructor" phrase; each imports its type with `(..)` so an export edit changes
its diagnostic. As the by-hand check, exporting `InvocationCloseKey (..)` from `Lifecycle.Mode` turned exactly
`ForgeInvocationCloseKey` red (the other nine stayed green); the export was then reverted and all 153 `Forge`
cases passed. The full `cabal test all` suite from `core/` passed all 5,719 tests on linux-cpu (1,775 s), including
governed documentation validation of the Phase 18 row counts.

#### Remaining Work

None.

### Sprint 18.26: Attribute legacy rooted settlements [Planned]

**Status**: Planned
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/durable_state.md`,
`documents/architecture/lifecycle_state_model.md`

#### Objective

Recover an existing unscoped rooted settlement only when retained authority proves its exact attempt.

#### Deliverables

- Preserve the original row and admit a later attempt only from sufficient durable attribution.
- Refuse ambiguous, malformed, or foreign legacy evidence without writing or repeating an unknown effect.

#### Validation

Exercise matching legacy replay, a proven completed failure followed by a distinct retry, and ambiguous
or unknown-effect refusals with unchanged protected images; run the host static gate.

#### Remaining Work

Construct the attribution from retained session and journal evidence, add the named store-backed and
process-boundary cases, and run the declared gate.

### Sprint 18.27: Attribute legacy recovered session generations [Planned]

**Status**: Planned
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/durable_state.md`

#### Objective

Recover a legacy closed session marked `recovered` only when retained durable evidence proves its original
broker generation and exact session identity.

#### Deliverables

- Attribute and migrate a legacy marker only from an exact, independently verified durable predecessor.
- Refuse absent, ambiguous, malformed, or conflicting attribution without modifying the store or repeating an effect.

#### Validation

Exercise proven attribution and refusal of ambiguous or missing generation evidence with store-image checks;
run the host static gate.

#### Remaining Work

Construct the attribution and migration, add the named cases, and run the declared gate.

### Sprint 18.28: Attribute legacy reverse-source commitments [Planned]

**Status**: Planned
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/durable_state.md`

#### Objective

Recover an existing reverse intent without a source-session commitment only where independent retained
evidence proves its exact source session and operation records.

#### Deliverables

- Publish a commitment only from an exact, independently verified source set and retained intent.
- Refuse ambiguous, missing, changed, or conflicting evidence without writes or repeated effects.

#### Validation

Cover attributable and unattributable intents, exact replay, and store-image refusals; run the host static gate.

#### Remaining Work

Implement the attribution, add the named cases, and run the declared gate.

### Sprint 18.29: Attribute legacy root outcome details [Planned]

**Status**: Planned
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`
**Substrates**: linux-cpu
**Docs to update**: `documents/architecture/durable_state.md`

#### Objective

Attribute a legacy root reverse outcome only when independent retained evidence proves its exact kind and
detail; the old terminal phase alone does not distinguish failure from refusal or retain foreign detail.

#### Deliverables

- Recover an exact outcome only from independently verified evidence under the existing recovery authority.
- Refuse ambiguous or missing evidence without changing the store or repeating an effect.

#### Validation

Cover attributable and unattributable outcomes, exact replay, and unchanged-store refusals; run the host
static gate.

#### Remaining Work

Implement attribution, add the named cases, and run the declared gate.

## Remaining Work

- Sprint 18.26: attribute legacy unscoped rooted settlements before admitting a distinct retry.
- Sprint 18.27: attribute legacy recovered-session generations without guessing.
- Sprint 18.28: attribute legacy reverse-source commitments without guessing.
- Sprint 18.29: attribute legacy root outcome details without guessing.
- Sprint 18.14c: the step algebra admits sibling descents.
- Sprint 18.15: receiver consumes the recovered-frame adapter wire; exact-wire and verified round-trip cases.
- Sprint 18.16: production executor replaces `refusingRecoveredResourceExecutor`, the executor seam leaves the
  public API, recovery failures are reported as they occur, and rooted release checkpoints are reconciled.
- Sprint 18.19: rooted release checkpoints, the real migration brackets, in-flight kill points, and race-free
  sentinels for the remaining boundaries.
- Sprint 18.20: Production `up` carries a differing plan through the migration barrier.
- Sprint 18.21: `withDurableFrozenMigration` re-mints the frozen capability from durable state, and Production
  recovery dispatches interrupted migrations by recorded revision kind.
- Sprint 18.23: invocation dispositions are write-once, with journal-derived Closing epochs.
- Sprint 18.24: entry-bound session recovery evidence and exact admission/interpreter cases.
- Sprint 18.25: a forge fixture for each of the ten sole-producer lifecycle witnesses.

## Documentation Requirements

**Architecture docs to create/update:**
- `documents/architecture/lifecycle_state_model.md` — recovery classification and the migration barrier.
- `documents/architecture/harness_workflow.md` — the sweep's place before a new run.

**Engineering docs to create/update:**
- `documents/engineering/testing.md` — the interruption and kill-point matrix.

**Cross-references to add:**
- `development_plan_standards.md` § EE names this phase as the owner of recovery.
