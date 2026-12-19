# Phase 18 — Recovery and migration

**Status**: Done
**Depends on**: Phase 17 (the recursive lifecycle command)
**Substrates**: linux-cpu
**Gate**: `cabal test all` from `core/`
and `cabal test --offline recovery-ownership-controls --test-show-details=direct` from `quality/recovery-ownership/` to
qualify the foreign-bytes recovery assertion on the isolated prefix.
**Gate kind**: deferred
**Evidence covers**: `quality/scopes/18.yaml`
**Gate evidence**: 2026-12-19 ; matt-caledon-desktop, native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic, GHC 9.12.4 and Cabal 3.16.1.0, private native source snapshot with the working tree's scope digest ; `cabal test all --test-show-details=direct --test-option=--hide-successes --test-option=--hide-progress --test-option=--color=never` from `core/` at open-file soft limit 524,288 (6,331 of 6,331 core cases in 4,669.75 s, both quality controls passed, opt-in provider confirmation absent), and `cabal test --offline recovery-ownership-controls --test-show-details=direct` from `quality/recovery-ownership/` (1/1 in 22.31 s) ; pass ; covers 31219b526420ae75398cb4ac81c01d90188b654019af67c79ad9a9969c127a31

> **Purpose**: Let the next invocation resolve whatever a killed predecessor left, without ever adopting state
> it cannot attribute.

## Phase Objective

Every durable record the lower phases write exists so that this phase can act on it. An interrupted invocation
leaves a mode, a lease, ownership records, sessions, fences, and possibly real resources. Recovery classifies
each of those totally, resolves the branches it can prove safe, and stays fail-closed on the rest — naming
exactly what an operator must resolve rather than deleting on a guess.
The snapshot declares recovery membership for durable resources independently of the reverse walk.
Reverse callbacks may still run for work that has no separate owned resource.

## Sprints

### Sprint 18.1: The abandoned-run sweep [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`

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
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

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
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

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
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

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
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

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
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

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
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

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
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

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
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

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
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Derive recovered release from the exact rehydrated handle and receipt.

#### Deliverables

- Each rehydrated handle retains the set's plan digest. The release transition derives its key
  and bytes from that digest.
- Remove the unused withVerifiedResourceRecordSetKernel, rehydratedHandleResourceKernel,
  and rehydratedTombstoneResourceKernel exports. Document the rehydrated receipt minting path.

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
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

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
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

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
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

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
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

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
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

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
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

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
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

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
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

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
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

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

### Sprint 18.14c: Represent named sibling descents in the step algebra [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/test/StepSpec.hs`, `core/hostbootstrap-core/test/SealedExportInventory.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Let one frame own several child frames in a plan, so the recovery topology Sprint 18.14b proved is expressible
going forward.

#### Deliverables

- The step algebra resolves each named descent against its declared child and admits exactly one incoming
  edge for every non-root frame. A `descendsVia` declaration still resolves to the next declared frame.
- The admitted graph exposes every ordered child. Operator admission adopts this representation after the
  projection, catalog, teardown, and process interpreters can consume it.

#### Validation

On 2026-12-06 UTC, all 59 `StepSpec` cases and the governed documentation validator passed against the
working tree in 56.01 seconds. The named cases check sibling declaration order, inferred linear descent,
unknown children, and multiple parents. All 1,116 core and demo files matched the isolated validation tree.
The first complete Cabal runs used the earlier subprocess bounds and failed in the Effect and Colima
fixtures and their coverage check. With the confirmed fixture bounds from Sprint 18.16hf, `cabal test all`
passed all 5,913 core cases in 2,169.51 seconds from `core/` and 5,913 core cases in 2,214.73 seconds plus
all 205 demo cases in 2.60 seconds from `demo/`. The unchanged Python legs passed under Sprint 18.16hg.

#### Remaining Work

None.

### Sprint 18.14ca: Project the admitted child graph [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/ProjectPlan/Frame.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/ProjectPlan/Projection/Internal.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Derive plan topology, canonical snapshots, and immediate child projections from the same ordered edges.

#### Deliverables

- Resolve the selected child by its exact edge, parent frame, projected scope, and route.
- Preserve the canonical encoding of admitted linear plans and decode their retained empty child frames.

#### Validation

On 2026-12-06 UTC, the two `ProjectPlanSpec` source guards for child projection and the hidden target
selector passed in 8.72 seconds. `RecoverySpec`, `RecursiveLifecycleSpec`, `TeardownSpec`, and the governed
documentation validator passed four retained empty-child and documentation cases in 52.08 seconds.
All 1,116 core and demo files matched the isolated child-projection tree.

The first full workspace runs used the earlier subprocess bounds. They failed in the Effect cases and
their coverage check. With the confirmed bounds from Sprint 18.16hf, `cabal test all` from `core/`
passed all 5,913 cases in 2,410.29 seconds. `cabal test all` from `demo/` passed 5,913 core cases in
2,469.87 seconds and all 205 demo cases in 3.22 seconds.
The unchanged Python legs passed under Sprint 18.16hg.

#### Remaining Work

None.

### Sprint 18.14cb: Catalog and settle sibling subtrees [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/RootedPlan.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Teardown.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Teardown/Internal.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`, `core/hostbootstrap-core/test/TeardownSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`, `documents/architecture/lifecycle_state_model.md`

#### Objective

Catalog each child on its admitted root-relative path and settle every child before its parent.

#### Deliverables

- Compose and retain one exact route for each cataloged child.
- Traverse reverse siblings in reverse admission order while holding each parent's child dependencies.

#### Validation

On 2026-12-06 UTC, seven working-tree cases passed in 142.95 seconds. `ProjectPlanSpec` checked catalog
ownership and forward handoff. `TeardownSpec` checked the retained child plan digests and paths,
child-before-parent dependencies, and continued processing of an independent sibling after a failure.
The governed documentation validator also passed. All 1,116 core and demo files matched the isolated
catalog and teardown tree. `cabal test all` from `core/` passed all 5,913 cases in 2,606.51 seconds.
`cabal test all` from `demo/` passed 5,913 core cases in 2,852.77 seconds and all 205 demo cases in
2.74 seconds. The unchanged Python legs passed under Sprint 18.16hg.

#### Remaining Work

None.

### Sprint 18.14cc: Drive each admitted child through its own process route [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Chain.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/Child.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`,
`core/hostbootstrap-core/test/ChainSpec.hs`, `core/hostbootstrap-core/test/ProjectPlanSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Serve each immediate child in declaration order and confirm its terminal descent before advancing the parent.

#### Deliverables

- Route the next child through its exact catalog entry and authenticated requester path.
- Bind each descendant result to the pending edge before the parent advances.

#### Validation

On 2026-12-06 UTC, five working-tree cases passed in 150.67 seconds. `RecursiveLifecycleSpec` ran public
Up and Harness through two authenticated process boundaries. `ProjectPlanSpec` checked the exact hidden
child selector, `ChainSpec` checked the public forward interpreter, and the governed documentation
validator passed. All 1,116 core and demo files matched the isolated process-route tree. `cabal test all`
from `core/` passed all 5,913 cases in 3,051.69 seconds. `cabal test all` from `demo/` passed 5,913 core
cases in 3,185.24 seconds and all 205 demo cases in 4.15 seconds. The unchanged Python legs passed under
Sprint 18.16hg.

#### Remaining Work

None.

### Sprint 18.14cd: Admit sibling plans at the operator entry [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/ProjectPlan/Projection/Internal.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`, `core/hostbootstrap-core/test/CoverageManifest.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`, `core/hostbootstrap-core/test/CompileFailSpec.hs`,
`core/hostbootstrap-core/test/compile-fail/OpenImmediateTargetProjection.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`, `documents/engineering/testing.md`,
`documents/architecture/composition_methodology.md`, `documents/architecture/unrepresentable_state.md`

#### Objective

Run the admitted sibling graph through public Up and Destroy commands.

#### Deliverables

- Admit named siblings through the operator plan constructor and retain their independent forward and reverse
  routes through the shipped child process.

#### Validation

On 2026-12-06 UTC, `RecursiveLifecycleSpec` drove two sibling VM frames through public Up and Destroy.
The case checked forward declaration order, reverse sibling order, and child-before-parent settlement.
That case, the hidden-selector guard in `ProjectPlanSpec`, and the governed documentation validator
passed against the working tree in 110.72 seconds. All 1,116 core and demo files matched the isolated
operator-admission tree.

`cabal test all` from `core/` passed all 5,914 cases in 3,307.02 seconds. This includes the tracked sibling
coverage and the compile-fail probe that checks the selected-child kernel remains private.
`cabal test all` from `demo/` passed all 5,914 core cases in 3,315.65 seconds and all 205 demo cases in
4.22 seconds. The unchanged Python legs passed under Sprint 18.16hg.

#### Remaining Work

None.

### Sprint 18.15: Recovery-wire boundary admission [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Receiver.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Relay.hs`,
`core/hostbootstrap-core/test/Fixture.hs`, `core/hostbootstrap-core/test/ResourceRecordSpec.hs`,
`core/hostbootstrap-core/test/RecoverySpec.hs`, `core/hostbootstrap-core/test/HandoffSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`,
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
- The signed `RecoveredFrameAdapterWire` binding admits only Destroy teardown and requires a canonical
  recovered-frame adapter. Ordinary catalog-bound teardown retains `RecoveryAdapterWire`.
- Replay or any plan/edge/frame/digest/payload/verb/phase mismatch refuses before dispatch; the boundary has no
  config handoff and no route to `ProjectUp`.

#### Validation

`RecoverySpec` compares the complete adapter wire byte for byte with an independently framed expectation
using the verified resource-set digest. It decodes the rendered projection and compares the Destroy verb,
exact plan digest, parent `host`, child `vm`, and wire digest. It checks reversed edges and frames with
different complete sets. A Destroy-root case verifies the broker's signed adapter and refuses signatures
reused with a substituted plan, resource-set digest, or child frame. In `HandoffSpec`, a root-built adapter
crosses a real receiver process and completes the acknowledged recovery report. A second grant for the same
offer refuses with `HandoffTokenConsumed`. `HandoffSpec` also covers generic key, store, broker generation,
edge, payload, phase, and verb refusals. `CompileFailSpec` pins the distinct config and recovery grants.

On 2026-08-22, the focused recovery selection passed all 93 cases and `RecoverySpec` passed its 9 cases.
The root-only recovered-edge constructor now checks the exact parent relation and shared complete set, then
canonically frames the set digest, child frame, adapter kind, and revision before calling
`mkRecoveryProjectionBinding` with the root broker. The established authenticated recovery receiver verifies
that wire and its independently signed grant, joins it only to a teardown-phase Down/Destroy handoff, and
refuses wrong keys, stores, broker generations, plans, edges, payloads, phases, verbs, and replay. Existing
compile-fail fixtures keep config grants and recovery grants non-interchangeable. `cabal test all
--ghc-options=-Werror` passed all 2,352 tests on linux-cpu, including governed documentation validation.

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

On 2026-12-05, the focused `RecoverySpec` and root-built adapter receiver selection pass all 30 cases
in 2.67 seconds on native x86_64 Ubuntu 24.04.5, GHC 9.12.4, and Cabal 3.16.1.0. The Destroy fixture
rehydrates the resource set inside the live protected session before entering the signing continuation.

The signed recovered-frame kind reaches the isolated Destroy receiver with the root-built adapter.
The same kind carrying a signed untagged adapter refuses before the recovery callback. The ordinary
recovery carrier still reaches its receiver. After remeasuring the affected Handoff declaration pins,
the `HandoffSpec`, `RecoverySpec`, `ResourceRecordSpec`, and `DocValidatorSpec` selection passes
all 342 cases in 110.92 seconds on the same host. Python code checks pass and all 384 Python tests
pass with 100% statement and branch coverage.

The native `cabal test all` leg from `core/` passes all 5,884 core cases in 2,101.49 seconds,
including governed documentation validation. The ordinary provider component passes its declared
unrequested case. The `cabal test all` leg from `demo/` passes all 205 demo cases in 2.42 seconds
and all 5,884 core cases in 2,112.06 seconds. Both Cabal commands exit 0. The Python code checks and
the Python suite complete the four-leg host static gate.

#### Remaining Work

None.

### Sprint 18.16: Child-first forest and rooted release publication [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted/Node.hs`,
`core/hostbootstrap-core/test/RecoverySpec.hs`, `core/hostbootstrap-core/test/ResourceRecordSpec.hs`,
`core/hostbootstrap-core/test/TeardownSpec.hs`, `core/hostbootstrap-core/test/ProjectPlanSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`,
`documents/architecture/lifecycle_state_model.md`, `documents/architecture/durable_state.md`

#### Objective

Settle the verified abandoned resource forest child-first and persist each exact rooted release before
acknowledging it.

#### Deliverables

- The acquired-resource branch of `withAbandonedHarnessRun` opens the recovered frame-indexed forest from the
  bound snapshot and complete rehydrated set.
- The driver follows the durable edges and settles every child before its parent, using exact recovered
  resources and skipping backend calls for released members.
- A successful release compare-and-swaps the owned record to its canonical released bytes before the next
  frame proceeds. A repeat converges on those same bytes.
- The root requires the checkpoint for a rooted resource release, checks its attached-session coordinates and
  exact resource transition, and publishes it before recording the released member and acknowledging the journal.

#### Validation

`RecoverySpec` covers multi-frame (host→vm) child-before-parent order through `driveRecoveredForest` with an
injected callback, released tombstones without a backend call, a backend refusal that stops before the parent
(accepting any `Left`), and a release callback that calls `recordRecoveredResourceReleased` twice (asserting
only that both calls return `Right`). `HarnessSpec` covers a single-frame (`host`) abandoned owned resource
released and closed, a failed release retained for exact retry, and a released tombstone closing without a
backend call — all through `protectedProjectRunOwnershipWithRecovery` with a test executor; the production
route was wired to its verified executor in Sprint 18.16i.

`RecoverySpec`'s recorded-release case reads each resource key back from the protected store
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
sweep returns that refusal rather than `ModeOwnershipUnresolved`. The topology case exercises a snapshot
with a child listed before its parent. `TeardownSpec` checks absent and substituted checkpoints, exact
publication, and response interruption. Validation runs the host static gate.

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

The recovered-resource executor constructor moved from `HostBootstrap.Harness.Ownership` to
`HostBootstrap.Lifecycle.Mode`, leaving the Ownership export abstract. The test suite builds one through Mode
(`HarnessSpec`, `RecoverySpec`, and the sealed-export pins passed, 545 of 545 in the focused run). The full
`cabal test all` from `core/` passed all 5,699 tests on linux-cpu (2,283 s), including governed documentation validation.
The main library also reexports Mode. Sprint 18.16e closes the public executor construction path.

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

On 2026-12-05, `RecoverySpec` checks the exact released bytes immediately after each first release,
after its retry, and after the forest settles. The child callback observes the initial owned records.
The parent callback observes the child's released record and its own owned record. All successful
forest cases compare the settled plan digest with the verified snapshot. The focused selection passes
all 29 cases in 3.17 seconds on native x86_64 Ubuntu 24.04.5 with GHC 9.12.4 and Cabal 3.16.1.0.

The rebuilt Cabal test executable passed the 30 `RecoverySpec` cases plus the rooted release checkpoint
case in 10.13 seconds. The altered topology lists the deepest child before its parent and verifies the
release callback order over all four exact members. The checkpoint case verifies that absence and substitutions
of the key, attached session, or release transition leave the protected image unchanged. The Python code check
passed, and `poetry run python -m hostbootstrap.test_all` passed all 384 tests in 7.69 seconds at 100% coverage.
On 2026-12-05, `cabal test all` from `core/` passed all 5,885 cases in 3,029.37 seconds.
`cabal test all` from `demo/` passed all 5,885 core cases in 3,035.13 seconds and all 205 demo cases
in 4.51 seconds. Both ordinary static runs reported the documented opt-in disposition for the live provider
suite. The demo reported the unavailable Nvcc lane. Both used native x86_64 Ubuntu 24.04.5 with GHC 9.12.4
and Cabal 3.16.1.0.

#### Remaining Work

None.

### Sprint 18.16a: Reconcile an interrupted rooted release [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/ResourceRecord.hs`,
`core/hostbootstrap-core/test/TeardownSpec.hs`, `core/hostbootstrap-core/test/ProjectPlanSpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`, `documents/architecture/lifecycle_state_model.md`

#### Objective

Use the verified abandoned session and current authority to recover a release that the predecessor already
proved.

#### Deliverables

- Select the Phase 17 checkpoint through the verified abandoned session. Check the plan, catalog, frame,
  attachment, operation, ordinal, and exact owned-to-released transition before adopting its observation.
- Reconcile the exact resource record and its operation journal before deciding whether another backend release
  is required. Keep foreign, stale, incomplete, and contradictory evidence intact and refuse recovery.

#### Validation

Exercise interrupted prefixes before resource publication and before acknowledgment. Verify exact readback and
that retry makes no backend call. Foreign, stale, incomplete, and contradictory records must refuse with
unchanged protected images. Run the host static gate.

On 2026-12-05, the reader and transaction were exercised in an isolated checkout with the catalog projection.
The 14 selected cases passed at `-O0`. `TeardownSpec` checks interruption with the exact owned predecessor or
released successor, an absent checkpoint, conflicting resource bytes, a foreign key, and two contradictory
checkpoints. The tests compare record bytes and versions and refuse a stale reacknowledgment.

On the same date, the optimized native Ubuntu build passed the six `TeardownSpec` checkpoint cases,
the `AuthoritySpec` sealed export inventory, and the `RecoverySpec` child-before-parent case in 1.90 seconds.
The governed documentation check passed in 65.03 seconds.

The host static gate passed on 2026-12-05 on native x86_64 Ubuntu 24.04.5 with GHC 9.12.4 and
Cabal 3.16.1.0. `cabal test all` passed 5,891 core tests in 2,433.80 seconds from `core/`. From `demo/`,
it passed 5,891 core tests in 2,382.87 seconds and 205 demo tests in 3.40 seconds.
`poetry run python -m hostbootstrap.check_code` passed, and the `hostbootstrap.test_all` runner passed 384
tests in 9.28 seconds with 100% coverage.

#### Remaining Work

None.

### Sprint 18.16b: Reopen recorded child catalogs in the abandoned-run sweep [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/RootedPlan.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/RootedPlan/Internal.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/test/AuthoritySpec.hs`, `core/hostbootstrap-core/test/TeardownSpec.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`, `documents/architecture/lifecycle_state_model.md`

#### Objective

Join interrupted child journals to the catalog written by the abandoned run and replay its verified release
checkpoints during reopening.

#### Deliverables

- Read the abandoned run's exact protected catalog for its old broker generation. Check the header against the
  retained project, scope, store, and verified root snapshot. Derive each child journal's plan and requester path
  from the recorded entries.
- Use those coordinates to replay an authenticated checkpoint before interpreting the child journal or issuing a
  teardown retry. Require the child session to close before admitting work under the current broker.

#### Validation

Exercise replay through the real abandoned-run bracket with independently stored root and child plan digests.
Refuse foreign catalogs and child sessions that retain unknown work. Run the host static gate.

On 2026-12-05, an isolated native Ubuntu run of 189 selected tests passed in 104.23 seconds. The
`AuthoritySpec` child-catalog group settles an interrupted child release, rejects a catalog from another
store, and retains a child with no checkpoint. The run also exercised the project-plan source guards,
the sealed export inventory, and the `recovery-interruption` group.

The working-tree governed documentation check passed in 35.16 seconds. `poetry run python -m
hostbootstrap.check_code` passed, and `poetry run python -m hostbootstrap.test_all` passed 384 tests in
6.99 seconds at 100% coverage.

The first full Cabal runs reached 5,895 core cases in both workspaces. Each found one stale source
guard, and the demo suite passed all 205 cases. The guard now includes `AuthoritySpec`, which uses the
private Rooted codec to encode the exact terminal observation for the interrupted child fixture.
The rebuilt core test executable passed the five selected cases in 12 seconds, including the sealed
Handoff import check, the abandoned catalog recovery group, and the recorded catalog round trip.

On 2026-12-05, the corrected `cabal test all` passed all 5,895 core cases in 2,777.94 seconds in
`core/` and 2,804.06 seconds in `demo/`. The demo's own 205 cases passed in 3.16 seconds. Both
workspaces ran on native x86_64 Ubuntu 24.04.5 with GHC 9.12.4 and Cabal 3.16.1.0.

#### Remaining Work

None.

### Sprint 18.16c: Rehydrate resources at their recorded child-plan addresses [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/ResourceRecord.hs`,
`core/hostbootstrap-core/test/AuthoritySpec.hs`, `core/hostbootstrap-core/test/SealedExportInventory.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`, `documents/architecture/lifecycle_state_model.md`

#### Objective

Join the root snapshot's complete resource membership to the physical plan that recorded each frame's resource.

#### Deliverables

- Open each child resource and its journal under the physical child-plan digest retained in the abandoned
  catalog. Include those addresses in no-effects and all-sessions-closed checks.
- Check the broker allocation and the complete expected membership before finishing a pending resource
  publication. A duplicate at the root address leaves the pending child record and its version intact.
- Carry the selected physical address and canonical predecessor through rehydration and release publication.

#### Validation

Exercise a child-only effect, rejection of an extra root copy while child publication is pending, and
root and child releases at their original addresses through the real abandoned-run bracket. Run the host
static gate.

On 2026-12-05, a native x86_64 Ubuntu run passed 163 selected cases in 94.09 seconds. The
`AuthoritySpec` case `catalog resource recovery retains the child journal's own durable resource address`
checks a child-only acquisition and release. The case also rejects a duplicate at the root address,
confirms the pending child row kept its predecessor bytes and version, and finishes the release only
after the duplicate is removed. `refuses a catalog missing a child edge` checks that an incomplete
catalog cannot authorize checkpoint replay.

On 2026-12-05, `cabal test all` passed all 5,897 core cases in 2,799.07 seconds in `core/` and
2,799.52 seconds in `demo/`. The demo suite also passed a dedicated rerun of all 205 cases in
3.38 seconds. The Cabal workspaces used native x86_64 Ubuntu 24.04.5, GHC 9.12.4, and Cabal 3.16.1.0.
All 1,115 tracked `core/` and `demo/` files in the isolated runs matched the working tree byte for byte.
`poetry run python -m hostbootstrap.check_code` and `poetry run python -m hostbootstrap.test_all`
passed in the working tree at 100% Python coverage. The working tree's governed documentation case
passed in 41.38 seconds.

#### Remaining Work

None.

### Sprint 18.16ca: Retain empty child frames in recovered topology [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/test/RecoverySpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Include an explicitly declared empty child when comparing a recorded catalog with its canonical root topology.

#### Deliverables

- Decode the empty child identity carried by the admitted snapshot and retain its exact incoming edge.
- Carry zero operations for the frame and preserve its established canonical bytes and plan digest.

#### Validation

`RecoverySpec` checks the frame and its parent edge in `a declared empty child retains its canonical frame
and parent edge`. Exercise recorded catalog validation and run the host static gate.

On 2026-12-05, the empty-frame case and four recorded catalog cases passed in 1.40 seconds on native
x86_64 Ubuntu 24.04.5. The isolated Cabal workspaces match all 1,115 tracked `core/` and `demo/`
files in the working tree. The working-tree Python checks passed, and all 384 Python tests passed in
7.18 seconds at 100% coverage. The governed documentation case passed against the latest working-tree
pages in 72.05 seconds.

On 2026-12-05, `cabal test all` passed all 5,898 core cases in 3,359.57 seconds in `core/` and
3,361.32 seconds in `demo/`. The demo suite passed all 205 cases in 3.23 seconds. Both legs ran on
native x86_64 Ubuntu 24.04.5 with GHC 9.12.4 and Cabal 3.16.1.0.

#### Remaining Work

None.

### Sprint 18.16d: Bind a recovered release to its frame and predecessor [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/test/ResourceRecordSpec.hs`, `core/hostbootstrap-core/test/ProjectPlanSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Carry the reopened Destroy root, exact frame edge, and recovered-set member through private release verification.

#### Deliverables

- Distinguish a root-local resource from an exact parent-child edge while traversing the recovered forest.
- Form a request with the member's operation, physical key, adapter revision, and exact predecessor and successor.
- Produce private release evidence only when the reported successor matches the requested ownership transition.

#### Validation

Exercise root and child forest traversal and reject a release that changes the recorded resource generation.
Run the host static gate.

On 2026-12-05, the working-tree Python checks passed on native x86_64 Ubuntu 24.04.5. All
384 tests passed in 6.72 seconds at 100% coverage. The governed documentation case passed
in 117.94 seconds. Both Cabal workspaces matched all 1,115 tracked core and demo files byte for byte.
`cabal test all` passed all 5,898 core cases in 4,103.47 seconds in `core/` and 4,150.42 seconds
in `demo/`. The demo suite passed all 205 cases in 3.17 seconds. Both legs used native GHC 9.12.4
and Cabal 3.16.1.0. `ResourceRecordSpec` checks the requested record key and predecessor bytes,
accepts the exact successor, and refuses a substituted resource generation.

#### Remaining Work

None.

### Sprint 18.16e: Require verified release evidence to settle the abandoned-run sweep [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/test/CompileFailSpec.hs`, `core/hostbootstrap-core/test/HarnessSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`, `documents/architecture/lifecycle_state_model.md`

#### Objective

Require the exact resource release evidence before publishing settlement or admitting Harness closure.

#### Deliverables

- Pass the actual reopened Destroy run and the verified member to the package-private release executor.
- Publish only the verified successor under the current broker while the protected resource retains the
  exact predecessor or the already published successor.
- Keep the executor constructor and test-only forest entry inside the package implementation boundary.

#### Validation

Exercise real root and child member requests, refuse substituted release bytes, and verify that a library
consumer cannot manufacture a release proof. Run the host static gate.

On 2026-12-05, four native x86_64 Ubuntu 24.04.5 cases passed in 2.63 seconds. They cover an
acquired root resource and abandoned lease closure, refusal of release bytes naming another frame,
the catalog-selected child resource address, and `ForgeRecoveredReleaseAuthority`. The isolated
Cabal workspaces matched all 1,116 working-tree core and demo files, including the new compile-fail
fixture. The working-tree Python checks passed, and all 384 Python tests passed in 13.44 seconds
at 100% coverage. The working-tree governed documentation case passed in 42.16 seconds. The full
`cabal test all` from `core/` passed all 5,900 core cases in 4,664.15 seconds. The full command
from `demo/` passed the same 5,900 core cases in 4,647.74 seconds and all 205 demo cases.

#### Remaining Work

None.

### Sprint 18.16f: Retain exact non-secret child plans for configless recovery [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/RootedPlan.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/RootedPlan/Internal.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`, `documents/architecture/lifecycle_state_model.md`

#### Objective

Retain the exact canonical snapshot of each independently projected Harness child plan before its effect runs.

#### Deliverables

- Commit the canonical child snapshot alongside the Harness catalog under its recorded plan digest. Exact
  restart reuses the original bytes and record version.
- Recover a snapshot only at the catalog's project, scope, parent, child, and plan coordinates. Verify the
  retained spec and configuration digests and the exact canonical plan bytes.

#### Validation

Read a snapshot produced by real catalog settlement after generated config is absent. Refuse a foreign or
replaced snapshot without changing the catalog. Run the host static gate.

On 2026-12-05, the native x86_64 Ubuntu 24.04.5 Harness process case passed in 22.67 seconds. It
reads both child snapshots from four catalogs after the generated config is absent. It checks each exact
version-one snapshot, foreign store refusal, replacement version refusal, and changed bytes refusal.
The isolated Cabal workspaces matched all 1,116 working-tree core and demo files. The complete core
leg passed all 5,900 core tests in 4,478.18 seconds. The complete demo leg passed all 5,900 core
tests in 4,648.29 seconds and all 205 demo tests. The working-tree Python checks passed, and all
384 Python tests passed in 9.86 seconds at 100% coverage. The governed documentation case passed
in 65.54 seconds against the working tree.

#### Remaining Work

None.

### Sprint 18.16g: Settle each recovered frame through one executor entry [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`, `core/hostbootstrap-core/test/HarnessSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`, `documents/architecture/lifecycle_state_model.md`

#### Objective

Release a frame's exact owned resources in one executor entry, with each verified settlement durable before
the executor requests the next member.

#### Deliverables

- Pass one ordered batch of verified requests for each recoverable frame. Continue visiting children first.
- Check each reported address and successor against the outstanding request before publishing its release.
- Refuse completion while a request remains outstanding. A retry starts with the members still owned.

#### Validation

Exercise one frame with two owned resources. Interrupt completion after its first verified release, then
confirm the successor retries only the outstanding resource. Run the host static gate.

On 2026-12-05, the native x86_64 Ubuntu 24.04.5 frame replay case and governed documentation
case passed in 103.54 seconds against the working tree. The case verifies that a two-member frame
retains the first settlement across interruption and requests only the outstanding member on retry.
The isolated Cabal workspaces match all 1,116 working-tree core and demo files. The Python checks
passed, and all 384 Python tests passed in 14.68 seconds at 100% coverage.

On 2026-12-05, `cabal test all` passed all 5,901 core cases in 4,921.60 seconds in `core/`
and 4,870.92 seconds in `demo/`. The demo suite passed all 205 cases in 3.56 seconds.
Both Cabal workspaces ran on native x86_64 Ubuntu 24.04.5 with GHC 9.12.4 and Cabal 3.16.1.0.

#### Remaining Work

None.

### Sprint 18.16h: Authenticate a recovered child's exact release batch [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Recovery.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Receiver.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`, `documents/architecture/lifecycle_state_model.md`

#### Objective

Carry the exact child snapshot, physical resource predecessors, and declared adapters in the one-use
Harness Destroy exchange.

#### Deliverables

- Bind the batch, frame, and complete recovered resource set in the signed projection. Admit each requested
  operation and adapter revision against the retained child plan.
- Refuse duplicate or altered members, substituted child snapshots, and non-Harness or non-Destroy batch offers.
- Continue to admit the existing catalog-bound release package and single recovered-frame descriptor.

#### Validation

Exercise a genuine process handoff with mixed adapters. Refuse malformed batches and a batch signed for the
wrong scope, child, plan, or recovery set before exposing the release executor. Run the host static gate.

On 2026-12-05, the signed mixed-adapter batch case and governed documentation case passed in
46.88 seconds against the working tree. The batch case admits both exact adapters and rejects a substituted
recovered-set digest. The full Cabal suites passed all 5,902 core cases in 4,834.74 seconds in `core/` and
4,916.86 seconds in `demo/`. The demo suite passed all 205 cases in 3.49 seconds. All 1,116 core and demo
files matched the working tree. The two Cabal workspaces ran on native x86_64 Ubuntu 24.04.5 with GHC
9.12.4 and Cabal 3.16.1.0. The working-tree Python checks passed, and all 384 Python tests passed in
7.88 seconds at 100% coverage.

#### Remaining Work

None.

### Sprint 18.16ha: Restrict batch signing to a reopened Harness Destroy root [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Internal.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Give the exact reopened abandoned Harness run exclusive authority to sign its recovered resource batches.

#### Deliverables

- Borrow a Destroy signer after rechecking the broker allocation, mode, bound lease, and Open disposition.
- Require that signer for a batch while preserving the admission rules for the existing recovery packages.

#### Validation

`HandoffSpec` exercises a batch signed by the abandoned Harness Destroy root and the refusal
`a live Harness Destroy root cannot sign a recovered resource batch`. Run the host static gate.

On 2026-12-05, both signer cases and governed documentation passed in 47.16 seconds against the
working tree. Both full Cabal suites passed all 5,903 core cases in 4,449.78 seconds in `core/`
and 4,442.44 seconds in `demo/`. The demo suite passed all 205 cases in 3.47 seconds. All 1,116 core
and demo files matched the working tree. The two workspaces ran on native x86_64 Ubuntu 24.04.5 with
GHC 9.12.4 and Cabal 3.16.1.0. The working-tree Python checks passed, and all 384 Python tests passed in
7.88 seconds at 100% coverage.

#### Remaining Work

None.

### Sprint 18.16hb: Rebind archived child catalogs to the current broker [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/RootedPlan.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/RootedPlan/Internal.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`

#### Objective

Keep an interrupted recovery attachment addressable under the broker that opens it.

#### Deliverables

- Verify historical catalogs agree on the immutable child projection before rebinding their generation.
- Publish the rebound catalog after prior sessions are interpreted and retain the old version and bytes.

#### Validation

`AuthoritySpec` checks the original and rebound catalogs in `settles an interrupted child release` and
exercises the foreign-store and missing-checkpoint refusals. Run the host static gate.

On 2026-12-05, four catalog recovery cases and governed documentation passed in 62.28 seconds on
native x86_64 Ubuntu 24.04.5 against the working tree. The cases compare the original and rebound
version-one catalogs and exercise the foreign-store, missing-edge, and missing-checkpoint branches.
All 1,116 core and demo files match the running isolated Cabal workspaces. The working-tree Python checks
passed, and all 384 Python tests passed in 9.02 seconds at 100% coverage.

The first full core run in each workspace found three source assertions carried over from before the
restricted signer. The catalog replay cases passed. The corrected assertions restore the signer export
and importer pins and the reverse entry's Destroy constructor count. The three corrected assertions
and governed documentation passed together in 254.69 seconds against the working tree. Both full
Cabal legs were rerun at the corrected source on native x86_64 Ubuntu 24.04.5. The `core/` leg passed
all 5,903 tests in 4,387.23 seconds. The `demo/` leg passed its 205 demo tests in 10.69 seconds and all
5,903 imported core tests in 4,383.74 seconds. Both invocations also passed the ordinary provider
suites, whose live probes remain opt-in.

#### Remaining Work

None.

### Sprint 18.16hc: Open the physical journal selected by a recovered frame [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted/Node.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`

#### Objective

Attach the recovered child to its exact durable journal and issue permits under the current Destroy broker.

#### Deliverables

- Derive the direct attachment and physical plan from the rebound catalog and the admitted child edge.
- Use the existing rooted journal opener after checking the attachment's store, frame, and session token.

#### Validation

Exercise the correct journal and refusal of foreign frame, store, or broker coordinates. Run the host static gate.

On 2026-12-05, both Cabal legs passed on native x86_64 Ubuntu 24.04.5. The `core/` and `demo/` legs
passed all 5,903 core tests in 5,425.34 and 5,522.32 seconds respectively, and the demo and ordinary
provider suites passed. All 1,116 core and demo files match the isolated Cabal workspaces. The
working-tree Python checks passed, and all 384 Python tests passed in 11.77 seconds at 100% coverage.
The four focused catalog recovery cases and governed documentation passed against the working tree
in 57.73 seconds.

#### Remaining Work

None.

### Sprint 18.16hd: Restore the recorded child plan and native lift route [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/RootedPlan/Internal.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`

#### Objective

Recover the child's exact non-secret snapshot and root-relative process route from durable evidence.

#### Deliverables

- Decode the archived lift terms and compose only the ancestors of the admitted child.
- Retain each container's placement with the exact catalog-selected snapshot. Refuse a container route whose
  placement cannot be proved and strip all config delivery from the recovered route.

#### Validation

`RecoverySpec` exercises `a retained container route requires exact placement and strips config delivery`.
Exercise archived child material through the real protected store and run the host static gate.

On 2026-12-05, the first full Cabal legs passed the archived route cases and found two existing
contract failures. The importer inventory now records the recovery module's authority dependency, and
an unrecognized archived lift kind preserves the malformed-layer diagnostic. The corrected
working-tree source matches all 1,116 core and demo files in the running Cabal workspaces.
The retained placement and configuration-delivery case, both corrected assertions, and governed
documentation passed against the working tree in 83.72 seconds. Python code checks passed, and all
384 Python tests passed in 7.82 seconds at 100% coverage.
Both corrected Cabal legs passed on the native x86_64 Ubuntu 24.04.5 host with GHC 9.12.4 and
Cabal 3.16.1.0. Each ran 5,904 core cases. The `core/` cases passed in 3,202.65 seconds and
the `demo/` import of those cases passed in 3,048.17 seconds.

#### Remaining Work

None.

### Sprint 18.16he: Transport the recovered batch on the existing handoff channel [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Relay.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Durably bind one exact recovered batch to the existing reverse exchange before sending its offer.

#### Deliverables

- Restrict recovery opening to the prepared batch and its admitted edge. Keep token selection and receipt
  confirmation in the existing handoff protocol.
- Refuse reuse of an already granted recovery-batch token under the same broker.

#### Validation

`HandoffSpec` drives the real relay against an isolated receiver, including durable open replay,
authenticated terminal reporting, and refusal of token reuse. Run the host static gate.

On 2026-12-05, Python code checks passed and all 384 Python tests passed in 13.37 seconds at 100%
coverage. All 1,116 working-tree core and demo files match the running full Cabal workspaces.
The signed recovery batch, both relay source contracts, and governed documentation passed in 222.22
seconds against the working tree.
The corrected full `cabal test all` commands passed on native x86_64 Ubuntu 24.04.5 with GHC
9.12.4 and Cabal 3.16.1.0. All 5,904 core cases passed in 3,268.23 seconds from `core/` and
in 3,324.34 seconds through the `demo/` workspace.

#### Remaining Work

None.

### Sprint 18.16hea: Bind the recovered batch to its scoped signer and terminal origin [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Borrow the reopened run's signer for the exact recovered package and bind the terminal report to that offer.

#### Deliverables

- Supply the exact offer binding and package from the admitted child material and ordered batch.
- Open the signer under the reopened Harness Destroy run.
- Render and verify the terminal origin against the signed binding and canonical journal attachment.

#### Validation

On 2026-12-06 UTC, the focused run passed three cases in 193.65 seconds, including
`HandoffSpec`'s signed Harness recovery batch and opaque recovery-package signer
cases and `DocValidatorSpec`'s governed documentation check. The batch case
checks the exact offer, ordered terminal bytes, and refusal of substituted
attachment material. A second `DocValidatorSpec` run passed in 164.12 seconds
after the architecture wording changed. Python `check_code` passes, and
`test_all` passes all 384 tests in 13.54 seconds with 100% coverage. The complete
`cabal test all` run from `core/` passed all 5,904 cases in 4,783.77 seconds on
native x86_64 Ubuntu 24.04.5 with GHC 9.12.4 and Cabal 3.16.1.0. The `demo/`
workspace leg passed its 205 cases and imported all 5,904 core cases, which
passed in 4,832.26 seconds.

#### Remaining Work

None.

### Sprint 18.16hf: Serve rooted preparation and settlement for an admitted recovery batch [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Handoff/Process.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Handoff/Process/Route.hs`,
`core/hostbootstrap-core/test/EffectSpec.hs`, `core/hostbootstrap-core/test/ColimaSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Serve the recovered child's exact batch using its prepared journal and the existing rooted lifecycle protocol.

#### Deliverables

- Launch the verified route through the existing scoped child process bracket.
- Prepare only the next admitted member. Acknowledge a release after the existing checkpoint and protected
  resource writes, and close the frame only after the whole admitted batch settles.

#### Validation

On 2026-12-06 UTC, seven focused cases passed in 29.25 seconds on native x86_64 Ubuntu 24.04.5.
`TeardownSpec` checked catalog-plan journal selection, substituted frame and operation evidence, stale
gates, exact owned successors, and stale receipt refusal. `ProjectPlanSpec` checked the protocol-safe
launch and opening, and the terminal receipt's session and report binding. Five focused cases also passed
against the working tree in 161.61 seconds, including `DocValidatorSpec` on the updated architecture and
plan. Python `check_code` passed, and `test_all` passed all 384 cases in 13.43 seconds with 100% coverage.

The first full Cabal runs had one failure in the core workspace and seven in the demo workspace's core
suite. The failures involved Effect and Colima process deadlines and their coverage manifest. The same
23 deadline and capture cases passed in both workspaces with CPU affinity separating them from the other
validation jobs. The isolated demo gate passed all 205 demo cases and its imported core suite. The
isolated core run failed when the escalation probe reached its wall deadline before publishing process IDs.
That failure also left its coverage row incomplete.

`EffectSpec` and `ColimaSpec` now give the native fixture processes three seconds to start and exercise
their exact capture, timeout, and cleanup results. The one-wall case uses its independent one-second budget.
All 23 cases passed with these fixture bounds in 25.17 seconds in an isolated checkout. The complete
`cabal test all` rerun from `core/` passed all 5,904 cases in 2,233.61 seconds with the updated fixtures.
The same command from `demo/` passed 5,904 core cases in 2,269.38 seconds and all 205 demo cases in
2.91 seconds. The working-tree documentation validator also passed in 54.74 seconds with the updated
plan and fixtures.

#### Remaining Work

None.

### Sprint 18.16hg: Checkpoint and resume a local recovered release [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Prepared/Internal.hs`,
`core/hostbootstrap-core/test/HarnessSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Hold a local release to its exact physical resource and journal, including when an interruption leaves its
observation recorded before settlement completes.

#### Deliverables

- Prepare the root operation under its broker epoch, exact owned predecessor, and store lock.
- Record the exact release observation before replacing the resource and acknowledging its journal outcome.
- Reuse the dormant journal replay kernel to finish a recorded local release during the next sweep.

#### Validation

On 2026-12-06 UTC, `HarnessSpec` passed both local release cases. They check the durable checkpoint, exact
publication and acknowledgement, lease closure, and refusal of a checkpoint for another frame. The two cases
and `DocValidatorSpec` passed in 53.15 seconds against the working tree. All 1,116 core and demo files matched
the isolated tree used to validate the change.

On native x86_64 Ubuntu 24.04.5, `cabal test all` passed 5,906 core cases in 2,588.22 seconds from `core/`
and 5,906 in 2,544.19 seconds plus all 205 demo cases from `demo/`. Those runs used the previous subprocess
fixture bounds. The 23 affected fixture cases passed with the current bounds in both workspaces in 17.96
and 18.15 seconds. Python `check_code` passed, and `test_all` passed all 384 cases in 11.61 seconds with
100% coverage.

#### Remaining Work

None.

### Sprint 18.16hh: Bind recovered provider deletion to the retained Incus owner [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider/Backend.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider/Ownership.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`, `documents/engineering/incus.md`

#### Objective

Delete a provider from the recovered operation's canonical backend coordinates and its own retained owner.

#### Deliverables

- Decode the backend description from the identified operation in the retained snapshot.
- Verify the current Destroy permit and recorded provider generation against the native ownership record
  under the same lock used for stop and deletion.
- Retain a foreign claim and report its conflict before any native mutation. Revalidate Phase 15 as its
  provider source evidence expires.

#### Validation

On 2026-12-06 UTC, `ProjectPlanSpec` exercised the exact Incus origin, a foreign origin, and a retry after
the owned instance was already absent. The working-tree case passed in 0.98 seconds. All 1,116 core and
demo files matched the isolated checkout used for the provider sprint. Its two `cabal test all` runs
passed 5,907 core cases in 2,485.39 seconds from `core/` and 5,907 in 2,470.56 seconds plus all 205 demo
cases from `demo/`, with the previous subprocess fixture bounds. The two workspaces also passed 24
focused cases with the current fixture bounds, including the native ownership check, in 18.46 seconds
and 18.76 seconds. The unchanged Python legs passed under Sprint 18.16hg.

Sprint 15.64 passed the complete declared Incus provider gate and checked cleanup. The 18 covered files
measured `b253f66a17fa969d90f4e4638ee13b1231597831dbb569c5003daf0b540185af` in the working tree,
matching the validated desktop and CPU-guest copies. The working-tree ownership case and the governed
documentation validator passed together in 61.93 seconds.

#### Remaining Work

None.

### Sprint 18.16hi: Release a recovered Kind cluster by its retained node identities [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Cluster/Backend.hs`,
`core/hostbootstrap-core/internal/cluster-ownership/HostBootstrap/Cluster/Command.hs`,
`core/hostbootstrap-core/internal/cluster-ownership/HostBootstrap/Cluster/Ownership.hs`,
`core/hostbootstrap-core/test/ClusterBackendSpec.hs`, `core/hostbootstrap-core/test/FakeCluster.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Perform a recovered cluster release using the exact ownership claim and full runtime IDs of its nodes.

#### Deliverables

- Bind the retained cluster state to the authenticated plan, frame, and prepared operation.
- Verify the complete runtime inventory and retained owner before issuing identity-addressed node removal.
- Retain and report unexpected members, and settle the ownership records only after observing absence.
  Revalidate Phase 16 as its cluster source evidence expires.

#### Validation

On 2026-12-06 UTC, `ClusterBackendSpec` passed the native release fixture in 13.60 seconds. It exercises
exact release and retry, a foreign frame, and an extra runtime node, and checks that refusal preserves the
foreign node and protected ownership records. All 1,116 core and demo files matched the validated Kind tree.

`cabal test all` from `core/` passed all 5,908 cases in 5,443.22 seconds with the previous subprocess fixture
bounds. The 23 affected cases passed with the updated fixture bounds. The complete demo workspace rerun with
the updated fixtures passed the 5,908 core cases in 2,157.12 seconds and the 205 demo cases in 2.55 seconds.
The unchanged Python legs passed under Sprint 18.16hg.

Sprint 16.110 passed the declared live Kind gate in a native x86_64 CPU guest and verified removal of its
containers and cluster. The 44 covered files measured
`6d8edfabeec44092b3526d5a84c308c111e1ab6cce2fee5705999a0b4d16c0a8` in the guest, the isolated checkout,
and the working tree. The working-tree Kind ownership case and the governed documentation validator
passed in 64.67 seconds after the current gate digests replaced the earlier header rows.

#### Remaining Work

None.

### Sprint 18.16i: Execute abandoned-run teardown in the production bracket [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command/Child.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/Child/Reverse.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`,
`core/hostbootstrap-core/test/CLISpec.hs`, `core/hostbootstrap-core/test/CoverageManifest.hs`,
`core/hostbootstrap-core/test/HandoffSpec.hs`, `core/hostbootstrap-core/test/HarnessSpec.hs`,
`core/hostbootstrap-core/test/PortabilitySpec.hs`, `core/hostbootstrap-core/test/ProjectPlanSpec.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`, `core/hostbootstrap-core/test/Spec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`, `documents/architecture/lifecycle_state_model.md`

#### Objective

Resolve an abandoned bound Harness run with owned resources through the production `test run` command.

#### Deliverables

- Install the verified executor in the production `protectedProjectRunOwnership` bracket and remove its
  former refusing fallback. Dispatch each root resource through its verified local reverse adapter.
- For each foreign frame, use `withRecoveredChildProjectionBinding` and one authenticated recovery handoff
  from Sprint 18.15. Settle that child's owned resources through its verified recovery descent before
  proceeding to the parent.
- Publish every settled resource through `recordRecoveredResourceReleased`. Use settled Destroy and all
  sessions Closed to authorize Harness closure and reclamation. Retain the lease, mode, snapshot, and
  records for unresolved work, and report the actual store, session, snapshot, closure, authorize, or
  finalize failure.

#### Validation

On 2026-12-06 UTC, `HarnessSpec` and `RecursiveLifecycleSpec` passed three focused cases in 28.65 seconds
on native x86_64 Ubuntu 24.04.5. The cases exercise the production ownership bracket, configless local
release, the shipped child process, child-before-parent native release order, and closure of the original
lease. An unresolved child case refuses before parent release and retains the abandoned run. All 1,116
core and demo files matched the validated production recovery tree. Those three cases and the governed
documentation validator passed against the working tree in 64.83 seconds.

`cabal test all` from `core/` passed all 5,911 cases in 2,210.86 seconds with the updated subprocess
fixtures. The complete demo workspace run passed 5,911 core cases in 4,625.40 seconds and all 205 demo
cases with the previous fixture bounds. The unchanged Python legs passed under Sprint 18.16hg.
The covered change to `CLISpec.hs` expires Phase 20's deferred evidence. Sprint 20.15 owns its gate rerun.

#### Remaining Work

None.

### Sprint 18.17: Production lifecycle ownership adoption [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/test/LifecycleSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`,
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
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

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

### Sprint 18.19: Deterministic interruption fixtures [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/test/RecoveryInterruptionSpec.hs`,
`core/hostbootstrap-core/test/HarnessSpec.hs`, `core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`,
`core/hostbootstrap-core/test/CoverageManifest.hs`, `core/hostbootstrap-core/test/Spec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/engineering/testing.md`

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

The core workspace phase gate runs the `recovery-interruption` family and its negative protocol cases.
The [test harness phase](phase-19-test-harness-and-run-ownership.md) also runs the family on a realized
linux-cpu host with `cabal test hostbootstrap-core:test:hostbootstrap-core-test --test-options='--pattern recovery-interruption'`
from `core/`.

The complete core suite passed 2,364 cases in 146.93 seconds on linux-cpu with GHC 9.12.4 on 2026-08-22.
On 2026-11-26 the interruption family passed eight cases, and the full linux-cpu core suite passed
5,724 cases in 1,816 and 1,781 seconds. On 2026-12-01 the complete core suite passed 5,820 cases in
2,355.68 seconds on x86_64 Ubuntu 24.04 with GHC 9.12.4 and Cabal 3.16.1.0. Its owned-forest case
observed exactly the VM release from the killed process and the host release from the successor.

On 2026-12-06 UTC, the native Linux interruption cases in `RecursiveLifecycleSpec` passed at four release
boundaries. They kill the root process after the child or local release checkpoint, or after its resource
CAS and before acknowledgement. The successor checks the exact released records and generated-config
removal and asserts that recovery does not issue another native removal. The public Destroy case kills after
writing the closed lease while the Production mode and applying transaction remain. It then retries Destroy
without another release and admits fresh Up. All 15 selected interruption and coverage checks passed.
The documentation check passed separately in 75.46 seconds after restoring the 39 missing governed files
in the isolated test checkout. All 1,116 core and demo files matched that checkout, and the working-tree
documentation check passed in 78.90 seconds. The full core workspace passed all 5,920 cases in
3,090.54 seconds with the earlier one-wall fixture.

The dated run under Sprint 18.21c passed the public Production Up restart checks in `CLISpec` and the
native resource case in `RecursiveLifecycleSpec`. The producers reach the real migration bracket before
freeze, after freeze, and after commit. The successor accepts the exact saved candidate. An edited candidate
refuses with the protected image unchanged.

The complete interruption selection and governed documentation check passed 22 cases in 116.28 seconds
on the integrated staging tree. The Closing probe holds its protected entry until termination. The native
Harness close fixture kills the real producer after the applying descriptor, journal target, and invocation
target in separate runs. Each successor reaches the exact Closing epoch, refuses a new journal permit,
and preserves the settled protected image on retry. The full core and demo gates include these fixtures.
After the source landed, all 1,117 tracked and new core and demo paths matched the staging tree.
The governed documentation case passed in the working tree in 48.69 seconds, including the refreshed
provider and cluster evidence.

The integrated recovery family exercised real Production Up before and after freeze and after
commit, child-first migration teardown, the four release replay boundaries, terminal Destroy replay,
and Harness Closing after each durable write. The focused recovery and documentation selection
passed all 22 cases in 116.28 seconds.

On 2026-12-06 UTC the native Ubuntu 24.04.5 x86_64 core workspace passed all 5,944 cases in 2,163.45
seconds and its ordinary provider-live driver completed. The demo workspace gate passed, including
all 205 demo cases in 3.61 seconds. Poetry code checks passed and the Python suite passed 384 cases
at 100% coverage. The 1,117 exact core/demo paths and the separate working-tree documentation check
are recorded above.

#### Remaining Work

None.

### Sprint 18.20: Activate an exact compatible Production revision [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Join candidate comparison, freeze, commit, activation, and acquisition admission under the existing
Production root. Keep the original acquisition record available alongside the candidate's journal.

#### Deliverables

- Compare the exact canonical candidate before writing a prospective record.
- Open a plan-specific acquisition journal from the activated revision's live lease and barrier evidence.

#### Validation

Exercise compatible, unchanged, and refused candidates. Confirm the original acquisition bytes and version
remain available after the new journal opens. Run the host static gate.

The dated run under Sprint 18.21c passed both public Up cases in `LifecycleSpec`. The compatible
case retained the original acquisition version and bytes while opening a candidate acquisition. The
unchanged case wrote no migration or prospective record.
`cabal test all` from `core/` in the isolated Sprint 18.20 tree passed all 5,920 cases in 3,108.37
seconds with the earlier one-wall fixture.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.20a: Preserve the old catalog when a migrated plan opens [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/RootedPlan.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/RootedPlan/Internal.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`, `core/hostbootstrap-core/test/CLISpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`

#### Objective

Give the migrated acquisition a catalog address that names its exact plan under the retained broker epoch.

#### Deliverables

- Derive the migrated catalog address from the admitted acquisition journal and the verified candidate.
- Keep the original catalog and its canonical bytes available at the original address.

#### Validation

Exercise exact migrated catalog admission, idempotent readback, and original catalog preservation. Run the
host static gate.

The dated run under Sprint 18.21c passed the compatible public Up case in `LifecycleSpec`. It
checks original catalog bytes and versions after activation, one candidate catalog, and byte-identical
readback during another Up.
The exact CLI route and recursive catalog guards also passed on the Sprint 18.20a tree in 4.21 seconds.
`cabal test all` from `core/` in that tree passed all 5,920 cases in 3,145.87 seconds with the earlier
one-wall fixture.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.20b: Production up carries a compatible revision through the migration barrier [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/test/LifecycleSpec.hs`,
`core/hostbootstrap-core/test/CLISpec.hs`, `core/hostbootstrap-core/test/ProjectPlanSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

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

Both public Up cases passed in the dated run under Sprint 18.21c. The compatible case checks the
migrated lease, completed revision, stable migration key, and source resource-set digest.
Both cases also passed on the Sprint 18.20b tree in 1.25 seconds.
`cabal test all` from `core/` in that tree passed all 5,922 cases in 2,735.73 seconds with the earlier
one-wall fixture.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.20c: Attribute Production migration resources to their physical child plans [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/RootedPlan/Internal.hs`,
`core/hostbootstrap-core/test/CoverageManifest.hs`, `core/hostbootstrap-core/test/ProjectPlanSpec.hs`,
`core/hostbootstrap-core/test/RecoveryInterruptionSpec.hs`, `core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`

#### Objective

Freeze the complete source revision using the physical plans that acquired its resources and opened its sessions.

#### Deliverables

- Retain the non-secret canonical snapshots of Production child plans alongside the root catalog.
- Join the migration source snapshot to its own catalog and check its exact frame topology before reading
  physical child resource addresses.
- Check every source plan for unresolved effects before freezing. Require the corresponding sessions to
  close before the lease crosses the barrier.

#### Validation

Recover the canonical child snapshots after removing the generated configuration. Exercise migration
with physical child resources or unresolved sessions and compare the retained records on refusal. Run the
host static gate.

The `RecursiveLifecycleSpec` resource-set case passed in the dated run under Sprint 18.21c. Its
source records belong to distinct physical plans. The unresolved child refuses with the complete
protected image unchanged, and the frozen run retains the original resource records.
The resource-set case and the governed documentation validator also passed from the isolated
Sprint 18.20c tree in 95.77 seconds.
`cabal test all` from `core/` in that tree passed all 5,924 cases in 2,611.81 seconds with the earlier
one-wall fixture.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.21: Resume interrupted Production migration on Up [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/test/CLISpec.hs`,
`core/hostbootstrap-core/test/CoverageManifest.hs`,
`core/hostbootstrap-core/test/HarnessSpec.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`,
`core/hostbootstrap-core/test/RecoveryInterruptionSpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`,
`core/hostbootstrap-core/test/Spec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Resume the recorded Production revision on the next Up invocation, including interruptions between
publishing the incomplete revision and freezing its lease.

#### Deliverables

- Check the protected revision kind before the ordinary recovered Up path. Keep the normal revision route.
- Re-mint a frozen migration lease from the exact protected lease and revision key under the currently
  allocated broker. Rebuild the retained candidate from the admitted configuration and drafts before
  resuming the freeze, completing the commit, or activating an already committed candidate.
- Refuse conflicting candidate bytes or recorded authority before altering the interrupted lease.

#### Validation

Exercise public Up after interruptions before freeze, after freezing and after commit. In each case compare
the retained records when the candidate configuration changes and check convergence with the exact candidate.
Exercise the durable frozen opener and run the host static gate.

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

In the dated run under Sprint 18.21c, the `recovery-interruption` group ran the real public Up
restart case in `CLISpec`. The producer was killed before freeze, after freeze, and after commit.
The exact candidate resumed, and an edited candidate left the protected store unchanged on refusal.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.21a: Admit the exact configless Production reverse revision [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/test/CLISpec.hs`,
`core/hostbootstrap-core/test/RecoveryInterruptionSpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Select the exact reverse plan and its physical resource records from the interrupted Production migration.

#### Deliverables

- Join the current broker and canonical root to the exact migration record and preflight every retained source
  journal. Check available reverse adapters before canceling a staged or frozen migration.
- Cancel `IncompleteMigration` through the old-bound lease. For `CompletedMigration`, verify the
  superseded and candidate snapshots and activate the candidate without a configuration payload.
- Supply the verified selected plan and the source resource set under the same broker to the reverse driver.
  Preserve the protected image on a refusal.

#### Validation

Delete the generated configuration after each real migration interruption. Check the exact old plan and
revision for Down and the exact candidate and original physical resource set for Destroy. Run the host static
gate.

The dated run under Sprint 18.21c passed the `CLISpec` reverse-preparation case after removing
the generated config. Down resolved the incomplete revision to its old bound plan. Destroy selected
the persisted candidate for the completed revision and retained the original physical source digest.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.21b: Persist the configless Production reverse intent [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/test/CLISpec.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`, `documents/architecture/lifecycle_state_model.md`

#### Objective

Keep interrupted migrations addressable throughout the reverse invocation.

#### Deliverables

- Retain a same-verb reverse intent tied to the migration key, selected plan, exact source resources and
  broker before changes that would erase the recovery route.
- Read the same intent on retry and refuse a different origin or verb before changing the lease.

#### Validation

Interrupt and replay the reverse intent publication with the generated configuration absent.
Run the host static gate.

The `CLISpec` public reverse-command case passed in the dated run under Sprint 18.21c. The
Down caller was killed after publishing the pending intent, then resumed against that exact retained
intent with the edited or absent configuration unchanged.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.21ba: Persist configless Production reverse settlement [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`,
`core/hostbootstrap-core/test/CLISpec.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`

#### Objective

Apply ordinary Production mode closure to the exact settled migration forest.

#### Deliverables

- Accept only a complete settled forest and closed journals. Down records completion and retains Production
  mode and resources whose reverse policy stops them. Destroy closes the lease and releases mode through the
  protected redo boundary.

#### Validation

Interrupt and replay the closure writes. Check exact terminal lease, mode, and resource versions.
Run the host static gate.

The same `CLISpec` group exercised a kill at terminal Destroy publication. The successor
closed the lease and removed the mode. Repeating the terminal invocation left the protected image
byte-identical. A Destroy following recovered Down also closed the restored source lease.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.21bb: Replay a root-local Production migration release [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/ResourceRecord.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`

#### Objective

Accept a changed source resource disposition only when the retained root checkpoint proves the exact release.

#### Deliverables

- Recheck the original resource-set commitment and replay the exact checkpoint under the recorded broker.
- Settle the original journal after publishing or verifying the same resource successor.

#### Validation

Interrupt Destroy after a root release checkpoint and verify that recovery completes without repeating the
native release. Run the host static gate.

The dated run under Sprint 18.21c passed the root-local provider case in `RecursiveLifecycleSpec`.
The committed Destroy was killed after recording the provider release checkpoint. Its successor settled
the resource row, and the fixture observed one launch, stop, and deletion across both processes.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.21bc: Interpret provider recovery at the lifecycle boundary [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Recovery/Provider.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider/Backend.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Substrate/Provider/Ownership.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`, `core/hostbootstrap-core/test/SealedExportInventory.hs`
**Substrates**: none
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`, `documents/engineering/incus.md`

#### Objective

Translate the admitted recovery gate, snapshot, and predecessor to a provider transaction from a
private recovery module outside the provider's source scope.

#### Deliverables

- The recovery module verifies the exact plan, operation, generation, and predecessor before
  requesting provider stop or conditional release. The native entry owns claim validation.
- Core provider modules depend on provider identities and operation proofs. The recovery module owns
  recovery wire parsing and migration authority.

#### Validation

Exercise foreign predecessor, retained stop, and conditional removal. Source and export guards hold
the dependency direction. Check the recovery declarations with the committed style tools and run the
declared core suite. On 2026-12-06 Fourmolu 0.19.0.1 reported differences in the existing recovered
provider declarations.

On 2026-12-07 `HostBootstrap.Recovery.Provider` owns `runRecoveredProviderDelete` and
`runRecoveredProviderStop`: each verifies the protected gate (plan, `core:deploy-vm` operation, fence, supersession
generation, session), the exact owned predecessor bundle through `verifyExactResourceRecordBundleKernel`, and the
retained plan's provider description, then asks the provider backend for the exact retained generation. The provider
backend exports only `RetainedProviderGeneration`, the two retained-generation operations and `rootedProviderBackendSpec`;
it no longer imports the gate, snapshot, or predecessor modules. The native stop now takes the origin claim through
`stopRecoveredOwnedInstance`, as the release does through `deleteRecoveredOwnedInstance`, so a foreign generation or plan is
refused by both operations before any provider command (the foreign-generation case in `ProviderBackendSpec` caught the
stop path accepting one). `Command.hs`, `core/hostbootstrap-core/src/HostBootstrap/Command/Child/Reverse.hs`, and `core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs` import the recovery
module, `ProjectPlanSpec` adds it to the audited plan-kernel importers, and `SealedExportInventory` pins the new
export list. The foreign-predecessor case in `ProjectPlanSpec` still refuses a foreign generation without a native
mutation. Fourmolu and HLint are clean over the changed declarations, and `cabal test all` from `core/` passed.

#### Remaining Work

None.

### Sprint 18.21c: Run configless Production root teardown from the operator entry [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/test/CLISpec.hs`, `core/hostbootstrap-core/test/ProjectPlanSpec.hs`,
`core/hostbootstrap-core/test/RecoveryInterruptionSpec.hs`, `core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`, `documents/engineering/incus.md`

#### Objective

Continue root-local reverse work through public Down and Destroy after the generated configuration changes
or disappears.

#### Deliverables

- Open and validate the installed project's existing protected store before loading mutable configuration.
- Execute the selected root actions through their exact journal and native owner checks. Stop retained
  providers for Down, release Kind clusters for both verbs, and release retained providers for Destroy.
- The recovery interpreter owns the binding from the recovery gate, snapshot, and predecessor wire to
  the checked provider request. The native transaction remains behind the provider-owned interface.
- Check that the rejected path makes no native mutation or protected write when the recorded route or an
  adapter cannot be authenticated.

#### Validation

Drive the public CLI from canceled and committed migration barriers with edited or removed configuration.
Check terminal mode, lease, exact backend operations, and the retained ownership rows through the
`recovery-interruption` family. Check the changed recovery declarations with the committed
Haskell style tools and run the declared core suite.

On 2026-12-06 UTC, 20 tests passed against the working tree in 162.05 seconds. The run covered
public compatible and unchanged Up, interrupted Up and configless reverse, physical resource retention,
root-local Down and Destroy, checkpoint replay, and the governed documentation validator. All 1,116
core and demo files matched the provider validation tree. The 18 covered files measured
`ce693415c8bc2f2212b43d4ec674cb6b623140d42db46ced5254159be4d4a87f` in the working tree.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

On 2026-12-07 the operator entry (`Command.hs`) and the harness recovery executor (`core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`) select
the provider release and stop through `HostBootstrap.Recovery.Provider`, and `core/hostbootstrap-core/src/HostBootstrap/Command/Child/Reverse.hs` does the same for
a recovered child frame. The public Down and Destroy cases in `CLISpec`, `LifecycleSpec`, `RecursiveLifecycleSpec` and
the `recovery-interruption` group ran in the complete `cabal test all` from `core/` and, for the CLI and the interruption
group, again in the realized CPU guest (144 and 21 cases).

#### Remaining Work

None.

### Sprint 18.21d: Bind migration reverse signing to the pending intent [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Internal.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/test/CLISpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Authorize configless child signing under the exact pending Production reverse intent.

#### Deliverables

- Bind the signer to the installed project, protected store, current broker, and reverse verb.
- Check the protected pending intent again when borrowing the signer.

#### Validation

Mode rechecks the persisted reverse intent and broker before lending its migration signing scope.
CLISpec checks admitted Down and Destroy, and HandoffSpec refuses a migration batch signed by an
ordinary Production Destroy root.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.21e: Authenticate Production migration resource batches [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Receiver.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff/Relay.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff.hs`,
`core/hostbootstrap-core/test/HandoffSpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Carry an exact Production reverse batch through the authenticated handoff protocol.

#### Deliverables

- Sign and receive the Production migration payload kind for Down and Destroy using the pending-intent signer.
- Bind the terminal report to the same offer and attachment. Preserve existing Harness payloads.

#### Validation

HandoffSpec checks the migration-signing boundary. The recovery-interruption resource case uses the
authenticated batch and terminal report on the real child process.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.21f: Prove the archived Production child route and journal [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted/Node.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`

#### Objective

Join the reverse frame to its physical child snapshot and archived lift route.

#### Deliverables

- Verify the original physical child plan, its placement, and its route from the root.
- Open the matching journal after the child attaches under the recorded broker and verb.

#### Validation

The RecursiveLifecycleSpec migration resource case checks archived canonical child material, rejects
a missing archive, and keeps the protected image intact on refusal. ProjectPlanSpec pins the
archived route and journal opening.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.21g: Execute a received Production migration batch [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command/Child/Reverse.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Handoff/Process/Route.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Handoff/Process.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Run the retained native adapter in the frame that owns the resource.

#### Deliverables

- Launch the exact retained lift without configuration delivery.
- Check the signed frame request and prepared predecessor before invoking the adapter.
- Confirm the matching settlement and terminal report over the same exchange.

#### Validation

The RecursiveLifecycleSpec migration resource case exercises the child launch, prepared gate, native
observation, and terminal receipt. ProjectPlanSpec pins that process route.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.21ga: Admit Production batches at the child command [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/src/HostBootstrap/Command/Child.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Route an authenticated Production migration payload to the configless child executor.

#### Deliverables

- Dispatch the received signed payload to the migration executor and retain ordinary recovery admission.

#### Validation

The installed subprocess handles the migration reverse package in RecursiveLifecycleSpec. Ordinary
Harness recovery still runs through the same shipped child in the independent Harness subprocess
cases.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.21h: Drive Production migration teardown child-first [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`,
`core/hostbootstrap-core/test/HandoffSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Complete the selected forest through the operator command when the mutable configuration is absent.

#### Deliverables

- Verify the retained child routes before writing the reverse intent or canceling the barrier.
- Complete each authenticated child batch before reversing its parent.
- Keep ownership of stopped providers and release the rows for deleted resources.

#### Validation

The RecursiveLifecycleSpec migration resource case exercises public Down and Destroy with a retained
child Kind cluster and its root Incus provider, requiring the child to settle first and comparing
the protected image when the archive is absent.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.21ha: Keep migration frame attempt counters under the session owner [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`,
`core/hostbootstrap-core/test/SessionSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`

#### Objective

Give migration frame replay an entry-bound counter for the next distinct attachment.

#### Deliverables

- Select the counter by retained plan, catalog, frame, and reverse verb.
- Advance only the exact counter version observed in the current protected entry. Leave frame
  openings and settlement receipts at their original addresses.

#### Validation

SessionSpec runs the migration frame attempt counter case. It validates the first publication, next
attempt, stale-predecessor refusal, and independent frame and verb counters.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.21i: Replay a migration child settlement under its recorded broker [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Handoff.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`

#### Objective

Recover known child settlements before requesting the remaining reverse work.

#### Deliverables

- Check the retained attachment and checkpoint before publishing a resource successor or acknowledging its exact operation.
- Close recovered sessions and preserve an unproved outcome. If interruption preceded the effect, start a
  fresh attachment only after the previous journal is closed.

#### Validation

The RecursiveLifecycleSpec migration resource case interrupts child settlement and exercises the
retry from its recorded checkpoint before release of the parent. The source guard checks observation
and attempt admission order.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.21j: Admit fresh Production Up after migration Destroy [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Allow a fresh Production invocation after migration Destroy reaches its terminal state.

#### Deliverables

- Verify the terminal migration intent, closed lease, and selected journal before admitting a fresh broker.
- Reopen the exact terminal journal and clear the retired invocation's routing records.

#### Validation

The RecursiveLifecycleSpec root migration reverse cases exercise fresh public Up after both canceled
and committed migration Destroy and check the successor lease.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.22: Harness recovery admits only harness lease states [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`,
`core/hostbootstrap-core/test/HarnessSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/harness_workflow.md`,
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
- `HostBootstrap.Lifecycle.Mode` exports neither recordOpenRevisionMigration nor classifyAbandonedBoundRun,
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
snapshot. resumeCompletedMigration is deleted. `HarnessSpec` replaces the three migration cases with one group
asserting that refusal for an incomplete migration, an incomplete migration with a recorded effect, and a
completed migration (54 of 54). The `migration-frozen` and `migration-committed`
interruption successors in `HarnessSpec` now assert the same wrong-scope refusal after a real process death, until
Sprint 18.19 rebuilds those probes over the Production migration brackets (62 of 62 with `recovery-interruption`). The full `cabal test all` from `core/`
passed 5,699 of 5,700 on linux-cpu (1,876 s); the one failure was the governed-documentation validator rejecting a bare
sprint number in a new `HarnessSpec` comment, which was reworded and then passed with `HarnessSpec` (76 of 76). The
whole gate was not re-run after that comment edit.

The unused classifyAbandonedBoundRun (which skipped the `leaseStillBoundTo` recheck) is deleted with its export and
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

On 2026-12-01, `HostBootstrap.Lifecycle.Mode` stopped exporting recordOpenRevisionMigration; the internal keyed
recorder the Mode brackets use stays private. `HarnessSpec` and the completed-migration `AuthoritySpec` case now
write the run's revision record through one raw protected-write helper in `ResourceRecordSpec`
(`writeRawOpenRevision`), and the sealed-export inventory no longer lists the removed name. The full
`cabal test all` from `core/` passed all 5820 tests in 2294.71 s on native Ubuntu 24.04 x86_64 (GHC 9.12.4, Cabal
3.16.1.0), including governed documentation validation.

#### Remaining Work

None.

### Sprint 18.23: Persist the Harness Closing epoch with the project journal [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Transaction.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`,
`core/hostbootstrap-core/test/HarnessSpec.hs`,
`core/hostbootstrap-core/test/CoverageManifest.hs`,
`core/hostbootstrap-core/test/RecoveryInterruptionSpec.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`, `documents/architecture/lifecycle_state_model.md`

#### Objective

Make the journal's chosen Closing epoch and its invocation disposition converge across an interrupted write.

#### Deliverables

- Derive a protected-entry-bound Closing proof from the current coordinator and record the matching
  invocation disposition in the same redo transaction.
- Replay each retained write prefix and require the exact Closing epoch before recording the journal Closed.

#### Validation

The native Harness close fixture killed the real producer immediately after publishing Applying,
after the stamped journal write, and after the raw invocation write. The successor finished the same
Closing epoch, refused a fresh permit, and kept every protected record unchanged on exact replay.
All three prefixes passed.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.23a: Invocation dispositions are write-once [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Harness/Ownership.hs`,
`core/hostbootstrap-core/test/AuthoritySpec.hs`,
`core/hostbootstrap-core/test/HarnessSpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`,
`core/hostbootstrap-core/test/compile-fail/AuthorizeHarnessCloseWithoutClosure.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Make every terminal invocation disposition a write-once durable fact whose only producer holds the evidence it
names.

#### Deliverables

- `writeInvocationDispositionForKey` admits `Open` → `Acknowledged`/`Closing`; rewriting an identical value is
  an idempotent success, and any other existing terminal disposition refuses with `ModeEvidenceMismatch` instead
  of being overwritten.
- A harness Closing epoch is the epoch the project journal moved to through `Session.beginClosingProject`, carried
  as typed evidence into `authorizeHarnessClose`; no caller passes a raw `Word64`.
- `authorizeHarnessClose` is the sole producer of a persisted Closing disposition: recordHarnessClosingEpoch is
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

AuthoritySpec exercises the real settled-destroy authorization, matching journal and disposition,
identical replay with the protected image unchanged, and conflicting Production acknowledgments. The
native Closing prefix cases exercise the shipped producer. HarnessSpec checks the refusal for a
retained Closing disposition with an Open journal.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.23b: Reopen a closed journal for a fresh Harness run [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Transaction.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`

#### Objective

Allow consecutive Harness runs to use the same canonical plan after the first run closes its journal.

#### Deliverables

- Reopen a terminal journal only during fresh Harness Up admission, after verifying the live lease and broker.
- Advance the project journal through the coordinator so permits from the previous invocation stay stale.

#### Validation

The public Harness matrix runs two variants assembled from the same fixture configuration through
forward and reverse and checks both bound plans. The persisted-close process case proves the next
run reclaims both owned objects and sees a closed predecessor lease. The Closing interruption tests
retain refusal for a new journal permit.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.24: Recorded-session recovery evidence is entry-bound [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/test/CompileFailSpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`,
`core/hostbootstrap-core/test/SessionSpec.hs`,
`core/hostbootstrap-core/test/compile-fail/CoerceInterpretedRecoveryPlan.hs`,
`core/hostbootstrap-core/test/compile-fail/CoerceOldPermitsFencedPlan.hs`,
`core/hostbootstrap-core/test/compile-fail/CoerceOldPermitsFencedScope.hs`,
`core/hostbootstrap-core/test/compile-fail/CoerceSessionManifestPlan.hs`,
`core/hostbootstrap-core/test/compile-fail/EscapeVerifiedSessionManifestEntry.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`,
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
and the interpretation; the 174 "Coerce" cases pass. The full `cabal test all` suite from `core/` passed all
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

SessionSpec checks foreign and later manifests, duplicate decoded identities, a vanished session,
and retained terminal foreign operations. The compile-fail cases check entry and plan provenance.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.25: Every sole-producer lifecycle witness has a forge fixture [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/test/CompileFailSpec.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`
**Substrates**: none
**Contracts checked**: `documents/architecture/unrepresentable_state.md`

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
`ForgeInvocationCloseKey` red (the other nine stayed green); the export was then reverted and all 153 Forge
cases passed. The full `cabal test all` suite from `core/` passed all 5,719 tests on linux-cpu (1,775 s), including
governed documentation validation of the Phase 18 row counts.

#### Remaining Work

None.

### Sprint 18.26: Attribute legacy rooted release checkpoints [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/test/AuthoritySpec.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`,
`documents/architecture/lifecycle_state_model.md`

#### Objective

Recover an existing unscoped rooted release only when the exact physical resource successor independently
confirms it.

#### Deliverables

- Bind the legacy checkpoint to the recorded frame attachment, operation session, and fence, then require
  the exact released resource at its recorded physical address.
- Check the legacy evidence before rotating the broker or changing the lease.

#### Validation

AuthoritySpec settles a legacy child checkpoint with its independently retained successor and
refuses one without that successor before protected publication.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.26a: Attribute a prior rooted attempt before retry [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted/Node.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`,
`core/hostbootstrap-core/test/TeardownSpec.hs`,
`core/hostbootstrap-core/test/CoverageManifest.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`, `documents/architecture/lifecycle_state_model.md`

#### Objective

Admit a retry of an operation with an unscoped rooted settlement only when retained authority proves the
completed prior attempt.

#### Deliverables

- Preserve the original row and admit a later attempt only from sufficient durable attribution.
- Refuse ambiguous, malformed, or foreign legacy evidence without writing or repeating an unknown effect.

#### Validation

RecursiveLifecycleSpec exercises a separately addressed retry after a proven completed legacy
failure. TeardownSpec refuses an attached attempt whose legacy settlement is unattributed.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.26b: Refuse ambiguous legacy attempts before reverse execution [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Rooted.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/src/HostBootstrap/Command/LifecycleEntry.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`

#### Objective

Refuse an ambiguous or unknown-effect legacy checkpoint before the Production reverse command opens a
replacement frame session or transport grant.

#### Deliverables

- Check the catalog's exact legacy attempts before observing or recovering child sessions.
- Recheck closure and exact attribution before retaining the evidence that permits a distinct retry.
- Leave the protected store and native operations untouched when an old attempt cannot be attributed.

#### Validation

RecursiveLifecycleSpec compares the protected store and backend attempt sequence when legacy
settlement attribution is ambiguous. ProjectPlanSpec checks the shared preflight runs before
observation or reverse execution.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.27: Attribute legacy recovered session generations [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/test/CLISpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`

#### Objective

Recover a legacy closed session marked `recovered` only when retained durable evidence proves its original
broker generation and exact session identity.

#### Deliverables

- Attribute and migrate a legacy marker only from an exact, independently verified durable predecessor.
- Refuse absent, ambiguous, malformed, or conflicting attribution without modifying the store or repeating an effect.

#### Validation

CLISpec attributes a legacy recovered session only with its exact terminal receipt and checks the
protected image on missing or foreign evidence.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.28: Attribute legacy reverse-source commitments [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/test/CLISpec.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`

#### Objective

Recover an existing reverse intent without a source-session commitment only where independent retained
evidence proves its exact source session and operation records.

#### Deliverables

- Publish a commitment only from an exact, independently verified source set and retained intent.
- Refuse ambiguous, missing, changed, or conflicting evidence without writes or repeated effects.

#### Validation

CLISpec restores an independently empty legacy source commitment and exercises exact replay and
unchanged refusal for a source whose evidence cannot be attributed.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.29: Attribute legacy root outcome details [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Session.hs`,
`core/hostbootstrap-core/test/CLISpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/durable_state.md`

#### Objective

Attribute a legacy root reverse outcome only when independent retained evidence proves its exact kind and
detail; the old terminal phase alone does not distinguish failure from refusal or retain foreign detail.

#### Deliverables

- Recover an exact outcome only from independently verified evidence under the existing recovery authority.
- Refuse ambiguous or missing evidence without changing the store or repeating an effect.

#### Validation

CLISpec restores attributable legacy root release details. The successor reuses the terminal outcome
and leaves ambiguous or missing evidence unresolved.

The complete workspace results are recorded in this phase's gate evidence and Sprint 18.19.

#### Remaining Work

None.

### Sprint 18.30: Recovery ownership mutation proof [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/test/InterruptedConfigRecoverySpec.hs`, `core/hostbootstrap-core/test/GeneratedConfigSpec.hs`,
`quality/recovery-ownership/mutation.json`, `quality/recovery-ownership/test/Main.hs`, `quality/scopes/18.yaml`
**Substrates**: linux-cpu
**Contracts checked**: [mutation and gate evidence](../documents/engineering/gate_evidence.md), [plan standard](development_plan_standards.md).

#### Objective

Bind a reviewed, buildable source variant in which an interrupted run is recovered as a different owner to one exact case in GeneratedConfigSpec.

#### Deliverables

The core suite and isolated fixture register the same interrupted-config recovery case. `RecoveryInterruptionSpec`
interrupts real processes inside the production ownership bracket, so the proof binds the decision those cases
rely on to its own module: `recoverGeneratedConfig` resolves an interrupted run's generated config from the run's
durable origin record, and the registered case in `GeneratedConfigSpec` arranges the window between that record and
its identity binding with bytes another owner wrote at the recorded path. The mutation catalog identifies the
generated-config source line where recovery of an unbound record takes the verdict of the payload comparison, the
exact replacement that runs the comparison and answers that nothing differs, so a foreign file passes as the
interrupted run's own, the case path and the observed failure expected from the variant. The independent assertion
lists the config's directory with plain file reads and compares it with the literal the foreign owner wrote, so the
observation does not pass through the ownership row, the payload comparison or the protected store.

#### Validation

On the unmodified candidate prove that recovery refuses the foreign record and preserves its state. In isolated scratch run the same case and require its designated assertion to detect the variant. Record source, selector, build, assertion, result and cleanup. A build or setup failure supplies no kill.

On 2026-12-15, native x86_64 Ubuntu 24.04.5 LTS on matt-caledon-desktop ran
`cabal test --offline recovery-ownership-controls --test-show-details=direct` from `quality/recovery-ownership/`
with GHC 9.12.4 and Cabal 3.16.1.0. Both isolated candidates built under the core warning policy.
The healthy executable listed and passed exactly “hostbootstrap-core.GeneratedConfigSpec.recovery — the recorded origin is the authority.a kill in that window over foreign bytes is refused, not adopted”.
The rebuilt variant had a different executable digest. The same single case failed with the expected
“expected: [("demo.dhall","-- a stranger's config\n")]” and the observed “but got: []”. The qualification passed in
38.96 seconds and removed its temporary prefix.

The original generated configuration recovery source had SHA-256
f41d0cc49e8c503d453d2f4a8b6b53c9b87fa6e760ab9743504e43af556d193c.
The scratch variant had SHA-256
59ed0a54fcdf77f733f6bba9a26b3f6aa1b4e032f148b83792bf85392051d954.
The checkout's source digest still matched the healthy candidate after the run. The documentation
gate passed and the scope digests of Phase 3, Phase 4, Phase 5, Phase 6, Phase 7, Phase 8, Phase 9, Phase 10, Phase 11, Phase 12, Phase 13, Phase 14 and Phase 17 matched their recorded evidence.
The same fully qualified case also passed through the assembled core test component on this host.

On 2026-12-15, the unfiltered native core gate passed all 6,121 core cases in
3865.84 seconds, run once in a build copy of the checkout that held every isolated-proof file landed for Phases 7 to 18 and 21 and the same covered-scope digest for this phase.

#### Remaining Work

None.

### Sprint 18.31: Re-run the declared gate under the one-machine standards [Done]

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

On 2026-12-18 the declared gate ran unchanged on this desktop and its dedicated guest. `cabal test all` from `core/` is the clean guest sweep of 2026-12-17 to 2026-12-18 over the same tree: 6,324 of 6,324 cases passed in 5,726.65 seconds in the dedicated x86_64 Ubuntu 24.04.5 CPU guest of this desktop (Linux 6.8.0-151, nested KVM, Incus 6.0.0, Docker 29.1.3, Kind 0.32.0) with the soft open-file limit at 1,048,576 and the live provider confirmation set, after the same command passed on the desktop itself (Sprint 2.15 and Sprint 13.73). From the isolated control directory, `cabal test --offline recovery-ownership-controls --test-show-details=direct` passed on the desktop (1 case in 26.09 seconds). No source covered by this phase was edited during these runs; the Phase 18 covers digest measured b549bfab2814b44142ddd1409b133fb162a3e001d424c5fce134a56ee5d08324 after them and again after the closure edits.

#### Remaining Work

None.

### Sprint 18.32: Declare own resource record membership independently of reverse callbacks [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/internal/lifecycle-representation/HostBootstrap/Lifecycle/Snapshot/Core.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`, `core/hostbootstrap-core/test/ResourceRecordSpec.hs`,
`core/hostbootstrap-core/test/SealedExportInventory.hs`
**Production modules**: `HostBootstrap.Step`, `HostBootstrap.Lifecycle.Plan`, and
`HostBootstrap.Lifecycle.Snapshot.Core` (3; cap 3)
**Sprint budget**: one step declaration and at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Give a plan author an explicit declaration for a reverse-managed step whose work has no separate own
resource record. Bind that declaration into the canonical snapshot while retaining the step in the
normal reverse walk.

#### Deliverables

- Assign a separate snapshot format to plans that use the declaration. Decode each previously
  supported version with its recorded membership rule. Plans that use the existing declaration
  vocabulary reproduce their previous canonical bytes.
- Skip only the declaring step's own operation when reading durable membership. Preserve its
  projected operations, exact frame, and reverse adapter. Continue to require the complete declared
  set and refuse unexpected records.

#### Validation

On 2026-12-18, a completed Production deployment on native x86_64 Linux CPU with Incus declared
13 members in its source snapshot. Five durable recovery members existed at the root and child
plan addresses. The additional stored Docker daemon record is preserved and excluded from recovery
membership. `project up` over a changed message refused the set before activating the candidate.
The owned registry record and its generation, resource version, and Kubernetes Deployment UID
remained unchanged. The worked demo phase records the command and cleanup.

Exercise one plan with both the new declaration and an exact projected member. Check canonical
decode, the reverse adapter and projected member, and preservation of earlier format and membership.
Run the phase's declared gate.

On matt-caledon-desktop, the isolated recovery ownership control passed its one case in 30.48 seconds.
It compiled the healthy fixture and the mutation, and rejected the foreign-config adoption in the
mutated fixture. Fourmolu 0.19.0.1 and HLint 3.10 passed on the three production modules. The
warning-clean core test build passed. The focused `cabal test --offline hostbootstrap-core-test`
selection passed five cases in 9.16 seconds, including explicit membership, unexpected-record
refusal, version-10 topology, version-11 snapshot persistence, and the seeded registry migration.
The complete core leg passed 6,327 of 6,327 in 4,176.53 seconds and the provider baseline and both
quality controls passed. The host used its inherited open-file soft limit of 524,288. The scope digest
was `4dcd0f97d2b19a3927e4d5eac8a67a41953e0e71ca8cfc08037f72748fc4a832` before and after the run.

#### Remaining Work

None.

### Sprint 18.33: Continue an installed revision in its retained snapshot format [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/src/HostBootstrap/ProjectPlan/Construct.hs`,
`core/hostbootstrap-core/test/ProjectPlanSpec.hs`
**Production modules**: `HostBootstrap.Lifecycle.Plan`, `HostBootstrap.Lifecycle.Mode`, and
`HostBootstrap.ProjectPlan.Construct` (3; cap 3)
**Sprint budget**: one retained-encoding rule and at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Continue, stop, or destroy an installed Production revision under the exact plan digest and bytes
it already holds when the project adopts the explicit membership declaration. A newly bound root
selects the encoding for its own declarations. Every child uses the encoding selected by its root.

#### Deliverables

- Reproduce the stored or signed digest from the newly authored plan before admitting a compatible
  encoding. Continue to require exact agreement with the protected bytes where they are available.
- Keep membership interpretation bound to the selected bytes throughout ordinary continuation,
  child projection, and reverse traversal. A configuration or operation change still requires
  the ordinary migration checks.

#### Validation

Exercise the installed version-11 revision with a version-12 declaration, including same-config
Up and signed child reconstruction. Exercise a changed configuration and confirm it differs.
Include the result in the phase's declared gate.

On 2026-12-18, the focused native core selection passed all 19 cases in 2.91 seconds. It
recreated the exact retained version-11 bytes at root and at signed child admission, reproduced
both version-11 and version-12 projections, and distinguished a changed configuration from a
same-config continuation. Fourmolu and HLint passed. The phase gate follows the open native
provider recovery work.

#### Remaining Work

None.

### Sprint 18.34: Declare native recovery for a provider and its contained resources [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Step.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Plan.hs`
**Production modules**: `HostBootstrap.Step` and `HostBootstrap.Lifecycle.Plan` (2; cap 3)
**Sprint budget**: one reverse adapter declaration and at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Let an authored provider node and its source-share node select the exact native recovery adapter
for their owned operations. Keep their declared callbacks for the ordinary traversal.

#### Deliverables

- Bind the native choice to canonical provider, share and projected alias operation identities.
  The independently reconstructed plan and signed child plan reproduce the same choice.
- Keep previously installed snapshot bytes reproducible. An arbitrary callback retains its own
  adapter identity and requires separate authority before configless recovery can use it.

#### Validation

Exercise the native choice, an unrecognized operation, and reproduction of an installed snapshot
that used the ordinary callbacks.

On 2026-12-18, the focused native core selection passed all five cases in 0.66 seconds. It recovered
the provider and projected alias coordinates with the native adapter, reproduced the installed
ordinary-callback digest, and refused the adapter under an older encoding or on an unrelated step.
Fourmolu and HLint passed on the changed production modules.

#### Remaining Work

None.

### Sprint 18.35: Settle provider-bound resources during Production migration reverse [Done]

**Status**: Done
**Implementation**: `core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Mode.hs`,
`core/hostbootstrap-core/internal/handoff-implementation/HostBootstrap/Lifecycle/Recovery.hs`,
`core/hostbootstrap-core/test/RecursiveLifecycleSpec.hs`, `core/hostbootstrap-core/test/Spec.hs`
**Production modules**: `HostBootstrap.Lifecycle.Mode` and `HostBootstrap.Lifecycle.Recovery` (2; cap 3)
**Sprint budget**: one recovery batch adoption and at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

Use the exact provider generation's committed stop or release to settle its own share and guest
alias in the native Production migration reverse. The child batches settle before the provider.

#### Deliverables

- Have Down retain the share and alias after the owned provider stops. Have Destroy release them
  after the matching provider deletion, using each recorded predecessor at its original address.
- Check the provider generation, root frame and plan lineage before each settlement. Resume from
  proved progress if the owner is interrupted between the provider and dependent records.

#### Validation

Exercise an exact Incus fixture with a provider, share and guest alias, a substituted provider
origin, and a retry after the provider settles. Check both public reverse verbs.

On 2026-12-18 the first selected fixture left its projected alias unsettled during the seed Up.
After the fixture took its prepared alias gate, the selected public process case passed in 5.72
seconds. In the exact-generation scenario, Down kept all three records owned. Destroy deleted
the provider and was interrupted at the protected release checkpoint. Its retry released the
provider, share and alias without a second backend delete. The mismatched-generation scenario
refused before a provider mutation or a protected record change. The provider in both scenarios
was simulated. The isolated recovery ownership control passed in 29.10 seconds.

The first full native attempt lost its executable to a concurrent rebuild in the shared Cabal
directory. The remaining cases saw an installed binary name ending in `(deleted)`. The documentation
case also identified evidence expiry in two phases that cover the shared CLI module. The migration
driver now maps its approved native provider operation to the existing checked CLI executor.
The shared module is back at its covered bytes and both older digests match their evidence.

With isolated Cabal build directories, the recovery ownership control passed in 23.60 seconds.
The targeted repeat also passed both public migration cases and the governed documentation case
in 93.62 seconds. The complete sweep with an external `--builddir` exposed a test harness constraint:
compile-fail fixtures locate the running test binary through `core/dist-newstyle/cache/plan.json`
or `demo/dist-newstyle/cache/plan.json`, and reported zero matching rows. The repeat uses the usual
Cabal layout in a private native snapshot of the checkout. The snapshot's 1,592 files were copied
and checked byte for byte, with the same phase digest as the working tree.

The snapshot's targeted selection passed the failed-Up compiler-context case, the native provider
migration case and the governed documentation case in 65.73 seconds. Its isolated recovery ownership
control passed in 17.60 seconds. The core suite passed all 6,330 cases in 3,984.73 seconds. The cold
aggregate stopped when Cabal attempted to run the first quality control before registering the
source-inventory library. The missing component was built in the same candidate checkout for the
control repeat and complete confirmation.

Both targeted controls passed. The complete default-layout confirmation then exited 0. The core
suite passed all 6,330 cases in 4,051.82 seconds, the core-prefix control passed in 45.48 seconds,
and the three source-inventory controls passed in 0.02 seconds. The inherited open-file soft limit
was 524,288. The snapshot and working tree both measured the digest in the gate evidence after the
confirmation.

#### Remaining Work

None.

### Sprint 18.36: Re-arm the installed Production encoding after teardown [Done]

**Status**: Done
**Production modules**: `HostBootstrap.Lifecycle.Mode`, `HostBootstrap.Lifecycle.Plan`, and
`HostBootstrap.ProjectPlan.Construct` (3; cap 3)
**Sprint budget**: one Production profile read and at most 400 production Haskell lines.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

A fresh Production invocation with an existing snapshot builds the exact installed plan before
creating a lifecycle context or binding the lease. A Production project with an empty snapshot
slot uses its currently declared snapshot format.

#### Deliverables

- Read the retained Production digest through the verified unbound lease and its one-use profile
  slot. Use it only to select an encoding that reproduces the digest from the admitted plan.
- Keep the exact snapshot persistence and binding checks on specification, configuration, plan
  digest, and canonical bytes.
- Exercise same-configuration Up after a completed Destroy and compare the protected snapshot
  before and after re-arming. Exercise a fresh root with the same new declarations.

#### Validation

On the dedicated Linux CPU guest, the updated demo's public `project destroy` accepted the retained
version-11 plan and exited 0. The next `project up` with the same configuration exited 1 before
provisioning. Revision 1 proposed a different plan digest while its immutable snapshot retained the
version-11 digest. The nested Incus inventory stayed empty. The observation is recorded in
[Sprint 24.99](phase-24-worked-demo.md#sprint-2499-the-demo-adopts-the-managed-registry-record-done).

On the native host, the initial selected run passed five existing recovered-plan, terminal Down,
and authority-placement cases. The new process fixture stopped at specification finalization with
`MissingForwardChildPlan`. Its root-only specification now supplies the existing refusing child
projector. The initial isolated recovery ownership control passed in 35.55 seconds. The fast
documentation check passed, and all 22 other Done deferred phase digests matched their evidence.

The exact `Production re-arms a closed snapshot in its installed encoding` case passed in 4.66
seconds. The public Destroy closed the original Production lease. Up with the new declarations
reused the exact version-11 protected snapshot, including its record version. The separate fresh
Production Up wrote version 12. Both fixtures completed their final Destroy.

The remaining selection passed all 35 profile, sealed export, registry migration, and provider
reverse cases in 17.67 seconds. The isolated recovery ownership control passed on the final source
snapshot in 28.56 seconds. The complete `core/` test run began at 03:07:14 UTC on 2026-12-19 on
the same candidate with the inherited open-file soft limit of 524,288. It exited 0 at 04:16:36 UTC.
All 6,331 core cases passed in 4,089.62 seconds, the core-prefix control passed in 46.39 seconds,
and all three source-inventory controls passed in 0.02 seconds. The provider suite returned its
baseline pass with live confirmation absent. The working tree and the isolated source snapshot
both measured `d13d0c19846b60d0270b9fb09d986edc1845a72ae8c82875ec586699dbedeab0`.

#### Remaining Work

None.

### Sprint 18.37: Validate migration reverse with a retained Kind exposure [Done]

**Status**: Done
**Production modules**: none. Sprint 16.124 owns the shared adapter correction.
**Substrates**: linux-cpu
**Contracts checked**: `documents/architecture/lifecycle_state_model.md`

#### Objective

The Production migration reverse uses the corrected Kind adapter for a retained cluster that owns
a hosted registry and an exposure relay.

#### Deliverables

- Validate the same recovered Kind adapter through the Phase 18 gate after Sprint 16.124 closes.
- Check the existing Production hosted-registry migration and native provider recovery cases on
  the same candidate. Sprint 24.99 owns the worked demo's live reverse confirmation.

#### Validation

The live migrated Down in Sprint 24.99 reached the recovered Kind adapter and refused on its
retained-record preflight. The owned cluster and registry remained present. Sprint 16.124 owns the
adapter defect.

Phase 16 closed on 2026-12-19 UTC after its full core confirmation, Linux CPU Kind run, and
isolated ownership control passed. The Phase 18 gate uses the same corrected adapter. The core
inventory includes `Production migration retains and releases its hosted registry record`,
`Production migration reverse settles the exact provider share and alias`, and
`a recovered cluster releases only its exact bound node identities`.

On the native x86_64 snapshot, `cabal test --offline recovery-ownership-controls --test-show-details=direct`
passed in 22.31 seconds. Its healthy candidate refused foreign generated-config bytes, its compiled
mutant admitted them, and the assertion detected that change. The checkout retained the healthy
source. The fresh complete `cabal test all` began at 13:06:45 UTC on 2026-12-19 with inherited
open-file soft limit 524,288 and 6,331 distinct core case IDs. The working and native candidate
scope digests matched at `31219b526420ae75398cb4ac81c01d90188b654019af67c79ad9a9969c127a31`.
The command exited 0 at 14:28:09 UTC. All 6,331 core cases passed in 4,669.75 seconds, including
the hosted registry migration, exact provider share and alias release, and recovered Kind relay
cases. The core-prefix and source-inventory controls passed. The opt-in provider component
reported that live confirmation was absent.

#### Remaining Work

None.

## Recorded runs

These dated rows cover earlier runs and their recorded inputs.

**Gate evidence**: 2026-12-19 ; matt-caledon-desktop, native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic, GHC 9.12.4 and Cabal 3.16.1.0, private native source snapshot with the working tree's scope digest ; `cabal test all --test-show-details=direct --test-option=--hide-successes --test-option=--hide-progress --test-option=--color=never` from `core/` with inherited open-file soft limit 524,288 (6,331 of 6,331 core tests in 4,089.62 s, both quality controls passed, opt-in live provider confirmation absent), and `cabal test --offline recovery-ownership-controls --test-show-details=direct` from `quality/recovery-ownership/` (1 of 1 in 28.56 s) ; pass ; covers d13d0c19846b60d0270b9fb09d986edc1845a72ae8c82875ec586699dbedeab0
**Gate evidence**: 2026-12-18 ; matt-caledon-desktop, native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic, GHC 9.12.4 and Cabal 3.16.1.0, private native source snapshot with the working tree's scope digest ; `cabal test all --test-show-details=direct --test-option=--hide-successes --test-option=--hide-progress --test-option=--color=never` from `core/` with the inherited open-file soft limit of 524,288 (6,330 of 6,330 core tests in 4,051.82 s, both quality controls passed, the provider component reported that live confirmation was absent), and `cabal test --offline recovery-ownership-controls --test-show-details=direct` from `quality/recovery-ownership/` (1 of 1 in 17.60 s) ; pass ; covers a8a1cd13a41496cddb9b13dac3055747471f6b78c6a7952094f11528e2373648
**Gate evidence**: 2026-12-18 ; matt-caledon-desktop, native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic, GHC 9.12.4 and Cabal 3.16.1.0 ; `cabal test all --test-show-details=direct --test-option=--hide-successes --test-option=--hide-progress --test-option=--color=never` from `core/` with the inherited open-file soft limit of 524,288 (6,327 of 6,327 core tests in 4,176.53 s, both quality controls and provider baseline passed) and `cabal test --offline recovery-ownership-controls --test-show-details=direct` from `quality/recovery-ownership/` (1 of 1 in 30.48 s) ; pass ; covers 4dcd0f97d2b19a3927e4d5eac8a67a41953e0e71ca8cfc08037f72748fc4a832
**Gate evidence**: 2026-12-18 ; matt-caledon-desktop, native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic, and its dedicated x86_64 Ubuntu 24.04.5 CPU guest with Linux 6.8.0-151, nested KVM, Incus 6.0.0, GHC 9.12.4 and Cabal 3.16.1.0 ; `cabal test all --test-show-details=direct --test-option=--hide-progress --test-option=--color=never` from guest `core/` with the soft open-file limit at 1,048,576 (6324 of 6324 cases in 5,726.65 s) and `cabal test --offline recovery-ownership-controls --test-show-details=direct` from `quality/recovery-ownership/` ; pass ; covers b549bfab2814b44142ddd1409b133fb162a3e001d424c5fce134a56ee5d08324
**Gate evidence**: 2026-12-15 ; matt-caledon-desktop, native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44-generic, GHC 9.12.4, Cabal 3.16.1.0 ; `cabal test all -j1 --test-show-details=direct --test-option=--hide-successes --test-option=--hide-progress --test-option=--color=never` from `core/` and `cabal test --offline recovery-ownership-controls --test-show-details=direct` from `quality/recovery-ownership/` ; pass ; covers cec9ec27782fc9a011ef50db53893f503697312448eb1f959cf3fcca4f797b4d
**Gate evidence**: 2026-12-06 ; native x86_64 Ubuntu 24.04.5 LTS, Linux 7.0.0-44, GHC 9.12.4, Cabal 3.16.1.0 ; `cabal test all --test-show-details=direct` from `core/` ; pass ; covers in-gate
**Gate evidence**: 2026-12-07 ; dedicated x86_64 Ubuntu 24.04.5 CPU guest, Linux 6.8.0-151, nested KVM, GHC 9.12.4, Cabal 3.16.1.0 ; `cabal test all --test-show-details=direct --test-options=--hide-successes` from `core/` (5,972 of 5,972 cases, 2,273 s) ; pass ; covers in-gate

## Remaining Work

None.

## Documentation Requirements

**Architecture contracts:**
- `documents/architecture/lifecycle_state_model.md` — recovery classification and the migration barrier.
- `documents/architecture/harness_workflow.md` — the sweep's place before a new run.

**Engineering contracts:**
- `documents/engineering/testing.md` — the interruption and kill-point matrix.

**Cross-references to verify:**
- `development_plan_standards.md` § EE names this phase as the owner of recovery.
